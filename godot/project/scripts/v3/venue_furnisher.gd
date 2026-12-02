extends RefCounted
## Repères architecturaux dédiés par lieu (WorldLandmarks : rotonde musée,
## voies/train gare, verrière mall, arche conférence, marquise immeuble)
## et ameublement CC0 des espaces intérieurs.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")

var _mats: MatLib
var _assets: AssetCat


func _init(mats: MatLib, assets: AssetCat) -> void:
	_mats = mats
	_assets = assets


func build_world_landmarks(
	world_id: String,
	levels: Array,
	bounds: Rect2,
	world_root: Node3D
) -> void:
	if levels.is_empty():
		return
	var lm := Node3D.new()
	lm.name = "WorldLandmarks"
	world_root.add_child(lm)
	var lv0: Dictionary = levels[0]
	var spaces: Array = lv0.get("spaces", [])
	var c := bounds.get_center()
	match world_id:
		"immeuble_aubel":
			_landmarks_immeuble(lm, lv0, levels)
		"mall_aubel":
			_landmarks_mall(lm, bounds, c)
		"museum_aubel":
			_landmarks_museum(lm, spaces)
		"station_aubel":
			_landmarks_station(lm, spaces, bounds, c)
		"conference_aubel":
			_landmarks_conference(lm, bounds)
		_:
			_landmarks_mall(lm, bounds, c)


func _landmarks_immeuble(lm: Node3D, lv0: Dictionary, levels: Array) -> void:
	for ex in lv0.get("exits", []):
		var exd: Dictionary = ex
		if ArchGeom.s_get(exd, "id") != "A":
			continue
		var seg: Array = exd.get("segment", [])
		if seg.size() < 2:
			continue
		var ep := Vector2(float(seg[0][0]), float(seg[0][1]))
		var eq := Vector2(float(seg[1][0]), float(seg[1][1]))
		var mid := (ep + eq) * 0.5
		var aw := maxf(ep.distance_to(eq) + 1.2, 4.4)
		var cm := ArchGeom.box(Vector3(aw, 0.10, 2.0))
		var cpos := Vector3(mid.x, 3.05, mid.y - 1.0)
		var canopy := ArchGeom.part(lm, cm, _mats.material("facade_glass"), cpos)
		canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fm := ArchGeom.box(Vector3(aw + 0.16, 0.24, 0.14))
		var fpos := Vector3(mid.x, 3.12, mid.y - 2.0)
		var fascia := ArchGeom.part(lm, fm, _mats.material("mullion"), fpos)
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
	var sign_spots: Array[Vector3] = [
		Vector3(8.0, 2.65, 12.0), Vector3(18.0, 2.65, 12.0), Vector3(29.0, 2.65, 12.0)
	]
	if levels.size() > 1:
		var e1 := float((levels[1] as Dictionary).get("elevation", 3.4))
		sign_spots.append(Vector3(18.5, e1 + 2.65, 16.0))
	var exit_glow := _mats.emissive(Color("#22c55e"), 1.35)
	var sbm := ArchGeom.box(Vector3(0.92, 0.36, 0.12))
	var lbm := ArchGeom.box(Vector3(0.86, 0.06, 0.14))
	for sp_pos in sign_spots:
		var sbox := ArchGeom.part(lm, sbm, _mats.material("mullion"), sp_pos)
		sbox.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var led := ArchGeom.part(lm, lbm, exit_glow, sp_pos + Vector3(0, -0.17, 0))
		led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _landmarks_mall(lm: Node3D, bounds: Rect2, c: Vector2) -> void:
	var sky_c := Vector3(25.0, 0.02, 16.0)
	if not bounds.has_point(Vector2(sky_c.x, sky_c.z)):
		sky_c = Vector3(c.x, 0.02, c.y)
	var sun_glow := _mats.emissive(Color("#fef3c7"), 0.75)
	sun_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sun_glow.albedo_color = Color(1.0, 0.96, 0.82, 0.24)
	var patch := ArchGeom.part(lm, ArchGeom.box(Vector3(10.0, 0.02, 8.0)), sun_glow, sky_c)
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var atrium_light := OmniLight3D.new()
	atrium_light.light_color = Color(1.0, 0.96, 0.86)
	atrium_light.light_energy = 1.4
	atrium_light.omni_range = 18.0
	atrium_light.position = Vector3(sky_c.x, 6.2, sky_c.z)
	lm.add_child(atrium_light)
	if _assets.has_model("sign"):
		var snode := _assets.spawn_fitted("sign", 1.55)
		if snode != null:
			snode.position = Vector3(sky_c.x - 5.2, 0.0, sky_c.z)
			lm.add_child(snode)
	if _assets.has_model("chalkboard"):
		var cb := _assets.spawn_fitted("chalkboard", 1.35)
		if cb != null:
			cb.position = Vector3(sky_c.x + 5.2, 0.0, sky_c.z)
			lm.add_child(cb)


func _landmarks_museum(lm: Node3D, spaces: Array) -> void:
	var gold_mat := _mats.material("brass")
	for sp in spaces:
		var spd: Dictionary = sp
		var sid := ArchGeom.s_get(spd, "id")
		var poly := ArchGeom.pv2(spd.get("polygon", []))
		if poly.size() < 3:
			continue
		if not sid.contains("ROTONDE") and ArchGeom.s_get(spd, "kind") != "rotonde":
			continue
		var sc := ArchGeom.bbox(poly).get_center()
		var ring := TorusMesh.new()
		ring.inner_radius = 3.8
		ring.outer_radius = 4.15
		ring.rings = 48
		var rmi := ArchGeom.part(lm, ring, gold_mat, Vector3(sc.x, 0.025, sc.y))
		rmi.scale = Vector3(1.0, 0.08, 1.0)
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var inner_ring := TorusMesh.new()
		inner_ring.inner_radius = 1.65
		inner_ring.outer_radius = 1.85
		inner_ring.rings = 36
		var irmi := ArchGeom.part(lm, inner_ring, gold_mat, Vector3(sc.x, 0.028, sc.y))
		irmi.scale = Vector3(1.0, 0.08, 1.0)
		irmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var med := CylinderMesh.new()
		med.top_radius = 1.65
		med.bottom_radius = 1.65
		med.height = 0.02
		med.radial_segments = 36
		var bmat := _mats.material("museum_basalt")
		var mmi := ArchGeom.part(lm, med, bmat, Vector3(sc.x, 0.015, sc.y))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _landmarks_station(lm: Node3D, spaces: Array, bounds: Rect2, c: Vector2) -> void:
	var yellow_mat := _mats.emissive(Color("#eab308"), 0.35)
	yellow_mat.roughness = 0.55
	var tactile_mat := _mats.material("dark")
	for sp in spaces:
		var spd: Dictionary = sp
		var sid := ArchGeom.s_get(spd, "id")
		if not sid.contains("QUAI"):
			continue
		var sbb := ArchGeom.bbox(ArchGeom.pv2(spd.get("polygon", [])))
		if sbb.size == Vector2.ZERO:
			continue
		var sx := sbb.get_center().x
		var sw := maxf(sbb.size.x - 0.6, 2.0)
		var is_sud := sid.contains("SUD")
		var edge_y := sbb.end.y - 0.55 if is_sud else sbb.position.y + 0.55
		var outer_y := sbb.position.y + 0.55 if is_sud else sbb.end.y - 0.55
		var ymesh := ArchGeom.box(Vector3(sw, 0.025, 0.48))
		var tmesh := ArchGeom.box(Vector3(sw, 0.022, 0.28))
		for ey in [edge_y, outer_y]:
			var ystrip := ArchGeom.part(lm, ymesh, yellow_mat, Vector3(sx, 0.015, ey))
			ystrip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var off := 0.42 if ((ey == outer_y) == is_sud) else -0.42
			var tstrip := ArchGeom.part(lm, tmesh, tactile_mat, Vector3(sx, 0.013, ey + off))
			tstrip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_station_trackbed(lm, bounds)
	var board_pos := Vector3(26.0, 3.85, 13.0)
	if not bounds.has_point(Vector2(board_pos.x, board_pos.z)):
		board_pos = Vector3(c.x, 3.85, c.y)
	var hmesh := ArchGeom.box(Vector3(0.45, 0.92, 9.2))
	var housing := ArchGeom.part(lm, hmesh, _mats.material("mullion"), board_pos)
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmesh := ArchGeom.box(Vector3(0.49, 0.22, 9.0))
	var bmat := _mats.emissive(Color("#1d4ed8"), 1.2)
	var bbar := ArchGeom.part(lm, bmesh, bmat, board_pos + Vector3(0, 0.34, 0))
	bbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _assets.has_model("wall_clock"):
		var clk := _assets.spawn_fitted("wall_clock", 0.65)
		if clk != null:
			clk.position = board_pos + Vector3(0.0, 0.55, 0.0)
			lm.add_child(clk)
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


func _build_station_trackbed(lm: Node3D, bounds: Rect2) -> void:
	var track_z := bounds.position.y - 2.6
	var track_w := bounds.size.x + 18.0
	var cx := bounds.get_center().x
	var bmesh := ArchGeom.box(Vector3(track_w, 0.14, 3.8))
	var bpos := Vector3(cx, -0.52, track_z)
	var ballast := ArchGeom.part(lm, bmesh, _mats.material("track_ballast"), bpos)
	ballast.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var steel := _mats.material("steel")
	var rmesh := ArchGeom.box(Vector3(track_w, 0.10, 0.08))
	for rz in [-0.72, 0.72]:
		var rail := ArchGeom.part(lm, rmesh, steel, Vector3(cx, -0.40, track_z + rz))
		rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var train_x := cx + 4.0
	var body_mat := _mats.material("station_metro_blue")
	var win_mat := _mats.material("facade_glass")
	var stripe_mat := _mats.emissive(Color("#eab308"), 0.8)
	var tb := ArchGeom.box(Vector3(24.0, 2.55, 2.5))
	ArchGeom.part(lm, tb, body_mat, Vector3(train_x, 0.92, track_z))
	var tw := ArchGeom.box(Vector3(23.2, 0.95, 2.56))
	ArchGeom.part(lm, tw, win_mat, Vector3(train_x, 1.35, track_z))
	var ts := ArchGeom.box(Vector3(24.2, 0.18, 2.58))
	ArchGeom.part(lm, ts, stripe_mat, Vector3(train_x, 0.22, track_z))


func _landmarks_conference(lm: Node3D, bounds: Rect2) -> void:
	var arch_x := 16.0
	if bounds.has_point(Vector2(arch_x, 11.0)):
		var glow := _mats.emissive(Color("#6366f1"), 1.1)
		var hm := ArchGeom.box(Vector3(0.24, 0.32, 6.2))
		var header := ArchGeom.part(lm, hm, _mats.material("mullion"), Vector3(arch_x, 3.3, 11.0))
		header.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sm := ArchGeom.box(Vector3(0.28, 0.09, 6.0))
		var strip := ArchGeom.part(lm, sm, glow, Vector3(arch_x, 3.12, 11.0))
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _assets.has_model("sign"):
		var snode := _assets.spawn_fitted("sign", 1.45)
		if snode != null:
			snode.position = Vector3(bounds.position.x + 2.5, 0.0, bounds.get_center().y)
			lm.add_child(snode)


func furnish_level(
	root: Node3D,
	lv: Dictionary,
	world: Dictionary,
	spaces: Array,
	obstacles: Array,
	exits: Array,
	holes: Array
) -> void:
	var rng := RandomNumberGenerator.new()
	var placed: Array[Vector2] = []
	var portals: Array = lv.get("portals", [])
	for sp in spaces:
		var spd: Dictionary = sp
		var poly := ArchGeom.pv2(spd.get("polygon", []))
		if poly.size() < 3:
			continue
		var sid := ArchGeom.s_get(spd, "id")
		var seed_v := 17
		for ch in sid.to_utf8_buffer():
			seed_v = (seed_v * 31 + ch) % 1000003
		rng.seed = seed_v
		var area := absf(ArchGeom.poly_area(poly))
		var count := clampi(int(area / 80.0), 1, 7)
		var kinds := _furniture_kinds(ArchGeom.s_get(spd, "kind"))
		var done := 0
		var tries := 0
		while done < count and tries < count * 25:
			tries += 1
			var i := rng.randi() % poly.size()
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			if a.distance_to(b) < 2.0:
				continue
			var pt := a.lerp(b, rng.randf_range(0.2, 0.8))
			var e := (b - a).normalized()
			var n := Vector2(-e.y, e.x)
			if not Geometry2D.is_point_in_polygon(pt + n * 0.7, poly):
				n = -n
			var pos := pt + n * 0.95
			if not Geometry2D.is_point_in_polygon(pos, poly):
				continue
			if not _clear_for_furniture(world, pos, exits, portals, holes, obstacles, placed):
				continue
			var kind := kinds[done % kinds.size()]
			var item := _make_furniture(kind)
			item.position = Vector3(pos.x, 0.0, pos.y)
			item.rotation.y = atan2(n.x, n.y)
			root.add_child(item)
			placed.append(pos)
			done += 1


func _clear_for_furniture(
	world: Dictionary,
	pos: Vector2,
	exits: Array,
	portals: Array,
	holes: Array,
	obstacles: Array,
	placed: Array[Vector2]
) -> bool:
	var ok := not _near_segments(pos, exits, 4.0) and not _near_segments(pos, portals, 3.0)
	if ok:
		for h in holes:
			var hp: PackedVector2Array = h
			if Geometry2D.is_point_in_polygon(pos, hp) or ArchGeom.dist_poly_edges(pos, hp) < 1.4:
				ok = false
				break
	if ok:
		for ob in obstacles:
			var op := ArchGeom.pv2((ob as Dictionary).get("polygon", []))
			if Geometry2D.is_point_in_polygon(pos, op) or ArchGeom.dist_poly_edges(pos, op) < 1.3:
				ok = false
				break
	if ok:
		for o in placed:
			if o.distance_to(pos) < 3.0:
				ok = false
				break
	if ok and typeof(world.get("vertical")) == TYPE_ARRAY:
		for v in world["vertical"] as Array:
			var vp := ArchGeom.pv2((v as Dictionary).get("polygon", []))
			if Geometry2D.is_point_in_polygon(pos, vp) or ArchGeom.dist_poly_edges(pos, vp) < 1.5:
				ok = false
				break
	return ok


func _near_segments(pos: Vector2, items: Array, min_dist: float) -> bool:
	for item in items:
		var seg: Array = (item as Dictionary).get("segment", [])
		if seg.size() >= 2:
			var p := Vector2(float(seg[0][0]), float(seg[0][1]))
			var q := Vector2(float(seg[1][0]), float(seg[1][1]))
			if ArchGeom.dist_seg(pos, p, q) < min_dist:
				return true
	return false


func _furniture_kinds(space_kind: String) -> Array[String]:
	var res: Array[String] = ["bench", "potted_plant", "wet_floor_sign", "planter", "trash"]
	if space_kind in ["bureau", "reunion"]:
		res = ["arm_chair", "cabinet", "potted_plant", "wood_table", "trash"]
	elif space_kind == "appart":
		res = ["sofa", "wood_table", "lounge_chair", "cabinet", "potted_plant"]
	elif space_kind in ["palier", "couloir"]:
		res = ["potted_plant", "wet_floor_sign", "trash", "bench"]
	elif space_kind in ["galerie", "gallery", "musee", "rotonde"]:
		res = ["picture_frame", "lounge_chair", "bench", "potted_plant", "cabinet"]
	elif space_kind in ["boutique", "shop"]:
		res = ["shelf", "chalkboard", "trash", "potted_plant"]
	elif space_kind in ["entree", "foyer"]:
		res = ["sofa", "lounge_chair", "potted_plant", "chalkboard", "bench"]
	return res


func _make_furniture(kind: String) -> Node3D:
	if _assets.has_model(kind):
		var inst := _assets.spawn_fitted(kind)
		if inst != null:
			return inst
	if _assets.has_model("bench"):
		var b_inst := _assets.spawn_fitted("bench", 0.84)
		if b_inst != null:
			return b_inst
	var n := Node3D.new()
	n.name = "Furn_" + kind
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.20
	cyl.height = 0.82
	ArchGeom.part(n, cyl, _mats.material("mullion"), Vector3(0.0, 0.41, 0.0))
	return n
