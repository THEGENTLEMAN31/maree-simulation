"""P4.2 — le contrat front, de bout en bout, sur un vrai socket.

Les tests de `test_api.py` vérifient les **fonctions** de trame : c'est utile
et ça ne prouve pas qu'un client reçoit quelque chose. Ici, on démarre le
serveur pour de vrai sur un port local, on s'y connecte avec un client
WebSocket, et on exige la séquence complète :

    world → hello → … → end

plus une injection (qui doit être appliquée au tick suivant et renvoyée en
écho) et un dossier d'agent (étiqueté `measured` / `derived` / `generated`).

C'est le test qui aurait attrapé les deux défauts de la v2 : la trame `end`
perdue dans la fermeture de socket, et le client qui repasse « connecté »
après `end`.
"""

from __future__ import annotations

import asyncio
import json
from pathlib import Path

import numpy as np

from maree.v3.adapters.physics import JuPedSimCrowd
from maree.v3.api.frames import world_frame
from maree.v3.api.server import discover_worlds, serve_simulation
from maree.v3.core.ports import PolicyName
from maree.v3.sim.journal import world_hash
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.world.loader import load
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.sample import sample_worldspec
from maree.v3.world.simartifact import build_sim_artifact

PORT = 8897
PORT_MALL = 8898
PORT_SWITCH = 8899
PORT_SWITCH_4PACK = 8900
MALL_PATH = Path("configs/world/mall_aubel.yaml")
MUSEUM_PATH = Path("configs/world/museum_aubel.yaml")
STATION_PATH = Path("configs/world/station_aubel.yaml")
CONFERENCE_PATH = Path("configs/world/conference_aubel.yaml")
ALL_WORLD_PATHS = (MALL_PATH, MUSEUM_PATH, STATION_PATH, CONFERENCE_PATH)


def _run() -> None:
    async def scenario() -> list[dict[str, object]]:
        world = sample_worldspec()
        graph = NavigationGraph(world)
        art = build_sim_artifact(world, graph, np.random.default_rng(5), spawn_per_space=3)
        physics = JuPedSimCrowd(
            walkable=art.levels["L0"].walkable,
            exits={e.id: e.segment for e in world.level("L0").exits},
            seed=5,
        )
        sim = Simulation(
            seed=5, policy=PolicyName.RULES, run_id="e2e_ws", speaking=True,
            physics=physics, physics_steps_per_tick=20,
        ).build(world)
        sim.spawn("visiteur", 4, frozenset({"A", "B"}))
        steps = [Timestep(1), Timestep(4, smoke=True), Timestep(8)]

        server = asyncio.create_task(
            serve_simulation(
                sim, steps, port=PORT, tick_ms=5.0, wait_client=True, hold_s=0.2
            )
        )
        await asyncio.sleep(0.3)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        async with connect(f"ws://127.0.0.1:{PORT}") as ws:
            # 1) l'injection part **avant** le premier tick perçu
            await ws.send(json.dumps({"type": "inject", "kind": "smoke"}))
            # 2) un dossier d'agent
            await ws.send(json.dumps({"type": "agent", "agent": "A01"}))
            # 3) on lit jusqu'à `end`
            while True:
                raw = await asyncio.wait_for(ws.recv(), timeout=20)
                frame = json.loads(raw)
                frames.append(frame)
                if frame.get("type") == "end":
                    break
        await asyncio.wait_for(server, timeout=10)
        return frames

    frames = asyncio.run(scenario())
    types = [f["type"] for f in frames]
    assert "world" in types, types
    assert "hello" in types, types
    assert "snapshot" in types, types
    assert types[-1] == "end", types[-3:]
    # la trame end porte un résumé lisible
    end = frames[-1]
    assert isinstance(end.get("summary"), dict)
    # l'injection a été acceptée (ack) et journalisée en écho (event/control)
    assert any(f["type"] == "ack" for f in frames), types
    # le dossier d'agent est étiqueté
    dossier = [f for f in frames if f.get("type") == "agent_dossier"]
    assert dossier, "le dossier doit arriver"
    labels = dossier[0]["labels"]
    assert labels["measured"]["agent"] == "A01"
    assert set(labels) == {"measured", "derived", "generated"}
    # et la parole / les indicateurs passent par le contrat
    assert any(f["type"] == "crowd" for f in frames), "indicator.crowd doit être diffusé"


def test_le_flux_complet_est_conforme_au_contrat() -> None:
    _run()


def test_mall_aubel_l0_ws_e2e() -> None:
    async def scenario() -> list[dict[str, object]]:
        world = load(MALL_PATH)
        graph = NavigationGraph(world)
        art = build_sim_artifact(world, graph, np.random.default_rng(7), spawn_per_space=6)
        physics = JuPedSimCrowd(
            walkable=art.levels["L0"].walkable,
            exits={e.id: e.segment for e in world.level("L0").exits},
            seed=7,
        )
        sim = Simulation(
            seed=7,
            policy=PolicyName.RULES,
            run_id="e2e_mall_l0",
            speaking=True,
            physics=physics,
            physics_steps_per_tick=40,
            tick_seconds=2.0,
        ).build(world)
        sim.spawn("visiteur", 33, frozenset({"A"}), level="L0")
        sim.spawn("habitue", 12, frozenset({"A", "B", "C"}), level="L0")
        sim.spawn("famille", 9, frozenset({"A"}), level="L0")
        sim.spawn("agent_de_securite", 6, frozenset({"A", "B", "C"}), level="L0")
        steps = [Timestep(t) for t in range(0, 10)]

        server = asyncio.create_task(
            serve_simulation(
                sim, steps, port=PORT_MALL, tick_ms=5.0, wait_client=True, hold_s=0.2
            )
        )
        await asyncio.sleep(0.3)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        async with connect(f"ws://127.0.0.1:{PORT_MALL}") as ws:
            await ws.send(
                json.dumps({"type": "inject", "kind": "smoke", "origin": [23.0, 7.0], "radius": 8.0})
            )
            await ws.send(json.dumps({"type": "inject", "kind": "close_exit", "exit": "A"}))
            await ws.send(json.dumps({"type": "agent", "agent": "A01"}))
            while True:
                raw = await asyncio.wait_for(ws.recv(), timeout=20)
                frame = json.loads(raw)
                frames.append(frame)
                if frame.get("type") == "end":
                    break
        await asyncio.wait_for(server, timeout=10)
        return frames

    frames = asyncio.run(scenario())
    types = [f["type"] for f in frames]
    assert types[-1] == "end", types[-3:]
    assert isinstance(frames[-1].get("summary"), dict)

    hellos = [f for f in frames if f.get("type") == "hello"]
    assert hellos, types
    assert hellos[0]["level"] == "L0"
    assert hellos[0]["world"]["id"] == "mall_aubel"
    assert hellos[0]["agents"] == 60

    worlds = [f for f in frames if f.get("type") == "world"]
    assert worlds and worlds[0]["world_id"] == "mall_aubel"

    snapshots = [f for f in frames if f.get("type") == "snapshot"]
    assert snapshots and isinstance(snapshots[0]["agents"], dict) and snapshots[0]["agents"]

    acks = [f for f in frames if f.get("type") == "ack"]
    assert len(acks) >= 2

    hazards = [f for f in frames if f.get("type") == "hazard"]
    smoke_hazards = [h for h in hazards if h.get("source") == "smoke"]
    assert smoke_hazards, hazards
    assert smoke_hazards[0]["origin"] == [23.0, 7.0]
    assert smoke_hazards[0]["radius"] == 8.0

    exit_hazards = [h for h in hazards if h.get("source") == "exit_closed"]
    assert exit_hazards and exit_hazards[0]["exit"] == "A"

    dossiers = [f for f in frames if f.get("type") == "agent_dossier"]
    assert dossiers and dossiers[0]["labels"]["measured"]["agent"] == "A01"
    assert any(f.get("type") == "crowd" for f in frames)


def test_injection_position_fallback_et_alias_exit_closed() -> None:
    world = load(MALL_PATH)
    sim = Simulation(seed=3, policy=PolicyName.RULES, run_id="inject_alias").build(world)
    sim.spawn("visiteur", 2, frozenset({"A", "B", "C"}), level="L0")
    sim.submit({"kind": "smoke", "position": [12.5, 4.0]})
    sim.submit({"kind": "exit_closed", "exit": "B"})
    sim.run([Timestep(0), Timestep(1)])

    smoke_envs = [e for e in sim.bus.published("world.smoke")]
    assert len(smoke_envs) == 1
    assert smoke_envs[0].data["origin"] == [12.5, 4.0]
    assert smoke_envs[0].data["radius"] == 8.0

    closed_envs = [e for e in sim.bus.published("world.exit_closed")]
    assert len(closed_envs) == 1
    assert closed_envs[0].data["exit"] == "B"


def test_v3_serve_build_simulation_mall_l0_et_l1() -> None:
    import sys

    sys.path.insert(0, str(Path("scripts").resolve()))
    import v3_serve

    sim_l0, tl_l0 = v3_serve.build_simulation(level="L0", ticks=12)
    assert len(sim_l0.scene.instances) == 60
    assert len(tl_l0) == 13
    assert tl_l0[8].smoke is True
    assert tl_l0[8].hazard_origin == (23.0, 7.0)

    sim_l1, tl_l1 = v3_serve.build_simulation(level="L1", ticks=12)
    assert len(sim_l1.scene.instances) == 60
    assert tl_l1[8].hazard_origin == (9.0, 8.0)
    assert sim_l1.scene.navgraph is not None
    levels = {
        sim_l1.scene.navgraph.level_of_space(inst.space_id)
        for inst in sim_l1.scene.instances.values()
    }
    assert levels == {"L1"}


def test_museum_aubel_loads_validates_and_spawns_60_agents_cleanly() -> None:
    world = load(MUSEUM_PATH)
    assert world.id == "museum_aubel"
    assert len(world.levels) == 1
    lvl = world.level("L0")
    assert len(lvl.spaces) == 3
    assert set(s.id for s in lvl.spaces) == {"S_ENTREE", "S_GALERIE", "S_ROTONDE"}
    assert [e.id for e in lvl.exits] == ["A", "B", "C"]
    assert [e.width for e in lvl.exits] == [5.0, 2.5, 1.5]

    graph = NavigationGraph(world)
    art = build_sim_artifact(world, graph, np.random.default_rng(11), spawn_per_space=6)
    physics = JuPedSimCrowd(
        walkable=art.levels["L0"].walkable,
        exits={e.id: e.segment for e in lvl.exits},
        seed=11,
    )
    sim = Simulation(
        seed=11,
        policy=PolicyName.RULES,
        run_id="e2e_museum",
        speaking=True,
        physics=physics,
        physics_steps_per_tick=40,
        tick_seconds=2.0,
    ).build(world)

    sim.spawn("visiteur", 30, frozenset({"A"}), level="L0")
    sim.spawn("habitue", 15, frozenset({"A", "B", "C"}), level="L0")
    sim.spawn("famille", 9, frozenset({"A"}), level="L0")
    sim.spawn("agent_de_securite", 6, frozenset({"A", "B", "C"}), level="L0")

    assert len(sim.scene.instances) == 60
    assert len(physics.positions()) == 60

    sim.run([Timestep(0), Timestep(1), Timestep(2)])
    assert len(physics.positions()) <= 60


def test_world_frame_structure_enrichie_avec_geometrie_complete() -> None:
    for path in ALL_WORLD_PATHS:
        w = load(path)
        frame = world_frame(w, world_hash(w))
        assert frame["type"] == "world"
        assert frame["world_id"] == w.id
        assert len(frame["levels"]) == len(w.levels)

        for lv_frame, lv_spec in zip(frame["levels"], w.levels, strict=True):
            assert lv_frame["id"] == lv_spec.id
            assert lv_frame["elevation"] == lv_spec.elevation
            assert lv_frame["height"] == lv_spec.height
            assert isinstance(lv_frame["outline"], list) and len(lv_frame["outline"]) >= 3
            assert isinstance(lv_frame["holes"], list)
            assert isinstance(lv_frame["obstacles"], list)
            assert isinstance(lv_frame["spaces"], list)
            assert isinstance(lv_frame["exits"], list)
            assert isinstance(lv_frame["hazards"], list)

            for ob in lv_frame["obstacles"]:
                assert "id" in ob and "polygon" in ob and "height" in ob
            for ex in lv_frame["exits"]:
                assert "id" in ex and "segment" in ex and "width" in ex
            for sp in lv_frame["spaces"]:
                assert "id" in sp and "kind" in sp and "polygon" in sp
            for hz in lv_frame["hazards"]:
                assert "id" in hz and "position" in hz


def test_discover_worlds_finds_all_4_yaml_worlds_and_hall_3() -> None:
    discovered = discover_worlds()
    by_id = {w["id"]: w for w in discovered}
    expected_ids = {
        "mall_aubel",
        "museum_aubel",
        "station_aubel",
        "conference_aubel",
        "hall_3",
    }
    assert expected_ids.issubset(by_id.keys()), by_id.keys()

    assert by_id["mall_aubel"]["levels"] == ["L0", "L1"]
    assert by_id["mall_aubel"]["dimensions"] == [48.0, 32.0]
    assert by_id["museum_aubel"]["dimensions"] == [44.0, 28.0]
    assert by_id["station_aubel"]["dimensions"] == [52.0, 26.0]
    assert by_id["conference_aubel"]["dimensions"] == [46.0, 30.0]

    for wid in ("mall_aubel", "museum_aubel", "station_aubel", "conference_aubel"):
        entry = by_id[wid]
        assert entry["title"]
        assert entry["description"]
        assert len(entry["spaces"]) >= 2
        assert len(entry["exits"]) >= 3
        exported = Path("godot/project/assets/world") / f"{wid}.json"
        assert exported.is_file(), f"Missing exported Godot JSON: {exported}"
        payload = json.loads(exported.read_text(encoding="utf-8"))
        assert payload["id"] == wid
        assert [lv["id"] for lv in payload["levels"]] == entry["levels"]


def test_station_and_conference_aubel_spawn_60_agents_cleanly() -> None:
    station = load(STATION_PATH)
    assert station.id == "station_aubel"
    lv_st = station.level("L0")
    assert {s.id for s in lv_st.spaces} == {
        "S_CONCOURSE",
        "S_PORTIQUES",
        "S_QUAI_SUD",
        "S_QUAI_NORD",
    }
    assert [(e.id, e.width) for e in lv_st.exits] == [
        ("A", 5.5),
        ("B", 3.0),
        ("C", 2.0),
        ("D", 1.8),
    ]
    assert [h.id for h in station.hazards] == ["F_QUAI"]

    conference = load(CONFERENCE_PATH)
    assert conference.id == "conference_aubel"
    lv_cf = conference.level("L0")
    assert {s.id for s in lv_cf.spaces} == {
        "S_FOYER",
        "S_AUDITORIUM",
        "S_COULOIR",
    }
    assert [(e.id, e.width) for e in lv_cf.exits] == [
        ("A", 6.0),
        ("B", 3.0),
        ("C", 2.0),
        ("D", 2.5),
    ]
    assert [h.id for h in conference.hazards] == ["F_SCENE"]

    for idx, world in enumerate((station, conference), start=13):
        lvl = world.level("L0")
        graph = NavigationGraph(world)
        art = build_sim_artifact(world, graph, np.random.default_rng(idx), spawn_per_space=6)
        physics = JuPedSimCrowd(
            walkable=art.levels["L0"].walkable,
            exits={e.id: e.segment for e in lvl.exits},
            seed=idx,
        )
        sim = Simulation(
            seed=idx,
            policy=PolicyName.RULES,
            run_id=f"e2e_{world.id}",
            speaking=True,
            physics=physics,
            physics_steps_per_tick=40,
            tick_seconds=2.0,
        ).build(world)
        all_exits = frozenset(e.id for e in lvl.exits)
        sim.spawn("visiteur", 33, frozenset({"A"}), level="L0")
        sim.spawn("habitue", 12, all_exits, level="L0")
        sim.spawn("famille", 9, frozenset({"A"}), level="L0")
        sim.spawn("agent_de_securite", 6, all_exits, level="L0")
        assert len(sim.scene.instances) == 60
        assert len(physics.positions()) == 60
        sim.run([Timestep(0), Timestep(1), Timestep(2)])
        assert len(physics.positions()) <= 60


def test_live_ws_switch_world_mall_to_museum() -> None:
    async def scenario() -> list[dict[str, object]]:
        world_mall = load(MALL_PATH)
        graph_mall = NavigationGraph(world_mall)
        art_mall = build_sim_artifact(world_mall, graph_mall, np.random.default_rng(7), spawn_per_space=6)
        physics_mall = JuPedSimCrowd(
            walkable=art_mall.levels["L0"].walkable,
            exits={e.id: e.segment for e in world_mall.level("L0").exits},
            seed=7,
        )
        sim_mall = Simulation(
            seed=7,
            policy=PolicyName.RULES,
            run_id="e2e_mall_switch",
            speaking=True,
            physics=physics_mall,
            physics_steps_per_tick=40,
            tick_seconds=2.0,
        ).build(world_mall)
        sim_mall.spawn("visiteur", 4, frozenset({"A"}), level="L0")
        steps_mall = [Timestep(t) for t in range(0, 10)]

        server = asyncio.create_task(
            serve_simulation(
                sim_mall,
                steps_mall,
                port=PORT_SWITCH,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.3,
            )
        )
        await asyncio.sleep(0.3)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        async with connect(f"ws://127.0.0.1:{PORT_SWITCH}") as ws:
            # 1. Read initial frames (hello, world)
            first_raw = await asyncio.wait_for(ws.recv(), timeout=10)
            first_frame = json.loads(first_raw)
            frames.append(first_frame)
            assert first_frame.get("type") == "hello"
            assert first_frame["world"]["id"] == "mall_aubel"
            assert "switch_world" in first_frame["capabilities"]
            assert isinstance(first_frame.get("available_worlds"), list)
            avail_ids = [w["id"] for w in first_frame["available_worlds"]]
            assert "mall_aubel" in avail_ids
            assert "museum_aubel" in avail_ids

            second_raw = await asyncio.wait_for(ws.recv(), timeout=10)
            second_frame = json.loads(second_raw)
            frames.append(second_frame)
            assert second_frame.get("type") == "world"
            assert second_frame["world_id"] == "mall_aubel"

            # 2. Issue switch_world command to museum_aubel
            await ws.send(json.dumps({
                "type": "switch_world",
                "world": "museum_aubel",
                "level": "L0",
                "agents": 60,
                "policy": "rules",
            }))

            # 3. Read subsequent frames until end of new simulation
            while True:
                raw = await asyncio.wait_for(ws.recv(), timeout=20)
                frame = json.loads(raw)
                frames.append(frame)
                if frame.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=15)
        return frames

    frames = asyncio.run(scenario())
    types = [f["type"] for f in frames]

    acks = [f for f in frames if f.get("type") == "ack" and f.get("queued", {}).get("kind") == "switch_world"]
    assert len(acks) >= 1, f"Expected ack for switch_world, got types: {types}"
    assert acks[0]["queued"]["world"] == "museum_aubel"
    assert acks[0]["queued"]["level"] == "L0"

    museum_hellos = [
        f for f in frames if f.get("type") == "hello" and f.get("world", {}).get("id") == "museum_aubel"
    ]
    assert len(museum_hellos) >= 1, f"Expected new hello for museum_aubel, got {frames}"
    assert museum_hellos[0]["agents"] == 60

    museum_worlds = [f for f in frames if f.get("type") == "world" and f.get("world_id") == "museum_aubel"]
    assert len(museum_worlds) >= 1
    assert museum_worlds[0]["levels"][0]["id"] == "L0"
    assert set(s["id"] for s in museum_worlds[0]["levels"][0]["spaces"]) == {
        "S_ENTREE", "S_GALERIE", "S_ROTONDE"
    }

    snapshots = [f for f in frames if f.get("type") == "snapshot"]
    assert len(snapshots) >= 1
    assert any(len(s.get("agents", {})) == 60 for s in snapshots)

    assert types[-1] == "end"


def test_live_ws_switch_world_station_and_conference() -> None:
    async def scenario() -> list[dict[str, object]]:
        world_mall = load(MALL_PATH)
        graph_mall = NavigationGraph(world_mall)
        art_mall = build_sim_artifact(
            world_mall, graph_mall, np.random.default_rng(7), spawn_per_space=6
        )
        physics_mall = JuPedSimCrowd(
            walkable=art_mall.levels["L0"].walkable,
            exits={e.id: e.segment for e in world_mall.level("L0").exits},
            seed=7,
        )
        sim_mall = Simulation(
            seed=7,
            policy=PolicyName.RULES,
            run_id="e2e_4pack_switch",
            speaking=True,
            physics=physics_mall,
            physics_steps_per_tick=40,
            tick_seconds=2.0,
        ).build(world_mall)
        sim_mall.spawn("visiteur", 4, frozenset({"A"}), level="L0")
        steps_mall = [Timestep(t) for t in range(0, 10)]

        def fast_builder(
            *,
            world_spec: str,
            level: str = "L0",
            n_agents: int = 60,
            policy: str = "rules",
        ) -> tuple[Simulation, list[Timestep]]:
            from maree.v3.api.server import build_simulation

            return build_simulation(
                world_spec=world_spec,
                level=level,
                n_agents=n_agents,
                ticks=6,
                policy=policy,
            )

        server = asyncio.create_task(
            serve_simulation(
                sim_mall,
                steps_mall,
                port=PORT_SWITCH_4PACK,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.4,
                world_builder=fast_builder,
            )
        )
        await asyncio.sleep(0.3)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        async with connect(f"ws://127.0.0.1:{PORT_SWITCH_4PACK}") as ws:
            first_frame = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            frames.append(first_frame)
            assert first_frame.get("type") == "hello"
            avail_ids = {w["id"] for w in first_frame["available_worlds"]}
            assert {
                "mall_aubel",
                "museum_aubel",
                "station_aubel",
                "conference_aubel",
                "hall_3",
            }.issubset(avail_ids)

            second_frame = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            frames.append(second_frame)
            assert second_frame.get("type") == "world"

            # 1) Switch to station_aubel
            await ws.send(
                json.dumps(
                    {
                        "type": "switch_world",
                        "world": "station_aubel",
                        "level": "L0",
                        "agents": 60,
                        "policy": "rules",
                    }
                )
            )
            station_snapshot_seen = False
            while True:
                frame = json.loads(await asyncio.wait_for(ws.recv(), timeout=20))
                frames.append(frame)
                if (
                    frame.get("type") == "snapshot"
                    and str(frame.get("run_id", "")).startswith("serve_station_aubel")
                ):
                    station_snapshot_seen = True
                    break
            assert station_snapshot_seen

            # 2) Switch live from station_aubel -> conference_aubel
            await ws.send(
                json.dumps(
                    {
                        "type": "switch_world",
                        "world": "conference_aubel",
                        "level": "L0",
                        "agents": 60,
                        "policy": "rules",
                    }
                )
            )
            while True:
                frame = json.loads(await asyncio.wait_for(ws.recv(), timeout=20))
                frames.append(frame)
                if (
                    frame.get("type") == "end"
                    and str(frame.get("run_id", "")).startswith("serve_conference_aubel")
                ):
                    break

        await asyncio.wait_for(server, timeout=15)
        return frames

    frames = asyncio.run(scenario())
    acks = [
        f
        for f in frames
        if f.get("type") == "ack" and f.get("queued", {}).get("kind") == "switch_world"
    ]
    assert [a["queued"]["world"] for a in acks] == ["station_aubel", "conference_aubel"]

    station_worlds = [
        f for f in frames if f.get("type") == "world" and f.get("world_id") == "station_aubel"
    ]
    assert station_worlds
    assert {s["id"] for s in station_worlds[0]["levels"][0]["spaces"]} == {
        "S_CONCOURSE",
        "S_PORTIQUES",
        "S_QUAI_SUD",
        "S_QUAI_NORD",
    }
    assert [e["id"] for e in station_worlds[0]["levels"][0]["exits"]] == ["A", "B", "C", "D"]

    conf_worlds = [
        f for f in frames if f.get("type") == "world" and f.get("world_id") == "conference_aubel"
    ]
    assert conf_worlds
    assert {s["id"] for s in conf_worlds[0]["levels"][0]["spaces"]} == {
        "S_FOYER",
        "S_AUDITORIUM",
        "S_COULOIR",
    }
    assert [e["id"] for e in conf_worlds[0]["levels"][0]["exits"]] == ["A", "B", "C", "D"]

    conf_snaps = [
        f
        for f in frames
        if f.get("type") == "snapshot"
        and str(f.get("run_id", "")).startswith("serve_conference_aubel")
    ]
    assert conf_snaps and any(len(s.get("agents", {})) == 60 for s in conf_snaps)


