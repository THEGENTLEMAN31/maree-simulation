"""api.server — le serveur de trames WebSocket (P4).

Il ne contient **aucune logique de simulation** : il lit le bus (journal
diffusé) et envoie les trames du contrat. Deux sens :

- **serveur → client** : ``hello``, ``world``, ``playback``, ``decision``,
  ``snapshot``, ``hazard``, ``message``, ``evacuated``, ``indicators``,
  ``incident``, ``event`` (tout ce qui n'a pas de trame dédiée),
  ``session_saved``, ``sessions_list``, puis ``end`` ;
- **client → serveur** : ``inject`` (fumée, annonce, message), ``agent``
  (dossier étiqueté), ``switch_world``, ``pause``, ``resume``, ``set_speed``,
  ``restart``, ``save_session``, ``list_sessions``, ``replay_session``,
  ``hello`` (renégociation).

L'injection n'est appliquée qu'au **tick suivant** (file du moteur) : tous les
agents perçoivent le même instant (convention v2 conservée).
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import math
import os
import re
import socket
from collections.abc import Callable
from datetime import UTC, datetime
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import numpy as np

from maree.v3.adapters.physics import JuPedSimCrowd
from maree.v3.agents.agent import Agent
from maree.v3.agents.knowledge import Belief, Source
from maree.v3.api.dossier import agent_dossier
from maree.v3.api.frames import (
    PROTOCOL_VERSION,
    end_frame,
    error_frame,
    frame_for,
    hello_frame,
    playback_frame,
    world_frame,
)
from maree.v3.core.ports import PolicyName
from maree.v3.sim.journal import world_hash
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.world.generate import build
from maree.v3.world.loader import load
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.simartifact import build_sim_artifact
from maree.v3.world.worldspec import Level, Point, WorldSpec

POLICIES: dict[str, PolicyName] = {
    "rules": PolicyName.RULES,
    "hybrid": PolicyName.HYBRID,
    "llm": PolicyName.LLM,
}
DEFAULT_WORLD = "configs/world/mall_aubel.yaml"
DEFAULT_SMOKE_TICK = 8
DEFAULT_SAVED_DIR = Path("runs/v3/saved")
MIN_SPEED = 0.25
MAX_SPEED = 4.0

_NON_RECORDED_TYPES: frozenset[str] = frozenset({
    "playback",
    "ack",
    "session_saved",
    "sessions_list",
    "error",
    "agent_dossier",
})
_SLUG_RE = re.compile(r"[^a-zA-Z0-9_-]+")

#: métriques de foule exposées par la trame ``crowd`` (api/frames.py)
TRACE_METRICS: frozenset[str] = frozenset({f"I{i}" for i in range(1, 8)})
#: nombre maximal d'éléments dans une chaîne causale retournée par `trace`
TRACE_CHAIN_LIMIT = 40
#: types de trames qui peuvent alimenter une métrique de foule
TRACE_METRIC_FRAME_TYPES: frozenset[str] = frozenset(
    {"snapshot", "decision", "message", "hazard", "evacuated", "crowd", "indicators"}
)


def _trace_summary(frame: dict[str, Any]) -> str:
    """Résumé lisible d'une trame pour une chaîne causale ``trace``."""
    ftype = str(frame.get("type", "event"))
    agent = frame.get("agent") or frame.get("emitter")
    if ftype == "decision":
        return f"{agent} décide {frame.get('action')} vers {frame.get('target')}"
    if ftype == "evacuated":
        return f"{agent} évacué par {frame.get('exit') or 'une sortie'}"
    if ftype == "message":
        return f"{agent} dit : {frame.get('content')}"
    if ftype == "snapshot":
        agents = frame.get("agents") or {}
        return f"snapshot : {len(agents)} agent(s) positionné(s)"
    if ftype == "crowd":
        parts = []
        for key in ("I1", "I2", "I3", "I4", "I5", "I6", "I7"):
            val = frame.get(key)
            if val is not None:
                parts.append(f"{key}={val}")
        return "crowd : " + " ".join(parts) if parts else "crowd : indicateurs"
    if ftype == "hazard":
        return f"danger {frame.get('source')} ({frame.get('kind')})"
    if ftype == "indicators":
        return f"indicateurs : consensus={frame.get('consensus')}"
    if ftype == "event":
        return f"événement {frame.get('event_type')}"
    return ftype


WORLD_META: dict[str, tuple[str, str]] = {
    "mall_aubel": (
        "Mall Aubel",
        "Centre commercial sur 2 niveaux avec atrium central et escalators (72×48 m)",
    ),
    "museum_aubel": (
        "Musée Aubel",
        "Musée d'art de plain-pied avec galerie centrale en goulot et rotonde (64×42 m)",
    ),
    "station_aubel": (
        "Gare / Métro Aubel",
        "Hall de transit multimodal avec ligne de portiques et quais nord/sud (78×38 m)",
    ),
    "conference_aubel": (
        "Centre de Conférences Aubel",
        "Foyer vitré, grand auditorium avec scène/gradins et galerie latérale (68×44 m)",
    ),
    "immeuble_aubel": (
        "Immeuble Aubel",
        "Immeuble mixte R+3 (4 niveaux L0–L3, bureaux & logements) cloisonné en vraies pièces avec cage d'escalier centrale (52×36 m)",
    ),
    "hall_3": (
        "Hall de Référence",
        "Plan synthétique de validation à trois issues",
    ),
}


def clamp_speed(raw: Any) -> float:
    """Convertit et borne la vitesse de lecture dans ``[0.25, 4.0]``."""
    if raw is None or isinstance(raw, bool):
        raise ValueError("vitesse invalide")
    val = float(raw)
    if not math.isfinite(val) or val <= 0.0:
        raise ValueError("vitesse non finie ou négative")
    return max(MIN_SPEED, min(MAX_SPEED, val))


def _is_safe_session_id(session_id: str) -> bool:
    if not session_id or session_id in (".", ".."):
        return False
    return not ("/" in session_id or "\\" in session_id or "\x00" in session_id or ".." in session_id)


def _slugify(raw: str) -> str:
    cleaned = _SLUG_RE.sub("_", raw).strip("_")
    return cleaned or "session"


def _atomic_write_text(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    tmp_path.write_text(content, encoding="utf-8")
    os.replace(tmp_path, path)


def _world_entry(w: WorldSpec, path_str: str) -> dict[str, Any]:
    title, description = WORLD_META.get(
        w.id,
        (w.id.replace("_", " ").title(), f"Monde modulaire v3 ({len(w.levels)} niveau(x))"),
    )
    dims: list[float] = [0.0, 0.0]
    spaces: list[str] = []
    exits: list[str] = []
    if w.levels:
        lv0 = w.levels[0]
        xs = [pt[0] for pt in lv0.outline]
        ys = [pt[1] for pt in lv0.outline]
        if xs and ys:
            dims = [round(max(xs) - min(xs), 1), round(max(ys) - min(ys), 1)]
        spaces = [s.id for s in lv0.spaces]
        exits = [e.id for e in lv0.exits]
    return {
        "id": w.id,
        "path": path_str,
        "title": title,
        "description": description,
        "levels": [lv.id for lv in w.levels],
        "dimensions": dims,
        "spaces": spaces,
        "exits": exits,
    }


def discover_worlds(configs_dir: Path | str = "configs/world") -> list[dict[str, Any]]:
    """Découvre automatiquement les mondes v3 valides en YAML et les presets intégrés."""
    cdir = Path(configs_dir)
    worlds: list[dict[str, Any]] = []
    seen: set[str] = set()

    if cdir.is_dir():
        for p in sorted(cdir.glob("*.yaml")):
            try:
                w = load(p)
                worlds.append(_world_entry(w, str(p)))
                seen.add(w.id)
            except Exception:
                # ignore silencieusement les plans v2 ou fichiers invalides
                pass

        for p in sorted(cdir.glob("*.yml")):
            try:
                w = load(p)
                if w.id not in seen:
                    worlds.append(_world_entry(w, str(p)))
                    seen.add(w.id)
            except Exception:
                pass

    if "hall_3" not in seen:
        try:
            wh = build("hall_3")
            worlds.append(_world_entry(wh, "builtin:hall_3"))
        except Exception:
            pass

    return worlds


def load_world(spec: str, configs_dir: Path | str = "configs/world") -> WorldSpec:
    """Charge un WorldSpec par son id, son chemin YAML ou son nom de preset."""
    p = Path(spec)
    if p.exists() or spec.endswith((".yaml", ".yml")):
        return load(p)

    p_cfg = Path(configs_dir) / f"{spec}.yaml"
    if p_cfg.exists():
        return load(p_cfg)

    for w in discover_worlds(configs_dir):
        if w["id"] == spec:
            if str(w["path"]).startswith("builtin:"):
                return build(str(w["path"]).split(":", 1)[1])
            return load(Path(w["path"]))

    return build(spec)


def _hazard_origin(world: WorldSpec, level_id: str) -> Point:
    for h in world.hazards:
        if h.level == level_id:
            return h.position
    minx, miny, maxx, maxy = NavigationGraph(world).bounds(level_id)
    return ((minx + maxx) / 2.0, (miny + maxy) / 2.0)


def _archetype_counts(total: int) -> list[tuple[str, int]]:
    if total <= 0:
        return []
    n_hab = min(total, round(total * 0.20))
    n_fam = min(total - n_hab, round(total * 0.15))
    n_sec = min(total - n_hab - n_fam, round(total * 0.10))
    n_vis = max(0, total - n_hab - n_fam - n_sec)
    return [
        ("visiteur", n_vis),
        ("habitue", n_hab),
        ("famille", n_fam),
        ("agent_de_securite", n_sec),
    ]


def _physics(world: WorldSpec, level_id: str, seed: int) -> JuPedSimCrowd:
    graph = NavigationGraph(world)
    art = build_sim_artifact(world, graph, np.random.default_rng(seed), spawn_per_space=6)
    lvl = art.levels[level_id]
    return JuPedSimCrowd(
        walkable=lvl.walkable,
        exits={e.id: e.segment for e in world.level(level_id).exits},
        seed=seed,
    )


def _ensure_llm_providers(llm_url: str | None = None) -> None:
    """Garantit le câblage de ``llamacpp`` (et ``llamacpp-small``) vers ``MAREE_LLM_URL``."""
    from maree.v3.adapters.chat_openai import OpenAICompatibleChat
    from maree.v3.adapters.chat_stub import StubChat
    from maree.v3.agents import catalog

    resolved_url = llm_url or os.environ.get("MAREE_LLM_URL", "http://127.0.0.1:8081/v1")
    try:
        existing_big = catalog.provider("llamacpp")
    except KeyError:
        existing_big = None
    if existing_big is None or (
        isinstance(existing_big, OpenAICompatibleChat)
        and existing_big._base_url != resolved_url
    ):
        catalog.register_provider("llamacpp", OpenAICompatibleChat(base_url=resolved_url))

    small_url = os.environ.get("MAREE_LLM_SMALL_URL", "http://127.0.0.1:8082/v1")
    try:
        existing_small = catalog.provider("llamacpp-small")
    except KeyError:
        existing_small = None
    if existing_small is None or (
        isinstance(existing_small, OpenAICompatibleChat)
        and existing_small._base_url != small_url
    ):
        catalog.register_provider("llamacpp-small", OpenAICompatibleChat(base_url=small_url))

    try:
        catalog.provider("stub")
    except KeyError:
        catalog.register_provider("stub", StubChat())


def _small_tier_available() -> bool:
    """Vrai si un fournisseur ``llamacpp-small`` est joignable (stub ou serveur 8082)."""
    from maree.v3.adapters.chat_openai import OpenAICompatibleChat
    from maree.v3.agents import catalog

    try:
        prov = catalog.provider("llamacpp-small")
    except KeyError:
        return False
    if not isinstance(prov, OpenAICompatibleChat):
        return True
    if os.environ.get("MAREE_LLM_SMALL_URL"):
        return True
    parsed = urlparse(prov._base_url)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or (443 if parsed.scheme == "https" else 80)
    try:
        with socket.create_connection((host, port), timeout=0.05):
            return True
    except OSError:
        return False


def _distribute_across_levels(world: WorldSpec, total: int) -> list[tuple[str, int]]:
    """Répartit ``total`` agents sur tous les étages d'un bâtiment multi-niveaux."""
    if total <= 0 or not world.levels:
        return []
    weights = [
        max(1.0, sum(float(s.occupancy or 20.0) for s in lv.spaces))
        for lv in world.levels
    ]
    total_w = sum(weights)
    raw = [total * w / total_w for w in weights]
    counts = [math.floor(x) for x in raw]
    remainder = total - sum(counts)
    # attribue le reste aux plus grands résidus (déterministe)
    order = sorted(
        range(len(raw)),
        key=lambda idx: (-(raw[idx] - counts[idx]), idx),
    )
    for idx in order[:remainder]:
        counts[idx] += 1
    return [(lv.id, cnt) for lv, cnt in zip(world.levels, counts, strict=True) if cnt > 0]


def _assign_realistic_exit_knowledge(
    sim: Simulation, world: WorldSpec, default_level: Level
) -> None:
    """Attribue des sorties connues réalistes selon l'étage et le point de spawn.

    - Sur un étage possédant ses propres issues (ex. ``L0`` ou ``mall_aubel L1``),
      les agents reçoivent les issues de leur étage les plus proches.
    - Sur un étage sans issue extérieure (ex. ``immeuble_aubel L1–L3``), les
      occupants visent les issues du rez-de-chaussée via la cage d'escalier.
    """
    ground_exits = world.levels[0].exits if world.levels else default_level.exits
    exits_by_level: dict[str, list[tuple[str, Point]]] = {}
    for lv in world.levels:
        src_exits = lv.exits if lv.exits else ground_exits
        exits_by_level[lv.id] = [
            (
                e.id,
                (
                    (e.segment[0][0] + e.segment[1][0]) / 2.0,
                    (e.segment[0][1] + e.segment[1][1]) / 2.0,
                ),
            )
            for e in src_exits
        ]

    for inst in sim.scene.instances.values():
        lv_id = (
            sim.scene.navgraph.level_of_space(inst.space_id)
            if sim.scene.navgraph is not None
            else None
        ) or default_level.id
        exit_midpoints = exits_by_level.get(lv_id) or exits_by_level.get(
            default_level.id, []
        )
        if not exit_midpoints:
            continue
        ranked = sorted(
            (math.dist(inst.point, mid), eid) for eid, mid in exit_midpoints
        )
        agent = inst.agent
        base_conf = agent.traits.spatial_confidence
        if agent.archetype in ("habitue", "agent_de_securite"):
            chosen = [eid for _, eid in ranked]
            step = 0.03
            floor_conf = 0.35
        else:
            chosen = [ranked[0][1]]
            if len(ranked) >= 2 and ranked[1][0] <= max(ranked[0][0] * 1.8, 22.0):
                chosen.append(ranked[1][1])
            step = 0.05
            floor_conf = 0.30

        agent.known_exits = frozenset(chosen)
        for key in list(agent.knowledge.beliefs):
            if key.startswith("exit:"):
                del agent.knowledge.beliefs[key]
        for rank, label in enumerate(chosen):
            conf = max(floor_conf, min(0.98, base_conf + 0.06 - step * rank))
            agent.knowledge.set(
                f"exit:{label}",
                Belief(label, conf, Source.CONNU, 0),
            )


def build_simulation(
    *,
    world_spec: str = DEFAULT_WORLD,
    level: str = "L0",
    n_agents: int = 60,
    ticks: int = 60,
    tick_seconds: float = 0.6,
    policy: str | PolicyName = "rules",
    seed: int = 7,
    smoke_tick: int = DEFAULT_SMOKE_TICK,
    llm_url: str | None = None,
    multi_level: bool = True,
) -> tuple[Simulation, list[Timestep]]:
    """Construit une simulation et sa timeline d'événements pour le serveur."""
    world = load_world(world_spec)
    level_ids = [lv.id for lv in world.levels]
    if level not in level_ids:
        level = level_ids[0] if level_ids else "L0"
    level_spec = world.level(level)

    pol: PolicyName = (
        POLICIES.get(str(policy), PolicyName.RULES)
        if isinstance(policy, str)
        else (policy if isinstance(policy, PolicyName) else PolicyName.RULES)
    )
    pol_str = getattr(pol, "value", str(pol))

    agent_alias: str | None = None
    if pol in (PolicyName.LLM, PolicyName.HYBRID):
        _ensure_llm_providers(llm_url)
        if not _small_tier_available():
            agent_alias = "decision"

    use_multilevel = (
        multi_level
        and len(world.levels) > 1
        and bool(world.vertical)
        and level == world.levels[0].id
    )

    if use_multilevel:
        lvl_crowds = {
            lv.id: _physics(world, lv.id, seed + idx)
            for idx, lv in enumerate(world.levels)
        }
        dt = next(iter(lvl_crowds.values())).dt
        steps_per_tick = max(1, round(tick_seconds / dt))
        sim = Simulation(
            seed=seed,
            policy=pol,
            physics=None,
            level_physics=lvl_crowds,
            physics_steps_per_tick=steps_per_tick,
            tick_seconds=tick_seconds,
            speaking=True,
            run_id=f"serve_{world.id}_{level.lower()}_{pol_str}_s{seed}",
        ).build(world)
        ground_exits = frozenset(e.id for e in world.levels[0].exits)
        for lv_id, lv_count in _distribute_across_levels(world, n_agents):
            lv_exits = frozenset(e.id for e in world.level(lv_id).exits) or ground_exits
            for archetype, count in _archetype_counts(lv_count):
                if count <= 0:
                    continue
                sim.spawn(archetype, count, lv_exits, llm_alias=agent_alias, level=lv_id)
    else:
        phys = _physics(world, level, seed)
        steps_per_tick = max(1, round(tick_seconds / phys.dt))
        sim = Simulation(
            seed=seed,
            policy=pol,
            physics=phys,
            physics_steps_per_tick=steps_per_tick,
            tick_seconds=tick_seconds,
            speaking=True,
            run_id=f"serve_{world.id}_{level.lower()}_{pol_str}_s{seed}",
        ).build(world)
        exit_ids = [e.id for e in level_spec.exits]
        all_exits = frozenset(exit_ids) or frozenset(
            e.id for e in world.levels[0].exits
        )
        for archetype, count in _archetype_counts(n_agents):
            if count <= 0:
                continue
            sim.spawn(archetype, count, all_exits, llm_alias=agent_alias, level=level)

    _assign_realistic_exit_knowledge(sim, world, level_spec)

    origin = _hazard_origin(world, level)
    timeline = [
        Timestep(
            t,
            smoke=(t == smoke_tick),
            hazard_origin=origin if t == smoke_tick else None,
        )
        for t in range(0, ticks + 1)
    ]
    return sim, timeline


class Broadcaster:
    """Diffuse les trames aux clients connectés et traite leurs commandes."""

    def __init__(
        self,
        sim: Simulation,
        *,
        available_worlds: list[dict[str, Any]] | None = None,
        can_switch_world: bool = False,
        switch_queue: asyncio.Queue[tuple[Any, dict[str, Any]]] | None = None,
        saved_dir: Path | str = DEFAULT_SAVED_DIR,
    ) -> None:
        self._sim = sim
        self.clients: set[Any] = set()
        self.connected = asyncio.Event()
        self._last: dict[str, Any] = {}
        self._last_snapshot: dict[str, Any] | None = None
        self.available_worlds: list[dict[str, Any]] | None = (
            available_worlds if available_worlds is not None else discover_worlds()
        )
        self.can_switch_world = can_switch_world or (switch_queue is not None)
        self._switch_queue = switch_queue
        self.saved_dir: Path = Path(saved_dir)

        self._paused: bool = False
        self._speed: float = 1.0
        self._recorded_frames: list[dict[str, Any]] = []
        self._replay_active: bool = False
        self._replay_hello: dict[str, Any] | None = None
        self._replay_world: dict[str, Any] | None = None

    @property
    def sim(self) -> Simulation:
        return self._sim

    @sim.setter
    def sim(self, value: Simulation) -> None:
        self._sim = value
        self._last_snapshot = None

    @property
    def paused(self) -> bool:
        return self._paused

    def set_paused(self, value: bool) -> None:
        self._paused = bool(value)

    @property
    def speed(self) -> float:
        return self._speed

    def set_speed(self, value: float) -> None:
        self._speed = clamp_speed(value)

    @property
    def replay_active(self) -> bool:
        return self._replay_active

    @property
    def recorded_frames(self) -> list[dict[str, Any]]:
        return self._recorded_frames

    @property
    def active_run_id(self) -> str:
        if self._replay_active and self._replay_hello is not None:
            return str(self._replay_hello.get("run_id") or self._sim.run_id)
        return self._sim.run_id

    @property
    def policy_name(self) -> str:
        pol = getattr(self._sim, "policy", "rules")
        return getattr(pol, "value", str(pol))

    def world(self) -> Any:
        assert self._sim.world is not None, "simulation non construite (build)"
        return self._sim.world

    def _active_level(self) -> str | None:
        if self._sim.scene.instances and self._sim.scene.navgraph is not None:
            first_inst = next(iter(self._sim.scene.instances.values()))
            level = self._sim.scene.navgraph.level_of_space(first_inst.space_id)
            if level is not None:
                return level
        w = self.world()
        if w.levels:
            return str(w.levels[0].id)
        return None

    def reset_recording(self, *, seed_hello: bool = False) -> None:
        """Réinitialise l'enregistrement du run actif."""
        self._recorded_frames = []
        self._last_snapshot = None
        if seed_hello:
            self._recorded_frames.append(self.current_hello_frame(replay=False))

    def enter_replay(
        self,
        replay_hello: dict[str, Any],
        replay_world: dict[str, Any],
        frames: list[dict[str, Any]],
    ) -> None:
        """Bascule l'état du diffuseur en mode rejeu de session."""
        self._replay_active = True
        self._replay_hello = dict(replay_hello)
        self._replay_world = dict(replay_world)
        self._recorded_frames = list(frames)
        self._last_snapshot = None

    def exit_replay(self) -> None:
        """Quitte le mode rejeu pour revenir au flux simulé."""
        self._replay_active = False
        self._replay_hello = None
        self._replay_world = None

    def current_hello_frame(
        self,
        *,
        replay: bool | None = None,
        level_override: str | None = None,
    ) -> dict[str, Any]:
        is_replay = self._replay_active if replay is None else bool(replay)
        sessions = self.list_saved_sessions()
        if is_replay and self._replay_hello is not None:
            frame = dict(self._replay_hello)
            caps = list(frame.get("capabilities") or ["snapshot", "event", "agent_dossier", "inject"])
            for cap in ("switch_world", "pause", "restart", "save_session", "replay_session"):
                if cap not in caps and (cap != "switch_world" or self.can_switch_world):
                    caps.append(cap)
            frame["v"] = PROTOCOL_VERSION
            frame["type"] = "hello"
            frame["paused"] = self._paused
            frame["speed"] = self._speed
            frame["replay"] = True
            frame["saved_sessions"] = sessions
            if self.available_worlds is not None:
                frame["available_worlds"] = self.available_worlds
            frame["capabilities"] = caps
            frame.setdefault(
                "tick_seconds", float(getattr(self._sim, "tick_seconds", 0.6))
            )
            return frame

        return hello_frame(
            self.sim.run_id,
            self.world(),
            world_hash(self.world()),
            nd_agents=len(self.sim.scene.instances),
            level=level_override or self._active_level(),
            available_worlds=self.available_worlds,
            policy=self.policy_name,
            can_switch_world=self.can_switch_world,
            saved_sessions=sessions,
            paused=self._paused,
            speed=self._speed,
            replay=is_replay,
            can_playback=True,
            tick_seconds=self.sim.tick_seconds,
        )

    def current_world_frame(self) -> dict[str, Any]:
        if self._replay_active and self._replay_world is not None:
            return self._replay_world
        return world_frame(self.world(), world_hash(self.world()))

    def list_saved_sessions(self) -> list[dict[str, Any]]:
        """Retourne les métadonnées des sessions enregistrées dans ``saved_dir``."""
        index_path = self.saved_dir / "index.json"
        if not index_path.is_file():
            return []
        try:
            raw = json.loads(index_path.read_text(encoding="utf-8"))
        except Exception:
            return []
        if not isinstance(raw, list):
            return []
        valid: list[dict[str, Any]] = []
        for entry in raw:
            if not isinstance(entry, dict):
                continue
            sid = str(entry.get("id") or "")
            fname = str(entry.get("file") or f"{sid}.jsonl")
            candidate = self.saved_dir / Path(fname).name
            if sid and candidate.is_file():
                valid.append(entry)
        return valid

    def resolve_session_path(self, session_id: str) -> Path | None:
        """Résout de manière sûre le fichier JSONL d'une session sauvegardée."""
        if not _is_safe_session_id(session_id):
            return None
        for entry in self.list_saved_sessions():
            if str(entry.get("id")) == session_id:
                fname = Path(str(entry.get("file") or f"{session_id}.jsonl")).name
                p = self.saved_dir / fname
                if p.is_file():
                    return p
        fallback = self.saved_dir / f"{session_id}.jsonl"
        return fallback if fallback.is_file() else None

    def load_session_frames(self, session_id: str) -> tuple[Path, list[dict[str, Any]]]:
        """Charge toutes les trames JSON d'une session sauvegardée."""
        path = self.resolve_session_path(session_id)
        if path is None:
            raise FileNotFoundError(f"session introuvable : {session_id!r}")
        frames: list[dict[str, Any]] = []
        for line in path.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if not stripped:
                continue
            obj = json.loads(stripped)
            if isinstance(obj, dict):
                frames.append(obj)
        if not frames:
            raise ValueError(f"session vide : {session_id!r}")
        return path, frames

    def save_current_session(
        self,
        name: str | None = None,
    ) -> tuple[dict[str, Any], list[dict[str, Any]]]:
        """Sauvegarde ``_recorded_frames`` dans ``saved_dir/<session_id>.jsonl`` et ``index.json``."""
        self.saved_dir.mkdir(parents=True, exist_ok=True)

        frames_to_save: list[dict[str, Any]] = [
            f for f in self._recorded_frames if str(f.get("type", "")) not in _NON_RECORDED_TYPES
        ]
        has_hello = any(f.get("type") == "hello" for f in frames_to_save)
        has_world = any(f.get("type") == "world" for f in frames_to_save)
        prefix: list[dict[str, Any]] = []
        if not has_hello:
            h = dict(self.current_hello_frame(replay=False))
            h["replay"] = False
            prefix.append(h)
        if not has_world:
            prefix.append(self.current_world_frame())
        if prefix:
            frames_to_save = [*prefix, *frames_to_save]

        rec_hello = next((f for f in frames_to_save if f.get("type") == "hello"), {})
        rec_world = next((f for f in frames_to_save if f.get("type") == "world"), {})
        rec_end = next((f for f in reversed(frames_to_save) if f.get("type") == "end"), None)
        snapshots = [f for f in frames_to_save if f.get("type") == "snapshot"]
        crowds = [f for f in frames_to_save if f.get("type") == "crowd"]

        world_info = rec_hello.get("world")
        world_id = str(
            rec_world.get("world_id")
            or (world_info.get("id") if isinstance(world_info, dict) else None)
            or self.world().id
        )
        level_id = str(rec_hello.get("level") or self._active_level() or "L0")
        policy_str = str(rec_hello.get("policy") or self.policy_name)

        max_snap_agents = max(
            (
                len(f["agents"])
                for f in snapshots
                if isinstance(f.get("agents"), dict)
            ),
            default=0,
        )
        total_agents_val = int(
            rec_hello.get("agents")
            or max_snap_agents
            or len(self.sim.scene.instances)
        )

        end_summary = rec_end.get("summary") if isinstance(rec_end, dict) else None
        if isinstance(end_summary, dict) and end_summary.get("ticks") is not None:
            ticks_val = int(end_summary["ticks"])
        elif snapshots:
            max_tick = max(int(f.get("tick") or f.get("t_trait") or 0) for f in snapshots)
            ticks_val = max_tick if max_tick > 0 else len(snapshots)
        else:
            ticks_val = int(self.sim.scene.tick)

        evac_candidates: list[int] = [
            len({str(f.get("agent")) for f in frames_to_save if f.get("type") == "evacuated" and f.get("agent")})
        ]
        if isinstance(end_summary, dict) and end_summary.get("evacuated") is not None:
            evac_candidates.append(int(end_summary["evacuated"]))
        for cf in crowds:
            if cf.get("I3") is not None:
                evac_candidates.append(int(cf["I3"]))
        if not self._replay_active:
            evac_candidates.append(len(self.sim._evacuated))
        evacuated_val = max(evac_candidates, default=0)

        peak_density_val = round(
            max(
                (float(cf["I5"]) for cf in crowds if cf.get("I5") is not None),
                default=0.0,
            ),
            3,
        )

        now = datetime.now(UTC)
        saved_at = now.strftime("%Y-%m-%dT%H:%M:%SZ")
        stamp = now.strftime("%Y%m%d_%H%M%S")
        base_id = f"{_slugify(world_id)}_{_slugify(level_id.lower())}_{_slugify(policy_str)}_{stamp}"
        session_id = base_id
        suffix = 2
        while (self.saved_dir / f"{session_id}.jsonl").exists():
            session_id = f"{base_id}_{suffix}"
            suffix += 1

        world_title = WORLD_META.get(world_id, (world_id.replace("_", " ").title(), ""))[0]
        clean_name = (name or "").strip()
        session_label = clean_name or f"{world_title} ({level_id}) — {policy_str} · {now.strftime('%H:%M:%S')}"
        filename = f"{session_id}.jsonl"

        jsonl_content = "\n".join(json.dumps(f, ensure_ascii=False) for f in frames_to_save) + "\n"
        _atomic_write_text(self.saved_dir / filename, jsonl_content)

        meta: dict[str, Any] = {
            "id": session_id,
            "name": session_label,
            "world_id": world_id,
            "level": level_id,
            "policy": policy_str,
            "saved_at": saved_at,
            "ticks": ticks_val,
            "evacuated": evacuated_val,
            "total_agents": total_agents_val,
            "peak_density": peak_density_val,
            "file": filename,
        }

        existing = [s for s in self.list_saved_sessions() if str(s.get("id")) != session_id]
        all_sessions = [meta, *existing]
        _atomic_write_text(
            self.saved_dir / "index.json",
            json.dumps(all_sessions, ensure_ascii=False, indent=2) + "\n",
        )
        return meta, all_sessions

    async def send(self, websocket: Any, frame: dict[str, Any]) -> None:
        await websocket.send(json.dumps(frame, ensure_ascii=False))

    async def broadcast(self, frame: dict[str, Any], *, record: bool = True) -> None:
        ftype = str(frame.get("type", ""))
        self._last = frame
        if ftype == "snapshot":
            self._last_snapshot = frame
        if record and not self._replay_active and ftype not in _NON_RECORDED_TYPES:
            self._recorded_frames.append(frame)
        if not self.clients:
            return
        dead = []
        for ws in self.clients:
            try:
                await self.send(ws, frame)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self.clients.discard(ws)

    async def _reply_and_broadcast(self, websocket: Any, frame: dict[str, Any]) -> None:
        await self.broadcast(frame, record=False)
        if websocket not in self.clients:
            await self.send(websocket, frame)

    def last_frame(self) -> dict[str, Any]:
        """Dernière trame diffusée (utile au client qui se connecte en cours)."""
        return self._last

    def _agent_named(self, name: str) -> Agent | None:
        """Retourne l'agent du run courant portant ce nom (ex. ``A19``)."""
        for inst in self._sim.scene.instances.values():
            if inst.agent.name == name:
                return inst.agent
        return None

    @staticmethod
    def _agent_current_value(agent: Agent) -> dict[str, Any] | None:
        """Valeur courante de l'agent : intention (dernière décision) et croyances."""
        value: dict[str, Any] = {}
        decision = agent._last_decision
        if decision is not None:
            value["intention"] = {
                "action": decision.action.value,
                "target": decision.target,
            }
        if agent.knowledge.beliefs:
            value["beliefs"] = {
                key: {"confidence": b.confidence, "source": b.source.value}
                for key, b in sorted(agent.knowledge.beliefs.items())
            }
        return value or None

    @staticmethod
    def _metric_current_value(
        recorded: list[dict[str, Any]], metric: str
    ) -> int | float | None:
        """Dernière valeur connue d'une métrique de foule, depuis une trame crowd réelle."""
        for frame in reversed(recorded):
            if str(frame.get("type")) == "crowd" and frame.get(metric) is not None:
                return frame.get(metric)
        return None

    def _relevant_agent_frames(
        self, recorded: list[dict[str, Any]], name: str
    ) -> list[dict[str, Any]]:
        """Trames enregistrées qui concernent l'agent, plus le snapshot courant."""
        relevant: list[dict[str, Any]] = []
        for frame in recorded:
            ftype = str(frame.get("type", ""))
            if ftype not in {"decision", "evacuated", "message"}:
                continue
            emitter = str(frame.get("agent") or frame.get("emitter") or "")
            if emitter == name:
                relevant.append(frame)
        if self._last_snapshot is not None:
            relevant.append(self._last_snapshot)
        relevant.sort(key=lambda f: int(f.get("seq") or 0))
        return relevant

    async def _handle_trace(self, websocket: Any, msg: dict[str, Any]) -> None:
        """Commande WS ``trace`` : chaîne causale d'un agent ou d'une métrique.

        Construite uniquement à partir des trames réellement enregistrées
        (``self._recorded_frames``) : aucune donnée n'est inventée.
        """
        run_id = self.active_run_id
        target_agent = msg.get("agent")
        target_metric = msg.get("metric")

        if target_agent is None and target_metric is None:
            await self.send(
                websocket,
                error_frame(
                    run_id,
                    "missing_parameter",
                    "paramètre 'agent' ou 'metric' requis",
                ),
            )
            return

        recorded = list(self._recorded_frames)
        value: Any

        if target_agent is not None:
            name = str(target_agent).strip()
            agent = self._agent_named(name)
            if agent is None:
                await self.send(
                    websocket,
                    error_frame(
                        run_id,
                        "agent_not_found",
                        f"agent inconnu : {name!r}",
                    ),
                )
                return
            relevant = self._relevant_agent_frames(recorded, name)
            value = self._agent_current_value(agent)
            target: dict[str, Any] = {"kind": "agent", "id": name}
        else:
            metric = str(target_metric).strip()
            if metric not in TRACE_METRICS:
                await self.send(
                    websocket,
                    error_frame(
                        run_id,
                        "metric_not_found",
                        f"métrique inconnue : {metric!r}",
                    ),
                )
                return
            relevant = [
                f
                for f in recorded
                if str(f.get("type", "")) in TRACE_METRIC_FRAME_TYPES
            ]
            relevant.sort(key=lambda f: int(f.get("seq") or 0))
            value = self._metric_current_value(recorded, metric)
            target = {"kind": "metric", "id": metric}

        truncated = len(relevant) > TRACE_CHAIN_LIMIT
        if truncated:
            relevant = relevant[-TRACE_CHAIN_LIMIT:]
        chain = [
            {
                "seq": int(f.get("seq") or 0),
                "tick": int(f.get("t_trait") or f.get("t_prod") or 0),
                "type": str(f.get("type", "event")),
                "summary": _trace_summary(f),
            }
            for f in relevant
        ]
        await self.send(
            websocket,
            {
                "v": PROTOCOL_VERSION,
                "type": "trace",
                "run_id": run_id,
                "tick": int(getattr(self.sim.scene, "tick", 0) or 0),
                "target": target,
                "value": value,
                "chain": chain,
                "truncated": truncated,
            },
        )

    async def handler(self, websocket: Any) -> None:
        self.clients.add(websocket)
        self.connected.set()
        await self.send(websocket, self.current_hello_frame())
        # un client qui arrive en cours de run reçoit la géométrie et le dernier
        # instantané (pas de trou d'affichage), puis le flux à partir de maintenant.
        await self.send(websocket, self.current_world_frame())
        if self._last_snapshot is not None:
            await self.send(websocket, self._last_snapshot)
        try:
            async for raw in websocket:
                try:
                    msg = json.loads(raw)
                except (TypeError, ValueError):
                    await self.send(
                        websocket,
                        error_frame(self.active_run_id, "bad_json", "trame invalide"),
                    )
                    continue
                if not isinstance(msg, dict):
                    await self.send(
                        websocket,
                        error_frame(self.active_run_id, "bad_json", "objet JSON attendu"),
                    )
                    continue
                await self._command(websocket, msg)
        finally:
            self.clients.discard(websocket)

    async def _command(self, websocket: Any, msg: dict[str, Any]) -> None:
        t = msg.get("type")
        if t == "hello":
            await self.send(websocket, self.current_hello_frame())
        elif t == "inject":
            payload = {k: v for k, v in msg.items() if k != "type"}
            self.sim.submit(payload)
            await self.send(websocket, {
                "v": PROTOCOL_VERSION,
                "type": "ack",
                "run_id": self.active_run_id,
                "queued": payload,
                "at_tick": self.sim.scene.tick + 1,
            })
        elif t in ("agent", "agent_dossier"):
            name = str(msg.get("agent", ""))
            dossier = agent_dossier(self.sim, name)
            if not dossier:
                await self.send(websocket, error_frame(
                    self.active_run_id, "agent_not_found", f"agent inconnu : {name!r}",
                ))
            else:
                await self.send(websocket, dossier)
        elif t == "trace":
            await self._handle_trace(websocket, msg)
        elif t == "pause":
            self._paused = True
            await self._reply_and_broadcast(websocket, playback_frame(True, self._speed))
        elif t == "resume":
            self._paused = False
            await self._reply_and_broadcast(websocket, playback_frame(False, self._speed))
        elif t == "set_speed":
            try:
                self._speed = clamp_speed(msg.get("speed"))
            except (TypeError, ValueError):
                await self.send(websocket, error_frame(
                    self.active_run_id, "invalid_speed", "paramètre 'speed' invalide",
                ))
                return
            await self._reply_and_broadcast(websocket, playback_frame(self._paused, self._speed))
        elif t == "restart":
            if self._switch_queue is None:
                await self.send(websocket, error_frame(
                    self.active_run_id, "restart_unsupported", "restart non supporté",
                ))
                return
            await self._switch_queue.put((websocket, {"type": "restart"}))
        elif t == "save_session":
            raw_name = msg.get("name")
            label = str(raw_name) if raw_name is not None else None
            try:
                meta, all_sessions = self.save_current_session(name=label)
            except Exception as exc:
                await self.send(websocket, error_frame(
                    self.active_run_id, "save_session_failed", str(exc),
                ))
                return
            await self._reply_and_broadcast(websocket, {
                "v": PROTOCOL_VERSION,
                "type": "session_saved",
                "session": meta,
                "saved_sessions": all_sessions,
            })
        elif t == "list_sessions":
            await self.send(websocket, {
                "v": PROTOCOL_VERSION,
                "type": "sessions_list",
                "sessions": self.list_saved_sessions(),
            })
        elif t == "replay_session":
            session_id = str(msg.get("session_id") or msg.get("id") or "").strip()
            if not session_id:
                await self.send(websocket, error_frame(
                    self.active_run_id, "missing_parameter", "paramètre 'session_id' manquant",
                ))
                return
            if self._switch_queue is None:
                await self.send(websocket, error_frame(
                    self.active_run_id, "replay_session_unsupported", "replay_session non supporté",
                ))
                return
            if self.resolve_session_path(session_id) is None:
                await self.send(websocket, error_frame(
                    self.active_run_id, "session_not_found", f"session introuvable : {session_id!r}",
                ))
                return
            await self._switch_queue.put((
                websocket,
                {"type": "replay_session", "session_id": session_id},
            ))
        elif t == "switch_world":
            world_id = msg.get("world") or msg.get("world_id")
            if not world_id:
                await self.send(websocket, error_frame(
                    self.active_run_id, "missing_parameter", "paramètre 'world' manquant"
                ))
                return
            if self._switch_queue is None:
                await self.send(websocket, error_frame(
                    self.active_run_id, "switch_world_unsupported", "switch_world non supporté"
                ))
                return
            await self._switch_queue.put((websocket, msg))
        else:
            await self.send(websocket, error_frame(
                self.active_run_id, "unknown_command", f"commande inconnue : {t!r}",
            ))


def _group_replay_batches(
    frames: list[dict[str, Any]],
) -> tuple[list[list[dict[str, Any]]], dict[str, Any] | None]:
    """Regroupe les trames d'une session par tick afin de cadencer le rejeu."""
    batches: list[list[dict[str, Any]]] = []
    current_batch: list[dict[str, Any]] = []
    current_tick: int | None = None
    saved_end: dict[str, Any] | None = None

    for frame in frames:
        ftype = str(frame.get("type", ""))
        if ftype == "end":
            saved_end = frame
            continue
        raw_tick = frame.get("tick") if frame.get("tick") is not None else frame.get("t_trait")
        frame_tick = int(raw_tick) if isinstance(raw_tick, (int, float)) else None
        if frame_tick is not None and current_tick is not None and frame_tick != current_tick:
            if current_batch:
                batches.append(current_batch)
            current_batch = [frame]
            current_tick = frame_tick
        else:
            current_batch.append(frame)
            if frame_tick is not None and current_tick is None:
                current_tick = frame_tick

    if current_batch:
        batches.append(current_batch)
    return batches, saved_end


async def serve_simulation(
    sim: Simulation,
    timesteps: list[Any],
    *,
    host: str = "127.0.0.1",
    port: int = 8766,
    tick_ms: float = 0.0,
    wait_client: bool = False,
    hold_s: float = 1.5,
    keep_alive: bool = False,
    world_builder: Callable[..., tuple[Simulation, list[Any]]] | None = None,
    saved_dir: Path | str = DEFAULT_SAVED_DIR,
) -> None:
    """Sert un run en direct : une trame par événement, cadencée par tick."""
    from websockets.asyncio.server import serve

    switch_queue: asyncio.Queue[tuple[Any, dict[str, Any]]] = asyncio.Queue()
    available = discover_worlds()

    broadcaster = Broadcaster(
        sim,
        available_worlds=available,
        can_switch_world=True,
        switch_queue=switch_queue,
        saved_dir=saved_dir,
    )

    current_sim = sim
    current_timesteps = timesteps
    current_world_spec = str(broadcaster.world().id)
    current_level = broadcaster._active_level() or "L0"
    current_n_agents = len(sim.scene.instances)
    current_policy = broadcaster.policy_name
    current_ticks = max(
        (int(getattr(ts, "tick", idx)) for idx, ts in enumerate(timesteps)),
        default=60,
    )
    current_seed = int(getattr(sim, "seed", 7))
    current_tick_seconds = float(getattr(sim, "tick_seconds", 0.6))

    async def _wait_if_paused() -> None:
        while broadcaster.paused:
            await asyncio.sleep(0.05)

    async def _sleep_tick() -> None:
        if tick_ms <= 0:
            await asyncio.sleep(0)
            return
        remaining = (tick_ms / 1000.0) / max(MIN_SPEED, broadcaster.speed)
        while remaining > 0:
            chunk = min(0.05, remaining)
            await asyncio.sleep(chunk)
            remaining -= chunk
            while broadcaster.paused:
                await asyncio.sleep(0.05)

    async def run_sim_loop(s: Simulation, steps: list[Any]) -> None:
        cursor = 0
        first_tick: int | None = None
        it = iter(s.iter_ticks(steps))
        while True:
            await _wait_if_paused()
            try:
                tick = next(it)
            except StopIteration:
                break
            if first_tick is None:
                first_tick = tick
            envelopes = getattr(s.bus, "envelopes", [])
            while cursor < len(envelopes):
                await broadcaster.broadcast(frame_for(envelopes[cursor]))
                cursor += 1
            await _sleep_tick()
        await _wait_if_paused()
        summary = {
            "ticks": s.scene.tick - (first_tick or 0),
            "decisions": len(s.log.rows),
            "evacuated": len(s._evacuated),
            "incidents": dict(sorted(s.incidents.items())),
        }
        await broadcaster.broadcast(end_frame(s.run_id, summary))

    async def run_replay_loop(replay_run_id: str, frames: list[dict[str, Any]]) -> None:
        batches, saved_end = _group_replay_batches(frames)
        for batch in batches:
            await _wait_if_paused()
            for frame in batch:
                await broadcaster.broadcast(frame, record=False)
            await _sleep_tick()
        await _wait_if_paused()
        if saved_end is not None:
            end_out = dict(saved_end)
            end_out.setdefault("v", PROTOCOL_VERSION)
            end_out["type"] = "end"
            end_out.setdefault("run_id", replay_run_id)
            await broadcaster.broadcast(end_out, record=False)
        else:
            snapshots = [f for f in frames if f.get("type") == "snapshot"]
            decisions = [f for f in frames if f.get("type") == "decision"]
            evacuated = len({
                str(f.get("agent"))
                for f in frames
                if f.get("type") == "evacuated" and f.get("agent")
            })
            await broadcaster.broadcast(
                end_frame(
                    replay_run_id,
                    {
                        "ticks": len(snapshots),
                        "decisions": len(decisions),
                        "evacuated": evacuated,
                        "incidents": {},
                        "replay": True,
                    },
                ),
                record=False,
            )

    async with serve(broadcaster.handler, host, port):
        print(f"ws://{host}:{port} — run {current_sim.run_id}")
        broadcaster.reset_recording(seed_hello=True)
        await broadcaster.broadcast(world_frame(broadcaster.world(), world_hash(broadcaster.world())))
        if wait_client:
            await broadcaster.connected.wait()

        sim_task: asyncio.Task[None] = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
        pending_cmd: tuple[Any, dict[str, Any]] | None = None

        while True:
            if pending_cmd is not None:
                ws, cmd = pending_cmd
                pending_cmd = None
                got_switch = True
            else:
                switch_waiter: asyncio.Task[tuple[Any, dict[str, Any]]] = asyncio.create_task(
                    switch_queue.get()
                )
                done, _ = await asyncio.wait(
                    [sim_task, switch_waiter],
                    return_when=asyncio.FIRST_COMPLETED,
                )
                got_switch = switch_waiter in done
                if got_switch:
                    ws, cmd = switch_waiter.result()
                else:
                    switch_waiter.cancel()
                    with contextlib.suppress(asyncio.CancelledError):
                        await switch_waiter

            if got_switch:
                if not sim_task.done():
                    sim_task.cancel()
                    with contextlib.suppress(asyncio.CancelledError):
                        await sim_task
                elif sim_task.exception() is not None:
                    pass

                cmd_type = str(cmd.get("type") or "switch_world")

                if cmd_type == "replay_session":
                    session_id = str(cmd.get("session_id") or "")
                    try:
                        _, loaded_frames = broadcaster.load_session_frames(session_id)
                    except Exception as exc:
                        await broadcaster.send(ws, error_frame(
                            broadcaster.active_run_id, "replay_session_failed", str(exc),
                        ))
                        sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
                        continue

                    saved_hello = next((f for f in loaded_frames if f.get("type") == "hello"), None)
                    saved_world = next((f for f in loaded_frames if f.get("type") == "world"), None)
                    if saved_world is None:
                        saved_world = world_frame(broadcaster.world(), world_hash(broadcaster.world()))
                    replay_run_id = str(
                        (saved_hello or {}).get("run_id") or f"replay_{session_id}"
                    )
                    base_hello = (
                        dict(saved_hello)
                        if saved_hello is not None
                        else broadcaster.current_hello_frame(replay=True)
                    )
                    base_hello["run_id"] = replay_run_id
                    broadcaster.set_paused(False)
                    broadcaster.enter_replay(base_hello, saved_world, loaded_frames)

                    ack_replay: dict[str, Any] = {
                        "v": PROTOCOL_VERSION,
                        "type": "ack",
                        "run_id": replay_run_id,
                        "queued": {
                            "kind": "replay_session",
                            "session_id": session_id,
                        },
                    }
                    await broadcaster.broadcast(ack_replay, record=False)
                    await broadcaster.broadcast(
                        broadcaster.current_hello_frame(replay=True),
                        record=False,
                    )
                    await broadcaster.broadcast(saved_world, record=False)

                    stream_frames = [
                        f
                        for f in loaded_frames
                        if str(f.get("type", "")) not in ("hello", "world", *_NON_RECORDED_TYPES)
                    ]
                    sim_task = asyncio.create_task(run_replay_loop(replay_run_id, stream_frames))
                    continue

                if cmd_type == "restart":
                    world_id = current_world_spec
                    req_level = current_level
                    n_agents_val = current_n_agents
                    policy_arg = current_policy
                    req_seed = current_seed + 1
                else:
                    world_id = str(cmd.get("world") or cmd.get("world_id"))
                    req_level = str(cmd.get("level") or "L0")
                    req_agents = cmd.get("agents")
                    req_policy = cmd.get("policy")
                    n_agents_val = int(req_agents) if req_agents is not None else current_n_agents
                    policy_arg = (
                        str(req_policy)
                        if req_policy is not None
                        else current_policy
                    )
                    req_seed = current_seed

                try:
                    if world_builder is not None:
                        new_sim, new_steps = world_builder(
                            world_spec=world_id,
                            level=req_level,
                            n_agents=n_agents_val,
                            policy=policy_arg,
                        )
                    else:
                        new_sim, new_steps = build_simulation(
                            world_spec=world_id,
                            level=req_level,
                            n_agents=n_agents_val,
                            policy=policy_arg,
                            ticks=current_ticks,
                            tick_seconds=current_tick_seconds,
                            seed=req_seed,
                        )
                except Exception as exc:
                    err_code = "restart_failed" if cmd_type == "restart" else "switch_world_failed"
                    await broadcaster.send(ws, error_frame(
                        broadcaster.active_run_id, err_code, str(exc),
                    ))
                    sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
                    continue

                current_sim = new_sim
                current_timesteps = new_steps
                current_seed = req_seed
                broadcaster.sim = new_sim
                broadcaster.set_paused(False)
                broadcaster.exit_replay()

                nw = broadcaster.world()
                nw_hash = world_hash(nw)
                active_lvl = broadcaster._active_level() or req_level or "L0"
                current_world_spec = str(nw.id)
                current_level = active_lvl
                current_n_agents = len(new_sim.scene.instances)
                current_policy = broadcaster.policy_name
                broadcaster.reset_recording(seed_hello=False)

                ack = {
                    "v": PROTOCOL_VERSION,
                    "type": "ack",
                    "run_id": new_sim.run_id,
                    "queued": {
                        "kind": "restart" if cmd_type == "restart" else "switch_world",
                        "world": world_id if cmd_type != "restart" else current_world_spec,
                        "level": active_lvl,
                    },
                }
                await broadcaster.broadcast(ack, record=False)
                await broadcaster.broadcast(
                    broadcaster.current_hello_frame(replay=False, level_override=active_lvl)
                )
                await broadcaster.broadcast(world_frame(nw, nw_hash))

                sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
            else:
                if keep_alive:
                    pending_cmd = await switch_queue.get()
                    continue
                if hold_s > 0:
                    loop = asyncio.get_running_loop()
                    deadline = loop.time() + hold_s
                    restarted = False
                    while True:
                        now = loop.time()
                        if now >= deadline and not broadcaster.clients:
                            break
                        wait_timeout = max(0.05, deadline - now) if now < deadline else 0.1
                        try:
                            pending_cmd = await asyncio.wait_for(
                                switch_queue.get(), timeout=wait_timeout
                            )
                            restarted = True
                            break
                        except TimeoutError:
                            continue
                    if restarted:
                        continue
                break


__all__ = [
    "DEFAULT_SAVED_DIR",
    "DEFAULT_SMOKE_TICK",
    "DEFAULT_WORLD",
    "MAX_SPEED",
    "MIN_SPEED",
    "POLICIES",
    "Broadcaster",
    "build_simulation",
    "clamp_speed",
    "discover_worlds",
    "load_world",
    "serve_simulation",
]
