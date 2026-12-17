class_name MareeVfxOverlay
extends RefCounted
## Effets 3D (dangers multi-couches feu/fumée, réticule de placement, ondes de parole,
## marqueur de clic) et surcouche de perception de l'agent sélectionné.

const HazardsScript = preload("res://scripts/v3/vfx_hazards.gd")

const HEARING_R: float = 8.0
const WARN: Color = Color("#fbbf24")
const FIRE_RETICLE: Color = Color(1.0, 0.36, 0.12, 0.82)
const SMOKE_RETICLE: Color = Color(0.55, 0.72, 0.86, 0.78)

var fx_root: Node3D
var hazards_fx: HazardsScript = HazardsScript.new()
var smoke_fx: Node3D
var smoke_cells: Dictionary = {}
var waves: Array = []
var speech_links: Array = []
var click_marker: MeshInstance3D
var placement_reticle: MeshInstance3D
var reticle_mat: StandardMaterial3D
var overlay: MeshInstance3D
var overlay_mesh: ImmediateMesh = ImmediateMesh.new()
var overlay_drawn: bool = false
var perception: MeshInstance3D
var callout: Label3D


func setup(root_node: Node3D) -> void:
	fx_root = root_node
	hazards_fx.setup(root_node)
	_build_overlay_nodes()


func clear_all() -> void:
	speech_links.clear()
	for w in waves:
		var wn: MeshInstance3D = w.get("node")
		if wn != null:
			wn.mesh = null
			wn.queue_free()
	waves.clear()
	clear_smoke_fx()
	clear_cells()
	if overlay_drawn:
		overlay_mesh.clear_surfaces()
		overlay_drawn = false
	if perception != null:
		perception.visible = false
	if callout != null:
		callout.visible = false
	if click_marker != null:
		click_marker.visible = false
	if placement_reticle != null:
		placement_reticle.visible = false


func clear_smoke_fx() -> void:
	hazards_fx.clear_all()
	smoke_fx = null


func clear_cells() -> void:
	for key in smoke_cells.keys():
		var mi: MeshInstance3D = smoke_cells[key]
		if mi != null and is_instance_valid(mi):
			mi.mesh = null
			mi.queue_free()
	smoke_cells.clear()


func set_hazard(
	hid: String,
	kind: String,
	pos: Vector2,
	radius: float,
	intensity: float,
	elev: float,
) -> void:
	hazards_fx.set_hazard(hid, kind, pos, radius, intensity, elev)
	smoke_fx = hazards_fx.first_root()


func sync_hazards(hazards_map: Dictionary, default_elev: float) -> void:
	hazards_fx.sync_hazards(hazards_map, default_elev)
	smoke_fx = hazards_fx.first_root()


func set_smoke(pos: Vector2, radius: float, elev: float) -> void:
	set_hazard("smoke_0", "smoke", pos, radius, 1.0, elev)


func sync_cells(cells_map: Dictionary, elev_of_fn: Callable) -> void:
	if fx_root == null:
		return
	var wanted: Dictionary = {}
	for lv in cells_map:
		var arr: Variant = cells_map[lv]
		if typeof(arr) != TYPE_ARRAY:
			continue
		var elev: float = 0.0
		if elev_of_fn != null:
			var ev: Variant = elev_of_fn.call(lv)
			if ev != null:
				elev = float(ev)
		for c in arr:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var dens: float = clampf(float(c.get("density", 0.0)), 0.0, 1.0)
			if dens <= 0.0:
				continue
			var x: float = float(c.get("x", 0.0))
			var y: float = float(c.get("y", 0.0))
			var key: String = "%s|%d|%d" % [lv, int(round(x * 4.0)), int(round(y * 4.0))]
			var mi: MeshInstance3D = smoke_cells.get(key, null)
			if mi == null or not is_instance_valid(mi):
				mi = _build_cell_mesh(dens)
				smoke_cells[key] = mi
				fx_root.add_child(mi)
			mi.position = Vector3(x, elev + 0.5 * _cell_height(dens), y)
			var s: float = 0.8 + 1.6 * dens
			mi.scale = Vector3(s, 1.0, s)
			var a: float = clampf(0.22 + 0.60 * dens, 0.0, 0.85)
			var shade: float = 0.68 + 0.18 * dens
			mi.material_override.albedo_color = Color(shade, shade + 0.04, shade + 0.10, a)
			mi.visible = true
			wanted[key] = true
	var stale: Array = smoke_cells.keys().duplicate()
	for key in stale:
		if not wanted.has(key):
			var mi: MeshInstance3D = smoke_cells[key]
			if mi != null and is_instance_valid(mi):
				mi.mesh = null
				mi.queue_free()
			smoke_cells.erase(key)


func _cell_height(dens: float) -> float:
	return clampf(1.6 + 2.6 * dens, 1.6, 4.2)


func _build_cell_mesh(dens: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.height = _cell_height(dens)
	cm.radius = 1.0
	cm.radial_segments = 16
	cm.rings = 2
	mi.mesh = cm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	m.albedo_color = Color(0.72, 0.76, 0.84, 0.5)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func update_placement_reticle(active: bool, pos: Vector3, radius: float, kind: String) -> void:
	if placement_reticle == null:
		return
	placement_reticle.visible = active
	if not active:
		return
	var r: float = clampf(radius, 2.0, 35.0)
	placement_reticle.position = Vector3(pos.x, pos.y + 0.06, pos.z)
	placement_reticle.scale = Vector3(r, 0.05, r)
	if reticle_mat != null:
		reticle_mat.albedo_color = FIRE_RETICLE if kind == "fire" else SMOKE_RETICLE


func spawn_wave(pos: Vector3) -> void:
	if fx_root == null:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 32
	mi.mesh = tm
	var m: StandardMaterial3D = _unshaded(Color(0.13, 0.83, 0.93, 0.42))
	mi.material_override = m
	mi.position = pos + Vector3(0.0, 0.08, 0.0)
	mi.scale = Vector3(0.25, 0.04, 0.25)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(mi)
	waves.append({"node": mi, "mat": m, "t": 0.0})


func record_speech(
	emitter_aid: String, receivers: Array, actors: Dictionary, now: float
) -> void:
	var src: Node3D = actors.get(emitter_aid)
	if src == null:
		return
	spawn_wave(src.position)
	var recv: Array = receivers.duplicate()
	if recv.is_empty():
		var near: Array = []
		for k in actors:
			var o: Node3D = actors[k]
			var is_evac: bool = bool(o.get("evacuated"))
			if str(k) != emitter_aid and not is_evac:
				var d: float = o.position.distance_to(src.position)
				if d < HEARING_R:
					near.append([d, str(k)])
		near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for i in range(mini(3, near.size())):
			recv.append(near[i][1])
	for r in recv:
		speech_links.append({"from": emitter_aid, "to": str(r), "t": now})
	while speech_links.size() > 80:
		speech_links.pop_front()


func set_click_marker(pos: Vector3) -> void:
	if click_marker != null:
		click_marker.position = pos
		click_marker.visible = true


func hide_click_marker() -> void:
	if click_marker != null:
		click_marker.visible = false


func update_fx(delta: float, now: float, _smoke: Dictionary = {}) -> void:
	for w in waves.duplicate():
		w["t"] = float(w["t"]) + delta
		var k: float = float(w["t"]) / 0.95
		var mi: MeshInstance3D = w["node"]
		if k >= 1.0:
			mi.mesh = null
			mi.queue_free()
			waves.erase(w)
			continue
		var r: float = 0.25 + k * 0.80
		mi.scale = Vector3(r, 0.04, r)
		(w["mat"] as StandardMaterial3D).albedo_color = Color(
			0.13, 0.83, 0.93, 0.42 * (1.0 - k)
		)
	hazards_fx.update(now)
	if click_marker != null and click_marker.visible:
		click_marker.scale = Vector3.ONE * (1.0 + 0.12 * sin(now * 5.0))


func update_overlay(
	now: float,
	selected: String,
	actors: Dictionary,
	agents: Dictionary,
	exit_center: Dictionary,
	belief_color_fn: Callable,
	state_label_fn: Callable,
) -> void:
	if overlay_drawn:
		overlay_mesh.clear_surfaces()
		overlay_drawn = false
	var a: Node3D = actors.get(selected)
	if a == null or bool(a.get("evacuated")) or not a.visible:
		if perception != null:
			perception.visible = false
		if callout != null:
			callout.visible = false
		return
	var e: Dictionary = agents.get(selected, {})
	var pos: Vector3 = a.position
	perception.visible = true
	perception.position = pos + Vector3(0.0, 0.03, 0.0)
	perception.scale = Vector3(HEARING_R, 1.0, HEARING_R)
	callout.visible = true
	callout.text = "%s · %s" % [selected, str(state_label_fn.call(selected))]
	callout.position = pos + Vector3(0.0, 2.15, 0.0)
	callout.modulate = Color("#fecaca") if bool(a.get("threatened")) else Color("#e0f2fe")
	overlay_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	_draw_hearing_circle(pos)
	_draw_belief_path(pos, e, exit_center, belief_color_fn, now)
	_draw_speech_arcs(selected, actors, now)
	overlay_mesh.surface_end()
	overlay_drawn = true


func _build_overlay_nodes() -> void:
	click_marker = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.3
	tm.outer_radius = 0.38
	click_marker.mesh = tm
	click_marker.material_override = _unshaded(Color(WARN.r, WARN.g, WARN.b, 0.9))
	click_marker.scale = Vector3(1.0, 0.2, 1.0)
	click_marker.visible = false
	fx_root.add_child(click_marker)
	placement_reticle = MeshInstance3D.new()
	var rt: TorusMesh = TorusMesh.new()
	rt.inner_radius = 0.96
	rt.outer_radius = 1.0
	rt.rings = 48
	placement_reticle.mesh = rt
	reticle_mat = _unshaded(FIRE_RETICLE)
	placement_reticle.material_override = reticle_mat
	placement_reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	placement_reticle.visible = false
	fx_root.add_child(placement_reticle)
	overlay = MeshInstance3D.new()
	overlay.mesh = overlay_mesh
	var om: StandardMaterial3D = StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.vertex_color_use_as_albedo = true
	om.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	om.no_depth_test = true
	overlay.material_override = om
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.extra_cull_margin = 1000.0
	fx_root.add_child(overlay)
	perception = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.02
	cm.radial_segments = 48
	cm.rings = 1
	perception.mesh = cm
	perception.material_override = _unshaded(Color(0.13, 0.83, 0.93, 0.10))
	perception.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	perception.visible = false
	fx_root.add_child(perception)
	callout = Label3D.new()
	callout.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	callout.font_size = 24
	callout.fixed_size = false
	callout.pixel_size = 0.0045
	callout.outline_size = 6
	callout.outline_modulate = Color(0.02, 0.04, 0.08, 0.95)
	callout.modulate = Color("#e0f2fe")
	callout.no_depth_test = true
	callout.render_priority = 8
	callout.visible = false
	fx_root.add_child(callout)


func _draw_hearing_circle(pos: Vector3) -> void:
	var seg: int = 72
	var rc: Color = Color(0.13, 0.83, 0.93, 0.85)
	for i in range(seg):
		var a0: float = TAU * i / seg
		var a1: float = TAU * (i + 1) / seg
		overlay_mesh.surface_set_color(rc)
		overlay_mesh.surface_add_vertex(pos + Vector3(cos(a0), 0.05, sin(a0)) * HEARING_R)
		overlay_mesh.surface_set_color(rc)
		overlay_mesh.surface_add_vertex(pos + Vector3(cos(a1), 0.05, sin(a1)) * HEARING_R)


func _draw_belief_path(
	pos: Vector3, e: Dictionary, exit_center: Dictionary, belief_color_fn: Callable, now: float
) -> void:
	var bel: String = str(e.get("belief", ""))
	if not exit_center.has(bel):
		return
	var tgt: Vector3 = exit_center[bel]
	var col: Color = belief_color_fn.call(bel) as Color
	col.a = 0.95
	var start: Vector3 = pos + Vector3(0.0, 0.12, 0.0)
	var end: Vector3 = tgt + Vector3(0.0, 0.12, 0.0)
	var total: float = start.distance_to(end)
	var dir: Vector3 = (end - start).normalized()
	var d: float = fmod(now * 1.5, 0.9)
	while d < total:
		var d2: float = minf(d + 0.5, total)
		overlay_mesh.surface_set_color(col)
		overlay_mesh.surface_add_vertex(start + dir * d)
		overlay_mesh.surface_set_color(col)
		overlay_mesh.surface_add_vertex(start + dir * d2)
		d += 0.9


func _draw_speech_arcs(selected: String, actors: Dictionary, now: float) -> void:
	for l in speech_links:
		if now - float(l["t"]) > 9.0:
			continue
		if l["from"] != selected and l["to"] != selected:
			continue
		var s_a: Node3D = actors.get(l["from"])
		var s_b: Node3D = actors.get(l["to"])
		if s_a == null or s_b == null:
			continue
		var fade: float = 1.0 - (now - float(l["t"])) / 9.0
		var ac: Color = Color(0.13, 0.83, 0.93, 0.25 + 0.7 * fade)
		var p0: Vector3 = s_a.position + Vector3(0.0, 1.7, 0.0)
		var p1: Vector3 = s_b.position + Vector3(0.0, 1.7, 0.0)
		var lift: float = 0.6 + p0.distance_to(p1) * 0.25
		var prev: Vector3 = p0
		for i in range(1, 17):
			var t: float = i / 16.0
			var pt: Vector3 = p0.lerp(p1, t) + Vector3(0.0, sin(t * PI) * lift, 0.0)
			overlay_mesh.surface_set_color(ac)
			overlay_mesh.surface_add_vertex(prev)
			overlay_mesh.surface_set_color(ac)
			overlay_mesh.surface_add_vertex(pt)
			prev = pt


func _unshaded(c: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
