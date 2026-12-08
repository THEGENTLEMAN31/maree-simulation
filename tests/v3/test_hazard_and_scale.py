"""Tests Option B : multi-foyers feu/fumée, répartition multi-sorties et échelle réelle."""

from __future__ import annotations

import math
from pathlib import Path

import pytest

from maree.v3.agents.agent import make_agent
from maree.v3.api.frames import frame_for
from maree.v3.api.server import build_simulation, discover_worlds
from maree.v3.core.ids import AgentId
from maree.v3.core.ports import PolicyName
from maree.v3.sim.bus import EventEnvelope, MemoryBus
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.sim.scene import ActiveHazard, Scene
from maree.v3.world.loader import load
from maree.v3.world.validate import validate

EXPECTED_SCALES: dict[str, tuple[float, float, float]] = {
    "mall_aubel": (72.0, 48.0, 5.0),
    "museum_aubel": (64.0, 42.0, 5.0),
    "station_aubel": (78.0, 38.0, 5.4),
    "conference_aubel": (68.0, 44.0, 5.5),
    "immeuble_aubel": (52.0, 36.0, 4.2),
}


def test_active_hazard_growth_and_clamping() -> None:
    scene = Scene()
    h = scene.add_hazard(kind="fire", origin=(10.0, 10.0), radius=100.0, intensity=5.0, tick=1)
    assert isinstance(h, ActiveHazard)
    assert h.kind == "fire"
    assert h.radius == 35.0
    assert h.intensity == 3.0
    assert scene.smoke is True
    assert scene.hazard_origin == (10.0, 10.0)

    # Ne croît pas au tick de naissance, croît ensuite jusqu'à 2.2x
    scene.step_hazards(1)
    assert h.radius == 35.0
    scene.step_hazards(2)
    assert h.radius == pytest.approx(35.0 + 0.18 * 3.0)
    for t in range(3, 400):
        scene.step_hazards(t)
    assert h.radius == pytest.approx(35.0 * 2.2)


def test_scene_perception_respects_hazard_radius_and_intensity() -> None:
    scene = Scene()
    near = make_agent(1, "visiteur", known_exits=frozenset({"A"}))
    far = make_agent(2, "visiteur", known_exits=frozenset({"A"}))
    scene.add(near, "S_HALL", (10.0, 10.0))
    scene.add(far, "S_HALL", (55.0, 40.0))
    scene.update_positions({1: (10.0, 10.0), 2: (55.0, 40.0)})

    # Petit foyer localisé de faible intensité : seul l'agent proche le perçoit
    scene.add_hazard(kind="smoke", origin=(12.0, 10.0), radius=4.0, intensity=0.5, tick=0)
    p_near = scene.perception_for(AgentId(1))
    p_far = scene.perception_for(AgentId(2))
    assert p_near.smoke_visible is True
    assert p_near.distance_to_danger == pytest.approx(2.0)
    assert p_far.smoke_visible is False
    assert p_far.distance_to_danger is None

    # Un foyer à forte intensité (>= 2.0) déclenche la perception globale
    scene.tick = 1
    scene.add_hazard(kind="fire", origin=(14.0, 10.0), radius=10.0, intensity=2.5, tick=1)
    p_far_after = scene.perception_for(AgentId(2))
    assert p_far_after.smoke_visible is True
    assert p_far_after.distance_to_danger == pytest.approx(
        math.dist((55.0, 40.0), (14.0, 10.0))
    )


def test_orchestrator_multi_hazard_inject_and_clear() -> None:
    world = load(Path("configs/world/mall_aubel.yaml"))
    bus = MemoryBus()
    sim = Simulation(seed=5, policy=PolicyName.RULES, bus=bus, run_id="multi_haz").build(world)
    sim.spawn("visiteur", 4, frozenset({"A", "B", "C"}), level="L0")

    sim.submit({"kind": "fire", "origin": [15.0, 12.0], "radius": 9.0, "intensity": 1.8})
    sim.submit({"kind": "smoke", "origin": [55.0, 30.0], "radius": 6.0, "intensity": 0.9})
    sim.run([Timestep(0), Timestep(1), Timestep(2)])

    assert len(sim.scene.hazards) == 2
    assert [h.kind for h in sim.scene.hazards] == ["fire", "smoke"]
    # Au tick 2, les deux foyers nés au tick 0 ont grandi pendant 2 ticks
    assert sim.scene.hazards[0].radius > 9.0
    assert sim.scene.hazards[1].radius > 6.0

    fire_envs = [e for e in bus.published("world.hazard") if e.data.get("kind") == "fire"]
    smoke_envs = list(bus.published("world.smoke"))
    assert len(fire_envs) == 1
    assert len(smoke_envs) == 1

    f_fire = frame_for(fire_envs[0])
    assert f_fire["type"] == "hazard"
    assert f_fire["kind"] == "fire"
    assert f_fire["origin"] == [15.0, 12.0]
    assert f_fire["radius"] == 9.0
    assert f_fire["intensity"] == 1.8
    assert isinstance(f_fire["id"], str)
    assert isinstance(f_fire["hazards"], list) and len(f_fire["hazards"]) == 1

    f_smoke = frame_for(smoke_envs[0])
    assert f_smoke["type"] == "hazard"
    assert f_smoke["source"] == "smoke"
    assert f_smoke["kind"] == "smoke"
    assert f_smoke["origin"] == [55.0, 30.0]
    assert len(f_smoke["hazards"]) == 2

    # clear_hazards vide les foyers actifs et émet une trame visible=False
    sim.submit({"kind": "clear_hazards"})
    sim.run([Timestep(3)])
    assert sim.scene.hazards == []
    assert sim.scene.smoke is False
    clear_envs = [
        e for e in bus.published("world.hazard") if e.data.get("kind") == "clear_hazards"
    ]
    assert len(clear_envs) == 1
    f_clear = frame_for(clear_envs[0])
    assert f_clear["type"] == "hazard"
    assert f_clear["visible"] is False
    assert f_clear["hazards"] == []


def test_frame_for_world_hazard_backward_compatible() -> None:
    env = EventEnvelope(
        "r1",
        1,
        "world.smoke",
        2,
        2,
        data={"visible": True, "origin": [10.0, 20.0], "radius": 8.0},
    )
    frame = frame_for(env)
    assert frame["type"] == "hazard"
    assert frame["source"] == "smoke"
    assert frame["kind"] == "smoke"
    assert frame["origin"] == [10.0, 20.0]
    assert frame["radius"] == 8.0


def test_build_simulation_distributes_visitor_exits_realistically() -> None:
    sim, timeline = build_simulation(
        world_spec="mall_aubel",
        level="L0",
        n_agents=60,
        ticks=14,
        seed=7,
        smoke_tick=2,
    )
    visitors = [
        inst.agent
        for inst in sim.scene.instances.values()
        if inst.agent.archetype in ("visiteur", "famille")
    ]
    assert len(visitors) >= 35
    # Les visiteurs ne sont plus tous forcés sur la seule sortie A
    known_union = set().union(*(a.known_exits for a in visitors))
    assert {"A", "B", "C"}.issubset(known_union)
    only_a = sum(1 for a in visitors if a.known_exits == frozenset({"A"}))
    assert only_a < len(visitors) * 0.6

    # En évacuation, la foule utilise réellement plusieurs sorties
    sim.run(timeline)
    chosen_exits = {
        r.target for r in sim.log.rows if r.action.startswith("évacuer") and r.target
    }
    assert len(chosen_exits) >= 3, f"sorties utilisées : {chosen_exits}"


@pytest.mark.parametrize("world_id,expected", list(EXPECTED_SCALES.items()))
def test_aubel_venues_real_world_scale_and_wide_portals(
    world_id: str, expected: tuple[float, float, float]
) -> None:
    exp_w, exp_h, exp_ceil = expected
    world = load(Path("configs/world") / f"{world_id}.yaml")
    assert validate(world) == []

    lv0 = world.levels[0]
    xs = [p[0] for p in lv0.outline]
    ys = [p[1] for p in lv0.outline]
    assert max(xs) - min(xs) == pytest.approx(exp_w)
    assert max(ys) - min(ys) == pytest.approx(exp_h)

    for lv in world.levels:
        assert 4.2 <= lv.height <= 5.5
        assert lv.height == pytest.approx(exp_ceil)
        for portal in lv.portals:
            assert portal.width >= 3.0, f"{world_id}/{lv.id}/{portal.id} trop étroit ({portal.width} m)"

    discovered = {w["id"]: w for w in discover_worlds()}
    assert discovered[world_id]["dimensions"] == [exp_w, exp_h]


def test_immeuble_aubel_is_real_r_plus_3_multi_story_building() -> None:
    world = load(Path("configs/world/immeuble_aubel.yaml"))
    assert validate(world) == []
    assert [lv.id for lv in world.levels] == ["L0", "L1", "L2", "L3"]
    assert [lv.elevation for lv in world.levels] == [0.0, 4.2, 8.4, 12.6]
    # Aucune sortie extérieure flottante sur L1–L3 : évacuation par la cage d'escalier
    assert [e.id for e in world.level("L0").exits] == ["A", "B", "C"]
    for upper in ("L1", "L2", "L3"):
        assert world.level(upper).exits == ()
    assert len(world.vertical) == 3
    assert [(v.from_level, v.to_level) for v in world.vertical] == [
        ("L0", "L1"),
        ("L1", "L2"),
        ("L2", "L3"),
    ]


def test_nan_and_inf_hazard_origin_rejected_cleanly() -> None:
    world = load(Path("configs/world/mall_aubel.yaml"))
    sim = Simulation(seed=3, policy=PolicyName.RULES, run_id="nan_guard").build(world)
    sim.spawn("visiteur", 2, frozenset({"A", "B", "C"}), level="L0")
    sim.submit({"kind": "smoke", "origin": [float("nan"), 10.0], "radius": 8.0})
    sim.submit({"kind": "fire", "origin": [float("inf"), float("-inf")], "intensity": 1.5})
    sim.run([Timestep(0), Timestep(1)])
    for h in sim.scene.hazards:
        assert math.isfinite(h.origin[0]) and math.isfinite(h.origin[1])


def test_immeuble_aubel_multilevel_spawn_stairwell_descent_and_evacuation() -> None:
    sim, timeline = build_simulation(
        world_spec="immeuble_aubel",
        level="L0",
        n_agents=40,
        ticks=55,
        tick_seconds=1.5,
        seed=7,
        smoke_tick=1,
    )
    assert sim.scene.navgraph is not None
    initial_levels: dict[int, str] = {}
    for aid, inst in sim.scene.instances.items():
        lvl = sim.scene.navgraph.level_of_space(inst.space_id)
        assert lvl is not None
        initial_levels[aid.uid] = lvl

    # Les 4 étages L0, L1, L2, L3 sont réellement peuplés au départ
    assert set(initial_levels.values()) == {"L0", "L1", "L2", "L3"}
    upper_uids = {uid for uid, lvl in initial_levels.items() if lvl != "L0"}
    assert len(upper_uids) >= 20

    sim.run(timeline)

    # Les snapshots portent `levels` par agent (et frame_for le propage)
    snaps = list(sim.bus.published("world.snapshot"))
    assert snaps
    first_snap_frame = frame_for(snaps[0])
    assert isinstance(first_snap_frame.get("levels"), dict)
    assert set(first_snap_frame["levels"].values()) == {"L0", "L1", "L2", "L3"}

    # Des occupants des étages supérieurs descendent par l'escalier et évacuent par L0
    evacuated_upper = upper_uids & sim._evacuated
    assert len(evacuated_upper) >= 5, (
        f"occupants d'étage évacués : {len(evacuated_upper)}/{len(upper_uids)}"
    )
