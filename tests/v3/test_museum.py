"""M-06 — le WorldSpec museum_aubel (R+1) : chargeable, valide et simulable.

Vérifie que le musée sur deux niveaux (L0 + mezzanine L1) est :

- **chargeable** par le chargeur officiel (YAML → ``from_dict`` → validation
  bloquante) : niveaux, espaces, portiques, sorties et lien vertical ;
- **structurellement correct** : L0 conserve ses espaces/portiques/sorties
  A/B/C, L1 ajoute une galerie haute et un cabinet, l'escalier ST_MAIN relie
  L0 et L1 dans une zone marchable des deux étages ;
- **connecté** : chaque espace atteint chaque autre et une sortie ouverte via
  les portiques et le lien vertical (L1 évacue par l'escalier vers L0) ;
- **simulable** : un run court multi-niveaux répartit des agents sur L0 et L1
  et les fait évacuer sans erreur.
"""

from __future__ import annotations

from pathlib import Path

import pytest
import yaml

from maree.v3.api.server import build_simulation
from maree.v3.core.ports import PolicyName
from maree.v3.world.loader import load
from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.validate import validate
from maree.v3.world.worldspec import WorldSpec, from_dict

WORLD_PATH = Path("configs/world/museum_aubel.yaml")
TICK_SECONDS = 2.0
N_TICKS = 28  # 28 × 2 s = 56 s de temps simulé, assez pour descendre l'escalier


@pytest.fixture(scope="module")
def museum() -> WorldSpec:
    return load(WORLD_PATH)


# ------------------------------------------------------------------
# chargeable : le YAML passe la validation et porte la structure attendue
# ------------------------------------------------------------------
def test_le_yaml_museum_aubel_se_charge_et_passe_la_validation(
    museum: WorldSpec,
) -> None:
    assert museum.id == "museum_aubel"
    assert museum.schema == "3.0.0"
    assert [lv.id for lv in museum.levels] == ["L0", "L1"]

    l0, l1 = museum.levels
    assert l0.elevation == 0.0 and l1.elevation == pytest.approx(5.0)
    assert l1.height == pytest.approx(5.0)

    # L0 inchangé : 3 espaces, 3 portiques, sorties A/B/C intactes
    assert {s.id for s in l0.spaces} == {"S_ENTREE", "S_GALERIE", "S_ROTONDE"}
    assert {p.id for p in l0.portals} == {
        "P_ENTREE_GALERIE",
        "P_GALERIE_ROTONDE",
    }
    assert [e.id for e in l0.exits] == ["A", "B", "C"]

    # L1 : 2 espaces distincts, aucun portail vers l'extérieur, pas de sortie propre
    assert {s.id for s in l1.spaces} == {"S_GALERIE_HAUTE", "S_CABINET"}
    assert {p.id for p in l1.portals} == {"P_GALERIE_HAUTE_CABINET"}
    assert l1.exits == ()
    assert all(p.between[0] != "outside" and p.between[1] != "outside" for p in l1.portals)

    # lien vertical L0 <-> L1 dans une zone marchable (escalier)
    assert [(v.id, v.kind, v.from_level, v.to_level) for v in museum.vertical] == [
        ("ST_MAIN", "stair", "L0", "L1"),
    ]
    assert museum.vertical[0].width > 0

    print(f"\nmonde {museum.id} — {len(museum.levels)} niveaux, "
          f"{len(museum.vertical)} lien(s) vertical(le)")
    for lv in museum.levels:
        print(f"  {lv.id} (élévation {lv.elevation} m, {lv.height} m): "
              f"{[s.id for s in lv.spaces]}, sorties {[e.id for e in lv.exits]}")


def test_validation_refuse_sans_lien_vertical(museum: WorldSpec) -> None:
    """Sans l'escalier, L1 n'est plus atteignable : la validation doit refuser."""
    data = yaml.safe_load(WORLD_PATH.read_text(encoding="utf-8"))
    data["vertical"] = []
    errors = validate(from_dict(data))
    assert errors, "sans le lien vertical, le plan doit être invalide"
    joined = "\n".join(errors)
    assert "S_GALERIE_HAUTE" in joined or "S_CABINET" in joined, joined
    # avec le lien, le plan est valide
    assert validate(museum) == []


def test_le_graphe_de_navigation_lit_les_deux_niveaux(museum: WorldSpec) -> None:
    g = NavigationGraph(museum)
    # points dans chaque espace de chaque niveau
    assert g.space_at((10, 10), "L0") == "S_ENTREE"
    assert g.space_at((33, 21), "L0") == "S_GALERIE"
    assert g.space_at((52, 26), "L0") == "S_ROTONDE"
    assert g.space_at((33, 21), "L1") == "S_GALERIE_HAUTE"
    assert g.space_at((52, 26), "L1") == "S_CABINET"
    # un étage inconnu ne renvoie rien
    assert g.space_at((10, 10), "L9") is None
    # les sorties L0 sont bien celles du plan, par espace (reachable_exits est
    # centré sur l'espace contenant le point, pas sur tout le niveau)
    assert g.reachable_exits((10, 10), "L0") == ["A"]      # S_ENTREE
    assert g.reachable_exits((33, 21), "L0") == ["B"]      # S_GALERIE
    assert g.reachable_exits((52, 26), "L0") == ["C"]      # S_ROTONDE
    # L1 n'a pas de sortie propre (évacuation par l'escalier vers L0)
    assert g.reachable_exits((33, 21), "L1") == []


def test_obstacles_dans_un_espace_et_hors_portails(museum: WorldSpec) -> None:
    """La validation bloque déjà un obstacle hors espace ou coupant un portail."""
    assert validate(museum) == []
    for lv in museum.levels:
        for o in lv.obstacles:
            assert o.kind in ("vitrine", "socle", "banc", "partition", "desk")
            assert o.height > 0
            # hauteur cohérente avec l'étage (cloison < hauteur sous plafond)
            if o.kind == "partition":
                assert o.height <= lv.height


# ------------------------------------------------------------------
# simulable : un run court multi-niveaux évacue sans erreur
# ------------------------------------------------------------------
def _run_museum(museum: WorldSpec, n_agents: int, seed: int):
    sim, timeline = build_simulation(
        world_spec="museum_aubel",
        level="L0",
        n_agents=n_agents,
        ticks=N_TICKS,
        tick_seconds=TICK_SECONDS,
        seed=seed,
        smoke_tick=2,
        policy=PolicyName.RULES,
    )
    sim.run(timeline)
    return sim


def test_run_musee_repartit_agents_sur_l0_et_l1(museum: WorldSpec) -> None:
    sim, timeline = build_simulation(
        world_spec="museum_aubel",
        level="L0",
        n_agents=24,
        ticks=N_TICKS,
        tick_seconds=TICK_SECONDS,
        seed=5,
        smoke_tick=2,
        policy=PolicyName.RULES,
    )
    # juste après le spawn : des agents sur les deux étages (L1 évacue par
    # l'escalier vers L0 au cours du run, d'où ce constat pré-run)
    assert set(sim._agent_level.values()) == {"L0", "L1"}
    sim.run(timeline)
    # le run est allé au bout sans lever d'exception
    assert sim.scene.tick >= N_TICKS


def test_run_musee_evacue_par_les_issues(museum: WorldSpec) -> None:
    sim = _run_museum(museum, n_agents=24, seed=7)
    # les agents de L1 descendent par l'escalier puis sortent par A/B/C
    assert len(sim._evacuated) >= 2, f"évacués : {len(sim._evacuated)}/24"
    assert any(r.action.startswith("évacuer") for r in sim.log.rows)
    # le journal porte la fumée, les décisions et les évacuations
    assert any(e.type == "world.smoke" for e in sim.bus.envelopes)
    assert any(e.type == "agent.evacuated" for e in sim.bus.envelopes)
