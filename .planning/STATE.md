# MARÉE — État d'orchestration (SDD/GSD)

_Mis à jour : 2026-12-17. Ce dossier `.planning/` est la source de vérité du
chantier en cours. En cas de contradiction avec un vieux document
(`docs/v3/roadmap.md`, `docs/v3/README.md`, `docs/visuel/ISO.md`,
`docs/v3/feu.md` v3.0, README v2), **ce dossier et `SPECS.md` priment**._

## 1. Base de travail

| Quoi | Où |
|---|---|
| Branche d'intégration | `main` @ `d4b2864` (= `origin/main` + README « rendu final » de `origin/chore/rendu-final-readme`) |
| Archive WIP 27/11 | branche locale `archive/wip-2026-11-27` (`2c790c2`) + `/home/jose/school/mondes_vivants/maree-archives/wip-2026-11-27/` |
| Ancien worktree | `maree-v3-front` supprimé (contenu archivé) |
| `pr-2-review`, `pr2-review` | branches locales obsolètes (même commit que le travail déjà fusionné), à supprimer |
| Référence visuelle | Godot 4.4.1 (`godot --path godot/project`), scène `main.tscn` → `main_3d.tscn` / `world_3d.gd` |
| Backend | `scripts/v3_serve.py` → WS `ws://127.0.0.1:8766` (`src/maree/v3/api/server.py`) |

## 2. Portes de vérification (baseline mesurée le 2026-12-17)

| Gate | Commande | Baseline |
|---|---|---|
| Tests Python | `uv run pytest` | **475 passés** (32 s) |
| Typage v3 | `uv run mypy src/maree/v3` | OK (64 fichiers) |
| Lint | `uv run ruff check src tests scripts tools` | **5 erreurs** (à corriger) |
| Client Godot | `godot --headless --path godot/project -s tests/test_client.gd` | **161 OK / 0 échec** |
| Capture 3D | `MAREE_DEMO=1 tools/capture.sh` | PNG non vide mais scène démo = esplanade port legacy, UI floue au SubViewport, lobby non masqué en live |
| GPU libre | `nvidia-smi --query-gpu=memory.used --format=csv,noheader` | doit être < 500 MiB avant tout rendu/capture |

La capture live `MAREE_WS_URL=ws://127.0.0.1:8766` restait sur le lobby
(`MAREE_SKIP_LOBBY` n'est lu nulle part) : à corriger dans le lot rendu.

## 3. Les trois modèles

| Rôle | Modèle | Commande d'exécution | GPU |
|---|---|---|---|
| Pilote / intégrateur | DeepSeek (cette session OpenCode) | — | non |
| Worker local code + vision | Qwen4 35B-A3B (`llamacpp/qwen4`, routeur 8080) | `opencode run --auto -m llamacpp/qwen4 "…"` | **oui (≈3,3 Gio)** |
| Worker distant code + vision | Nemotron 3.5 Super VL (`opencode/nemotron-3.5-super-vl-free`) | `opencode run --auto -m opencode/nemotron-3.5-super-vl-free "…"` | non |

**Règle GPU absolue** : un seul modèle local sur le GPU ; **Qwen4 déchargé
avant tout lancement de la stack de rendu/capture/mesure FPS** :
`curl -s -X POST http://127.0.0.1:8080/models/unload -H 'Content-Type: application/json' -d '{"model":"qwen4"}'`
puis vérifier `nvidia-smi` (< 500 MiB) et `GET /v1/models` (`qwen4` ≠ `loaded`).
Ne jamais arrêter `llama-stack.service`, ne jamais modifier `presets.ini`
ni la config Pi. Le routeur 8080 appartient à la stack locale.

## 4. Méthode (SDD + GSD)

1. Une tâche = une branche `t<NN>-<slug>` poussée sur `origin`, un worktree
   dédié par worker.
2. Le worker lit `AGENTS.md`, `.planning/STATE.md`, `.planning/SPECS.md` et sa
   tâche dans `.planning/TASKS.md`. Il code, **écrit les tests**, exécute les
   gates, commite en français (`feat|fix|test|docs|perf(scope): …`), pousse.
3. Le pilote relit le diff, rejoue les gates dans un environnement propre,
   vérifie les preuves (captures/vidéos/JSON) et fusionne sur `main` en
   fast-forward/merge commit. Jamais de `--force`.
4. Toute décision est datée dans `.planning/DECISIONS.md`.
5. Les captures/vidéos sont datées (monde, tick, hash, commit) et jugées par
   **Qwen4 ET Nemotron** (vision) avec une grille pré-enregistrée ; les notes
   sans preuve `visible/absent` ou contredites par l'image sont rejetées.
6. Le GPU est libéré dès qu'on capture/benchmarke ; on recharge Qwen4 pour
   les tâches de code/vision suivantes.

## 5. Avancement

| Phase | État |
|---|---|
| Phase 0 — inventaire, archive, base, specs, ADR | **en cours, finalisée par ce commit** |
| Phase 1 — backend : feu/fumée dynamique, musée R+1, protocole (`trace`, hash, tick_seconds), lint | à faire |
| Phase 2 — Godot : 3 bâtiments, locomotion, rendu, HUD, 30 FPS | à faire |
| Phase 3 — Web client v3 | à faire |
| Phase 4 — boucle vision (captures + vidéos, Qwen4 + Nemotron) et itérations | à faire |
| Phase 5 — intégration, docs honnêtes, tag/push | à faire |

## 6. Journal des tâches

Voir `.planning/TASKS.md` (statuts mis à jour à chaque intégration).
