#!/usr/bin/env python
"""Sert un run v3 en WebSocket pour le client (P4) — la porte du front.

Le serveur ne simule rien : il diffuse les trames du contrat
(`docs/v3/donnees-et-api.md` §5) et accepte les commandes `inject`,
`agent` (dossier étiqueté), `switch_world` (changement de monde à chaud),
les contrôles de lecture (`pause`, `resume`, `set_speed`, `restart`) et la
bibliothèque de sessions (`save_session`, `list_sessions`, `replay_session`).
Une injection est appliquée au **tick suivant** (perception unique).

Usage :
    uv run python scripts/v3_serve.py                 # mall_aubel L0, 60 agents, 8766
    uv run python scripts/v3_serve.py --level L1      # galerie L1
    uv run python scripts/v3_serve.py --world museum_aubel  # musée d'art
    uv run python scripts/v3_serve.py --world hall_3 --agents 8
    V3_POLICY=hybrid uv run python scripts/v3_serve.py --tick-ms 600
    uv run python scripts/v3_serve.py --start-now     # sans attendre le client

Côté client : `ws://127.0.0.1:8766`, première trame `hello` (avec `available_worlds`,
`saved_sessions` et capacités `switch_world`/`pause`/`restart`/`save_session`/
`replay_session`), puis `world`, et le flux du run ; dernière trame `end`.
"""

from __future__ import annotations

import argparse
import asyncio
import os
from pathlib import Path

from maree.v3 import bootstrap

bootstrap.assemble()

from maree.v3.api.server import (  # noqa: E402
    DEFAULT_SAVED_DIR,
    DEFAULT_SMOKE_TICK,
    DEFAULT_WORLD,
    POLICIES,
    _archetype_counts,
    _hazard_origin,
    _physics,
    build_simulation,
    discover_worlds,
    serve_simulation,
)
from maree.v3.api.server import (  # noqa: E402
    load_world as _load_world,
)

__all__ = [
    "DEFAULT_SAVED_DIR",
    "DEFAULT_SMOKE_TICK",
    "DEFAULT_WORLD",
    "POLICIES",
    "_archetype_counts",
    "_hazard_origin",
    "_load_world",
    "_physics",
    "build_simulation",
    "discover_worlds",
    "main",
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=int(os.environ.get("V3_PORT", "8766")))
    ap.add_argument(
        "--world",
        default=DEFAULT_WORLD,
        help="chemin YAML, preset (ex. hall_3) ou id (ex. museum_aubel)",
    )
    ap.add_argument("--level", default="L0", help="identifiant de l'étage (ex. L0, L1)")
    ap.add_argument("--agents", type=int, default=60)
    ap.add_argument("--ticks", type=int, default=200)
    ap.add_argument("--tick-seconds", type=float, default=0.6)
    ap.add_argument("--tick-ms", type=float, default=150.0)
    ap.add_argument("--policy", default=os.environ.get("V3_POLICY", "rules"), choices=sorted(POLICIES))
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--hold-s", type=float, default=1.5, help="maintien du socket après end")
    ap.add_argument("--start-now", action="store_true", help="ne pas attendre un client")
    ap.add_argument(
        "--fire-spread",
        action="store_true",
        default=os.environ.get("MAREE_FIRE_SPREAD", "1") not in ("0", "false", "no"),
        help="active la propagation feu/fumée (défaut activé). "
        "Utilisez --no-fire-spread pour retrouver le foyer statique à l'identique.",
    )
    ap.add_argument(
        "--no-fire-spread",
        action="store_false",
        dest="fire_spread",
        help="désactive la propagation feu/fumée (foyer statique uniquement)",
    )
    ap.add_argument(
        "--once",
        action="store_true",
        help="quitter après la fin du run (sinon le serveur reste actif indéfiniment)",
    )
    ap.add_argument(
        "--saved-dir",
        type=Path,
        default=DEFAULT_SAVED_DIR,
        help="dossier des sessions enregistrées (par défaut runs/v3/saved)",
    )
    args = ap.parse_args()

    sim, timeline = build_simulation(
        world_spec=args.world,
        level=args.level,
        n_agents=args.agents,
        ticks=args.ticks,
        tick_seconds=args.tick_seconds,
        policy=args.policy,
        seed=args.seed,
        fire_spread=args.fire_spread,
        llm_url=os.environ.get("MAREE_LLM_URL", "http://127.0.0.1:8081/v1"),
    )
    asyncio.run(
        serve_simulation(
            sim,
            timeline,
            host=args.host,
            port=args.port,
            tick_ms=args.tick_ms,
            wait_client=not args.start_now,
            hold_s=args.hold_s,
            keep_alive=not args.once,
            saved_dir=args.saved_dir,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
