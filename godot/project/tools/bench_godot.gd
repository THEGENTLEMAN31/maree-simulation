class_name BenchGodot
extends Node
## Benchmark de performance 3D Godot MARÉE (SPEC-04 / T11).
##
## Rendu 3D réel (meme pipeline que le client : WorldBuild + Acteurs Quaternius
## + VFX fumee), 60 agents visibles, fumee active, caméra defavorable (vue
## d'ensemble sur tout le batiment), sur les 3 batiments.
##
## Mesure : renderer, resolution, p50/p95/p99 du frame time, FPS moyen,
## 1 % low (= 1000 / p99 du frame time), reglages qualite.
##
## Sortie : reports/bench_godot_<batiment>.json (un fichier par batiment).
##
## Le script quitte avec un code != 0 si le seuil contractuel n'est pas tenu :
## FPS 1 % low < 30 a 1440x900 qualite Nominal sur un batiment.

const BUILDINGS: Array[String] = ["immeuble_aubel", "mall_aubel", "museum_aubel"]
const TIERS: Array[Dictionary] = [
	{"id": "nominal", "label": "Nominal"},
	{"id": "equilibre", "label": "Equilibre"},
	{"id": "bas", "label": "Bas"},
]
const WIDTH: int = 1440
const HEIGHT: int = 900
const WARMUP_FRAMES: int = 60
const MEASURE_FRAMES: int = 300
const AGENT_COUNT: int = 60
const FRAME_BUDGET_MS: float = 33.333  # 30 FPS => p99 <= 33,3 ms
const REPORTS_DIR: String = "res://../../reports/"

# Nodes du monde 3D (meme pipeline que le client).
var wb
var actor_mgr
var vfx
var arch
var world_store
var env_root: Node3D
var world_root: Node3D
var exterior_root: Node3D
var actor_root: Node3D
var fx_root: Node3D
var cam: Camera3D

# Monde courant.
var world_data: Dictionary = {}
var bounds: Rect2 = Rect2()
var level_nodes_order: Array[String] = []
var current_b: String = ""
var active_level: String = ""

# Palier qualite courant.
var tier_shadows: bool = false
var tier_particles: float = 1.0
var tier_realtime_lights: int = 1
var tier_floor_cut: bool = false
var smoke_radius: float = 7.0

# Etat des agents du bench (positions/cibles, mouvement continu pour animer).
var agents: Array[Dictionary] = []

# Mesure.
var measuring: bool = false
var prev_tick: int = -1
var warmup_left: int = 0
var measure_left: int = 0
var frame_times: Array[float] = []

# Progression batiments / paliers.
var building_idx: int = 0
var tier_idx: int = 0
# Resultats : building -> { tiers: {...}, renderer, resolution, nominal_pass, ... }
var results: Dictionary = {}

func _ready() -> void:
	set_process(true)
	# Fenetre et presentation : resolution cible 1440x900, vsync desactive pour
	# mesurer le temps GPU brut (la presence attend la fin du rendu).
	ProjectSettings.set_setting("display/window/vsync/vsync_mode", 0)
	ProjectSettings.set_setting("display/window/vsync/vsync_compositor", false)
	var vp: Viewport = get_viewport()
	vp.set_size(Vector2i(WIDTH, HEIGHT))
	DisplayServer.window_set_size(Vector2i(WIDTH, HEIGHT))
	# Preload des modules clients (meme code que le front).
	wb = (preload("res://scripts/v3/world_builder.gd")).new()
	actor_mgr = (preload("res://scripts/v3/actor_manager.gd")).new()
	vfx = (preload("res://scripts/v3/vfx_overlay.gd")).new()
	arch = (preload("res://scripts/v3/arch_geometry.gd")).new()
	env_root = _node3d("Env"); add_child(env_root)
	world_root = _node3d("World"); add_child(world_root)
	exterior_root = _node3d("Exterior"); add_child(exterior_root)
	actor_root = _node3d("Actors"); add_child(actor_root)
	fx_root = _node3d("FX"); add_child(fx_root)
	# Environnement + lumieres (construit une fois).
	wb.build_environment(env_root)
	cam = Camera3D.new()
	cam.name = "BenchCam"
	cam.current = true
	cam.fov = 55.0
	cam.near = 0.10
	cam.far = 500.0
	add_child(cam)
	actor_mgr.setup(actor_root, Callable(wb, "elev_of"))
	vfx.setup(fx_root)
	world_store = (preload("res://scripts/v3/protocol_world_store.gd")).new()
	print("bench : renderer=%s vsync_mode=%s window=%dx%d" % [
		_renderer_name(),
		str(ProjectSettings.get_setting("display/window/vsync/vsync_mode")),
		WIDTH, HEIGHT,
	])
	# Lance le premier batiment / palier.
	_next()

func _node3d(name: String) -> Node3D:
	var n: Node3D = Node3D.new()
	n.name = name
	return n

func _next() -> void:
	while building_idx < BUILDINGS.size():
		var b: String = BUILDINGS[building_idx]
		if tier_idx < TIERS.size():
			var tier: Dictionary = TIERS[tier_idx]
			tier_idx += 1
			current_b = b
			_run(b, tier)
			return
		tier_idx = 0
		building_idx += 1
	_finish()

func _run(building: String, tier: Dictionary) -> void:
	var tid: String = str(tier.get("id", ""))
	print("bench : %s · palier %s" % [building, tid])
	measuring = false
	frame_times.clear()
	warmup_left = WARMUP_FRAMES
	measure_left = MEASURE_FRAMES
	prev_tick = -1
	agents.clear()
	# Charge le monde.
	var raw: Variant = world_store.load_local_world_json(building)
	if typeof(raw) != TYPE_DICTIONARY or raw.is_empty():
		print("bench : monde introuvable ou invalide %s" % building)
		_record_skipped(building, tid, "monde introuvable")
		_next_tier()
		return
	world_data = raw
	wb.clear_world(world_root, exterior_root)
	wb.build_world(world_data, building, "L0", [], world_root, exterior_root)
	bounds = wb.bounds
	level_nodes_order.clear()
	for lid in wb.level_order:
		level_nodes_order.append(str(lid))
	active_level = level_nodes_order[0] if not level_nodes_order.is_empty() else "L0"
	_apply_tier(tier)
	_apply_floor_cut()
	_spawn_agents()
	# Fumee active (danger).
	var origin: Vector2 = _hazard_origin()
	vfx.set_smoke(origin, smoke_radius, wb.elev_of("L0"))
	# Caméra defavorable : vue d'ensemble sur tout le batiment.
	_place_camera_overview()
	measuring = true

func _apply_tier(tier: Dictionary) -> void:
	var tid: String = str(tier.get("id", ""))
	match tid:
		"nominal":
			tier_shadows = true
			tier_particles = 1.0
			tier_realtime_lights = 3
			tier_floor_cut = false
			smoke_radius = 7.0
		"equilibre":
			tier_shadows = false
			tier_particles = 0.5
			tier_realtime_lights = 1
			tier_floor_cut = false
			smoke_radius = 5.0
		"bas":
			tier_shadows = false
			tier_particles = 0.25
			tier_realtime_lights = 1
			tier_floor_cut = true
			smoke_radius = 3.0
	# Lumiere directe (soleil) toujours presente ; ombre selon palier.
	if wb.sun != null:
		wb.sun.shadow_enabled = tier_shadows
	# Lumieres de remplissage : seules si palier les autorise.
	if wb.fill_light != null:
		wb.fill_light.visible = tier_realtime_lights >= 2
	if wb.bounce_light != null:
		wb.bounce_light.visible = tier_realtime_lights >= 3

func _apply_floor_cut() -> void:
	# Visibilite conditionnelle par etage (coupe) : seul l'etage actif est
	# rendu en detail, les etages superieurs sont caches. Palier Nominal uniquement.
	if not tier_floor_cut:
		return
	for lid in level_nodes_order:
		var info: Dictionary = wb.level_nodes.get(lid, {})
		var root: Node3D = info.get("root")
		if root != null:
			root.visible = (lid == active_level)

func _hazard_origin() -> Vector2:
	return bounds.get_center()

func _place_camera_overview() -> void:
	if cam == null:
		return
	var span: float = maxf(bounds.size.x, bounds.size.y)
	var c: Vector2 = bounds.get_center()
	var elev: float = 0.0
	for lid in level_nodes_order:
		var info: Dictionary = wb.level_nodes.get(lid, {})
		elev = maxf(elev, float(info.get("elev", 0.0)) + float(info.get("height", 4.0)))
	var target: Vector3 = Vector3(c.x, elev * 0.35, c.y)
	var dist: float = maxf(span * 0.9, maxf(elev * 2.5, 24.0))
	var yaw: float = 0.35
	var pitch: float = 0.75
	var cp: float = cos(pitch)
	var dir: Vector3 = Vector3(sin(yaw) * cp, sin(pitch), cos(yaw) * cp)
	cam.global_position = target + dir * dist
	cam.look_at(target, Vector3.UP)

func _process(delta: float) -> void:
	if not measuring:
		return
	var t: int = Time.get_ticks_msec()
	if prev_tick < 0:
		prev_tick = t
		return
	var ms: float = float(t - prev_tick)
	prev_tick = t
	if warmup_left > 0:
		warmup_left -= 1
		return
	if measure_left <= 0:
		return
	# Maintient les agents en mouvement (marche = animation squelettique).
	_step_agents(delta)
	# VFX fumee.
	vfx.update_fx(delta, t * 0.001, {})
	frame_times.append(ms)
	measure_left -= 1
	if measure_left <= 0:
		_finish_tier()

func _step_agents(delta: float) -> void:
	if agents.is_empty():
		return
	for s in agents:
		var aid: String = str(s["id"])
		var p: Vector2 = s["pos"]
		var info: Dictionary = wb.exit_nodes.get(s["exit"], {})
		var ctr: Vector3 = info.get("center", Vector3.ZERO)
		var tgt: Vector2 = Vector2(ctr.x, ctr.z)
		var to: Vector2 = tgt - p
		var d: float = to.length()
		var speed: float = float(s.get("speed", 1.25))
		if d < 0.6:
			s["target"] = _rand_point_in_level(s["level"])
			to = s["target"] - p
			d = to.length()
			if d < 0.6:
				continue
		else:
			s["target"] = tgt
		if d > 0.001:
			var dir: Vector2 = to / d
			var step: float = minf(speed * delta, d)
			var np: Vector2 = p + dir * step
			if _walkable(np, s["level"]):
				s["pos"] = np
		var e: Dictionary = {
			"id": aid, "pos": [s["pos"].x, s["pos"].y], "level": s["level"],
			"belief": s["exit"], "intention": "go_exit",
			"intention_target": s["exit"], "profile": "visiteur",
		}
		actor_mgr.apply_position(aid, e, s["level"], "", {})

func _rand_point_in_level(lid: String) -> Vector2:
	var lv: Dictionary = _level_by_id(lid)
	var spaces: Array = lv.get("spaces", []) if lv != null else []
	if spaces.is_empty():
		return bounds.get_center()
	var sp: Dictionary = spaces[0]
	var poly = arch.pv2(sp.get("polygon", []))
	if poly.size() < 3:
		return bounds.get_center()
	var bb: Rect2 = arch.bbox(poly)
	return Vector2(
		_randf(bb.position.x, bb.end.x),
		_randf(bb.position.y, bb.end.y),
	)

func _walkable(p: Vector2, lid: String) -> bool:
	var lv: Dictionary = _level_by_id(lid)
	if lv == null:
		return false
	for ob in lv.get("obstacles", []):
		var poly = arch.pv2((ob as Dictionary).get("polygon", []))
		if poly.size() >= 3 and (Geometry2D.is_point_in_polygon(p, poly) or arch.dist_poly_edges(p, poly) < 0.5):
			return false
	for h in lv.get("holes", []):
		var hp = arch.pv2(h)
		if hp.size() >= 3 and (Geometry2D.is_point_in_polygon(p, hp) or arch.dist_poly_edges(p, hp) < 0.5):
			return false
	var outline = arch.pv2(lv.get("outline", []))
	if outline.size() < 3:
		return true
	return Geometry2D.is_point_in_polygon(p, outline) and arch.dist_poly_edges(p, outline) > 0.25

func _level_by_id(lid: String) -> Dictionary:
	for lv in world_data.get("levels", []):
		if str(arch.s_get(lv, "id", "L0")) == lid:
			return lv
	return {}

var _rand_state: int = 997

func _randf(a: float, b: float) -> float:
	_rand_state = (_rand_state * 1103515245 + 12345) % 2147483648
	return a + (float(_rand_state) / 2147483648.0) * (b - a)

func _spawn_agents() -> void:
	actor_mgr.clear_all()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261217
	var levels: Array = world_data.get("levels", [])
	if levels.is_empty():
		return
	var placed: Array[Dictionary] = []
	var guard: int = 0
	while placed.size() < AGENT_COUNT and guard < 8000:
		guard += 1
		var lv: Dictionary = _level_by_id(active_level)
		if lv == null:
			continue
		var lid: String = active_level
		var spaces: Array = lv.get("spaces", [])
		if spaces.is_empty():
			continue
		var si: int = rng.randi_range(0, spaces.size() - 1)
		var sp: Dictionary = spaces[si]
		var poly = arch.pv2(sp.get("polygon", []))
		if poly.size() < 3:
			continue
		var bb: Rect2 = arch.bbox(poly)
		var p: Vector2 = Vector2(
			rng.randf_range(bb.position.x, bb.end.x),
			rng.randf_range(bb.position.y, bb.end.y),
		)
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		if arch.dist_poly_edges(p, poly) < 0.7:
			continue
		var too_close: bool = false
		for s2 in placed:
			if s2["pos"].distance_to(p) < 1.0:
				too_close = true
				break
		if too_close:
			continue
		var eid: String = _nearest_exit_on_level(p, lid)
		if eid.is_empty():
			continue
		var spd: float = 1.0 + 0.5 * rng.randf()
		placed.append({
			"id": "A%02d" % (placed.size() + 1), "pos": p, "level": lid,
			"exit": eid, "speed": spd, "target": Vector2(p.x, p.y),
		})
	agents = placed
	# Position initiale (cree les acteurs).
	for s in agents:
		var e: Dictionary = {
			"id": str(s["id"]), "pos": [s["pos"].x, s["pos"].y],
			"level": s["level"], "belief": s["exit"], "intention": "go_exit",
			"intention_target": s["exit"], "profile": "visiteur",
		}
		actor_mgr.apply_position(str(s["id"]), e, s["level"], "", {})

func _nearest_exit_on_level(p: Vector2, lid: String) -> String:
	var best: String = ""
	var bd: float = INF
	for eid in wb.exit_nodes:
		var info: Dictionary = wb.exit_nodes[eid]
		if str(info.get("level", lid)) != lid:
			continue
		var ctr: Vector3 = info.get("center", Vector3.ZERO)
		var mid: Vector2 = Vector2(ctr.x, ctr.z)
		var d: float = p.distance_to(mid)
		if d < bd:
			bd = d
			best = str(eid)
	if best.is_empty():
		for eid in wb.exit_nodes:
			var info: Dictionary = wb.exit_nodes[eid]
			var ctr: Vector3 = info.get("center", Vector3.ZERO)
			var mid: Vector2 = Vector2(ctr.x, ctr.z)
			var d: float = p.distance_to(mid)
			if d < bd:
				bd = d
				best = str(eid)
	return best

func _finish_tier() -> void:
	var tid: String = str(TIERS[tier_idx - 1].get("id", ""))
	var stats: Dictionary = _compute_stats(frame_times)
	var tier_res: Dictionary = {
		"tier": tid,
		"label": str(TIERS[tier_idx - 1].get("label", tid)),
		"shadows": tier_shadows,
		"realtime_lights": tier_realtime_lights,
		"particle_density": tier_particles,
		"etage_coupe": tier_floor_cut,
		"fumee_radius_m": smoke_radius,
		"resolution": [WIDTH, HEIGHT],
		"frames": stats["count"],
		"frame_time_ms": {
			"mean": stats["mean"], "min": stats["min"], "max": stats["max"],
			"p50": stats["p50"], "p95": stats["p95"], "p99": stats["p99"],
		},
		"fps_moyen": stats["fps_mean"],
		"fps_1pct_low": stats["fps_1pct_low"],
		"p99_ms": stats["p99"],
		"seuil_30fps": bool(stats["p99"] <= FRAME_BUDGET_MS),
		"passe": bool(stats["p99"] <= FRAME_BUDGET_MS),
	}
	print("bench : %s · %s · p50=%.2fms p95=%.2fms p99=%.2fms fps_moyen=%.1f 1%%low=%.1f %s" % [
		current_b, tid, stats["p50"], stats["p95"], stats["p99"],
		stats["fps_mean"], stats["fps_1pct_low"],
		"PASS" if stats["p99"] <= FRAME_BUDGET_MS else "FAIL",
	])
	_store_tier_result(current_b, tid, tier_res)
	# Nettoyage avant le palier suivant.
	vfx.clear_all()
	_next_tier()

func _tier_index_of(tid: String) -> int:
	for i in range(TIERS.size()):
		if str(TIERS[i].get("id", "")) == tid:
			return i
	return 0

func _compute_stats(ft: Array[float]) -> Dictionary:
	var n: int = ft.size()
	if n == 0:
		return {"count": 0, "mean": 0, "min": 0, "max": 0, "p50": 0, "p95": 0, "p99": 0, "fps_mean": 0, "fps_1pct_low": 0}
	var sorted: Array[float] = ft.duplicate()
	sorted.sort()
	var sum: float = 0.0
	for v in ft:
		sum += v
	var mean: float = sum / float(n)
	return {
		"count": n,
		"mean": mean,
		"min": sorted[0],
		"max": sorted[n - 1],
		"p50": _percentile(sorted, 50.0),
		"p95": _percentile(sorted, 95.0),
		"p99": _percentile(sorted, 99.0),
		"fps_mean": 1000.0 / maxf(mean, 0.001),
		"fps_1pct_low": 1000.0 / maxf(_percentile(sorted, 99.0), 0.001),
	}

func _percentile(sorted: Array[float], p: float) -> float:
	var n: int = sorted.size()
	if n == 0:
		return 0.0
	var rank: int = ceil(p / 100.0 * float(n))
	rank = clamp(rank, 1, n)
	return sorted[rank - 1]

func _store_tier_result(building: String, tid: String, res: Dictionary) -> void:
	if not results.has(building):
		results[building] = {"tiers": {}}
	var bres: Dictionary = results[building]
	bres["renderer"] = _renderer_name()
	bres["api"] = "OpenGL (Compatibility)"
	bres["resolution"] = [WIDTH, HEIGHT]
	bres["resolution_cible"] = [WIDTH, HEIGHT]
	bres["tiers"][tid] = res
	if tid == "nominal":
		bres["nominal_pass"] = bool(res.get("passe", false))

func _record_skipped(building: String, tid: String, reason: String) -> void:
	if not results.has(building):
		results[building] = {"tiers": {}}
	var bres: Dictionary = results[building]
	bres["renderer"] = _renderer_name()
	bres["api"] = "OpenGL (Compatibility)"
	bres["resolution"] = [WIDTH, HEIGHT]
	var res: Dictionary = {
		"tier": tid, "label": "Nominal", "skipped": true, "reason": reason,
		"passe": false,
	}
	bres["tiers"][tid] = res
	bres["nominal_pass"] = false

func _renderer_name() -> String:
	var feats: Variant = ProjectSettings.get_setting("config/features")
	var method: Variant = ProjectSettings.get_setting("renderer/rendering_method")
	if typeof(method) == TYPE_STRING and not str(method).is_empty():
		var m: String = str(method)
		if m == "gl_compatibility":
			return "OpenGL Compatibility"
		if m == "gl_forward":
			return "OpenGL Forward"
		if m == "forward_plus":
			return "Forward+ (Vulkan)"
		if m == "forward_mobile":
			return "Forward Mobile (Vulkan)"
		return m
	if typeof(feats) == TYPE_ARRAY:
		for f in feats:
			if str(f) == "GL Compatibility":
				return "OpenGL Compatibility"
			if str(f) == "Vulkan":
				return "Vulkan"
	return "OpenGL Compatibility (defaut projet)"

func _next_tier() -> void:
	# Encore des paliers pour le batiment courant ?
	if tier_idx < TIERS.size() and building_idx < BUILDINGS.size():
		var tier: Dictionary = TIERS[tier_idx]
		tier_idx += 1
		_run(current_b, tier)
		return
	# Batiment termine : ecrire le rapport et passer au suivant.
	var b: String = current_b
	_write_report(b)
	tier_idx = 0
	building_idx += 1
	if building_idx < BUILDINGS.size():
		_next()
	else:
		_finish()

func _write_report(building: String) -> void:
	var bres: Dictionary = results.get(building, {})
	var nominal_pass: bool = bool(bres.get("nominal_pass", false))
	var any_pass: bool = false
	for tid in bres.get("tiers", {}).keys():
		if bool(bres["tiers"][tid].get("passe", false)):
			any_pass = true
			break
	bres["building"] = building
	bres["nominal"] = nominal_pass
	bres["any_tier_pass"] = any_pass
	bres["seuil_fps_1pct_low"] = 30
	bres["mesure"] = "p99 frame time <= 33,3 ms (FPS 1% low >= 30)"
	var path: String = REPORTS_DIR + "bench_godot_%s.json" % building
	_dir_ensure(REPORTS_DIR)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(bres, "\t"))
		f.close()
		print("bench : rapport ecrit %s" % path)

func _dir_ensure(path: String) -> void:
	var d: DirAccess = DirAccess.open(path)
	if d == null:
		DirAccess.make_dir_recursive_absolute(path)

func _finish() -> void:
	var all_nominal: bool = true
	var any_building: bool = false
	for b in BUILDINGS:
		var bres: Dictionary = results.get(b, {})
		if bres.is_empty():
			all_nominal = false
			continue
		any_building = true
		if not bool(bres.get("nominal_pass", false)):
			all_nominal = false
	print("===== BENCHMARK GODOT 30 FPS =====")
	print("Renderer : %s" % _renderer_name())
	print("Resolution : %dx%d" % [WIDTH, HEIGHT])
	print("Seuil : FPS 1%% low >= 30 (p99 frame time <= 33,3 ms) a 1440x900 Nominal")
	for b in BUILDINGS:
		var bres: Dictionary = results.get(b, {})
		if bres.is_empty():
			print("%s : sans resultat" % b)
			continue
		var np: bool = bool(bres.get("nominal_pass", false))
		print("%s : nominal %s" % [b, "PASS" if np else "FAIL"])
		for tid in bres.get("tiers", {}).keys():
			var tr: Dictionary = bres["tiers"][tid]
			if tr.get("skipped"):
				print("   - %s : saute (%s)" % [tid, str(tr.get("reason", ""))])
				continue
			print("   - %s : p99=%.2f ms, fps_1pct_low=%.1f, fps_moyen=%.1f %s" % [
				tid, float(tr.get("p99_ms", 0)), float(tr.get("fps_1pct_low", 0)),
				float(tr.get("fps_moyen", 0)), "PASS" if bool(tr.get("passe", false)) else "FAIL",
			])
	print("Verdict : %s" % (
		"TOUS LES BATIMENTS tiennent le seuil (Nominal)" if all_nominal
		else "SEUIL NON TENU en Nominal sur au moins un batiment"
	))
	var code: int = 0 if (all_nominal and any_building) else 1
	get_tree().quit(code)
