"""Tests de parité trame WS / WorldSpec et validation JuPedSim des 5 mondes Aubel."""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytest

from maree.v3.adapters.physics import JuPedSimCrowd
from maree.v3.api.frames import world_frame
from maree.v3.api.server import WORLD_META, discover_worlds
from maree.v3.core.ports import PolicyName
from maree.v3.sim.journal import world_hash
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.world.loader import load
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.simartifact import build_sim_artifact
from maree.v3.world.validate import validate

AUBEL_WORLDS = (
    "mall_aubel",
    "museum_aubel",
    "station_aubel",
    "conference_aubel",
    "immeuble_aubel",
)


def test_world_meta_includes_immeuble_aubel() -> None:
    assert "immeuble_aubel" in WORLD_META
    title, desc = WORLD_META["immeuble_aubel"]
    assert title and desc
    by_id = {w["id"]: w for w in discover_worlds()}
    for wid in AUBEL_WORLDS:
        assert wid in by_id
        assert by_id[wid]["title"] == WORLD_META[wid][0]
        assert by_id[wid]["description"] == WORLD_META[wid][1]


@pytest.mark.parametrize("world_id", AUBEL_WORLDS)
def test_world_frame_emits_name_portals_vertical_and_matches_godot_json(world_id: str) -> None:
    world = load(Path("configs/world") / f"{world_id}.yaml")
    frame = world_frame(world, world_hash(world))

    assert frame["type"] == "world"
    assert frame["world_id"] == world_id
    assert isinstance(frame["vertical"], list)
    assert len(frame["vertical"]) == len(world.vertical)

    for v_frame, v_spec in zip(frame["vertical"], world.vertical, strict=True):
        assert v_frame["id"] == v_spec.id
        assert v_frame["kind"] == v_spec.kind
        assert v_frame["from"] == v_spec.from_level
        assert v_frame["to"] == v_spec.to_level
        assert v_frame["width"] == v_spec.width
        assert len(v_frame["polygon"]) >= 3

    for lv_frame, lv_spec in zip(frame["levels"], world.levels, strict=True):
        assert lv_frame["id"] == lv_spec.id
        assert lv_frame["name"] == lv_spec.name
        assert lv_frame["name"] != ""
        assert isinstance(lv_frame["portals"], list)
        assert len(lv_frame["portals"]) == len(lv_spec.portals)
        for p_frame, p_spec in zip(lv_frame["portals"], lv_spec.portals, strict=True):
            assert p_frame == {
                "id": p_spec.id,
                "between": list(p_spec.between),
                "segment": [list(pt) for pt in p_spec.segment],
                "width": p_spec.width,
                "state": p_spec.state,
            }

    godot_json_path = Path("godot/project/assets/world") / f"{world_id}.json"
    assert godot_json_path.is_file()
    godot_data = json.loads(godot_json_path.read_text(encoding="utf-8"))
    assert godot_data["id"] == world_id
    assert godot_data["vertical"] == frame["vertical"]
    assert len(godot_data["levels"]) == len(frame["levels"])
    for g_lv, f_lv in zip(godot_data["levels"], frame["levels"], strict=True):
        assert g_lv["id"] == f_lv["id"]
        assert g_lv["name"] == f_lv["name"]
        assert g_lv["outline"] == f_lv["outline"]
        assert g_lv["portals"] == f_lv["portals"]
        assert g_lv["obstacles"] == f_lv["obstacles"]


@pytest.mark.parametrize("world_id", AUBEL_WORLDS)
def test_aubel_world_validates_and_runs_60_agents_5_ticks_in_jupedsim(world_id: str) -> None:
    world = load(Path("configs/world") / f"{world_id}.yaml")
    assert validate(world) == []

    # Chaque monde dispose de vraies cloisons intérieures (kind: partition)
    total_partitions = sum(
        1 for lv in world.levels for o in lv.obstacles if o.kind == "partition"
    )
    assert total_partitions >= 2, f"{world_id} doit comporter de vraies cloisons intérieures"

    graph = NavigationGraph(world)
    art = build_sim_artifact(world, graph, np.random.default_rng(7), spawn_per_space=6)

    lv0 = world.levels[0]
    walkable = art.levels[lv0.id].walkable
    assert walkable.geom_type == "Polygon"
    assert walkable.is_valid and walkable.area > 100.0

    physics = JuPedSimCrowd(
        walkable=walkable,
        exits={e.id: e.segment for e in lv0.exits},
        seed=7,
    )
    sim = Simulation(
        seed=7,
        policy=PolicyName.RULES,
        physics=physics,
        physics_steps_per_tick=20,
        tick_seconds=1.0,
        speaking=False,
        run_id=f"parity_{world_id}",
    ).build(world)

    exits = frozenset(e.id for e in lv0.exits)
    sim.spawn("visiteur", 60, exits, level=lv0.id)
    assert len(sim.scene.instances) == 60
    assert len(physics.positions()) == 60

    sim.run([Timestep(t, smoke=(t == 1)) for t in range(5)])
    assert len(physics.positions()) <= 60
