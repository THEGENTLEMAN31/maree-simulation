class_name MareeActorManager
extends RefCounted
## Gestionnaire des personnages 3D Quaternius CC0 (HUMAN_H = 1.72 m), anneaux discrets,
## sélection par rayon et dispersion réaliste sur les trottoirs après évacuation.

const ActorScript = preload("res://scripts/v3/actor_node.gd")
const ModelsScript = preload("res://scripts/v3/actor_models.gd")

const HUMAN_H: float = 1.72
const BELIEF_COLORS: Dictionary = {
	"A": Color("#38bdf8"), "B": Color("#f59e0b"), "C": Color("#f472b6"),
	"D": Color("#34d399"), "E": Color("#a78bfa"),
}
const NO_BELIEF: Color = Color("#64748b")

var actor_root: Node3D
var actors: Dictionary = {}
var char_models: Array[String] = []
var ext_spots: Array[Vector2] = []
var ext_assigned: Dictionary = {}
var show_all_rings: bool = false

var _models: ModelsScript = ModelsScript.new()
var _bounds: Rect2 = Rect2(0, 0, 50, 34)
var _exit_nodes: Dictionary = {}
var _exit_center: Dictionary = {}
var _elev_fn: Callable


static func belief_color(b: String) -> Color:
	return BELIEF_COLORS.get(b, NO_BELIEF) as Color


static func find_nodes(n: Node, type_name: String, out: Array) -> void:
	ModelsScript.find_nodes(n, type_name, out)


func setup(root_node: Node3D, elev_callable: Callable) -> void:
	actor_root = root_node
	_elev_fn = elev_callable
	char_models = _models.scan_character_models()


func set_world_context(bounds: Rect2, exit_nodes: Dictionary, exit_center: Dictionary) -> void:
	_bounds = bounds
	_exit_nodes = exit_nodes
	_exit_center = exit_center


func set_show_all_rings(show: bool) -> void:
	show_all_rings = show
	for k in actors:
		var a: ActorScript = actors[k]
		a.show_belief_ring = show


func clear_all() -> void:
	for k in actors:
		var node: Node3D = actors[k]
		_clear_meshes(node)
		node.queue_free()
	actors.clear()
	ext_spots.clear()
	ext_assigned.clear()


func _clear_meshes(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).mesh = null
	for c in n.get_children():
		_clear_meshes(c)


func apply_position(
	aid: String, e: Dictionary, sim_level: String, selected: String, smoke_or_hazards: Dictionary
) -> void:
	var p: Variant = e.get("pos")
	if typeof(p) != TYPE_ARRAY or (p as Array).size() < 2 or actor_root == null:
		return
	var lid: String = _s(e, "level", sim_level)
	var a: ActorScript = actors.get(aid)
	if a == null:
		a = _make_actor(aid, _s(e, "profile", "visiteur"), sim_level)
		actors[aid] = a
		a.selected = (aid == selected)
		a.show_belief_ring = show_all_rings
		apply_belief(a, e)
	a.level_id = lid
	if bool(e.get("evacuated", false)) or a.evacuated:
		mark_actor_evacuated(a, e)
		return
	a.goal = Vector3(float(p[0]), _elev(lid), float(p[1]))
	refresh_threat(a, smoke_or_hazards)


func apply_decision(aid: String, e: Dictionary, action: String) -> void:
	var a: ActorScript = actors.get(aid)
	if a == null:
		return
	a.archetype = _s(e, "profile", "visiteur")
	a.intention = action
	apply_belief(a, e)
	if action == "guide":
		a.emote_until = Time.get_ticks_msec() / 1000.0 + 2.2
	elif action == "search":
		a.hesitate_until = Time.get_ticks_msec() / 1000.0 + 1.1


func apply_belief(a: ActorScript, e: Dictionary) -> void:
	if a.evacuated:
		a.ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.65)
		a.ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		return
	a.set_belief(belief_color(_s(e, "belief")))


func mark_actor_evacuated(a: ActorScript, e: Dictionary) -> void:
	var was_evac: bool = a.evacuated
	a.evacuated = true
	a.threatened = false
	a.threat.visible = false
	a.ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.65)
	a.ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if was_evac and ext_assigned.has(a.aid):
		return
	a.visible = true
	a.ext_despawned = false
	a.ext_fading = false
	a.ext_fade_t = 0.0
	a.body.scale = Vector3.ONE
	var last_pos: Vector2 = (
		Vector2(a.position.x, a.position.z) if a.snapped else Vector2(a.goal.x, a.goal.z)
	)
	if last_pos == Vector2.ZERO and typeof(e.get("pos")) == TYPE_ARRAY:
		var ep: Array = e["pos"]
		if ep.size() >= 2:
			last_pos = Vector2(float(ep[0]), float(ep[1]))
	if not a.snapped and last_pos != Vector2.ZERO:
		a.position = Vector3(last_pos.x, _elev(a.level_id), last_pos.y)
		a.snapped = true
	var assign: Dictionary = _assign_street_dispersal(a.aid, last_pos, a.level_id)
	var wps_copy: Array[Vector3] = []
	for wp in assign["waypoints"]:
		wps_copy.append(wp as Vector3)
	a.ext_waypoints = wps_copy
	a.ext_look_at = assign["look_at"]
	a.ext_arrived = false


func refresh_all_threats(smoke_or_hazards: Dictionary) -> void:
	for k in actors:
		refresh_threat(actors[k] as ActorScript, smoke_or_hazards)


func refresh_threat(a: ActorScript, smoke_or_hazards: Dictionary) -> void:
	if a.evacuated or smoke_or_hazards.is_empty():
		a.threatened = false
		return
	var pos2: Vector2 = Vector2(a.goal.x, a.goal.z)
	if smoke_or_hazards.has("pos") and smoke_or_hazards.has("radius"):
		a.threatened = _hazard_hits(a, pos2, smoke_or_hazards)
		return
	for hid in smoke_or_hazards:
		var hd: Variant = smoke_or_hazards[hid]
		if typeof(hd) == TYPE_DICTIONARY and _hazard_hits(a, pos2, hd as Dictionary):
			a.threatened = true
			return
	a.threatened = false


func _hazard_hits(a: ActorScript, pos2: Vector2, d: Dictionary) -> bool:
	if not d.has("pos") or not d.has("radius"):
		return false
	var inten: float = float(d.get("intensity", 1.0))
	var h_lv: String = _s(d, "level", "")
	if not h_lv.is_empty() and h_lv != a.level_id and inten < 2.0:
		return false
	var sp: Vector2 = d["pos"]
	return pos2.distance_to(sp) < float(d["radius"]) * (1.2 + 0.3 * inten)


func set_selected(aid: String) -> void:
	for k in actors:
		(actors[k] as ActorScript).selected = (str(k) == aid)


func update_actors(
	delta: float, now: float, agents: Dictionary, paused: bool, sim_speed: float
) -> void:
	var ext_delta: float = 0.0 if paused else delta * clampf(sim_speed, 0.5, 4.0)
	for aid in actors:
		var a: ActorScript = actors[aid]
		if a.evacuated:
			a.step_evacuated(ext_delta, now)
			continue
		var e: Dictionary = agents.get(aid, {})
		var face: Variant = null
		var bel: String = _s(e, "belief")
		if _exit_center.has(bel):
			face = _exit_center[bel]
		a.step(delta, now, face)


func count_evacuated() -> int:
	var n: int = 0
	for k in actors:
		if (actors[k] as ActorScript).evacuated:
			n += 1
	return n


func state_label(aid: String, agents: Dictionary) -> String:
	var e: Dictionary = agents.get(aid, {})
	var a: ActorScript = actors.get(aid)
	var out: String = "[IDLE]"
	if bool(e.get("evacuated", false)):
		out = "[EVACUATED]"
	elif a != null and a.threatened:
		out = "[SMOKE DETECTED]"
	else:
		match _s(e, "intention"):
			"guide":
				out = "[GUIDING]"
			"go_exit":
				out = "[→ EXIT %s]" % _s(e, "intention_target", _s(e, "belief", "?"))
			"search":
				out = "[SEARCHING]"
			"stay":
				out = "[HOLDING]"
	return out


func pick_actor(from: Vector3, dir: Vector3) -> String:
	var best: String = ""
	var best_t: float = INF
	for aid in actors:
		var a: ActorScript = actors[aid]
		if not a.visible:
			continue
		var c: Vector3 = a.position + Vector3(0.0, 0.9, 0.0)
		var t: float = (c - from).dot(dir)
		if t <= 0.0:
			continue
		var d: float = (from + dir * t).distance_to(c)
		var tol: float = 0.55 + t * 0.012
		if d < tol and t < best_t:
			best_t = t
			best = str(aid)
	return best


func _elev(lid: String) -> float:
	if _elev_fn.is_valid():
		return float(_elev_fn.call(lid))
	return 0.0


func _s(d: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = d.get(key, null)
	return fallback if v == null else str(v)


func _unshaded(c: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _ground_mesh(arr_pts: Array[Vector3]) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(arr_pts)
	var m: ArrayMesh = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


func _make_actor(aid: String, archetype: String, sim_level: String) -> ActorScript:
	var a: ActorScript = ActorScript.new()
	a.aid = aid
	a.archetype = archetype
	a.name = "Actor_%s" % aid
	var salt: int = _salt_of(aid)
	a.anim_offset = float(salt % 97) / 97.0
	a.speed_jitter = 0.93 + 0.14 * (float((salt * 13) % 100) / 100.0)
	a.phase = a.anim_offset * TAU
	a.body = Node3D.new()
	a.add_child(a.body)
	_models.attach_body(a)
	_attach_ground_markers(a)
	a.level_id = sim_level
	actor_root.add_child(a)
	return a


func _attach_ground_markers(a: ActorScript) -> void:
	a.ground = Node3D.new()
	a.add_child(a.ground)
	a.ring_mat = _unshaded(Color(NO_BELIEF.r, NO_BELIEF.g, NO_BELIEF.b, 0.72))
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.32
	tm.outer_radius = 0.36
	tm.rings = 24
	tm.ring_segments = 6
	a.ring = MeshInstance3D.new()
	a.ring.mesh = tm
	a.ring.material_override = a.ring_mat
	a.ring.position.y = 0.03
	a.ring.scale = Vector3(1.0, 0.22, 1.0)
	a.ring.visible = show_all_rings
	a.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.ground.add_child(a.ring)
	a.chev_mat = _unshaded(Color(NO_BELIEF.r, NO_BELIEF.g, NO_BELIEF.b, 0.72))
	a.chevron = MeshInstance3D.new()
	a.chevron.mesh = _ground_mesh([
		Vector3(0.0, 0.04, 0.72), Vector3(-0.16, 0.04, 0.48), Vector3(0.0, 0.04, 0.56),
		Vector3(0.0, 0.04, 0.72), Vector3(0.0, 0.04, 0.56), Vector3(0.16, 0.04, 0.48),
	])
	a.chevron.material_override = a.chev_mat
	a.chevron.visible = show_all_rings
	a.chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(a.chevron)
	a.threat_mat = _unshaded(Color(1.0, 0.2, 0.2, 0.45))
	var tt: TorusMesh = TorusMesh.new()
	tt.inner_radius = 0.44
	tt.outer_radius = 0.48
	a.threat = MeshInstance3D.new()
	a.threat.mesh = tt
	a.threat.material_override = a.threat_mat
	a.threat.position.y = 0.025
	a.threat.scale = Vector3(1.0, 0.2, 1.0)
	a.threat.visible = false
	a.threat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(a.threat)


func _salt_of(aid: String) -> int:
	var salt: int = 0
	for ch in aid.to_utf8_buffer():
		salt = (salt * 31 + int(ch)) % 1000003
	return salt


func _closest_exit_for_evac(pos2: Vector2, level_id: String) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for eid in _exit_nodes:
		var info: Dictionary = _exit_nodes[eid]
		if _s(info, "level", level_id) != level_id:
			continue
		var ctr: Vector3 = info.get("center", Vector3.ZERO)
		var mid: Vector2 = info.get("mid", Vector2(ctr.x, ctr.z))
		var d: float = pos2.distance_to(mid)
		if d < best_d:
			best_d = d
			best = info
	if best.is_empty():
		for eid in _exit_nodes:
			var info: Dictionary = _exit_nodes[eid]
			var ctr: Vector3 = info.get("center", Vector3.ZERO)
			var mid: Vector2 = info.get("mid", Vector2(ctr.x, ctr.z))
			var d: float = pos2.distance_to(mid)
			if d < best_d:
				best_d = d
				best = info
	return best


func _assign_street_dispersal(aid: String, last_pos: Vector2, level_id: String) -> Dictionary:
	if ext_assigned.has(aid):
		return ext_assigned[aid]
	var ex: Dictionary = _closest_exit_for_evac(last_pos, level_id)
	var mid: Vector2 = last_pos
	var nrm: Vector2 = Vector2(0.0, 1.0)
	var along: Vector2 = Vector2(-1.0, 0.0)
	if not ex.is_empty() and ex.has("mid") and ex.has("normal"):
		mid = ex["mid"]
		nrm = (ex["normal"] as Vector2).normalized()
		along = (ex.get("along", Vector2(-nrm.y, nrm.x)) as Vector2).normalized()
	else:
		nrm = (last_pos - _bounds.get_center()).normalized()
		if nrm.length() < 0.01:
			nrm = Vector2(0.0, 1.0)
		along = Vector2(-nrm.y, nrm.x)
	var salt: int = _salt_of(aid)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = salt + 409
	var dir_sign: float = -1.0 if (salt % 2 == 0) else 1.0
	var sidewalk_d: float = rng.randf_range(2.2, 3.8)
	var lateral_jit: float = rng.randf_range(-0.65, 0.65)
	var walk_dist: float = rng.randf_range(18.0, 26.0)
	var door_elev: float = _elev(level_id)
	var wps: Array[Vector3] = []
	var door_out: Vector2 = mid + nrm * 1.15 + along * (lateral_jit * 0.35)
	if (last_pos - mid).dot(nrm) <= 1.0:
		wps.append(Vector3(door_out.x, door_elev, door_out.y))
	if door_elev > 0.15:
		var stair_foot: Vector2 = mid + nrm * 1.9 + along * (dir_sign * 2.8)
		wps.append(Vector3(stair_foot.x, 0.02, stair_foot.y))
	var sidewalk_entry: Vector2 = mid + nrm * sidewalk_d + along * (dir_sign * 2.2 + lateral_jit)
	wps.append(Vector3(sidewalk_entry.x, 0.02, sidewalk_entry.y))
	var street_end: Vector2 = (
		mid + nrm * clampf(sidewalk_d + rng.randf_range(-0.35, 0.35), 2.0, 4.1)
		+ along * (dir_sign * walk_dist)
	)
	wps.append(Vector3(street_end.x, 0.02, street_end.y))
	ext_spots.append(street_end)
	var res: Dictionary = {
		"waypoints": wps,
		"look_at": Vector3(street_end.x, 0.02, street_end.y),
	}
	ext_assigned[aid] = res
	return res
