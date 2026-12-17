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
import pytest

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
PORT_PLAYBACK = 8901
PORT_RESTART = 8902
PORT_SESSIONS = 8903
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
    assert sim_l0.tick_seconds == 0.6
    assert sim_l0.physics_steps_per_tick == 12
    assert len(tl_l0) == 13
    assert tl_l0[8].smoke is True
    assert tl_l0[8].hazard_origin == (28.0, 10.0)

    sim_l1, tl_l1 = v3_serve.build_simulation(level="L1", ticks=12)
    assert len(sim_l1.scene.instances) == 60
    assert tl_l1[8].hazard_origin == (14.0, 10.0)
    assert sim_l1.scene.navgraph is not None
    levels = {
        sim_l1.scene.navgraph.level_of_space(inst.space_id)
        for inst in sim_l1.scene.instances.values()
    }
    assert levels == {"L1"}


def test_museum_aubel_loads_validates_and_spawns_60_agents_cleanly() -> None:
    world = load(MUSEUM_PATH)
    assert world.id == "museum_aubel"
    assert [lv.id for lv in world.levels] == ["L0", "L1"]  # R+1
    lvl = world.level("L0")
    assert len(lvl.spaces) == 3
    assert set(s.id for s in lvl.spaces) == {"S_ENTREE", "S_GALERIE", "S_ROTONDE"}
    assert [e.id for e in lvl.exits] == ["A", "B", "C"]
    assert [e.width for e in lvl.exits] == [5.0, 2.5, 1.5]

    # L1 : mezzanine accessible par l'escalier, pas de sortie propre
    l1 = world.level("L1")
    assert l1.elevation == pytest.approx(5.0)
    assert set(s.id for s in l1.spaces) == {"S_GALERIE_HAUTE", "S_CABINET"}
    assert l1.exits == ()
    assert any(v.id == "ST_MAIN" and v.kind == "stair" for v in world.vertical)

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
        "immeuble_aubel",
        "station_aubel",
        "conference_aubel",
        "hall_3",
    }
    assert expected_ids.issubset(by_id.keys()), by_id.keys()
    # rôle : les 3 bâtiments principaux en primary, les autres en legacy
    assert by_id["mall_aubel"]["role"] == "primary"
    assert by_id["museum_aubel"]["role"] == "primary"
    assert by_id["immeuble_aubel"]["role"] == "primary"
    assert by_id["station_aubel"]["role"] == "legacy"
    assert by_id["conference_aubel"]["role"] == "legacy"

    assert by_id["mall_aubel"]["levels"] == ["L0", "L1"]
    assert by_id["mall_aubel"]["dimensions"] == [72.0, 48.0]
    assert by_id["museum_aubel"]["dimensions"] == [64.0, 42.0]
    assert by_id["station_aubel"]["dimensions"] == [78.0, 38.0]
    assert by_id["conference_aubel"]["dimensions"] == [68.0, 44.0]

    for wid in ("mall_aubel", "museum_aubel", "immeuble_aubel", "station_aubel", "conference_aubel"):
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


def test_live_ws_switch_world_station_and_conference(monkeypatch) -> None:
    # les mondes legacy sont hors `available_worlds` par défaut ; on active
    # l'échappatoire pour ce test (ils restent chargeables via switch_world).
    monkeypatch.setenv("MAREE_INCLUDE_LEGACY", "1")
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


def test_live_ws_playback_pause_resume_and_set_speed(tmp_path: Path) -> None:
    async def scenario() -> tuple[list[dict[str, object]], int]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="hall_3",
            level="L0",
            n_agents=8,
            ticks=6,
            policy="rules",
            seed=5,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=PORT_PLAYBACK,
                tick_ms=60.0,
                wait_client=True,
                hold_s=0.2,
                saved_dir=tmp_path / "saved",
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        paused_snapshots_during_hold = 0
        async with connect(f"ws://127.0.0.1:{PORT_PLAYBACK}") as ws:
            hello = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            frames.append(hello)
            assert hello["type"] == "hello"
            assert hello["paused"] is False
            assert hello["speed"] == 1.0
            assert hello["replay"] is False
            for cap in ("pause", "restart", "save_session", "replay_session"):
                assert cap in hello["capabilities"]

            wframe = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
            frames.append(wframe)
            assert wframe["type"] == "world"

            # Wait for the first snapshot, then pause immediately
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
                frames.append(fr)
                if fr.get("type") == "snapshot":
                    break

            await ws.send(json.dumps({"type": "pause"}))
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
                frames.append(fr)
                if fr.get("type") == "playback" and fr.get("paused") is True:
                    break

            # Verify no new ticks advance while paused over ~160ms
            loop = asyncio.get_running_loop()
            hold_until = loop.time() + 0.16
            while loop.time() < hold_until:
                try:
                    raw_extra = await asyncio.wait_for(ws.recv(), timeout=0.05)
                    extra = json.loads(raw_extra)
                    frames.append(extra)
                    if extra.get("type") == "snapshot":
                        paused_snapshots_during_hold += 1
                except TimeoutError:
                    pass

            # Change speed while paused (clamped and exact), then resume at 4.0x
            await ws.send(json.dumps({"type": "set_speed", "speed": 2.0}))
            await ws.send(json.dumps({"type": "set_speed", "speed": 10.0}))  # clamps to 4.0
            await ws.send(json.dumps({"type": "resume"}))

            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                frames.append(fr)
                if fr.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=10)
        return frames, paused_snapshots_during_hold

    frames, paused_snaps = asyncio.run(scenario())
    assert paused_snaps == 0, f"Aucun tick ne doit avancer en pause, reçu {paused_snaps} snapshots"

    playbacks = [f for f in frames if f.get("type") == "playback"]
    assert len(playbacks) >= 4, playbacks
    assert playbacks[0]["paused"] is True and playbacks[0]["speed"] == 1.0
    assert any(p["paused"] is True and p["speed"] == 2.0 for p in playbacks)
    assert any(p["paused"] is True and p["speed"] == 4.0 for p in playbacks)
    assert any(p["paused"] is False and p["speed"] == 4.0 for p in playbacks)
    assert frames[-1]["type"] == "end"


def test_live_ws_restart_rebuilds_from_tick_zero(tmp_path: Path) -> None:
    async def scenario() -> tuple[list[int], list[int], list[dict[str, object]]]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="museum_aubel",
            level="L0",
            n_agents=12,
            ticks=5,
            policy="rules",
            seed=9,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=PORT_RESTART,
                tick_ms=25.0,
                wait_client=True,
                hold_s=0.2,
                saved_dir=tmp_path / "saved",
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        all_frames: list[dict[str, object]] = []
        pre_restart_ticks: list[int] = []
        post_restart_ticks: list[int] = []

        async with connect(f"ws://127.0.0.1:{PORT_RESTART}") as ws:
            # Read until tick >= 2
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
                all_frames.append(fr)
                if fr.get("type") == "snapshot":
                    t = int(fr["tick"])
                    pre_restart_ticks.append(t)
                    if t >= 2:
                        break

            # Pause first, then trigger restart (must reset paused -> False and restart at tick 0)
            await ws.send(json.dumps({"type": "pause"}))
            await ws.send(json.dumps({"type": "restart"}))

            restarted = False
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                all_frames.append(fr)
                if (
                    fr.get("type") == "ack"
                    and isinstance(fr.get("queued"), dict)
                    and fr["queued"].get("kind") == "restart"
                ):
                    restarted = True
                    continue
                if restarted and fr.get("type") == "snapshot":
                    post_restart_ticks.append(int(fr["tick"]))
                if restarted and fr.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=10)
        return pre_restart_ticks, post_restart_ticks, all_frames

    pre_ticks, post_ticks, frames = asyncio.run(scenario())
    assert pre_ticks and max(pre_ticks) >= 2
    assert post_ticks and post_ticks[0] == 0, f"Restart doit repartir à tick 0, reçu {post_ticks}"

    restart_acks = [
        f
        for f in frames
        if f.get("type") == "ack"
        and isinstance(f.get("queued"), dict)
        and f["queued"].get("kind") == "restart"
    ]
    assert len(restart_acks) == 1
    assert restart_acks[0]["queued"]["world"] == "museum_aubel"
    assert restart_acks[0]["queued"]["level"] == "L0"

    hellos = [f for f in frames if f.get("type") == "hello"]
    assert len(hellos) >= 2
    assert hellos[-1]["paused"] is False
    assert hellos[-1]["replay"] is False
    assert hellos[-1]["world"]["id"] == "museum_aubel"


def test_live_ws_save_list_and_replay_session(tmp_path: Path) -> None:
    saved_dir = tmp_path / "saved"

    async def scenario() -> tuple[dict[str, object], list[dict[str, object]], list[dict[str, object]]]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="museum_aubel",
            level="L0",
            n_agents=16,
            ticks=6,
            policy="rules",
            seed=11,
            smoke_tick=1,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=PORT_SESSIONS,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.3,
                saved_dir=saved_dir,
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        replay_frames: list[dict[str, object]] = []
        async with connect(f"ws://127.0.0.1:{PORT_SESSIONS}") as ws:
            # 1) Let initial run complete to `end`
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                if fr.get("type") == "end":
                    break

            # 2) Save session while socket stays alive post-end
            await ws.send(json.dumps({"type": "save_session", "name": "Musée Crise Test"}))
            saved_resp: dict[str, object] | None = None
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
                if fr.get("type") == "session_saved":
                    saved_resp = fr
                    break
            assert saved_resp is not None

            # 3) List sessions explicitly
            await ws.send(json.dumps({"type": "list_sessions"}))
            listed_sessions: list[dict[str, object]] = []
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=10))
                if fr.get("type") == "sessions_list":
                    listed_sessions = list(fr["sessions"])  # type: ignore[arg-type]
                    break

            session_meta = saved_resp["session"]  # type: ignore[assignment]
            assert isinstance(session_meta, dict)
            session_id = str(session_meta["id"])

            # 4) Trigger replay_session at 4x speed
            await ws.send(json.dumps({"type": "set_speed", "speed": 4.0}))
            await ws.send(json.dumps({"type": "replay_session", "session_id": session_id}))

            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                replay_frames.append(fr)
                if fr.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=10)
        return saved_resp, listed_sessions, replay_frames

    saved_resp, listed_sessions, replay_frames = asyncio.run(scenario())

    meta = saved_resp["session"]
    assert isinstance(meta, dict)
    expected_meta_keys = {
        "id",
        "name",
        "world_id",
        "level",
        "policy",
        "saved_at",
        "ticks",
        "evacuated",
        "total_agents",
        "peak_density",
        "file",
    }
    assert expected_meta_keys.issubset(meta.keys()), meta.keys()
    assert meta["name"] == "Musée Crise Test"
    assert meta["world_id"] == "museum_aubel"
    assert meta["level"] == "L0"
    assert meta["policy"] == "rules"
    assert meta["total_agents"] == 16
    assert int(meta["ticks"]) >= 5

    # Verify real files written on disk
    jsonl_file = saved_dir / str(meta["file"])
    index_file = saved_dir / "index.json"
    assert jsonl_file.is_file()
    assert index_file.is_file()
    jsonl_lines = [json.loads(line) for line in jsonl_file.read_text(encoding="utf-8").splitlines() if line.strip()]
    assert len(jsonl_lines) >= 8
    assert jsonl_lines[0]["type"] == "hello"
    assert jsonl_lines[1]["type"] == "world"

    # Verify list_sessions matches index.json
    assert len(listed_sessions) == 1
    assert listed_sessions[0]["id"] == meta["id"]

    # Verify replay stream frames
    replay_acks = [
        f
        for f in replay_frames
        if f.get("type") == "ack"
        and isinstance(f.get("queued"), dict)
        and f["queued"].get("kind") == "replay_session"
    ]
    assert len(replay_acks) == 1
    assert replay_acks[0]["queued"]["session_id"] == meta["id"]

    replay_hellos = [f for f in replay_frames if f.get("type") == "hello"]
    assert len(replay_hellos) == 1
    assert replay_hellos[0]["replay"] is True
    assert replay_hellos[0]["speed"] == 4.0
    assert isinstance(replay_hellos[0].get("saved_sessions"), list)
    assert len(replay_hellos[0]["saved_sessions"]) == 1

    replay_worlds = [f for f in replay_frames if f.get("type") == "world"]
    assert len(replay_worlds) == 1
    assert replay_worlds[0]["world_id"] == "museum_aubel"

    replay_snaps = [f for f in replay_frames if f.get("type") == "snapshot"]
    assert len(replay_snaps) == 7  # ticks 0..6
    assert [int(s["tick"]) for s in replay_snaps] == list(range(0, 7))
    assert replay_frames[-1]["type"] == "end"


def test_live_ws_restart_after_end_restarts_from_tick_zero(tmp_path: Path) -> None:
    async def scenario() -> tuple[list[int], list[dict[str, object]]]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="museum_aubel",
            level="L0",
            n_agents=8,
            ticks=4,
            policy="rules",
            seed=13,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=8904,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.3,
                saved_dir=tmp_path / "saved",
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        post_ticks: list[int] = []
        post_frames: list[dict[str, object]] = []
        async with connect("ws://127.0.0.1:8904") as ws:
            # 1) Wait until initial run reaches `end`
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                if fr.get("type") == "end":
                    break

            # 2) Trigger restart AFTER end
            await ws.send(json.dumps({"type": "restart"}))
            restarted = False
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                post_frames.append(fr)
                if (
                    fr.get("type") == "ack"
                    and isinstance(fr.get("queued"), dict)
                    and fr["queued"].get("kind") == "restart"
                ):
                    restarted = True
                    continue
                if restarted and fr.get("type") == "snapshot":
                    post_ticks.append(int(fr["tick"]))
                if restarted and fr.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=10)
        return post_ticks, post_frames

    post_ticks, post_frames = asyncio.run(scenario())
    assert post_ticks == [0, 1, 2, 3, 4], f"Restart post-end attendu [0..4], reçu {post_ticks}"
    assert any(f.get("type") == "hello" for f in post_frames)
    assert any(f.get("type") == "world" for f in post_frames)
    assert post_frames[-1]["type"] == "end"


def test_close_exit_blocks_all_evacuations_through_closed_exit_and_ws_e2e() -> None:
    """Invariant dur : après close_exit('A'), ZÉRO agent ne peut évacuer par A."""
    import math

    world = load(MALL_PATH)
    lvl = world.level("L0")
    exit_a = next(e for e in lvl.exits if e.id == "A")
    exit_a_mid = (
        (exit_a.segment[0][0] + exit_a.segment[1][0]) / 2.0,
        (exit_a.segment[0][1] + exit_a.segment[1][1]) / 2.0,
    )

    # 1) Test direct : 4 visiteurs qui ne connaissent QUE A, placés près de A
    graph = NavigationGraph(world)
    art = build_sim_artifact(world, graph, np.random.default_rng(7), spawn_per_space=6)
    physics = JuPedSimCrowd(
        walkable=art.levels["L0"].walkable,
        exits={e.id: e.segment for e in lvl.exits},
        seed=7,
    )
    sim = Simulation(
        seed=7,
        policy=PolicyName.RULES,
        run_id="close_exit_hard_invariant",
        speaking=False,
        physics=physics,
        physics_steps_per_tick=12,
        tick_seconds=0.6,
    ).build(world)
    sim.spawn("visiteur", 6, frozenset({"A"}), level="L0")
    # Ferme A dès t=1 pendant que la fumée pousse vers A à t=0
    steps = [Timestep(t, smoke=(t == 0), closed_exits=("A",) if t == 1 else ()) for t in range(30)]
    sim.run(steps)
    assert len(sim._evacuated) == 0, f"Aucun agent ne doit sortir par A fermée, sortis={sim._evacuated}"

    # 2) Test WebSocket E2E : smoke + inject close_exit("A"), des agents mixtes
    async def ws_scenario() -> tuple[list[dict[str, object]], tuple[float, float]]:
        from maree.v3.api.server import build_simulation

        sim_ws, _ = build_simulation(
            world_spec="hall_3",
            level="L0",
            n_agents=16,
            ticks=25,
            tick_seconds=0.6,
            policy="rules",
            seed=7,
            smoke_tick=0,
        )
        assert sim_ws.world is not None
        h_a = next(e for e in sim_ws.world.level("L0").exits if e.id == "A")
        h_a_mid = (
            (h_a.segment[0][0] + h_a.segment[1][0]) / 2.0,
            (h_a.segment[0][1] + h_a.segment[1][1]) / 2.0,
        )
        steps_ws = [Timestep(t, smoke=(t == 0)) for t in range(25)]
        server = asyncio.create_task(
            serve_simulation(
                sim_ws,
                steps_ws,
                port=8905,
                tick_ms=5.0,
                wait_client=True,
                hold_s=0.2,
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        frames: list[dict[str, object]] = []
        sent_close = False
        async with connect("ws://127.0.0.1:8905") as ws:
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=20))
                frames.append(fr)
                if fr.get("type") == "snapshot" and not sent_close and int(fr["tick"]) >= 2:
                    await ws.send(json.dumps({"type": "inject", "kind": "close_exit", "exit": "A"}))
                    sent_close = True
                if fr.get("type") == "end":
                    break
        await asyncio.wait_for(server, timeout=10)
        return frames, h_a_mid

    frames, h_a_mid = asyncio.run(ws_scenario())
    close_tick: int | None = None
    last_pos: dict[str, tuple[float, float]] = {}
    evacuated_after_close: list[tuple[str, tuple[float, float]]] = []
    for fr in frames:
        if fr.get("type") == "hazard" and fr.get("source") == "exit_closed" and fr.get("exit") == "A":
            close_tick = int(fr.get("t_trait") or fr.get("tick") or 0)
        elif fr.get("type") == "snapshot":
            agents_map = fr.get("agents")
            if isinstance(agents_map, dict):
                for raw_uid, coords in agents_map.items():
                    if isinstance(coords, list) and len(coords) == 2:
                        last_pos[f"A{int(raw_uid):02d}"] = (float(coords[0]), float(coords[1]))
        elif fr.get("type") == "evacuated" and close_tick is not None:
            ev_tick = int(fr.get("t_trait") or fr.get("tick") or 0)
            if ev_tick >= close_tick:
                agent_name = str(fr.get("agent"))
                if agent_name in last_pos:
                    evacuated_after_close.append((agent_name, last_pos[agent_name]))

    assert close_tick is not None, "close_exit('A') doit émettre une trame hazard"
    for agent_name, pos in evacuated_after_close:
        dist_a = math.dist(pos, h_a_mid)
        assert dist_a > 2.5, (
            f"{agent_name} a évacué trop près de la sortie A fermée (pos={pos}, dist={dist_a:.2f}m)"
        )
    # Vérifie que la sortie A du mall est aussi bien référencée (évite variable inutilisée)
    assert exit_a_mid[0] > 0.0


def test_live_ws_restart_increments_seed_for_varied_runs() -> None:
    """Chaque Restart incrémente la graine et produit une foule distincte."""

    async def scenario() -> tuple[list[dict[str, object]], list[dict[str, object]]]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="hall_3",
            level="L0",
            n_agents=10,
            ticks=4,
            tick_seconds=0.6,
            policy="rules",
            seed=7,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=8906,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.3,
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        first_snaps: list[dict[str, object]] = []
        second_snaps: list[dict[str, object]] = []
        run_ids: list[str] = []
        async with connect("ws://127.0.0.1:8906") as ws:
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                if fr.get("type") == "hello":
                    run_ids.append(str(fr.get("run_id")))
                elif fr.get("type") == "snapshot":
                    first_snaps.append(fr)
                elif fr.get("type") == "end":
                    break

            await ws.send(json.dumps({"type": "restart"}))
            restarted = False
            while True:
                fr = json.loads(await asyncio.wait_for(ws.recv(), timeout=15))
                if (
                    fr.get("type") == "ack"
                    and isinstance(fr.get("queued"), dict)
                    and fr["queued"].get("kind") == "restart"
                ):
                    restarted = True
                    continue
                if restarted and fr.get("type") == "hello":
                    run_ids.append(str(fr.get("run_id")))
                elif restarted and fr.get("type") == "snapshot":
                    second_snaps.append(fr)
                elif restarted and fr.get("type") == "end":
                    break

        await asyncio.wait_for(server, timeout=10)
        assert len(run_ids) >= 2 and run_ids[0] != run_ids[-1], run_ids
        assert run_ids[0].endswith("_s7") and run_ids[-1].endswith("_s8"), run_ids
        return first_snaps, second_snaps

    first_snaps, second_snaps = asyncio.run(scenario())
    assert first_snaps and second_snaps
    assert first_snaps[0]["agents"] != second_snaps[0]["agents"]


def test_live_ws_keep_alive_survives_end_and_client_disconnect() -> None:
    """Avec keep_alive=True, le serveur ne quitte jamais après end ni déconnexion."""

    async def scenario() -> tuple[bool, list[int]]:
        from maree.v3.api.server import build_simulation

        sim, steps = build_simulation(
            world_spec="hall_3",
            level="L0",
            n_agents=6,
            ticks=3,
            tick_seconds=0.6,
            policy="rules",
            seed=17,
        )
        server = asyncio.create_task(
            serve_simulation(
                sim,
                steps,
                port=8907,
                tick_ms=10.0,
                wait_client=True,
                hold_s=0.05,
                keep_alive=True,
            )
        )
        await asyncio.sleep(0.25)

        from websockets.asyncio.client import connect

        # Client 1: laisse le run aller jusqu'à `end` puis se déconnecte.
        async with connect("ws://127.0.0.1:8907") as ws1:
            while True:
                fr = json.loads(await asyncio.wait_for(ws1.recv(), timeout=10))
                if fr.get("type") == "end":
                    break

        # Au-delà de hold_s, le serveur doit toujours tourner.
        await asyncio.sleep(0.25)
        still_alive = not server.done()

        # Client 2: se connecte après `end` et déclenche un `restart`.
        post_ticks: list[int] = []
        async with connect("ws://127.0.0.1:8907") as ws2:
            hello = json.loads(await asyncio.wait_for(ws2.recv(), timeout=10))
            assert hello["type"] == "hello"
            await ws2.send(json.dumps({"type": "restart"}))
            restarted = False
            while True:
                fr = json.loads(await asyncio.wait_for(ws2.recv(), timeout=10))
                if (
                    fr.get("type") == "ack"
                    and isinstance(fr.get("queued"), dict)
                    and fr["queued"].get("kind") == "restart"
                ):
                    restarted = True
                    continue
                if restarted and fr.get("type") == "snapshot":
                    post_ticks.append(int(fr["tick"]))
                if restarted and fr.get("type") == "end":
                    break

        import contextlib

        server.cancel()
        with contextlib.suppress(asyncio.CancelledError):
            await server
        return still_alive, post_ticks

    still_alive, post_ticks = asyncio.run(scenario())
    assert still_alive is True
    assert post_ticks == [0, 1, 2, 3]


def test_build_simulation_wires_real_http_llm_without_fallback() -> None:
    """build_simulation(policy='llm') câble MAREE_LLM_URL et produit fallback=False."""
    import threading
    from http.server import BaseHTTPRequestHandler, HTTPServer

    from maree.v3.agents import catalog
    from maree.v3.api.server import build_simulation

    received_paths: list[str] = []

    class _MockOpenAIHandler(BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            received_paths.append(self.path)
            length = int(self.headers.get("Content-Length", "0"))
            _ = self.rfile.read(length)
            body = json.dumps({
                "id": "chatcmpl-test",
                "object": "chat.completion",
                "choices": [{
                    "index": 0,
                    "message": {
                        "role": "assistant",
                        "content": '{"action": "evacuer", "cible": "A", "confiance": 0.9}',
                    },
                    "finish_reason": "stop",
                }],
                "usage": {"prompt_tokens": 12, "completion_tokens": 8, "total_tokens": 20},
            }).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format: str, *args: object) -> None:
            return

    httpd = HTTPServer(("127.0.0.1", 0), _MockOpenAIHandler)
    port = httpd.server_address[1]
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()

    prev_providers = dict(catalog._PROVIDERS)
    try:
        catalog._PROVIDERS.clear()
        sim, steps = build_simulation(
            world_spec="hall_3",
            level="L0",
            n_agents=4,
            ticks=2,
            tick_seconds=0.6,
            policy="llm",
            seed=7,
            smoke_tick=1,
            llm_url=f"http://127.0.0.1:{port}/v1",
        )
        sim.run(steps)
        assert received_paths, "Le client HTTP réel doit appeler /v1/chat/completions"
        assert sim.log.rows, "Des décisions LLM doivent être journalisées"
        assert all(row.llm_ok is True for row in sim.log.rows), sim.log.rows
        assert all(row.fallback is False for row in sim.log.rows), sim.log.rows
    finally:
        httpd.shutdown()
        httpd.server_close()
        catalog._PROVIDERS.clear()
        catalog._PROVIDERS.update(prev_providers)



