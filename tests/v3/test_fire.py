"""tests/v3/test_fire.py — propagation feu/fumée déterministe et paramétrable (T03, SPEC-02).

Couvre : diffusion intra-espace, passage par portail ouvert, blocage par
cloison sans portail, propagation verticale par escalier, décroissance /
extinction, déterminisme, mode désactivé (comportement inchangé), budget CPU
et trame WS `cells`.
"""

from __future__ import annotations

import time

from maree.v3.api.frames import frame_for
from maree.v3.api.server import build_simulation
from maree.v3.sim.fire import FireConfig, Hotspot, fire_field_from_world
from maree.v3.sim.orchestrator import Simulation, Timestep
from maree.v3.world.loader import load
from maree.v3.world.sample import sample_worldspec
from maree.v3.world.worldspec import (
    Exit,
    Hazard,
    Level,
    Obstacle,
    Point,
    Portal,
    Space,
    VerticalLink,
    WorldSpec,
)

# ---------------------------------------------------------------------------
# Monde synthétique musée L0+L1 reliés par un escalier
# ---------------------------------------------------------------------------

def _space(sid, kind, poly):
    return Space(id=sid, kind=kind, polygon=[list(p) for p in poly])


def _portal(pid, between, seg, width, state):
    return Portal(id=pid, between=tuple(between),
                  segment=[list(p) for p in seg], width=width, state=state)


def _exit(eid, seg, width, to, level):
    return Exit(id=eid, level=level, segment=[list(p) for p in seg], width=width, to=to)


def _obstacle(oid, poly, height, kind):
    return Obstacle(id=oid, polygon=[list(p) for p in poly], height=height, kind=kind)


def _level(lid, elev, outline, spaces, portals, exits, obstacles, holes=()):
    return Level(
        id=lid, name=lid, elevation=elev, height=5.0,
        outline=[list(p) for p in outline], holes=[list(h) for h in holes],
        spaces=[_space(*s) for s in spaces],
        portals=[_portal(*p) for p in portals],
        exits=[_exit(eid, seg, width, to, lid) for eid, seg, width, to in exits],
        obstacles=[_obstacle(*o) for o in obstacles],
    )


def _monde(source_point: Point, hrr_kw: tuple[Point, ...], portal_open: bool = True) -> WorldSpec:
    """Musée synthétique L0+L1, escalier, une source fire à ``source_point``."""
    portals = []
    if portal_open:
        portals = [("P_EG", ("S_ENTREE", "S_GALERIE"), [(20, 8), (20, 12)], 6.0, "open")]
    else:
        portals = [("P_EG", ("S_ENTREE", "S_GALERIE"), [(20, 8), (20, 12)], 6.0, "closed")]
    return WorldSpec(
        id="museum_test", version=3, schema="3.0.0", units="m",
        coordinate_system="Z_UP",
        levels=[
            _level(
                "L0", 0.0, [(0, 0), (40, 0), (40, 20), (0, 20)],
                spaces=[("S_ENTREE", "hall", [(0, 0), (20, 0), (20, 20), (0, 20)]),
                        ("S_GALERIE", "galerie", [(20, 0), (40, 0), (40, 20), (20, 20)])],
                portals=portals,
                exits=[("A", [(5, 0), (7, 0)], 5.0, "outside")],
                obstacles=[],
            ),
            _level(
                "L1", 5.0, [(10, 10), (30, 10), (30, 20), (10, 20)],
                spaces=[("S_MEZZ", "galerie", [(10, 10), (30, 10), (30, 20), (10, 20)])],
                portals=[],
                exits=[("D", [(18, 10), (20, 10)], 2.0, "outside")],
                obstacles=[],
            ),
        ],
        vertical=[
            VerticalLink(id="ST", kind="stair", from_level="L0", to_level="L1",
                         polygon=[[15, 15], [17, 15], [17, 17], [15, 17]], width=1.2),
        ],
        hazards=[
            Hazard(id="F", kind="fire", level="L0", position=source_point,
                   hrr_kw=hrr_kw, soot_yield=0.07),
        ],
    )


def _cfg() -> FireConfig:
    """Configuration sensible : la propagation se voit en quelques ticks."""
    return FireConfig(
        min_density=1e-6, significant_density=1e-5,
        emission_scale=1e-3, diffusion=0.4, decay=0.05,
    )


# ---------------------------------------------------------------------------
# Tests FireField (champ cellulaire, aucun serveur)
# ---------------------------------------------------------------------------

def test_fire_propage_dans_meme_espace() -> None:
    ff = fire_field_from_world(_monde((10, 10), ((0, 0), (5, 1000))), config=_cfg())
    assert ff.has_activity() is False
    for t in range(1, 7):
        ff.advance(t)
    assert ff.has_activity() is True
    assert int((ff.grid("L0").density > 0).sum()) > 1, \
        "diffusion intra-espace : plusieurs cellules actives"


def test_fire_passe_par_portail_ouvert_entre_espaces() -> None:
    ff = fire_field_from_world(
        _monde((19, 10), ((0, 0), (5, 1000)), portal_open=True), config=_cfg())
    for t in range(1, 6):
        ff.advance(t)
    g = ff.grid("L0")
    galerie = [g.density[iy, ix]
               for iy in range(g.ny) for ix in range(g.nx)
               if g.walkable[iy, ix] and g.cell_center[iy, ix, 0] > 20.5]
    assert any(d > 0 for d in galerie), "la fumée doit traverser le portail ouvert"


def test_fire_bloque_par_cloison_sans_portail() -> None:
    ff = fire_field_from_world(
        _monde((19, 10), ((0, 0), (5, 1000)), portal_open=False), config=_cfg())
    for t in range(1, 11):
        ff.advance(t)
    g = ff.grid("L0")
    galerie = [g.density[iy, ix]
               for iy in range(g.ny) for ix in range(g.nx)
               if g.walkable[iy, ix] and g.cell_center[iy, ix, 0] > 20.5]
    assert all(d == 0.0 for d in galerie), "la cloison fermée bloque la fumée"


def test_fire_propage_verticalement_par_escalier() -> None:
    ff = fire_field_from_world(
        _monde((16, 18), ((0, 0), (5, 1000)), portal_open=True), config=_cfg())
    for t in range(1, 6):
        ff.advance(t)
    assert float(ff.grid("L1").density.max()) > 0.0, \
        "la fumée doit monter à L1 par l'escalier"


def test_fire_eteint_apres_tarissement_source() -> None:
    # Source qui s'arrête après 2 ticks (hrr_kw retombe à 0).
    ff = fire_field_from_world(
        _monde((10, 10), ((0, 500), (2, 0))), config=_cfg())
    for t in range(1, 13):
        ff.advance(t)
    assert ff.has_activity() is True
    for t in range(13, 113):
        ff.advance(t)
    assert ff.has_activity() is False, "la fumée doit s'éteindre après tarissement"


def test_fire_deterministe() -> None:
    a = fire_field_from_world(_monde((10, 10), ((0, 0), (5, 1000))), config=_cfg())
    b = fire_field_from_world(_monde((10, 10), ((0, 0), (5, 1000))), config=_cfg())
    for t in range(1, 11):
        a.advance(t)
        b.advance(t)
    assert a.active_cells() == b.active_cells(), \
        "même configuration => mêmes cellules (déterminisme)"


def test_sync_hotspots_injecte_foyer_sur_etage() -> None:
    """_sync_hotspots injecte un foyer fire dans Scene.hazards (perception agents).

    Les hotspots ont des ids stables : un foyer déjà présent est mis à jour,
    pas dupliqué. Ainsi _perceived_hazards voit les foyers propagés, y compris
    sur un étage atteint par un escalier.
    """
    sim = Simulation(seed=1).build(sample_worldspec())
    hs = Hotspot(
        id="fh_L1_5_5", level="L1", origin=(5.0, 5.0), radius=3.0,
        intensity=0.8, density=0.1,
    )
    sim._sync_hotspots([hs], tick=3)
    h = next((c for c in sim.scene.hazards if c.id == "fh_L1_5_5"), None)
    assert h is not None
    assert h.kind == "fire" and h.level == "L1" and h.intensity == 0.8 and h.tick == 3

    hs2 = Hotspot(id="fh_L1_5_5", level="L1", origin=(5.0, 5.0), radius=4.0,
                  intensity=0.9, density=0.2)
    sim._sync_hotspots([hs2], tick=5)
    assert sum(1 for c in sim.scene.hazards if c.id == "fh_L1_5_5") == 1
    h = next((c for c in sim.scene.hazards if c.id == "fh_L1_5_5"), None)
    assert h is not None
    assert h.radius == 4.0 and h.intensity == 0.9 and h.tick == 5


# ---------------------------------------------------------------------------
# Tests intégration simulation (build_simulation + musée R+1 sur main)
# ---------------------------------------------------------------------------

def test_fire_desactive_comportement_inchange() -> None:
    """fire_spread=False : aucun champ, aucun `cells`, pas de FireField."""
    sim, _ = build_simulation(
        world_spec="museum_aubel", level="L0", n_agents=10, ticks=8,
        tick_seconds=0.6, fire_spread=False,
    )
    assert sim.fire_field is None
    assert sim.fire_spread is False
    sim.run([Timestep(t) for t in range(0, 8)])
    assert sim.scene.hazards == []


def test_budget_cpu_inferieur_10_ms_par_tick() -> None:
    """Surcoût du modèle feu < 10 ms/tick en moyenne sur immeuble_aubel (4 niveaux)."""
    w = load("configs/world/immeuble_aubel.yaml")
    ff = fire_field_from_world(w)
    for _ in range(3):
        ff.advance(1)
    t0 = time.perf_counter()
    for t in range(1, 61):
        ff.advance(t)
    dt = (time.perf_counter() - t0) / 60
    assert dt < 0.010, f"surcoût feu {dt*1000:.1f} ms/tick >= 10 ms"


def test_trame_ws_contient_cells_quand_actif() -> None:
    """Le snapshot WS porte `cells` quand la propagation est activée."""
    sim, timeline = build_simulation(
        world_spec="museum_aubel", level="L0", n_agents=6, ticks=10,
        tick_seconds=0.6, fire_spread=True,
    )
    sim.run(timeline)
    frames = [e for e in sim.bus.envelopes if e.type == "world.snapshot"]
    assert frames, "au moins une trame snapshot"
    assert all("cells" in frame_for(f) for f in frames), \
        "les snapshots doivent porter `cells` quand le feu est activé"


def test_trame_ws_sans_cells_quand_desactive() -> None:
    """fire_spread=False : pas de `cells` dans les snapshots."""
    sim, timeline = build_simulation(
        world_spec="museum_aubel", level="L0", n_agents=6, ticks=10,
        tick_seconds=0.6, fire_spread=False,
    )
    sim.run(timeline)
    for e in sim.bus.envelopes:
        if e.type == "world.snapshot":
            assert "cells" not in frame_for(e), \
                "pas de `cells` quand le feu est désactivé"
