class_name MareeCameraRig
extends RefCounted
## Contrôleur de caméra 3D (orbite 360°, pan Google Maps, zoom, follow-cam anti-clipping)
## et coupe architecturale pleine hauteur (murs toujours à 1.0×, jamais écrasés).

signal scene_clicked(screen_pos: Vector2)
signal mouse_hovered(screen_pos: Vector2)
signal follow_changed(following: bool)
signal floor_mode_changed(mode: String)
signal follow_toggle_requested()
signal pause_toggle_requested()
signal escape_pressed()

var cam: Camera3D
var cam_mode: String = "free"
var floor_mode: String = "cut"
var bounds: Rect2 = Rect2(0, 0, 50, 34)
var sim_elev: float = 0.0
var total_height: float = 4.5
var follow_obstacles: Array = []

var target: Vector3 = Vector3(24.0, 0.0, 16.0)
var dist: float = 38.0
var yaw: float = 0.12
var pitch: float = 0.62
var d_target: Vector3 = Vector3(24.0, 0.0, 16.0)
var d_dist: float = 38.0
var d_yaw: float = 0.12
var d_pitch: float = 0.62
var follow_off: float = 0.45
var follow_yaw: float = 0.45
var follow_pitch: float = 0.48

var _lmb: bool = false
var _lmb_press_pos: Vector2 = Vector2.ZERO
var _lmb_dragged: bool = false
var _rmb: bool = false
var _mmb: bool = false


func setup(parent: Node3D) -> Camera3D:
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.fov = 52.0
	cam.near = 0.18
	cam.far = 900.0
	cam.current = true
	parent.add_child(cam)
	apply_now()
	return cam


func set_world_bounds(
	new_bounds: Rect2,
	new_sim_elev: float,
	obstacles: Array = [],
	building_h: float = 4.5,
) -> void:
	bounds = new_bounds
	sim_elev = new_sim_elev
	follow_obstacles = obstacles
	total_height = maxf(building_h, 4.0)


func frame_overview() -> void:
	var c: Vector2 = bounds.get_center()
	var span: float = maxf(bounds.size.x, bounds.size.y)
	var is_tall: bool = total_height > 9.0
	var aim_y: float = total_height * 0.42 if is_tall else (sim_elev * 0.45 + 0.8)
	d_target = Vector3(c.x, aim_y, c.y)
	var wanted_d: float = maxf(span * 0.72, total_height * 2.35) if is_tall else (span * 0.72)
	d_dist = clampf(wanted_d, 14.0, 260.0)
	d_yaw = 0.24 if is_tall else 0.16
	d_pitch = 0.48 if is_tall else 0.62
	cam_mode = "free"


func apply_now() -> void:
	target = d_target
	dist = d_dist
	yaw = d_yaw
	pitch = d_pitch
	_place_camera()


func reset_view() -> void:
	release_follow()
	frame_overview()


func set_camera_mode(mode: String, focus_actor: Node3D = null) -> void:
	match mode:
		"overview":
			release_follow()
			frame_overview()
			apply_now()
		"followup":
			if focus_actor != null:
				follow_actor(focus_actor)
			apply_now()
		"closeup":
			cam_mode = "free"
			if focus_actor != null:
				d_target = focus_actor.position + Vector3(0.0, 1.0, 0.0)
			d_dist = 3.6
			d_pitch = 0.42
			d_yaw = 0.6
			apply_now()


func follow_actor(actor: Node3D) -> void:
	if actor == null:
		return
	var a_yaw: float = float(actor.get("yaw")) if actor.get("yaw") != null else 0.0
	cam_mode = "follow"
	d_dist = 5.2
	follow_yaw = a_yaw + PI + 0.45
	follow_pitch = 0.50
	d_yaw = follow_yaw
	d_pitch = follow_pitch
	follow_off = 0.45
	follow_changed.emit(true)


func release_follow() -> void:
	if cam_mode == "follow":
		cam_mode = "free"
		d_dist = clampf(d_dist * 3.0, 14.0, 90.0)
		d_pitch = clampf(d_pitch, 0.45, 0.85)
	follow_changed.emit(false)


func update(delta: float, viewport: Viewport, tracked: Node3D) -> void:
	if cam == null:
		return
	if cam_mode == "free" and viewport != null and viewport.gui_get_focus_owner() == null:
		var mv: Vector2 = Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			mv.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			mv.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			mv.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			mv.x += 1.0
		if mv != Vector2.ZERO:
			_pan(mv.normalized() * delta * d_dist * 0.7)
	if cam_mode == "follow":
		if tracked == null or not tracked.visible:
			release_follow()
		else:
			d_target = tracked.position + Vector3(0.0, 1.35, 0.0)
			d_dist = clampf(d_dist, 3.0, 11.5)
			d_yaw = follow_yaw
			d_pitch = clampf(follow_pitch, 0.26, 1.38)
	var k: float = 1.0 - exp(-delta * 7.0)
	target = target.lerp(d_target, k)
	dist = lerpf(dist, d_dist, k)
	yaw = lerp_angle(yaw, d_yaw, k)
	pitch = lerpf(pitch, d_pitch, k)
	_place_camera()


func handle_input(event: InputEvent, viewport: Viewport) -> void:
	if cam == null:
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
	elif event is InputEventKey:
		_handle_key(event as InputEventKey, viewport)


func compass_cardinal() -> String:
	var deg: float = fposmod(rad_to_deg(yaw), 360.0)
	var dirs: Array[String] = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
	return dirs[int(round(deg / 45.0)) % 8]


func set_floor_mode(mode: String) -> void:
	floor_mode = mode
	floor_mode_changed.emit(mode)


func apply_floor_mode(
	level_nodes: Dictionary,
	level_order: Array,
	sim_level: String,
	cut_mat: Material,
	actors: Dictionary,
) -> void:
	var sim_idx: int = maxi(level_order.find(sim_level), 0)
	var sel_idx: int = level_order.find(floor_mode)
	for lid in level_nodes:
		var n: Dictionary = level_nodes[lid]
		var root: Node3D = n["root"]
		var walls: Node3D = n["walls"]
		var shell: Node3D = n.get("shell")
		var roof: Node3D = n.get("roof")
		var ceiling: Node3D = n.get("ceiling")
		var furn: Node3D = n.get("furn")
		var floors: Array = n.get("floors", [])
		var labels: Array = n.get("labels", [])
		var idx: int = level_order.find(lid)
		var vis: bool = true
		var ghost_upper: bool = false
		if floor_mode == "cut":
			vis = true
			ghost_upper = idx > sim_idx
		else:
			vis = idx <= maxi(sel_idx, 0)
			ghost_upper = false
		root.visible = vis
		walls.visible = not ghost_upper
		walls.scale = Vector3.ONE
		if shell != null:
			shell.visible = ghost_upper
		if roof != null:
			roof.visible = false
		if ceiling != null:
			ceiling.visible = false
		if furn != null:
			furn.visible = not ghost_upper
		for fl in floors:
			var mi: MeshInstance3D = fl["mesh"]
			mi.material_override = cut_mat if ghost_upper else fl["mat"]
		for lb in labels:
			(lb as Node3D).visible = not ghost_upper
	for k in actors:
		var a: Node3D = actors[k]
		if bool(a.get("evacuated")):
			a.visible = not bool(a.get("ext_despawned"))
		else:
			var a_lid: String = str(a.get("level_id"))
			a.visible = level_nodes.has(a_lid) and (level_nodes[a_lid]["root"] as Node3D).visible


func _place_camera() -> void:
	if cam == null:
		return
	var cp: float = cos(pitch)
	var dir: Vector3 = Vector3(sin(yaw) * cp, sin(pitch), cos(yaw) * cp)
	var use_dist: float = dist
	if cam_mode == "follow":
		use_dist = _clamped_follow_dist(target, dir, dist)
	var pos: Vector3 = target + dir * use_dist
	if cam_mode == "follow":
		pos.y = maxf(pos.y, target.y + 1.15)
	cam.global_position = pos
	cam.look_at(target, Vector3.UP)


func _clamped_follow_dist(origin: Vector3, dir: Vector3, wanted: float) -> float:
	var best: float = wanted
	for obs in follow_obstacles:
		if obs is AABB:
			var box: AABB = (obs as AABB).grow(0.45)
			var hit: Variant = box.intersects_segment(origin, origin + dir * best)
			if hit is Vector3:
				best = minf(best, maxf(origin.distance_to(hit as Vector3) - 0.35, 2.2))
		elif obs is Rect2:
			var rc: Rect2 = (obs as Rect2).grow(0.45)
			var probe: Vector3 = origin + dir * best
			if rc.has_point(Vector2(probe.x, probe.z)) and probe.y < origin.y + 3.2:
				best = minf(best, 2.8)
	return clampf(best, 2.2, wanted)


func _pan(v: Vector2) -> void:
	var right: Vector3 = Vector3(cos(d_yaw), 0.0, -sin(d_yaw))
	var fwd: Vector3 = Vector3(-sin(d_yaw), 0.0, -cos(d_yaw))
	d_target += right * v.x + fwd * -v.y
	d_target.x = clampf(d_target.x, bounds.position.x - 24.0, bounds.end.x + 24.0)
	d_target.z = clampf(d_target.z, bounds.position.y - 24.0, bounds.end.y + 24.0)


func _orbit_delta(rel: Vector2) -> void:
	if cam_mode == "follow":
		follow_yaw -= rel.x * 0.0065
		follow_pitch = clampf(follow_pitch + rel.y * 0.0055, 0.26, 1.38)
		d_yaw = follow_yaw
		d_pitch = follow_pitch
	else:
		d_yaw -= rel.x * 0.0065
		d_pitch = clampf(d_pitch + rel.y * 0.0055, 0.18, 1.46)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	var min_d: float = 3.0 if cam_mode == "follow" else 2.6
	var max_d: float = 11.5 if cam_mode == "follow" else 280.0
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				d_dist = clampf(d_dist * 0.88, min_d, max_d)
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				d_dist = clampf(d_dist * 1.14, min_d, max_d)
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
					scene_clicked.emit(mb.position)
				_lmb = false
				_lmb_dragged = false


func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	mouse_hovered.emit(mm.position)
	if _lmb:
		if not _lmb_dragged and mm.position.distance_to(_lmb_press_pos) > 5.0:
			_lmb_dragged = true
		if _lmb_dragged:
			if mm.ctrl_pressed:
				_orbit_delta(mm.relative)
			elif cam_mode == "free":
				_pan(Vector2(-mm.relative.x, -mm.relative.y) * d_dist * 0.0018)
	elif _rmb:
		_orbit_delta(mm.relative)
	elif _mmb and cam_mode == "free":
		_pan(Vector2(-mm.relative.x, -mm.relative.y) * d_dist * 0.0018)


func _handle_key(k: InputEventKey, viewport: Viewport) -> void:
	if not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_1:
			set_floor_mode("L0")
		KEY_2:
			set_floor_mode("L1")
		KEY_3:
			set_floor_mode("L2")
		KEY_4:
			set_floor_mode("L3")
		KEY_C:
			set_floor_mode("cut")
		KEY_F:
			follow_toggle_requested.emit()
		KEY_SPACE:
			if viewport == null or viewport.gui_get_focus_owner() == null:
				pause_toggle_requested.emit()
		KEY_ESCAPE:
			escape_pressed.emit()
		KEY_HOME:
			reset_view()
