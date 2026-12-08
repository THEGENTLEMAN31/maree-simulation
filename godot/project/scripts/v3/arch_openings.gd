extends RefCounted
## Portiques d'issues réalistes (panneau compact 0.48×0.22 m au-dessus du linteau),
## escaliers/escalators architecturaux à marches réelles, marqueurs de foyers
## et bascule d'affichage coupe/étages (SANS écrasement CUT_SCALE des murs).

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")

const WARN := Color("#fbbf24")
const DOOR_H := 2.40

var _mats: MatLib
var _assets: AssetCat


func _init(mats: MatLib, assets: AssetCat) -> void:
	_mats = mats
	_assets = assets


func build_rooftop_crown(parent: Node3D, ob: Rect2, h: float) -> void:
	var slab_mat := _mats.material("concrete")
	var trim_mat := _mats.material("mullion")
	var c := ob.get_center()
	var roof_d := ob.size.y * 0.42
	var roof_z := ob.position.y + roof_d * 0.5
	var rmesh := ArchGeom.box(Vector3(ob.size.x, 0.26, roof_d))
	var rslab := ArchGeom.part(parent, rmesh, slab_mat, Vector3(c.x, h + 0.13, roof_z))
	rslab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ph_w := minf(ob.size.x * 0.22, 10.0)
	var ph_d := minf(roof_d * 0.55, 6.5)
	var ph_m := ArchGeom.box(Vector3(ph_w, 2.4, ph_d))
	ArchGeom.part(parent, ph_m, slab_mat, Vector3(c.x, h + 1.45, roof_z))
	var cap_m := ArchGeom.box(Vector3(ph_w + 0.3, 0.18, ph_d + 0.3))
	ArchGeom.part(parent, cap_m, trim_mat, Vector3(c.x, h + 2.70, roof_z))


func build_exit(
	root: Node3D,
	ex: Dictionary,
	lid: String,
	elev: float,
	centroid: Vector2,
	exit_nodes: Dictionary,
	exit_center: Dictionary
) -> void:
	var eid := ArchGeom.s_get(ex, "id", "?")
	var seg: Array = ex.get("segment", [])
	if seg.size() < 2:
		return
	var p := Vector2(float(seg[0][0]), float(seg[0][1]))
	var q := Vector2(float(seg[1][0]), float(seg[1][1]))
	var mid := (p + q) * 0.5
	var along := (q - p).normalized()
	var nrm := Vector2(-along.y, along.x)
	if (mid + nrm - centroid).length() < (mid - nrm - centroid).length():
		nrm = -nrm
	var rot_y := atan2(-along.y, along.x)
	var mats: Array = []
	var glow := _mats.emissive(Color("#16a34a"), 1.2)
	mats.append(glow)
	var gate := Node3D.new()
	gate.name = "Exit_%s" % eid
	root.add_child(gate)
	var frame_mat := _mats.material("mullion")
	for pt in [p, q]:
		var p2: Vector2 = pt
		var post_b := ArchGeom.box(Vector3(0.18, DOOR_H, 0.34))
		var post := ArchGeom.part(gate, post_b, frame_mat, Vector3(p2.x, DOOR_H * 0.5, p2.y))
		post.rotation.y = rot_y
	gate.add_child(ArchGeom.box_between(p, q, 0.16, 0.36, frame_mat, DOOR_H - 0.08))
	gate.add_child(ArchGeom.box_between(p, q, 0.04, 0.38, glow, DOOR_H - 0.10))
	# Seuil discret côté intérieur
	var strip_mat := _mats.emissive(Color("#22c55e"), 0.45)
	strip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	strip_mat.albedo_color = Color(0.13, 0.77, 0.37, 0.24)
	mats.append(strip_mat)
	var strip_pos := mid - nrm * 0.45
	var strip_end := strip_pos + along * 0.001
	var strip := ArchGeom.box_between(strip_pos, strip_end, 0.015, 0.65, strip_mat, 0.01)
	(strip.mesh as BoxMesh).size = Vector3(p.distance_to(q) * 0.88, 0.015, 0.65)
	strip.rotation.y = rot_y
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(strip)
	# Bloc secours compact 0.48×0.22 m au-dessus du linteau (y = 2.58 m)
	var badge_info := _add_compact_exit_sign(gate, eid, mid, rot_y, frame_mat)
	var c3 := Vector3(mid.x, elev, mid.y)
	exit_center[eid] = c3
	exit_nodes[eid] = {
		"mats": mats,
		"badge_mat": badge_info["mat"],
		"label": badge_info["label"],
		"center": c3,
		"level": lid,
		"width": float(ex.get("width", 2.0)),
		"mid": mid,
		"normal": nrm,
		"along": along,
	}


func _add_compact_exit_sign(
	gate: Node3D,
	eid: String,
	mid: Vector2,
	rot_y: float,
	frame_mat: Material
) -> Dictionary:
	var sign_y := DOOR_H + 0.18
	var housing := ArchGeom.part(
		gate, ArchGeom.box(Vector3(0.56, 0.24, 0.10)), frame_mat, Vector3(mid.x, sign_y, mid.y)
	)
	housing.rotation.y = rot_y
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color("#16a34a")
	var face := ArchGeom.part(
		housing, ArchGeom.box(Vector3(0.50, 0.20, 0.115)), bmat, Vector3.ZERO
	)
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sign_tex := _mats.load_tex(MatLib.EXIT_SIGN_TEX)
	if sign_tex != null:
		for side: float in [-1.0, 1.0]:
			var icon := MeshInstance3D.new()
			var iqm := QuadMesh.new()
			iqm.size = Vector2(0.16, 0.16)
			icon.mesh = iqm
			var imat := StandardMaterial3D.new()
			imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			imat.albedo_texture = sign_tex
			imat.albedo_color = Color("#ecfdf5")
			icon.material_override = imat
			icon.position = Vector3(-0.14 * side, 0.0, 0.062 * side)
			if side < 0.0:
				icon.rotation.y = PI
			icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			housing.add_child(icon)
	var lab := Label3D.new()
	lab.text = eid
	lab.font_size = 36
	lab.pixel_size = 0.0042
	lab.modulate = Color("#f8fafc")
	lab.outline_size = 6
	lab.outline_modulate = Color(0.0, 0.0, 0.0, 0.75)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = Vector3(mid.x, sign_y + 0.26, mid.y)
	gate.add_child(lab)
	return {"mat": bmat, "label": lab}


func build_vertical_links(
	world: Dictionary,
	levels: Array,
	level_nodes: Dictionary,
	world_root: Node3D
) -> void:
	var links: Array = []
	if typeof(world.get("vertical")) == TYPE_ARRAY:
		links.append_array(world["vertical"] as Array)
	for lv in levels:
		var lvd: Dictionary = lv
		if typeof(lvd.get("vertical")) == TYPE_ARRAY:
			links.append_array(lvd["vertical"] as Array)
	for lk in links:
		if typeof(lk) != TYPE_DICTIONARY:
			continue
		_build_single_vertical_link(lk as Dictionary, level_nodes, world_root)


func _build_single_vertical_link(
	lkd: Dictionary,
	level_nodes: Dictionary,
	world_root: Node3D
) -> void:
	var poly := ArchGeom.pv2(lkd.get("polygon", []))
	if poly.size() < 3:
		return
	var from_id := ArchGeom.s_get(lkd, "from")
	var to_id := ArchGeom.s_get(lkd, "to")
	if not level_nodes.has(from_id) or not level_nodes.has(to_id):
		return
	var e0 := float((level_nodes[from_id] as Dictionary).get("elev", 0.0))
	var e1 := float((level_nodes[to_id] as Dictionary).get("elev", 0.0))
	var bb := ArchGeom.bbox(poly)
	var long_x := bb.size.x >= bb.size.y
	var length := bb.size.x if long_x else bb.size.y
	var width := bb.size.y if long_x else bb.size.x
	var dh := e1 - e0
	var pivot := Node3D.new()
	pivot.name = "Link_%s" % ArchGeom.s_get(lkd, "id", "V")
	var c := bb.get_center()
	pivot.position = Vector3(c.x, e0, c.y)
	pivot.rotation.y = 0.0 if long_x else PI * 0.5
	world_root.add_child(pivot)
	# Escalier / escalator architectural à marches réelles (zéro bloc orange étiré)
	var steps_n := clampi(int(round(absf(dh) / 0.21)), 12, 26)
	var step_h := dh / float(steps_n)
	var step_d := length / float(steps_n)
	var steel_mat := _mats.material("steel")
	var tread_mat := _mats.material("dark")
	var riser_m := ArchGeom.box(Vector3(step_d * 1.04, absf(step_h), width - 0.16))
	var tread_m := ArchGeom.box(Vector3(step_d * 1.08, 0.04, width - 0.14))
	for si in range(steps_n):
		var sx := -length * 0.5 + (float(si) + 0.5) * step_d
		var sy := (float(si) + 0.5) * step_h
		ArchGeom.part(pivot, riser_m, steel_mat, Vector3(sx, sy, 0.0))
		ArchGeom.part(pivot, tread_m, tread_mat, Vector3(sx, sy + absf(step_h) * 0.5, 0.0))
	var slope_len := sqrt(length * length + dh * dh)
	var slope_ang := atan2(dh, length)
	var str_m := ArchGeom.box(Vector3(slope_len, 0.34, 0.12))
	var rail_m := ArchGeom.box(Vector3(slope_len, 0.92, 0.04))
	var cap_m := ArchGeom.box(Vector3(slope_len, 0.07, 0.10))
	for side: float in [-1.0, 1.0]:
		var rz: float = side * (width * 0.5 - 0.04)
		var stringer := ArchGeom.part(pivot, str_m, steel_mat, Vector3(0.0, dh * 0.5, rz))
		stringer.rotation.z = slope_ang
		var rpos := Vector3(0.0, dh * 0.5 + 0.56, rz)
		var rail := ArchGeom.part(pivot, rail_m, _mats.material("glass"), rpos)
		rail.rotation.z = slope_ang
		rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cpos := Vector3(0.0, dh * 0.5 + 1.04, rz)
		var cap := ArchGeom.part(pivot, cap_m, _mats.material("dark"), cpos)
		cap.rotation.z = slope_ang


func build_hazard_markers(hazards: Array, sim_level: String, level_nodes: Dictionary) -> void:
	for h in hazards:
		var hd: Dictionary = h
		var pos: Variant = hd.get("position")
		var lid := ArchGeom.s_get(hd, "level", sim_level)
		if typeof(pos) != TYPE_ARRAY or not level_nodes.has(lid):
			continue
		var pa: Array = pos
		var mi := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.28
		tm.outer_radius = 0.34
		mi.mesh = tm
		var m := _mats.emissive(WARN, 0.8)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(WARN.r, WARN.g, WARN.b, 0.35)
		mi.material_override = m
		mi.position = Vector3(float(pa[0]), 0.04, float(pa[1]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		((level_nodes[lid] as Dictionary)["root"] as Node3D).add_child(mi)


func update_exits(now: float, exit_nodes: Dictionary, closed_exits: Dictionary) -> void:
	var pulse := 0.5 + 0.5 * sin(now * 5.0)
	for eid in exit_nodes:
		var n: Dictionary = exit_nodes[eid]
		var closed := bool(closed_exits.get(eid, false))
		var bm: StandardMaterial3D = n["badge_mat"]
		var col := Color("#16a34a")
		var em := Color("#22c55e")
		if closed:
			col = Color("#7f1d1d").lerp(Color("#ef4444"), pulse)
			em = Color("#ef4444")
		bm.albedo_color = col
		for m in n["mats"] as Array:
			var sm: StandardMaterial3D = m
			sm.emission = em
			var is_opaque := sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
			sm.emission_energy_multiplier = (
				(1.0 + 2.0 * pulse) if closed else (1.2 if is_opaque else 0.45)
			)
			if not is_opaque:
				sm.albedo_color = Color(em.r, em.g, em.b, 0.24 + 0.26 * (pulse if closed else 0.3))
			else:
				sm.albedo_color = em


func apply_floor_mode(
	floor_mode: String,
	_sim_level: String,
	level_order: Array,
	level_nodes: Dictionary
) -> void:
	var sel_idx := level_order.find(floor_mode)
	var is_cut := (floor_mode == "cut")
	for lid in level_nodes:
		var n: Dictionary = level_nodes[lid]
		var root: Node3D = n["root"]
		var walls: Node3D = n["walls"]
		var south_walls: Node3D = n.get("south_walls")
		var shell: Node3D = n.get("shell")
		var roof: Node3D = n.get("roof")
		var furn: Node3D = n.get("furn")
		var floors: Array = n.get("floors", [])
		var rails: Array = n.get("rails", [])
		var labels: Array = n.get("labels", [])
		var idx := level_order.find(lid)
		var vis := true if is_cut else (idx <= maxi(sel_idx, 0))
		root.visible = vis
		walls.visible = vis
		walls.scale = Vector3.ONE
		if south_walls != null:
			south_walls.visible = vis and not is_cut
		if roof != null:
			roof.visible = false
		if shell != null:
			shell.visible = vis and is_cut
		if furn != null:
			furn.visible = vis
		for r in rails:
			(r as Node3D).visible = vis
		for fl in floors:
			var fld: Dictionary = fl
			var mi: MeshInstance3D = fld["mesh"]
			mi.material_override = fld["mat"] as Material
		for lb in labels:
			(lb as Node3D).visible = vis
