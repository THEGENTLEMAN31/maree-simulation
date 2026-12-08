"""sim.scene — l'instant du monde perçu par les agents.

Règle v3 : tous les agents perçoivent le **même instant T** (perception
figée) avant de décider. Le ``Scene`` détient l'état courant du monde
(signaux globaux, messages adressés, positions des agents) et construit la
``Perception`` de chaque agent — bornée par son espace, sa visibilité et son
étage.

Correctif 2026-11-17 (C2) : la perception porte désormais ce que
l'architecture promettait déjà mais ne remplissait pas :

- les **voisins** visibles (les 8 plus proches, ordre déterministe) ;
- la **densité locale** (noyau circulaire de 2 m, même définition que I5) ;
- la **distance au danger** quand l'origine est connue ;
- les **sorties visibles** (distance + ligne de vue, pas de mur);
- un **état qui évolue** (stress, fatigue, co-exposition, visibilité,
  entassement) au lieu d'un ``State()`` neuf à chaque tick.

Aucune cognition ici : on ne calcule que ce que les agents *reçoivent*.
L'état est un fait du corps, pas une décision.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

from maree.v3.agents.agent import Agent
from maree.v3.agents.appraisal import Action
from maree.v3.agents.perception import Message, Perception
from maree.v3.agents.state import State
from maree.v3.core.ids import AgentId, ZoneId
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.worldspec import Point

#: rayon du noyau de densité local (m) — même définition que I5 en v2.
DENSITY_RADIUS = 2.0
#: nombre maximal de voisins transmis à la cognition.
SEEN_LIMIT = 8
#: distance (m) à laquelle on distingue encore une issue sans fumée.
BASE_VISIBILITY = 50.0
#: distance (m) au-delà de laquelle un danger n'est plus « proche ».
DANGER_RANGE = 40.0
#: distance (m) à laquelle on **constate** qu'une issue est fermée.
#: Une porte bloquée ne s'annonce pas : on la voit en s'en approchant (ou une
#: annonce le dit). Sans cette limite, tous les agents apprenaient la fermeture
#: au même tick, même à l'autre bout de la salle — et I6 valait 0 par
#: construction, ce qui ne mesure rien.
CLOSURE_RANGE = 8.0
#: montée/descente maximale du stress par tick.
_STRESS_RATE = 0.25
#: décroissance du stress quand la menace baisse.
_STRESS_RELAX = 0.4
#: fatigue gagnée par mètre parcouru (1 000 m → 1,0 ; un hall se traverse en 40 m).
_FATIGUE_PER_M = 0.0015
#: convergence de la co-exposition vers sa cible (par tick).
_CO_EXPOSURE_RATE = 0.20
#: part de la visibilité perdue à co-exposition maximale.
_CO_VISIBILITY_LOSS = 0.8


#: intensité à partir de laquelle la fumée/l'alarme se diffuse à tout l'étage.
GLOBAL_HAZARD_INTENSITY = 2.0
#: bornes de rayon (m) et d'intensité des foyers actifs.
MIN_HAZARD_RADIUS = 2.0
MAX_HAZARD_RADIUS = 35.0
MIN_HAZARD_INTENSITY = 0.2
MAX_HAZARD_INTENSITY = 3.0
#: croissance du rayon par tick (m / unité d'intensité) et facteur plafond.
HAZARD_GROWTH_PER_TICK = 0.18
HAZARD_MAX_GROWTH_FACTOR = 2.2
#: portée minimale de perception directe d'un foyer (m).
MIN_HAZARD_PERCEIVE_RANGE = 14.0


@dataclass(slots=True)
class ActiveHazard:
    """Un foyer actif (feu ou fumée) avec position, rayon, intensité et étage."""

    id: str
    kind: str
    origin: Point
    radius: float = 8.0
    intensity: float = 1.0
    tick: int = 0
    level: str = "L0"
    initial_radius: float = field(default=-1.0, repr=False)

    def __post_init__(self) -> None:
        if self.initial_radius <= 0.0:
            self.initial_radius = self.radius

    @property
    def max_radius(self) -> float:
        return self.initial_radius * HAZARD_MAX_GROWTH_FACTOR

    def grow(self) -> None:
        """Fait croître doucement le rayon effectif selon l'intensité."""
        self.radius = min(
            self.max_radius,
            self.radius + HAZARD_GROWTH_PER_TICK * self.intensity,
        )

    def perceive_radius(self) -> float:
        """Portée de perception directe du foyer (m)."""
        return max(
            self.radius * (1.2 + 0.6 * self.intensity),
            MIN_HAZARD_PERCEIVE_RANGE,
        )

    def as_dict(self) -> dict[str, object]:
        return {
            "id": self.id,
            "kind": self.kind,
            "origin": [round(self.origin[0], 3), round(self.origin[1], 3)],
            "radius": round(self.radius, 3),
            "intensity": round(self.intensity, 3),
            "tick": self.tick,
            "level": self.level,
        }


@dataclass(slots=True)
class Instance:
    """Un agent dans le monde : sa position (espace) et ce qu'il a reçu."""

    agent: Agent
    space_id: str
    point: Point


@dataclass(slots=True)
class Scene:
    """L'état courant du monde vu comme source de perceptions."""

    tick: int = 0
    announcement: str | None = None
    instances: dict[AgentId, Instance] = field(default_factory=dict)
    #: messages adressés à un agent pour ce tick (vidés après diffusion).
    mails: dict[AgentId, list[Message]] = field(default_factory=dict)
    navgraph: NavigationGraph | None = None
    #: position physique du dernier pas (None ⇒ point de spawn).
    positions: dict[AgentId, Point] = field(default_factory=dict)
    #: foyers actifs (feu ou fumée) — multi-foyers avec rayon et intensité.
    hazards: list[ActiveHazard] = field(default_factory=list)
    #: sorties fermées dans le monde (front perceptible).
    closed_exits: set[str] = field(default_factory=set)
    #: vrai quand un moteur physique alimente les positions (C1).
    physics_active: bool = False
    #: fumée globale sans origine précise (compatibilité ascendante).
    _global_smoke: bool = False
    #: compteur interne d'identifiants de foyers.
    _hazard_seq: int = 0
    #: (tick calculé, état, position) — l'état évolue, il ne se réinitialise pas.
    _states: dict[AgentId, tuple[int, State, Point]] = field(default_factory=dict)
    #: intention de chaque agent en tête de tick (perception figée : on ne lit
    #: jamais une décision prise plus tard dans le même tick).
    _decisions_snapshot: dict[AgentId, tuple[Action, str | None] | None] = field(
        default_factory=dict
    )

    @property
    def smoke(self) -> bool:
        """Vrai dès qu'au moins un foyer ou une fumée globale est actif."""
        return bool(self.hazards) or self._global_smoke

    @smoke.setter
    def smoke(self, value: bool) -> None:
        if value:
            if not self.hazards:
                self._global_smoke = True
        else:
            self.hazards.clear()
            self._global_smoke = False

    @property
    def hazard_origin(self) -> Point | None:
        """Origine du premier foyer actif (compatibilité ascendante)."""
        return self.hazards[0].origin if self.hazards else None

    @hazard_origin.setter
    def hazard_origin(self, value: Point | None) -> None:
        if value is None:
            return
        if self.hazards:
            self.hazards[0].origin = value
        else:
            self.add_hazard(
                kind="smoke",
                origin=value,
                radius=8.0,
                intensity=1.0,
                tick=self.tick,
            )
            self._global_smoke = False

    def add_hazard(
        self,
        *,
        kind: str,
        origin: Point,
        radius: float = 8.0,
        intensity: float = 1.0,
        tick: int | None = None,
        level: str = "L0",
        hazard_id: str | None = None,
    ) -> ActiveHazard:
        """Ajoute un nouveau foyer sans écraser les foyers existants."""
        norm_kind = "fire" if kind == "fire" else "smoke"
        clamped_radius = max(MIN_HAZARD_RADIUS, min(MAX_HAZARD_RADIUS, float(radius)))
        clamped_intensity = max(
            MIN_HAZARD_INTENSITY, min(MAX_HAZARD_INTENSITY, float(intensity))
        )
        self._hazard_seq += 1
        hid = hazard_id or f"{norm_kind}_{self._hazard_seq}"
        hazard = ActiveHazard(
            id=hid,
            kind=norm_kind,
            origin=(float(origin[0]), float(origin[1])),
            radius=clamped_radius,
            intensity=clamped_intensity,
            tick=self.tick if tick is None else tick,
            level=level,
        )
        self.hazards.append(hazard)
        return hazard

    def clear_hazards(self) -> None:
        """Supprime tous les foyers actifs et la fumée globale."""
        self.hazards.clear()
        self._global_smoke = False

    def step_hazards(self, tick: int) -> None:
        """Fait croître doucement chaque foyer né avant ce tick."""
        for hazard in self.hazards:
            if hazard.tick < tick:
                hazard.grow()

    def hazards_payload(self) -> list[dict[str, object]]:
        """Sérialise les foyers actifs pour le bus et les trames client."""
        return [h.as_dict() for h in self.hazards]

    # --- alimentation par le moteur ---
    def add(self, agent: Agent, space_id: str, point: Point) -> None:
        self.instances[agent.uid] = Instance(agent, space_id, point)

    def update_positions(self, positions: dict[int, Point]) -> None:
        """Recopie les positions physiques du dernier pas (source du corps).

        Appelé **en tête de tick**, avant toute perception : tous les agents
        voient donc le même instant. Les agents sortis ne sont plus dans
        ``positions`` ; on garde leur dernière position connue.

        On fige aussi les **intentions** courantes : un agent ne doit pas voir
        la décision qu'un autre vient de prendre plus tard dans le même tick.
        """
        for raw_uid, point in positions.items():
            agent_id = AgentId(raw_uid)
            self.positions[agent_id] = point
            inst = self.instances.get(agent_id)
            if inst is not None:
                inst.point = point
        self._decisions_snapshot = {}
        for agent_id, inst in self.instances.items():
            decision = inst.agent._last_decision
            self._decisions_snapshot[agent_id] = (
                None
                if decision is None
                else (decision.action, decision.target)
            )

    def position_of(self, agent_id: AgentId) -> Point:
        """Position courante (physique si connue, sinon point de spawn)."""
        known = self.positions.get(agent_id)
        if known is not None:
            return known
        return self.instances[agent_id].point

    # --- construction de la perception ---
    def perception_for(self, agent_id: AgentId) -> Perception:
        inst = self.instances[agent_id]
        position = self.position_of(agent_id)
        level = self._level_of(inst.space_id)
        perceived = self._perceived_hazards(position, level)
        smoke_visible = bool(perceived) or self._global_smoke
        distance = self._distance_to_danger(position, perceived)
        state = self._advance_state(agent_id, position, perceived, smoke_visible, distance)
        # le corps reçoit l'état perçu : vitesse, fatigue, visibilité.
        inst.agent.state = state
        seen = self._seen_agents(agent_id, position, state.visibility, level)
        return Perception(
            tick=self.tick,
            zone=ZoneId(inst.space_id),
            state=state,
            smoke_visible=smoke_visible,
            announcement=self.announcement,
            threat=self._threat(position, perceived, smoke_visible),
            distance_to_danger=distance,
            heard=tuple(self.mails.get(agent_id, ())),
            seen_agents=seen,
            exits_visible=self._visible_exits(position, level, state.visibility),
            crowding=state.crowding,
            position=position if self.physics_active else None,
            closed_exits=self._closed_perceived(position, level),
            seen_leaving_elsewhere=self._leaving_elsewhere(agent_id, seen),
        )

    def drain(self, agent_id: AgentId) -> None:
        """Vide la boîte aux lettres de l'agent (les messages ont été lus)."""
        self.mails.pop(agent_id, None)

    def agent_levels(self, exclude: set[int] | None = None) -> dict[str, str]:
        """Étage courant de chaque agent actif (pour les snapshots multi-étages)."""
        return {
            str(aid.uid): self._level_of(inst.space_id)
            for aid, inst in self.instances.items()
            if not exclude or aid.uid not in exclude
        }

    # --- voisins, densité, sorties ---
    def _active_points(self, exclude: AgentId, level: str | None = None) -> list[Point]:
        if level is None and exclude in self.instances:
            level = self._level_of(self.instances[exclude].space_id)
        return [
            self.position_of(other)
            for other in sorted(self.instances, key=lambda a: a.uid)
            if other != exclude
            and (
                level is None
                or self._level_of(self.instances[other].space_id) == level
            )
        ]

    def _seen_agents(
        self,
        agent_id: AgentId,
        position: Point,
        visibility: float,
        level: str | None = None,
    ) -> tuple[AgentId, ...]:
        """Les ``SEEN_LIMIT`` agents les plus proches, à portée de vue (même étage).

        Ordre déterministe (distance, puis ``uid``) : deux runs identiques
        produisent la même liste, et le client peut la rejouer.
        """
        if level is None and agent_id in self.instances:
            level = self._level_of(self.instances[agent_id].space_id)
        ranked: list[tuple[float, int, AgentId]] = []
        for other in self.instances:
            if other == agent_id:
                continue
            if (
                level is not None
                and self._level_of(self.instances[other].space_id) != level
            ):
                continue
            other_pos = self.position_of(other)
            distance = math.dist(position, other_pos)
            if distance <= visibility:
                ranked.append((distance, other.uid, other))
        ranked.sort(key=lambda item: (item[0], item[1]))
        return tuple(other for _dist, _uid, other in ranked[:SEEN_LIMIT])

    def _leaving_elsewhere(
        self, agent_id: AgentId, seen: tuple[AgentId, ...]
    ) -> int:
        """Combien de voisins partent vers une sortie **différente** de la mienne.

        Lecture du snapshot de début de tick : la perception ne dépend pas de
        l'ordre dans lequel les agents décident. C'est ce qui permet de voir
        « six personnes font demi-tour » sans casser la barrière de tick.
        """
        own = self._decisions_snapshot.get(agent_id)
        own_target = own[1] if own is not None else None
        count = 0
        for other in seen:
            decision = self._decisions_snapshot.get(other)
            if decision is None:
                continue
            action, target = decision
            if action is Action.EVACUER and target and target != own_target:
                count += 1
        return count

    def _crowding(self, agent_id: AgentId, position: Point) -> float:
        """Densité locale, noyau circulaire de ``DENSITY_RADIUS`` (pers/m²).

        Même définition que l'indicateur I5 : compter les voisins à moins de
        2 m et diviser par l'aire du disque. Une grille de 1 m saturait à 2
        agents par cellule ; le noyau, lui, varie.
        """
        area = math.pi * DENSITY_RADIUS * DENSITY_RADIUS
        radius_sq = DENSITY_RADIUS * DENSITY_RADIUS
        neighbours = sum(
            1
            for other in self._active_points(agent_id)
            if (other[0] - position[0]) ** 2 + (other[1] - position[1]) ** 2
            <= radius_sq
        )
        return neighbours / area

    def _perceived_hazards(
        self, position: Point, level: str | None = None
    ) -> list[ActiveHazard]:
        """Foyers perçus selon l'étage, le rayon, l'intensité ou la propagation verticale."""
        perceived: list[ActiveHazard] = []
        for h in self.hazards:
            same_floor = level is None or self.navgraph is None or h.level == level
            if same_floor:
                if (
                    h.intensity >= GLOBAL_HAZARD_INTENSITY
                    or math.dist(position, h.origin) <= h.perceive_radius()
                ):
                    perceived.append(h)
            elif h.intensity >= GLOBAL_HAZARD_INTENSITY:
                # À forte intensité, la fumée / l'alarme se propage verticalement
                # par les cages d'escalier vers les autres étages.
                perceived.append(h)
        return perceived

    def _distance_to_danger(
        self,
        position: Point,
        perceived: list[ActiveHazard] | None = None,
    ) -> float | None:
        """Distance au foyer perçu le plus proche, si connu."""
        hazards = self._perceived_hazards(position) if perceived is None else perceived
        if not hazards:
            return None
        return min(math.dist(position, h.origin) for h in hazards)

    def _threat(
        self,
        position: Point,
        perceived: list[ActiveHazard],
        smoke_visible: bool,
    ) -> float:
        """Menace perçue : modulée par distance, rayon, intensité et type (feu/fumée)."""
        if not smoke_visible:
            return 0.0
        if not perceived:
            return 0.6
        best = 0.0
        for h in perceived:
            dist = math.dist(position, h.origin)
            effective_range = max(DANGER_RANGE, h.radius * 2.5)
            proximity = max(0.0, min(1.0, 1.0 - dist / effective_range))
            base = 0.25 + 0.75 * proximity
            scaled = base * (0.75 + 0.25 * h.intensity)
            if h.kind == "fire":
                scaled += 0.08
            best = max(best, min(1.0, scaled))
        return best

    def _level_of(self, space_id: str) -> str:
        if self.navgraph is not None:
            level = self.navgraph.level_of_space(space_id)
            if level is not None:
                return level
        return space_id

    def _visible_exits(
        self, position: Point, level: str, visibility: float
    ) -> frozenset[str]:
        """Sorties à portée de vue **et** sans mur entre l'agent et l'issue."""
        if self.navgraph is None:
            return frozenset()
        try:
            spec = self.navgraph.world.level(level)
        except KeyError:
            return frozenset()
        visible: set[str] = set()
        for exit_spec in spec.exits:
            (x1, y1), (x2, y2) = exit_spec.segment
            midpoint = ((x1 + x2) / 2.0, (y1 + y2) / 2.0)
            if math.dist(position, midpoint) > visibility:
                continue
            if self.navgraph.line_of_sight(position, midpoint, level):
                visible.add(exit_spec.id)
        return frozenset(sorted(visible))

    def _closed_perceived(
        self, position: Point, level: str
    ) -> frozenset[str]:
        """Les fermetures que l'agent **constate** : à portée et sans mur.

        La vérité du monde (`self.closed_exits`) reste globale et journalisée ;
        la perception, elle, est bornée — c'est la règle de C2 appliquée aux
        fermetures. Un agent à l'autre bout de la salle continue donc de viser
        une porte fermée jusqu'à s'en approcher : c'est ce que I6 mesure.
        """
        if not self.closed_exits:
            return frozenset()
        if self.navgraph is None:
            return frozenset(sorted(self.closed_exits))
        try:
            spec = self.navgraph.world.level(level)
        except KeyError:
            return frozenset(sorted(self.closed_exits))
        seen: set[str] = set()
        for exit_spec in spec.exits:
            if exit_spec.id not in self.closed_exits:
                continue
            (x1, y1), (x2, y2) = exit_spec.segment
            midpoint = ((x1 + x2) / 2.0, (y1 + y2) / 2.0)
            if math.dist(position, midpoint) > CLOSURE_RANGE:
                continue
            if self.navgraph.line_of_sight(position, midpoint, level):
                seen.add(exit_spec.id)
        return frozenset(sorted(seen))

    # --- évolution de l'état ---
    def _advance_state(
        self,
        agent_id: AgentId,
        position: Point,
        perceived: list[ActiveHazard],
        smoke_visible: bool,
        distance: float | None,
    ) -> State:
        """Fait évoluer l'état du corps (idempotent dans un même tick)."""
        cached = self._states.get(agent_id)
        if cached is not None and cached[0] == self.tick:
            return cached[1]
        previous = cached[1] if cached is not None else State()
        previous_position = cached[2] if cached is not None else position
        moved = math.dist(previous_position, position)

        crowding = self._crowding(agent_id, position)
        proximity = (
            0.0
            if distance is None
            else max(0.0, min(1.0, 1.0 - distance / DANGER_RANGE))
        )
        max_intensity = max((h.intensity for h in perceived), default=1.0)

        fatigue = min(1.0, previous.fatigue + _FATIGUE_PER_M * moved)
        stress_target = min(
            1.0,
            0.55 * proximity * (0.75 + 0.25 * max_intensity)
            + 0.35 * min(1.0, crowding / 2.0),
        )
        if stress_target >= previous.stress:
            stress = min(stress_target, previous.stress + _STRESS_RATE)
        else:
            stress = max(stress_target, previous.stress - _STRESS_RATE * _STRESS_RELAX)

        if smoke_visible:
            co_target = min(1.0, (0.2 + 0.6 * proximity) * (0.7 + 0.3 * max_intensity))
        else:
            co_target = 0.0
        co_exposure = previous.co_exposure + _CO_EXPOSURE_RATE * (
            co_target - previous.co_exposure
        )
        co_exposure = max(0.0, min(1.0, co_exposure))
        visibility = BASE_VISIBILITY * (1.0 - _CO_VISIBILITY_LOSS * co_exposure)

        state = State(
            stress=stress,
            fatigue=fatigue,
            co_exposure=co_exposure,
            visibility=visibility,
            crowding=crowding,
            injured=previous.injured,
        )
        self._states[agent_id] = (self.tick, state, position)
        return state


__all__ = ["ActiveHazard", "Instance", "Scene"]
