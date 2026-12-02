extends RefCounted
## Atmosphères lumineuses et environnements urbains réalistes par lieu.
## Avenues ensoleillées, trottoirs surélevés en dalles pierre, passages piétons,
## îlots bâtis multi-étages à façades PBR, lampadaires & mobilier urbain Poly Haven.
## ZÉRO arbre cône low-poly 8 faces.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")

var _mats: MatLib
var _assets: AssetCat


func _init(mats: MatLib, assets: AssetCat) -> void:
	_mats = mats
	_assets = assets


func apply_world_atmosphere(
	world_id: String,
	env: Environment,
	sky_mat: ProceduralSkyMaterial,
	sun: DirectionalLight3D,
	fill_light: DirectionalLight3D,
	bounce_light: DirectionalLight3D
) -> String:
	var theme := world_id if not world_id.is_empty() else "mall_aubel"
	if env == null or sky_mat == null or sun == null:
		return theme
	var cfg := _atmosphere_preset(theme)
	sky_mat.sky_top_color = cfg["sky_top"] as Color
	sky_mat.sky_horizon_color = cfg["sky_hor"] as Color
	sky_mat.ground_bottom_color = cfg["gnd_bot"] as Color
	sky_mat.ground_horizon_color = cfg["gnd_hor"] as Color
	env.ambient_light_color = cfg["amb_col"] as Color
	env.ambient_light_energy = float(cfg["amb_e"])
	env.fog_light_color = cfg["fog_col"] as Color
	env.fog_density = float(cfg["fog_d"])
	sun.light_color = cfg["sun_col"] as Color
	sun.light_energy = float(cfg["sun_e"])
	sun.rotation_degrees = cfg["sun_rot"] as Vector3
	if fill_light != null:
		fill_light.light_color = cfg["fill_col"] as Color
		fill_light.light_energy = float(cfg["fill_e"])
	if bounce_light != null:
		bounce_light.light_color = cfg["bnc_col"] as Color
		bounce_light.light_energy = float(cfg["bnc_e"])
	return theme


func _atmosphere_preset(theme: String) -> Dictionary:
	var cfg := {
		"sky_top": Color(0.36, 0.58, 0.84),
		"sky_hor": Color(0.74, 0.80, 0.88),
		"gnd_bot": Color(0.22, 0.24, 0.28),
		"gnd_hor": Color(0.52, 0.55, 0.60),
		"amb_col": Color(0.94, 0.91, 0.86),
		"amb_e": 0.31,
		"fog_col": Color(0.72, 0.78, 0.86),
		"fog_d": 0.0014,
		"sun_col": Color(1.0, 0.95, 0.87),
		"sun_e": 0.74,
		"sun_rot": Vector3(-52, -34, 0),
		"fill_col": Color(0.82, 0.89, 0.98),
		"fill_e": 0.17,
		"bnc_col": Color(0.92, 0.88, 0.82),
		"bnc_e": 0.11,
	}
	match theme:
		"immeuble_aubel":
			cfg["sky_top"] = Color(0.30, 0.50, 0.76)
			cfg["sky_hor"] = Color(0.72, 0.75, 0.80)
			cfg["amb_col"] = Color(0.94, 0.90, 0.84)
			cfg["amb_e"] = 0.30
			cfg["sun_col"] = Color(1.0, 0.92, 0.80)
			cfg["sun_e"] = 0.74
			cfg["sun_rot"] = Vector3(-48, -32, 0)
			cfg["fill_e"] = 0.15
		"museum_aubel":
			cfg["sky_top"] = Color(0.34, 0.43, 0.56)
			cfg["sky_hor"] = Color(0.64, 0.70, 0.78)
			cfg["amb_col"] = Color(0.82, 0.86, 0.94)
			cfg["amb_e"] = 0.27
			cfg["fog_col"] = Color(0.64, 0.70, 0.78)
			cfg["fog_d"] = 0.0018
			cfg["sun_col"] = Color(0.95, 0.96, 1.0)
			cfg["sun_e"] = 0.66
			cfg["sun_rot"] = Vector3(-46, -24, 0)
			cfg["fill_e"] = 0.15
		"station_aubel":
			cfg["sky_top"] = Color(0.27, 0.46, 0.70)
			cfg["sky_hor"] = Color(0.66, 0.74, 0.82)
			cfg["amb_col"] = Color(0.88, 0.92, 0.97)
			cfg["amb_e"] = 0.30
			cfg["fog_d"] = 0.0015
			cfg["sun_col"] = Color(0.97, 0.98, 1.0)
			cfg["sun_e"] = 0.73
			cfg["sun_rot"] = Vector3(-55, -40, 0)
			cfg["fill_e"] = 0.16
		"conference_aubel":
			cfg["sky_top"] = Color(0.35, 0.50, 0.78)
			cfg["sky_hor"] = Color(0.70, 0.76, 0.85)
			cfg["amb_col"] = Color(0.88, 0.91, 0.96)
			cfg["amb_e"] = 0.29
			cfg["fog_d"] = 0.0016
			cfg["sun_col"] = Color(0.98, 0.95, 0.90)
			cfg["sun_e"] = 0.71
			cfg["sun_rot"] = Vector3(-50, -28, 0)
			cfg["fill_e"] = 0.15
	return cfg


func build_exterior(
	exterior_root: Node3D,
	theme: String,
	bounds: Rect2,
	levels: Array
) -> void:
	if exterior_root == null:
		return
	var c := bounds.get_center()
	var cx := c.x
	var cz := c.y

	var ground := MeshInstance3D.new()
	ground.name = "UrbanPlazaGround"
	var pm := PlaneMesh.new()
	pm.size = Vector2(360.0, 360.0)
	ground.mesh = pm
	ground.material_override = _ground_material_for_theme(theme)
	ground.position = Vector3(cx, -0.09, cz)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	exterior_root.add_child(ground)

	# Trottoir surélevé en dallage pierre autour du bâtiment (+7.5 m)
	var apron := bounds.grow(7.5)
	var sidewalk := MeshInstance3D.new()
	sidewalk.name = "SidewalkApron"
	sidewalk.mesh = ArchGeom.box(Vector3(apron.size.x, 0.10, apron.size.y))
	sidewalk.material_override = _apron_material_for_theme(theme)
	sidewalk.position = Vector3(cx, -0.05, cz)
	sidewalk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	exterior_root.add_child(sidewalk)

	var curb_mat := _mats.material("concrete")
	var p0 := apron.position
	var p1 := Vector2(apron.end.x, apron.position.y)
	var p2 := apron.end
	var p3 := Vector2(apron.position.x, apron.end.y)
	for edge in [[p0, p1], [p1, p2], [p2, p3], [p3, p0]]:
		var e_arr: Array = edge
		var curb := ArchGeom.box_between(
			e_arr[0] as Vector2, e_arr[1] as Vector2, 0.14, 0.24, curb_mat, -0.09
		)
		curb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		exterior_root.add_child(curb)

	var exit_corridors := _build_roads_and_exits(exterior_root, apron, bounds, levels, cx, cz)
	_build_venue_exterior_features(exterior_root, theme, apron, bounds, cx, cz)
	_build_street_furniture(exterior_root, apron, cx, cz, exit_corridors)
	_build_context_skyline(exterior_root, theme, apron, cx, cz)


func _ground_material_for_theme(theme: String) -> StandardMaterial3D:
	var tints := {
		"museum_aubel": Color(0.28, 0.29, 0.28),
		"conference_aubel": Color(0.25, 0.27, 0.30),
		"immeuble_aubel": Color(0.27, 0.26, 0.27),
		"station_aubel": Color(0.22, 0.24, 0.28),
	}
	var tint: Color = tints.get(theme, Color(0.24, 0.26, 0.30)) as Color
	return _mats.pbr("asphalt_02", 22.0, false, tint, 0.94)


func _apron_material_for_theme(theme: String) -> StandardMaterial3D:
	var res: StandardMaterial3D
	match theme:
		"museum_aubel":
			res = _mats.pbr("precast_stone_paving", 8.0, false, Color(0.72, 0.70, 0.66), 0.84)
		"conference_aubel":
			res = _mats.pbr("precast_stone_paving", 9.0, false, Color(0.64, 0.67, 0.71), 0.85)
		"immeuble_aubel":
			res = _mats.pbr("precast_stone_paving", 7.0, false, Color(0.68, 0.65, 0.61), 0.87)
		_:
			res = _mats.pbr("precast_stone_paving", 8.0, false, Color(0.62, 0.64, 0.67), 0.86)
	return res


func _build_roads_and_exits(
	root: Node3D,
	apron: Rect2,
	bounds: Rect2,
	levels: Array,
	cx: float,
	cz: float
) -> Array:
	var road_mat := _mats.material("asphalt")
	var line_mat := _mats.material("crosswalk_white")
	var rw := 10.5
	var roads: Array = [
		[Vector2(cx, apron.position.y - rw * 0.5), Vector2(apron.size.x + rw * 2.0, rw), true],
		[Vector2(cx, apron.end.y + rw * 0.5), Vector2(apron.size.x + rw * 2.0, rw), true],
		[Vector2(apron.position.x - rw * 0.5, cz), Vector2(rw, apron.size.y), false],
		[Vector2(apron.end.x + rw * 0.5, cz), Vector2(rw, apron.size.y), false],
	]
	for ro in roads:
		var ra: Array = ro
		var rpos: Vector2 = ra[0]
		var rsz: Vector2 = ra[1]
		var horiz := bool(ra[2])
		var rmi := ArchGeom.part(
			root, ArchGeom.box(Vector3(rsz.x, 0.02, rsz.y)), road_mat, Vector3(rpos.x, -0.08, rpos.y)
		)
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var span := rsz.x if horiz else rsz.y
		var dashes := clampi(int(span / 8.0), 3, 14)
		var dsz := Vector3(3.2, 0.015, 0.16) if horiz else Vector3(0.16, 0.015, 3.2)
		var dbox := ArchGeom.box(dsz)
		for di in range(dashes):
			var f := ((float(di) + 0.5) / float(dashes) - 0.5) * (span - 6.0)
			var dp := Vector3(rpos.x + f, -0.065, rpos.y) if horiz else Vector3(rpos.x, -0.065, rpos.y + f)
			var dash := ArchGeom.part(root, dbox, line_mat, dp)
			dash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return _build_exit_crosswalks(root, bounds, levels)


func _build_exit_crosswalks(root: Node3D, bounds: Rect2, levels: Array) -> Array:
	var corridors: Array = []
	if levels.is_empty():
		return corridors
	var lv0: Dictionary = levels[0]
	var centroid := bounds.get_center()
	var stripe_mat := _mats.material("crosswalk_white")
	var accent_mat := _mats.material("plaza_accent")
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
		var ew := maxf(ep.distance_to(eq), 2.2)
		var rot_y := atan2(-along.y, along.x)
		corridors.append({"mid": mid, "nrm": nrm, "w": ew + 4.0})
		var pad_c := mid + nrm * 3.4
		var pmesh := ArchGeom.box(Vector3(ew + 1.6, 0.025, 6.4))
		var pad := ArchGeom.part(root, pmesh, accent_mat, Vector3(pad_c.x, 0.005, pad_c.y))
		pad.rotation.y = rot_y
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var stripes := clampi(int(round(ew / 0.9)), 3, 7)
		var smesh := ArchGeom.box(Vector3(0.45, 0.02, 5.6))
		for s in range(stripes):
			var off_a := ((float(s) + 0.5) / float(stripes) - 0.5) * (ew + 0.8)
			var sp := mid + nrm * 11.5 + along * off_a
			var st := ArchGeom.part(root, smesh, stripe_mat, Vector3(sp.x, -0.065, sp.y))
			st.rotation.y = rot_y
			st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return corridors


func _build_venue_exterior_features(
	root: Node3D,
	theme: String,
	apron: Rect2,
	bounds: Rect2,
	cx: float,
	cz: float
) -> void:
	match theme:
		"museum_aubel":
			var pool_z := apron.position.y - 16.0
			var rim := ArchGeom.box(Vector3(28.0, 0.26, 6.6))
			ArchGeom.part(root, rim, _mats.material("concrete"), Vector3(cx, 0.04, pool_z))
			var wm := ArchGeom.box(Vector3(26.4, 0.08, 5.2))
			var water := ArchGeom.part(root, wm, _mats.material("water"), Vector3(cx, 0.14, pool_z))
			water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"station_aubel":
			var tz := bounds.position.y - 2.6
			var bm := ArchGeom.box(Vector3(44.0, 0.10, 4.4))
			for sx in [apron.position.x - 28.0, apron.end.x + 28.0]:
				var bal := ArchGeom.part(
					root, bm, _mats.material("track_ballast"), Vector3(sx, -0.05, tz)
				)
				bal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"conference_aubel":
			var mast_z := apron.position.y - 14.5
			var pole_m := CylinderMesh.new()
			pole_m.top_radius = 0.05
			pole_m.bottom_radius = 0.08
			pole_m.height = 7.2
			for dx in [-12.0, -6.0, 0.0, 6.0, 12.0]:
				ArchGeom.part(root, pole_m, _mats.material("steel"), Vector3(cx + dx, 3.6, mast_z))
		"mall_aubel":
			var lm := ArchGeom.box(Vector3(6.0, 0.14, apron.size.y * 0.68))
			for sx in [apron.position.x - 16.0, apron.end.x + 16.0]:
				var lawn := ArchGeom.part(root, lm, _mats.material("grass"), Vector3(sx, 0.0, cz))
				lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_street_furniture(
	root: Node3D,
	apron: Rect2,
	cx: float,
	cz: float,
	exit_corridors: Array
) -> void:
	# Mobilier urbain réel Poly Haven (lampadaires, bancs, jardinières — zéro cône low-poly)
	var spots: Array[Vector2] = [
		Vector2(apron.position.x + 3.0, apron.position.y - 1.2),
		Vector2(apron.end.x - 3.0, apron.position.y - 1.2),
		Vector2(apron.position.x - 1.5, cz - 10.0),
		Vector2(apron.position.x - 1.5, cz + 10.0),
		Vector2(apron.end.x + 1.5, cz - 10.0),
		Vector2(apron.end.x + 1.5, cz + 10.0),
		Vector2(apron.position.x - 15.0, apron.position.y - 14.0),
		Vector2(apron.end.x + 15.0, apron.position.y - 14.0),
		Vector2(cx - 15.0, apron.position.y - 16.5),
		Vector2(cx + 15.0, apron.position.y - 16.5),
		Vector2(cx - 16.0, apron.end.y + 14.0),
		Vector2(cx + 16.0, apron.end.y + 14.0),
	]
	var idx := 0
	for pt in spots:
		var blocked := false
		for ec in exit_corridors:
			var ecd: Dictionary = ec
			var dvec := pt - (ecd["mid"] as Vector2)
			if dvec.length() < 9.5 and dvec.dot(ecd["nrm"] as Vector2) > -1.0:
				blocked = true
				break
		if blocked:
			continue
		_spawn_street_prop(root, pt, idx)
		idx += 1


func _spawn_street_prop(root: Node3D, pt: Vector2, idx: int) -> void:
	var n := Node3D.new()
	n.position = Vector3(pt.x, -0.02, pt.y)
	root.add_child(n)
	var keys: Array[String] = ["street_lamp", "street_seating", "potted_plant", "planter"]
	var heights: Array[float] = [4.8, 0.85, 1.45, 0.95]
	var mod := idx % 4
	var prop := _assets.spawn_fitted(keys[mod], heights[mod])
	if prop != null:
		n.add_child(prop)
	if mod == 3:
		var hbox := ArchGeom.box(Vector3(1.6, 0.55, 0.7))
		var hedge := ArchGeom.part(n, hbox, _mats.material("foliage"), Vector3(0.0, 0.95, 0.0))
		hedge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_context_skyline(
	root: Node3D,
	theme: String,
	apron: Rect2,
	cx: float,
	cz: float
) -> void:
	for bx in [apron.position.x - 5.5, apron.end.x + 5.5]:
		var bar := _assets.spawn_fitted("road_barrier", 0.95)
		if bar != null:
			bar.position = Vector3(bx, -0.04, apron.position.y - 4.8)
			root.add_child(bar)
	var blocks := _skyline_layout(theme, apron, cx, cz)
	var facades: Array[StandardMaterial3D] = [
		_mats.material("facade_concrete_tile"),
		_mats.material("facade_rect_tiles"),
		_mats.material("terracotta_brick"),
	]
	var win_mat := _mats.material("context_window")
	for i in range(blocks.size()):
		var blk: Array = blocks[i]
		var bp: Vector2 = blk[0]
		var bs: Vector3 = blk[1]
		var rot_y := float(blk[2])
		var ctx_mat := facades[i % facades.size()]
		_build_urban_block(root, bp, bs, ctx_mat, win_mat)
		if i == 0 and _assets.has_model("factory_facade"):
			var fsz := Vector3(bs.x + 0.12, bs.y * 0.85, 0.35)
			var fnode := _assets.spawn_in_box("factory_facade", fsz, true, true)
			if fnode != null:
				fnode.position = Vector3(bp.x, -0.08, bp.y + bs.z * 0.5 + 0.08)
				fnode.rotation.y = rot_y
				root.add_child(fnode)
			var fe := _assets.spawn_fitted("fire_escape", bs.y * 0.72)
			if fe != null:
				fe.position = Vector3(bp.x + bs.x * 0.28, 0.0, bp.y + bs.z * 0.5 + 0.35)
				root.add_child(fe)


func _skyline_layout(theme: String, apron: Rect2, cx: float, cz: float) -> Array:
	match theme:
		"museum_aubel":
			return [
				[Vector2(cx - 32.0, apron.position.y - 38.0), Vector3(24.0, 12.0, 16.0), 0.0],
				[Vector2(cx + 32.0, apron.position.y - 38.0), Vector3(24.0, 12.0, 16.0), 0.0],
				[Vector2(apron.position.x - 36.0, cz), Vector3(18.0, 13.0, 26.0), PI * 0.5],
				[Vector2(apron.end.x + 36.0, cz), Vector3(18.0, 13.0, 26.0), -PI * 0.5],
			]
		"conference_aubel":
			return [
				[Vector2(cx - 28.0, apron.position.y - 38.0), Vector3(22.0, 20.0, 18.0), 0.0],
				[Vector2(cx + 28.0, apron.position.y - 38.0), Vector3(22.0, 24.0, 18.0), 0.0],
				[Vector2(apron.position.x - 36.0, cz - 12.0), Vector3(18.0, 17.0, 24.0), PI * 0.5],
				[Vector2(apron.end.x + 36.0, cz + 10.0), Vector3(18.0, 19.0, 24.0), -PI * 0.5],
			]
		_:
			return [
				[Vector2(cx - 32.0, apron.position.y - 34.0), Vector3(26.0, 15.0, 16.0), 0.0],
				[Vector2(cx + 2.0, apron.position.y - 36.0), Vector3(28.0, 19.0, 17.0), 0.0],
				[Vector2(cx + 36.0, apron.position.y - 34.0), Vector3(24.0, 13.0, 16.0), 0.0],
				[Vector2(apron.position.x - 34.0, cz - 16.0), Vector3(18.0, 16.0, 24.0), PI * 0.5],
				[Vector2(apron.position.x - 34.0, cz + 16.0), Vector3(18.0, 12.0, 22.0), PI * 0.5],
				[Vector2(apron.end.x + 34.0, cz - 14.0), Vector3(18.0, 14.0, 24.0), -PI * 0.5],
				[Vector2(apron.end.x + 34.0, cz + 16.0), Vector3(18.0, 18.0, 22.0), -PI * 0.5],
			]


func _build_urban_block(
	root: Node3D,
	bp: Vector2,
	bs: Vector3,
	ctx_mat: Material,
	win_mat: Material
) -> void:
	var csz := Vector3(maxf(bs.x - 0.30, 1.0), maxf(bs.y - 0.40, 1.0), maxf(bs.z - 0.30, 1.0))
	var cpos := Vector3(bp.x, csz.y * 0.5 - 0.08, bp.y)
	var core := ArchGeom.part(root, ArchGeom.box(csz), win_mat, cpos)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pmesh := ArchGeom.box(Vector3(bs.x, 3.0, bs.z))
	var plinth := ArchGeom.part(root, pmesh, ctx_mat, Vector3(bp.x, 1.42, bp.y))
	plinth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floors_n := int(bs.y / 3.6)
	var smesh := ArchGeom.box(Vector3(bs.x, 1.65, bs.z))
	for fi in range(1, floors_n):
		var sp := ArchGeom.part(
			root, smesh, ctx_mat, Vector3(bp.x, float(fi) * 3.6 + 0.80, bp.y)
		)
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rmesh := ArchGeom.box(Vector3(bs.x + 0.24, 0.55, bs.z + 0.24))
	var roof := ArchGeom.part(root, rmesh, _mats.material("mullion"), Vector3(bp.x, bs.y - 0.20, bp.y))
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
