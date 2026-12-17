# MARÉE — Carte des tâches (GSD)

_Statut : `todo` / `doing` / `review` / `done` / `blocked`._
_Chaque tâche = une branche `tNN-slug` poussée sur `origin`, un worker, des
gates explicites. Le pilote merges sur `main` seulement après gates vertes._

## Backend / données (worker : Qwen4 sauf mention)

| ID | Tâche | Spéc | Branche | Worker | Statut |
|---|---|---|---|---|---|
| T01 | Nettoyage baseline : 5 erreurs ruff, suppression branches/worktree obsolètes, `blocky-characters` archivé, push `main` | SPEC-07 | `main` (docs) / `t01-clean` | pilote | doing |
| T02 | `museum_aubel` R+1 : YAML L1 + escalier vertical, validation + tests, spawn multi-niveaux ; classer `station`/`conference`/`port` en legacy (serveur + lobby Godot 3 mondes) | SPEC-01 | `t02-museum-r1` | Qwen4 | todo |
| T03 | Module feu/fumée dynamique backend + flag `--no-fire-spread` + trame WS densité + tests + budget CPU | SPEC-02 | `t03-fire-spread` | Qwen4 | todo |
| T04 | Protocole : commande `trace`, `tick_seconds` dans `hello`, test socket ; hash vérifié (côté front dans T06) | SPEC-07 | `t04-protocol` | Nemotron | todo |
| T05 | Doc de référence API mise à jour (frames `trace`, `hazards` propagés, `tick_seconds`) + tests docs | SPEC-07 | `t04-protocol` | Nemotron | todo |

## Front Godot (workers : Qwen4 / Nemotron, itérations vision)

| ID | Tâche | Spéc | Branche | Worker | Statut |
|---|---|---|---|---|---|
| T06 | Lobby 3 bâtiments + `MAREE_SKIP_LOBBY` + connexion WS + hash guard + correction capture floue | SPEC-01/05/07 | `t06-godot-base` | Qwen4 | todo |
| T07 | Locomotion : interpolation temporelle, yaw, animations liées à la vitesse, escaliers/étages, pas de saut ; vidéo test | SPEC-03 | `t07-locomotion` | Qwen4 | todo |
| T08 | Rendu 3 bâtiments : architecture, matériaux PBR, éclairage/ombres, mobilier, signalétique, cadrage d'ouverture | SPEC-05 | `t08-godot-visual` | Nemotron → Qwen4 | todo |
| T09 | Rendu crise : fumée/feu propagés (champ/cellules), lueur, sorties fermées, HUD crise | SPEC-02/05 | `t09-godot-fire` | Qwen4 | todo |
| T10 | HUD/inspecteur : netteté, onglets, clic indicateur → `trace`, FPS affiché, modes d'étage | SPEC-05/07 | `t10-godot-hud` | Nemotron | todo |
| T11 | Performance : benchmark Godot JSON (p50/p95/p99, 1 % low), paliers qualité, optimisations, seuil 30 FPS | SPEC-04 | `t11-perf-30fps` | Qwen4 | todo |
| T12 | VFX/ambiance : post-traitement, poussière/brume, néons, finitions (après T08/T09) | SPEC-05 | `t12-godot-polish` | Nemotron | todo |

## Web

| ID | Tâche | Spéc | Branche | Worker | Statut |
|---|---|---|---|---|---|
| T13 | Client web v3 Three.js (3 bâtiments, agents, fumée, HUD, commandes) + test Playwright | SPEC-06 | `t13-web-v3` | Nemotron | todo |
| T14 | Captures web + vision + corrections | SPEC-06 | `t13-web-v3` | Qwen4/Nemotron | todo |

## Preuves & clôture

| ID | Tâche | Spéc | Branche | Worker | Statut |
|---|---|---|---|---|---|
| T15 | Campagne captures/vidéos Godot datées (3 bâtiments × états) + contrôles négatifs | SPEC-03/05 | `t15-preuves` | pilote + workers | todo |
| T16 | Double revue vision Qwen4 + Nemotron (grille ancrée), corrections ciblées | SPEC-03/05 | `t15-preuves` | Qwen4 + Nemotron | todo |
| T17 | Docs finales honnêtes (README, HANDOFF, API, STATE, DECISIONS) + tag/push | SPEC-07 | `t17-docs` | Nemotron | todo |

## Règles de gate par tâche

- Backend : `uv run pytest`, `uv run mypy src/maree/v3`, `uv run ruff check src tests scripts tools`.
- Godot : `godot --headless --path godot/project -s tests/test_client.gd` +
  `godot --headless --path godot/project --quit` sans erreur de parse ;
  capture non vide > 5 Ko.
- Perf : `tools/bench_godot` (à créer en T11) exit 0 sur les 3 bâtiments.
- Preuves visuelles : JSON de notes Qwen4 + Nemotron, images/vidéos
  archivées avec `monde`, `tick`, `hash`, `commit`.
- Aucun commit sans message conventionnel ni push de branche.
