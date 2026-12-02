extends RefCounted
## Constructeur architectural 3D pleine hauteur (1.0x, jamais écrasé) :
## dalles, sols PBR, murs périphériques à pilastres/corniches/acrotères,
## fenêtres encastrées, portails intérieurs, garde-corps vitrés, luminaires Poly Haven.
## ZÉRO Label3D géant plaqué au sol pour nommer les zones.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")
const ArchOpenings := preload("res://scripts/v3/arch_openings.gd")

const WALL_T := 0.30

var openings: ArchOpenings
var _mats: MatLib
var _assets: AssetCat


func _init(mats: MatLib, assets: AssetCat) -> void:
	_mats = mats
	_assets = assets
	openings = ArchOpenings.new(mats, assets)


func build_level_structure(
	lv: Dictionary,
	info: Dictionary,
	theme: String,
	exit_nodes: Dictionary,
	exit_center: Dictionary
) -> void:
	var lid := ArchGeom.s_get(lv, "id")
	var root: Node3D = info["root"]
	var walls: Node3D = info["walls"]
	var south_walls: Node3D = info["south_walls"]
	var shell: Node3D = info["shell"]
	var roof: Node3D = info["roof"]
	var floors: Array = info["floors"]
	var rails: Array = info["rails"]
	var h := float(lv.get("height", 4.2))
	var outline := ArchGeom.pv2(lv.get("outline", []))
	var holes: Array = []
	for hl in lv.get("holes", []):
		holes.append(ArchGeom.pv2(hl))
	var exits: Array = lv.get("exits", [])
	var spaces: Array = lv.get("spaces", [])
	var ob := ArchGeom.bbox(outline)
	var centroid := ob.get_center()
	var is_multi := bool(info.get("multi_story", false))
	var south_y := ob.end.y - 0.6

	# 1) Dalle porteuse + sols PBR par espace (aucun Label3D plaqué au sol)
	var slab_mat := _mats.material("slab")
	for piece in ArchGeom.floor_pieces(outline, holes):
		var slab := ArchGeom.prism(piece as PackedVector2Array, 0.28, slab_mat, -0.30, false)
		root.add_child(slab)
		floors.append({"mesh": slab, "mat": slab_mat})
	for sp in spaces:
		var spd: Dictionary = sp
		var sid := ArchGeom.s_get(spd, "id")
		var kind := ArchGeom.s_get(spd, "kind", "hall")
		var fm := _mats.floor_material_for_space(theme, sid, kind)
		for piece in ArchGeom.floor_pieces(ArchGeom.pv2(spd.get("polygon", [])), holes):
			var mi := ArchGeom.flat_mesh(piece as PackedVector2Array, 0.0, fm)
			root.add_child(mi)
			floors.append({"mesh": mi, "mat": fm})

	# 2) Murs périphériques pleine hauteur : façade Sud dans south_walls (coupe sectionnelle)
	var elev := float(info.get("elev", 0.0))
	var band_mat := _mats.material("concrete")
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var is_south := is_multi and a.y > south_y and b.y > south_y
		var target := south_walls if is_south else walls
		_wall_with_gaps(target, a, b, exits, h, theme)
		if is_multi and elev > 0.1 and a.distance_to(b) > 0.05:
			walls.add_child(ArchGeom.box_between(a, b, 0.28, WALL_T + 0.10, band_mat, -0.14))

	# 3) Couronnement toiture + édicule technique sur le dernier étage des bâtiments multi-niveaux
	if is_multi and bool(info.get("is_top", false)):
		openings.build_rooftop_crown(shell, ob, h)

	# 4) Portails intérieurs à huisseries architecturales pleine hauteur
	for pt in lv.get("portals", []):
		if typeof(pt) == TYPE_DICTIONARY:
			_build_door_portal(walls, pt as Dictionary, h, theme)

	# 5) Garde-corps d'atrium en verre et acier brossé (masqués sur étage fantôme)
	_build_atrium_rails(root, holes, rails)

	# 6) Colonnes structurelles et pilastres de façade
	_build_columns(walls, outline, holes, h, theme)

	# 7) Bandeaux de plafond + luminaires Poly Haven (dans roof -> masqués en coupe)
	_build_ceiling_lighting(roof, outline, holes, spaces, h, theme)

	# 8) Portiques d'issues compacts + sécurité incendie
	for ex in exits:
		var exd: Dictionary = ex
		openings.build_exit(root, exd, lid, elev, centroid, exit_nodes, exit_center)
		_mount_exit_safety_props(walls, exd, h)


func _wall_with_gaps(
	parent: Node3D,
	a: Vector2,
	b: Vector2,
	exits: Array,
	h: float,
	theme: String
) -> void:
	var seg_l := a.distance_to(b)
	if seg_l < 0.01:
		return
	var dir := (b - a) / seg_l
	var gaps: Array = []
	for ex in exits:
		var seg: Array = (ex as Dictionary).get("segment", [])
		if seg.size() < 2:
			continue
		var p := Vector2(float(seg[0][0]), float(seg[0][1]))
		var q := Vector2(float(seg[1][0]), float(seg[1][1]))
		if ArchGeom.dist_seg(p, a, b) < 0.25 and ArchGeom.dist_seg(q, a, b) < 0.25:
			var t0 := (p - a).dot(dir)
			var t1 := (q - a).dot(dir)
			gaps.append([minf(t0, t1), maxf(t0, t1)])
	gaps.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var cur := 0.0
	var wm := _mats.wall_material_for_theme(theme)
	var parapet_m := _mats.material("mullion")
	var door_h := 2.40
	for g in gaps:
		var g0 := float((g as Array)[0])
		var g1 := float((g as Array)[1])
		if g0 - cur > 0.05:
			_build_wall_span(parent, a + dir * cur, a + dir * g0, h, wm, theme)
		if h > door_h:
			var lintel := ArchGeom.box_between(
				a + dir * g0, a + dir * g1, h - door_h, WALL_T, wm, door_h
			)
			parent.add_child(lintel)
			var cap := ArchGeom.box_between(
				a + dir * g0, a + dir * g1, 0.28, WALL_T + 0.08, parapet_m, h - 0.02
			)
			parent.add_child(cap)
		cur = maxf(cur, g1)
	if seg_l - cur > 0.05:
		_build_wall_span(parent, a + dir * cur, b, h, wm, theme)


func _build_wall_span(
	parent: Node3D,
	p0: Vector2,
	p1: Vector2,
	h: float,
	wall_mat: Material,
	theme: String
) -> void:
	var seg_l := p0.distance_to(p1)
	if theme in ["immeuble_aubel", "mall_aubel", "conference_aubel"] and seg_l >= 3.2 and h >= 2.8:
		var bay_s := 4.2 if theme == "immeuble_aubel" else 6.0
		_build_windowed_wall(parent, p0, p1, h, wall_mat, bay_s)
		return
	parent.add_child(ArchGeom.box_between(p0, p1, h, WALL_T, wall_mat, 0.0))
	var trim := _mats.material("mullion")
	# Plinthe basse + corniche + acrotère toiture réaliste
	parent.add_child(ArchGeom.box_between(p0, p1, 0.22, WALL_T + 0.06, trim, 0.0))
	parent.add_child(ArchGeom.box_between(p0, p1, 0.28, WALL_T + 0.08, trim, h - 0.02))
	if theme == "station_aubel":
		var metro_blue := _mats.material("station_metro_blue")
		parent.add_child(ArchGeom.box_between(p0, p1, 0.55, WALL_T + 0.05, metro_blue, 1.85))


func _build_windowed_wall(
	parent: Node3D,
	p0: Vector2,
	p1: Vector2,
	h: float,
	wall_mat: Material,
	bay_spacing: float
) -> void:
	var seg_l := p0.distance_to(p1)
	var dir := (p1 - p0) / seg_l
	var sill_h := 0.95
	var head_h := maxf(h - 2.85, 0.60)
	var win_h := maxf(h - sill_h - head_h, 1.0)
	var trim := _mats.material("mullion")
	var glass := _mats.material("facade_glass")
	parent.add_child(ArchGeom.box_between(p0, p1, sill_h, WALL_T, wall_mat, 0.0))
	parent.add_child(ArchGeom.box_between(p0, p1, head_h, WALL_T, wall_mat, sill_h + win_h))
	parent.add_child(ArchGeom.box_between(p0, p1, 0.28, WALL_T + 0.08, trim, h - 0.02))
	var bays := maxi(1, int(floor(seg_l / bay_spacing)))
	var bay_l := seg_l / float(bays)
	var pier_w := clampf(bay_l * 0.28, 0.70, 1.40)
	for bi in range(bays):
		var t0 := float(bi) * bay_l
		var t1 := float(bi + 1) * bay_l
		var w0 := t0 + pier_w * 0.5
		var w1 := t1 - pier_w * 0.5
		if w0 > t0 + 0.05:
			var pa := ArchGeom.box_between(
				p0 + dir * t0, p0 + dir * w0, win_h, WALL_T, wall_mat, sill_h
			)
			parent.add_child(pa)
		if w1 - w0 > 0.60:
			var wp0 := p0 + dir * w0
			var wp1 := p0 + dir * w1
			# Encadrement vitré encastré (appui, linteau, meneau central, vitrage)
			parent.add_child(ArchGeom.box_between(wp0, wp1, 0.08, WALL_T + 0.06, trim, sill_h))
			var top_y := sill_h + win_h - 0.08
			parent.add_child(ArchGeom.box_between(wp0, wp1, 0.08, WALL_T + 0.06, trim, top_y))
			var gp := ArchGeom.box_between(wp0, wp1, win_h - 0.16, 0.07, glass, sill_h + 0.08)
			gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(gp)
			var mid := (wp0 + wp1) * 0.5
			var mul := ArchGeom.box(Vector3(0.06, win_h - 0.16, 0.12))
			ArchGeom.part(parent, mul, trim, Vector3(mid.x, sill_h + win_h * 0.5, mid.y))
		if t1 > w1 + 0.05:
			var pb := ArchGeom.box_between(
				p0 + dir * w1, p0 + dir * t1, win_h, WALL_T, wall_mat, sill_h
			)
			parent.add_child(pb)


func _build_door_portal(parent: Node3D, pt: Dictionary, h: float, theme: String) -> void:
	var seg: Array = pt.get("segment", [])
	if seg.size() < 2:
		return
	var p := Vector2(float(seg[0][0]), float(seg[0][1]))
	var q := Vector2(float(seg[1][0]), float(seg[1][1]))
	var span := p.distance_to(q)
	if span < 0.4:
		return
	var rot_y := atan2(-(q.y - p.y), q.x - p.x)
	var door_h := minf(2.40, h - 0.35)
	var is_imm := (theme == "immeuble_aubel")
	var frame_mat := _mats.material("door_frame") if is_imm else _mats.material("mullion")
	var wall_mat := _mats.material("drywall") if is_imm else _mats.wall_material_for_theme(theme)
	for j in [p, q]:
		var jp: Vector2 = j
		var jmesh := ArchGeom.box(Vector3(0.14, door_h, WALL_T + 0.08))
		var jamb := ArchGeom.part(parent, jmesh, frame_mat, Vector3(jp.x, door_h * 0.5, jp.y))
		jamb.rotation.y = rot_y
	parent.add_child(ArchGeom.box_between(p, q, 0.12, WALL_T + 0.08, frame_mat, door_h - 0.04))
	if h > door_h + 0.08:
		var top_h := h - door_h - 0.08
		parent.add_child(ArchGeom.box_between(p, q, top_h, WALL_T, wall_mat, door_h + 0.08))
	parent.add_child(ArchGeom.box_between(p, q, 0.02, WALL_T + 0.04, frame_mat, 0.0))


func _build_atrium_rails(root: Node3D, holes: Array, rails: Array) -> void:
	var glass_mat := _mats.material("glass")
	var steel_mat := _mats.material("steel")
	var trim_mat := _mats.material("mullion")
	var post_m := ArchGeom.box(Vector3(0.06, 1.08, 0.06))
	for hp in holes:
		var poly: PackedVector2Array = hp
		for i in range(poly.size()):
			var a2 := poly[i]
			var b2 := poly[(i + 1) % poly.size()]
			var seg_l := a2.distance_to(b2)
			if seg_l < 0.2:
				continue
			var curb := ArchGeom.box_between(a2, b2, 0.12, 0.14, steel_mat, 0.0)
			root.add_child(curb)
			rails.append(curb)
			var glass_rail := ArchGeom.box_between(a2, b2, 0.92, 0.04, glass_mat, 0.12)
			glass_rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(glass_rail)
			rails.append(glass_rail)
			var cap := ArchGeom.box_between(a2, b2, 0.06, 0.10, trim_mat, 1.04)
			root.add_child(cap)
			rails.append(cap)
			var posts := maxi(2, int(round(seg_l / 2.2)))
			for p_i in range(posts + 1):
				var p2 := a2.lerp(b2, float(p_i) / float(posts))
				var post := ArchGeom.part(root, post_m, steel_mat, Vector3(p2.x, 0.54, p2.y))
				rails.append(post)


func _build_columns(
	parent: Node3D,
	outline: PackedVector2Array,
	holes: Array,
	h: float,
	theme: String
) -> void:
	var col_mesh := CylinderMesh.new()
	col_mesh.top_radius = 0.24
	col_mesh.bottom_radius = 0.24
	col_mesh.height = h
	col_mesh.radial_segments = 16
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.30
	base_mesh.bottom_radius = 0.32
	base_mesh.height = 0.26
	base_mesh.radial_segments = 16
	var is_mus := (theme == "museum_aubel")
	var col_mat := _mats.material("museum_basalt") if is_mus else _mats.material("plaster")
	var collar_mat := _mats.material("brass") if is_mus else _mats.material("mullion")
	var placed: Array[Vector2] = []
	for hp in holes:
		for pt in hp as PackedVector2Array:
			var dup := false
			for q in placed:
				if q.distance_to(pt) < 1.5:
					dup = true
					break
			if dup:
				continue
			placed.append(pt)
			ArchGeom.part(parent, col_mesh, col_mat, Vector3(pt.x, h * 0.5, pt.y))
			ArchGeom.part(parent, base_mesh, collar_mat, Vector3(pt.x, 0.13, pt.y))
	var pil_mesh := ArchGeom.box(Vector3(0.42, h, 0.42))
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var seg_l := a.distance_to(b)
		if seg_l < 10.0:
			continue
		var steps := int(seg_l / 9.0)
		for s in range(1, steps):
			var p2 := a.lerp(b, float(s) / float(steps))
			ArchGeom.part(parent, pil_mesh, col_mat, Vector3(p2.x, h * 0.5, p2.y))


func _build_ceiling_lighting(
	roof: Node3D,
	outline: PackedVector2Array,
	holes: Array,
	spaces: Array,
	h: float,
	theme: String
) -> void:
	var ceil_mat := _mats.material("ceiling")
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if a.distance_to(b) > 0.5:
			var soffit := ArchGeom.box_between(a, b, 0.16, 0.70, ceil_mat, h - 0.16)
			soffit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			roof.add_child(soffit)
	var use_fluo := theme in ["station_aubel", "immeuble_aubel"]
	var has_fluo := _assets.has_model("fluorescent_light")
	var lamp_key := "fluorescent_light" if (use_fluo and has_fluo) else "ceiling_lamp"
	if not _assets.has_model(lamp_key):
		return
	var lamp_h := 0.18 if lamp_key == "fluorescent_light" else 0.52
	for sp in spaces:
		var poly := ArchGeom.pv2((sp as Dictionary).get("polygon", []))
		if poly.size() < 3:
			continue
		var sbb := ArchGeom.bbox(poly)
		var nx := clampi(int(sbb.size.x / 14.0), 1, 3)
		var nz := clampi(int(sbb.size.y / 14.0), 1, 2)
		for ix in range(nx):
			for iz in range(nz):
				var pt := Vector2(
					sbb.position.x + (float(ix) + 0.5) * (sbb.size.x / float(nx)),
					sbb.position.y + (float(iz) + 0.5) * (sbb.size.y / float(nz))
				)
				if not Geometry2D.is_point_in_polygon(pt, poly) or _point_in_holes(pt, holes):
					continue
				var lamp := _assets.spawn_ceiling_hung(lamp_key, lamp_h)
				if lamp != null:
					lamp.position = Vector3(pt.x, h - 0.04, pt.y)
					roof.add_child(lamp)


func _point_in_holes(pt: Vector2, holes: Array) -> bool:
	for hp in holes:
		if Geometry2D.is_point_in_polygon(pt, hp as PackedVector2Array):
			return true
	return false


func _mount_exit_safety_props(walls: Node3D, ex: Dictionary, h: float) -> void:
	var seg: Array = ex.get("segment", [])
	if seg.size() < 2:
		return
	var p := Vector2(float(seg[0][0]), float(seg[0][1]))
	var q := Vector2(float(seg[1][0]), float(seg[1][1]))
	var rot_y := atan2(-(q.y - p.y), q.x - p.x)
	var alarm := _assets.spawn_fitted("fire_alarm", 0.24)
	if alarm != null:
		alarm.position = Vector3(p.x, 1.45, p.y)
		alarm.rotation.y = rot_y
		walls.add_child(alarm)
	var cam := _assets.spawn_fitted("security_camera", 0.30)
	if cam != null:
		cam.position = Vector3(q.x, minf(2.9, h - 0.4), q.y)
		cam.rotation.y = rot_y
		walls.add_child(cam)
