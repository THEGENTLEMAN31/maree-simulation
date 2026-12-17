# MARÉE — Spécifications du chantier (SDD)

_Ces specs remplacent toute consigne antérieure contraire (rendu 2.5D / iso,
fausse 3D, placeholders, « front web v2 principal », « cinq mondes », etc.).
Elles ne modifient pas le cœur scientifique : journal source de vérité,
déterminisme (SHA-256, pas `hash()`), aucun chiffre/asset inventé, assets
réels téléchargés et licenciés (CC0), front consommateur pur._

---

## SPEC-01 — Trois bâtiments multi-étages (le terrain de jeu)

**But** : des agents évacuent un **bâtiment en feu** ; trois lieux suffisent,
finis à fond.

| Monde | Type | Étages | Statut |
|---|---|---|---|
| `immeuble_aubel` | bureaux | L0 → L3 (R+3), cages d'escalier ST_MAIN / ST_L1_L2 / ST_L2_L3 | référence, à consolider |
| `mall_aubel` | centre commercial | L0 + L1, atrium percé (trémie), 2 escalators + escalier | à consolider |
| `museum_aubel` | musée | **L0 + L1 (R+1) à créer** : galerie haute/mezzanine + escalier | à créer |

- `station_aubel`, `conference_aubel`, `port_aubel` passent en **legacy** :
  conservés (runs/tests existants) mais **hors sélection principale** (lobby
  Godot, liste `available_worlds` : marquer/désactiver). Le lobby ne montre
  que les 3 bâtiments.
- Chaque étage d'un bâtiment doit être atteignable en simulation
  (spawn réparti sur les étages, montée/descente par les liens verticaux) et
  affiché correctement dans le front (matériaux, murs, sol, ouvertures,
  signalétique, issues).
- Le hash du monde (`hello.world.hash` / `world.world_hash`) doit être
  vérifié côté client ; en cas de divergence, refus d'afficher clairement.
- Critères d'acceptation :
  - `uv run python -c` charge et valide les 3 YAML sans erreur ;
  - tests `tests/v3/` : niveaux, liens verticaux, reachability, spawn multi-niveaux ;
  - musée R+1 : sortie par étage ou chemin cohérent vers sorties RDC via escalier,
    obstacles non bloquants, aucun espace isolé ;
  - lobby Godot = 3 cartes ; `available_worlds` principal = 3.

## SPEC-02 — Feu & fumée dynamiques (module paramétrable)

**But** : quitter un **départ de feu figé** pour un feu/fumée qui se propage
dans le bâtiment, de façon déterministe, légère et explicable.

- Nouveau module backend dédié (ex. `src/maree/v3/sim/fire.py`) branché dans
  l'orchestrateur, activé par défaut pour les 3 bâtiments, **désactivable**
  (`--no-fire-spread` côté `v3_serve.py`, clé `fire_spread:` dans le YAML ou
  variable d'env documentée) : désactivé ⇒ comportement « foyer statique »
  actuel strictement conservé (mêmes trames, mêmes tests).
- Modèle : grille grossière par étage (cellules ~1 m, bornée), source initiale
  issue de `world.hazards` (`hrr_kw`, `soot_yield`, position, étage).
  Diffusion cellulaire + advection simple ; passage entre espaces par les
  `portals` ouverts ; passage vertical par `vertical` (escaliers/escalators) ;
  arrêt par les murs/dalles fermées ; extinction/puits quand la source tarit.
  Pas de CFD, pas de combustion réaliste — paramètres calibrés et documentés.
- Effets comportementaux : la perception des agents voit les foyers propagés
  (étage, portée, intensité, visibilité réduite) et peut déclencher évitement /
  changement d'issue / stress. Au minimum, les foyers propagés apparaissent
  dans `hazards`/`hazard` et modifient les perceptions existantes.
- Protocole : les trames existantes (`hazards`, `hazard`, `world.smoke`)
  restent valides ; ajouter un champ optionnel de densité par étage/cellule
  (ex. `hazard_field` ou `cells` dans `hazards`) pour le rendu, sans casser
  les clients existants.
- Critères d'acceptation :
  - tests : propagation dans un même espace, à travers un portail ouvert,
    bloquée par un mur, verticale par escalier, extinction, déterminisme
    (même seed ⇒ même liste de cellules), mode désactivé identique ;
  - mesure : 60 agents / 4 étages / grille pleine ⇒ surcoût CPU < 10 ms/tick
    (mesuré, pas supposé) et pas d'allocation monopolistique ;
  - trame WS testée (client réel ou test socket) : le front reçoit les foyers
    propagés et leur évolution.

## SPEC-03 — Locomotion et crédibilité des agents

**But** : corriger les agents « qui bougent bizarrement » — défaut majeur.

- Positions : interpolation temporelle entre snapshots (tick serveur), pas de
  saut/téléportation, pas de tremblement ; vitesse visuelle bornée par la
  vitesse simulée ; orientation (yaw) amortie sans rotation instantanée.
- Animations : Idle/Marche/Course synchronisées à la vitesse réelle (pas de
  glissade, pas de T-pose, pas de course statique) ; échelle ~1,72 m ;
  passage d'escalier/étage sans traversée de dalle ni saut vertical.
- Foule : pas de superposition anormale ni d'oscillation en goulot ; les
  agents en attente s'arrêtent, ne vibrent pas ; les évacués sortent puis
  disparaissent proprement (pas de disparition dans le bâtiment).
- Preuves : au moins une **vidéo 20–40 s** (60 agents, un bâtiment multi-étages,
  événement fumée/fermeture) + analyse par Qwen4 et Nemotron ; mesures code :
  delta max inter-frame, vitesse, variation de yaw, cohérence tick ↔ frame.
- Critique vision : « pas de téléportation », écoulement fluide, personnages
  crédibles ; toute note < 7 déclenche correction.

## SPEC-04 — Performance ≥ 30 FPS garantis

**But** : « essayer vraiment de nous garantir un minimum de 30 fps constant ».

- Mesure reproductible dans le moteur Godot : script headless/hors-écran ou
  mode benchmark qui simule 60 agents, fumée/feu actif, caméra défavorable,
  sur les 3 bâtiments ; sortie JSON (renderer, résolution, p50/p95/p99 frame
  time, fps moyen, 1 % low, réglages) archivée dans `docs/visuel/` ou
  `reports/`.
- **Seuil contractuel** : à 1440×900, qualité nominale, sur cette machine
  (GPU libre de Qwen4), **fps 1 % low ≥ 30** (frame p99 ≤ 33,3 ms) sur chaque
  bâtiment. Le script échoue (exit ≠ 0) si le seuil n'est pas tenu.
- Paliers de qualité (Nominal / Équilibré / Bas) : ombres, distance de
  rendu, densité de particules, LOD/animations des agents, lumières
  dynamiques ; le mode nominal doit tenir le seuil, sinon le benchmark
  documente le palier qui tient et la cible par défaut est ajustée.
- Optimisations : instanciation/multi-mesh, matériaux partagés, pas
  d'allocation par frame, VFX bornés, réduction des lumières temps réel,
  visibilité conditionnelle par étage (coupe).
- Honnêteté : rendre compte du renderer réellement utilisé (OpenGL /
  Compatibility ou Vulkan) et de la configuration ; ne pas maquiller une
  mesure. Le web, s'il est conservé, a sa propre mesure séparée.

## SPEC-05 — Rendu Godot « vrai jeu sorti après 2020 »

**But** : un observatoire 3D crédible et beau (pas AAA, mais vraiment bien),
sur les 3 bâtiments.

- Intérieurs construits depuis le `WorldSpec` : sols/murs/plafonds ou
  dalles texturés PBR (carrelage, marbre, parquet, béton), trémies/atrium,
  escaliers et escalators visibles, portes/portails, baies vitrées, issues
  avec pictogrammes d'évacuation, mobilier crédible par lieu (bureaux :
  open-space, salles, ascenseur/escalier ; musée : œuvres, vitrines, socles,
  banques ; mall : boutiques, enseignes, kiosques), éclairage intérieur
  (luminaires, néons, secours), ambiance et brouillard léger.
- Personnages réels (assets Quaternius/Kenney CC0 déjà présents) visibles,
  éclairés, ombres portées, anneaux de croyance discrets ; fumée/feu
  volumétriques lisibles (foyers + nappe + lueur), signalétique de sortie
  fermée.
- HUD : lisible, net (corriger le flou de rendu/capture), sans chevauchement ;
  sélecteur d'étage/coupe, inspecteur d'agent à onglets, directeur de crise,
  sessions, indicateurs cliquables (chaîne causale `trace`), FPS.
- Caméra : orbite/pan/zoom fluides, recentrage, suivi ; cadrage d'ouverture
  mettant le bâtiment en valeur (pas de plancher vide géant).
- Lobby : 3 bâtiments avec cartes soignées ; `MAREE_SKIP_LOBBY=1` respecté ;
  connexion WS automatique.
- Critères vision : grille ancrée (lisibilité croyance, sorties, fumée,
  profondeur/ombres, densité du lieu, signalétique, HUD/lisibilité, fluidité).
  Cible ≥ 8/10 par catégorie ; dérogation 7/10 documentée autorisée si deux
  itérations ne donnent pas mieux. **Preuves datées** (monde, tick, hash,
  commit) + contrôles négatifs (capture vide, ancien rendu) pour valider
  l'instrument.

## SPEC-06 — Front web client v3 (Three.js)

**But** : le front web n'est plus un vestige v2 incompatible.

- Se connecte à `ws://127.0.0.1:8766` (v3), protocolaire complet : `hello`
  (hash vérifié), `world` (multi-étages, obstacles, portails, vertical,
  sorties), `snapshot` (dict agents), `hazard`/`hazards`, `crowd`/indicateurs,
  `decision`, `dossier`, commandes pause/vitesse/injection/switch monde.
- Rendu 3D Three.js réel (vendor déjà présent), 3 bâtiments multi-étages
  (dalles, murs, escaliers, issues, personnages animés/colorés par croyance,
  fumée), caméra orbitale, HUD propre ; pas de v2/8765.
- Test Playwright automatisé (serveur v3 lancé, page chargée, agents visibles,
  zéro erreur console), capture d'écran archivée et notée par vision.
- Priorité inférieure à Godot mais livrable fonctionnel ; si un point est
  hors budget, le documenter dans le README plutôt que le masquer.

## SPEC-07 — Protocole, traçabilité, docs & qualité

- `trace` : commande WS v3 (+ handler front/HUD) retournant la chaîne causale
  d'un indicateur ou d'un agent (enveloppes/événements enregistrés, sans
  invention) ; test socket.
- `hello` : exposer `tick_seconds` (ou `tick_ms`) réel et `capabilities`
  cohérentes ; front synchronisé sur cette valeur.
- Hash : Godot et web comparent `hello.world.hash` et `world.world_hash` au
  hash attendu ; en cas de désaccord → écran d'erreur explicite, pas de rendu.
- Qualité : `ruff check src tests scripts tools` = 0 erreur ;
  `mypy src/maree/v3` OK ; `pytest` vert ; `godot-test` étendu aux nouveaux
  cas (hash, lobby 3 mondes, locomotion, benchmark) vert.
- Docs : README (démarrage réel, 3 bâtiments, suppression des affirmations
  non vérifiables / liens vidéo non contrôlés), `AGENTS.md` (override des
  consignes legacy), `docs/v3/HANDOFF.md`, `docs/v3/donnees-et-api.md`,
  `docs/STATE.md`, `.planning/DECISIONS.md` à jour. Aucune donnée inventée.
