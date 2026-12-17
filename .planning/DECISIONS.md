# MARÉE — Décisions du chantier (ADR)

## 2026-12-17 — Phase 0

### ADR-001 — Base = `main` @ d4b2864, WIP archivé
La version la plus récente et complète est `origin/chore/rendu-final-readme`
(`d4b2864`, README du 11/12) qui étend `origin/main` (merge PR #1 web +
PR #2 Godot 3D modulaire du 08/12). Le WIP local antérieur (27/11) est
archivé sur `archive/wip-2026-11-27` + tarball dans `maree-archives/` ; rien
n'est supprimé. L'ancien worktree `maree-v3-front` est retiré après copie de
ses sessions sauvegardées. Raison : ne pas repartir d'une base incohérente,
ne perdre aucune preuve antérieure.

### ADR-002 — Trois bâtiments, le reste en legacy
Périmètre principal : `immeuble_aubel` (bureaux R+3), `mall_aubel` (R+1),
`museum_aubel` (complété R+1). `station_aubel`, `conference_aubel`,
`port_aubel` restent pour les tests/runs existants mais ne sont plus l'offre
principale (lobby/available_worlds). Raison : trois lieux finis valent mieux
que cinq esquisses ; exigence explicite utilisateur.

### ADR-003 — Feu/fumée : propagation grossière, déterministe, optionnelle
On implémente une propagation grille + portails + liens verticaux, sans CFD
ni combustion réaliste. Activée par défaut dans la démo des 3 bâtiments,
désactivable (`--no-fire-spread`) pour retrouver le foyer statique à
l'identique. Raison : demande utilisateur (« le feu doit se propager, peut-
être ») conciliée avec déterminisme, coût CPU et non-régression des preuves.

### ADR-004 — Rendu Godot : OpenGL Compatibility reste la base
`project.godot` utilise `gl_compatibility` ; le Vulkan/Forward+ ouvre une
fenêtre noire sur cette machine (cf. WIP D-20). On optimise dans ce renderer
et on mesure honnêtement ; la cible est un seuil **mesuré** (1 % low ≥ 30 FPS
à 1440×900) avec paliers de qualité, pas une promesse théorique.

### ADR-005 — Godot = observatoire de référence, web = client v3 secondaire
Le web ne peut plus rester en v2/8765 : il devient un client v3 Three.js
fonctionnel (3 bâtiments, agents, fumée, HUD) testé par Playwright. La barre
visuelle maximale et la performance principale portent sur Godot.

### ADR-006 — Vision : deux modèles, grille ancrée, preuves datées
Qwen4 (local, vision) et Nemotron 3.5 Super VL (OpenCode free, vision)
notent les captures/vidéos avec une grille ancrée (compter / décrire avant de
noter, faits `visible/absent`), sans note au-dessus d'un fait contredit. Les
notes 8/10 du 27/11 sur l'iso ne sont pas réutilisées. Contrôles négatifs
(ancien rendu, image vide) obligatoires pour valider l'instrument.

### ADR-007 — Séquencement GPU et orchestration multi-modèles
Qwen4 local occupe ≈3,3 Gio de VRAM : il est déchargé avant toute stack de
rendu/capture/benchmark (`POST /models/unload`), rechargé pour le code et la
vision. Nemotron est distant (pas de GPU). Un worktree/branche par worker ;
le pilote (DeepSeek) écrit specs/état, relit, teste, merge et pousse.
`llama-stack.service`, `presets.ini` et Pi ne sont jamais modifiés.
