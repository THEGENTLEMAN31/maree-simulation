extends Node3D
## Observatoire 3D de MARÉE v3 — monde 100 % piloté par les données.
##
## Le bâtiment n'est PAS codé ici : il est construit à partir de la trame
## `world` du serveur (niveaux, contours, trous, obstacles, espaces, issues,
## liaisons verticales, foyers). Hors ligne (`MAREE_DEMO=1`), le même
## constructeur lit `res://assets/world/<id>.json`.
##
## Repère : plan (x, y) en mètres + élévation  ->  Godot Vector3(x, élévation, y).
##
## Variables d'environnement :
##   MAREE_DEMO=1          population de démonstration, aucun serveur
##   MAREE_WS_URL          défaut ws://127.0.0.1:8766
##   MAREE_LEVEL=L0|L1|cut niveau affiché
##   MAREE_SMOKE=0         pas de fumée en démo
##   MAREE_WORLD           monde de démo (défaut mall_aubel)
##   MAREE_FPS=1           journalise les fps
##
## Caméras : orbite libre (défaut) · suivi d'un agent (F) · Esc relâche.
## Touches : 1 = L0, 2 = L1, 3 = coupe, F = suivre, Échap = libérer, Home = vue d'ensemble.

const BELIEF_COLORS := {
	"A": Color("#38bdf8"), "B": Color("#f59e0b"), "C": Color("#f472b6"),
	"D": Color("#34d399"), "E": Color("#a78bfa"),
}
const NO_BELIEF := Color("#64748b")
const PANEL_BG := Color(0.043, 0.067, 0.106, 0.86)   # #0b111b @ 86 %
const CYAN := Color("#22d3ee")
const SLATE := Color("#334155")
const INK := Color("#e2e8f0")
const DIM := Color("#94a3b8")
const WARN := Color("#fbbf24")
const RED := Color("#ef4444")
const GREEN := Color("#22c55e")

const BANNER_S := 9.0
const HEARING_R := 8.0
const HUMAN_H := 1.7
const WALL_T := 0.3
const CUT_SCALE := 0.28

const KIND_TEX := {
	"hall": "marble_01", "atrium": "marble_01", "rotonde": "marble_01",
	"entree": "interior_tiles", "passage": "interior_tiles", "food": "interior_tiles",
	"galerie": "herringbone_parquet", "gallery": "herringbone_parquet",
	"musee": "herringbone_parquet", "boutique": "Carpet016", "shop": "Carpet016",
}
const POLY_HAVEN := "res://assets/textures/poly_haven/"
const AMBIENT := "res://assets/textures/ambientcg/"
const CHAR_DIR := "res://assets/models/kenney/mini-characters/"
const BENCH_GLTF := "res://assets/models/poly_haven/painted_wooden_bench_1k/painted_wooden_bench_1k.gltf"
const ARCHETYPE_MODEL := {
	"visiteur": 0, "habitue": 1, "famille": 2, "agent_de_securite": 3,
}


## Un personnage : corps animé + anneau de croyance + chevron + anneau de menace.
class Actor extends Node3D:
	var aid := ""
	var archetype := "visiteur"
	var body: Node3D
	var ground: Node3D
	var chevron: MeshInstance3D
	var ring: MeshInstance3D
	var threat: MeshInstance3D
	var ring_mat: StandardMaterial3D
	var chev_mat: StandardMaterial3D
	var threat_mat: StandardMaterial3D
	var anim: AnimationPlayer
	var roles: Dictionary = {}
	var cur_role := ""
	var fallback_rig := false
	var goal := Vector3.ZERO
	var vel := Vector3.ZERO
	var yaw := 0.0
	var ground_yaw := 0.0
	var phase := 0.0
	var speed := 0.0
	var emote_until := 0.0
	var evacuated := false
	var threatened := false
	var selected := false
	var level_id := "L0"
	var snapped := false

	func step(delta: float, now: float, face_to: Variant) -> void:
		var prev := position
		if not snapped:
			position = goal
			snapped = true
		else:
			position = position.lerp(goal, 1.0 - exp(-delta * 6.0))
		var v := (position - prev) / maxf(delta, 0.0001)
		vel = vel.lerp(v, 1.0 - exp(-delta * 8.0))
		speed = Vector2(vel.x, vel.z).length()
		if speed > 0.2:
			yaw = lerp_angle(yaw, atan2(vel.x, vel.z), 1.0 - exp(-delta * 10.0))
		body.rotation.y = yaw
		# chevron : vers l'issue crue, sinon vers le cap
		var gy := yaw
		if face_to is Vector3:
			var d: Vector3 = (face_to as Vector3) - position
			if Vector2(d.x, d.z).length() > 0.5:
				gy = atan2(d.x, d.z)
		ground_yaw = lerp_angle(ground_yaw, gy, 1.0 - exp(-delta * 8.0))
		chevron.rotation.y = ground_yaw
		phase += delta * (4.0 + speed * 3.0)
		var want := "idle"
		if emote_until > now:
			want = "emote"
		elif speed > 1.9 or (threatened and speed > 0.5):
			want = "sprint"
		elif speed > 0.25:
			want = "walk"
		_play(want)
		if fallback_rig:
			body.position.y = absf(sin(phase)) * 0.06 * clampf(speed, 0.0, 2.0)
			body.rotation.z = sin(phase) * 0.05 * clampf(speed, 0.0, 2.0)
		var s := 1.28 if selected else 1.0
		ring.scale = ring.scale.lerp(Vector3(s, 1, s), 1.0 - exp(-delta * 10.0))
		threat.visible = threatened and not evacuated
		if threat.visible:
			var k := 0.5 + 0.5 * sin(now * 6.0)
			threat_mat.albedo_color = Color(1.0, 0.18, 0.18, 0.35 + 0.5 * k)
			threat.scale = Vector3.ONE * (1.0 + 0.25 * k)

	func _play(role: String) -> void:
		if role == cur_role:
			if anim != null and role == "walk" and roles.has("walk"):
				anim.speed_scale = clampf(speed / 1.3, 0.6, 1.8)
			return
		cur_role = role
		if anim == null or not roles.has(role):
			return
		anim.speed_scale = 1.0
		anim.play(str(roles[role]), 0.2)

	func set_belief(c: Color) -> void:
		ring_mat.albedo_color = c
		chev_mat.albedo_color = c


# --- état réseau / protocole ----------------------------------------
var _ws := WebSocketPeer.new()
var _demo := false
var _live := false
var _protocol_v := 3
var _status := "connexion…"
var _run_id := ""
var _world_id := ""
var _world: Dictionary = {}
var _available_worlds: Array = []
var _policies: Array = []
var _policy := ""
var _caps: Array = []
var _last_cmd: Dictionary = {}
var _sim_level := "L0"
var _snap: Dictionary = {}
var _tick := 0
var _agents: Dictionary = {}          # aid -> entrée (profil, croyance, décision…)
var _closed_exits: Dictionary = {}
var _smoke: Dictionary = {}
var _ind: Dictionary = {}
var _evacuated := 0
var _total_agents := 0
var _dossier: Dictionary = {}
var _selected := ""
var _announcement := ""
var _announcement_at := -1000.0
var _notes: Array[String] = []
var _speech_links: Array = []
var _last_click_m := Vector2(-1.0, -1.0)
var _dossier_dirty := true
var _dossier_t := 0.0

# --- monde 3D ---------------------------------------------------------
var _world_root: Node3D
var _actor_root: Node3D
var _fx_root: Node3D
var _level_nodes: Dictionary = {}     # lid -> {root, walls, elev, height}
var _level_order: Array = []
var _exit_nodes: Dictionary = {}      # eid -> {mats, label, badge_mat, center, level}
var _exit_center: Dictionary = {}     # eid -> Vector3
var _bounds := Rect2(0, 0, 50, 34)
var _floor_mode := "cut"
var _mat_cache: Dictionary = {}
var _tex_cache: Dictionary = {}
var _char_models: Array = []
var _model_cache: Dictionary = {}
var _actors: Dictionary = {}          # aid -> Actor
var _smoke_fx: Node3D
var _smoke_ring: MeshInstance3D
var _smoke_label: Label3D
var _waves: Array = []
var _click_marker: MeshInstance3D
var _overlay: MeshInstance3D
var _overlay_mesh := ImmediateMesh.new()
var _overlay_drawn := false
var _perception: MeshInstance3D
var _callout: Label3D
var _sun: DirectionalLight3D

# --- caméra -----------------------------------------------------------
var _cam: Camera3D
var _cam_mode := "free"               # free | follow
var _target := Vector3(24, 0, 16)
var _dist := 60.0
var _yaw := 0.0
var _pitch := 0.9
var _d_target := Vector3(24, 0, 16)
var _d_dist := 60.0
var _d_yaw := 0.0
var _d_pitch := 0.9
var _follow_off := 0.45
var _rmb := false
var _mmb := false

# --- démo ---------------------------------------------------------------
var _demo_agents: Array = []
var _demo_t := 0.0

# --- HUD ------------------------------------------------------------------
var _hud: CanvasLayer
var _status_lbl: Label
var _stats_lbl: Label
var _pills: Dictionary = {}
var _world_pick: OptionButton
var _level_pick: OptionButton
var _policy_pick: OptionButton
var _switch_btn: Button
var _kpi_vals: Dictionary = {}
var _drawer: PanelContainer
var _drawer_toggle: Button
var _announce_edit: LineEdit
var _exit_pick: OptionButton
var _inject_buttons: Array[Button] = []
var _hint: Label
var _dossier_panel: PanelContainer
var _dossier_title: Label
var _dossier_text: RichTextLabel
var _follow_btn: Button
var _banner: PanelContainer
var _banner_lbl: Label
var _notes_lbl: Label
var _fps_t := 0.0
var _fps_n := 0
var _fps_on := false


# ======================================================================
# Cycle de vie
# ======================================================================
func _ready() -> void:
	_demo = OS.get_environment("MAREE_DEMO") == "1"
	_fps_on = OS.get_environment("MAREE_FPS") == "1"
	var view := _view_mode()
	if view == "iso" or view == "top":
		call_deferred("_swap_to", "res://scenes/%s.tscn" % view)
		return
	var lvl := OS.get_environment("MAREE_LEVEL")
	if lvl in ["L0", "L1", "cut"]:
		_floor_mode = lvl
	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)
	_actor_root = Node3D.new()
	_actor_root.name = "Actors"
	add_child(_actor_root)
	_fx_root = Node3D.new()
	_fx_root.name = "Fx"
	add_child(_fx_root)
	_build_environment()
	_build_camera()
	_build_overlay_nodes()
	_scan_character_models()
	_build_hud()
	_ws.inbound_buffer_size = 8 * 1024 * 1024
	_ws.outbound_buffer_size = 1 * 1024 * 1024
	if _demo:
		_load_demo_world(OS.get_environment("MAREE_WORLD"))
		_populate_demo()
	else:
		var url := OS.get_environment("MAREE_WS_URL")
		if url.is_empty():
			url = "ws://127.0.0.1:8766"
		var err := _ws.connect_to_url(url)
		if err != OK:
			_status = "connexion impossible : %s" % url


func _view_mode() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			return a.split("=")[1]
	for a in OS.get_cmdline_args():
		if a.begins_with("--view="):
			return a.split("=")[1]
	var env := OS.get_environment("MAREE_VIEW")
	if env != "":
		return env
	return "3d"


func _swap_to(path: String) -> void:
	get_tree().change_scene_to_file(path)


func _process(delta: float) -> void:
	if _world_root == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not _demo:
		_ws.poll()
		while _ws.get_available_packet_count() > 0:
			_handle(_ws.get_packet().get_string_from_utf8())
		match _ws.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				if _status == "connexion…" or _status == "déconnecté":
					_status = "connecté"
			WebSocketPeer.STATE_CLOSED:
				if _status != "terminé":
					_status = "déconnecté"
	else:
		_demo_step(delta)
	_update_actors(delta, now)
	_update_exits(now)
	_update_fx(delta, now)
	_update_camera(delta)
	_update_overlay(now)
	_update_hud(now)
	if _fps_on:
		_fps_n += 1
		if now - _fps_t >= 1.0:
			print("3d fps : %d" % int(round(_fps_n / maxf(now - _fps_t, 0.001))))
			_fps_n = 0
			_fps_t = now


# ======================================================================
# Environnement, lumière, caméra
# ======================================================================
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#070b12")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#9fb4d0")
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-58, -32, 0)
	_sun.light_energy = 0.95
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	_sun.shadow_bias = 0.06
	add_child(_sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 150, 0)
	fill.light_energy = 0.28
	add_child(fill)


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "Camera"
	_cam.fov = 50.0
	_cam.near = 0.15
	_cam.far = 700.0
	_cam.current = true
	add_child(_cam)
	_apply_camera_now()


func _frame_overview() -> void:
	var c := _bounds.get_center()
	var span := maxf(_bounds.size.x, _bounds.size.y)
	_d_target = Vector3(c.x, _elev_of(_sim_level) * 0.5, c.y)
	_d_dist = clampf(span * 1.25, 12.0, 260.0)
	_d_yaw = 0.0
	_d_pitch = 0.95
	_cam_mode = "free"


func _apply_camera_now() -> void:
	_target = _d_target
	_dist = _d_dist
	_yaw = _d_yaw
	_pitch = _d_pitch
	_place_camera()


func _place_camera() -> void:
	var cp := cos(_pitch)
	var off := Vector3(sin(_yaw) * cp, sin(_pitch), cos(_yaw) * cp) * _dist
	_cam.global_position = _target + off
	_cam.look_at(_target, Vector3.UP)


func _update_camera(delta: float) -> void:
	if _cam == null:
		return
	# pan clavier (ZQSD/WASD) seulement si aucun champ de saisie n'a le focus
	if _cam_mode == "free" and get_viewport().gui_get_focus_owner() == null:
		var mv := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			mv.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			mv.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			mv.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			mv.x += 1.0
		if mv != Vector2.ZERO:
			_pan(mv.normalized() * delta * _d_dist * 0.7)
	if _cam_mode == "follow":
		var a: Actor = _actors.get(_selected)
		if a == null or a.evacuated:
			release_follow()
		else:
			_d_target = a.position + Vector3(0, 1.25, 0)
			_d_dist = clampf(_d_dist, 3.0, 9.0)
			_d_yaw = a.yaw + PI + _follow_off
			_d_pitch = clampf(_d_pitch, 0.15, 0.9)
	var k := 1.0 - exp(-delta * 7.0)
	_target = _target.lerp(_d_target, k)
	_dist = lerpf(_dist, _d_dist, k)
	_yaw = lerp_angle(_yaw, _d_yaw, k)
	_pitch = lerpf(_pitch, _d_pitch, k)
	_place_camera()


func _pan(v: Vector2) -> void:
	var right := Vector3(cos(_d_yaw), 0, -sin(_d_yaw))
	var fwd := Vector3(-sin(_d_yaw), 0, -cos(_d_yaw))
	_d_target += right * v.x + fwd * -v.y
	_d_target.x = clampf(_d_target.x, _bounds.position.x - 10.0, _bounds.end.x + 10.0)
	_d_target.z = clampf(_d_target.z, _bounds.position.y - 10.0, _bounds.end.y + 10.0)


## Public (capture / tests) : "overview" | "followup" | "closeup"
func set_camera_mode(mode: String) -> void:
	match mode:
		"overview":
			release_follow()
			_frame_overview()
			_apply_camera_now()
		"followup":
			if _selected.is_empty() and not _actors.is_empty():
				select_agent(str(_actors.keys()[0]))
			follow_selected()
			_apply_camera_now()
		"closeup":
			if _selected.is_empty() and not _actors.is_empty():
				select_agent(str(_actors.keys()[0]))
			var a: Actor = _actors.get(_selected)
			_cam_mode = "free"
			if a != null:
				_d_target = a.position + Vector3(0, 1.0, 0)
			_d_dist = 3.4
			_d_pitch = 0.42
			_d_yaw = 0.6
			_apply_camera_now()


func follow_selected() -> void:
	if _selected.is_empty() or not _actors.has(_selected):
		return
	_cam_mode = "follow"
	_d_dist = 5.6
	_d_pitch = 0.58
	_follow_off = 0.45
	_sync_follow_button()


func release_follow() -> void:
	if _cam_mode == "follow":
		_cam_mode = "free"
		_d_dist = clampf(_d_dist * 3.5, 14.0, 80.0)
		_d_pitch = 0.8
	_sync_follow_button()


func toggle_follow() -> void:
	if _cam_mode == "follow":
		release_follow()
	else:
		follow_selected()


func _sync_follow_button() -> void:
	if _follow_btn != null:
		_follow_btn.set_pressed_no_signal(_cam_mode == "follow")
		_follow_btn.text = "Suivi actif · Échap" if _cam_mode == "follow" else "Suivre (F)"


# ======================================================================
# Entrées
# ======================================================================
func _unhandled_input(event: InputEvent) -> void:
	if _cam == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_d_dist = clampf(_d_dist * 0.88, 3.0, 260.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_d_dist = clampf(_d_dist * 1.14, 3.0, 260.0)
			MOUSE_BUTTON_RIGHT:
				_rmb = mb.pressed
			MOUSE_BUTTON_MIDDLE:
				_mmb = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_click(mb.position)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _rmb:
			if _cam_mode == "follow":
				_follow_off -= mm.relative.x * 0.006
			else:
				_d_yaw -= mm.relative.x * 0.006
			_d_pitch = clampf(_d_pitch + mm.relative.y * 0.005, 0.08, 1.5)
		elif _mmb and _cam_mode == "free":
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * _d_dist * 0.0016)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_1:
				set_floor_mode("L0")
			KEY_2:
				set_floor_mode("L1")
			KEY_3:
				set_floor_mode("cut")
			KEY_F:
				toggle_follow()
			KEY_ESCAPE:
				if _cam_mode == "follow":
					release_follow()
				else:
					select_agent("")
			KEY_HOME:
				_frame_overview()


func _click(pos: Vector2) -> void:
	var from := _cam.project_ray_origin(pos)
	var dir := _cam.project_ray_normal(pos)
	var best := ""
	var best_t := INF
	for aid in _actors:
		var a: Actor = _actors[aid]
		if a.evacuated or not a.visible:
			continue
		var c := a.position + Vector3(0, 0.9, 0)
		var t := (c - from).dot(dir)
		if t <= 0.0:
			continue
		var d := (from + dir * t).distance_to(c)
		var tol := 0.55 + t * 0.012
		if d < tol and t < best_t:
			best_t = t
			best = str(aid)
	if not best.is_empty():
		select_agent(best)
		return
	var plane := Plane(Vector3.UP, _elev_of(_sim_level))
	var hit: Variant = plane.intersects_ray(from, dir)
	if hit is Vector3:
		var h: Vector3 = hit
		_last_click_m = Vector2(h.x, h.z)
		_click_marker.position = Vector3(h.x, _elev_of(_sim_level) + 0.05, h.z)
		_click_marker.visible = true
		_hint.text = "Point (%.1f, %.1f) m — « Fumée ici » y fait naître la fumée" % [h.x, h.z]


func set_floor_mode(mode: String) -> void:
	_floor_mode = mode
	_apply_floor_mode()


## Public : sélectionne un agent (vide = désélection). Retourne vrai si trouvé.
func select_agent(aid: String) -> bool:
	if aid.is_empty():
		_selected = ""
		if _cam_mode == "follow":
			release_follow()
	else:
		if not _actors.has(aid):
			return false
		_selected = aid
		_request_dossier()
	for k in _actors:
		(_actors[k] as Actor).selected = (str(k) == _selected)
	_dossier_dirty = true
	return true


func _request_dossier() -> void:
	if _selected.is_empty():
		return
	_send({"type": "agent", "agent": _selected}, true)


# ======================================================================
# Protocole v3
# ======================================================================
func _send(command: Dictionary, quiet: bool = false) -> bool:
	_last_cmd = command
	if _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		if not quiet:
			_note("✖ socket fermée : rien n'a été envoyé")
		return false
	_ws.send_text(JSON.stringify(command))
	return true


func _note(text: String) -> void:
	_notes.append(text)
	while _notes.size() > 3:
		_notes.pop_front()


func _s(d: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = d.get(key, null)
	return fallback if v == null else str(v)


func _aid_of(raw: String) -> String:
	if raw.is_valid_int():
		return "A%02d" % int(raw)
	return raw


func _handle(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var m: Dictionary = parsed
	match _s(m, "type"):
		"hello":
			_handle_hello(m)
		"world":
			_handle_world(m)
		"snapshot":
			_handle_snapshot(m)
		"decision":
			_handle_decision(m)
		"evacuated":
			_handle_evacuated(m)
		"hazard":
			_handle_hazard(m)
		"message":
			_handle_message(m)
		"crowd":
			_handle_crowd(m)
		"agent_dossier":
			_handle_dossier(m)
		"ack":
			var q: Variant = m.get("queued", {})
			_note("✔ %s en file" % (_s(q as Dictionary, "kind", "?") if typeof(q) == TYPE_DICTIONARY else _s(m, "kind", "?")))
		"error":
			var msg := _s(m, "reason", "")
			if msg.is_empty() and typeof(m.get("error")) == TYPE_DICTIONARY:
				msg = _s(m["error"] as Dictionary, "message", "erreur")
			_note("✖ %s" % (msg if not msg.is_empty() else "erreur"))
		"end":
			_status = "terminé"
		"injection":
			_note("injecté : %s" % _s(m, "kind", "?"))


func _handle_hello(m: Dictionary) -> void:
	_protocol_v = 3
	_caps = m.get("capabilities", []) if typeof(m.get("capabilities")) == TYPE_ARRAY else []
	_live = ("inject" in _caps) if m.has("capabilities") else bool(m.get("live", false))
	_total_agents = int(m.get("agents", _total_agents))
	var new_run := _s(m, "run_id")
	var wi: Variant = m.get("world", {})
	var wid := _world_id
	var wlevels: Array = []
	if typeof(wi) == TYPE_DICTIONARY:
		wid = _s(wi as Dictionary, "id", wid)
		if typeof((wi as Dictionary).get("levels")) == TYPE_ARRAY:
			wlevels = (wi as Dictionary)["levels"]
	if (wid != _world_id and not _world_id.is_empty()) or (new_run != _run_id and not _run_id.is_empty()):
		_reset_run_state()
	_run_id = new_run
	_world_id = wid
	var lvl := _s(m, "level")
	if lvl.is_empty() and wlevels.size() == 1:
		lvl = str(wlevels[0])
	if not lvl.is_empty():
		_sim_level = lvl
		if OS.get_environment("MAREE_LEVEL").is_empty() and _level_nodes.has(lvl):
			_floor_mode = lvl
			_apply_floor_mode()
	if typeof(m.get("available_worlds")) == TYPE_ARRAY:
		_available_worlds = m["available_worlds"]
	if typeof(m.get("policies")) == TYPE_ARRAY:
		_policies = m["policies"]
	elif typeof(m.get("available_policies")) == TYPE_ARRAY:
		_policies = m["available_policies"]
	if m.get("policy") != null:
		_policy = str(m.get("policy"))
	_status = ("live" if _live else "rejeu")
	_refresh_world_picker()
	_refresh_exit_options()
	_apply_live_state()


func _reset_run_state() -> void:
	for k in _actors:
		(_actors[k] as Actor).queue_free()
	_actors.clear()
	_agents.clear()
	_closed_exits.clear()
	_smoke.clear()
	_snap.clear()
	_speech_links.clear()
	_ind.clear()
	_evacuated = 0
	_selected = ""
	_dossier = {}
	_announcement = ""
	_clear_smoke_fx()
	release_follow()


func _handle_world(m: Dictionary) -> void:
	var levels: Variant = m.get("levels", [])
	if typeof(levels) != TYPE_ARRAY:
		return
	var has_geo := false
	for lv in levels:
		if typeof(lv) == TYPE_DICTIONARY and (lv as Dictionary).has("outline"):
			has_geo = true
	var wid := _s(m, "world_id", _s(m, "id", _world_id))
	if not has_geo:
		# trame d'un serveur sans géométrie : repli sur le JSON embarqué
		var path := "res://assets/world/%s.json" % wid
		if FileAccess.file_exists(path):
			var local: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(local) == TYPE_DICTIONARY:
				_world_id = wid
				build_world(local as Dictionary)
				return
		_note("monde %s sans géométrie : rien à construire" % wid)
		return
	if wid != _world_id and not _world_id.is_empty():
		_reset_run_state()
	_world_id = wid
	build_world(m)


func _handle_snapshot(m: Dictionary) -> void:
	_tick = int(m.get("tick", m.get("t_trait", 0)))
	var raw: Variant = m.get("agents", {})
	var list: Array = []
	if typeof(raw) == TYPE_DICTIONARY:
		var d: Dictionary = raw
		var keys := d.keys()
		keys.sort_custom(func(a, b):
			var sa := str(a)
			var sb := str(b)
			if sa.is_valid_int() and sb.is_valid_int():
				return int(sa) < int(sb)
			return sa < sb)
		for k in keys:
			var aid := _aid_of(str(k))
			var e: Dictionary = _agents.get(aid, {"id": aid})
			e["pos"] = d[k]
			e["level"] = _sim_level
			_agents[aid] = e
			list.append(e)
			_apply_position(aid, e)
	elif typeof(raw) == TYPE_ARRAY:
		for a in raw:
			if typeof(a) == TYPE_DICTIONARY:
				var ad: Dictionary = a
				var aid2 := _aid_of(_s(ad, "id"))
				var e2: Dictionary = _agents.get(aid2, {"id": aid2})
				for k2 in ad:
					e2[k2] = ad[k2]
				e2["id"] = aid2
				if not e2.has("level"):
					e2["level"] = _sim_level
				_agents[aid2] = e2
				list.append(e2)
				_apply_position(aid2, e2)
	_total_agents = maxi(_total_agents, list.size())
	_snap = {"tick": _tick, "agents": list, "smoke_active": not _smoke.is_empty(), "smoke": _smoke}
	if not _selected.is_empty() and _live_or_open():
		_request_dossier()


func _live_or_open() -> bool:
	return _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func _handle_decision(m: Dictionary) -> void:
	var aid := _aid_of(_s(m, "agent"))
	if aid.is_empty():
		return
	var e: Dictionary = _agents.get(aid, {"id": aid})
	var action := _s(m, "action")
	var target := _s(m, "target")
	e["profile"] = _s(m, "archetype", _s(e, "profile", "visiteur"))
	e["intention"] = action
	e["intention_target"] = target
	if action in ["go_exit", "guide"] and not target.is_empty():
		e["belief"] = target
	e["last_decision"] = {
		"tick": int(m.get("t_trait", m.get("tick", 0))), "arm": _s(m, "arm", "rules"),
		"reason": _s(m, "reason"), "action": action, "target": target,
		"fallback": bool(m.get("fallback", false)),
	}
	_agents[aid] = e
	var a: Actor = _actors.get(aid)
	if a != null:
		a.archetype = _s(e, "profile", "visiteur")
		_apply_belief(a, e)
		if action == "guide":
			a.emote_until = Time.get_ticks_msec() / 1000.0 + 2.2
	_dossier_dirty = true


func _handle_evacuated(m: Dictionary) -> void:
	var aid := _aid_of(_s(m, "agent"))
	if aid.is_empty():
		return
	var e: Dictionary = _agents.get(aid, {"id": aid})
	if not bool(e.get("evacuated", false)):
		e["evacuated"] = true
		_evacuated += 1
	_agents[aid] = e
	var a: Actor = _actors.get(aid)
	if a != null:
		a.evacuated = true
		a.visible = false
	if _selected == aid:
		release_follow()


func _handle_hazard(m: Dictionary) -> void:
	match _s(m, "source"):
		"smoke":
			if bool(m.get("visible", true)):
				var origin: Variant = m.get("origin", null)
				if typeof(origin) != TYPE_ARRAY or (origin as Array).size() < 2:
					origin = _default_hazard_origin()
				_set_smoke(Vector2(float(origin[0]), float(origin[1])), float(m.get("radius", 8.0)), int(m.get("t_trait", m.get("tick", 0))))
				_note("Fumée détectée")
		"exit_closed":
			var ex := _s(m, "exit")
			if not ex.is_empty():
				_closed_exits[ex] = true
				_refresh_exit_options()
				_note("Sortie %s fermée" % ex)


func _all_hazards() -> Array:
	# les foyers vivent soit au niveau du monde (avec `level`), soit dans chaque niveau
	var out: Array = []
	var top: Variant = _world.get("hazards", [])
	if typeof(top) == TYPE_ARRAY:
		for h in top:
			if typeof(h) == TYPE_DICTIONARY:
				out.append(h)
	for lv in _world.get("levels", []):
		if typeof(lv) == TYPE_DICTIONARY and typeof((lv as Dictionary).get("hazards")) == TYPE_ARRAY:
			for h in (lv as Dictionary)["hazards"]:
				if typeof(h) == TYPE_DICTIONARY:
					var hd: Dictionary = (h as Dictionary).duplicate()
					if not hd.has("level"):
						hd["level"] = _s(lv as Dictionary, "id")
					out.append(hd)
	return out


func _default_hazard_origin() -> Array:
	for h in _all_hazards():
		if _s(h, "level", _sim_level) == _sim_level and typeof((h as Dictionary).get("position")) == TYPE_ARRAY:
			return (h as Dictionary)["position"]
	var c := _bounds.get_center()
	return [c.x, c.y]


func _handle_message(m: Dictionary) -> void:
	var emitter := _s(m, "emitter")
	var content := _s(m, "content")
	if emitter == "autorite" or emitter.is_empty():
		_announcement = content
		_announcement_at = Time.get_ticks_msec() / 1000.0
		_note("Annonce : %s" % content)
		return
	var aid := _aid_of(emitter)
	var src: Actor = _actors.get(aid)
	if src == null:
		return
	_spawn_wave(src.position)
	var now := Time.get_ticks_msec() / 1000.0
	var recv: Array = []
	for key in ["to", "receivers", "audience", "heard_by", "listeners"]:
		var v: Variant = m.get(key, null)
		if typeof(v) == TYPE_ARRAY:
			for x in v:
				recv.append(_aid_of(str(x)))
		elif v != null:
			recv.append(_aid_of(str(v)))
	if recv.is_empty():
		var near: Array = []
		for k in _actors:
			var o: Actor = _actors[k]
			if str(k) != aid and not o.evacuated and o.position.distance_to(src.position) < HEARING_R:
				near.append([o.position.distance_to(src.position), str(k)])
		near.sort_custom(func(a, b): return a[0] < b[0])
		for i in range(mini(3, near.size())):
			recv.append(near[i][1])
	for r in recv:
		_speech_links.append({"from": aid, "to": str(r), "t": now})
	while _speech_links.size() > 80:
		_speech_links.pop_front()


func _handle_crowd(m: Dictionary) -> void:
	for k in ["I1", "I2", "I3", "I4", "I5", "I6", "I7"]:
		if m.get(k) != null:
			_ind[k] = float(m[k])
	if typeof(m.get("closed_exits")) == TYPE_ARRAY:
		for ex in m["closed_exits"]:
			_closed_exits[str(ex)] = true
		_refresh_exit_options()


func _handle_dossier(m: Dictionary) -> void:
	_dossier = m
	var labels: Dictionary = m.get("labels", {}) if typeof(m.get("labels")) == TYPE_DICTIONARY else {}
	var measured: Dictionary = labels.get("measured", {}) if typeof(labels.get("measured")) == TYPE_DICTIONARY else {}
	var derived: Dictionary = labels.get("derived", {}) if typeof(labels.get("derived")) == TYPE_DICTIONARY else {}
	var generated: Dictionary = labels.get("generated", {}) if typeof(labels.get("generated")) == TYPE_DICTIONARY else {}
	var aid := _aid_of(_s(measured, "agent", _s(m, "agent")))
	if aid.is_empty():
		return
	var e: Dictionary = _agents.get(aid, {"id": aid})
	if measured.get("archetype") != null:
		e["profile"] = str(measured["archetype"])
	if typeof(derived.get("beliefs")) == TYPE_DICTIONARY:
		var best := ""
		var best_c := -1.0
		var bl: Dictionary = derived["beliefs"]
		for k in bl:
			if typeof(bl[k]) == TYPE_DICTIONARY:
				var c := float((bl[k] as Dictionary).get("confidence", 0.0))
				if c > best_c:
					best_c = c
					best = str(k)
		if not best.is_empty():
			e["belief"] = best
			e["confidence"] = best_c
	if derived.get("last_action") != null:
		e["intention"] = str(derived["last_action"])
	if derived.get("last_target") != null:
		e["intention_target"] = str(derived["last_target"])
	if generated.get("explanation") != null:
		e["explanation"] = str(generated["explanation"])
	_agents[aid] = e
	var a: Actor = _actors.get(aid)
	if a != null:
		_apply_belief(a, e)
	_dossier_dirty = true


func _apply_live_state() -> void:
	for b in _inject_buttons:
		b.disabled = not _live
	if _hint != null:
		_hint.text = "Cliquez le sol, puis « Fumée ici »" if _live else "Rejeu : injection désactivée"
	if _switch_btn != null:
		_switch_btn.disabled = not ("switch_world" in _caps)


## Public : demande au serveur de changer de monde (ou charge le JSON en démo).
func request_switch_world(world_id: String, level: String = "", policy: String = "") -> void:
	if _demo:
		_reset_run_state()
		_load_demo_world(world_id)
		_populate_demo()
		return
	var cmd := {"type": "switch_world", "world": world_id}
	if not level.is_empty():
		cmd["level"] = level
	if not policy.is_empty():
		cmd["policy"] = policy
	_send(cmd)


func _on_switch_pressed() -> void:
	if _world_pick == null or _world_pick.selected < 0:
		return
	var wid := str(_world_pick.get_item_metadata(_world_pick.selected))
	var lvl := ""
	if _level_pick.selected >= 0 and _level_pick.item_count > 0:
		lvl = _level_pick.get_item_text(_level_pick.selected)
	var pol := ""
	if _policy_pick.selected >= 0 and _policy_pick.item_count > 0:
		pol = _policy_pick.get_item_text(_policy_pick.selected)
		if pol == "(défaut)":
			pol = ""
	request_switch_world(wid, lvl, pol)


# ======================================================================
# Démo hors ligne
# ======================================================================
func _load_demo_world(wid: String) -> void:
	if wid.is_empty():
		wid = "mall_aubel"
	var path := "res://assets/world/%s.json" % wid
	if not FileAccess.file_exists(path):
		path = "res://assets/world/mall_aubel.json"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("world_3d : monde de démo introuvable")
		return
	var w: Dictionary = parsed
	_world_id = _s(w, "id", wid)
	_status = "démo · %s" % _world_id
	_live = false
	var avail: Array = []
	var dir := DirAccess.open("res://assets/world")
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				avail.append({"id": f.get_basename(), "levels": []})
	_available_worlds = avail
	_caps = ["switch_world"]
	_refresh_world_picker()
	build_world(w)
	_apply_live_state()


func _populate_demo() -> void:
	_demo_agents.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var arche := ["visiteur", "habitue", "famille", "agent_de_securite"]
	var spaces: Array = []
	var lv: Dictionary = _level_dict(_sim_level)
	for s in lv.get("spaces", []):
		spaces.append(s)
	if spaces.is_empty():
		return
	var n := 0
	var guard := 0
	while n < 60 and guard < 4000:
		guard += 1
		var sp: Dictionary = spaces[rng.randi() % spaces.size()]
		var poly := _pv2(sp.get("polygon", []))
		if poly.size() < 3:
			continue
		var bb := _bbox(poly)
		var p := Vector2(rng.randf_range(bb.position.x, bb.end.x), rng.randf_range(bb.position.y, bb.end.y))
		if not Geometry2D.is_point_in_polygon(p, poly) or not _walkable(lv, p, 0.6):
			continue
		var ok := true
		for o in _demo_agents:
			if (o["pos"] as Vector2).distance_to(p) < 0.9:
				ok = false
				break
		if not ok:
			continue
		var aid := "A%02d" % (n + 1)
		var exit_id := _nearest_exit(p)
		_demo_agents.append({"id": aid, "pos": p, "exit": exit_id, "speed": rng.randf_range(0.9, 1.5)})
		_agents[aid] = {
			"id": aid, "profile": arche[n % 4], "belief": exit_id, "confidence": 0.6,
			"intention": "go_exit", "intention_target": exit_id, "level": _sim_level,
		}
		n += 1
	_total_agents = n
	if OS.get_environment("MAREE_SMOKE") != "0":
		var o: Array = _default_hazard_origin()
		_set_smoke(Vector2(float(o[0]), float(o[1])), 7.0, 1)
	_tick = 1
	_demo_t = 0.0
	_demo_step(0.0)


func _demo_step(delta: float) -> void:
	_demo_t += delta
	var moving := _demo_t > 2.0
	var list: Array = []
	for d in _demo_agents:
		var aid: String = d["id"]
		var e: Dictionary = _agents[aid]
		if bool(e.get("evacuated", false)):
			continue
		var p: Vector2 = d["pos"]
		if moving:
			var c: Vector3 = _exit_center.get(d["exit"], Vector3(p.x, 0, p.y))
			var to := Vector2(c.x, c.z) - p
			if to.length() < 1.0:
				e["evacuated"] = true
				_evacuated += 1
				var a0: Actor = _actors.get(aid)
				if a0 != null:
					a0.evacuated = true
					a0.visible = false
				continue
			var step := to.normalized() * float(d["speed"]) * delta
			var np := p + step
			if _walkable(_level_dict(_sim_level), np, 0.35):
				p = np
			else:
				p += Vector2(-step.y, step.x)   # contourne un obstacle
			d["pos"] = p
		e["pos"] = [p.x, p.y]
		list.append(e)
		_apply_position(aid, e)
	_tick += 1 if delta > 0.0 and fmod(_demo_t, 0.5) < delta else 0
	_snap = {"tick": _tick, "agents": list, "smoke_active": not _smoke.is_empty(), "smoke": _smoke}


func _nearest_exit(p: Vector2) -> String:
	var best := ""
	var bd := INF
	for eid in _exit_center:
		var c: Vector3 = _exit_center[eid]
		if not (_exit_nodes.get(eid, {}) as Dictionary).get("level", _sim_level) == _sim_level:
			continue
		var d := p.distance_to(Vector2(c.x, c.z))
		if d < bd:
			bd = d
			best = str(eid)
	return best


func _walkable(lv: Dictionary, p: Vector2, margin: float) -> bool:
	for ob in lv.get("obstacles", []):
		var poly := _pv2((ob as Dictionary).get("polygon", []))
		if Geometry2D.is_point_in_polygon(p, poly) or _dist_poly_edges(p, poly) < margin:
			return false
	for h in lv.get("holes", []):
		var hp := _pv2(h)
		if Geometry2D.is_point_in_polygon(p, hp) or _dist_poly_edges(p, hp) < margin:
			return false
	var outline := _pv2(lv.get("outline", []))
	return Geometry2D.is_point_in_polygon(p, outline) and _dist_poly_edges(p, outline) > margin * 0.5


# ======================================================================
# Constructeur de monde modulaire (zéro géométrie codée en dur)
# ======================================================================
func _pv2(arr: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if typeof(arr) != TYPE_ARRAY:
		return out
	for p in arr:
		if typeof(p) == TYPE_ARRAY and (p as Array).size() >= 2:
			out.append(Vector2(float(p[0]), float(p[1])))
	return out


func _bbox(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


func _level_dict(lid: String) -> Dictionary:
	for lv in _world.get("levels", []):
		if typeof(lv) == TYPE_DICTIONARY and _s(lv as Dictionary, "id") == lid:
			return lv
	return {}


func _elev_of(lid: String) -> float:
	var n: Dictionary = _level_nodes.get(lid, {})
	return float(n.get("elev", 0.0))


func _dist_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


func _dist_poly_edges(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in range(poly.size()):
		best = minf(best, _dist_seg(p, poly[i], poly[(i + 1) % poly.size()]))
	return best


func clear_world() -> void:
	for c in _world_root.get_children():
		c.queue_free()
	_level_nodes.clear()
	_level_order.clear()
	_exit_nodes.clear()
	_exit_center.clear()
	_mat_cache.clear()


## Construit tout le bâtiment à partir d'un dictionnaire monde (trame `world`
## ou JSON embarqué). Public : les tests l'appellent directement.
func build_world(world: Dictionary) -> void:
	clear_world()
	_world = world
	var levels: Array = []
	for lv in world.get("levels", []):
		if typeof(lv) == TYPE_DICTIONARY and (lv as Dictionary).has("outline"):
			levels.append(lv)
	levels.sort_custom(func(a, b): return float(a.get("elevation", 0.0)) < float(b.get("elevation", 0.0)))
	var bb := Rect2()
	var first := true
	# 1) les niveaux d'abord (les liaisons verticales ont besoin des élévations)
	for lv in levels:
		var lid := _s(lv, "id", "L?")
		var root := Node3D.new()
		root.name = "Level_%s" % lid
		root.position = Vector3(0, float(lv.get("elevation", 0.0)), 0)
		_world_root.add_child(root)
		var walls := Node3D.new()
		walls.name = "Walls"
		root.add_child(walls)
		_level_nodes[lid] = {"root": root, "walls": walls, "elev": float(lv.get("elevation", 0.0)),
			"height": float(lv.get("height", 4.0))}
		_level_order.append(lid)
		var ob := _bbox(_pv2(lv.get("outline", [])))
		bb = ob if first else bb.merge(ob)
		first = false
	if not first:
		_bounds = bb
	for lv in levels:
		_build_level(lv)
	_build_vertical(world, levels)
	_build_hazard_markers(world)
	if _sim_level.is_empty() or not _level_nodes.has(_sim_level):
		_sim_level = _s(levels[0], "id", "L0") if not levels.is_empty() else "L0"
	_apply_floor_mode()
	_frame_overview()
	_apply_camera_now()
	_refresh_exit_options()


func _build_level(lv: Dictionary) -> void:
	var lid := _s(lv, "id")
	var info: Dictionary = _level_nodes[lid]
	var root: Node3D = info["root"]
	var walls: Node3D = info["walls"]
	var h := float(lv.get("height", 4.0))
	var outline := _pv2(lv.get("outline", []))
	var holes: Array = []
	for hl in lv.get("holes", []):
		holes.append(_pv2(hl))
	var exits: Array = lv.get("exits", [])
	var obstacles: Array = lv.get("obstacles", [])
	var spaces: Array = lv.get("spaces", [])
	var centroid := _bbox(outline).get_center()

	# dalle porteuse (visible en coupe) + sol de base
	for piece in _floor_pieces(outline, holes):
		var slab := _prism(piece, 0.3, _material("slab"), -0.32, false)
		root.add_child(slab)
	# sols par espace, texturés selon `kind`
	for sp in spaces:
		var kind := _s(sp, "kind", "hall")
		for piece in _floor_pieces(_pv2(sp.get("polygon", [])), holes):
			var mi := _flat_mesh(piece, 0.0, _floor_material(kind))
			root.add_child(mi)
		var sc := _bbox(_pv2(sp.get("polygon", []))).get_center()
		var lab := _floor_label(_s(sp, "id").trim_prefix("S_").replace("_", " "), Vector3(sc.x, 0.05, sc.y))
		root.add_child(lab)
	# murs extérieurs, coupés aux issues
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		_wall_with_gaps(walls, a, b, exits, h)
	# garde-corps autour des trous (atrium)
	for hp in holes:
		for i in range(hp.size()):
			var a2: Vector2 = hp[i]
			var b2: Vector2 = hp[(i + 1) % hp.size()]
			var rail := _box_between(a2, b2, 1.05, 0.08, _material("glass"), 0.0)
			root.add_child(rail)
	# obstacles / cloisons / commerces
	for ob in obstacles:
		var poly := _pv2(ob.get("polygon", []))
		if poly.size() < 3:
			continue
		var oh := float(ob.get("height", 3.0))
		var okind := _s(ob, "kind", "boutique")
		var m: StandardMaterial3D = _material("concrete")
		if okind in ["boutique", "shop", "food", "desk", "banc", "vitrine"]:
			m = _material("wood")
		elif okind in ["partition", "socle"]:
			m = _material("plaster")
		walls.add_child(_prism(poly, oh, m, 0.0, true))
	# issues : portiques lumineux + badges
	for ex in exits:
		_build_exit(root, ex, lid, centroid, h)
	_furnish(root, lv, spaces, obstacles, exits, holes)


# --- sols ---------------------------------------------------------------
func _floor_pieces(poly: PackedVector2Array, holes: Array) -> Array:
	var pieces: Array = [poly]
	for hole in holes:
		var next: Array = []
		for p in pieces:
			var res: Array = Geometry2D.clip_polygons(p, hole)
			var has_inner := false
			for r in res:
				if Geometry2D.is_polygon_clockwise(r):
					has_inner = true
			if not has_inner:
				next.append_array(res)
				continue
			# le trou est strictement à l'intérieur : on découpe en 4 bandes
			var hb := _bbox(hole)
			var big := 10000.0
			var strips: Array = [
				Rect2(-big, -big, big + hb.position.x, 2 * big),
				Rect2(hb.end.x, -big, big, 2 * big),
				Rect2(hb.position.x, -big, hb.size.x, big + hb.position.y),
				Rect2(hb.position.x, hb.end.y, hb.size.x, big),
			]
			for s in strips:
				var sr := PackedVector2Array([s.position, Vector2(s.end.x, s.position.y), s.end, Vector2(s.position.x, s.end.y)])
				for piece in Geometry2D.intersect_polygons(p, sr):
					next.append_array(Geometry2D.clip_polygons(piece, hole))
		pieces = next
	var out: Array = []
	for p in pieces:
		if (p as PackedVector2Array).size() >= 3 and not Geometry2D.is_polygon_clockwise(p):
			out.append(p)
		elif (p as PackedVector2Array).size() >= 3:
			var rev := PackedVector2Array(p)
			rev.reverse()
			out.append(rev)
	return out


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	# face avant de Godot = sens horaire : la normale géométrique (b-a)x(c-a) lui est opposée
	if (b - a).cross(c - a).dot(n) > 0.0:
		var tb := b
		b = c
		c = tb
		var tu := ub
		ub = uc
		uc = tu
	st.set_normal(n)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(uc)
	st.add_vertex(c)


func _flat_mesh(poly: PackedVector2Array, y: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tri.size(), 3):
		var p0 := poly[tri[i]]
		var p1 := poly[tri[i + 1]]
		var p2 := poly[tri[i + 2]]
		_tri(st, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3.UP,
			p0 / 3.5, p1 / 3.5, p2 / 3.5)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


func _prism(poly: PackedVector2Array, h: float, mat: Material, y0: float, shadow: bool) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y1 := y0 + h
	var tri := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tri.size(), 3):
		var p0 := poly[tri[i]]
		var p1 := poly[tri[i + 1]]
		var p2 := poly[tri[i + 2]]
		_tri(st, Vector3(p0.x, y1, p0.y), Vector3(p1.x, y1, p1.y), Vector3(p2.x, y1, p2.y), Vector3.UP,
			p0 / 3.5, p1 / 3.5, p2 / 3.5)
	var cw := Geometry2D.is_polygon_clockwise(poly)
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var e := b - a
		if e.length() < 0.001:
			continue
		# normale sortante dans le plan (x, z) selon l'orientation du polygone
		var nrm2 := Vector2(-e.y, e.x).normalized() if cw else Vector2(e.y, -e.x).normalized()
		var n := Vector3(nrm2.x, 0, nrm2.y)
		var l := e.length()
		var a0 := Vector3(a.x, y0, a.y)
		var a1 := Vector3(a.x, y1, a.y)
		var b0 := Vector3(b.x, y0, b.y)
		var b1 := Vector3(b.x, y1, b.y)
		_tri(st, a0, a1, b1, n, Vector2(0, y0) / 3.0, Vector2(0, y1) / 3.0, Vector2(l, y1) / 3.0)
		_tri(st, a0, b1, b0, n, Vector2(0, y0) / 3.0, Vector2(l, y1) / 3.0, Vector2(l, y0) / 3.0)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _box_between(a: Vector2, b: Vector2, h: float, t: float, mat: Material, y0: float) -> MeshInstance3D:
	var l := a.distance_to(b)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(maxf(l, 0.01), h, t)
	mi.mesh = bm
	mi.material_override = mat
	var mid := (a + b) * 0.5
	mi.position = Vector3(mid.x, y0 + h * 0.5, mid.y)
	mi.rotation.y = atan2(-(b.y - a.y), b.x - a.x)
	return mi


func _wall_with_gaps(parent: Node3D, a: Vector2, b: Vector2, exits: Array, h: float) -> void:
	var l := a.distance_to(b)
	if l < 0.01:
		return
	var dir := (b - a) / l
	var gaps: Array = []
	for ex in exits:
		var seg: Array = ex.get("segment", [])
		if seg.size() < 2:
			continue
		var p := Vector2(float(seg[0][0]), float(seg[0][1]))
		var q := Vector2(float(seg[1][0]), float(seg[1][1]))
		if _dist_seg(p, a, b) < 0.2 and _dist_seg(q, a, b) < 0.2:
			var t0 := (p - a).dot(dir)
			var t1 := (q - a).dot(dir)
			gaps.append([minf(t0, t1), maxf(t0, t1)])
	gaps.sort_custom(func(x, y): return x[0] < y[0])
	var cur := 0.0
	var wm := _material("plaster")
	for g in gaps:
		if g[0] - cur > 0.05:
			parent.add_child(_box_between(a + dir * cur, a + dir * g[0], h, WALL_T, wm, 0.0))
		# linteau au-dessus de l'ouverture
		if h > 3.0:
			parent.add_child(_box_between(a + dir * g[0], a + dir * g[1], h - 3.0, WALL_T, wm, 3.0))
		cur = maxf(cur, g[1])
	if l - cur > 0.05:
		parent.add_child(_box_between(a + dir * cur, b, h, WALL_T, wm, 0.0))


# --- issues -----------------------------------------------------------
func _build_exit(root: Node3D, ex: Dictionary, lid: String, centroid: Vector2, h: float) -> void:
	var eid := _s(ex, "id", "?")
	var seg: Array = ex.get("segment", [])
	if seg.size() < 2:
		return
	var p := Vector2(float(seg[0][0]), float(seg[0][1]))
	var q := Vector2(float(seg[1][0]), float(seg[1][1]))
	var mid := (p + q) * 0.5
	var along := (q - p).normalized()
	var nrm := Vector2(-along.y, along.x)
	if (mid + nrm - centroid).length() < (mid - nrm - centroid).length():
		nrm = -nrm   # nrm pointe vers l'extérieur
	var mats: Array = []
	var glow := _emissive(Color("#22c55e"), 2.2)
	mats.append(glow)
	var gate := Node3D.new()
	gate.name = "Exit_%s" % eid
	root.add_child(gate)
	for pt in [p, q]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.28, 3.1, 0.28)
		post.mesh = pm
		post.material_override = glow
		post.position = Vector3(pt.x, 1.55, pt.y)
		gate.add_child(post)
	gate.add_child(_box_between(p, q, 0.22, 0.28, glow, 3.0))
	# bande lumineuse au sol, côté intérieur
	var strip_mat := _emissive(Color("#22c55e"), 1.0)
	strip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	strip_mat.albedo_color = Color(0.13, 0.77, 0.37, 0.55)
	mats.append(strip_mat)
	var strip := _box_between(mid - nrm * 0.9, mid - nrm * 0.9 + along * 0.001, 0.02, 1.6, strip_mat, 0.02)
	(strip.mesh as BoxMesh).size = Vector3(p.distance_to(q) * 0.92, 0.02, 1.6)
	strip.rotation.y = atan2(-along.y, along.x)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(strip)
	# badge : pastille lumineuse + lettre
	var badge := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.15, 1.15)
	badge.mesh = qm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bmat.albedo_color = Color("#16a34a")
	badge.material_override = bmat
	badge.position = Vector3(mid.x, 3.9, mid.y)
	badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(badge)
	var lab := Label3D.new()
	lab.text = eid
	lab.font_size = 96
	lab.pixel_size = 0.0095
	lab.outline_size = 14
	lab.outline_modulate = Color(0, 0, 0, 0.8)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.render_priority = 5
	lab.position = badge.position
	gate.add_child(lab)
	var c3 := Vector3(mid.x, float((_level_nodes[lid] as Dictionary)["elev"]), mid.y)
	_exit_center[eid] = c3
	_exit_nodes[eid] = {"mats": mats, "badge_mat": bmat, "label": lab, "center": c3, "level": lid, "width": float(ex.get("width", 2.0))}


func _update_exits(now: float) -> void:
	var pulse := 0.5 + 0.5 * sin(now * 5.0)
	for eid in _exit_nodes:
		var n: Dictionary = _exit_nodes[eid]
		var closed := bool(_closed_exits.get(eid, false))
		var bm: StandardMaterial3D = n["badge_mat"]
		var col := Color("#16a34a")
		var em := Color("#22c55e")
		if closed:
			col = Color("#7f1d1d").lerp(Color("#ef4444"), pulse)
			em = Color("#ef4444")
		bm.albedo_color = col
		for m in n["mats"]:
			var sm: StandardMaterial3D = m
			sm.emission = em
			sm.emission_energy_multiplier = (1.0 + 2.2 * pulse) if closed else (1.8 if sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED else 0.9)
			if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				sm.albedo_color = Color(em.r, em.g, em.b, 0.35 + 0.35 * (pulse if closed else 0.4))
			else:
				sm.albedo_color = em


# --- liaisons verticales ---------------------------------------------------
func _build_vertical(world: Dictionary, _levels: Array) -> void:
	var links: Array = []
	if typeof(world.get("vertical")) == TYPE_ARRAY:
		links.append_array(world["vertical"])
	for lv in _levels:
		if typeof(lv.get("vertical")) == TYPE_ARRAY:
			links.append_array(lv["vertical"])
	for lk in links:
		if typeof(lk) != TYPE_DICTIONARY:
			continue
		var poly := _pv2(lk.get("polygon", []))
		if poly.size() < 3:
			continue
		var from_id := _s(lk, "from")
		var to_id := _s(lk, "to")
		if not _level_nodes.has(from_id) or not _level_nodes.has(to_id):
			continue
		var e0 := _elev_of(from_id)
		var e1 := _elev_of(to_id)
		var bb := _bbox(poly)
		var long_x := bb.size.x >= bb.size.y
		var length := bb.size.x if long_x else bb.size.y
		var width := bb.size.y if long_x else bb.size.x
		var dh := e1 - e0
		var pivot := Node3D.new()
		pivot.name = "Link_%s" % _s(lk, "id", "V")
		var c := bb.get_center()
		pivot.position = Vector3(c.x, (e0 + e1) * 0.5, c.y)
		pivot.rotation.y = 0.0 if long_x else PI * 0.5
		_world_root.add_child(pivot)
		var ramp := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(sqrt(length * length + dh * dh), 0.22, width)
		ramp.mesh = bm
		ramp.material_override = _material("steel")
		ramp.rotation.z = atan2(dh, length)
		pivot.add_child(ramp)
		for side in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(bm.size.x, 0.9, 0.06)
			rail.mesh = rm
			rail.material_override = _material("glass")
			rail.position = Vector3(0, 0.55, side * width * 0.5)
			ramp.add_child(rail)
		var kind := _s(lk, "kind", "escalator")
		var lab := _floor_label(kind.to_upper(), Vector3(c.x, (e0 + e1) * 0.5 + 0.6, c.y))
		_world_root.add_child(lab)


func _build_hazard_markers(world: Dictionary) -> void:
	for h in _all_hazards():
		var pos: Variant = (h as Dictionary).get("position")
		var lid := _s(h as Dictionary, "level", _sim_level)
		if typeof(pos) != TYPE_ARRAY or not _level_nodes.has(lid):
			continue
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.28
		tm.outer_radius = 0.34
		mi.mesh = tm
		var m := _emissive(WARN, 0.8)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(WARN.r, WARN.g, WARN.b, 0.35)
		mi.material_override = m
		mi.position = Vector3(float(pos[0]), 0.04, float(pos[1]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(_level_nodes[lid]["root"] as Node3D).add_child(mi)


func _apply_floor_mode() -> void:
	for lid in _level_nodes:
		var n: Dictionary = _level_nodes[lid]
		var root: Node3D = n["root"]
		var walls: Node3D = n["walls"]
		var idx := _level_order.find(lid)
		var sel_idx := _level_order.find(_floor_mode)
		var vis := true
		var full := false
		match _floor_mode:
			"cut":
				# coupe : on voit le niveau simulé, murs abaissés, sans l'étage qui le couvre
				vis = idx <= maxi(_level_order.find(_sim_level), 0)
				full = false
			_:
				vis = idx <= maxi(sel_idx, 0)
				full = (idx == sel_idx)
		root.visible = vis
		walls.scale = Vector3(1, 1.0 if full else CUT_SCALE, 1)
	for k in _actors:
		var a: Actor = _actors[k]
		a.visible = not a.evacuated and _level_nodes.has(a.level_id) and (_level_nodes[a.level_id]["root"] as Node3D).visible
	for k in _pills:
		(_pills[k] as Button).set_pressed_no_signal(k == _floor_mode)


# --- matériaux -------------------------------------------------------------
func _load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
	_tex_cache[path] = t
	return t


func _pbr(name: String, scale: float, triplanar: bool, tint: Color = Color.WHITE) -> StandardMaterial3D:
	var key := "pbr:%s:%s:%s" % [name, scale, triplanar]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	var color_p := ""
	var nor_p := ""
	var rough_p := ""
	if name == "Carpet016":
		color_p = AMBIENT + "Carpet016/Carpet016_Color.jpg"
		nor_p = AMBIENT + "Carpet016/Carpet016_NormalGL.jpg"
		rough_p = AMBIENT + "Carpet016/Carpet016_Roughness.jpg"
	else:
		var d := POLY_HAVEN + "%s/%s_" % [name, name]
		color_p = d + "diff_1k.jpg"
		nor_p = d + "nor_gl_1k.jpg"
		rough_p = d + "arm_1k.jpg"
	var c := _load_tex(color_p)
	if c != null:
		m.albedo_texture = c
	var nt := _load_tex(nor_p)
	if nt != null:
		m.normal_enabled = true
		m.normal_texture = nt
		m.normal_scale = 0.8
	var rt := _load_tex(rough_p)
	if rt != null:
		m.roughness_texture = rt
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED if name == "Carpet016" else BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.metallic = 0.0
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
	else:
		m.uv1_scale = Vector3.ONE * scale
	_mat_cache[key] = m
	return m


func _floor_material(kind: String) -> StandardMaterial3D:
	var tex: String = KIND_TEX.get(kind, "")
	if tex.is_empty():
		for k in KIND_TEX:
			if kind.contains(k):
				tex = KIND_TEX[k]
				break
	if tex.is_empty():
		tex = "concrete_floor_01"
	return _pbr(tex, 1.0, false, Color(0.82, 0.8, 0.78) if tex == "herringbone_parquet" else Color.WHITE)


func _material(key: String) -> StandardMaterial3D:
	var k := "mat:" + key
	if _mat_cache.has(k):
		return _mat_cache[k]
	var m: StandardMaterial3D
	match key:
		"plaster":
			m = _pbr("white_plaster_02", 0.3, true, Color("#f1ede6"))
		"wood":
			m = _pbr("wooden_panels", 0.3, true)
		"concrete":
			m = _pbr("concrete_panels", 0.3, true)
		"slab":
			m = _pbr("concrete_floor_01", 0.25, true, Color("#9aa3ad"))
		"steel":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#3b4452")
			m.metallic = 0.7
			m.roughness = 0.4
		"glass":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.55, 0.78, 0.95, 0.28)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.1
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"bush":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#3f7d3a")
			m.roughness = 0.9
		"dark":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#2b3038")
			m.roughness = 0.6
		"white":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#ece9e2")
			m.roughness = 0.5
		_:
			m = StandardMaterial3D.new()
	_mat_cache[k] = m
	return m


func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _floor_label(text: String, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.012
	l.modulate = Color(1, 1, 1, 0.38)
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.35)
	l.rotation_degrees = Vector3(-90, 0, 0)
	l.position = pos
	l.double_sided = false
	return l


# --- mobilier ----------------------------------------------------------------
func _furnish(root: Node3D, lv: Dictionary, spaces: Array, obstacles: Array, exits: Array, holes: Array) -> void:
	var rng := RandomNumberGenerator.new()
	var placed: Array = []
	var portals: Array = lv.get("portals", [])
	for sp in spaces:
		var poly := _pv2(sp.get("polygon", []))
		if poly.size() < 3:
			continue
		var sid := _s(sp, "id")
		var seed_v := 17
		for ch in sid.to_utf8_buffer():
			seed_v = (seed_v * 31 + ch) % 1000003
		rng.seed = seed_v
		var area := absf(_poly_area(poly))
		var count := clampi(int(area / 85.0), 1, 7)
		var kinds := _furniture_kinds(_s(sp, "kind"))
		var done := 0
		var tries := 0
		while done < count and tries < count * 25:
			tries += 1
			var i := rng.randi() % poly.size()
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			if a.distance_to(b) < 2.0:
				continue
			var t := rng.randf_range(0.2, 0.8)
			var pt := a.lerp(b, t)
			var e := (b - a).normalized()
			var n := Vector2(-e.y, e.x)
			if not Geometry2D.is_point_in_polygon(pt + n * 0.7, poly):
				n = -n
			var pos := pt + n * 0.95
			if not Geometry2D.is_point_in_polygon(pos, poly) or not _clear_for_furniture(lv, pos, exits, portals, holes, obstacles, placed):
				continue
			var kind: String = kinds[done % kinds.size()]
			var item := _make_furniture(kind)
			item.position = Vector3(pos.x, 0.0, pos.y)
			item.rotation.y = atan2(n.x, n.y)
			root.add_child(item)
			placed.append(pos)
			done += 1


func _poly_area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(p.size()):
		var q := p[(i + 1) % p.size()]
		s += p[i].x * q.y - q.x * p[i].y
	return s * 0.5


func _clear_for_furniture(lv: Dictionary, pos: Vector2, exits: Array, portals: Array, holes: Array, obstacles: Array, placed: Array) -> bool:
	for ex in exits:
		var seg: Array = ex.get("segment", [])
		if seg.size() >= 2 and _dist_seg(pos, Vector2(float(seg[0][0]), float(seg[0][1])), Vector2(float(seg[1][0]), float(seg[1][1]))) < 4.0:
			return false
	for pt in portals:
		var seg2: Array = pt.get("segment", [])
		if seg2.size() >= 2 and _dist_seg(pos, Vector2(float(seg2[0][0]), float(seg2[0][1])), Vector2(float(seg2[1][0]), float(seg2[1][1]))) < 3.0:
			return false
	for h in holes:
		if Geometry2D.is_point_in_polygon(pos, h) or _dist_poly_edges(pos, h) < 1.4:
			return false
	for ob in obstacles:
		var op := _pv2(ob.get("polygon", []))
		if Geometry2D.is_point_in_polygon(pos, op) or _dist_poly_edges(pos, op) < 1.3:
			return false
	for o in placed:
		if (o as Vector2).distance_to(pos) < 3.0:
			return false
	var vlinks: Variant = _world.get("vertical", [])
	if typeof(vlinks) == TYPE_ARRAY:
		for v in vlinks:
			var vp := _pv2((v as Dictionary).get("polygon", []))
			if Geometry2D.is_point_in_polygon(pos, vp) or _dist_poly_edges(pos, vp) < 1.5:
				return false
	return true


func _furniture_kinds(space_kind: String) -> Array:
	if space_kind in ["passage", "galerie", "gallery", "musee"]:
		return ["bench", "plinth", "trash", "shelf"]
	if space_kind in ["boutique", "shop"]:
		return ["shelf", "trash", "planter"]
	return ["bench", "planter", "trash", "planter", "bench"]


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _make_furniture(kind: String) -> Node3D:
	var n := Node3D.new()
	n.name = "Furn_" + kind
	match kind:
		"bench":
			if ResourceLoader.exists(BENCH_GLTF):
				var ps := load(BENCH_GLTF) as PackedScene
				if ps != null:
					var inst := ps.instantiate() as Node3D
					n.add_child(inst)
					return n
			_part(n, _box(Vector3(1.7, 0.07, 0.48)), _material("wood"), Vector3(0, 0.46, 0))
			_part(n, _box(Vector3(1.7, 0.42, 0.06)), _material("wood"), Vector3(0, 0.74, -0.22))
			for sx in [-0.7, 0.7]:
				_part(n, _box(Vector3(0.07, 0.45, 0.42)), _material("steel"), Vector3(sx, 0.22, 0))
		"planter":
			_part(n, _box(Vector3(0.9, 0.55, 0.9)), _material("concrete"), Vector3(0, 0.27, 0))
			var sph := SphereMesh.new()
			sph.radius = 0.5
			sph.height = 0.85
			_part(n, sph, _material("bush"), Vector3(0, 0.85, 0))
		"trash":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.23
			cyl.bottom_radius = 0.21
			cyl.height = 0.85
			_part(n, cyl, _material("dark"), Vector3(0, 0.43, 0))
		"shelf":
			_part(n, _box(Vector3(1.5, 1.9, 0.42)), _material("wood"), Vector3(0, 0.95, 0))
			for sy in [0.5, 1.0, 1.5]:
				_part(n, _box(Vector3(1.4, 0.04, 0.5)), _material("white"), Vector3(0, sy, 0.02))
		"plinth":
			_part(n, _box(Vector3(0.7, 1.05, 0.7)), _material("white"), Vector3(0, 0.52, 0))
			var s2 := SphereMesh.new()
			s2.radius = 0.24
			s2.height = 0.48
			_part(n, s2, _material("steel"), Vector3(0, 1.3, 0))
	return n


# ======================================================================
# Personnages (Kenney Mini Characters CC0, repli articulé sinon)
# ======================================================================
func _scan_character_models() -> void:
	_char_models.clear()
	var dir := DirAccess.open(CHAR_DIR)
	if dir == null:
		return
	var files: Array = []
	for f in dir.get_files():
		if f.ends_with(".glb") or f.ends_with(".gltf"):
			files.append(f)
	files.sort()
	for f in files:
		_char_models.append(CHAR_DIR + f)


func _model_for(archetype: String, aid: String) -> String:
	if _char_models.is_empty():
		return ""
	var idx: int = int(ARCHETYPE_MODEL.get(archetype, 0))
	if archetype != "agent_de_securite":
		# même archétype, silhouettes variées : on tourne dans une sous-liste stable
		var n := maxi(_char_models.size() - 1, 1)
		var salt := 0
		for ch in aid.to_utf8_buffer():
			salt += ch
		idx = (idx + salt) % n
	return _char_models[idx % _char_models.size()]


func _instantiate_model(path: String) -> Node3D:
	# jamais `duplicate()` : il échoue sur les enfants attachés au squelette.
	if not _model_cache.has(path):
		var entry: Dictionary = {}
		if ResourceLoader.exists(path):
			var ps := load(path) as PackedScene
			if ps != null:
				entry = {"scene": ps}
		if entry.is_empty() and FileAccess.file_exists(path):
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if doc.append_from_file(path, state) == OK:
				entry = {"doc": doc, "state": state}
		_model_cache[path] = entry
	var e: Dictionary = _model_cache[path]
	if e.has("scene"):
		return (e["scene"] as PackedScene).instantiate() as Node3D
	if e.has("doc"):
		return (e["doc"] as GLTFDocument).generate_scene(e["state"]) as Node3D
	return null


func _find_nodes(n: Node, type_name: String, out: Array) -> void:
	if n.is_class(type_name):
		out.append(n)
	for c in n.get_children():
		_find_nodes(c, type_name, out)


func _model_aabb(n: Node3D) -> AABB:
	var meshes: Array = []
	_find_nodes(n, "MeshInstance3D", meshes)
	var box := AABB()
	var first := true
	for m in meshes:
		var mi: MeshInstance3D = m
		if mi.mesh == null:
			continue
		var b := mi.mesh.get_aabb()
		var t := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != n:
			if cur is Node3D:
				t = (cur as Node3D).transform * t
			cur = cur.get_parent()
		b = t * b
		box = b if first else box.merge(b)
		first = false
	return box


func _bind_animations(a: Actor, model: Node3D) -> void:
	var players: Array = []
	_find_nodes(model, "AnimationPlayer", players)
	if players.is_empty():
		return
	a.anim = players[0]
	var names := a.anim.get_animation_list()
	var want := {
		"idle": ["idle"], "walk": ["walk"], "sprint": ["sprint", "run"],
		"emote": ["emote-yes", "wave", "emote", "interact-right"],
	}
	for role in want:
		for cand in want[role]:
			var found := ""
			for nm in names:
				if str(nm).to_lower() == cand:
					found = str(nm)
					break
			if found.is_empty():
				for nm in names:
					if str(nm).to_lower().contains(cand):
						found = str(nm)
						break
			if not found.is_empty():
				a.roles[role] = found
				break
	if not a.roles.has("sprint") and a.roles.has("walk"):
		a.roles["sprint"] = a.roles["walk"]
	for role in ["idle", "walk", "sprint"]:
		if a.roles.has(role):
			var an := a.anim.get_animation(str(a.roles[role]))
			if an != null and role != "emote":
				an.loop_mode = Animation.LOOP_LINEAR


func _fallback_body(a: Actor) -> void:
	var cols := {
		"visiteur": Color("#8b7e74"), "habitue": Color("#5f7a8a"),
		"famille": Color("#8a6f8f"), "agent_de_securite": Color("#2f4a7a"),
	}
	var c: Color = cols.get(a.archetype, Color("#8b7e74"))
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("#d8b393")
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = c
	cloth.roughness = 0.8
	var torso := CapsuleMesh.new()
	torso.radius = 0.2
	torso.height = 0.85
	_part(a.body, torso, cloth, Vector3(0, 1.05, 0))
	var legs := CapsuleMesh.new()
	legs.radius = 0.15
	legs.height = 0.8
	_part(a.body, legs, _material("dark"), Vector3(0, 0.4, 0))
	var head := SphereMesh.new()
	head.radius = 0.12
	head.height = 0.24
	_part(a.body, head, skin, Vector3(0, 1.58, 0))
	if a.archetype == "agent_de_securite":
		var vest := _part(a.body, _box(Vector3(0.44, 0.36, 0.3)), _emissive(Color("#facc15"), 0.25), Vector3(0, 1.1, 0))
		vest.material_override.albedo_color = Color("#facc15")
	a.fallback_rig = true


func _ground_mesh(arr_pts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	for p in arr_pts:
		verts.append(p)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


func _make_actor(aid: String, archetype: String) -> Actor:
	var a := Actor.new()
	a.aid = aid
	a.archetype = archetype
	a.name = "Actor_%s" % aid
	a.body = Node3D.new()
	a.add_child(a.body)
	var path := _model_for(archetype, aid)
	var model: Node3D = _instantiate_model(path) if not path.is_empty() else null
	if model != null:
		a.body.add_child(model)
		var box := _model_aabb(model)
		if box.size.y > 0.01:
			var s := HUMAN_H / box.size.y
			model.scale = Vector3.ONE * s
			model.position.y = -box.position.y * s
		_bind_animations(a, model)
	else:
		_fallback_body(a)
	a.ground = Node3D.new()
	a.add_child(a.ground)
	a.ring_mat = _unshaded(NO_BELIEF)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.40
	tm.outer_radius = 0.50
	tm.rings = 24
	tm.ring_segments = 6
	a.ring = MeshInstance3D.new()
	a.ring.mesh = tm
	a.ring.material_override = a.ring_mat
	a.ring.position.y = 0.04
	a.ring.scale = Vector3(1, 0.25, 1)
	a.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.ground.add_child(a.ring)
	a.chev_mat = _unshaded(NO_BELIEF)
	a.chevron = MeshInstance3D.new()
	a.chevron.mesh = _ground_mesh([
		Vector3(0, 0.05, 0.98), Vector3(-0.26, 0.05, 0.62), Vector3(0, 0.05, 0.74),
		Vector3(0, 0.05, 0.98), Vector3(0, 0.05, 0.74), Vector3(0.26, 0.05, 0.62),
	])
	a.chevron.material_override = a.chev_mat
	a.chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(a.chevron)
	a.threat_mat = _unshaded(Color(1, 0.2, 0.2, 0.6))
	var tt := TorusMesh.new()
	tt.inner_radius = 0.72
	tt.outer_radius = 0.80
	a.threat = MeshInstance3D.new()
	a.threat.mesh = tt
	a.threat.material_override = a.threat_mat
	a.threat.position.y = 0.03
	a.threat.scale = Vector3(1, 0.2, 1)
	a.threat.visible = false
	a.threat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(a.threat)
	a.level_id = _sim_level
	_actor_root.add_child(a)
	return a


func _belief_color(b: String) -> Color:
	return BELIEF_COLORS.get(b, NO_BELIEF)


func _apply_belief(a: Actor, e: Dictionary) -> void:
	a.set_belief(_belief_color(_s(e, "belief")))


func _apply_position(aid: String, e: Dictionary) -> void:
	var p: Variant = e.get("pos")
	if typeof(p) != TYPE_ARRAY or (p as Array).size() < 2 or _actor_root == null:
		return
	var lid := _s(e, "level", _sim_level)
	var a: Actor = _actors.get(aid)
	if a == null:
		a = _make_actor(aid, _s(e, "profile", "visiteur"))
		_actors[aid] = a
		a.selected = (aid == _selected)
		_apply_belief(a, e)
		if bool(e.get("evacuated", false)):
			a.evacuated = true
			a.visible = false
	a.level_id = lid
	a.goal = Vector3(float(p[0]), _elev_of(lid), float(p[1]))
	_refresh_threat(a)


func _refresh_threat(a: Actor) -> void:
	if _smoke.is_empty():
		a.threatened = false
		return
	var sp: Vector2 = _smoke["pos"]
	a.threatened = Vector2(a.goal.x, a.goal.z).distance_to(sp) < float(_smoke["radius"]) * 1.5


func _update_actors(delta: float, now: float) -> void:
	for aid in _actors:
		var a: Actor = _actors[aid]
		if a.evacuated:
			continue
		var e: Dictionary = _agents.get(aid, {})
		var face: Variant = null
		var bel := _s(e, "belief")
		if _exit_center.has(bel):
			face = _exit_center[bel]
		a.step(delta, now, face)


func _state_label(aid: String) -> String:
	var e: Dictionary = _agents.get(aid, {})
	var a: Actor = _actors.get(aid)
	if bool(e.get("evacuated", false)):
		return "[EVACUATED]"
	if a != null and a.threatened:
		return "[SMOKE DETECTED]"
	match _s(e, "intention"):
		"guide":
			return "[GUIDING]"
		"go_exit":
			return "[→ EXIT %s]" % _s(e, "intention_target", _s(e, "belief", "?"))
		"search":
			return "[SEARCHING]"
		"stay":
			return "[HOLDING]"
	return "[IDLE]"


# ======================================================================
# Effets : fumée, ondes de parole, marqueur de clic
# ======================================================================
func _build_overlay_nodes() -> void:
	_click_marker = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.3
	tm.outer_radius = 0.38
	_click_marker.mesh = tm
	_click_marker.material_override = _unshaded(Color(WARN.r, WARN.g, WARN.b, 0.9))
	_click_marker.scale = Vector3(1, 0.2, 1)
	_click_marker.visible = false
	_fx_root.add_child(_click_marker)
	_overlay = MeshInstance3D.new()
	_overlay.mesh = _overlay_mesh
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.vertex_color_use_as_albedo = true
	om.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	om.no_depth_test = true
	_overlay.material_override = om
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.extra_cull_margin = 1000.0
	_fx_root.add_child(_overlay)
	_perception = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.02
	cm.radial_segments = 48
	cm.rings = 1
	_perception.mesh = cm
	_perception.material_override = _unshaded(Color(0.13, 0.83, 0.93, 0.10))
	_perception.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_perception.visible = false
	_fx_root.add_child(_perception)
	_callout = Label3D.new()
	_callout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_callout.font_size = 36
	_callout.fixed_size = true
	_callout.pixel_size = 0.0007
	_callout.outline_size = 12
	_callout.outline_modulate = Color(0.02, 0.04, 0.08, 0.95)
	_callout.modulate = Color("#e0f2fe")
	_callout.no_depth_test = true
	_callout.render_priority = 8
	_callout.visible = false
	_fx_root.add_child(_callout)


func _clear_smoke_fx() -> void:
	if _smoke_fx != null:
		_smoke_fx.queue_free()
		_smoke_fx = null
	if _smoke_ring != null:
		_smoke_ring.queue_free()
		_smoke_ring = null
	if _smoke_label != null:
		_smoke_label.queue_free()
		_smoke_label = null


func _puff_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.9))
	g.set_color(1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	return gt


func _set_smoke(pos: Vector2, radius: float, tick: int) -> void:
	_smoke = {"pos": pos, "radius": radius, "tick": tick, "position": [pos.x, pos.y]}
	for k in _actors:
		_refresh_threat(_actors[k])
	_clear_smoke_fx()
	var elev := _elev_of(_sim_level)
	var base := Vector3(pos.x, elev, pos.y)
	_smoke_fx = Node3D.new()
	_smoke_fx.position = base
	_fx_root.add_child(_smoke_fx)
	# panache : GPUParticles3D billboards (compatible gl_compatibility)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 14.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.3
	pm.gravity = Vector3(0.12, 0.25, 0.05)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = maxf(radius * 0.35, 0.6)
	pm.scale_min = 2.6
	pm.scale_max = 4.8
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35))
	curve.add_point(Vector2(0.5, 0.9))
	curve.add_point(Vector2(1, 1.5))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.32, 0.32, 0.34, 0.0))
	ramp.add_point(0.15, Color(0.28, 0.27, 0.28, 0.62))
	ramp.set_color(1, Color(0.2, 0.2, 0.22, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	var gp := GPUParticles3D.new()
	gp.process_material = pm
	gp.amount = 42
	gp.lifetime = 5.5
	gp.preprocess = 5.0
	gp.visibility_aabb = AABB(Vector3(-20, -2, -20), Vector3(40, 16, 40))
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	var qmat := StandardMaterial3D.new()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qmat.vertex_color_use_as_albedo = true
	qmat.albedo_texture = _puff_texture()
	qmat.billboard_keep_scale = true
	qm.material = qmat
	gp.draw_pass_1 = qm
	gp.position = Vector3(0, 0.6, 0)
	_smoke_fx.add_child(gp)
	# anneau d'alerte rouge au sol
	_smoke_ring = MeshInstance3D.new()
	var tr := TorusMesh.new()
	tr.inner_radius = 0.96
	tr.outer_radius = 1.0
	tr.rings = 48
	_smoke_ring.mesh = tr
	_smoke_ring.material_override = _unshaded(Color(1, 0.2, 0.2, 0.6))
	_smoke_ring.position = base + Vector3(0, 0.06, 0)
	_smoke_ring.scale = Vector3(radius, 0.05, radius)
	_smoke_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_smoke_ring)
	_smoke_label = Label3D.new()
	_smoke_label.text = "FUMÉE"
	_smoke_label.font_size = 56
	_smoke_label.pixel_size = 0.01
	_smoke_label.modulate = Color("#fecaca")
	_smoke_label.outline_size = 12
	_smoke_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_smoke_label.no_depth_test = true
	_smoke_label.position = base + Vector3(0, 3.6, 0)
	_fx_root.add_child(_smoke_label)
	# aura rouge : la lumière rougeoie à la source
	var aura := OmniLight3D.new()
	aura.light_color = Color(1.0, 0.25, 0.2)
	aura.light_energy = 1.4
	aura.omni_range = radius * 1.4
	aura.position = Vector3(0, 1.5, 0)
	_smoke_fx.add_child(aura)


func _spawn_wave(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	tm.rings = 40
	mi.mesh = tm
	var m := _unshaded(Color(0.13, 0.83, 0.93, 0.85))
	mi.material_override = m
	mi.position = pos + Vector3(0, 0.12, 0)
	mi.scale = Vector3(0.3, 0.06, 0.3)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(mi)
	_waves.append({"node": mi, "mat": m, "t": 0.0})


func _update_fx(delta: float, now: float) -> void:
	for w in _waves.duplicate():
		w["t"] += delta
		var k: float = w["t"] / 1.3
		var mi: MeshInstance3D = w["node"]
		if k >= 1.0:
			mi.queue_free()
			_waves.erase(w)
			continue
		var r := 0.3 + k * 6.0
		mi.scale = Vector3(r, 0.06, r)
		(w["mat"] as StandardMaterial3D).albedo_color = Color(0.13, 0.83, 0.93, 0.85 * (1.0 - k))
	if _smoke_ring != null:
		var pulse := 0.5 + 0.5 * sin(now * 3.0)
		var rad := float(_smoke["radius"])
		(_smoke_ring.material_override as StandardMaterial3D).albedo_color = Color(1, 0.2, 0.2, 0.35 + 0.4 * pulse)
		_smoke_ring.scale = Vector3(rad * (0.97 + 0.03 * pulse), 0.05, rad * (0.97 + 0.03 * pulse))
	if _click_marker != null and _click_marker.visible:
		_click_marker.scale = Vector3.ONE * (1.0 + 0.12 * sin(now * 5.0))


# ======================================================================
# Surcouche « expérience » de l'agent sélectionné
# ======================================================================
func _update_overlay(now: float) -> void:
	if _overlay_drawn:
		_overlay_mesh.clear_surfaces()
		_overlay_drawn = false
	var a: Actor = _actors.get(_selected)
	if a == null or a.evacuated or not a.visible:
		_perception.visible = false
		_callout.visible = false
		return
	var e: Dictionary = _agents.get(_selected, {})
	var pos := a.position
	_perception.visible = true
	_perception.position = pos + Vector3(0, 0.03, 0)
	_perception.scale = Vector3(HEARING_R, 1.0, HEARING_R)
	_callout.visible = true
	_callout.text = "%s · %s" % [_selected, _state_label(_selected)]
	_callout.position = pos + Vector3(0, 2.35, 0)
	_callout.modulate = Color("#fecaca") if a.threatened else Color("#e0f2fe")
	_overlay_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	# cercle de perception / audition
	var seg := 72
	var rc := Color(0.13, 0.83, 0.93, 0.85)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		_overlay_mesh.surface_set_color(rc)
		_overlay_mesh.surface_add_vertex(pos + Vector3(cos(a0), 0.05, sin(a0)) * HEARING_R)
		_overlay_mesh.surface_set_color(rc)
		_overlay_mesh.surface_add_vertex(pos + Vector3(cos(a1), 0.05, sin(a1)) * HEARING_R)
	# trajectoire pointillée vers l'issue crue
	var bel := _s(e, "belief")
	if _exit_center.has(bel):
		var tgt: Vector3 = _exit_center[bel]
		var col := _belief_color(bel)
		col.a = 0.95
		var start := pos + Vector3(0, 0.12, 0)
		var end := tgt + Vector3(0, 0.12, 0)
		var total := start.distance_to(end)
		var dir := (end - start).normalized()
		var d := fmod(now * 1.5, 0.9)
		while d < total:
			var d2 := minf(d + 0.5, total)
			_overlay_mesh.surface_set_color(col)
			_overlay_mesh.surface_add_vertex(start + dir * d)
			_overlay_mesh.surface_set_color(col)
			_overlay_mesh.surface_add_vertex(start + dir * d2)
			d += 0.9
	# arcs de parole récents
	for l in _speech_links:
		if now - float(l["t"]) > 9.0:
			continue
		if l["from"] != _selected and l["to"] != _selected:
			continue
		var s_a: Actor = _actors.get(l["from"])
		var s_b: Actor = _actors.get(l["to"])
		if s_a == null or s_b == null:
			continue
		var fade := 1.0 - (now - float(l["t"])) / 9.0
		var ac := Color(0.13, 0.83, 0.93, 0.25 + 0.7 * fade)
		var p0 := s_a.position + Vector3(0, 1.7, 0)
		var p1 := s_b.position + Vector3(0, 1.7, 0)
		var lift := 0.6 + p0.distance_to(p1) * 0.25
		var prev := p0
		for i in range(1, 17):
			var t := i / 16.0
			var pt := p0.lerp(p1, t) + Vector3(0, sin(t * PI) * lift, 0)
			_overlay_mesh.surface_set_color(ac)
			_overlay_mesh.surface_add_vertex(prev)
			_overlay_mesh.surface_set_color(ac)
			_overlay_mesh.surface_add_vertex(pt)
			prev = pt
	_overlay_mesh.surface_end()
	_overlay_drawn = true


# ======================================================================
# HUD : panneaux ardoise à coins techniques
# ======================================================================
class BracketPanel extends PanelContainer:
	var bracket := Color("#22d3ee")

	func _draw() -> void:
		var s := size
		var l := 10.0
		var w := 2.0
		for c in [[Vector2(0, 0), 1.0, 1.0], [Vector2(s.x, 0), -1.0, 1.0],
				[Vector2(0, s.y), 1.0, -1.0], [Vector2(s.x, s.y), -1.0, -1.0]]:
			var o: Vector2 = c[0]
			draw_line(o, o + Vector2(l * c[1], 0), bracket, w)
			draw_line(o, o + Vector2(0, l * c[2]), bracket, w)


func _style(bg: Color = PANEL_BG, border: Color = SLATE, pad: float = 8.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.75
	sb.content_margin_bottom = pad * 0.75
	return sb


func _panel(brackets: bool = true) -> PanelContainer:
	var p: PanelContainer = BracketPanel.new() if brackets else PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style())
	return p


func _label(text: String, size: int = 13, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, toggle: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	var normal := _style(Color(0.09, 0.13, 0.2, 0.9), SLATE, 7.0)
	var hover := _style(Color(0.12, 0.18, 0.28, 0.95), CYAN, 7.0)
	var pressed := _style(Color(0.08, 0.3, 0.38, 0.95), CYAN, 7.0)
	var disabled := _style(Color(0.07, 0.09, 0.13, 0.7), Color("#1e293b"), 7.0)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_disabled_color", Color("#475569"))
	return b


func _dropdown(width: float) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size = Vector2(width, 0)
	o.add_theme_font_size_override("font_size", 12)
	o.add_theme_stylebox_override("normal", _style(Color(0.09, 0.13, 0.2, 0.9), SLATE, 7.0))
	o.add_theme_stylebox_override("hover", _style(Color(0.12, 0.18, 0.28, 0.95), CYAN, 7.0))
	o.add_theme_stylebox_override("pressed", _style(Color(0.08, 0.3, 0.38, 0.95), CYAN, 7.0))
	o.add_theme_stylebox_override("disabled", _style(Color(0.07, 0.09, 0.13, 0.7), Color("#1e293b"), 7.0))
	o.add_theme_color_override("font_color", INK)
	return o


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "HUD"
	add_child(_hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)

	# --- barre du haut -------------------------------------------------
	var top := _panel()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 12
	top.offset_right = -12
	top.offset_top = 10
	top.offset_bottom = 54
	root.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	top.add_child(row)
	var title := _label("MARÉE v3", 16, CYAN)
	title.add_theme_font_size_override("font_size", 16)
	row.add_child(title)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", _style(Color(0.05, 0.2, 0.25, 0.9), CYAN, 6.0))
	_status_lbl = _label("connexion…", 12, Color("#a5f3fc"))
	badge.add_child(_status_lbl)
	row.add_child(badge)
	_stats_lbl = _label("t 0 · 0:00 · évacués 0/0", 12, INK)
	row.add_child(_stats_lbl)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	for mode in ["L0", "L1", "cut"]:
		var pb := _button("Cut" if mode == "cut" else mode, true)
		pb.pressed.connect(set_floor_mode.bind(mode))
		row.add_child(pb)
		_pills[mode] = pb
	row.add_child(VSeparator.new())
	_world_pick = _dropdown(150)
	row.add_child(_world_pick)
	_level_pick = _dropdown(60)
	row.add_child(_level_pick)
	_policy_pick = _dropdown(110)
	row.add_child(_policy_pick)
	_switch_btn = _button("Switch")
	_switch_btn.pressed.connect(_on_switch_pressed)
	_switch_btn.disabled = true
	row.add_child(_switch_btn)
	_world_pick.item_selected.connect(_on_world_picked)
	_refresh_world_picker()

	# --- bandeau KPI -----------------------------------------------------
	var kpi := _panel()
	kpi.set_anchors_preset(Control.PRESET_TOP_WIDE)
	kpi.offset_left = 12
	kpi.offset_right = -12
	kpi.offset_top = 62
	kpi.offset_bottom = 108
	root.add_child(kpi)
	var krow := HBoxContainer.new()
	krow.add_theme_constant_override("separation", 6)
	kpi.add_child(krow)
	for def in [["I1", "I1 Consensus"], ["I2", "I2 Entropie"], ["I3", "I3 Évacués"],
			["I5", "I5 Densité max"], ["I6", "I6 Écart croyance"], ["I7", "I7 Délai"]]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		cell.add_child(_label(def[1], 10, DIM))
		var v := _label("—", 15, INK)
		cell.add_child(v)
		_kpi_vals[def[0]] = v
		krow.add_child(cell)

	# --- tiroir directeur de crise ----------------------------------------
	_drawer_toggle = _button("◂ Directeur de crise")
	_drawer_toggle.position = Vector2(12, 116)
	_drawer_toggle.custom_minimum_size = Vector2(300, 26)
	_drawer_toggle.pressed.connect(_toggle_drawer)
	root.add_child(_drawer_toggle)
	_drawer = _panel()
	_drawer.position = Vector2(12, 146)
	_drawer.custom_minimum_size = Vector2(300, 0)
	root.add_child(_drawer)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_drawer.add_child(box)
	box.add_child(_label("ANNONCE (PA)", 10, DIM))
	_announce_edit = LineEdit.new()
	_announce_edit.text = "Évacuation immédiate, sortie B"
	_announce_edit.add_theme_font_size_override("font_size", 12)
	_announce_edit.add_theme_stylebox_override("normal", _style(Color(0.04, 0.06, 0.1, 0.95), SLATE, 6.0))
	_announce_edit.add_theme_stylebox_override("focus", _style(Color(0.04, 0.06, 0.1, 0.95), CYAN, 6.0))
	box.add_child(_announce_edit)
	var send := _button("Envoyer l'annonce")
	send.pressed.connect(_inject_announcement)
	box.add_child(send)
	_inject_buttons.append(send)
	box.add_child(_label("FERMER UNE ISSUE", 10, DIM))
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	box.add_child(r2)
	_exit_pick = _dropdown(90)
	r2.add_child(_exit_pick)
	var close := _button("Fermer")
	close.pressed.connect(_inject_exit_closed)
	r2.add_child(close)
	_inject_buttons.append(close)
	box.add_child(_label("DANGER", 10, DIM))
	var smoke := _button("Fumée ici")
	smoke.pressed.connect(_inject_smoke)
	box.add_child(smoke)
	_inject_buttons.append(smoke)
	_hint = _label("connexion…", 11, DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(280, 0)
	box.add_child(_hint)
	_notes_lbl = _label("", 11, WARN)
	_notes_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notes_lbl.custom_minimum_size = Vector2(280, 0)
	box.add_child(_notes_lbl)

	# --- dossier de l'agent ----------------------------------------------------
	_dossier_panel = _panel()
	_dossier_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_dossier_panel.offset_left = -360
	_dossier_panel.offset_right = -12
	_dossier_panel.offset_top = 116
	_dossier_panel.offset_bottom = -12
	_dossier_panel.visible = false
	root.add_child(_dossier_panel)
	var dbox := VBoxContainer.new()
	dbox.add_theme_constant_override("separation", 6)
	_dossier_panel.add_child(dbox)
	var head := HBoxContainer.new()
	dbox.add_child(head)
	_dossier_title = _label("—", 15, CYAN)
	_dossier_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_dossier_title)
	_follow_btn = _button("Suivre (F)", true)
	_follow_btn.toggled.connect(func(on: bool):
		if on:
			follow_selected()
		else:
			release_follow())
	head.add_child(_follow_btn)
	_dossier_text = RichTextLabel.new()
	_dossier_text.bbcode_enabled = true
	_dossier_text.scroll_active = true
	_dossier_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dossier_text.add_theme_font_size_override("normal_font_size", 12)
	_dossier_text.add_theme_font_size_override("bold_font_size", 12)
	dbox.add_child(_dossier_text)

	# --- bandeau d'annonce -----------------------------------------------------
	_banner = _panel()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -240
	_banner.offset_right = 240
	_banner.offset_top = 118
	_banner.offset_bottom = 156
	_banner.modulate.a = 0.0
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(_banner as BracketPanel).bracket = WARN
	root.add_child(_banner)
	_banner_lbl = _label("", 14, Color("#fde68a"))
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.add_child(_banner_lbl)
	_apply_live_state()


func _toggle_drawer() -> void:
	_drawer.visible = not _drawer.visible
	_drawer_toggle.text = "◂ Directeur de crise" if _drawer.visible else "▸ Directeur de crise"


func _on_world_picked(_i: int) -> void:
	_fill_level_pick()


func _refresh_world_picker() -> void:
	if _world_pick == null:
		return
	_world_pick.clear()
	var cur := 0
	var ids: Array = []
	for w in _available_worlds:
		var wid := _s(w, "id") if typeof(w) == TYPE_DICTIONARY else str(w)
		if wid.is_empty():
			continue
		ids.append(wid)
	if ids.is_empty() and not _world_id.is_empty():
		ids.append(_world_id)
	for i in range(ids.size()):
		_world_pick.add_item(str(ids[i]))
		_world_pick.set_item_metadata(i, str(ids[i]))
		if str(ids[i]) == _world_id:
			cur = i
	if _world_pick.item_count > 0:
		_world_pick.select(cur)
	_fill_level_pick()
	_policy_pick.clear()
	_policy_pick.add_item("(défaut)")
	var sel := 0
	for p in _policies:
		var ps := _s(p, "id", _s(p, "name", str(p))) if typeof(p) == TYPE_DICTIONARY else str(p)
		_policy_pick.add_item(ps)
		if ps == _policy:
			sel = _policy_pick.item_count - 1
	if _policies.is_empty() and not _policy.is_empty():
		_policy_pick.add_item(_policy)
		sel = 1
	_policy_pick.select(sel)


func _fill_level_pick() -> void:
	_level_pick.clear()
	var wid := ""
	if _world_pick.selected >= 0 and _world_pick.item_count > 0:
		wid = str(_world_pick.get_item_metadata(_world_pick.selected))
	var levels: Array = []
	for w in _available_worlds:
		if typeof(w) == TYPE_DICTIONARY and _s(w, "id") == wid and typeof((w as Dictionary).get("levels")) == TYPE_ARRAY:
			levels = (w as Dictionary)["levels"]
	if levels.is_empty():
		levels = _level_order.duplicate() if wid == _world_id else []
	if levels.is_empty():
		levels = [_sim_level]
	for l in levels:
		_level_pick.add_item(_s(l, "id", str(l)) if typeof(l) == TYPE_DICTIONARY else str(l))
	for i in range(_level_pick.item_count):
		if _level_pick.get_item_text(i) == _sim_level:
			_level_pick.select(i)


func _refresh_exit_options() -> void:
	if _exit_pick == null:
		return
	var ids: Array = []
	for lid in _level_order:
		if lid != _sim_level and _level_order.size() > 1 and _sim_level in _level_order:
			continue
		for ex in _level_dict(lid).get("exits", []):
			var eid := _s(ex, "id")
			if not eid.is_empty() and not (eid in ids):
				ids.append(eid)
	if ids.is_empty():
		for eid in _exit_center:
			ids.append(str(eid))
	var same := _exit_pick.item_count == ids.size()
	if same:
		for i in range(ids.size()):
			if _exit_pick.get_item_text(i) != str(ids[i]):
				same = false
	if same:
		return
	_exit_pick.clear()
	for eid in ids:
		_exit_pick.add_item(str(eid))
	if _exit_pick.item_count > 0:
		_exit_pick.select(0)


func _inject_announcement() -> void:
	var text := _announce_edit.text.strip_edges()
	if text.is_empty():
		_note("✖ annonce vide")
		return
	_send({"type": "inject", "kind": "announcement", "text": text})


func _inject_exit_closed() -> void:
	if _exit_pick.selected < 0:
		return
	_send({"type": "inject", "kind": "close_exit", "exit": _exit_pick.get_item_text(_exit_pick.selected)})


func _inject_smoke() -> void:
	if _last_click_m.x < 0.0:
		_note("✖ cliquez d'abord sur le sol")
		return
	_send({"type": "inject", "kind": "smoke", "origin": [_last_click_m.x, _last_click_m.y], "radius": 8.0})


func _esc(t: String) -> String:
	return t.replace("[", "[lb]")


func _update_hud(now: float) -> void:
	_status_lbl.text = _status
	var alive := _actors.size() - _count_evacuated()
	var tot := maxi(_total_agents, _actors.size())
	var secs := int(_tick * 2)
	_stats_lbl.text = "t %d · %d:%02d · évacués %d/%d" % [_tick, secs / 60, secs % 60, _evacuated, tot]
	var fmt := {
		"I1": "%.2f", "I2": "%.2f", "I3": "%.0f %%", "I5": "%.2f /m²", "I6": "%.2f", "I7": "%.0f s",
	}
	for k in _kpi_vals:
		var lbl: Label = _kpi_vals[k]
		if _ind.has(k):
			var v: float = _ind[k]
			if k == "I3" and v <= 1.0:
				v *= 100.0
			lbl.text = fmt[k] % v
		elif k == "I3":
			lbl.text = "%d" % _evacuated
		else:
			lbl.text = "—"
	_notes_lbl.text = "\n".join(_notes)
	# bandeau d'annonce : 9 s puis fondu
	var age := now - _announcement_at
	if not _announcement.is_empty() and age < BANNER_S:
		_banner_lbl.text = "📢 " + _announcement
		_banner.modulate.a = clampf((BANNER_S - age) / 1.5, 0.0, 1.0)
	else:
		_banner.modulate.a = 0.0
	# dossier
	var sel_ok := not _selected.is_empty() and _agents.has(_selected)
	_dossier_panel.visible = sel_ok
	if sel_ok and (_dossier_dirty or now - _dossier_t > 0.5):
		_dossier_dirty = false
		_dossier_t = now
		_render_dossier()
	if alive < 0:
		pass


func _count_evacuated() -> int:
	var n := 0
	for k in _actors:
		if (_actors[k] as Actor).evacuated:
			n += 1
	return n


func _render_dossier() -> void:
	var e: Dictionary = _agents.get(_selected, {})
	var labels: Dictionary = {}
	if typeof(_dossier.get("labels")) == TYPE_DICTIONARY:
		labels = _dossier["labels"]
	var measured: Dictionary = labels.get("measured", {}) if typeof(labels.get("measured")) == TYPE_DICTIONARY else {}
	var derived: Dictionary = labels.get("derived", {}) if typeof(labels.get("derived")) == TYPE_DICTIONARY else {}
	var generated: Dictionary = labels.get("generated", {}) if typeof(labels.get("generated")) == TYPE_DICTIONARY else {}
	var dossier_for := _aid_of(_s(measured, "agent", _s(_dossier, "agent")))
	if dossier_for != _selected:
		measured = {}
		derived = {}
		generated = {}
	var a: Actor = _actors.get(_selected)
	_dossier_title.text = "%s · %s" % [_selected, _s(e, "profile", "—")]
	var t := ""
	t += "[b][color=#22d3ee]MESURÉ[/color][/b]\n"
	t += "archétype : %s\n" % _esc(_s(measured, "archetype", _s(e, "profile", "—")))
	t += "zone : %s\n" % _esc(_s(measured, "space", _s(e, "space", "—")))
	if a != null:
		t += "vitesse : %.2f m/s\n" % a.speed
		t += "position : (%.1f, %.1f)\n" % [a.position.x, a.position.z]
	var pol := _s(measured, "policy", _s(e, "policy", ""))
	if not pol.is_empty():
		var model := _s(measured, "model_alias", "")
		t += "politique : %s%s\n" % [_esc(pol), (" · " + _esc(model)) if not model.is_empty() else ""]
	t += "\n[b][color=#a78bfa]DÉDUIT[/color][/b]\n"
	var known: Array = derived.get("known_exits", []) if typeof(derived.get("known_exits")) == TYPE_ARRAY else []
	var all_exits: Array = []
	for k in _exit_center:
		all_exits.append(str(k))
	var unknown: Array = []
	for k in all_exits:
		if not (k in known) and not known.is_empty():
			unknown.append(k)
	t += "issues connues : %s\n" % (", ".join(known.map(func(x): return str(x))) if not known.is_empty() else "—")
	if not unknown.is_empty():
		t += "issues inconnues : %s\n" % ", ".join(unknown)
	var beliefs: Dictionary = derived.get("beliefs", {}) if typeof(derived.get("beliefs")) == TYPE_DICTIONARY else {}
	for b in beliefs:
		var bd: Variant = beliefs[b]
		var conf := float((bd as Dictionary).get("confidence", 0.0)) if typeof(bd) == TYPE_DICTIONARY else 0.0
		var closed := bool(_closed_exits.get(str(b), false))
		var col := BELIEF_COLORS.get(str(b), NO_BELIEF) as Color
		t += "[color=#%s]■[/color] %s : %d %%%s\n" % [col.to_html(false), _esc(str(b)), int(conf * 100.0),
			"  [color=#ef4444]⚠ FERMÉE[/color]" if closed else ""]
	var bel := _s(e, "belief")
	if not bel.is_empty() and bool(_closed_exits.get(bel, false)):
		t += "[color=#ef4444]⚠ croit en la sortie %s, déjà fermée[/color]\n" % _esc(bel)
	var mem: Array = derived.get("remembered_events", []) if typeof(derived.get("remembered_events")) == TYPE_ARRAY else []
	if not mem.is_empty():
		t += "mémoire / entendu :\n"
		for i in range(mini(6, mem.size())):
			var ev: Variant = mem[i]
			if typeof(ev) == TYPE_DICTIONARY:
				t += " · t%s %s\n" % [str((ev as Dictionary).get("tick", "?")), _esc(_s(ev as Dictionary, "text", _s(ev as Dictionary, "content", "")))]
			else:
				t += " · %s\n" % _esc(str(ev))
	t += "\n[b][color=#fbbf24]GÉNÉRÉ[/color][/b]\n"
	var expl := _s(generated, "explanation", _s(e, "explanation", ""))
	if expl.is_empty():
		var ld: Variant = e.get("last_decision")
		if typeof(ld) == TYPE_DICTIONARY:
			expl = _s(ld as Dictionary, "reason")
	t += "%s\n" % (_esc(expl) if not expl.is_empty() else "(aucune explication reçue)")
	_dossier_text.text = t
