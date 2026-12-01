"""api.server — le serveur de trames WebSocket (P4).

Il ne contient **aucune logique de simulation** : il lit le bus (journal
diffusé) et envoie les trames du contrat. Deux sens :

- **serveur → client** : ``hello``, ``world``, ``decision``, ``snapshot``,
  ``hazard``, ``message``, ``evacuated``, ``indicators``, ``incident``,
  ``event`` (tout ce qui n'a pas de trame dédiée), puis ``end`` ;
- **client → serveur** : ``inject`` (fumée, annonce, message), ``agent``
  (dossier étiqueté), ``switch_world``, ``hello`` (renégociation).

L'injection n'est appliquée qu'au **tick suivant** (file du moteur) : tous les
agents perçoivent le même instant (convention v2 conservée).
"""

from __future__ import annotations

import asyncio
import contextlib
import json
from collections.abc import Callable
from pathlib import Path
from typing import Any

import numpy as np

from maree.v3.adapters.physics import JuPedSimCrowd
from maree.v3.api.dossier import agent_dossier
from maree.v3.api.frames import (
    PROTOCOL_VERSION,
    end_frame,
    error_frame,
    frame_for,
    hello_frame,
    world_frame,
)
from maree.v3.core.ports import PolicyName
from maree.v3.sim.journal import world_hash
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.world.generate import build
from maree.v3.world.loader import load
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.simartifact import build_sim_artifact
from maree.v3.world.worldspec import Point, WorldSpec

POLICIES: dict[str, PolicyName] = {
    "rules": PolicyName.RULES,
    "hybrid": PolicyName.HYBRID,
    "llm": PolicyName.LLM,
}
DEFAULT_WORLD = "configs/world/mall_aubel.yaml"
DEFAULT_SMOKE_TICK = 8


WORLD_META: dict[str, tuple[str, str]] = {
    "mall_aubel": (
        "Mall Aubel",
        "Centre commercial sur 2 niveaux avec atrium central et escalators (48×32 m)",
    ),
    "museum_aubel": (
        "Musée Aubel",
        "Musée d'art de plain-pied avec galerie centrale en goulot et rotonde (44×28 m)",
    ),
    "station_aubel": (
        "Gare / Métro Aubel",
        "Hall de transit multimodal avec ligne de portiques et quais nord/sud (52×26 m)",
    ),
    "conference_aubel": (
        "Centre de Conférences Aubel",
        "Foyer vitré, grand auditorium avec scène/gradins et galerie latérale (46×30 m)",
    ),
    "hall_3": (
        "Hall de Référence",
        "Plan synthétique de validation à trois issues",
    ),
}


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


def build_simulation(
    *,
    world_spec: str = DEFAULT_WORLD,
    level: str = "L0",
    n_agents: int = 60,
    ticks: int = 60,
    tick_seconds: float = 2.0,
    policy: str | PolicyName = "rules",
    seed: int = 7,
    smoke_tick: int = DEFAULT_SMOKE_TICK,
) -> tuple[Simulation, list[Timestep]]:
    """Construit une simulation et sa timeline d'événements pour le serveur."""
    world = load_world(world_spec)
    level_ids = [lv.id for lv in world.levels]
    if level not in level_ids:
        level = level_ids[0] if level_ids else "L0"
    level_spec = world.level(level)
    phys = _physics(world, level, seed)
    steps_per_tick = max(1, round(tick_seconds / phys.dt))

    pol: PolicyName = (
        POLICIES.get(str(policy), PolicyName.RULES)
        if isinstance(policy, str)
        else (policy if isinstance(policy, PolicyName) else PolicyName.RULES)
    )
    pol_str = getattr(pol, "value", str(pol))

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
    all_exits = frozenset(exit_ids)
    main_exits = frozenset({exit_ids[0]}) if exit_ids else all_exits
    for archetype, count in _archetype_counts(n_agents):
        if count <= 0:
            continue
        known = all_exits if archetype in ("habitue", "agent_de_securite") else main_exits
        sim.spawn(archetype, count, known, level=level)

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

    @property
    def sim(self) -> Simulation:
        return self._sim

    @sim.setter
    def sim(self, value: Simulation) -> None:
        self._sim = value
        self._last_snapshot = None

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

    async def send(self, websocket: Any, frame: dict[str, Any]) -> None:
        await websocket.send(json.dumps(frame, ensure_ascii=False))

    async def broadcast(self, frame: dict[str, Any]) -> None:
        self._last = frame
        if frame.get("type") == "snapshot":
            self._last_snapshot = frame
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

    def last_frame(self) -> dict[str, Any]:
        """Dernière trame diffusée (utile au client qui se connecte en cours)."""
        return self._last

    async def handler(self, websocket: Any) -> None:
        self.clients.add(websocket)
        self.connected.set()
        await self.send(websocket, hello_frame(
            self.sim.run_id, self.world(), world_hash(self.world()),
            nd_agents=len(self.sim.scene.instances),
            level=self._active_level(),
            available_worlds=self.available_worlds,
            policy=self.policy_name,
            can_switch_world=self.can_switch_world,
        ))
        # un client qui arrive en cours de run reçoit la géométrie et le dernier
        # instantané (pas de trou d'affichage), puis le flux à partir de maintenant.
        await self.send(websocket, world_frame(self.world(), world_hash(self.world())))
        if self._last_snapshot is not None:
            await self.send(websocket, self._last_snapshot)
        try:
            async for raw in websocket:
                try:
                    msg = json.loads(raw)
                except (TypeError, ValueError):
                    await self.send(websocket, error_frame(self.sim.run_id, "bad_json", "trame invalide"))
                    continue
                await self._command(websocket, msg)
        finally:
            self.clients.discard(websocket)

    async def _command(self, websocket: Any, msg: dict[str, Any]) -> None:
        t = msg.get("type")
        if t == "hello":
            await self.send(websocket, hello_frame(
                self.sim.run_id, self.world(), world_hash(self.world()),
                nd_agents=len(self.sim.scene.instances),
                level=self._active_level(),
                available_worlds=self.available_worlds,
                policy=self.policy_name,
                can_switch_world=self.can_switch_world,
            ))
        elif t == "inject":
            payload = {k: v for k, v in msg.items() if k != "type"}
            self.sim.submit(payload)
            await self.send(websocket, {
                "v": PROTOCOL_VERSION,
                "type": "ack",
                "run_id": self.sim.run_id,
                "queued": payload,
                "at_tick": self.sim.scene.tick + 1,
            })
        elif t in ("agent", "agent_dossier"):
            name = str(msg.get("agent", ""))
            dossier = agent_dossier(self.sim, name)
            if not dossier:
                await self.send(websocket, error_frame(
                    self.sim.run_id, "agent_not_found", f"agent inconnu : {name!r}",
                ))
            else:
                await self.send(websocket, dossier)
        elif t == "switch_world":
            world_id = msg.get("world") or msg.get("world_id")
            if not world_id:
                await self.send(websocket, error_frame(
                    self.sim.run_id, "missing_parameter", "paramètre 'world' manquant"
                ))
                return
            if self._switch_queue is None:
                await self.send(websocket, error_frame(
                    self.sim.run_id, "switch_world_unsupported", "switch_world non supporté"
                ))
                return
            await self._switch_queue.put((websocket, msg))
        else:
            await self.send(websocket, error_frame(
                self.sim.run_id, "unknown_command", f"commande inconnue : {t!r}",
            ))


async def serve_simulation(
    sim: Simulation,
    timesteps: list[Any],
    *,
    host: str = "127.0.0.1",
    port: int = 8766,
    tick_ms: float = 0.0,
    wait_client: bool = False,
    hold_s: float = 1.5,
    world_builder: Callable[..., tuple[Simulation, list[Any]]] | None = None,
) -> None:
    """Sert un run en direct : une trame par événement, cadencée par tick."""
    from websockets.asyncio.server import serve

    switch_queue: asyncio.Queue[tuple[Any, dict[str, Any]]] = asyncio.Queue()
    builder = world_builder or build_simulation
    available = discover_worlds()

    broadcaster = Broadcaster(
        sim,
        available_worlds=available,
        can_switch_world=True,
        switch_queue=switch_queue,
    )

    current_sim = sim
    current_timesteps = timesteps

    async def run_sim_loop(s: Simulation, steps: list[Any]) -> None:
        cursor = 0
        first_tick: int | None = None
        for tick in s.iter_ticks(steps):
            if first_tick is None:
                first_tick = tick
            envelopes = getattr(s.bus, "envelopes", [])
            while cursor < len(envelopes):
                await broadcaster.broadcast(frame_for(envelopes[cursor]))
                cursor += 1
            if tick_ms > 0:
                await asyncio.sleep(tick_ms / 1000.0)
        summary = {
            "ticks": s.scene.tick - (first_tick or 0),
            "decisions": len(s.log.rows),
            "evacuated": len(s._evacuated),
            "incidents": dict(sorted(s.incidents.items())),
        }
        await broadcaster.broadcast(end_frame(s.run_id, summary))

    async with serve(broadcaster.handler, host, port):
        print(f"ws://{host}:{port} — run {current_sim.run_id}")
        await broadcaster.broadcast(world_frame(broadcaster.world(), world_hash(broadcaster.world())))
        if wait_client:
            await broadcaster.connected.wait()

        sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))

        while True:
            switch_waiter: asyncio.Task[tuple[Any, dict[str, Any]]] = asyncio.create_task(
                switch_queue.get()
            )
            done, _ = await asyncio.wait(
                [sim_task, switch_waiter],
                return_when=asyncio.FIRST_COMPLETED,
            )

            if switch_waiter in done:
                ws, cmd = switch_waiter.result()
                if not sim_task.done():
                    sim_task.cancel()
                    with contextlib.suppress(asyncio.CancelledError):
                        await sim_task
                elif sim_task.exception() is not None:
                    pass

                world_id = str(cmd.get("world") or cmd.get("world_id"))
                req_level = cmd.get("level")
                req_agents = cmd.get("agents")
                req_policy = cmd.get("policy")

                policy_arg = (
                    str(req_policy)
                    if req_policy is not None
                    else getattr(current_sim.policy, "value", "rules")
                )
                try:
                    new_sim, new_steps = builder(
                        world_spec=world_id,
                        level=req_level or "L0",
                        n_agents=int(req_agents) if req_agents is not None else len(current_sim.scene.instances),
                        policy=policy_arg,
                    )
                except Exception as exc:
                    await broadcaster.send(ws, error_frame(
                        current_sim.run_id, "switch_world_failed", str(exc)
                    ))
                    sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
                    continue

                current_sim = new_sim
                current_timesteps = new_steps
                broadcaster.sim = new_sim

                active_lvl = req_level or broadcaster._active_level() or "L0"
                ack = {
                    "v": PROTOCOL_VERSION,
                    "type": "ack",
                    "run_id": new_sim.run_id,
                    "queued": {
                        "kind": "switch_world",
                        "world": world_id,
                        "level": active_lvl,
                    },
                }
                await broadcaster.send(ws, ack)

                nw = broadcaster.world()
                nw_hash = world_hash(nw)
                await broadcaster.broadcast(hello_frame(
                    new_sim.run_id,
                    nw,
                    nw_hash,
                    nd_agents=len(new_sim.scene.instances),
                    level=active_lvl,
                    available_worlds=broadcaster.available_worlds,
                    policy=broadcaster.policy_name,
                    can_switch_world=True,
                ))
                await broadcaster.broadcast(world_frame(nw, nw_hash))

                sim_task = asyncio.create_task(run_sim_loop(current_sim, current_timesteps))
            else:
                switch_waiter.cancel()
                with contextlib.suppress(asyncio.CancelledError):
                    await switch_waiter

                if hold_s > 0:
                    try:
                        ws, cmd = await asyncio.wait_for(switch_queue.get(), timeout=hold_s)
                        await switch_queue.put((ws, cmd))
                        continue
                    except TimeoutError:
                        pass
                break


__all__ = [
    "DEFAULT_SMOKE_TICK",
    "DEFAULT_WORLD",
    "POLICIES",
    "Broadcaster",
    "build_simulation",
    "discover_worlds",
    "load_world",
    "serve_simulation",
]
