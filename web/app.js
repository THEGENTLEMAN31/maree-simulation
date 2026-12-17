// MARÉE v3 — client web Three.js (ws://127.0.0.1:8766).
// Consommateur pur : tout le rendu découle des trames du serveur. Rien n'est inventé.

import * as THREE from 'three';

/* ------------------------------------------------------------------ */
/* Configuration                                                      */
/* ------------------------------------------------------------------ */

const WS_URL = 'ws://127.0.0.1:8766';
const TICK_MS = 160; // cadence d'affichage visée entre deux instantanés

const EXIT_COLORS = {
  A: 0x56b4e9,
  B: 0xe69f00,
  C: 0xcc79a7,
  D: 0x7cc7ff,
  E: 0xff9aa2,
  none: 0x8a8a92,
};
const EXIT_LABELS = { A: 'Sortie A', B: 'Sortie B', C: 'Sortie C', D: 'Sortie D', E: 'Sortie E' };

const LEVEL_COLORS = {
  L0: 0xe8e8ea,
  L1: 0xdcdde2,
  L2: 0xd0d2d8,
  L3: 0xc6c8d0,
};

const WALL_COLOR = 0x4a4a52;
const WALL_HEIGHT = 3.0;
const PERIMETER_HEIGHT = 1.2;
const SMOKE_COLOR = 0x6b5b4e;
const AGENT_RADIUS = 0.34;
const AGENT_HEIGHT = 1.72;

/* ------------------------------------------------------------------ */
/* État du client                                                     */
/* ------------------------------------------------------------------ */

let socket = null;
let wsUrl = WS_URL;
let reconnectTimer = null;

const state = {
  connected: false,
  runId: null,
  worldId: null,
  worldHash: null,
  helloHash: null,
  level: 'L0',
  policy: 'rules',
  tick: 0,
  tickSeconds: 0.6,
  paused: false,
  speed: 1.0,
  agents: {},        // id -> {x, y, level, target}
  targets: {},       // id -> exit id (dernière décision)
  levels: [],        // géométrie monde
  vertical: [],
  exits: [],         // [{id, segment, width, level}]
  hazards: [],       // [{id, kind, position, level}]
  evacuatedCount: 0,
  totalAgents: 0,
  indicators: {},
  decisions: [],
  messages: [],
  availableWorlds: [],
  capabilities: [],
  hashOk: false,
  ended: false,
};

/* ------------------------------------------------------------------ */
/* DOM                                                                */
/* ------------------------------------------------------------------ */

const $ = (sel) => document.querySelector(sel);
const statusPill = $('#statusPill');
const statusLabel = $('#statusLabel');
const simClock = $('#simClock');
const simTick = $('#simTick');
const runTitle = $('#runTitle');
const pauseButton = $('#pauseButton');
const speedButton = $('#speedButton');
const speedLabel = $('#speedLabel');
const interveneButton = $('#interveneButton');
const loading = $('#loading');
const worldLabel = $('#worldLabel');
const hashGuard = $('#hashGuard');
const kpiEvacuated = $('#kpiEvacuated');
const kpiTotal = $('#kpiTotal');
const kpiRemaining = $('#kpiRemaining');
const kpiAlert = $('#kpiAlert');
const kpiProgress = $('#kpiProgress');
const pauseLabel = $('#pauseLabel');
const indicatorList = $('#indicatorList');
const feed = $('#feed');
const feedCount = $('#feedCount');
const exitSelect = $('#exitSelect');
const interveneFeedback = $('#interveneFeedback');
const layersMenu = $('#layersMenu');
const layersButton = $('#layersButton');
const resetCamButton = $('#resetCamButton');

let feedSeq = 0;

/* ------------------------------------------------------------------ */
/* Three.js scène                                                     */
/* ------------------------------------------------------------------ */

const canvas = $('#glcanvas');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.setClearColor(0x0b0d12, 1);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;

const scene = new THREE.Scene();
scene.fog = new THREE.FogExp2(0x0b0d12, 0.014);

const camera = new THREE.PerspectiveCamera(55, window.innerWidth / window.innerHeight, 0.3, 400);
const center = new THREE.Vector3(0, 0, 0);
let spherical = new THREE.Spherical(55, Math.PI / 2.6, -Math.PI / 6);

const ambient = new THREE.AmbientLight(0xffffff, 0.55);
scene.add(ambient);

const dirLight = new THREE.DirectionalLight(0xffffff, 0.9);
dirLight.position.set(30, 40, 20);
dirLight.castShadow = true;
dirLight.shadow.mapSize.width = 2048;
dirLight.shadow.mapSize.height = 2048;
scene.add(dirLight);

const exitLight = new THREE.PointLight(0x4338ca, 1.2, 25);
scene.add(exitLight);

const levelGroups = new Map(); // level id -> Group
const agentMeshes = new Map(); // level id -> InstancedMesh
const agentData = new Map();   // agent id -> {target, meshKey, index}
const smokeParticles = [];     // {mesh, ttl}

const agentGeo = new THREE.CylinderGeometry(AGENT_RADIUS, AGENT_RADIUS, AGENT_HEIGHT, 10);
agentGeo.rotateX(Math.PI / 2);
const agentMat = new THREE.MeshStandardMaterial({ color: 0xffffff });

function getOrCreateAgentMesh(levelId) {
  let mesh = agentMeshes.get(levelId);
  if (!mesh) {
    mesh = new THREE.InstancedMesh(agentGeo, agentMat, 60);
    mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    if (mesh.instanceColor === null) {
      mesh.instanceColor = new THREE.InstancedBufferAttribute(new Float32Array(60 * 3), 3);
      mesh.instanceColor.setUsage(THREE.DynamicDrawUsage);
    }
    mesh.castShadow = true;
    mesh.receiveShadow = true;
    mesh.count = 0;
    scene.add(mesh);
    agentMeshes.set(levelId, mesh);
  }
  return mesh;
}

function agentColorFor(target) {
  if (!target) return new THREE.Color(EXIT_COLORS.none);
  const hex = EXIT_COLORS[target];
  return new THREE.Color(hex != null ? hex : EXIT_COLORS.none);
}

function setAgentVisible(agentId, visible, x, y, levelId, target) {
  let mesh;
  if (visible) {
    mesh = agentMeshes.get(levelId);
    if (!mesh) mesh = getOrCreateAgentMesh(levelId);
  } else {
    mesh = agentMeshes.get(levelId);
    if (!mesh) return;
  }
  const data = agentData.get(agentId);
  if (visible) {
    let index = data ? data.index : null;
    if (index === null) {
      index = mesh.count;
      mesh.count += 1;
      agentData.set(agentId, { target, index, levelId });
    } else {
      agentData.get(agentId).target = target;
      agentData.get(agentId).levelId = levelId;
    }
    const m = new THREE.Matrix4();
    m.makeTranslation(x, 0, -y); // world y -> Three Z (Z_UP -> Y_UP)
    m.premultiply(new THREE.Matrix4().makeTranslation(0, levelElevation(levelId) + AGENT_HEIGHT / 2, 0));
    mesh.setMatrixAt(index, m);
    mesh.setColorAt(index, agentColorFor(target));
  } else if (data) {
    const index = data.index;
    const last = mesh.count - 1;
    const m = new THREE.Matrix4();
    m.makeTranslation(0, -1000, 0);
    mesh.setMatrixAt(index, m);
    mesh.setColorAt(index, new THREE.Color(0x000000));
    if (index !== last) {
      const lastM = new THREE.Matrix4();
      mesh.getMatrixAt(last, lastM);
      mesh.setMatrixAt(index, lastM);
      const lastColor = new THREE.Color();
      mesh.getColorAt(last, lastColor);
      mesh.setColorAt(index, lastColor);
      const other = [...agentData.entries()].find(([, v]) => v.index === last);
      if (other) other[1].index = index;
    }
    mesh.count = Math.max(0, last);
    agentData.delete(agentId);
  }
  mesh.instanceMatrix.needsUpdate = true;
  mesh.instanceColor.needsUpdate = true;
}

let levelElevationCache = new Map();
function levelElevation(levelId) {
  if (levelElevationCache.has(levelId)) return levelElevationCache.get(levelId);
  const lvl = state.levels.find((l) => l.id === levelId);
  const v = lvl ? lvl.elevation : 0;
  levelElevationCache.set(levelId, v);
  return v;
}

/* ------------------------------------------------------------------ */
/* Construction du monde                                              */
/* ------------------------------------------------------------------ */

function worldPointToThree(x, y) {
  return new THREE.Vector3(x, 0, -y);
}

function buildWorldGeometry(worldFrame) {
  // nettoyage
  levelGroups.forEach((g) => scene.remove(g));
  levelGroups.clear();
  agentMeshes.forEach((m) => scene.remove(m));
  agentMeshes.clear();
  agentData.clear();

  state.levels = worldFrame.levels || [];
  state.vertical = worldFrame.vertical || [];
  state.exits = [];
  state.levels.forEach((lv) => {
    (lv.exits || []).forEach((e) => state.exits.push({ id: e.id, segment: e.segment, width: e.width, level: lv.id }));
  });
  populateExitSelect();

  const wallGeoCache = new Map();

  function wallFromPolygon(polygon, height) {
    const key = JSON.stringify(polygon) + ':' + height;
    if (wallGeoCache.has(key)) return wallGeoCache.get(key);
    const shape = new THREE.Shape();
    const pts = polygon.map((p) => worldPointToThree(p[0], p[1]));
    if (pts.length === 0) { wallGeoCache.set(key, null); return null; }
    shape.moveTo(pts[0].x, pts[0].z);
    for (let i = 1; i < pts.length; i++) shape.lineTo(pts[i].x, pts[i].z);
    shape.closePath();
    const extrude = new THREE.ExtrudeGeometry(shape, { depth: height, bevelEnabled: false });
    extrude.rotateX(Math.PI / 2);
    wallGeoCache.set(key, extrude);
    return extrude;
  }

  state.levels.forEach((lv) => {
    const group = new THREE.Group();
    group.position.y = lv.elevation;
    group.userData = { id: lv.id };
    scene.add(group);
    levelGroups.set(lv.id, group);

    // sol (dalle) : outline avec trous, mince
    try {
      const floorShape = new THREE.Shape();
      const outlinePts = lv.outline.map((p) => worldPointToThree(p[0], p[1]));
      if (outlinePts.length >= 3) {
        floorShape.moveTo(outlinePts[0].x, outlinePts[0].z);
        for (let i = 1; i < outlinePts.length; i++) floorShape.lineTo(outlinePts[i].x, outlinePts[i].z);
        floorShape.closePath();
        (lv.holes || []).forEach((hole) => {
          const hPts = hole.map((p) => worldPointToThree(p[0], p[1]));
          const hShape = new THREE.Path();
          hShape.moveTo(hPts[0].x, hPts[0].z);
          for (let i = 1; i < hPts.length; i++) hShape.lineTo(hPts[i].x, hPts[i].z);
          floorShape.holes.push(hShape);
        });
        const floorGeo = new THREE.ExtrudeGeometry(floorShape, { depth: 0.1, bevelEnabled: false });
        floorGeo.rotateX(Math.PI / 2);
        const floorMat = new THREE.MeshStandardMaterial({
          color: LEVEL_COLORS[lv.id] || 0xe8e8ea,
          roughness: 0.9,
        });
        const floor = new THREE.Mesh(floorGeo, floorMat);
        floor.receiveShadow = true;
        group.add(floor);
      }
    } catch (e) {
      console.warn('floor build failed', lv.id, e);
    }

    // murs périphériques (ribbon sur les arêtes de l'outline)
    try {
      const outlinePts = lv.outline.map((p) => worldPointToThree(p[0], p[1]));
      for (let i = 0; i < outlinePts.length; i++) {
        const a = outlinePts[i];
        const b = outlinePts[(i + 1) % outlinePts.length];
        const mid = new THREE.Vector3().addVectors(a, b).multiplyScalar(0.5);
        const len = a.distanceTo(b);
        const dir = new THREE.Vector3().subVectors(b, a).normalize();
        const perp = new THREE.Vector3(0, 0, 1).cross(dir).normalize();
        const wallMat = new THREE.MeshStandardMaterial({ color: WALL_COLOR, roughness: 0.8, side: THREE.DoubleSide });
        const box = new THREE.Mesh(new THREE.BoxGeometry(0.2, PERIMETER_HEIGHT, Math.max(len, 0.05)), wallMat);
        box.position.set(mid.x, PERIMETER_HEIGHT / 2, mid.z);
        box.quaternion.setFromUnitVectors(new THREE.Vector3(0, 0, 1), dir);
        box.castShadow = true;
        box.receiveShadow = true;
        group.add(box);
      }
    } catch (e) {
      console.warn('perimeter wall failed', lv.id, e);
    }

    // obstacles (cloisons, boutiques, mobilier)
    (lv.obstacles || []).forEach((obs) => {
      const geo = wallFromPolygon(obs.polygon, obs.height || WALL_HEIGHT);
      if (!geo) return;
      const kindColors = { partition: 0x6b6b72, boutique: 0x7a7a82, kiosque: 0x8a7a6a, caisse: 0x5a5a60 };
      const mat = new THREE.MeshStandardMaterial({ color: kindColors[obs.kind] || WALL_COLOR, roughness: 0.7, side: THREE.DoubleSide });
      const mesh = new THREE.Mesh(geo, mat);
      mesh.position.set(0, lv.elevation, 0);
      mesh.castShadow = true;
      mesh.receiveShadow = true;
      group.add(mesh);
    });

    // issues (quades lumineuses verticales au bord)
    (lv.exits || []).forEach((exit) => {
      const seg = exit.segment;
      const a = worldPointToThree(seg[0][0], seg[0][1]);
      const b = worldPointToThree(seg[1][0], seg[1][1]);
      const mid = new THREE.Vector3().addVectors(a, b).multiplyScalar(0.5);
      const len = a.distanceTo(b) || 1;
      const dir = new THREE.Vector3().subVectors(b, a).normalize();
      const hex = EXIT_COLORS[exit.id] || 0xffffff;
      const mat = new THREE.MeshStandardMaterial({ color: hex, emissive: hex, emissiveIntensity: 1.2 });
      const quad = new THREE.Mesh(new THREE.PlaneGeometry(Math.max(len - 0.1, 0.4), PERIMETER_HEIGHT), mat);
      quad.position.set(mid.x, PERIMETER_HEIGHT / 2, mid.z);
      quad.lookAt(new THREE.Vector3(mid.x + dir.x, PERIMETER_HEIGHT / 2, mid.z + dir.z));
      quad.translateX(-dir.z * 0.05);
      quad.castShadow = true;
      group.add(quad);
      // lumière d'issue
      const ptLight = new THREE.PointLight(hex, 0.6, 12);
      ptLight.position.set(mid.x, PERIMETER_HEIGHT, mid.z);
      group.add(ptLight);
      exitLight.position.copy(mid);
    });

    // label d'étage
    const label = document.createElement('div'); // pas utilisé (pas de CSS2D)
  });

  // escaliers / escalators (liens verticaux)
  (worldFrame.vertical || []).forEach((v) => {
    const from = state.levels.find((l) => l.id === v.from);
    const to = state.levels.find((l) => l.id === v.to);
    if (!from || !to) return;
    const y0 = levelElevation(v.from);
    const y1 = levelElevation(v.to);
    const pts = v.polygon.map((p) => worldPointToThree(p[0], p[1]));
    if (pts.length < 2) return;
    const mid = new THREE.Vector3().addVectors(pts[0], pts[1]).multiplyScalar(0.5);
    const dir = new THREE.Vector3().subVectors(pts[1], pts[0]).normalize();
    const len = pts[0].distanceTo(pts[1]);
    const dy = y1 - y0;
    const ramp = new THREE.Group();
    // marche/rampe : boîte inclinée entre les deux étages
    const slope = Math.atan2(dy, len);
    const box = new THREE.Mesh(
      new THREE.BoxGeometry(v.width || 2.4, Math.abs(dy) + 0.4, len + 0.6),
      new THREE.MeshStandardMaterial({ color: 0x5a5a5a, roughness: 0.6 })
    );
    box.position.set(mid.x, (y0 + y1) / 2, mid.z);
    box.rotateZ(slope);
    box.translateY(dy > 0 ? 0 : 0);
    box.castShadow = true;
    box.receiveShadow = true;
    ramp.add(box);
    // garde-corps simples
    const railMat = new THREE.MeshStandardMaterial({ color: 0x333333 });
    [pts[0], pts[1]].forEach((p) => {
      const rail = new THREE.Mesh(new THREE.CylinderGeometry(0.04, 0.04, Math.abs(dy) + 0.6, 8), railMat);
      rail.position.set(p.x, (y0 + y1) / 2, p.z);
      rail.rotateZ(slope);
      rail.castShadow = true;
      ramp.add(rail);
    });
    const fromGroup = levelGroups.get(v.from);
    const toGroup = levelGroups.get(v.to);
    (fromGroup || scene).add(ramp);
  });
}

function refreshAgents() {
  // ré-applique couleurs et positions cibles à partir de l'état courant
  Object.entries(state.agents).forEach(([id, ag]) => {
    setAgentVisible(id, true, ag.x, ag.y, ag.level, ag.target);
  });
}

/* ------------------------------------------------------------------ */
/* Fumée                                                              */
/* ------------------------------------------------------------------ */

function addSmoke(x, y, levelId, radius = 4, ttl = 60) {
  const yE = levelElevation(levelId) + 1.2;
  const geo = new THREE.SphereGeometry(radius, 10, 10);
  const mat = new THREE.MeshStandardMaterial({ color: SMOKE_COLOR, transparent: true, opacity: 0.25 });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.position.set(x, yE, -y);
  mesh.castShadow = false;
  scene.add(mesh);
  smokeParticles.push({ mesh, ttl, radius });
}

/* ------------------------------------------------------------------ */
/* HUD / DOM                                                          */
/* ------------------------------------------------------------------ */

function setStatus(stateText, labelText, pillState) {
  statusPill.dataset.state = pillState;
  statusLabel.textContent = labelText;
}

function formatTick(t) {
  const s = Math.round(t * state.tickSeconds);
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${m}:${String(r).padStart(2, '0')}`;
}

function updateClock() {
  simTick.textContent = `tick ${state.tick}`;
  simClock.textContent = formatTick(state.tick) + ` (×${state.speed})`;
}

function updateKPI() {
  kpiEvacuated.textContent = state.evacuatedCount;
  kpiTotal.textContent = ` / ${state.totalAgents}`;
  kpiRemaining.textContent = state.totalAgents - state.evacuatedCount;
  kpiAlert.textContent = state.tick;
  const pct = state.totalAgents ? Math.round((state.evacuatedCount / state.totalAgents) * 100) : 0;
  kpiProgress.setAttribute('aria-valuenow', pct);
  kpiProgress.querySelector('i').style.width = `${pct}%`;
}

function updateIndicators() {
  indicatorList.innerHTML = '';
  const rows = [
    { key: 'I1', label: 'Accord sortie', val: state.indicators.I1_consensus, fmt: (v) => v == null ? '—' : `${Math.round(v * 100)}%` },
    { key: 'I2', label: 'Hésitation', val: state.indicators.I2_entropy, fmt: (v) => v == null ? '—' : v.toFixed(2) },
    { key: 'I3', label: 'Évacués', val: state.indicators.I3_evacuated, fmt: (v) => v == null ? '—' : v },
    { key: 'I4', label: 'Horloge (s)', val: state.indicators.I4_seconds, fmt: (v) => v == null ? '—' : Math.round(v) },
    { key: 'I5', label: 'Densité max', val: state.indicators.I5_max_density, fmt: (v) => v == null ? '—' : v.toFixed(2) },
    { key: 'I6', label: 'Écart croyance', val: state.indicators.I6_belief_gap, fmt: (v) => v == null ? '—' : v.toFixed(2) },
    { key: 'I7', label: 'Délai (s)', val: state.indicators.I7_delay_seconds, fmt: (v) => v == null ? '—' : Math.round(v) },
  ];
  rows.forEach((r) => {
    const li = document.createElement('li');
    li.className = 'indicator-item';
    li.innerHTML = `<span class="indicator-code">${r.key}</span><span class="indicator-label">${r.label}</span><strong class="indicator-value">${r.fmt(r.val)}</strong>`;
    indicatorList.appendChild(li);
  });
}

function addFeed(text, kind = 'info') {
  const li = document.createElement('li');
  li.className = 'feed-item feed-' + kind;
  li.textContent = `[tick ${state.tick}] ${text}`;
  feed.insertBefore(li, feed.firstChild);
  while (feed.children.length > 60) feed.removeChild(feed.lastChild);
  feedCount.textContent = feed.children.length;
}

function populateExitSelect() {
  exitSelect.innerHTML = '';
  const seen = new Set();
  state.exits.forEach((ex) => {
    if (seen.has(ex.id)) return;
    seen.add(ex.id);
    const opt = document.createElement('option');
    opt.value = ex.id;
    opt.textContent = `${EXIT_LABELS[ex.id] || ex.id} (niveau ${ex.level})`;
    exitSelect.appendChild(opt);
  });
}

/* ------------------------------------------------------------------ */
/* Protocole WebSocket                                                */
/* ------------------------------------------------------------------ */

function send(obj) {
  if (socket && socket.readyState === WebSocket.OPEN) {
    socket.send(JSON.stringify(obj));
  }
}

function connect() {
  if (socket && socket.readyState !== WebSocket.CLOSED) return;
  setStatus('connecting', 'Connexion…', 'connecting');
  loading.hidden = false;
  hashGuard.hidden = true;
  try {
    socket = new WebSocket(wsUrl);
  } catch (e) {
    scheduleReconnect();
    return;
  }

  socket.addEventListener('open', () => {
    state.connected = true;
    setStatus('connected', 'Connecté (v3)', 'connected');
    loading.hidden = true;
    interveneButton.disabled = false;
    pauseButton.disabled = false;
    speedButton.disabled = false;
    clearTimeout(reconnectTimer);
    addFeed('Connexion WebSocket v3 établie');
  });

  socket.addEventListener('message', (ev) => {
    let msg;
    try { msg = JSON.parse(ev.data); } catch { return; }
    handleFrame(msg);
  });

  socket.addEventListener('close', () => {
    state.connected = false;
    setStatus('offline', 'Hors ligne', 'offline');
    interveneButton.disabled = true;
    pauseButton.disabled = true;
    speedButton.disabled = true;
    socket = null;
    scheduleReconnect();
  });

  socket.addEventListener('error', () => {
    setStatus('offline', 'Erreur WS', 'offline');
    scheduleReconnect();
  });
}

function scheduleReconnect() {
  if (reconnectTimer) return;
  setStatus('offline', 'Reconnexion…', 'connecting');
  reconnectTimer = setTimeout(() => { reconnectTimer = null; connect(); }, 2000);
}

function handleFrame(frame) {
  const type = frame.type;
  if (!type) return;

  switch (type) {
    case 'hello': {
      state.runId = frame.run_id;
      state.paused = frame.paused === true;
      state.speed = frame.speed || 1.0;
      state.policy = frame.policy || 'rules';
      state.availableWorlds = frame.available_worlds || [];
      state.capabilities = frame.capabilities || [];
      state.level = frame.level || 'L0';
      state.totalAgents = frame.agents || 0;
      const worldInfo = frame.world || {};
      state.worldId = worldInfo.id;
      state.helloHash = worldInfo.hash;
      runTitle.textContent = `${state.worldId} · ${state.level} · ${state.policy}`;
      updateClock();
      pauseButton.setAttribute('aria-pressed', state.paused);
      pauseLabel.textContent = state.paused ? 'Relancer' : 'Figer';
      break;
    }
    case 'world': {
      // vérification du hash
      if (state.helloHash != null && frame.world_hash && frame.world_hash !== state.helloHash) {
        state.hashOk = false;
        hashGuard.hidden = false;
        hashGuard.textContent = `Hash du monde divergent (attendu ${state.helloHash}, reçu ${frame.world_hash}). Rendu bloqué.`;
        setStatus('error', 'Hash monde invalide', 'offline');
        return;
      }
      state.hashOk = true;
      state.worldHash = frame.world_hash;
      state.worldId = frame.world_id || state.worldId;
      hashGuard.hidden = true;
      buildWorldGeometry(frame);
      worldLabel.textContent = state.worldId || '—';
      addFeed(`Monde chargé : ${state.worldId}`);
      break;
    }
    case 'snapshot': {
      state.tick = frame.tick ?? state.tick;
      updateClock();
      const agents = frame.agents || {};
      const levels = frame.levels || {};
      const next = {};
      Object.entries(agents).forEach(([id, pos]) => {
        const [x, y] = pos;
        next[id] = { x, y, level: levels[id] || state.level, target: state.targets[id] };
      });
      // agents sortis depuis le dernier snapshot
      Object.keys(state.agents).forEach((id) => {
        if (!(id in next)) setAgentVisible(id, false, 0, 0, state.level, null);
      });
      state.agents = next;
      Object.entries(state.agents).forEach(([id, ag]) => {
        setAgentVisible(id, true, ag.x, ag.y, ag.level, ag.target);
      });
      break;
    }
    case 'hazard': {
      if (frame.source === 'smoke' || frame.kind === 'smoke') {
        const pos = frame.origin || [0, 0];
        const lvl = state.levels.find((l) => l.id === state.level) || state.levels[0];
        addSmoke(pos[0], pos[1], lvl ? lvl.id : state.level, frame.radius || 4);
        addFeed('Fumée détectée', 'hazard');
      }
      if (frame.source === 'exit_closed' || frame.exit) {
        addFeed(`Sortie fermée : ${frame.exit}`, 'hazard');
        state.hazards.push({ id: frame.exit, kind: 'exit_closed', level: state.level });
      }
      break;
    }
    case 'crowd': {
      state.indicators = {
        I1_consensus: frame.I1,
        I2_entropy: frame.I2,
        I3_evacuated: frame.I3,
        I4_seconds: frame.I4,
        I5_max_density: frame.I5,
        I6_belief_gap: frame.I6,
        I7_delay_seconds: frame.I7,
      };
      if (frame.closed_exits) state.hazards = frame.closed_exits.map((e) => ({ id: e, kind: 'exit_closed', level: state.level }));
      updateIndicators();
      break;
    }
    case 'indicators': {
      state.indicators = {
        ...state.indicators,
        I1_consensus: frame.consensus,
        I2_entropy: frame.couplage,
        I6_belief_gap: frame.social_excess,
      };
      updateIndicators();
      break;
    }
    case 'decision': {
      const id = frame.agent;
      if (id) {
        state.targets[id] = frame.target || null;
        const ag = state.agents[id];
        if (ag) ag.target = frame.target;
        state.decisions.unshift({ id, action: frame.action, target: frame.target, reason: frame.reason || '', tick: state.tick });
        if (state.decisions.length > 40) state.decisions.pop();
        const actLabels = { stay: 'reste', go_exit: `va vers ${frame.target}`, search: 'cherche', guide: 'guide', follow: 'suit' };
        addFeed(`${id} : ${actLabels[frame.action] || frame.action}`, 'decision');
      }
      break;
    }
    case 'message': {
      state.messages.unshift({ emitter: frame.emitter, content: frame.content, tick: state.tick });
      if (state.messages.length > 30) state.messages.pop();
      addFeed(`${frame.emitter || 'autorité'}: ${frame.content}`, 'message');
      break;
    }
    case 'evacuated': {
      const id = frame.agent;
      if (id) {
        setAgentVisible(id, false, 0, 0, state.level, null);
        delete state.targets[id];
        state.evacuatedCount = (state.evacuatedCount || 0) + 1;
        updateKPI();
        addFeed(`${id} est sorti`, 'evacuated');
      }
      break;
    }
    case 'playback': {
      state.paused = frame.paused === true;
      state.speed = frame.speed || 1.0;
      pauseButton.setAttribute('aria-pressed', state.paused);
      pauseLabel.textContent = state.paused ? 'Relancer' : 'Figer';
      speedLabel.textContent = `×${state.speed}`;
      break;
    }
    case 'end': {
      state.ended = true;
      addFeed(`Run terminé (${frame.summary ? frame.summary.evacuated : '?'} évacués)`, 'end');
      break;
    }
    case 'error': {
      addFeed(`Erreur moteur : ${frame.error ? frame.error.message : frame.message}`, 'error');
      break;
    }
    case 'session_saved':
    case 'sessions_list':
    case 'ack':
      // accusés de réception, affichés discrètement
      break;
    default:
      // aucun événement n'est filtré : trace discrète
      break;
  }
}

/* ------------------------------------------------------------------ */
/* Commandes client                                                   */
/* ------------------------------------------------------------------ */

pauseButton.addEventListener('click', () => send({ type: state.paused ? 'resume' : 'pause' }));

speedButton.addEventListener('click', () => {
  const d = $('#speedDialog');
  if (d) { d.hidden = false; return; }
  const dialog = document.createElement('dialog');
  dialog.id = 'speedDialog';
  dialog.className = 'dialog dialog-wide';
  dialog.innerHTML = `
    <div class="dialog-head"><h2>Vitesse de lecture</h2><form method="dialog"><button class="btn btn-icon" aria-label="Fermer">×</button></form></div>
    <div style="padding:1rem"><label>Facteur ×</label><input type="number" id="speedInput" value="${state.speed}" min="0.25" max="4" step="0.25" style="width:80px;margin-left:.5rem"></div>
    <div class="dialog-actions" style="padding:1rem;text-align:right"><button class="btn" onclick="document.getElementById('speedDialog').close()">Annuler</button><button class="btn btn-primary" id="applySpeed">Appliquer</button></div>
  `;
  document.body.appendChild(dialog);
  dialog.hidden = false;
  $('#applySpeed').addEventListener('click', () => {
    const v = parseFloat($('#speedInput').value);
    if (!isNaN(v)) send({ type: 'set_speed', speed: v });
    dialog.close();
  });
});

interveneButton.addEventListener('click', () => {
  const d = $('#interveneDialog');
  d.hidden = false;
});

$('#announceButton').addEventListener('click', () => {
  const txt = $('#announceInput').value.trim();
  if (!txt) return;
  send({ type: 'inject', kind: 'announcement', text: txt });
  interveneFeedback.textContent = 'Annonce envoyée.';
  $('#interveneDialog').close();
});

$('#closeExitButton').addEventListener('click', () => {
  const ex = exitSelect.value;
  if (!ex) return;
  send({ type: 'inject', kind: 'exit_closed', exit: ex, level: state.level });
  interveneFeedback.textContent = `Sortie ${ex} fermée.`;
  $('#interveneDialog').close();
});

$('#smokeButton').addEventListener('click', () => {
  const pos = [28, 10]; // origine par défaut (kiosque mall L0)
  const lvl = state.levels[0];
  send({ type: 'inject', kind: 'smoke', level: lvl ? lvl.id : state.level, position: pos });
  interveneFeedback.textContent = 'Fumée déclenchée.';
  $('#interveneDialog').close();
});

/* ------------------------------------------------------------------ */
/* Caméra orbitale                                                    */
/* ------------------------------------------------------------------ */

function updateCamera() {
  const centerTarget = center.clone();
  const pos = new THREE.Vector3().setFromSpherical(spherical).add(centerTarget);
  camera.position.copy(pos);
  camera.lookAt(centerTarget);
  renderer.render(scene, camera);
}

let isDragging = false;
let lastMouse = new THREE.Vector2();
let zoomTarget = spherical.radius;

canvas.addEventListener('mousedown', (e) => { isDragging = true; lastMouse.set(e.clientX, e.clientY); canvas.focus(); });
window.addEventListener('mousemove', (e) => {
  if (!isDragging) return;
  const dx = e.clientX - lastMouse.x;
  const dy = e.clientY - lastMouse.y;
  lastMouse.set(e.clientX, e.clientY);
  spherical.theta += dx * 0.005;
  spherical.phi = Math.max(0.4, Math.min(Math.PI - 0.4, spherical.phi + dy * 0.005));
  updateCamera();
});
window.addEventListener('mouseup', () => { isDragging = false; });
canvas.addEventListener('wheel', (e) => {
  e.preventDefault();
  zoomTarget += e.deltaY * 0.02;
  zoomTarget = Math.max(15, Math.min(120, zoomTarget));
}, { passive: false });

resetCamButton.addEventListener('click', () => {
  spherical = new THREE.Spherical(55, Math.PI / 2.6, -Math.PI / 6);
  zoomTarget = 55;
  center.set(0, 0, 0);
});

function panCamera(dx, dy) {
  const camDir = new THREE.Vector3().subVectors(camera.position, center).normalize();
  const camUp = new THREE.Vector3(0, 1, 0);
  const right = new THREE.Vector3().crossVectors(camDir, camUp).normalize();
  const up = new THREE.Vector3().crossVectors(right, camDir).normalize();
  center.add(right.multiplyScalar(-dx * 0.1));
  center.add(up.multiplyScalar(dy * 0.1));
}
canvas.addEventListener('contextmenu', (e) => e.preventDefault());
canvas.addEventListener('auxclick', (e) => { /* pan via right click not needed */ });

window.addEventListener('resize', () => {
  camera.aspect = window.innerWidth / window.innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(window.innerWidth, window.innerHeight);
});

/* ------------------------------------------------------------------ */
/* Calques                                                            */
/* ------------------------------------------------------------------ */

layersButton.addEventListener('click', () => { layersMenu.hidden = !layersMenu.hidden; });
layersMenu.addEventListener('change', (e) => {
  const layer = e.target.dataset.layer;
  const checked = e.target.checked;
  levelGroups.forEach((g, id) => {
    g.children.forEach((child) => {
      if (layer === 'walls' || layer === 'exits') {
        if (child.isMesh && child.geometry.type === 'BoxGeometry' && child.material.color.getHex() === WALL_COLOR) child.visible = checked;
        if (layer === 'exits' && child.material.emissive.getHex() !== 0) child.visible = checked;
      }
      if (layer === 'agents') {
        if (agentMeshes.has(id)) agentMeshes.get(id).visible = checked;
      }
      if (layer === 'smoke') {
        smokeParticles.forEach((p) => { p.mesh.visible = checked; });
      }
    });
  });
});

/* ------------------------------------------------------------------ */
/* Boucle d'animation                                                 */
/* ------------------------------------------------------------------ */

let lastTime = null;
let lastSnapshotTime = null;

function animate(t = 0) {
  requestAnimationFrame(animate);
  const dt = lastTime ? (t - lastTime) / 1000 : 0;
  lastTime = t;

  // interpolaire radius du zoom
  spherical.radius += (zoomTarget - spherical.radius) * 0.1;

  if (!state.paused && state.connected && !state.ended) {
    // faire avancer le centre selon le niveau courant (centré sur le bâtiment)
  }

  updateCamera();

  // fumée : décompte TTL
  for (let i = smokeParticles.length - 1; i >= 0; i--) {
    const p = smokeParticles[i];
    p.ttl -= 1;
    p.mesh.material.opacity = Math.max(0, 0.25 * (p.ttl / 60));
    p.mesh.scale.setScalar(0.8 + 0.4 * (p.ttl / 60));
    if (p.ttl <= 0) { scene.remove(p.mesh); smokeParticles.splice(i, 1); }
  }

  renderer.render(scene, camera);
}

requestAnimationFrame(animate);

/* ------------------------------------------------------------------ */
/* Démarrage                                                          */
/* ------------------------------------------------------------------ */

// Hook d'instrumentation pour les tests (lecture externe de l'état).
window.__maree__ = {
  agentCount: () => [...agentMeshes.values()].reduce((a, m) => a + m.count, 0),
  connected: () => state.connected,
  worldReceived: () => state.hashOk,
  runId: () => state.runId,
  tick: () => state.tick,
};
window.__maree_errors__ = [];
window.addEventListener('error', (ev) => {
  window.__maree_errors__.push(String(ev.message || ev));
});
window.addEventListener('unhandledrejection', (ev) => {
  window.__maree_errors__.push(String(ev.reason || ev));
});

updateCamera();
connect();
