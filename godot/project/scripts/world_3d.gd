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
const HUMAN_H := 1.72
const WALL_T := 0.28
const CUT_SCALE := 0.34

const KIND_TEX := {
	"hall": "marble_01", "atrium": "marble_01", "rotonde": "marble_01",
	"foyer": "marble_01", "concourse": "interior_tiles", "quai": "concrete_floor_01",
	"entree": "interior_tiles", "passage": "interior_tiles", "food": "interior_tiles",
	"galerie": "herringbone_parquet", "gallery": "herringbone_parquet",
	"musee": "herringbone_parquet", "auditorium": "Carpet016",
	"boutique": "Carpet016", "shop": "Carpet016",
	"bureau": "herringbone_parquet", "reunion": "Carpet016",
	"appart": "herringbone_parquet", "palier": "concrete_floor_01", "couloir": "interior_tiles",
}
const POLY_HAVEN := "res://assets/textures/poly_haven/"
const AMBIENT := "res://assets/textures/ambientcg/"
const CHAR_DIR := "res://assets/models/characters/"
const CHAR_FALLBACK_DIR := "res://assets/models/kenney/mini-characters/"
const EXIT_SIGN_TEX := "res://assets/signage/kenney_game_icons/exit.png"
const FURNITURE_MODELS := {
	"bench": [
		"res://assets/models/poly_haven/painted_wooden_bench_1k/painted_wooden_bench_1k.gltf",
		"res://assets/models/poly_haven/painted_wooden_bench_1k/painted_wooden_bench_1k.glb",
	],
	"planter": [
		"res://assets/models/poly_haven/planter_box_02_1k/planter_box_02_1k.gltf",
		"res://assets/models/poly_haven/planter_box_02_1k/planter_box_02_1k.glb",
	],
	"trash": [
		"res://assets/models/poly_haven/metal_trash_can_1k/metal_trash_can_1k.gltf",
		"res://assets/models/poly_haven/metal_trash_can_1k/metal_trash_can_1k.glb",
	],
	"shelf": [
		"res://assets/models/poly_haven/wooden_display_shelves_01_1k/wooden_display_shelves_01_1k.gltf",
		"res://assets/models/poly_haven/wooden_display_shelves_01_1k/wooden_display_shelves_01_1k.glb",
	],
}
const FURNITURE_HEIGHT := {
	"bench": 0.86,
	"planter": 0.92,
	"trash": 0.82,
	"shelf": 1.85,
}
const WORLD_META := {
	"immeuble_aubel": {
		"title": "Immeuble Aubel · Bureaux & Logements",
		"badge": "2 ÉTAGES · MULTI-PIÈCES",
		"desc": "Immeuble en brique terre cuite & verre : bureaux cloisonnés au RDC, logements à l'étage, portes 2 m et 5 issues.",
		"accent": "#ea580c",
	},
	"mall_aubel": {
		"title": "Mall Aubel",
		"badge": "2 ÉTAGES · ATRIUM",
		"desc": "Galerie commerciale lumineuse à 2 niveaux, boutiques colorées, atrium central et 5 sorties.",
		"accent": "#0d9488",
	},
	"museum_aubel": {
		"title": "Musée Aubel",
		"badge": "GALERIE · ROTONDE",
		"desc": "Hall en basalte sombre, galerie d'art en parquet chêne et rotonde des sculptures à goulot étroit.",
		"accent": "#d97706",
	},
	"station_aubel": {
		"title": "Gare / Métro Aubel",
		"badge": "TRANSIT · QUAIS",
		"desc": "Grand hall de métro, portiques de contrôle et quais Nord/Sud balisés à flux rapide.",
		"accent": "#eab308",
	},
	"conference_aubel": {
		"title": "Centre de Conférences",
		"badge": "AUDITORIUM · SCÈNE",
		"desc": "Foyer vitré en marbre, grand auditorium à gradins et scène de conférence à dégagements latéraux.",
		"accent": "#6366f1",
	},
}
const ARCHETYPE_MODEL := {
	"visiteur": 0, "habitue": 1, "famille": 2, "agent_de_securite": 3,
}
const ARCHETYPE_QUATERNIUS := {
	"agent_de_securite": ["quaternius_worker_m.glb"],
	"habitue": ["quaternius_suit_m.glb", "quaternius_suit_f.glb"],
	"famille": ["quaternius_casual_f.glb", "quaternius_casual_m.glb"],
	"visiteur": ["quaternius_casual_m.glb", "quaternius_casual_f.glb", "quaternius_suit_f.glb", "quaternius_suit_m.glb"],
}
const ARCHETYPE_TINT := {
	"visiteur": Color("#64748b"),
	"habitue": Color("#2563eb"),
	"famille": Color("#9333ea"),
	"agent_de_securite": Color("#facc15"),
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
	var anim_offset := 0.0
	var speed_jitter := 1.0
	var speed := 0.0
	var intention := ""
	var emote_until := 0.0
	var hesitate_until := 0.0
	var evacuated := false
	var threatened := false
	var selected := false
	var level_id := "L0"
	var snapped := false
	var ext_waypoints: Array[Vector3] = []
	var ext_arrived := false
	var ext_look_at := Vector3.ZERO
	var ext_wave_next := 0.0
	var ext_wave_period := 11.0

	func step(delta: float, now: float, face_to: Variant) -> void:
		chevron.visible = true
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		chev_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		var prev := position
		if not snapped:
			position = goal
			snapped = true
		else:
			position = position.lerp(goal, 1.0 - exp(-delta * 5.4))
		var v := (position - prev) / maxf(delta, 0.0001)
		vel = vel.lerp(v, 1.0 - exp(-delta * 7.5))
		speed = Vector2(vel.x, vel.z).length()
		if speed > 0.16:
			yaw = lerp_angle(yaw, atan2(vel.x, vel.z), 1.0 - exp(-delta * 8.2))
		elif face_to is Vector3:
			var df: Vector3 = (face_to as Vector3) - position
			if Vector2(df.x, df.z).length() > 0.4:
				yaw = lerp_angle(yaw, atan2(df.x, df.z), 1.0 - exp(-delta * 4.2))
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
		if emote_until > now or (hesitate_until > now and speed < 0.25):
			want = "emote"
		elif speed > 1.85 or (threatened and speed > 0.45):
			want = "sprint"
		elif speed > 0.22:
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

	func step_evacuated(delta: float, now: float) -> void:
		visible = true
		threatened = false
		threat.visible = false
		ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.72)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if not ext_arrived and not ext_waypoints.is_empty():
			chevron.visible = true
			chev_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.65)
			chev_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var wp := ext_waypoints[0]
			var to_wp := wp - position
			var hdist := Vector2(to_wp.x, to_wp.z).length()
			if delta > 0.0:
				if hdist <= 0.14:
					position = wp
					ext_waypoints.remove_at(0)
					if ext_waypoints.is_empty():
						ext_arrived = true
						ext_wave_next = now + ext_wave_period * 0.45
						chevron.visible = false
				else:
					var walk_spd := 1.5 * speed_jitter
					var step_d := minf(walk_spd * delta, hdist)
					var dir := Vector2(to_wp.x, to_wp.z) / maxf(hdist, 0.0001)
					var next_y := lerpf(position.y, wp.y, clampf(step_d / maxf(hdist, 0.0001), 0.0, 1.0))
					position = Vector3(position.x + dir.x * step_d, next_y, position.z + dir.y * step_d)
					speed = walk_spd
					yaw = lerp_angle(yaw, atan2(dir.x, dir.y), 1.0 - exp(-delta * 8.5))
					ground_yaw = yaw
					chevron.rotation.y = ground_yaw
					body.rotation.y = yaw
					phase += delta * (4.0 + speed * 3.0)
					_play("walk")
			else:
				speed = 0.0
				_play("idle")
		else:
			ext_arrived = true
			chevron.visible = false
			speed = 0.0
			vel = Vector3.ZERO
			var look_d := Vector2(ext_look_at.x - position.x, ext_look_at.z - position.z)
			if look_d.length() > 0.2:
				var target_yaw := atan2(look_d.x, look_d.y)
				yaw = lerp_angle(yaw, target_yaw, 1.0 - exp(-maxf(delta, 0.016) * 6.0))
			body.rotation.y = yaw
			if delta > 0.0 and now >= ext_wave_next and roles.has("emote"):
				emote_until = now + 1.8
				ext_wave_next = now + ext_wave_period
			_play("emote" if emote_until > now else "idle")
		if fallback_rig:
			body.position.y = absf(sin(phase)) * 0.06 * clampf(speed, 0.0, 2.0) if not ext_arrived else 0.0
			body.rotation.z = sin(phase) * 0.05 * clampf(speed, 0.0, 2.0) if not ext_arrived else 0.0
		var s := 1.28 if selected else 1.0
		ring.scale = ring.scale.lerp(Vector3(s, 1, s), 1.0 - exp(-maxf(delta, 0.016) * 10.0))

	func _play(role: String) -> void:
		var switched := (role != cur_role)
		cur_role = role
		if anim == null or not roles.has(role):
			return
		var anim_name := str(roles[role])
		if switched:
			anim.play(anim_name, 0.24)
			if role != "emote":
				var an := anim.get_animation(anim_name)
				if an != null and an.length > 0.05:
					anim.advance(anim_offset * an.length)
		if role == "walk":
			anim.speed_scale = clampf((speed / 1.35) * speed_jitter, 0.7, 1.6)
		elif role == "sprint":
			anim.speed_scale = clampf((speed / 2.2) * speed_jitter, 0.85, 1.6)
		elif role == "idle":
			anim.speed_scale = clampf(0.85 + 0.3 * anim_offset, 0.8, 1.15)
		else:
			anim.speed_scale = 1.0

	func set_belief(c: Color) -> void:
		ring_mat.albedo_color = c
		chev_mat.albedo_color = c


# --- état réseau / protocole ----------------------------------------
var _ws := WebSocketPeer.new()
var _demo := false
var _live := false
var _pending_launch: Dictionary = {}
var _last_reconnect_ms := 0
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
var _ext_spots: Array[Vector2] = []
var _ext_assigned: Dictionary = {}     # aid -> {waypoints, look_at, wave_period}

# --- monde 3D ---------------------------------------------------------
var _world_root: Node3D
var _exterior_root: Node3D
var _actor_root: Node3D
var _fx_root: Node3D
var _env: Environment
var _level_nodes: Dictionary = {}     # lid -> {root, walls, furn, floors, rails, elev, height}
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
var _fill_light: DirectionalLight3D
var _bounce_light: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _world_theme := "mall_aubel"

# --- lecture & sessions -----------------------------------------------
var _paused := false
var _sim_speed := 1.0
var _is_replay := false
var _saved_sessions: Array = []
var _toast_text := ""
var _toast_until := -1000.0

# --- caméra -----------------------------------------------------------
var _cam: Camera3D
var _cam_mode := "free"               # free | follow
var _target := Vector3(24, 0, 16)
var _dist := 38.0
var _yaw := 0.12
var _pitch := 0.62
var _d_target := Vector3(24, 0, 16)
var _d_dist := 38.0
var _d_yaw := 0.12
var _d_pitch := 0.62
var _follow_off := 0.45
var _follow_yaw := 0.45
var _follow_pitch := 0.45
var _lmb := false
var _lmb_press_pos := Vector2.ZERO
var _lmb_dragged := false
var _rmb := false
var _mmb := false

# --- démo ---------------------------------------------------------------
var _demo_agents: Array = []
var _demo_t := 0.0
var _local_worlds: Dictionary = {}    # wid -> {id, levels, spaces, exits, dims, data}

# --- HUD & Lobby ----------------------------------------------------------
var _hud: CanvasLayer
var _status_lbl: Label
var _stats_lbl: Label
var _llm_badge: PanelContainer
var _llm_badge_lbl: Label
var _llm_live_count := 0
var _llm_fallback_count := 0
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
var _compass_btn: Button
var _playback_dock: PanelContainer
var _restart_btn: Button
var _pause_btn: Button
var _save_btn: Button
var _sessions_btn: Button
var _speed_btns: Dictionary = {}
var _dock_tick_lbl: Label
var _sessions_modal: Control
var _sessions_list_box: VBoxContainer
var _help_btn: Button
var _help_panel: PanelContainer
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _lobby: Control
var _lobby_grid: GridContainer
var _lobby_status_lbl: Label
var _lobby_btn: Button
var _lobby_cards: Dictionary = {}     # wid -> {level_opt, policy_opt, launch_btn}
var _lobby_tab_worlds: Button
var _lobby_tab_sessions: Button
var _lobby_worlds_wrap: Control
var _lobby_sessions_wrap: Control
var _lobby_sessions_box: VBoxContainer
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
	_exterior_root = Node3D.new()
	_exterior_root.name = "Exterior"
	add_child(_exterior_root)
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
	_scan_local_worlds()
	_build_hud()
	# Ne jamais démarrer sur un écran noir vide : précharger le monde local en toile de fond
	var init_world := OS.get_environment("MAREE_WORLD")
	if init_world.is_empty():
		init_world = "immeuble_aubel" if _local_worlds.has("immeuble_aubel") else "mall_aubel"
	if _demo:
		_load_demo_world(init_world)
		_populate_demo()
	else:
		_preload_preview_world(init_world)
		_connect_ws()
	var show_lobby := true
	if OS.get_environment("MAREE_SKIP_LOBBY") == "1" or not OS.get_environment("MAREE_CAPTURE_PATH").is_empty():
		show_lobby = false
	if OS.get_environment("MAREE_SHOW_LOBBY") == "1":
		show_lobby = true
	set_lobby_visible(show_lobby)


func _ws_target_url() -> String:
	var url := OS.get_environment("MAREE_WS_URL")
	return "ws://127.0.0.1:8766" if url.is_empty() else url


func _connect_ws() -> Error:
	_last_reconnect_ms = Time.get_ticks_msec()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 8 * 1024 * 1024
	_ws.outbound_buffer_size = 1 * 1024 * 1024
	var err := _ws.connect_to_url(_ws_target_url())
	if err == OK:
		_status = "connexion…"
	else:
		_status = "hors-ligne · démo prête"
	return err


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
				if _status in ["connexion…", "hors-ligne · démo", "hors-ligne · démo prête"]:
					_status = "connecté"
			WebSocketPeer.STATE_CLOSED:
				if not _pending_launch.is_empty():
					var pl := _pending_launch
					_pending_launch.clear()
					_launch_demo_world(str(pl.get("world", _world_id)), str(pl.get("level", "")))
				elif _status != "terminé" and not _demo:
					_status = "hors-ligne · démo"
		if not _pending_launch.is_empty() and Time.get_ticks_msec() > int(_pending_launch.get("deadline_ms", 0)):
			var pl2 := _pending_launch
			_pending_launch.clear()
			_launch_demo_world(str(pl2.get("world", _world_id)), str(pl2.get("level", "")))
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
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_top_color = Color(0.36, 0.56, 0.78)
	_sky_mat.sky_horizon_color = Color(0.68, 0.75, 0.83)
	_sky_mat.ground_bottom_color = Color(0.20, 0.23, 0.28)
	_sky_mat.ground_horizon_color = Color(0.45, 0.50, 0.56)
	_sky_mat.sky_curve = 0.14
	_sky_mat.ground_curve = 0.08
	_sky_mat.sun_angle_max = 22.0
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_color = Color(0.86, 0.90, 0.94)
	env.ambient_light_energy = 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.72
	env.tonemap_white = 4.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.73, 0.82)
	env.fog_density = 0.0018
	env.fog_aerial_perspective = 0.35
	_env = env
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	_sun = DirectionalLight3D.new()
	_sun.name = "SunLight"
	_sun.rotation_degrees = Vector3(-52, -34, 0)
	_sun.light_color = Color(1.0, 0.96, 0.90)
	_sun.light_energy = 0.75
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 130.0
	_sun.shadow_bias = 0.015
	_sun.shadow_normal_bias = 0.8
	_sun.directional_shadow_blend_splits = true
	add_child(_sun)
	_fill_light = DirectionalLight3D.new()
	_fill_light.name = "SkyFillLight"
	_fill_light.rotation_degrees = Vector3(-35, 145, 0)
	_fill_light.light_color = Color(0.80, 0.88, 0.98)
	_fill_light.light_energy = 0.16
	add_child(_fill_light)
	_bounce_light = DirectionalLight3D.new()
	_bounce_light.name = "BounceLight"
	_bounce_light.rotation_degrees = Vector3(65, 30, 0)
	_bounce_light.light_color = Color(0.88, 0.85, 0.80)
	_bounce_light.light_energy = 0.10
	add_child(_bounce_light)


func _apply_world_atmosphere(world_id: String) -> void:
	_world_theme = world_id if not world_id.is_empty() else "mall_aubel"
	if _env == null or _sky_mat == null or _sun == null:
		return
	match _world_theme:
		"immeuble_aubel":
			# Immeuble Aubel : matinée architecturale équilibrée, brique terre cuite & pierre chaude
			_sky_mat.sky_top_color = Color(0.28, 0.48, 0.74)
			_sky_mat.sky_horizon_color = Color(0.68, 0.72, 0.78)
			_sky_mat.ground_bottom_color = Color(0.20, 0.22, 0.26)
			_sky_mat.ground_horizon_color = Color(0.46, 0.47, 0.50)
			_env.ambient_light_color = Color(0.92, 0.89, 0.84)
			_env.ambient_light_energy = 0.30
			_env.fog_light_color = Color(0.66, 0.70, 0.76)
			_env.fog_density = 0.0016
			_sun.light_color = Color(1.0, 0.93, 0.82)
			_sun.light_energy = 0.74
			_sun.rotation_degrees = Vector3(-50, -34, 0)
			if _fill_light != null:
				_fill_light.light_color = Color(0.78, 0.86, 0.96)
				_fill_light.light_energy = 0.15
			if _bounce_light != null:
				_bounce_light.light_color = Color(0.88, 0.76, 0.64)
				_bounce_light.light_energy = 0.10
		"museum_aubel":
			# Musée Aubel : ciel couvert architectural frais + contraste galerie plus profond
			_sky_mat.sky_top_color = Color(0.32, 0.40, 0.52)
			_sky_mat.sky_horizon_color = Color(0.58, 0.64, 0.72)
			_sky_mat.ground_bottom_color = Color(0.18, 0.21, 0.26)
			_sky_mat.ground_horizon_color = Color(0.42, 0.46, 0.52)
			_env.ambient_light_color = Color(0.78, 0.83, 0.92)
			_env.ambient_light_energy = 0.26
			_env.fog_light_color = Color(0.58, 0.64, 0.72)
			_env.fog_density = 0.0020
			_sun.light_color = Color(0.93, 0.95, 1.0)
			_sun.light_energy = 0.64
			_sun.rotation_degrees = Vector3(-48, -22, 0)
			if _fill_light != null:
				_fill_light.light_color = Color(0.76, 0.84, 0.96)
				_fill_light.light_energy = 0.14
			if _bounce_light != null:
				_bounce_light.light_color = Color(0.90, 0.80, 0.66)
				_bounce_light.light_energy = 0.09
		"station_aubel":
			# Gare / Métro Aubel : lumière urbaine nette et contrastée
			_sky_mat.sky_top_color = Color(0.30, 0.50, 0.76)
			_sky_mat.sky_horizon_color = Color(0.64, 0.72, 0.80)
			_sky_mat.ground_bottom_color = Color(0.20, 0.23, 0.28)
			_sky_mat.ground_horizon_color = Color(0.46, 0.51, 0.58)
			_env.ambient_light_color = Color(0.86, 0.91, 0.96)
			_env.ambient_light_energy = 0.30
			_env.fog_light_color = Color(0.64, 0.72, 0.80)
			_env.fog_density = 0.0017
			_sun.light_color = Color(0.96, 0.98, 1.0)
			_sun.light_energy = 0.72
			_sun.rotation_degrees = Vector3(-56, -42, 0)
			if _fill_light != null:
				_fill_light.light_color = Color(0.74, 0.86, 0.98)
				_fill_light.light_energy = 0.16
			if _bounce_light != null:
				_bounce_light.light_color = Color(0.82, 0.86, 0.90)
				_bounce_light.light_energy = 0.08
		"conference_aubel":
			# Centre de Conférences : lumière de pavillon moderne équilibrée, foyer sobre / auditorium profond
			_sky_mat.sky_top_color = Color(0.32, 0.46, 0.72)
			_sky_mat.sky_horizon_color = Color(0.64, 0.70, 0.79)
			_sky_mat.ground_bottom_color = Color(0.19, 0.22, 0.28)
			_sky_mat.ground_horizon_color = Color(0.44, 0.49, 0.58)
			_env.ambient_light_color = Color(0.84, 0.88, 0.95)
			_env.ambient_light_energy = 0.28
			_env.fog_light_color = Color(0.62, 0.69, 0.78)
			_env.fog_density = 0.0018
			_sun.light_color = Color(0.97, 0.95, 0.92)
			_sun.light_energy = 0.70
			_sun.rotation_degrees = Vector3(-50, -30, 0)
			if _fill_light != null:
				_fill_light.light_color = Color(0.78, 0.84, 0.98)
				_fill_light.light_energy = 0.15
			if _bounce_light != null:
				_bounce_light.light_color = Color(0.86, 0.84, 0.90)
				_bounce_light.light_energy = 0.09
		_:
			# Mall Aubel : atrium commercial lumineux sans surexposition
			_sky_mat.sky_top_color = Color(0.36, 0.58, 0.82)
			_sky_mat.sky_horizon_color = Color(0.70, 0.76, 0.84)
			_sky_mat.ground_bottom_color = Color(0.20, 0.23, 0.28)
			_sky_mat.ground_horizon_color = Color(0.48, 0.52, 0.58)
			_env.ambient_light_color = Color(0.92, 0.90, 0.86)
			_env.ambient_light_energy = 0.32
			_env.fog_light_color = Color(0.68, 0.74, 0.82)
			_env.fog_density = 0.0016
			_sun.light_color = Color(1.0, 0.95, 0.86)
			_sun.light_energy = 0.75
			_sun.rotation_degrees = Vector3(-54, -36, 0)
			if _fill_light != null:
				_fill_light.light_color = Color(0.80, 0.88, 0.98)
				_fill_light.light_energy = 0.17
			if _bounce_light != null:
				_bounce_light.light_color = Color(0.90, 0.86, 0.80)
				_bounce_light.light_energy = 0.10


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "Camera"
	_cam.fov = 46.0
	_cam.near = 0.15
	_cam.far = 700.0
	_cam.current = true
	add_child(_cam)
	_apply_camera_now()


func _frame_overview() -> void:
	var c := _bounds.get_center()
	var span := maxf(_bounds.size.x, _bounds.size.y)
	_d_target = Vector3(c.x, _elev_of(_sim_level) * 0.45 + 0.5, c.y)
	_d_dist = clampf(span * 0.76, 12.0, 220.0)
	_d_yaw = 0.12
	_d_pitch = 0.62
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
		if a == null or not a.visible:
			release_follow()
		else:
			_d_target = a.position + Vector3(0, 1.25, 0)
			_d_dist = clampf(_d_dist, 2.0, 12.0)
			_d_yaw = _follow_yaw
			_d_pitch = clampf(_follow_pitch, 0.15, 1.48)
	var k := 1.0 - exp(-delta * 7.0)
	_target = _target.lerp(_d_target, k)
	_dist = lerpf(_dist, _d_dist, k)
	_yaw = lerp_angle(_yaw, _d_yaw, k)
	_pitch = lerpf(_pitch, _d_pitch, k)
	_place_camera()


func reset_camera_view() -> void:
	release_follow()
	_frame_overview()


func _compass_cardinal(yaw_rad: float) -> String:
	var deg := fposmod(rad_to_deg(yaw_rad), 360.0)
	var dirs := ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
	return dirs[int(round(deg / 45.0)) % 8]


func _pan(v: Vector2) -> void:
	var right := Vector3(cos(_d_yaw), 0, -sin(_d_yaw))
	var fwd := Vector3(-sin(_d_yaw), 0, -cos(_d_yaw))
	_d_target += right * v.x + fwd * -v.y
	_d_target.x = clampf(_d_target.x, _bounds.position.x - 18.0, _bounds.end.x + 18.0)
	_d_target.z = clampf(_d_target.z, _bounds.position.y - 18.0, _bounds.end.y + 18.0)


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
	var a: Actor = _actors[_selected]
	_cam_mode = "follow"
	_d_dist = 4.8
	_follow_yaw = a.yaw + PI + 0.45
	_follow_pitch = 0.46
	_d_yaw = _follow_yaw
	_d_pitch = _follow_pitch
	_follow_off = 0.45
	_sync_follow_button()


func release_follow() -> void:
	if _cam_mode == "follow":
		_cam_mode = "free"
		_d_dist = clampf(_d_dist * 3.2, 12.0, 80.0)
		_d_pitch = clampf(_d_pitch, 0.45, 0.85)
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
# Entrées (Google Maps Pan + Orbite 360° libre y compris en suivi)
# ======================================================================
func _unhandled_input(event: InputEvent) -> void:
	if _cam == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var min_d := 2.0 if _cam_mode == "follow" else 2.2
		var max_d := 12.0 if _cam_mode == "follow" else 260.0
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_d_dist = clampf(_d_dist * 0.88, min_d, max_d)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_d_dist = clampf(_d_dist * 1.14, min_d, max_d)
			MOUSE_BUTTON_RIGHT:
				_rmb = mb.pressed
			MOUSE_BUTTON_MIDDLE:
				_mmb = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_lmb = true
					_lmb_press_pos = mb.position
					_lmb_dragged = false
				else:
					if _lmb and not _lmb_dragged and not mb.ctrl_pressed:
						_click(mb.position)
					_lmb = false
					_lmb_dragged = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _lmb:
			if not _lmb_dragged and mm.position.distance_to(_lmb_press_pos) > 5.0:
				_lmb_dragged = true
			if _lmb_dragged:
				if mm.ctrl_pressed:
					_orbit_delta(mm.relative)
				elif _cam_mode == "free":
					_pan(Vector2(-mm.relative.x, -mm.relative.y) * _d_dist * 0.0018)
		elif _rmb:
			_orbit_delta(mm.relative)
		elif _mmb and _cam_mode == "free":
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * _d_dist * 0.0018)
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
			KEY_SPACE:
				if get_viewport().gui_get_focus_owner() == null:
					toggle_pause()
			KEY_ESCAPE:
				if _help_panel != null and _help_panel.visible:
					_help_panel.visible = false
				elif _sessions_modal != null and _sessions_modal.visible:
					_sessions_modal.visible = false
				elif _cam_mode == "follow":
					release_follow()
				elif _lobby != null and _lobby.visible:
					set_lobby_visible(false)
				else:
					select_agent("")
			KEY_HOME:
				reset_camera_view()


func _orbit_delta(rel: Vector2) -> void:
	if _cam_mode == "follow":
		_follow_yaw -= rel.x * 0.0065
		_follow_pitch = clampf(_follow_pitch + rel.y * 0.0055, 0.15, 1.48)
		_d_yaw = _follow_yaw
		_d_pitch = _follow_pitch
	else:
		_d_yaw -= rel.x * 0.0065
		_d_pitch = clampf(_d_pitch + rel.y * 0.0055, 0.15, 1.48)


func _click(pos: Vector2) -> void:
	var from := _cam.project_ray_origin(pos)
	var dir := _cam.project_ray_normal(pos)
	var best := ""
	var best_t := INF
	for aid in _actors:
		var a: Actor = _actors[aid]
		if not a.visible:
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
			var kind := _s(q as Dictionary, "kind", _s(m, "kind", "")) if typeof(q) == TYPE_DICTIONARY else _s(m, "kind", "")
			if kind in ["restart", "switch_world", "replay_session"]:
				_reset_run_state()
			_note("✔ %s en file" % (kind if not kind.is_empty() else "?"))
		"error":
			var msg := _s(m, "reason", "")
			if msg.is_empty() and typeof(m.get("error")) == TYPE_DICTIONARY:
				msg = _s(m["error"] as Dictionary, "message", "erreur")
			_note("✖ %s" % (msg if not msg.is_empty() else "erreur"))
		"end":
			_status = "terminé"
		"injection":
			_note("injecté : %s" % _s(m, "kind", "?"))
		"playback":
			_handle_playback(m)
		"session_saved":
			_handle_session_saved(m)
		"sessions_list":
			_handle_sessions_list(m)


func _handle_hello(m: Dictionary) -> void:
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
	_protocol_v = 3
	_caps = m.get("capabilities", []) if typeof(m.get("capabilities")) == TYPE_ARRAY else []
	_live = ("inject" in _caps) if m.has("capabilities") else bool(m.get("live", false))
	_total_agents = int(m.get("agents", _total_agents))
	_is_replay = bool(m.get("replay", false))
	if m.has("paused"):
		_paused = bool(m.get("paused", false))
	if m.has("speed") and m.get("speed") != null:
		_sim_speed = clampf(float(m.get("speed", 1.0)), 0.25, 4.0)
	if typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		_saved_sessions = m["saved_sessions"]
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
	_status = "rejeu" if _is_replay else ("live" if _live else "rejeu")
	_refresh_world_picker()
	_refresh_lobby()
	_refresh_sessions_ui()
	_sync_playback_ui()
	_refresh_exit_options()
	_refresh_llm_badge()
	_apply_live_state()
	if not _pending_launch.is_empty():
		var pw := str(_pending_launch.get("world", ""))
		var pl := str(_pending_launch.get("level", ""))
		var pp := str(_pending_launch.get("policy", ""))
		_pending_launch.clear()
		if "switch_world" in _caps and not pw.is_empty():
			request_switch_world(pw, pl, pp)


func _handle_playback(m: Dictionary) -> void:
	if m.has("paused"):
		_paused = bool(m.get("paused", false))
	if m.has("speed") and m.get("speed") != null:
		_sim_speed = clampf(float(m.get("speed", 1.0)), 0.25, 4.0)
	_sync_playback_ui()


func _handle_session_saved(m: Dictionary) -> void:
	if typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		_saved_sessions = m["saved_sessions"]
	elif typeof(m.get("session")) == TYPE_DICTIONARY:
		_saved_sessions.append(m["session"])
	var meta: Dictionary = m.get("session", {}) if typeof(m.get("session")) == TYPE_DICTIONARY else {}
	var sname := _s(meta, "name", _s(meta, "world_id", "session"))
	_show_toast("✔ Session sauvegardée · %s" % sname)
	_refresh_sessions_ui()
	_refresh_lobby()


func _handle_sessions_list(m: Dictionary) -> void:
	if typeof(m.get("sessions")) == TYPE_ARRAY:
		_saved_sessions = m["sessions"]
	elif typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		_saved_sessions = m["saved_sessions"]
	_refresh_sessions_ui()
	_refresh_lobby()


func _show_toast(msg: String, duration_s: float = 4.0) -> void:
	_toast_text = msg
	_toast_until = Time.get_ticks_msec() / 1000.0 + duration_s
	_note(msg)


func restart_simulation() -> void:
	_paused = false
	_sync_playback_ui()
	if _demo:
		_launch_demo_world(_world_id, _sim_level)
		_show_toast("↺ Simulation redémarrée")
		return
	if _send({"type": "restart"}):
		_show_toast("↺ Redémarrage demandé")
	else:
		_show_toast("✖ Hors-ligne : redémarrage impossible")


func toggle_pause() -> void:
	if _demo:
		_paused = not _paused
		_sync_playback_ui()
		return
	var next_paused := not _paused
	_paused = next_paused
	_sync_playback_ui()
	_send({"type": "pause" if next_paused else "resume"})


func set_sim_speed(spd: float) -> void:
	_sim_speed = clampf(spd, 0.25, 4.0)
	_sync_playback_ui()
	if not _demo:
		_send({"type": "set_speed", "speed": _sim_speed})


func save_current_session() -> void:
	if _demo:
		_show_toast("💾 Sauvegarde disponible en mode serveur live")
		return
	_send({"type": "save_session"})


func open_sessions_modal() -> void:
	if _sessions_modal == null:
		return
	_sessions_modal.visible = not _sessions_modal.visible
	if _sessions_modal.visible:
		_refresh_sessions_ui()
		if not _demo and _live_or_open():
			_send({"type": "list_sessions"}, true)


func replay_saved_session(session_id: String) -> void:
	if session_id.is_empty():
		return
	if _sessions_modal != null:
		_sessions_modal.visible = false
	set_lobby_visible(false)
	_demo = false
	_paused = false
	_sync_playback_ui()
	_send({"type": "replay_session", "session_id": session_id})
	_show_toast("▶ Lecture de la session %s" % session_id)


func _sync_playback_ui() -> void:
	if _pause_btn != null:
		_pause_btn.text = "▶ Reprendre" if _paused else "⏸ Pause"
		_pause_btn.set_pressed_no_signal(_paused)
	for spd in _speed_btns:
		var b: Button = _speed_btns[spd]
		b.set_pressed_no_signal(absf(float(spd) - _sim_speed) < 0.05)


func _reset_run_state() -> void:
	for k in _actors:
		(_actors[k] as Actor).queue_free()
	_actors.clear()
	_agents.clear()
	_closed_exits.clear()
	_smoke.clear()
	_snap.clear()
	_speech_links.clear()
	for w in _waves:
		var wn: MeshInstance3D = w.get("node")
		if wn != null:
			wn.queue_free()
	_waves.clear()
	_ind.clear()
	_evacuated = 0
	_total_agents = 0
	_tick = 0
	_llm_live_count = 0
	_llm_fallback_count = 0
	_refresh_llm_badge()
	_selected = ""
	_dossier = {}
	_dossier_dirty = true
	_announcement = ""
	_announcement_at = -1000.0
	_ext_spots.clear()
	_ext_assigned.clear()
	_clear_smoke_fx()
	if _overlay_drawn:
		_overlay_mesh.clear_surfaces()
		_overlay_drawn = false
	if _perception != null:
		_perception.visible = false
	if _callout != null:
		_callout.visible = false
	if _click_marker != null:
		_click_marker.visible = false
	_last_click_m = Vector2(-1.0, -1.0)
	release_follow()
	_refresh_exit_options()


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
	var arm := _s(m, "arm", "rules")
	var is_fb := bool(m.get("fallback", false))
	if not is_fb and arm != "rules" and not arm.is_empty():
		_llm_live_count += 1
	elif is_fb and (_policy in ["llm", "hybrid"] or arm != "rules"):
		_llm_fallback_count += 1
	e["last_decision"] = {
		"tick": int(m.get("t_trait", m.get("tick", 0))), "arm": arm,
		"reason": _s(m, "reason"), "action": action, "target": target,
		"fallback": is_fb,
	}
	_agents[aid] = e
	var a: Actor = _actors.get(aid)
	if a != null:
		a.archetype = _s(e, "profile", "visiteur")
		a.intention = action
		_apply_belief(a, e)
		if action == "guide":
			a.emote_until = Time.get_ticks_msec() / 1000.0 + 2.2
		elif action == "search":
			a.hesitate_until = Time.get_ticks_msec() / 1000.0 + 1.1
	_refresh_llm_badge()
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
		_mark_actor_evacuated(a, e)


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
		_launch_demo_world(world_id, level)
		return
	var cmd := {"type": "switch_world", "world": world_id}
	if not level.is_empty():
		cmd["level"] = level
	if not policy.is_empty():
		cmd["policy"] = policy
	_send(cmd)


func _launch_demo_world(world_id: String, level: String = "") -> void:
	_demo = true
	_reset_run_state()
	if not level.is_empty():
		_sim_level = level
	_load_demo_world(world_id)
	if not level.is_empty() and _level_nodes.has(level):
		_sim_level = level
		set_floor_mode(level if _level_order.size() == 1 else "cut")
	_populate_demo()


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
# Découverte locale & Démo hors ligne
# ======================================================================
func _scan_local_worlds() -> void:
	_local_worlds.clear()
	var dir := DirAccess.open("res://assets/world")
	if dir == null:
		return
	var files: Array = []
	for f in dir.get_files():
		if f.ends_with(".json"):
			files.append(f)
	files.sort()
	for f in files:
		var path := "res://assets/world/" + str(f)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var w: Dictionary = parsed
		var wid := _s(w, "id", str(f).get_basename())
		var lv_ids: Array = []
		var exit_ids: Array = []
		var space_count := 0
		var bb := Rect2()
		var first := true
		for lv in w.get("levels", []):
			if typeof(lv) != TYPE_DICTIONARY:
				continue
			var lvd: Dictionary = lv
			lv_ids.append(_s(lvd, "id", "L0"))
			space_count += (lvd.get("spaces", []) as Array).size()
			for ex in lvd.get("exits", []):
				if typeof(ex) == TYPE_DICTIONARY:
					var eid := _s(ex as Dictionary, "id")
					if not eid.is_empty() and not (eid in exit_ids):
						exit_ids.append(eid)
			var ob := _bbox(_pv2(lvd.get("outline", [])))
			if ob.size != Vector2.ZERO:
				bb = ob if first else bb.merge(ob)
				first = false
		_local_worlds[wid] = {
			"id": wid,
			"levels": lv_ids,
			"exits": exit_ids,
			"spaces": space_count,
			"dims": "%d×%d m" % [int(round(bb.size.x)), int(round(bb.size.y))] if not first else "—",
			"data": w,
		}


func _preload_preview_world(wid: String) -> void:
	if _local_worlds.is_empty():
		return
	var target := wid if _local_worlds.has(wid) else str(_local_worlds.keys()[0])
	var entry: Dictionary = _local_worlds[target]
	var w: Dictionary = entry["data"]
	_world_id = target
	build_world(w)


func _load_demo_world(wid: String) -> void:
	if wid.is_empty():
		wid = "mall_aubel"
	var w: Dictionary = {}
	if _local_worlds.has(wid):
		w = _local_worlds[wid]["data"]
	else:
		var path := "res://assets/world/%s.json" % wid
		if not FileAccess.file_exists(path):
			path = "res://assets/world/mall_aubel.json"
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) != TYPE_DICTIONARY:
			push_warning("world_3d : monde de démo introuvable")
			return
		w = parsed
	_world_id = _s(w, "id", wid)
	_status = "démo · %s" % _world_id
	_live = false
	var avail: Array = []
	for k in _local_worlds:
		avail.append({"id": k, "levels": _local_worlds[k]["levels"]})
	_available_worlds = avail
	_caps = ["switch_world"]
	_refresh_world_picker()
	_refresh_lobby()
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
	if _paused and delta > 0.0:
		return
	var dt := delta * _sim_speed
	_demo_t += dt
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
					_mark_actor_evacuated(a0, e)
				continue
			var step := to.normalized() * float(d["speed"]) * dt
			var np := p + step
			if _walkable(_level_dict(_sim_level), np, 0.35):
				p = np
			else:
				p += Vector2(-step.y, step.x)   # contourne un obstacle
			d["pos"] = p
		e["pos"] = [p.x, p.y]
		list.append(e)
		_apply_position(aid, e)
	_tick += 1 if dt > 0.0 and fmod(_demo_t, 0.5) < dt else 0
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
	if _exterior_root != null:
		for c in _exterior_root.get_children():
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
	var wid := _s(world, "world_id", _s(world, "id", _world_id))
	if not wid.is_empty():
		_world_id = wid
	_apply_world_atmosphere(_world_id)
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
		var shell := Node3D.new()
		shell.name = "Shell"
		shell.visible = false
		root.add_child(shell)
		var furn := Node3D.new()
		furn.name = "Furniture"
		root.add_child(furn)
		_level_nodes[lid] = {
			"root": root, "walls": walls, "shell": shell, "furn": furn,
			"floors": [], "rails": [], "labels": [],
			"elev": float(lv.get("elevation", 0.0)),
			"height": float(lv.get("height", 4.0)),
		}
		_level_order.append(lid)
		var ob := _bbox(_pv2(lv.get("outline", [])))
		bb = ob if first else bb.merge(ob)
		first = false
	if not first:
		_bounds = bb
	for lv in levels:
		_build_level(lv)
	_build_world_landmarks(_world_id, levels)
	_build_exterior_plaza(levels)
	_build_vertical(world, levels)
	_build_hazard_markers(world)
	if _sim_level.is_empty() or not _level_nodes.has(_sim_level):
		_sim_level = _s(levels[0], "id", "L0") if not levels.is_empty() else "L0"
	if _floor_mode != "cut" and not _level_nodes.has(_floor_mode):
		_floor_mode = _sim_level
	_apply_floor_mode()
	_frame_overview()
	_apply_camera_now()
	_refresh_exit_options()


func _build_level(lv: Dictionary) -> void:
	var lid := _s(lv, "id")
	var info: Dictionary = _level_nodes[lid]
	var root: Node3D = info["root"]
	var walls: Node3D = info["walls"]
	var shell: Node3D = info["shell"]
	var furn: Node3D = info["furn"]
	var floors: Array = info["floors"]
	var rails: Array = info["rails"]
	var labels: Array = info["labels"]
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
	var slab_mat := _material("slab")
	for piece in _floor_pieces(outline, holes):
		var slab := _prism(piece, 0.26, slab_mat, -0.28, false)
		root.add_child(slab)
		floors.append({"mesh": slab, "mat": slab_mat})
	# sols par espace, différenciés selon le monde + `kind` + `id`
	for sp in spaces:
		var sid := _s(sp, "id")
		var kind := _s(sp, "kind", "hall")
		var fm := _floor_material_for_space(sid, kind)
		for piece in _floor_pieces(_pv2(sp.get("polygon", [])), holes):
			var mi := _flat_mesh(piece, 0.0, fm)
			root.add_child(mi)
			floors.append({"mesh": mi, "mat": fm})
		var sc := _bbox(_pv2(sp.get("polygon", []))).get_center()
		var lab := _floor_label(sid.trim_prefix("S_").replace("_", " "), Vector3(sc.x, 0.05, sc.y))
		root.add_child(lab)
		labels.append(lab)
	# murs extérieurs, coupés aux issues
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		_wall_with_gaps(walls, a, b, exits, h)
	# coquille extérieure multi-étages visible en mode Cut pour Immeuble Aubel
	if _world_theme == "immeuble_aubel" and float(lv.get("elevation", 0.0)) > 0.1:
		_build_upper_shell(shell, outline, exits, h)
	# linteaux et encadrements de portes intérieures (portails)
	if _world_theme == "immeuble_aubel":
		for pt in lv.get("portals", []):
			if typeof(pt) == TYPE_DICTIONARY:
				_build_door_portal(walls, pt as Dictionary, h)
	# garde-corps vitré + main courante acier autour des trous (atrium)
	for hp in holes:
		for i in range(hp.size()):
			var a2: Vector2 = hp[i]
			var b2: Vector2 = hp[(i + 1) % hp.size()]
			var rail := _box_between(a2, b2, 1.05, 0.07, _material("glass"), 0.0)
			root.add_child(rail)
			rails.append(rail)
			var cap := _box_between(a2, b2, 0.06, 0.11, _material("mullion"), 1.05)
			root.add_child(cap)
			rails.append(cap)
	# colonnes architecturales le long des galeries et atriums
	_build_columns(walls, outline, holes, spaces, h)
	# obstacles / vitrines architecturales / cloisons / landmarks spécifiques au monde
	var ob_idx := 0
	for ob in obstacles:
		var poly := _pv2(ob.get("polygon", []))
		if poly.size() < 3:
			continue
		var oid := _s(ob, "id", "O_%d" % ob_idx)
		var oh := float(ob.get("height", 3.0))
		var okind := _s(ob, "kind", "boutique").to_lower()
		if _world_theme == "station_aubel" and (oid.contains("PORTIQUE") or okind in ["turnstile", "portique", "island", "barrier"]):
			_build_turnstile_island(walls, poly, oh)
		elif _world_theme == "conference_aubel" and oid.contains("SCENE"):
			_build_conference_stage(walls, poly, oh)
		elif _world_theme == "conference_aubel" and oid.contains("GRADINS"):
			_build_auditorium_gradins(walls, poly, oh)
		elif _world_theme == "immeuble_aubel" and okind in ["desk", "bureau", "table"]:
			_build_office_desk(walls, poly, oh)
		elif _world_theme == "immeuble_aubel" and okind in ["shelf", "armoire", "storage"]:
			_build_office_shelf(walls, poly, oh)
		elif okind in ["boutique", "shop", "vitrine", "kiosk", "kiosque", "food", "cafe", "booth"] and oh >= 1.8:
			_build_glazed_storefront(walls, poly, oh, okind, oid, ob_idx)
		elif okind in ["turnstile", "portique", "island", "barrier"]:
			_build_turnstile_island(walls, poly, oh)
		elif okind in ["socle", "plinth", "display", "sculpture"]:
			_build_display_plinth(walls, poly, oh, _world_theme == "museum_aubel")
		else:
			var m: StandardMaterial3D
			if _world_theme == "museum_aubel" and okind in ["partition", "wall", "mur"]:
				m = _material("museum_charcoal")
			elif _world_theme == "immeuble_aubel" and okind in ["partition", "wall", "mur"]:
				m = _material("drywall")
			elif okind in ["partition", "wall", "mur"]:
				m = _material("plaster")
			elif okind in ["stage", "seating", "desk", "banc", "auditorium"]:
				m = _material("wood")
			else:
				m = _material("concrete")
			walls.add_child(_prism(poly, oh, m, 0.0, true))
			var cap_m := _material("door_frame") if (_world_theme == "immeuble_aubel" and okind in ["partition", "wall", "mur"]) else _material("mullion")
			walls.add_child(_prism(poly, 0.07, cap_m, oh, false))
			if _world_theme == "museum_aubel" and okind in ["partition", "wall", "mur"] and oh >= 2.0:
				_mount_framed_artworks(walls, poly, oh, ob_idx)
		ob_idx += 1
	# issues : portiques lumineux + signalétique Kenney + badges
	for ex in exits:
		_build_exit(root, ex, lid, centroid, h)
	_furnish(furn, lv, spaces, obstacles, exits, holes)


func _build_glazed_storefront(parent: Node3D, poly: PackedVector2Array, oh: float, okind: String, oid: String = "", ob_idx: int = 0) -> void:
	var plinth_h := minf(0.55, oh * 0.25)
	var fascia_h := minf(0.36, oh * 0.14)
	var glass_h := maxf(oh - plinth_h - fascia_h, 0.4)
	var plinth_mat := _material("wood") if okind in ["food", "cafe", "kiosk", "kiosque"] else _material("plinth_dark")
	# 1) socle plein
	parent.add_child(_prism(poly, plinth_h, plinth_mat, 0.0, true))
	# 2) vitrage architectural translucide
	parent.add_child(_prism(poly, glass_h, _material("storefront_glass"), plinth_h, false))
	# 3) bandeau supérieur — couleurs boutiques vibrantes dans Mall Aubel !
	var fascia_mat := _material("mullion")
	var sign_col := Color("#0d9488")
	if _world_theme == "mall_aubel":
		var palette := [Color("#0d9488"), Color("#c2410c"), Color("#4338ca"), Color("#b45309")]
		sign_col = palette[ob_idx % palette.size()]
		var fm := StandardMaterial3D.new()
		fm.albedo_color = sign_col
		fm.roughness = 0.35
		fm.metallic = 0.15
		fascia_mat = fm
	elif _world_theme == "station_aubel":
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color("#1d4ed8")
		sm.roughness = 0.35
		fascia_mat = sm
	elif _world_theme == "museum_aubel":
		fascia_mat = _material("museum_charcoal")
	parent.add_child(_prism(poly, fascia_h, fascia_mat, plinth_h + glass_h, true))
	# 4) meneaux structurels + traverse horizontale
	var mullion_mat := _material("mullion")
	var post_mesh := _box(Vector3(0.09, glass_h, 0.09))
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var l := a.distance_to(b)
		if l < 0.15:
			continue
		var steps := maxi(1, int(round(l / 2.6)))
		for s in range(steps):
			var p := a.lerp(b, float(s) / float(steps))
			var post := MeshInstance3D.new()
			post.mesh = post_mesh
			post.material_override = mullion_mat
			post.position = Vector3(p.x, plinth_h + glass_h * 0.5, p.y)
			parent.add_child(post)
		var transom := _box_between(a, b, 0.06, 0.09, mullion_mat, plinth_h + glass_h * 0.68)
		parent.add_child(transom)
	# 5) lueur intérieure + enseigne lumineuse dans Mall Aubel
	var bb := _bbox(poly)
	if bb.size.x > 1.2 and bb.size.y > 1.2:
		var c := bb.get_center()
		var core := MeshInstance3D.new()
		core.mesh = _box(Vector3(maxf(bb.size.x - 0.9, 0.4), maxf(glass_h * 0.72, 0.3), maxf(bb.size.y - 0.9, 0.4)))
		core.material_override = _material("interior_glow")
		core.position = Vector3(c.x, plinth_h + glass_h * 0.45, c.y)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(core)
		if _world_theme == "mall_aubel":
			var glow_strip := _emissive(sign_col.lightened(0.35), 1.35)
			var bar := MeshInstance3D.new()
			bar.mesh = _box(Vector3(maxf(bb.size.x - 0.4, 0.8), 0.10, maxf(bb.size.y - 0.4, 0.8)))
			bar.material_override = glow_strip
			bar.position = Vector3(c.x, plinth_h + glass_h + fascia_h + 0.05, c.y)
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(bar)
			var names := ["MODE", "LIBRAIRIE", "CAFÉ AUBEL", "OPTIC", "DESIGN", "TECH"]
			var tag := Label3D.new()
			tag.text = names[ob_idx % names.size()] if oid.contains("BOUTIQUE") else oid.trim_prefix("O_").replace("_", " ")
			tag.font_size = 44
			tag.pixel_size = 0.0085
			tag.modulate = Color("#ffffff")
			tag.outline_size = 10
			tag.outline_modulate = sign_col.darkened(0.5)
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.position = Vector3(c.x, oh + 0.35, c.y)
			parent.add_child(tag)
		elif _world_theme == "museum_aubel" and okind == "vitrine":
			var spot := OmniLight3D.new()
			spot.light_color = Color(1.0, 0.90, 0.70)
			spot.light_energy = 1.4
			spot.omni_range = 6.5
			spot.position = Vector3(c.x, oh + 0.7, c.y)
			parent.add_child(spot)


func _build_turnstile_island(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var h := clampf(oh, 0.95, 1.35)
	var bb := _bbox(poly)
	var c := bb.get_center()
	# Socle métallique brossé + barrières vitrées + voyants LED verts/ambre
	parent.add_child(_prism(poly, h * 0.72, _material("steel"), 0.0, true))
	parent.add_child(_prism(poly, h * 0.22, _material("storefront_glass"), h * 0.72, false))
	var led_green := _emissive(Color("#22c55e"), 2.0)
	var led_amber := _emissive(Color("#f59e0b"), 2.0)
	var long_x := bb.size.x >= bb.size.y
	var count := maxi(2, int(round((bb.size.x if long_x else bb.size.y) / 1.1)))
	for i in range(count):
		var frac := (float(i) + 0.5) / float(count) - 0.5
		var pos := Vector3(c.x + (frac * bb.size.x * 0.8 if long_x else 0.0), h + 0.06, c.y + (0.0 if long_x else frac * bb.size.y * 0.8))
		var post := _part(parent, _box(Vector3(0.18, 0.14, 0.18)), _material("mullion"), pos)
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var led := _part(parent, _box(Vector3(0.14, 0.07, 0.14)), led_green if i % 2 == 0 else led_amber, pos + Vector3(0, 0.09, 0))
		led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_display_plinth(parent: Node3D, poly: PackedVector2Array, oh: float, with_accent: bool = false) -> void:
	var h := clampf(oh, 0.6, 2.2)
	parent.add_child(_prism(poly, 0.14, _material("mullion"), 0.0, true))
	parent.add_child(_prism(poly, maxf(h - 0.14, 0.4), _material("white"), 0.14, true))
	if with_accent:
		var bb := _bbox(poly)
		var c := bb.get_center()
		# Sculpture abstraite en bronze doré + éclairage focalisé musée
		var brass := StandardMaterial3D.new()
		brass.albedo_color = Color("#c89b3c")
		brass.metallic = 0.82
		brass.roughness = 0.24
		var sc := CylinderMesh.new()
		sc.top_radius = 0.24
		sc.bottom_radius = 0.42
		sc.height = 0.95
		sc.radial_segments = 16
		_part(parent, sc, brass, Vector3(c.x, h + 0.48, c.y))
		var glass_case := _part(parent, _box(Vector3(minf(bb.size.x * 0.65, 2.4), 1.25, minf(bb.size.y * 0.65, 2.4))), _material("storefront_glass"), Vector3(c.x, h + 0.63, c.y))
		glass_case.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var spot := OmniLight3D.new()
		spot.light_color = Color(1.0, 0.88, 0.66)
		spot.light_energy = 1.65
		spot.omni_range = 7.5
		spot.position = Vector3(c.x, h + 2.2, c.y)
		parent.add_child(spot)


func _mount_framed_artworks(parent: Node3D, poly: PackedVector2Array, oh: float, seed_idx: int) -> void:
	var art_cols := [Color("#1d4ed8"), Color("#b45309"), Color("#991b1b"), Color("#047857"), Color("#4338ca")]
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color("#d4a44c")
	frame_mat.metallic = 0.65
	frame_mat.roughness = 0.32
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var l := a.distance_to(b)
		if l < 2.2:
			continue
		var mid := (a + b) * 0.5
		var dir := (b - a).normalized()
		var nrm := Vector2(dir.y, -dir.x)
		if Geometry2D.is_point_in_polygon(mid + nrm * 0.25, poly):
			nrm = -nrm
		var art_w := minf(l * 0.55, 2.2)
		var art_h := minf(oh * 0.48, 1.35)
		var y_mid := minf(1.55, oh * 0.58)
		var pos := Vector3(mid.x + nrm.x * 0.08, y_mid, mid.y + nrm.y * 0.08)
		var rot_y := atan2(-dir.y, dir.x)
		var frame := _part(parent, _box(Vector3(art_w + 0.14, art_h + 0.14, 0.06)), frame_mat, pos)
		frame.rotation.y = rot_y
		var canvas_mat := StandardMaterial3D.new()
		canvas_mat.albedo_color = art_cols[(seed_idx + i) % art_cols.size()]
		canvas_mat.roughness = 0.65
		var canvas := _part(parent, _box(Vector3(art_w, art_h, 0.08)), canvas_mat, pos)
		canvas.rotation.y = rot_y


func _build_auditorium_gradins(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := _bbox(poly)
	var tiers := 3
	var tier_w := bb.size.x / float(tiers)
	var seat_mat := StandardMaterial3D.new()
	seat_mat.albedo_color = Color("#4f46e5")
	seat_mat.roughness = 0.72
	var riser_mat := _material("auditorium_riser")
	# Gradins étagés face à la scène (+X) : rangée arrière plus haute côté ouest (-X)
	for t in range(tiers):
		var frac := float(tiers - 1 - t) / float(tiers)
		var step_h := clampf(oh * (0.45 + 0.55 * frac), 0.28, 1.25)
		var cx := bb.position.x + (float(t) + 0.5) * tier_w
		var riser := _part(parent, _box(Vector3(tier_w - 0.08, step_h, bb.size.y)), riser_mat, Vector3(cx, step_h * 0.5, bb.get_center().y))
		riser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# Rangée de fauteuils d'auditorium sur chaque gradin
		var n_seats := maxi(3, int(floor(bb.size.y / 0.85)))
		for s in range(n_seats):
			var sz := bb.position.y + (float(s) + 0.5) * (bb.size.y / float(n_seats))
			_part(parent, _box(Vector3(0.46, 0.14, 0.56)), seat_mat, Vector3(cx + 0.08, step_h + 0.22, sz))
			_part(parent, _box(Vector3(0.12, 0.52, 0.56)), seat_mat, Vector3(cx - 0.14, step_h + 0.44, sz))


func _build_conference_stage(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := _bbox(poly)
	var c := bb.get_center()
	var sh := clampf(oh, 0.8, 1.3)
	# Plateau de scène bois sombre + liseré LED frontal
	parent.add_child(_prism(poly, sh, _material("stage_wood"), 0.0, true))
	var edge_led := _emissive(Color("#6366f1"), 1.6)
	_part(parent, _box(Vector3(0.08, 0.10, bb.size.y)), edge_led, Vector3(bb.position.x + 0.04, sh - 0.08, c.y))
	# Pupitre conférencier
	_part(parent, _box(Vector3(0.65, 1.15, 0.9)), _material("mullion"), Vector3(bb.position.x + 1.0, sh + 0.58, c.y))
	# Grand écran de projection lumineux « MARÉE · CONFÉRENCE »
	var screen_w := maxf(bb.size.y * 0.84, 5.5)
	var screen_h := 3.1
	var sx := bb.end.x - 0.35
	var sy := sh + screen_h * 0.5 + 0.45
	_part(parent, _box(Vector3(0.18, screen_h + 0.28, screen_w + 0.28)), _material("mullion"), Vector3(sx + 0.05, sy, c.y))
	var screen_mat := _emissive(Color("#1e3a8a"), 1.15)
	screen_mat.albedo_color = Color("#1e40af")
	var scr := _part(parent, _box(Vector3(0.08, screen_h, screen_w)), screen_mat, Vector3(sx - 0.05, sy, c.y))
	scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var title := Label3D.new()
	title.text = "MARÉE · CONFÉRENCE"
	title.font_size = 76
	title.pixel_size = 0.011
	title.modulate = Color("#e0e7ff")
	title.outline_size = 14
	title.outline_modulate = Color("#0f172a")
	title.position = Vector3(sx - 0.14, sy + 0.25, c.y)
	title.rotation_degrees = Vector3(0, -90, 0)
	parent.add_child(title)
	var sub := Label3D.new()
	sub.text = "AUDITORIUM AUBEL · SESSION PRINCIPALE"
	sub.font_size = 38
	sub.pixel_size = 0.009
	sub.modulate = Color("#93c5fd")
	sub.position = Vector3(sx - 0.14, sy - 0.55, c.y)
	sub.rotation_degrees = Vector3(0, -90, 0)
	parent.add_child(sub)
	# Projecteurs chauds de scène
	for dz in [-bb.size.y * 0.28, bb.size.y * 0.28]:
		var spot := OmniLight3D.new()
		spot.light_color = Color(1.0, 0.90, 0.72)
		spot.light_energy = 2.1
		spot.omni_range = 12.0
		spot.position = Vector3(c.x - 1.2, sh + 3.4, c.y + dz)
		parent.add_child(spot)


func _build_office_desk(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := _bbox(poly)
	if bb.size == Vector2.ZERO:
		return
	var c := bb.get_center()
	var w := maxf(bb.size.x, 0.8)
	var d := maxf(bb.size.y, 0.6)
	var top_h := clampf(oh, 0.72, 1.2)
	# plateau bois chêne + piètement acier
	var top := _part(parent, _box(Vector3(w, 0.06, d)), _material("desk_top"), Vector3(c.x, top_h - 0.03, c.y))
	top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var frame_mat := _material("mullion")
	for sx in [-w * 0.44, w * 0.44]:
		for sz in [-d * 0.40, d * 0.40]:
			_part(parent, _box(Vector3(0.06, top_h - 0.06, 0.06)), frame_mat, Vector3(c.x + sx, (top_h - 0.06) * 0.5, c.y + sz))
	# écrans / dossiers discrets sur les bureaux
	var n_screens := clampi(int(w / 1.8), 1, 3)
	for i in range(n_screens):
		var ox := ((float(i) + 0.5) / float(n_screens) - 0.5) * (w * 0.72)
		_part(parent, _box(Vector3(0.52, 0.30, 0.04)), frame_mat, Vector3(c.x + ox, top_h + 0.20, c.y))
		_part(parent, _box(Vector3(0.10, 0.12, 0.08)), frame_mat, Vector3(c.x + ox, top_h + 0.06, c.y))


func _build_office_shelf(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := _bbox(poly)
	if bb.size == Vector2.ZERO:
		return
	var c := bb.get_center()
	var w := maxf(bb.size.x, 0.6)
	var d := maxf(bb.size.y, 0.5)
	var sh := maxf(oh, 1.8)
	var frame_mat := _material("mullion")
	var wood_mat := _material("desk_top")
	# caisson vertical + étagères + classeurs colorés
	_part(parent, _box(Vector3(w, sh, 0.08)), frame_mat, Vector3(c.x, sh * 0.5, c.y - d * 0.45))
	for sx in [-w * 0.48, w * 0.48]:
		_part(parent, _box(Vector3(0.06, sh, d)), frame_mat, Vector3(c.x + sx, sh * 0.5, c.y))
	for lv_y in [0.15, 0.65, 1.15, 1.65, sh - 0.04]:
		if lv_y <= sh:
			_part(parent, _box(Vector3(w - 0.08, 0.05, d - 0.04)), wood_mat, Vector3(c.x, lv_y, c.y))


func _build_door_portal(parent: Node3D, pt: Dictionary, h: float) -> void:
	var seg: Array = pt.get("segment", [])
	if seg.size() < 2:
		return
	var p := Vector2(float(seg[0][0]), float(seg[0][1]))
	var q := Vector2(float(seg[1][0]), float(seg[1][1]))
	if p.distance_to(q) < 0.4:
		return
	var door_h := minf(2.25, h - 0.35)
	var frame_mat := _material("door_frame")
	var wall_mat := _material("drywall")
	# montants de porte
	for j in [p, q]:
		var jamb := MeshInstance3D.new()
		jamb.mesh = _box(Vector3(0.11, door_h, WALL_T + 0.06))
		jamb.material_override = frame_mat
		jamb.position = Vector3(j.x, door_h * 0.5, j.y)
		jamb.rotation.y = atan2(-(q.y - p.y), q.x - p.x)
		parent.add_child(jamb)
	# traverse supérieure + imposte cloison jusqu'au plafond
	parent.add_child(_box_between(p, q, 0.10, WALL_T + 0.06, frame_mat, door_h - 0.04))
	if h > door_h + 0.06:
		parent.add_child(_box_between(p, q, h - door_h - 0.06, WALL_T, wall_mat, door_h + 0.06))
	# seuil discret au sol
	parent.add_child(_box_between(p, q, 0.02, WALL_T + 0.04, frame_mat, 0.0))


func _build_upper_shell(parent: Node3D, outline: PackedVector2Array, exits: Array, h: float) -> void:
	var shell_mat := _material("terracotta_shell")
	var glass_mat := _material("facade_glass")
	var trim_mat := _material("mullion")
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var l := a.distance_to(b)
		if l < 0.05:
			continue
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
		for g in gaps:
			var g0 := float(g[0])
			var g1 := float(g[1])
			if g0 - cur > 0.1:
				_add_shell_bay(parent, a + dir * cur, a + dir * g0, h, shell_mat, glass_mat, trim_mat)
			cur = maxf(cur, g1)
		if l - cur > 0.1:
			_add_shell_bay(parent, a + dir * cur, b, h, shell_mat, glass_mat, trim_mat)


func _add_shell_bay(parent: Node3D, p0: Vector2, p1: Vector2, h: float, shell_mat: Material, glass_mat: Material, trim_mat: Material) -> void:
	var sp := _box_between(p0, p1, 0.90, 0.22, shell_mat, 0.0)
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sp)
	var win := _box_between(p0, p1, maxf(h - 1.7, 0.6), 0.10, glass_mat, 0.90)
	win.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(win)
	var top := _box_between(p0, p1, 0.80, 0.22, shell_mat, maxf(h - 0.80, 0.95))
	top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(top)
	var cornice := _box_between(p0, p1, 0.12, 0.28, trim_mat, maxf(h - 0.12, 0.95))
	cornice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(cornice)


func _build_world_landmarks(world_id: String, levels: Array) -> void:
	if levels.is_empty():
		return
	var lm := Node3D.new()
	lm.name = "WorldLandmarks"
	_world_root.add_child(lm)
	var lv0: Dictionary = levels[0]
	var spaces: Array = lv0.get("spaces", [])
	var c := _bounds.get_center()
	match world_id:
		"immeuble_aubel":
			# Marquise vitrée d'entrée principale rue + enseigne Immeuble Aubel sur sortie A
			for ex in lv0.get("exits", []):
				if _s(ex, "id") == "A":
					var seg: Array = ex.get("segment", [])
					if seg.size() >= 2:
						var ep := Vector2(float(seg[0][0]), float(seg[0][1]))
						var eq := Vector2(float(seg[1][0]), float(seg[1][1]))
						var mid := (ep + eq) * 0.5
						var aw := maxf(ep.distance_to(eq) + 1.2, 4.4)
						var canopy := _part(lm, _box(Vector3(aw, 0.10, 2.0)), _material("facade_glass"), Vector3(mid.x, 3.05, mid.y - 1.0))
						canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						var fascia := _part(lm, _box(Vector3(aw + 0.16, 0.24, 0.14)), _material("mullion"), Vector3(mid.x, 3.12, mid.y - 2.0))
						fascia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						var sign_lbl := Label3D.new()
						sign_lbl.text = "IMMEUBLE AUBEL · BUREAUX & LOGEMENTS"
						sign_lbl.font_size = 40
						sign_lbl.pixel_size = 0.0075
						sign_lbl.modulate = Color("#fed7aa")
						sign_lbl.outline_size = 8
						sign_lbl.outline_modulate = Color("#1c1917")
						sign_lbl.position = Vector3(mid.x, 3.12, mid.y - 2.10)
						sign_lbl.rotation_degrees = Vector3(0, 180, 0)
						lm.add_child(sign_lbl)
			# Signalétique incendie verte suspendue aux intersections du couloir et du palier
			var sign_tex := _load_tex(EXIT_SIGN_TEX)
			var sign_spots := [Vector3(8.0, 2.65, 12.0), Vector3(18.0, 2.65, 12.0), Vector3(29.0, 2.65, 12.0)]
			if levels.size() > 1:
				var e1 := float((levels[1] as Dictionary).get("elevation", 3.4))
				sign_spots.append(Vector3(18.5, e1 + 2.65, 16.0))
			var exit_glow := _emissive(Color("#22c55e"), 1.35)
			for sp_pos in sign_spots:
				var box := _part(lm, _box(Vector3(0.92, 0.36, 0.12)), _material("mullion"), sp_pos)
				box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var led := _part(lm, _box(Vector3(0.86, 0.06, 0.14)), exit_glow, sp_pos + Vector3(0, -0.17, 0))
				led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if sign_tex != null:
					for side in [-1.0, 1.0]:
						var ic := MeshInstance3D.new()
						var qm := QuadMesh.new()
						qm.size = Vector2(0.28, 0.28)
						ic.mesh = qm
						var im := StandardMaterial3D.new()
						im.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						im.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						im.albedo_texture = sign_tex
						im.albedo_color = Color("#dcfce7")
						ic.material_override = im
						ic.position = Vector3(-0.22 * side, 0.0, 0.07 * side)
						if side < 0.0:
							ic.rotation.y = PI
						ic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						box.add_child(ic)
		"mall_aubel":
			# Verrière / puits de lumière ensoleillé au-dessus de l'atrium central
			var sky_c := Vector3(25.0, 0.02, 16.0)
			if not _bounds.has_point(Vector2(sky_c.x, sky_c.z)):
				sky_c = Vector3(c.x, 0.02, c.y)
			var sun_glow := _emissive(Color("#fef3c7"), 0.75)
			sun_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			sun_glow.albedo_color = Color(1.0, 0.96, 0.82, 0.24)
			var patch := _part(lm, _box(Vector3(10.0, 0.02, 8.0)), sun_glow, sky_c)
			patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var atrium_light := OmniLight3D.new()
			atrium_light.light_color = Color(1.0, 0.96, 0.86)
			atrium_light.light_energy = 1.4
			atrium_light.omni_range = 18.0
			atrium_light.position = Vector3(sky_c.x, 6.2, sky_c.z)
			lm.add_child(atrium_light)
		"museum_aubel":
			# Médaillon & anneau laiton incrusté au sol dans la rotonde + tableaux sur murs
			for sp in spaces:
				var sid := _s(sp, "id")
				var poly := _pv2(sp.get("polygon", []))
				if poly.size() < 3:
					continue
				var sbb := _bbox(poly)
				var sc := sbb.get_center()
				if sid.contains("ROTONDE") or _s(sp, "kind") == "rotonde":
					var gold_mat := StandardMaterial3D.new()
					gold_mat.albedo_color = Color("#d4a44c")
					gold_mat.metallic = 0.78
					gold_mat.roughness = 0.28
					var ring := TorusMesh.new()
					ring.inner_radius = 3.8
					ring.outer_radius = 4.15
					ring.rings = 48
					var rmi := _part(lm, ring, gold_mat, Vector3(sc.x, 0.025, sc.y))
					rmi.scale = Vector3(1.0, 0.08, 1.0)
					rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var inner_ring := TorusMesh.new()
					inner_ring.inner_radius = 1.65
					inner_ring.outer_radius = 1.85
					inner_ring.rings = 36
					var irmi := _part(lm, inner_ring, gold_mat, Vector3(sc.x, 0.028, sc.y))
					irmi.scale = Vector3(1.0, 0.08, 1.0)
					irmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var med := CylinderMesh.new()
					med.top_radius = 1.65
					med.bottom_radius = 1.65
					med.height = 0.02
					med.radial_segments = 36
					var mmi := _part(lm, med, _material("museum_basalt"), Vector3(sc.x, 0.015, sc.y))
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"station_aubel":
			# Bandes jaunes de sécurité (#eab308) + bandes podotactiles sombres le long des quais Nord & Sud
			var yellow_mat := _emissive(Color("#eab308"), 0.35)
			yellow_mat.roughness = 0.55
			var tactile_mat := _material("dark")
			for sp in spaces:
				var sid := _s(sp, "id")
				if not sid.contains("QUAI"):
					continue
				var sbb := _bbox(_pv2(sp.get("polygon", [])))
				if sbb.size == Vector2.ZERO:
					continue
				var sx := sbb.get_center().x
				var sw := maxf(sbb.size.x - 0.6, 2.0)
				# Bordure centrale (entre quai Sud et quai Nord) + bordure extérieure
				var edge_y := sbb.end.y - 0.55 if sid.contains("SUD") else sbb.position.y + 0.55
				var outer_y := sbb.position.y + 0.55 if sid.contains("SUD") else sbb.end.y - 0.55
				for ey in [edge_y, outer_y]:
					var ystrip := _part(lm, _box(Vector3(sw, 0.025, 0.48)), yellow_mat, Vector3(sx, 0.015, ey))
					ystrip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var tstrip := _part(lm, _box(Vector3(sw, 0.022, 0.28)), tactile_mat, Vector3(sx, 0.013, ey + (0.42 if ey == outer_y and sid.contains("SUD") else -0.42 if ey == edge_y and sid.contains("SUD") else 0.42 if ey == edge_y else -0.42)))
					tstrip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Panneau lumineux suspendu Métro « M1 · LIGNE AUBEL · QUAI NORD / SUD »
			var board_pos := Vector3(26.0, 3.85, 13.0)
			if not _bounds.has_point(Vector2(board_pos.x, board_pos.z)):
				board_pos = Vector3(c.x, 3.85, c.y)
			var housing := _part(lm, _box(Vector3(0.45, 0.92, 9.2)), _material("mullion"), board_pos)
			housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var blue_band := _emissive(Color("#1d4ed8"), 1.2)
			var bbar := _part(lm, _box(Vector3(0.49, 0.22, 9.0)), blue_band, board_pos + Vector3(0, 0.34, 0))
			bbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var m1_badge := _emissive(Color("#eab308"), 1.3)
			var b1 := _part(lm, _box(Vector3(0.51, 0.46, 0.95)), m1_badge, board_pos + Vector3(0, -0.05, -3.7))
			b1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for side in [-1.0, 1.0]:
				var sl := Label3D.new()
				sl.text = "M1 · LIGNE AUBEL · QUAI NORD / SUD"
				sl.font_size = 54
				sl.pixel_size = 0.0085
				sl.modulate = Color("#f8fafc")
				sl.outline_size = 10
				sl.outline_modulate = Color("#0f172a")
				sl.position = board_pos + Vector3(0.26 * side, -0.05, 0.25)
				sl.rotation_degrees = Vector3(0, 90 if side > 0 else -90, 0)
				lm.add_child(sl)
		"conference_aubel":
			# Arche vitrée d'entrée entre Foyer et Auditorium
			var arch_x := 16.0
			if _bounds.has_point(Vector2(arch_x, 11.0)):
				var glow := _emissive(Color("#6366f1"), 1.1)
				var header := _part(lm, _box(Vector3(0.24, 0.32, 6.2)), _material("mullion"), Vector3(arch_x, 3.3, 11.0))
				header.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var strip := _part(lm, _box(Vector3(0.28, 0.09, 6.0)), glow, Vector3(arch_x, 3.12, 11.0))
				strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_columns(parent: Node3D, outline: PackedVector2Array, holes: Array, _spaces: Array, h: float) -> void:
	var col_mesh := CylinderMesh.new()
	col_mesh.top_radius = 0.20
	col_mesh.bottom_radius = 0.20
	col_mesh.height = h
	col_mesh.radial_segments = 12
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.26
	base_mesh.bottom_radius = 0.28
	base_mesh.height = 0.22
	base_mesh.radial_segments = 12
	var col_mat := _material("plaster")
	var collar_mat := _material("mullion")
	var placed: Array = []
	# colonnes aux coins des atriums
	for hp in holes:
		for pt in hp:
			var p2: Vector2 = pt
			var dup := false
			for q in placed:
				if (q as Vector2).distance_to(p2) < 1.5:
					dup = true
					break
			if dup:
				continue
			placed.append(p2)
			_part(parent, col_mesh, col_mat, Vector3(p2.x, h * 0.5, p2.y))
			_part(parent, base_mesh, collar_mat, Vector3(p2.x, 0.11, p2.y))
	# pilastres discrets sur les longs murs périphériques (tous les ~12 m)
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var l := a.distance_to(b)
		if l < 14.0:
			continue
		var steps := int(l / 12.0)
		for s in range(1, steps):
			var p2 := a.lerp(b, float(s) / float(steps))
			_part(parent, base_mesh, collar_mat, Vector3(p2.x, 0.11, p2.y))


# --- parvis urbain extérieur 300×300 m ---------------------------------
func _build_exterior_plaza(levels: Array) -> void:
	if _exterior_root == null:
		return
	var c := _bounds.get_center()
	var cx := c.x
	var cz := c.y
	# 1) grand sol urbain 300×300 m en asphalte ardoise mat (sans reflet ni bleu pâle)
	var ground := MeshInstance3D.new()
	ground.name = "UrbanPlazaGround"
	var pm := PlaneMesh.new()
	pm.size = Vector2(300.0, 300.0)
	ground.mesh = pm
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.20, 0.23, 0.28)
	ground_mat.roughness = 0.95
	ground_mat.metallic = 0.0
	ground.material_override = ground_mat
	ground.position = Vector3(cx, -0.08, cz)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exterior_root.add_child(ground)

	# 2) trottoir / parvis béton gris moyen autour du bâtiment (+6 m)
	var apron := _bounds.grow(6.0)
	var sidewalk := MeshInstance3D.new()
	sidewalk.name = "SidewalkApron"
	sidewalk.mesh = _box(Vector3(apron.size.x, 0.06, apron.size.y))
	sidewalk.material_override = _pbr("concrete_floor_01", 6.0, false, Color(0.52, 0.55, 0.59))
	sidewalk.position = Vector3(cx, -0.05, cz)
	sidewalk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exterior_root.add_child(sidewalk)

	# bordure de trottoir sobre
	var curb_mat := StandardMaterial3D.new()
	curb_mat.albedo_color = Color(0.42, 0.45, 0.49)
	curb_mat.roughness = 0.88
	var curb_h := 0.10
	var p0 := apron.position
	var p1 := Vector2(apron.end.x, apron.position.y)
	var p2 := apron.end
	var p3 := Vector2(apron.position.x, apron.end.y)
	for edge in [[p0, p1], [p1, p2], [p2, p3], [p3, p0]]:
		var curb := _box_between(edge[0], edge[1], curb_h, 0.22, curb_mat, -0.08)
		curb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_exterior_root.add_child(curb)

	# 3) voirie / avenue périphérique sombre au-delà du trottoir
	var road_mat := _material("asphalt")
	var road_w := 9.0
	var road_offsets := [
		[Vector2(cx, apron.position.y - road_w * 0.5), Vector2(apron.size.x + road_w * 2.0, road_w)],
		[Vector2(cx, apron.end.y + road_w * 0.5), Vector2(apron.size.x + road_w * 2.0, road_w)],
		[Vector2(apron.position.x - road_w * 0.5, cz), Vector2(road_w, apron.size.y)],
		[Vector2(apron.end.x + road_w * 0.5, cz), Vector2(road_w, apron.size.y)],
	]
	for ro in road_offsets:
		var rmi := MeshInstance3D.new()
		rmi.mesh = _box(Vector3((ro[1] as Vector2).x, 0.02, (ro[1] as Vector2).y))
		rmi.material_override = road_mat
		rmi.position = Vector3((ro[0] as Vector2).x, -0.075, (ro[0] as Vector2).y)
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_exterior_root.add_child(rmi)

	# 4) passages piétons et parvis de sortie devant chaque issue L0
	var exit_corridors: Array = []
	var stripe_mat := _material("crosswalk_white")
	if not levels.is_empty():
		var lv0: Dictionary = levels[0]
		var centroid := _bounds.get_center()
		for ex in lv0.get("exits", []):
			var seg: Array = (ex as Dictionary).get("segment", [])
			if seg.size() < 2:
				continue
			var ep := Vector2(float(seg[0][0]), float(seg[0][1]))
			var eq := Vector2(float(seg[1][0]), float(seg[1][1]))
			var mid := (ep + eq) * 0.5
			var along := (eq - ep).normalized()
			var nrm := Vector2(-along.y, along.x)
			if (mid + nrm - centroid).length() < (mid - nrm - centroid).length():
				nrm = -nrm
			var ew := maxf(ep.distance_to(eq), 2.0)
			exit_corridors.append({"mid": mid, "nrm": nrm, "w": ew + 4.0})
			# tapis d'accueil clair sur le trottoir
			var pad := MeshInstance3D.new()
			pad.mesh = _box(Vector3(ew + 1.4, 0.025, 5.8))
			pad.material_override = _material("plaza_accent")
			var pad_c := mid + nrm * 3.0
			pad.position = Vector3(pad_c.x, -0.015, pad_c.y)
			pad.rotation.y = atan2(-along.y, along.x)
			pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_exterior_root.add_child(pad)
			# bandes blanches de passage piéton sur la chaussée
			var stripes := clampi(int(round(ew / 0.9)), 3, 7)
			for s in range(stripes):
				var off_a := ((float(s) + 0.5) / float(stripes) - 0.5) * (ew + 0.8)
				var sp := mid + nrm * 9.8 + along * off_a
				var st := MeshInstance3D.new()
				st.mesh = _box(Vector3(0.42, 0.02, 5.0))
				st.material_override = stripe_mat
				st.position = Vector3(sp.x, -0.06, sp.y)
				st.rotation.y = atan2(-along.y, along.x)
				st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_exterior_root.add_child(st)

	# 5) jardinières urbaines + arbres stylisés (jamais dans l'axe caméra sud ni devant les sorties)
	var grass_mat := _material("grass")
	var trunk_mat := _material("bark")
	var leaf_mat := _material("foliage")
	var planter_spots := [
		Vector2(apron.position.x + 2.5, apron.position.y - 1.5),
		Vector2(apron.end.x - 2.5, apron.position.y - 1.5),
		Vector2(apron.position.x - 2.0, cz - 8.0),
		Vector2(apron.position.x - 2.0, cz + 8.0),
		Vector2(apron.end.x + 2.0, cz - 8.0),
		Vector2(apron.end.x + 2.0, cz + 8.0),
		Vector2(apron.position.x - 14.0, apron.position.y - 12.0),
		Vector2(apron.end.x + 14.0, apron.position.y - 12.0),
		Vector2(cx - 12.0, apron.position.y - 14.0),
		Vector2(cx + 12.0, apron.position.y - 14.0),
		Vector2(apron.position.x - 15.0, cz),
		Vector2(apron.end.x + 15.0, cz),
	]
	for spot in planter_spots:
		var pt: Vector2 = spot
		var blocked := false
		for ec in exit_corridors:
			var dvec: Vector2 = pt - (ec["mid"] as Vector2)
			if dvec.length() < 9.5 and dvec.dot(ec["nrm"] as Vector2) > -1.0:
				blocked = true
				break
		if blocked:
			continue
		_make_exterior_tree_planter(pt, curb_mat, grass_mat, trunk_mat, leaf_mat)

	# 6) îlots bâtis contextuels en arrière-plan (nord, ouest, est — sud dégagé pour la caméra)
	var ctx_mat := _material("context_building")
	var win_mat := _material("context_window")
	var ctx_blocks := [
		[Vector2(cx - 26.0, apron.position.y - 29.0), Vector3(22.0, 13.0, 14.0)],
		[Vector2(cx + 2.0, apron.position.y - 31.0), Vector3(26.0, 16.0, 15.0)],
		[Vector2(cx + 30.0, apron.position.y - 28.0), Vector3(20.0, 11.0, 14.0)],
		[Vector2(apron.position.x - 30.0, cz - 14.0), Vector3(16.0, 14.0, 22.0)],
		[Vector2(apron.position.x - 30.0, cz + 14.0), Vector3(16.0, 10.0, 18.0)],
		[Vector2(apron.end.x + 30.0, cz - 12.0), Vector3(16.0, 12.0, 20.0)],
		[Vector2(apron.end.x + 30.0, cz + 14.0), Vector3(16.0, 15.0, 18.0)],
	]
	for blk in ctx_blocks:
		var bp: Vector2 = blk[0]
		var bs: Vector3 = blk[1]
		# Noyau vitré sombre en retrait + bandeaux d'étage mats gris-ardoise
		var core := MeshInstance3D.new()
		core.mesh = _box(Vector3(maxf(bs.x - 0.24, 1.0), maxf(bs.y - 0.35, 1.0), maxf(bs.z - 0.24, 1.0)))
		core.material_override = win_mat
		core.position = Vector3(bp.x, (bs.y - 0.35) * 0.5 - 0.08, bp.y)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_exterior_root.add_child(core)
		# Socle rez-de-chaussée + bandeaux horizontaux en façade
		var plinth := MeshInstance3D.new()
		plinth.mesh = _box(Vector3(bs.x, 2.2, bs.z))
		plinth.material_override = ctx_mat
		plinth.position = Vector3(bp.x, 1.02, bp.y)
		plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_exterior_root.add_child(plinth)
		var floors_n := int(bs.y / 3.4)
		for fi in range(1, floors_n):
			var spandrel := MeshInstance3D.new()
			spandrel.mesh = _box(Vector3(bs.x, 1.55, bs.z))
			spandrel.material_override = ctx_mat
			spandrel.position = Vector3(bp.x, float(fi) * 3.4 + 0.55, bp.y)
			spandrel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_exterior_root.add_child(spandrel)
		# Acrotère / couronnement toiture mat
		var roof := MeshInstance3D.new()
		roof.mesh = _box(Vector3(bs.x + 0.16, 0.36, bs.z + 0.16))
		roof.material_override = ctx_mat
		roof.position = Vector3(bp.x, bs.y - 0.26, bp.y)
		roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_exterior_root.add_child(roof)


func _make_exterior_tree_planter(pt: Vector2, curb_mat: Material, grass_mat: Material, trunk_mat: Material, leaf_mat: Material) -> void:
	var n := Node3D.new()
	n.position = Vector3(pt.x, -0.05, pt.y)
	_exterior_root.add_child(n)
	_part(n, _box(Vector3(3.2, 0.42, 3.2)), curb_mat, Vector3(0, 0.21, 0))
	_part(n, _box(Vector3(2.8, 0.08, 2.8)), grass_mat, Vector3(0, 0.43, 0))
	var tr := CylinderMesh.new()
	tr.top_radius = 0.14
	tr.bottom_radius = 0.22
	tr.height = 2.4
	tr.radial_segments = 8
	_part(n, tr, trunk_mat, Vector3(0, 1.55, 0))
	for tier in [[1.55, 2.2, 3.2], [1.15, 1.8, 4.3]]:
		var cr := CylinderMesh.new()
		cr.top_radius = float(tier[0]) * 0.35
		cr.bottom_radius = float(tier[0])
		cr.height = float(tier[1])
		cr.radial_segments = 8
		var cmi := _part(n, cr, leaf_mat, Vector3(0, float(tier[2]), 0))
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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
	var wm := _material("terracotta_brick") if _world_theme == "immeuble_aubel" else _material("station_tile_white") if _world_theme == "station_aubel" else _material("museum_wall") if _world_theme == "museum_aubel" else _material("plaster")
	var metro_blue := _material("station_metro_blue") if _world_theme == "station_aubel" else null
	for g in gaps:
		var g0 := float(g[0])
		var g1 := float(g[1])
		if g0 - cur > 0.05:
			var p0: Vector2 = a + dir * cur
			var p1: Vector2 = a + dir * g0
			if _world_theme == "immeuble_aubel":
				_build_windowed_brick_wall(parent, p0, p1, h, wm)
			else:
				parent.add_child(_box_between(p0, p1, h, WALL_T, wm, 0.0))
				if metro_blue != null:
					parent.add_child(_box_between(p0, p1, 0.55, WALL_T + 0.05, metro_blue, 1.85))
		# linteau au-dessus de l'ouverture
		if h > 3.0:
			parent.add_child(_box_between(a + dir * g0, a + dir * g1, h - 3.0, WALL_T, wm, 3.0))
		cur = maxf(cur, g1)
	if l - cur > 0.05:
		var p0: Vector2 = a + dir * cur
		if _world_theme == "immeuble_aubel":
			_build_windowed_brick_wall(parent, p0, b, h, wm)
		else:
			parent.add_child(_box_between(p0, b, h, WALL_T, wm, 0.0))
			if metro_blue != null:
				parent.add_child(_box_between(p0, b, 0.55, WALL_T + 0.05, metro_blue, 1.85))


func _build_windowed_brick_wall(parent: Node3D, p0: Vector2, p1: Vector2, h: float, brick_mat: Material) -> void:
	var seg_l := p0.distance_to(p1)
	if seg_l < 1.8 or h < 2.2:
		parent.add_child(_box_between(p0, p1, h, WALL_T, brick_mat, 0.0))
		return
	var dir := (p1 - p0) / seg_l
	var sill_h := 0.95
	var head_h := maxf(h - 2.45, 0.55)
	var win_h := maxf(h - sill_h - head_h, 0.6)
	# allège basse en brique + bandeau linteau supérieur + corniche sombre
	parent.add_child(_box_between(p0, p1, sill_h, WALL_T, brick_mat, 0.0))
	parent.add_child(_box_between(p0, p1, head_h, WALL_T, brick_mat, sill_h + win_h))
	parent.add_child(_box_between(p0, p1, 0.08, WALL_T + 0.04, _material("mullion"), h - 0.04))
	# alternance trumeaux brique & baies vitrées architecturales
	var bays := maxi(1, int(floor(seg_l / 3.8)))
	var bay_l := seg_l / float(bays)
	var pier_w := clampf(bay_l * 0.28, 0.65, 1.25)
	var glass_mat := _material("facade_glass")
	var mullion_mat := _material("mullion")
	for bi in range(bays):
		var t_start := float(bi) * bay_l
		var t_end := float(bi + 1) * bay_l
		var w0 := t_start + pier_w * 0.5
		var w1 := t_end - pier_w * 0.5
		if w0 > t_start + 0.05:
			parent.add_child(_box_between(p0 + dir * t_start, p0 + dir * w0, win_h, WALL_T, brick_mat, sill_h))
		if w1 - w0 > 0.45:
			var wp0 := p0 + dir * w0
			var wp1 := p0 + dir * w1
			parent.add_child(_box_between(wp0, wp1, 0.07, WALL_T + 0.04, mullion_mat, sill_h))
			parent.add_child(_box_between(wp0, wp1, 0.07, WALL_T + 0.04, mullion_mat, sill_h + win_h - 0.07))
			var gp := _box_between(wp0, wp1, win_h - 0.14, 0.08, glass_mat, sill_h + 0.07)
			gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(gp)
		if t_end > w1 + 0.05:
			parent.add_child(_box_between(p0 + dir * w1, p0 + dir * t_end, win_h, WALL_T, brick_mat, sill_h))


# --- issues -----------------------------------------------------------
func _build_exit(root: Node3D, ex: Dictionary, lid: String, centroid: Vector2, _h: float) -> void:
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
	var glow := _emissive(Color("#22c55e"), 1.6)
	mats.append(glow)
	var gate := Node3D.new()
	gate.name = "Exit_%s" % eid
	root.add_child(gate)
	var frame_mat := _material("mullion")
	for pt in [p, q]:
		var post := MeshInstance3D.new()
		post.mesh = _box(Vector3(0.28, 3.05, 0.30))
		post.material_override = frame_mat
		post.position = Vector3(pt.x, 1.525, pt.y)
		gate.add_child(post)
		var led := MeshInstance3D.new()
		led.mesh = _box(Vector3(0.08, 2.9, 0.32))
		led.material_override = glow
		led.position = Vector3(pt.x, 1.48, pt.y)
		gate.add_child(led)
	# linteau structurel + bandeau LED d'issue
	gate.add_child(_box_between(p, q, 0.24, 0.32, frame_mat, 2.95))
	gate.add_child(_box_between(p, q, 0.10, 0.34, glow, 2.92))
	# panneau lumineux suspendu avec icône Kenney exit.png
	var sign_tex := _load_tex(EXIT_SIGN_TEX)
	var sign_box := MeshInstance3D.new()
	sign_box.mesh = _box(Vector3(1.15, 0.48, 0.14))
	sign_box.material_override = frame_mat
	sign_box.position = Vector3(mid.x, 3.45, mid.y)
	sign_box.rotation.y = atan2(-along.y, along.x)
	gate.add_child(sign_box)
	if sign_tex != null:
		for side in [-1.0, 1.0]:
			var icon := MeshInstance3D.new()
			var iqm := QuadMesh.new()
			iqm.size = Vector2(0.40, 0.40)
			icon.mesh = iqm
			var imat := StandardMaterial3D.new()
			imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			imat.albedo_texture = sign_tex
			imat.albedo_color = Color("#dcfce7")
			icon.material_override = imat
			icon.position = Vector3(-0.30 * side, 0.0, 0.075 * side)
			if side < 0.0:
				icon.rotation.y = PI
			icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sign_box.add_child(icon)
	# bande lumineuse au sol, côté intérieur
	var strip_mat := _emissive(Color("#22c55e"), 0.85)
	strip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	strip_mat.albedo_color = Color(0.13, 0.77, 0.37, 0.42)
	mats.append(strip_mat)
	var strip := _box_between(mid - nrm * 0.9, mid - nrm * 0.9 + along * 0.001, 0.02, 1.5, strip_mat, 0.02)
	(strip.mesh as BoxMesh).size = Vector3(p.distance_to(q) * 0.92, 0.02, 1.5)
	strip.rotation.y = atan2(-along.y, along.x)
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(strip)
	# badge : pastille lumineuse + lettre
	var badge := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.05, 1.05)
	badge.mesh = qm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bmat.albedo_color = Color("#16a34a")
	badge.material_override = bmat
	badge.position = Vector3(mid.x, 4.25, mid.y)
	badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(badge)
	var lab := Label3D.new()
	lab.text = eid
	lab.font_size = 96
	lab.pixel_size = 0.009
	lab.outline_size = 14
	lab.outline_modulate = Color(0, 0, 0, 0.8)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.render_priority = 5
	lab.position = badge.position
	gate.add_child(lab)
	var c3 := Vector3(mid.x, float((_level_nodes[lid] as Dictionary)["elev"]), mid.y)
	_exit_center[eid] = c3
	_exit_nodes[eid] = {
		"mats": mats, "badge_mat": bmat, "label": lab, "center": c3, "level": lid,
		"width": float(ex.get("width", 2.0)), "mid": mid, "normal": nrm, "along": along,
	}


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
	var sim_idx := maxi(_level_order.find(_sim_level), 0)
	var cut_mat := _material("cutaway_deck")
	for lid in _level_nodes:
		var n: Dictionary = _level_nodes[lid]
		var root: Node3D = n["root"]
		var walls: Node3D = n["walls"]
		var shell: Node3D = n.get("shell")
		var furn: Node3D = n.get("furn")
		var floors: Array = n.get("floors", [])
		var labels: Array = n.get("labels", [])
		var idx := _level_order.find(lid)
		var sel_idx := _level_order.find(_floor_mode)
		var vis := true
		var full := false
		var ghost_upper := false
		match _floor_mode:
			"cut":
				# coupe multi-étages : L0 complet (murs abaissés) + L1 visible en coupe architecturale translucide
				vis = true
				full = false
				ghost_upper = idx > sim_idx
			_:
				vis = idx <= maxi(sel_idx, 0)
				full = (idx == sel_idx)
				ghost_upper = false
		root.visible = vis
		walls.visible = not ghost_upper
		walls.scale = Vector3(1, 1.0 if full else CUT_SCALE, 1)
		if shell != null:
			shell.visible = ghost_upper
		if furn != null:
			furn.visible = not ghost_upper
		for fl in floors:
			var mi: MeshInstance3D = fl["mesh"]
			mi.material_override = cut_mat if ghost_upper else fl["mat"]
		for lb in labels:
			(lb as Node3D).visible = not ghost_upper
	for k in _actors:
		var a: Actor = _actors[k]
		if a.evacuated:
			a.visible = true
		else:
			a.visible = _level_nodes.has(a.level_id) and (_level_nodes[a.level_id]["root"] as Node3D).visible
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
	var key := "pbr:%s:%s:%s:%s" % [name, scale, triplanar, tint.to_html(true)]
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


func _floor_material_for_space(sid: String, kind: String) -> StandardMaterial3D:
	match _world_theme:
		"immeuble_aubel":
			if sid.contains("HALL") or kind == "hall":
				return _pbr("marble_01", 1.0, false, Color(0.76, 0.74, 0.70))
			if sid.contains("COULOIR") or kind in ["passage", "couloir"]:
				return _pbr("interior_tiles", 1.0, false, Color(0.70, 0.68, 0.65))
			if sid.contains("REUNION") or kind == "reunion":
				return _pbr("Carpet016", 1.0, false, Color("#2c3a4b"))
			if sid.contains("PALIER") or kind == "palier":
				return _pbr("concrete_floor_01", 1.0, false, Color(0.62, 0.61, 0.60))
			return _pbr("herringbone_parquet", 1.0, false, Color(0.76, 0.68, 0.56))
		"mall_aubel":
			if kind in ["hall", "atrium"]:
				return _pbr("marble_01", 1.0, false, Color(0.76, 0.74, 0.70))
			if kind in ["passage", "food"]:
				return _pbr("interior_tiles", 1.0, false, Color(0.72, 0.70, 0.66))
		"museum_aubel":
			if sid.contains("ENTREE") or kind == "hall":
				return _pbr("concrete_floor_01", 1.0, false, Color("#2a303c"))
			return _pbr("herringbone_parquet", 1.0, false, Color(0.76, 0.64, 0.48))
		"station_aubel":
			if sid.contains("QUAI"):
				return _pbr("concrete_floor_01", 1.0, false, Color(0.56, 0.60, 0.65))
			if sid.contains("PORTIQUES"):
				return _pbr("interior_tiles", 1.0, false, Color(0.64, 0.69, 0.74))
			return _pbr("concrete_floor_01", 1.0, false, Color(0.62, 0.65, 0.69))
		"conference_aubel":
			if sid.contains("AUDITORIUM"):
				return _pbr("Carpet016", 1.0, false, Color("#1e2d45"))
			if sid.contains("FOYER") or kind == "entree":
				return _pbr("marble_01", 1.0, false, Color(0.74, 0.75, 0.77))
			return _pbr("interior_tiles", 1.0, false, Color(0.68, 0.70, 0.74))
	return _floor_material(kind)


func _floor_material(kind: String) -> StandardMaterial3D:
	var tex: String = KIND_TEX.get(kind, "")
	if tex.is_empty():
		for k in KIND_TEX:
			if kind.contains(k):
				tex = KIND_TEX[k]
				break
	if tex.is_empty():
		tex = "concrete_floor_01"
	return _pbr(tex, 1.0, false, Color(0.72, 0.68, 0.62) if tex == "herringbone_parquet" else Color(0.74, 0.73, 0.70))


func _material(key: String) -> StandardMaterial3D:
	var k := "mat:" + key
	if _mat_cache.has(k):
		return _mat_cache[k]
	var m: StandardMaterial3D
	match key:
		"terracotta_brick":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#9b482a")
			m.roughness = 0.86
		"terracotta_shell":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.64, 0.31, 0.19, 0.24)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.76
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"facade_glass":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.36, 0.56, 0.72, 0.42)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.22
			m.roughness = 0.10
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"drywall":
			m = _pbr("white_plaster_02", 0.35, true, Color("#c9c3b8"))
		"door_frame":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#3b2f2a")
			m.roughness = 0.46
			m.metallic = 0.12
		"desk_top":
			m = _pbr("wooden_panels", 0.4, true, Color("#ad8962"))
		"plaster":
			m = _pbr("white_plaster_02", 0.3, true, Color("#ccc6bc"))
		"museum_wall":
			m = _pbr("white_plaster_02", 0.3, true, Color("#b5b0a6"))
		"museum_charcoal":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#2c333f")
			m.roughness = 0.72
		"museum_basalt":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#232934")
			m.roughness = 0.55
		"station_tile_white":
			m = _pbr("interior_tiles", 0.45, true, Color("#bfc8d1"))
		"station_metro_blue":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#1d4ed8")
			m.roughness = 0.32
			m.metallic = 0.12
		"auditorium_riser":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#1b2538")
			m.roughness = 0.78
		"stage_wood":
			m = _pbr("wooden_panels", 0.35, true, Color("#5c4033"))
		"wood":
			m = _pbr("wooden_panels", 0.3, true, Color("#b09c80"))
		"concrete":
			m = _pbr("concrete_panels", 0.3, true, Color("#98a0ab"))
		"slab":
			m = _pbr("concrete_floor_01", 0.25, true, Color("#7c848f"))
		"steel":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#4a5568")
			m.metallic = 0.72
			m.roughness = 0.36
		"mullion":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#242c37")
			m.metallic = 0.55
			m.roughness = 0.34
		"plinth_dark":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#374151")
			m.roughness = 0.62
		"glass":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.55, 0.78, 0.94, 0.32)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.1
			m.roughness = 0.08
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"storefront_glass":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.62, 0.80, 0.92, 0.36)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.18
			m.roughness = 0.08
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"interior_glow":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(1.0, 0.93, 0.78, 0.28)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.emission_enabled = true
			m.emission = Color(1.0, 0.90, 0.72)
			m.emission_energy_multiplier = 0.45
			m.roughness = 0.5
		"cutaway_deck":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.76, 0.86, 0.96, 0.22)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.2
			m.metallic = 0.05
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"asphalt":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.16, 0.19, 0.24)
			m.roughness = 0.95
		"plaza_accent":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.60, 0.63, 0.67)
			m.roughness = 0.85
		"grass":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#3f743b")
			m.roughness = 0.92
		"bark":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#5b4433")
			m.roughness = 0.92
		"foliage":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#34683a")
			m.roughness = 0.88
		"context_building":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.32, 0.36, 0.42)
			m.roughness = 0.90
			m.metallic = 0.0
		"context_window":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.13, 0.17, 0.23)
			m.metallic = 0.15
			m.roughness = 0.42
		"crosswalk_white":
			m = StandardMaterial3D.new()
			m.albedo_color = Color(0.84, 0.86, 0.88)
			m.roughness = 0.72
		"bush":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#366b32")
			m.roughness = 0.90
		"dark":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#262b33")
			m.roughness = 0.65
		"white":
			m = StandardMaterial3D.new()
			m.albedo_color = Color("#c8c4bc")
			m.roughness = 0.65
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
	if space_kind in ["bureau", "reunion", "appart"]:
		return ["planter", "shelf", "trash", "bench"]
	if space_kind in ["palier", "couloir"]:
		return ["planter", "trash", "bench"]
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
	var paths: Array = FURNITURE_MODELS.get(kind, [])
	for p in paths:
		var ps_path := str(p)
		if ResourceLoader.exists(ps_path) or FileAccess.file_exists(ps_path):
			var inst := _instantiate_model(ps_path)
			if inst != null:
				n.add_child(inst)
				var box := _model_aabb(inst)
				var target_h := float(FURNITURE_HEIGHT.get(kind, 1.0))
				if box.size.y > 0.01:
					var s := target_h / box.size.y
					inst.scale = Vector3.ONE * s
					inst.position.y = -box.position.y * s
				return n
	match kind:
		"bench":
			_part(n, _box(Vector3(1.7, 0.07, 0.48)), _material("wood"), Vector3(0, 0.46, 0))
			_part(n, _box(Vector3(1.7, 0.42, 0.06)), _material("wood"), Vector3(0, 0.74, -0.22))
			for sx in [-0.7, 0.7]:
				_part(n, _box(Vector3(0.07, 0.45, 0.42)), _material("mullion"), Vector3(sx, 0.22, 0))
		"planter":
			# jardinière architecturale sobre (jamais de sphère verte posée sur un cube)
			_part(n, _box(Vector3(1.1, 0.50, 0.65)), _material("plinth_dark"), Vector3(0, 0.25, 0))
			_part(n, _box(Vector3(1.16, 0.06, 0.71)), _material("wood"), Vector3(0, 0.52, 0))
			_part(n, _box(Vector3(0.96, 0.06, 0.52)), _material("grass"), Vector3(0, 0.53, 0))
		"trash":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.22
			cyl.bottom_radius = 0.20
			cyl.height = 0.82
			_part(n, cyl, _material("mullion"), Vector3(0, 0.41, 0))
		"shelf":
			_part(n, _box(Vector3(1.5, 1.85, 0.42)), _material("wood"), Vector3(0, 0.925, 0))
			for sy in [0.5, 1.0, 1.5]:
				_part(n, _box(Vector3(1.4, 0.04, 0.48)), _material("white"), Vector3(0, sy, 0.02))
		"plinth":
			_part(n, _box(Vector3(0.75, 0.12, 0.75)), _material("mullion"), Vector3(0, 0.06, 0))
			_part(n, _box(Vector3(0.70, 0.95, 0.70)), _material("white"), Vector3(0, 0.595, 0))
			_part(n, _box(Vector3(0.54, 0.54, 0.54)), _material("storefront_glass"), Vector3(0, 1.34, 0))
	return n


# ======================================================================
# Personnages adultes réalistes CC0 (repli Mini Characters / articulé)
# ======================================================================
func _scan_character_models() -> void:
	_char_models.clear()
	for base_dir in [CHAR_DIR, CHAR_FALLBACK_DIR]:
		var dir := DirAccess.open(base_dir)
		if dir == null:
			continue
		var files: Array = []
		for f in dir.get_files():
			if f.ends_with(".glb") or f.ends_with(".gltf"):
				files.append(f)
		files.sort()
		for f in files:
			_char_models.append(base_dir + f)
		if not _char_models.is_empty():
			return


func _model_for(archetype: String, aid: String) -> String:
	if _char_models.is_empty():
		return ""
	var salt := 0
	for ch in aid.to_utf8_buffer():
		salt += ch
	var pref: Array = ARCHETYPE_QUATERNIUS.get(archetype, [])
	if not pref.is_empty():
		var matched: Array = []
		for fn in pref:
			var full := CHAR_DIR + str(fn)
			if full in _char_models:
				matched.append(full)
		if not matched.is_empty():
			return str(matched[salt % matched.size()])
	var idx: int = int(ARCHETYPE_MODEL.get(archetype, 0))
	if archetype != "agent_de_securite":
		var n := maxi(_char_models.size() - 1, 1)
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


func _apply_archetype_outfit(a: Actor, model: Node3D, model_path: String) -> void:
	if a.archetype == "agent_de_securite":
		# quaternius_worker_m.glb porte déjà un vrai gilet haute visibilité (Worker_Vest)
		if model_path.contains("quaternius_worker"):
			return
		var vest := MeshInstance3D.new()
		vest.mesh = _box(Vector3(0.36, 0.34, 0.24))
		var vm := _emissive(Color("#facc15"), 0.22)
		vm.roughness = 0.55
		vest.material_override = vm
		vest.position = Vector3(0, 1.15, 0)
		vest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		a.body.add_child(vest)
	elif _char_models.size() <= 2:
		var tint: Color = ARCHETYPE_TINT.get(a.archetype, Color.WHITE)
		var meshes: Array = []
		_find_nodes(model, "MeshInstance3D", meshes)
		for m in meshes:
			var mi: MeshInstance3D = m
			if mi.mesh == null:
				continue
			for si in range(mi.mesh.get_surface_count()):
				var orig := mi.get_active_material(si)
				if orig is StandardMaterial3D:
					var dup := (orig as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = dup.albedo_color.lerp(tint, 0.28)
					mi.set_surface_override_material(si, dup)


func _make_actor(aid: String, archetype: String) -> Actor:
	var a := Actor.new()
	a.aid = aid
	a.archetype = archetype
	a.name = "Actor_%s" % aid
	var salt := 0
	for ch in aid.to_utf8_buffer():
		salt = (salt * 31 + int(ch)) % 1000003
	a.anim_offset = float(salt % 97) / 97.0
	a.speed_jitter = 0.93 + 0.14 * (float((salt * 13) % 100) / 100.0)
	a.phase = a.anim_offset * TAU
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
		_apply_archetype_outfit(a, model, path)
	else:
		_fallback_body(a)
	a.ground = Node3D.new()
	a.add_child(a.ground)
	a.ring_mat = _unshaded(NO_BELIEF)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.34
	tm.outer_radius = 0.43
	tm.rings = 24
	tm.ring_segments = 6
	a.ring = MeshInstance3D.new()
	a.ring.mesh = tm
	a.ring.material_override = a.ring_mat
	a.ring.position.y = 0.035
	a.ring.scale = Vector3(1, 0.22, 1)
	a.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.ground.add_child(a.ring)
	a.chev_mat = _unshaded(NO_BELIEF)
	a.chevron = MeshInstance3D.new()
	a.chevron.mesh = _ground_mesh([
		Vector3(0, 0.045, 0.86), Vector3(-0.22, 0.045, 0.54), Vector3(0, 0.045, 0.65),
		Vector3(0, 0.045, 0.86), Vector3(0, 0.045, 0.65), Vector3(0.22, 0.045, 0.54),
	])
	a.chevron.material_override = a.chev_mat
	a.chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(a.chevron)
	a.threat_mat = _unshaded(Color(1, 0.2, 0.2, 0.55))
	var tt := TorusMesh.new()
	tt.inner_radius = 0.62
	tt.outer_radius = 0.69
	a.threat = MeshInstance3D.new()
	a.threat.mesh = tt
	a.threat.material_override = a.threat_mat
	a.threat.position.y = 0.025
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
	if a.evacuated:
		a.ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.72)
		a.ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		return
	a.set_belief(_belief_color(_s(e, "belief")))


func _closest_exit_for_evac(pos2: Vector2, level_id: String) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for eid in _exit_nodes:
		var info: Dictionary = _exit_nodes[eid]
		if _s(info, "level", level_id) != level_id:
			continue
		var mid: Vector2 = info.get("mid", Vector2(float((info["center"] as Vector3).x), float((info["center"] as Vector3).z)))
		var d := pos2.distance_to(mid)
		if d < best_d:
			best_d = d
			best = info
	if best.is_empty():
		for eid in _exit_nodes:
			var info: Dictionary = _exit_nodes[eid]
			var mid: Vector2 = info.get("mid", Vector2(float((info["center"] as Vector3).x), float((info["center"] as Vector3).z)))
			var d := pos2.distance_to(mid)
			if d < best_d:
				best_d = d
				best = info
	return best


func _assign_exterior_spot(aid: String, last_pos: Vector2, level_id: String) -> Dictionary:
	if _ext_assigned.has(aid):
		return _ext_assigned[aid]
	var ex := _closest_exit_for_evac(last_pos, level_id)
	var mid: Vector2
	var nrm: Vector2
	var along: Vector2
	if not ex.is_empty() and ex.has("mid") and ex.has("normal"):
		mid = ex["mid"]
		nrm = (ex["normal"] as Vector2).normalized()
		along = (ex.get("along", Vector2(-nrm.y, nrm.x)) as Vector2).normalized()
	else:
		var c := _bounds.get_center()
		mid = last_pos
		nrm = (last_pos - c).normalized()
		if nrm.length() < 0.01:
			nrm = Vector2(0.0, 1.0)
		along = Vector2(-nrm.y, nrm.x)
	var salt := 0
	for ch in aid.to_utf8_buffer():
		salt = (salt * 31 + int(ch)) % 1000003
	var rng := RandomNumberGenerator.new()
	rng.seed = salt + 137
	var rows := [6.0, 7.3, 8.6, 9.9, 11.2]
	var cols := [0.0, -1.25, 1.25, -2.5, 2.5, -3.75, 3.75, -5.0, 5.0, -6.25, 6.25, -7.5, 7.5]
	var slots: Array = []
	for r in rows:
		for c_off in cols:
			slots.append([float(r), float(c_off)])
	var start_idx := salt % slots.size()
	var chosen := mid + nrm * 8.0
	var placed := false
	for min_sep in [0.95, 0.70, 0.45]:
		for i in range(slots.size()):
			var slot: Array = slots[(start_idx + i) % slots.size()]
			var d_out := clampf(float(slot[0]) + rng.randf_range(-0.35, 0.35), 5.5, 12.0)
			var lat := float(slot[1]) + rng.randf_range(-0.28, 0.28)
			var cand := mid + nrm * d_out + along * lat
			if _bounds.size != Vector2.ZERO and _bounds.grow(4.2).has_point(cand):
				continue
			var ok := true
			for sp in _ext_spots:
				if cand.distance_to(sp) < min_sep:
					ok = false
					break
			if ok:
				chosen = cand
				placed = true
				break
		if placed:
			break
	if not placed:
		var angle := float(salt % 360) * 0.017453
		chosen = mid + nrm * rng.randf_range(6.0, 11.8) + along * (cos(angle) * 6.5)
	_ext_spots.append(chosen)
	var plaza_y := -0.02 if _bounds.grow(6.0).has_point(chosen) else -0.06
	var wps: Array[Vector3] = []
	var door_elev := _elev_of(level_id)
	var past_door := (last_pos - mid).dot(nrm) > 1.1
	if not past_door:
		var door_2d := mid + nrm * 1.4
		wps.append(Vector3(door_2d.x, door_elev, door_2d.y))
	wps.append(Vector3(chosen.x, plaza_y, chosen.y))
	var res := {
		"waypoints": wps,
		"look_at": Vector3(mid.x, plaza_y, mid.y),
		"wave_period": 9.0 + float(salt % 7),
	}
	_ext_assigned[aid] = res
	return res


func _mark_actor_evacuated(a: Actor, e: Dictionary) -> void:
	var was_evac := a.evacuated
	a.evacuated = true
	a.visible = true
	a.threatened = false
	a.threat.visible = false
	a.ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.72)
	a.ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if was_evac and _ext_assigned.has(a.aid):
		return
	var last_pos := Vector2(a.position.x, a.position.z) if a.snapped else Vector2(a.goal.x, a.goal.z)
	if last_pos == Vector2.ZERO and typeof(e.get("pos")) == TYPE_ARRAY and (e["pos"] as Array).size() >= 2:
		var ep: Array = e["pos"]
		last_pos = Vector2(float(ep[0]), float(ep[1]))
	if not a.snapped and last_pos != Vector2.ZERO:
		a.position = Vector3(last_pos.x, _elev_of(a.level_id), last_pos.y)
		a.snapped = true
	var assign := _assign_exterior_spot(a.aid, last_pos, a.level_id)
	var wps_copy: Array[Vector3] = []
	for wp in assign["waypoints"]:
		wps_copy.append(wp as Vector3)
	a.ext_waypoints = wps_copy
	a.ext_look_at = assign["look_at"]
	a.ext_wave_period = float(assign["wave_period"])
	a.ext_arrived = false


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
	a.level_id = lid
	if bool(e.get("evacuated", false)) or a.evacuated:
		_mark_actor_evacuated(a, e)
		return
	a.goal = Vector3(float(p[0]), _elev_of(lid), float(p[1]))
	_refresh_threat(a)


func _refresh_threat(a: Actor) -> void:
	if a.evacuated or _smoke.is_empty():
		a.threatened = false
		return
	var sp: Vector2 = _smoke["pos"]
	a.threatened = Vector2(a.goal.x, a.goal.z).distance_to(sp) < float(_smoke["radius"]) * 1.5


func _update_actors(delta: float, now: float) -> void:
	var ext_delta := 0.0 if _paused else delta * clampf(_sim_speed, 0.5, 4.0)
	for aid in _actors:
		var a: Actor = _actors[aid]
		if a.evacuated:
			a.step_evacuated(ext_delta, now)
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
	_callout.font_size = 24
	_callout.fixed_size = false
	_callout.pixel_size = 0.0045
	_callout.outline_size = 6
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
	# anneau d'alerte rouge discret au sol
	_smoke_ring = MeshInstance3D.new()
	var tr := TorusMesh.new()
	tr.inner_radius = 0.97
	tr.outer_radius = 1.0
	tr.rings = 48
	_smoke_ring.mesh = tr
	_smoke_ring.material_override = _unshaded(Color(0.95, 0.22, 0.22, 0.42))
	_smoke_ring.position = base + Vector3(0, 0.05, 0)
	_smoke_ring.scale = Vector3(radius, 0.04, radius)
	_smoke_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_smoke_ring)
	_smoke_label = Label3D.new()
	_smoke_label.text = "FUMÉE"
	_smoke_label.font_size = 52
	_smoke_label.pixel_size = 0.009
	_smoke_label.modulate = Color("#fecaca")
	_smoke_label.outline_size = 12
	_smoke_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_smoke_label.no_depth_test = true
	_smoke_label.position = base + Vector3(0, 3.4, 0)
	_fx_root.add_child(_smoke_label)
	# aura rouge subtile (ne domine pas la lumière du jour)
	var aura := OmniLight3D.new()
	aura.light_color = Color(1.0, 0.28, 0.22)
	aura.light_energy = 0.72
	aura.omni_range = radius * 1.2
	aura.position = Vector3(0, 1.5, 0)
	_smoke_fx.add_child(aura)


func _spawn_wave(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 32
	mi.mesh = tm
	var m := _unshaded(Color(0.13, 0.83, 0.93, 0.42))
	mi.material_override = m
	mi.position = pos + Vector3(0, 0.08, 0)
	mi.scale = Vector3(0.25, 0.04, 0.25)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(mi)
	_waves.append({"node": mi, "mat": m, "t": 0.0})


func _update_fx(delta: float, now: float) -> void:
	for w in _waves.duplicate():
		w["t"] += delta
		var k: float = w["t"] / 0.95
		var mi: MeshInstance3D = w["node"]
		if k >= 1.0:
			mi.queue_free()
			_waves.erase(w)
			continue
		# onde sobre de 1,8–2,1 m de diamètre (rayon max 1,05 m), jamais hors des murs
		var r := 0.25 + k * 0.80
		mi.scale = Vector3(r, 0.04, r)
		(w["mat"] as StandardMaterial3D).albedo_color = Color(0.13, 0.83, 0.93, 0.42 * (1.0 - k))
	if _smoke_ring != null:
		var pulse := 0.5 + 0.5 * sin(now * 3.0)
		var rad := float(_smoke["radius"])
		(_smoke_ring.material_override as StandardMaterial3D).albedo_color = Color(0.95, 0.22, 0.22, 0.26 + 0.20 * pulse)
		_smoke_ring.scale = Vector3(rad * (0.98 + 0.02 * pulse), 0.04, rad * (0.98 + 0.02 * pulse))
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
	_callout.position = pos + Vector3(0, 2.15, 0)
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

	# --- barre du haut compacte (1 seule ligne, 88%+ de viewport libre) ----
	var top := _panel()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 12
	top.offset_right = -12
	top.offset_top = 8
	top.offset_bottom = 52
	root.add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	top.add_child(row)
	var title := _label("MARÉE v3", 15, CYAN)
	row.add_child(title)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", _style(Color(0.05, 0.2, 0.25, 0.9), CYAN, 5.0))
	_status_lbl = _label("connexion…", 11, Color("#a5f3fc"))
	badge.add_child(_status_lbl)
	row.add_child(badge)
	_stats_lbl = _label("t 0 · 0:00 · 0/0", 12, INK)
	row.add_child(_stats_lbl)
	_llm_badge = PanelContainer.new()
	_llm_badge.name = "LlmStatusBadge"
	_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.08, 0.12, 0.18, 0.90), SLATE, 5.0))
	_llm_badge_lbl = _label("⚙ Règles", 11, DIM)
	_llm_badge.add_child(_llm_badge_lbl)
	row.add_child(_llm_badge)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	for mode in ["L0", "L1", "cut"]:
		var pb := _button("Cut" if mode == "cut" else mode, true)
		pb.pressed.connect(set_floor_mode.bind(mode))
		row.add_child(pb)
		_pills[mode] = pb
	row.add_child(VSeparator.new())
	_lobby_btn = _button("Mondes (%d)" % maxi(_local_worlds.size(), 4))
	_lobby_btn.add_theme_stylebox_override("normal", _style(Color(0.08, 0.26, 0.34, 0.95), CYAN, 7.0))
	_lobby_btn.pressed.connect(func(): set_lobby_visible(_lobby == null or not _lobby.visible))
	row.add_child(_lobby_btn)
	_drawer_toggle = _button("⚡ Crise")
	_drawer_toggle.pressed.connect(_toggle_drawer)
	row.add_child(_drawer_toggle)
	_help_btn = _button("? Aide", true)
	_help_btn.pressed.connect(_toggle_help)
	row.add_child(_help_btn)

	# --- bandeau KPI clair en langage naturel (bas-gauche) ----------------
	var kpi := _panel(false)
	kpi.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	kpi.offset_left = 12
	kpi.offset_right = 382
	kpi.offset_top = -54
	kpi.offset_bottom = -10
	root.add_child(kpi)
	var krow := HBoxContainer.new()
	krow.add_theme_constant_override("separation", 10)
	kpi.add_child(krow)
	for def in [
		["I3", "Évacués", "I3 — Part de la foule ayant atteint une sortie"],
		["I5", "Densité", "I5 — Densité maximale de foule (personnes par m²)"],
		["I1", "Accord foule", "I1 — Consensus de la foule sur le choix des sorties"],
		["I6", "Erreur sortie", "I6 — Part des agents visant une sortie déjà fermée"],
	]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cell.tooltip_text = def[2]
		var kl := _label(def[1], 10, DIM)
		kl.tooltip_text = def[2]
		cell.add_child(kl)
		var v := _label("—", 13, INK)
		v.tooltip_text = def[2]
		cell.add_child(v)
		_kpi_vals[def[0]] = v
		krow.add_child(cell)

	# --- dock flottant Lecture & Sessions (bas-centre) --------------------
	_playback_dock = _panel(false)
	_playback_dock.name = "PlaybackDock"
	_playback_dock.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_playback_dock.offset_left = -265
	_playback_dock.offset_right = 265
	_playback_dock.offset_top = -54
	_playback_dock.offset_bottom = -10
	root.add_child(_playback_dock)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 5)
	_playback_dock.add_child(prow)
	_restart_btn = _button("↺ Recommencer")
	_restart_btn.tooltip_text = "Redémarrer la simulation depuis t 0"
	_restart_btn.pressed.connect(restart_simulation)
	prow.add_child(_restart_btn)
	_pause_btn = _button("⏸ Pause", true)
	_pause_btn.tooltip_text = "Mettre en pause ou reprendre (Espace)"
	_pause_btn.pressed.connect(toggle_pause)
	prow.add_child(_pause_btn)
	_speed_btns.clear()
	for sdef in [[0.5, "0.5×"], [1.0, "1×"], [2.0, "2×"]]:
		var sb := _button(str(sdef[1]), true)
		sb.tooltip_text = "Vitesse de simulation %s" % str(sdef[1])
		sb.pressed.connect(set_sim_speed.bind(float(sdef[0])))
		prow.add_child(sb)
		_speed_btns[float(sdef[0])] = sb
	_dock_tick_lbl = _label("t 0 · 0:00", 11, Color("#a5f3fc"))
	prow.add_child(_dock_tick_lbl)
	_save_btn = _button("💾 Sauvegarder")
	_save_btn.tooltip_text = "Enregistrer cette session pour la rejouer plus tard"
	_save_btn.pressed.connect(save_current_session)
	prow.add_child(_save_btn)
	_sessions_btn = _button("📂 Sessions")
	_sessions_btn.tooltip_text = "Ouvrir la bibliothèque des sessions sauvegardées"
	_sessions_btn.pressed.connect(open_sessions_modal)
	prow.add_child(_sessions_btn)

	# --- boussole 3D / Reset vue + micro-aide caméra (bas-droite) ---------
	var compass_panel := _panel(false)
	compass_panel.name = "CompassWidget"
	compass_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	compass_panel.offset_left = -332
	compass_panel.offset_right = -12
	compass_panel.offset_top = -64
	compass_panel.offset_bottom = -10
	root.add_child(compass_panel)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 2)
	compass_panel.add_child(cbox)
	var ctop := HBoxContainer.new()
	ctop.alignment = BoxContainer.ALIGNMENT_END
	cbox.add_child(ctop)
	_compass_btn = _button("🧭 N · Reset")
	_compass_btn.tooltip_text = "Recentrer la vue d'ensemble (Home)"
	_compass_btn.pressed.connect(reset_camera_view)
	ctop.add_child(_compass_btn)
	var chint := _label("Glisser: Déplacer · Clic droit: Orbite 360° · Molette: Zoom", 10, DIM)
	chint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cbox.add_child(chint)

	# --- popover ? Aide (replié par défaut) -------------------------------
	_help_panel = _panel()
	_help_panel.name = "HelpPopover"
	_help_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help_panel.offset_left = -410
	_help_panel.offset_right = -12
	_help_panel.offset_top = 60
	_help_panel.offset_bottom = 285
	_help_panel.visible = false
	root.add_child(_help_panel)
	var hbox := VBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	_help_panel.add_child(hbox)
	var htop := HBoxContainer.new()
	hbox.add_child(htop)
	var ht := _label("Guide rapide — Contrôles 3D", 14, CYAN)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	htop.add_child(ht)
	var hclose := _button("✕")
	hclose.pressed.connect(func(): _toggle_help(false))
	htop.add_child(hclose)
	for tip in [
		"• Glisser gauche : Déplacer la caméra (comme Google Maps)",
		"• Clic droit + glisser (ou Ctrl + glisser) : Orbite libre 360° (même en suivi !)",
		"• Molette : Zoom avant / arrière",
		"• Clic sur un personnage : Ouvrir sa fiche · Touche F pour le suivre",
		"• ⚡ Crise : Déclencher une fumée, fermer une sortie ou diffuser une annonce",
		"• ↺ / ⏸ / 💾 : Recommencer, Pause (Espace), Vitesse, Sauvegarder & Rejouer",
	]:
		var tl := _label(tip, 11, INK)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hbox.add_child(tl)

	# --- tiroir directeur de crise (REPLIÉ par défaut) ---------------------
	_drawer = _panel()
	_drawer.position = Vector2(12, 60)
	_drawer.custom_minimum_size = Vector2(316, 0)
	_drawer.visible = false
	root.add_child(_drawer)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_drawer.add_child(box)
	box.add_child(_label("DIRECTEUR DE CRISE", 12, CYAN))
	box.add_child(_label("1. Fumée / Incendie", 11, WARN))
	var smoke := _button("🔥 Fumée ici (cliquez le sol)")
	smoke.pressed.connect(_inject_smoke)
	box.add_child(smoke)
	_inject_buttons.append(smoke)
	box.add_child(_label("2. Fermer une sortie", 11, WARN))
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	box.add_child(r2)
	_exit_pick = _dropdown(96)
	r2.add_child(_exit_pick)
	var close := _button("🚫 Fermer la sortie")
	close.pressed.connect(_inject_exit_closed)
	r2.add_child(close)
	_inject_buttons.append(close)
	box.add_child(_label("3. Annonce micro", 11, WARN))
	_announce_edit = LineEdit.new()
	_announce_edit.text = "Évacuez par la sortie B"
	_announce_edit.add_theme_font_size_override("font_size", 12)
	_announce_edit.add_theme_stylebox_override("normal", _style(Color(0.04, 0.06, 0.1, 0.95), SLATE, 6.0))
	_announce_edit.add_theme_stylebox_override("focus", _style(Color(0.04, 0.06, 0.1, 0.95), CYAN, 6.0))
	box.add_child(_announce_edit)
	for preset in [
		"Évacuez par la sortie B",
		"Sortie A bloquée — contournez",
		"Fausse alerte — restez calmes",
	]:
		var pb := _button("📢 " + preset)
		pb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pb.pressed.connect(func():
			_announce_edit.text = preset
			_inject_announcement())
		box.add_child(pb)
		_inject_buttons.append(pb)
	var send := _button("Envoyer l'annonce")
	send.pressed.connect(_inject_announcement)
	box.add_child(send)
	_inject_buttons.append(send)
	_hint = _label("connexion…", 11, DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(292, 0)
	box.add_child(_hint)
	_notes_lbl = _label("", 11, WARN)
	_notes_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notes_lbl.custom_minimum_size = Vector2(292, 0)
	box.add_child(_notes_lbl)

	# --- dossier de l'agent (uniquement si sélectionné) --------------------
	_dossier_panel = _panel()
	_dossier_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_dossier_panel.offset_left = -352
	_dossier_panel.offset_right = -12
	_dossier_panel.offset_top = 60
	_dossier_panel.offset_bottom = -74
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

	# --- bandeau d'annonce -------------------------------------------------
	_banner = _panel()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.offset_left = -240
	_banner.offset_right = 240
	_banner.offset_top = 60
	_banner.offset_bottom = 98
	_banner.modulate.a = 0.0
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(_banner as BracketPanel).bracket = WARN
	root.add_child(_banner)
	_banner_lbl = _label("", 14, Color("#fde68a"))
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.add_child(_banner_lbl)

	# --- toast de confirmation (sauvegarde / actions) ----------------------
	_toast_panel = _panel(false)
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_panel.offset_left = -210
	_toast_panel.offset_right = 210
	_toast_panel.offset_top = -98
	_toast_panel.offset_bottom = -62
	_toast_panel.add_theme_stylebox_override("panel", _style(Color(0.04, 0.22, 0.14, 0.94), GREEN, 8.0))
	_toast_panel.modulate.a = 0.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_panel)
	_toast_lbl = _label("", 12, Color("#bbf7d0"))
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_lbl)

	# --- modal Sessions sauvegardées & Rejeu -------------------------------
	_build_sessions_modal(root)

	# --- lobby des 4 mondes & scénarios ------------------------------------
	_build_lobby(root)
	_refresh_world_picker()
	_refresh_lobby()
	_refresh_sessions_ui()
	_sync_playback_ui()
	_apply_live_state()


func _build_sessions_modal(root: Control) -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "SessionsModal"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.05, 0.09, 0.56)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	root.add_child(backdrop)
	_sessions_modal = backdrop
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var modal := _panel()
	modal.custom_minimum_size = Vector2(680, 400)
	modal.add_theme_stylebox_override("panel", _style(Color(0.045, 0.072, 0.118, 0.96), CYAN, 14.0))
	center.add_child(modal)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	modal.add_child(vbox)
	var hrow := HBoxContainer.new()
	vbox.add_child(hrow)
	var title := _label("📂 Sessions sauvegardées & Rejeu", 16, CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(title)
	var close_btn := _button("✕ Fermer")
	close_btn.pressed.connect(func(): _sessions_modal.visible = false)
	hrow.add_child(close_btn)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	_sessions_list_box = VBoxContainer.new()
	_sessions_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sessions_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_sessions_list_box)


func _populate_sessions_container(container: VBoxContainer) -> void:
	if container == null:
		return
	for c in container.get_children():
		container.remove_child(c)
		c.queue_free()
	if _saved_sessions.is_empty():
		var empty := _label("Aucune session sauvegardée. Cliquez « 💾 Sauvegarder » pendant une simulation pour l'enregistrer.", 12, DIM)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		container.add_child(empty)
		return
	for s in _saved_sessions:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = s
		var sid := _s(sd, "id")
		var wid := _s(sd, "world_id", "—")
		var meta: Dictionary = WORLD_META.get(wid, {})
		var wtitle := _s(meta, "title", wid)
		var pol := _s(sd, "policy", "rules")
		var evac := int(sd.get("evacuated", 0))
		var tot := int(sd.get("total_agents", 0))
		var dt := _s(sd, "saved_at", "—")
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _style(Color(0.08, 0.12, 0.18, 0.92), SLATE, 8.0))
		container.add_child(row_panel)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 10)
		row_panel.add_child(r)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		var sname := _s(sd, "name", wtitle)
		col.add_child(_label("%s  ·  %s" % [sname, wtitle], 13, INK))
		col.add_child(_label("Politique: %s  ·  Évacués: %d/%d  ·  %s" % [pol, evac, tot, dt], 11, DIM))
		r.add_child(col)
		var rbtn := _button("▶ Rejouer")
		rbtn.add_theme_stylebox_override("normal", _style(Color(0.07, 0.28, 0.34, 0.95), CYAN, 7.0))
		rbtn.pressed.connect(replay_saved_session.bind(sid))
		r.add_child(rbtn)


func _refresh_sessions_ui() -> void:
	_populate_sessions_container(_sessions_list_box)
	_populate_sessions_container(_lobby_sessions_box)
	if _sessions_btn != null:
		_sessions_btn.text = "📂 Sessions (%d)" % _saved_sessions.size() if not _saved_sessions.is_empty() else "📂 Sessions"
	if _lobby_tab_sessions != null:
		_lobby_tab_sessions.text = "📂 Sessions sauvegardées (%d)" % _saved_sessions.size()


func _build_lobby(root: Control) -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "LobbyOverlay"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.05, 0.09, 0.52)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	_lobby = backdrop

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var modal := _panel()
	modal.custom_minimum_size = Vector2(920, 620)
	modal.add_theme_stylebox_override("panel", _style(Color(0.045, 0.072, 0.118, 0.94), CYAN, 16.0))
	center.add_child(modal)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	modal.add_child(vbox)

	# en-tête du lobby
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	vbox.add_child(hrow)
	var hcol := VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", 2)
	hcol.add_child(_label("MARÉE v3 — Simulateur d'Évacuation 3D", 19, CYAN))
	hcol.add_child(_label("Choisissez un lieu, lancez la simulation, puis cliquez un personnage ou déclenchez une crise.", 12, DIM))
	hrow.add_child(hcol)
	_lobby_status_lbl = _label("Mode Démo hors-ligne prêt", 12, Color("#a5f3fc"))
	hrow.add_child(_lobby_status_lbl)
	var close_btn := _button("✕ Fermer")
	close_btn.pressed.connect(func(): set_lobby_visible(false))
	hrow.add_child(close_btn)

	# onglets Lobby : Lieux (4) | Sessions sauvegardées
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	vbox.add_child(tabs)
	_lobby_tab_worlds = _button("🏛 Lieux (4)", true)
	_lobby_tab_worlds.set_pressed_no_signal(true)
	_lobby_tab_worlds.pressed.connect(func(): _set_lobby_tab("worlds"))
	tabs.add_child(_lobby_tab_worlds)
	_lobby_tab_sessions = _button("📂 Sessions sauvegardées (0)", true)
	_lobby_tab_sessions.pressed.connect(func(): _set_lobby_tab("sessions"))
	tabs.add_child(_lobby_tab_sessions)

	# onglet 1 : grille 2 colonnes des cartes mondes (défilable pour 5+ mondes)
	_lobby_worlds_wrap = VBoxContainer.new()
	_lobby_worlds_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_lobby_worlds_wrap)
	var wscroll := ScrollContainer.new()
	wscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lobby_worlds_wrap.add_child(wscroll)
	_lobby_grid = GridContainer.new()
	_lobby_grid.columns = 2
	_lobby_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_grid.add_theme_constant_override("h_separation", 14)
	_lobby_grid.add_theme_constant_override("v_separation", 14)
	wscroll.add_child(_lobby_grid)

	# onglet 2 : sessions sauvegardées dans le Lobby
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.visible = false
	vbox.add_child(lscroll)
	_lobby_sessions_wrap = lscroll
	_lobby_sessions_box = VBoxContainer.new()
	_lobby_sessions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_sessions_box.add_theme_constant_override("separation", 8)
	lscroll.add_child(_lobby_sessions_box)

	# pied de page : sélecteur rapide (compatibilité WS switch_world)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	vbox.add_child(foot)
	foot.add_child(_label("Sélection rapide :", 11, DIM))
	_world_pick = _dropdown(150)
	foot.add_child(_world_pick)
	_level_pick = _dropdown(65)
	foot.add_child(_level_pick)
	_policy_pick = _dropdown(105)
	foot.add_child(_policy_pick)
	_switch_btn = _button("Switch")
	_switch_btn.pressed.connect(_on_switch_pressed)
	_switch_btn.disabled = true
	foot.add_child(_switch_btn)
	_world_pick.item_selected.connect(_on_world_picked)
	var fsp := Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)
	foot.add_child(_label("Glisser: Déplacer · Clic droit: Orbite 360° · F: Suivre", 11, DIM))


func _set_lobby_tab(tab: String) -> void:
	var show_sessions := (tab == "sessions")
	if _lobby_worlds_wrap != null:
		_lobby_worlds_wrap.visible = not show_sessions
	if _lobby_sessions_wrap != null:
		_lobby_sessions_wrap.visible = show_sessions
	if _lobby_tab_worlds != null:
		_lobby_tab_worlds.set_pressed_no_signal(not show_sessions)
	if _lobby_tab_sessions != null:
		_lobby_tab_sessions.set_pressed_no_signal(show_sessions)
	if show_sessions:
		_refresh_sessions_ui()
		if not _demo and _live_or_open():
			_send({"type": "list_sessions"}, true)


func set_lobby_visible(vis: bool) -> void:
	if _lobby != null:
		_lobby.visible = vis
		if vis:
			if OS.get_environment("MAREE_DEMO") != "1" and _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and Time.get_ticks_msec() - _last_reconnect_ms > 2000:
				_demo = false
				_connect_ws()
			_refresh_lobby()


func _merged_lobby_worlds() -> Array:
	var preferred := ["immeuble_aubel", "mall_aubel", "museum_aubel", "station_aubel", "conference_aubel"]
	var by_id: Dictionary = {}
	for wid in _local_worlds:
		var lw: Dictionary = _local_worlds[wid]
		by_id[wid] = {
			"id": wid,
			"levels": lw["levels"],
			"exits": lw["exits"],
			"spaces": lw["spaces"],
			"dims": lw["dims"],
			"live": false,
		}
	for w in _available_worlds:
		if typeof(w) != TYPE_DICTIONARY:
			continue
		var wd: Dictionary = w
		var wid := _s(wd, "id")
		if wid.is_empty() or wid == "hall_3":
			continue
		var entry: Dictionary = by_id.get(wid, {"id": wid, "levels": ["L0"], "exits": [], "spaces": 0, "dims": "—"})
		if typeof(wd.get("levels")) == TYPE_ARRAY and not (wd["levels"] as Array).is_empty():
			entry["levels"] = wd["levels"]
		if wd.has("title"):
			entry["title"] = str(wd["title"])
		if wd.has("description"):
			entry["description"] = str(wd["description"])
		if typeof(wd.get("dimensions")) == TYPE_ARRAY and (wd["dimensions"] as Array).size() >= 2:
			var dm: Array = wd["dimensions"]
			entry["dims"] = "%d×%d m" % [int(round(float(dm[0]))), int(round(float(dm[1])))]
		if typeof(wd.get("exits")) == TYPE_ARRAY and not (wd["exits"] as Array).is_empty():
			entry["exits"] = wd["exits"]
		if typeof(wd.get("spaces")) == TYPE_ARRAY and not (wd["spaces"] as Array).is_empty():
			entry["spaces"] = (wd["spaces"] as Array).size()
		entry["live"] = _live_or_open() and ("switch_world" in _caps)
		by_id[wid] = entry
	var out: Array = []
	for pid in preferred:
		if by_id.has(pid):
			out.append(by_id[pid])
	for k in by_id:
		if not (str(k) in preferred):
			out.append(by_id[k])
	return out


func _refresh_lobby() -> void:
	if _lobby_grid == null:
		return
	for c in _lobby_grid.get_children():
		c.queue_free()
	_lobby_cards.clear()
	var worlds := _merged_lobby_worlds()
	var is_live := _live_or_open() and ("switch_world" in _caps)
	if _lobby_status_lbl != null:
		_lobby_status_lbl.text = "● Serveur Live connecté" if is_live else "○ Hors-ligne · Démo 60 agents"
		_lobby_status_lbl.add_theme_color_override("font_color", GREEN if is_live else Color("#a5f3fc"))
	if _lobby_btn != null:
		_lobby_btn.text = "Mondes (%d)" % maxi(worlds.size(), 1)
	if _lobby_tab_worlds != null:
		_lobby_tab_worlds.text = "🏛 Lieux (%d)" % maxi(worlds.size(), 1)
	for w in worlds:
		var wid := str(w["id"])
		var meta: Dictionary = WORLD_META.get(wid, {})
		var title := _s(w, "title", _s(meta, "title", wid.capitalize().replace("_", " ")))
		var badge_txt := _s(meta, "badge", "MODULAIRE")
		var desc := _s(w, "description", _s(meta, "desc", "Environnement architectural MARÉE v3."))
		var accent := Color(_s(meta, "accent", "#38bdf8"))
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var is_active := (wid == _world_id)
		card.add_theme_stylebox_override("panel", _style(Color(0.07, 0.105, 0.165, 0.95), accent if is_active else SLATE, 12.0))
		_lobby_grid.add_child(card)
		var cb := VBoxContainer.new()
		cb.add_theme_constant_override("separation", 6)
		card.add_child(cb)
		# Barre d'identité couleur distincte en haut de chaque carte monde
		var color_bar := ColorRect.new()
		color_bar.color = accent
		color_bar.custom_minimum_size = Vector2(0, 5)
		color_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.add_child(color_bar)
		var top_r := HBoxContainer.new()
		cb.add_child(top_r)
		var tlbl := _label(title, 15, INK)
		tlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_r.add_child(tlbl)
		var bp := PanelContainer.new()
		bp.add_theme_stylebox_override("panel", _style(Color(accent.r, accent.g, accent.b, 0.18), accent, 4.0))
		bp.add_child(_label(badge_txt, 10, accent))
		top_r.add_child(bp)
		var dlbl := _label(desc, 11, DIM)
		dlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dlbl.custom_minimum_size = Vector2(360, 0)
		cb.add_child(dlbl)
		var ex_arr: Array = w.get("exits", [])
		var ex_str := " · ".join(ex_arr.map(func(x): return str(x))) if not ex_arr.is_empty() else "A · B · C"
		var sp_n := int(w.get("spaces", 0))
		var ex_n := maxi(ex_arr.size(), 3)
		var info_txt := "%d sorties (%s) · %s · %d zones" % [ex_n, ex_str, str(w.get("dims", "—")), sp_n]
		cb.add_child(_label(info_txt, 11, Color("#cbd5e1")))
		var ctrl_r := HBoxContainer.new()
		ctrl_r.add_theme_constant_override("separation", 6)
		cb.add_child(ctrl_r)
		var lv_opt := _dropdown(62)
		var lvs: Array = w.get("levels", ["L0"])
		if lvs.is_empty():
			lvs = ["L0"]
		for l in lvs:
			lv_opt.add_item(str(l))
		ctrl_r.add_child(lv_opt)
		var pol_opt := _dropdown(88)
		for p in ["rules", "hybrid", "llm"]:
			pol_opt.add_item(p)
		ctrl_r.add_child(pol_opt)
		var spc := Control.new()
		spc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctrl_r.add_child(spc)
		var lbtn := _button("Lancer →")
		lbtn.add_theme_stylebox_override("normal", _style(Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.96), accent, 8.0))
		lbtn.add_theme_color_override("font_color", Color("#ffffff"))
		lbtn.pressed.connect(_launch_from_lobby.bind(wid))
		ctrl_r.add_child(lbtn)
		_lobby_cards[wid] = {"level_opt": lv_opt, "policy_opt": pol_opt, "launch_btn": lbtn}


func _launch_from_lobby(wid: String) -> void:
	var lvl := "L0"
	var pol := "rules"
	if _lobby_cards.has(wid):
		var c: Dictionary = _lobby_cards[wid]
		var lo: OptionButton = c["level_opt"]
		var po: OptionButton = c["policy_opt"]
		if lo.selected >= 0 and lo.item_count > 0:
			lvl = lo.get_item_text(lo.selected)
		if po.selected >= 0 and po.item_count > 0:
			pol = po.get_item_text(po.selected)
	set_lobby_visible(false)
	if _live_or_open() and ("switch_world" in _caps):
		_demo = false
		_pending_launch.clear()
		request_switch_world(wid, lvl, pol)
		return
	if OS.get_environment("MAREE_DEMO") == "1":
		_launch_demo_world(wid, lvl)
		return
	var st := _ws.get_ready_state()
	var err := OK
	if st == WebSocketPeer.STATE_CLOSED or st == WebSocketPeer.STATE_CLOSING:
		err = _connect_ws()
	if err == OK:
		_demo = false
		_pending_launch = {
			"world": wid,
			"level": lvl,
			"policy": pol,
			"deadline_ms": Time.get_ticks_msec() + 1800,
		}
		_show_toast("Connexion au serveur live…", 2.0)
	else:
		_pending_launch.clear()
		_launch_demo_world(wid, lvl)


func _toggle_drawer() -> void:
	_drawer.visible = not _drawer.visible
	_drawer_toggle.text = "▾ Crise" if _drawer.visible else "⚡ Crise"


func _toggle_help(force: Variant = null) -> void:
	if _help_panel == null:
		return
	var next_vis := not _help_panel.visible if force == null else bool(force)
	_help_panel.visible = next_vis
	if _help_btn != null:
		_help_btn.set_pressed_no_signal(next_vis)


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


func _refresh_llm_badge() -> void:
	if _llm_badge == null or _llm_badge_lbl == null:
		return
	if _llm_live_count > 0 and _llm_fallback_count == 0:
		_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.04, 0.24, 0.14, 0.94), GREEN, 5.0))
		_llm_badge_lbl.add_theme_color_override("font_color", Color("#bbf7d0"))
		_llm_badge_lbl.text = "● IA LLM active (%d)" % _llm_live_count
	elif _policy in ["llm", "hybrid"] and _llm_fallback_count > 0 and _llm_live_count == 0:
		_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.30, 0.18, 0.03, 0.94), WARN, 5.0))
		_llm_badge_lbl.add_theme_color_override("font_color", Color("#fde68a"))
		_llm_badge_lbl.text = "⚠ Repli Règles (LLM 8081 hors-ligne · %d)" % _llm_fallback_count
	elif _llm_live_count > 0 and _llm_fallback_count > 0:
		if _llm_fallback_count > _llm_live_count:
			_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.30, 0.18, 0.03, 0.94), WARN, 5.0))
			_llm_badge_lbl.add_theme_color_override("font_color", Color("#fde68a"))
			_llm_badge_lbl.text = "⚠ Repli Règles (LLM 8081 hors-ligne · %d/%d)" % [_llm_fallback_count, _llm_live_count + _llm_fallback_count]
		else:
			_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.04, 0.24, 0.14, 0.94), GREEN, 5.0))
			_llm_badge_lbl.add_theme_color_override("font_color", Color("#bbf7d0"))
			_llm_badge_lbl.text = "● IA LLM active (%d · repli %d)" % [_llm_live_count, _llm_fallback_count]
	elif _policy in ["llm", "hybrid"]:
		_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.06, 0.16, 0.24, 0.92), CYAN, 5.0))
		_llm_badge_lbl.add_theme_color_override("font_color", Color("#a5f3fc"))
		_llm_badge_lbl.text = "IA %s (en attente)" % _policy
	else:
		_llm_badge.add_theme_stylebox_override("panel", _style(Color(0.08, 0.12, 0.18, 0.90), SLATE, 5.0))
		_llm_badge_lbl.add_theme_color_override("font_color", DIM)
		_llm_badge_lbl.text = "⚙ Démo" if _demo else "⚙ Règles"


func _update_hud(now: float) -> void:
	_status_lbl.text = (_status + " · PAUSE") if _paused else _status
	_refresh_llm_badge()
	var alive := _actors.size() - _count_evacuated()
	var tot := maxi(_total_agents, _actors.size())
	var secs := int(_tick * 2)
	var time_str := "t %d · %d:%02d" % [_tick, secs / 60, secs % 60]
	_stats_lbl.text = "%s · évacués %d/%d" % [time_str, _evacuated, tot]
	if _dock_tick_lbl != null:
		_dock_tick_lbl.text = time_str
	if _compass_btn != null:
		_compass_btn.text = "🧭 %s · Reset" % _compass_cardinal(_yaw)
	# KPI en langage naturel : Évacués (I3), Densité (I5), Accord foule (I1), Erreur sortie (I6)
	if _kpi_vals.has("I3"):
		var lbl_i3: Label = _kpi_vals["I3"]
		if _ind.has("I3"):
			var pct: float = float(_ind["I3"])
			if pct <= 1.0:
				pct *= 100.0
			lbl_i3.text = "%d/%d (%.0f%%)" % [_evacuated, tot, pct]
		else:
			lbl_i3.text = "%d/%d" % [_evacuated, tot]
	if _kpi_vals.has("I5"):
		var lbl_i5: Label = _kpi_vals["I5"]
		lbl_i5.text = "%.1f p/m²" % float(_ind["I5"]) if _ind.has("I5") else "—"
	if _kpi_vals.has("I1"):
		var lbl_i1: Label = _kpi_vals["I1"]
		if _ind.has("I1"):
			var c_val: float = float(_ind["I1"])
			lbl_i1.text = "%.0f %%" % (c_val * 100.0 if c_val <= 1.0 else c_val)
		else:
			lbl_i1.text = "—"
	if _kpi_vals.has("I6"):
		var lbl_i6: Label = _kpi_vals["I6"]
		if _ind.has("I6"):
			var e_val: float = float(_ind["I6"])
			lbl_i6.text = "%.0f %%" % (e_val * 100.0 if e_val <= 1.0 else e_val)
		else:
			lbl_i6.text = "—"
	_notes_lbl.text = "\n".join(_notes)
	# toast de confirmation (sauvegarde / redémarrage)
	if _toast_panel != null:
		var rem := _toast_until - now
		if not _toast_text.is_empty() and rem > 0.0:
			_toast_lbl.text = _toast_text
			_toast_panel.modulate.a = clampf(rem / 0.8, 0.0, 1.0)
		else:
			_toast_panel.modulate.a = 0.0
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
