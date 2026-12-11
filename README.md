## Rendu final — Vidéo de démonstration & Lancement rapide

- **Vidéo du scénario complet (Godot 4.3, 1080p, 30 FPS, 4 min 23 s — run live, voix off FR)** : [Regarder la vidéo sur Google Drive (accès public sans compte)](https://drive.google.com/file/d/14c68SIG1-wIgO3qGL2yMJ8l4ir2u8izg/view?usp=drivesdk)
- **Tag évalué** : `rendu-final` (à poser sur `main` après fusion de la PR et ajout du lien vidéo final).

### Prérequis et lancement sur une autre machine

- **Prérequis** : Python 3.11+, [`uv`](https://docs.astral.sh/uv/), Godot 4.3 / 4.4 (pour l'observatoire 3D). Optionnel pour les runs LLM locaux : Docker + `llama-server` compatible OpenAI.
- **Installation** :

```bash
uv sync --all-extras
```

- **Lancement de la simulation 3D (Observatoire Godot + serveur WebSocket v3)** :

```bash
# Terminal 1 — serveur de simulation (choix du monde, du nombre d'agents et de la politique/modèle)
uv run python scripts/v3_serve.py --world immeuble_aubel --agents 60 --policy rules --tick-ms 250

# Terminal 2 — client 3D Godot (connexion automatique à ws://127.0.0.1:8766)
godot --path godot/project
```

- **Choix des paramètres (nombre d'agents, mode synchrone/asynchrone, modèles)** :
  - **Nombre d'agents** : `--agents 60` (v3, ex. `8`, `20`, `60`) ou `population=demo20` / `population=demo60` / `population=rules_only` en CLI Hydra (`uv run maree run population=demo60`).
  - **Mode d'exécution (`sync` ou `async`)** : `uv run maree run run.mode=sync` (défaut, décision et physique synchronisées pas à pas) ou `uv run maree run run.mode=async` (voir `configs/run/demo.yaml`).
  - **Modèles / politiques** :
    - Sans GPU / sans LLM : `--policy rules` (v3) ou `population=rules_only` (v2).
    - Avec LLM local (`gemma4-e2b`, `qwen3-0-6b`) ou classifieur (`kev-4b`) : pointer `MAREE_LLM_URL` vers un serveur compatible OpenAI puis choisir `--policy hybrid`, `--policy llm` ou `--policy classifier` (ex. `MAREE_LLM_URL=http://127.0.0.1:8081/v1 uv run python scripts/v3_serve.py --world immeuble_aubel --agents 60 --policy hybrid`).
- **Rejeu d'un run enregistré sans appel LLM** :

```bash
uv run maree replay --run-id demo_replay    # ou : make replay-demo (lit runs/demo_replay/events.jsonl)
# Runs v3 également versionnés sans LLM : runs/v3/demo_replay_v3.jsonl, runs/v3/mall_l0_s1.jsonl, runs/v3/mall_l1_s1.jsonl
```

### Index des 7 livrables du dépôt (`rendu-final`)

| Exigence | Emplacement dans le dépôt |
|---|---|
| 1. README exécutable sur une autre machine | `README.md` (section ci-dessus) |
| 2. Schéma d'architecture (composants, flux, stockage) | `docs/schemas.md`, `docs/v3/architecture.md`, `docs/stockage.md` |
| 3. Justification des choix techniques & mesures | `docs/architecture-v2.md`, `docs/v3/decisions.md`, `docs/v3/resultats-campagnes.md` |
| 4. Contrat d'événements (topics & schémas) | `docs/schemas.md` (§6 / §6 bis), `docs/protocol-ui.md`, `docs/v3/donnees-et-api.md` |
| 5. Corpus fictif du monde | `world_corpus/` (215 documents sur 5 répertoires) |
| 6. Runs enregistrés rejouables sans LLM | `runs/demo_replay/events.jsonl`, `runs/v3/demo_replay_v3.jsonl`, `runs/v3/mall_l0_s1.jsonl` |
| 7. Rapport technique | `docs/resultats/rapport-hybride.md`, `docs/v3/rapport-v3.md` |

---

> **État au 2026-11-24 — ce dépôt contient deux projets.**
> La **v3** est l'état courant : monde généré, perception, calendrier par
> faits du monde, cinq bras de décision, mesures rejouables.
> **Pour reprendre : `docs/v3/HANDOFF.md`** (état, commandes, chiffres,
> ce qui reste ouvert), puis `docs/v3/rapport-v3.md` (résultats) et
> `AGENTS.md` (les pièges à ne pas repayer).
> Les chiffres ci-dessous (JuPedSim 0,06 s, « 2,8 s par décision ») sont ceux
> de la **v2** : ils ne décrivent plus le moteur courant.

# MARÉE — foule et évacuation interprétative

> Monde 02 · Fête des Lanternes de Port-Aubel · esplanade du quai, 60 × 40 m.
> Soixante personnes, trois sorties, une fumée près de la scène.

MARÉE simule une évacuation de foule où **chaque agent se construit sa
propre croyance** sur la sortie à prendre. Le sujet n'est pas de savoir
si les gens courent vite : c'est de mesurer comment une croyance circule,
se déforme, et parfois piège la foule qui l'a adoptée.

---

## Démarrage rapide — Observatoire 3D Godot (MARÉE v3)

Exécutable sur n'importe quelle machine **sans GPU** (physique JuPedSim, politique `rules` par défaut, assets CC0-1.0 embarqués dans le dépôt) :

```bash
# 1. Installer les dépendances Python
uv sync --all-extras

# 2. Lancer le serveur WebSocket v3 (5 mondes modulaires, Pause/Restart/Vitesse/Save/Replay)
uv run python scripts/v3_serve.py --world immeuble_aubel

# 3. Dans un second terminal, ouvrir l'Observatoire 3D (Godot 4.3+)
godot --path godot/project
```

- **Connexion automatique** à `ws://127.0.0.1:8766` (caméra orbite 360° façon Google Maps, *Follow-Cam* sur chaque agent, *Crisis Director* pour injecter fumée/annonces/fermetures d'issue en direct, changement de monde à chaud entre `immeuble_aubel`, `mall_aubel`, `museum_aubel`, `station_aubel` et `conference_aubel`).
- **Optionnel — vrai LLM local ou cloud** : pointer `MAREE_LLM_URL` vers un serveur compatible OpenAI (ex. `llama-server` sur `127.0.0.1:8081`) :

```bash
MAREE_LLM_URL=http://127.0.0.1:8081/v1 V3_POLICY=llm uv run python scripts/v3_serve.py --world immeuble_aubel
```

---

## Ce que le projet démontre

| Question | Réponse mesurée |
|---|---|
| Peut-on simuler 60 agents ? | Oui. JuPedSim fait 60 agents × 100 s simulées en **0,06 s** → **1 761× le temps réel**. |
| Où est le coût ? | Uniquement dans l'appel LLM : **2,8 s** par décision. |
| Combien d'appels par run ? | **Quelques centaines**, pas 2 160 — parce qu'on ne décide que sur changement, et qu'un signal persistant ne déclenche qu'une fois. |
| Le run est-il rejouable ? | Oui, depuis le journal JSONL seul, sans LLM ni Kafka. |

---

## Démarrage

### Frontend web

L'observatoire web n'invente aucune donnée locale : il se connecte
automatiquement à `ws://127.0.0.1:8765` dès que `maree serve` (rejeu d'un
run enregistré) ou `maree live` (simulation en direct) tourne :

```bash
python3 -m http.server 4173 --directory web
# ouvrir http://127.0.0.1:4173
```

Dans un second terminal, diffuser un run réel ou lancer le moteur en direct :

```bash
uv run maree serve --run-id demo_replay --speed 3
# ou : uv run maree live --tick-ms 600
```

Le client Godot reste disponible comme client de référence du protocole,
mais le frontend principal visible est désormais la page web dans `web/`.

### Sans GPU, sans Docker — le chemin le plus court

```bash
uv sync --all-extras
make smoke            # run complet, 60 agents à règles, 0 appel LLM
make test             # toute la suite (physique factice)
make replay-demo      # rejoue le run versionné (E3), sans LLM
make replay-pair      # rejoue la paire 20 / 60 agents (C8), sans LLM
```

### Avec le LLM (deux modèles, un serveur llama.cpp)

Le serveur est un conteneur `llama.cpp` qui sert `gemma4-e2b` (grand),
`qwen3-0-6b` (petit) et `bge-m3` (embeddings). **Le nom du petit modèle
est `qwen3-0-6b`** : le routeur normalise les points en tirets, et
`qwen3-0.6b` renvoie 404.

```bash
make pull-models                    # une fois : télécharge les GGUF
docker run -d --name maree-llama-cpp --gpus all -p 8080:8080 \
  -v "$PWD/models:/models" maree/llama-cpp:b11609   # 4 slots, ctx 8192
make index                          # index RAG (bge-m3, 215 passages)
```

Puis, **dans chaque shell qui lance un run LLM**, l'URL du conteneur :

```bash
export MAREE_LLM_URL=http://$(docker inspect maree-llama-cpp \
  --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):8080/v1
uv run maree run population=hybrid narrative.enabled=true
```

L'IP change à chaque recréation du conteneur : la relire, ne pas la
recopier. `MAREE_LLM_URL` est la seule variable lue par
`configs/llm/llamacpp.yaml` ; sans elle, le client vise `llama-cpp:8080`,
tous les appels échouent, et le run **ressemble** à un run normal — la
CLI crie quand `llm_ok == 0`, et `run.ended` porte le compte.

### Démonstration en direct (injection d'événements)

```bash
uv run maree live --tick-ms 600     # moteur + WebSocket + file de contrôle
godot --path godot/project          # client : plan, inspection, injection (D2/D3)
```

`make godot-test` vérifie le contrat d'affichage sans serveur ni GPU.

### `make up` (Redpanda + llama.cpp + simulateur)

`docker compose up` suppose une image `maree/llama-cpp` construite
localement et la publication de ports — deux choses qui **n'ont pas
fonctionné sur la machine de développement** (apt sans réseau pendant le
build, publication de ports cassée). La procédure réellement utilisée est
le `docker run` ci-dessus. Les campagnes tournent en `bus.backend=memory`
par défaut ; le bus réel est mesuré par un protocole dédié —
`MAREE_KAFKA_BOOTSTRAP=172.28.0.10:9092 uv run maree experiment --name x3k
--seeds 5 bus.backend=redpanda`, à comparer à `x3m` (même code, mémoire) :
indicateurs identiques, +24 % de temps mural. Sans `MAREE_KAFKA_BOOTSTRAP`,
le client vise `localhost:9092` et le run ne démarre pas.

Sans serveur LLM du tout, `make smoke` fait un run complet de 60 agents
**sans aucun appel LLM**.

---

## Architecture en une page

Trois horloges, un seul état du monde.

```
       0,05 s            10,00 s              0,10 s
   ┌───────────┐     ┌──────────────┐     ┌───────────┐
   │  physique │     │   cognition  │     │   rendu   │
   │ JuPedSim  │     │  LangGraph   │     │   Godot   │
   └─────┬─────┘     └──────┬───────┘     └─────┬─────┘
         │                  │                   │
         └──────────┬───────┴───────────────────┘
                    ▼
            ┌───────────────┐
            │  journal JSONL│  ← source de vérité, append-only
            └───────┬───────┘
                    ▼
            ┌───────────────┐
            │ bus           │  mémoire (campagnes) ou Redpanda (démo)
            └───────┬───────┘
                    ▼
        Godot · chroniqueur · indicateurs
```

**Le mouvement n'attend jamais la pensée.** JuPedSim avance à 20 Hz, les
agents réfléchissent toutes les 10 s simulées, et Godot interpole entre
deux instantanés. C'est ce découplage qui rend 60 agents tenables.

Le bus n'est **pas** dans le chemin de la mesure : les campagnes
tournent en `bus.backend=memory` et le rejeu lit le journal. Redpanda
sert la démonstration temps réel (C1 : 1 002 messages vérifiés sur un
broker réel).

### Les trois moteurs

| Couche | Outil | Rôle |
|---|---|---|
| Foule | **JuPedSim 1.4** | `CollisionFreeSpeedModel` et `SocialForceModel` (Helbing & Molnár 1995) |
| Cognition | **LangGraph 1.2** | `recall → retrieve? → decide → validate` |
| Configuration | **Hydra 1.3** | tout paramètre en YAML, rien en dur |
| LLM | **SDK OpenAI** → llama.cpp | décisions, embeddings, récit |
| RAG | **FAISS** + bge-m3 | 215 passages, filtres profil/tick |
| Bus | **Redpanda** | diffusion temps réel, jamais persistance |
| Mesure | **scipy**, **DuckDB** | médianes, Mann-Whitney, agrégats |

### Ce qu'on n'utilise pas, et pourquoi

- **Mesa** : son ordonnanceur (`Model.run_until`) est synchrone et ne peut
  pas héberger un appel LLM asynchrone. L'utiliser aurait signifié le
  combattre. LangGraph couvre le besoin multi-agents, JuPedSim la physique.
- **LlamaIndex** : le corpus est déjà découpé en 215 passages annotés. Le
  seul traitement qui compte — le centrage sur la moyenne du corpus, qui
  fait passer la précision@1 de 0,17 à 0,73 — aurait dû être réécrit
  par-dessus l'abstraction. Voir `docs/architecture-v2.md`.

---

## Les cinq profils

Un profil n'est pas un caractère : c'est un **jeu de connaissances
initiales** et un contrat de décision.

| Profil | Sorties connues | Priorité |
|---|---|---|
| `securite` | A, B, C | évaluer, guider |
| `habitue` | A, B, C | éviter la foule |
| `famille` | A, C | retrouver un proche |
| `visiteur` | A | comprendre, suivre |
| `vendeur` | A, C | protéger son stand |

La ruelle B (1,5 m) n'est connue que de l'habitué. C'est le levier
narratif : **le savoir local sauve, l'ignorance piège**.

---

## Indicateurs

| ID | Mesure | Ce qu'elle dit |
|---|---|---|
| I1 | consensus | part de la croyance majoritaire |
| I2 | entropie | incertitude moyenne (0 = sûrs, 1 = perdus) |
| I3 | évacués | part des agents sortis |
| I4 | temps | l'horloge : tick × 10 s, **censurée** à `max_ticks` |
| I5 | densité max | le goulot, en personnes/m² (pic ; sature à 2,0 à 60 agents) |
| I6 | écart | part des agents croyant en une sortie fermée |
| I7 | délai | premier signal de danger → dernier sorti, défini sous censure |

I6 est l'indicateur central : la croyance partagée qui sauve à t10 et
piège à t40. I4 dit « quand », I7 dit « combien de temps » : I7 retire le
temps d'avant-signal, donc il reste comparable entre bras qui ne voient
pas la fumée au même tick. Lire I3 et I7 ensemble dès qu'une partie de la
foule ne sort pas — I4 est alors censuré à `max_ticks` et ne mesure plus
une durée réelle. `metrics.summarise()` prend le **pic** pour I5/I6 et la
moyenne sur la partie active pour I1/I2 : le dernier tick est dégénéré
(tout le monde est sorti, tous les indicateurs valent 0).

---

## Structure

```
configs/        Hydra : monde, population, run, expériences
src/maree/
  domain/       plan, horloges, croyances, intentions, événements
  ports/        les contrats (Protocol) — aucun import concret
  agents/       profils, déclencheurs, règles, graphe LangGraph
  memory/       mémoire épisodique cloisonnée
  metrics/      I1..I6
  narrative/    digest + chroniqueur + validateur
  engine/       boucle à trois horloges, rejeu
  adapters/     JuPedSim, llama.cpp, FAISS, JSONL, Redpanda
  cli.py        run | index | replay | trace | query | state | lag |
                experiment | serve | live | report
tests/          domaine, cloisonnement, déterminisme, rejeu
godot/          client de visualisation
docs/           cadrage, hypothèses, architecture, résultats
```

## Commandes

| Commande | Ce qu'elle fait |
|---|---|
| `maree run [overrides…]` | un run ; `population=rules_only` pour se passer de LLM |
| `maree experiment --name x12 --seeds 5` | un protocole de `configs/experiment/` : bras × graines |
| `maree index` | (re)construit l'index RAG |
| `maree replay [--run-id …]` | rejoue le journal et vérifie chaque décision |
| `maree trace --indicator I1_consensus` | remonte d'un saut d'indicateur aux événements qui l'ont causé |
| `maree query runs` | requête DuckDB versionnée sur les journaux |
| `maree state` | état courant (`state.json`), sans lire le journal |
| `maree lag` | monde → perception → mesure, par événement (C7) |
| `maree serve [--prompts]` | diffuse un run en WebSocket vers Godot |
| `maree live` | run + diffusion + injections (D3) |
| `maree report` | tableau agrégé des runs mesurés (I1–I7) |

## Documentation

- **`docs/resultats/rapport-hybride.md` — le rapport demandé** : partie
  technique, partie scientifique en mini-article, bilan de sobriété,
  réponses aux six questions du jury.
- **`docs/v3/README.md` — le plan de conception v3** : mission, objectifs,
  décisions structurantes, index des documents.
- `docs/architecture-v2.md` — décisions, et ce qu'on a écarté
- `docs/schemas.md` — les schémas Mermaid, du contexte au rejeu
- `docs/hypotheses.md` — hypothèses préenregistrées H1..H7
- `docs/protocol-ui.md` — le contrat d'affichage (trames) pour écrire un autre client
- `docs/cadrage-maree.md` — cadrage du monde
- `docs/audit-consigne-2026-10-31.md` — ce qui manquait, et ce qui reste partiel
- `AGENTS.md` — mémoire de chantier (pièges, mesures, conventions)
