extends RefCounted
## Décors d'obstacles distinctifs pour chacun des 5 lieux :
## mall_aubel, museum_aubel, station_aubel, conference_aubel, immeuble_aubel.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")

const SHOP_KINDS := ["boutique", "shop", "vitrine", "kiosk", "kiosque", "food", "cafe", "booth"]

var _mats: MatLib
var _assets: AssetCat


func _init(mats: MatLib, assets: AssetCat) -> void:
	_mats = mats
	_assets = assets


func decorate_obstacles(walls: Node3D, obstacles: Array, theme: String) -> void:
	var ob_idx := 0
	for ob in obstacles:
		var obd: Dictionary = ob
		var poly := ArchGeom.pv2(obd.get("polygon", []))
		if poly.size() < 3:
			continue
		var oid := ArchGeom.s_get(obd, "id", "O_%d" % ob_idx)
		var oh := float(obd.get("height", 3.0))
		var okind := ArchGeom.s_get(obd, "kind", "boutique").to_lower()
		_dispatch_obstacle(walls, poly, oh, okind, oid, ob_idx, theme)
		ob_idx += 1


func _dispatch_obstacle(
	walls: Node3D,
	poly: PackedVector2Array,
	oh: float,
	okind: String,
	oid: String,
	ob_idx: int,
	theme: String
) -> void:
	if theme == "station_aubel" and (
		oid.contains("PORTIQUE") or okind in ["turnstile", "portique", "island", "barrier"]
	):
		_build_turnstile_island(walls, poly, oh)
	elif theme == "conference_aubel" and oid.contains("SCENE"):
		_build_conference_stage(walls, poly, oh)
	elif theme == "conference_aubel" and oid.contains("GRADINS"):
		_build_auditorium_gradins(walls, poly, oh)
	elif theme == "immeuble_aubel" and okind in ["desk", "bureau", "table"]:
		_build_office_desk(walls, poly, oh)
	elif theme == "immeuble_aubel" and okind in ["shelf", "armoire", "storage"]:
		_build_office_shelf(walls, poly, oh)
	elif okind in SHOP_KINDS and oh >= 1.8:
		_build_glazed_storefront(walls, poly, oh, okind, oid, ob_idx, theme)
	elif okind in ["turnstile", "portique", "island", "barrier"]:
		_build_turnstile_island(walls, poly, oh)
	elif okind in ["socle", "plinth", "display", "sculpture"]:
		_build_display_plinth(walls, poly, oh, theme == "museum_aubel")
	elif okind in ["desk", "caisse", "banc"]:
		_build_office_desk(walls, poly, oh)
	else:
		_build_partition_obstacle(walls, poly, oh, okind, ob_idx, theme)


func _build_partition_obstacle(
	walls: Node3D,
	poly: PackedVector2Array,
	oh: float,
	okind: String,
	ob_idx: int,
	theme: String
) -> void:
	var is_part := okind in ["partition", "wall", "mur"]
	var mat := _mats.material("concrete")
	if theme == "museum_aubel" and is_part:
		mat = _mats.material("museum_charcoal")
	elif theme == "immeuble_aubel" and is_part:
		mat = _mats.material("drywall")
	elif is_part:
		mat = _mats.material("plaster")
	elif okind in ["stage", "seating", "auditorium"]:
		mat = _mats.material("wood")
	walls.add_child(ArchGeom.prism(poly, oh, mat, 0.0, true))
	var cap_m := (
		_mats.material("door_frame")
		if (theme == "immeuble_aubel" and is_part)
		else _mats.material("mullion")
	)
	walls.add_child(ArchGeom.prism(poly, 0.07, cap_m, oh, false))
	if theme == "museum_aubel" and is_part and oh >= 2.0:
		_mount_framed_artworks(walls, poly, oh, ob_idx)


func _build_glazed_storefront(
	parent: Node3D,
	poly: PackedVector2Array,
	oh: float,
	okind: String,
	oid: String,
	ob_idx: int,
	theme: String
) -> void:
	var plinth_h := minf(0.55, oh * 0.25)
	var fascia_h := minf(0.36, oh * 0.14)
	var glass_h := maxf(oh - plinth_h - fascia_h, 0.4)
	var is_wood := okind in ["food", "cafe", "kiosk", "kiosque"]
	var plinth_mat := _mats.material("wood") if is_wood else _mats.material("plinth_dark")
	parent.add_child(ArchGeom.prism(poly, plinth_h, plinth_mat, 0.0, true))
	var gmat := _mats.material("storefront_glass")
	parent.add_child(ArchGeom.prism(poly, glass_h, gmat, plinth_h, false))
	var fascia_mat := _mats.material("mullion")
	var sign_col := Color("#0d9488")
	if theme == "mall_aubel":
		var palette: Array[Color] = [
			Color("#0d9488"), Color("#c2410c"), Color("#4338ca"), Color("#b45309")
		]
		sign_col = palette[ob_idx % palette.size()]
		fascia_mat = _mats.pbr("concrete_panels", 0.5, true, sign_col, 0.42, 0.12)
	elif theme == "station_aubel":
		fascia_mat = _mats.material("station_metro_blue")
	elif theme == "museum_aubel":
		fascia_mat = _mats.material("museum_charcoal")
	parent.add_child(ArchGeom.prism(poly, fascia_h, fascia_mat, plinth_h + glass_h, true))
	var mullion_mat := _mats.material("mullion")
	var post_mesh := ArchGeom.box(Vector3(0.09, glass_h, 0.09))
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var seg_l := a.distance_to(b)
		if seg_l < 0.15:
			continue
		var steps := maxi(1, int(round(seg_l / 2.6)))
		for s in range(steps):
			var p := a.lerp(b, float(s) / float(steps))
			var ppos := Vector3(p.x, plinth_h + glass_h * 0.5, p.y)
			ArchGeom.part(parent, post_mesh, mullion_mat, ppos)
		var ty := plinth_h + glass_h * 0.68
		parent.add_child(ArchGeom.box_between(a, b, 0.06, 0.09, mullion_mat, ty))
	var meta := {
		"plinth_h": plinth_h, "glass_h": glass_h, "fascia_h": fascia_h, "oh": oh,
		"sign_col": sign_col, "okind": okind, "oid": oid, "ob_idx": ob_idx, "theme": theme,
	}
	_add_storefront_interior(parent, poly, meta)


func _add_storefront_interior(parent: Node3D, poly: PackedVector2Array, meta: Dictionary) -> void:
	var bb := ArchGeom.bbox(poly)
	if bb.size.x <= 1.2 or bb.size.y <= 1.2:
		return
	var c := bb.get_center()
	var plinth_h := float(meta["plinth_h"])
	var glass_h := float(meta["glass_h"])
	var oh := float(meta["oh"])
	var theme := str(meta["theme"])
	# Intérieur de boutique réaliste : étagères Poly Haven + liseré lumineux discret sous plafond
	var strip_m := _mats.emissive(Color("#fef3c7"), 0.75)
	var ssz := Vector3(maxf(bb.size.x - 1.2, 0.5), 0.06, maxf(bb.size.y - 1.2, 0.5))
	var light_y := plinth_h + glass_h - 0.12
	var strip := ArchGeom.part(parent, ArchGeom.box(ssz), strip_m, Vector3(c.x, light_y, c.y))
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shelf := _assets.spawn_fitted("shelf", minf(1.85, oh - 0.5))
	if shelf != null:
		shelf.position = Vector3(c.x, 0.0, c.y)
		parent.add_child(shelf)
	if theme == "museum_aubel" and str(meta["okind"]) == "vitrine":
		var spot := OmniLight3D.new()
		spot.light_color = Color(1.0, 0.90, 0.70)
		spot.light_energy = 1.4
		spot.omni_range = 6.5
		spot.position = Vector3(c.x, oh + 0.7, c.y)
		parent.add_child(spot)


func _build_turnstile_island(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var h := clampf(oh, 0.95, 1.35)
	var bb := ArchGeom.bbox(poly)
	var c := bb.get_center()
	parent.add_child(ArchGeom.prism(poly, h * 0.72, _mats.material("steel"), 0.0, true))
	var gmat := _mats.material("storefront_glass")
	parent.add_child(ArchGeom.prism(poly, h * 0.22, gmat, h * 0.72, false))
	var led_green := _mats.emissive(Color("#22c55e"), 2.0)
	var led_amber := _mats.emissive(Color("#f59e0b"), 2.0)
	var long_x := bb.size.x >= bb.size.y
	var count := maxi(2, int(round((bb.size.x if long_x else bb.size.y) / 1.1)))
	var pmesh := ArchGeom.box(Vector3(0.18, 0.14, 0.18))
	var lmesh := ArchGeom.box(Vector3(0.14, 0.07, 0.14))
	for i in range(count):
		var frac := (float(i) + 0.5) / float(count) - 0.5
		var ox := frac * bb.size.x * 0.8 if long_x else 0.0
		var oz := 0.0 if long_x else frac * bb.size.y * 0.8
		var pos := Vector3(c.x + ox, h + 0.06, c.y + oz)
		var post := ArchGeom.part(parent, pmesh, _mats.material("mullion"), pos)
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lm := led_green if i % 2 == 0 else led_amber
		var led := ArchGeom.part(parent, lmesh, lm, pos + Vector3(0, 0.09, 0))
		led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_display_plinth(
	parent: Node3D,
	poly: PackedVector2Array,
	oh: float,
	with_accent: bool
) -> void:
	var h := clampf(oh, 0.6, 2.2)
	parent.add_child(ArchGeom.prism(poly, 0.14, _mats.material("mullion"), 0.0, true))
	parent.add_child(ArchGeom.prism(poly, maxf(h - 0.14, 0.4), _mats.material("white"), 0.14, true))
	if not with_accent:
		return
	var bb := ArchGeom.bbox(poly)
	var c := bb.get_center()
	var sc := CylinderMesh.new()
	sc.top_radius = 0.24
	sc.bottom_radius = 0.42
	sc.height = 0.95
	sc.radial_segments = 16
	ArchGeom.part(parent, sc, _mats.material("brass"), Vector3(c.x, h + 0.48, c.y))
	var gsz := Vector3(minf(bb.size.x * 0.65, 2.4), 1.25, minf(bb.size.y * 0.65, 2.4))
	var gpos := Vector3(c.x, h + 0.63, c.y)
	var gcase := ArchGeom.part(parent, ArchGeom.box(gsz), _mats.material("storefront_glass"), gpos)
	gcase.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var spot := OmniLight3D.new()
	spot.light_color = Color(1.0, 0.88, 0.66)
	spot.light_energy = 1.65
	spot.omni_range = 7.5
	spot.position = Vector3(c.x, h + 2.2, c.y)
	parent.add_child(spot)


func _mount_framed_artworks(
	parent: Node3D,
	poly: PackedVector2Array,
	oh: float,
	seed_idx: int
) -> void:
	var art_cols: Array[Color] = [
		Color("#1d4ed8"), Color("#b45309"), Color("#991b1b"), Color("#047857"), Color("#4338ca")
	]
	var frame_mat := _mats.material("brass")
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var seg_l := a.distance_to(b)
		if seg_l < 2.2:
			continue
		var mid := (a + b) * 0.5
		var dir := (b - a).normalized()
		var nrm := Vector2(dir.y, -dir.x)
		if Geometry2D.is_point_in_polygon(mid + nrm * 0.25, poly):
			nrm = -nrm
		var art_w := minf(seg_l * 0.55, 2.2)
		var art_h := minf(oh * 0.48, 1.35)
		var pos := Vector3(mid.x + nrm.x * 0.08, minf(1.55, oh * 0.58), mid.y + nrm.y * 0.08)
		var rot_y := atan2(-dir.y, dir.x)
		var fmesh := ArchGeom.box(Vector3(art_w + 0.14, art_h + 0.14, 0.06))
		var frame := ArchGeom.part(parent, fmesh, frame_mat, pos)
		frame.rotation.y = rot_y
		var canvas_mat := StandardMaterial3D.new()
		canvas_mat.albedo_color = art_cols[(seed_idx + i) % art_cols.size()]
		canvas_mat.roughness = 0.65
		var cmesh := ArchGeom.box(Vector3(art_w, art_h, 0.08))
		var canvas := ArchGeom.part(parent, cmesh, canvas_mat, pos)
		canvas.rotation.y = rot_y


func _build_auditorium_gradins(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := ArchGeom.bbox(poly)
	var tiers := 3
	var tier_w := bb.size.x / float(tiers)
	var seat_mat := StandardMaterial3D.new()
	seat_mat.albedo_color = Color("#4f46e5")
	seat_mat.roughness = 0.72
	var riser_mat := _mats.material("auditorium_riser")
	var chair_key := "arm_chair" if _assets.has_model("arm_chair") else "lounge_chair"
	var has_chair := _assets.has_model(chair_key)
	var smesh := ArchGeom.box(Vector3(0.46, 0.14, 0.56))
	var bmesh := ArchGeom.box(Vector3(0.12, 0.52, 0.56))
	for t in range(tiers):
		var frac := float(tiers - 1 - t) / float(tiers)
		var step_h := clampf(oh * (0.45 + 0.55 * frac), 0.28, 1.25)
		var cx := bb.position.x + (float(t) + 0.5) * tier_w
		var rmesh := ArchGeom.box(Vector3(tier_w - 0.08, step_h, bb.size.y))
		ArchGeom.part(parent, rmesh, riser_mat, Vector3(cx, step_h * 0.5, bb.get_center().y))
		var n_seats := maxi(3, int(floor(bb.size.y / 0.95)))
		for s in range(n_seats):
			var sz := bb.position.y + (float(s) + 0.5) * (bb.size.y / float(n_seats))
			if has_chair:
				var ch := _assets.spawn_fitted(chair_key, 0.88)
				if ch != null:
					ch.position = Vector3(cx, step_h, sz)
					ch.rotation.y = PI * 0.5
					parent.add_child(ch)
					continue
			ArchGeom.part(parent, smesh, seat_mat, Vector3(cx + 0.08, step_h + 0.22, sz))
			ArchGeom.part(parent, bmesh, seat_mat, Vector3(cx - 0.14, step_h + 0.44, sz))


func _build_conference_stage(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := ArchGeom.bbox(poly)
	var c := bb.get_center()
	var sh := clampf(oh, 0.8, 1.3)
	parent.add_child(ArchGeom.prism(poly, sh, _mats.material("stage_wood"), 0.0, true))
	var edge_led := _mats.emissive(Color("#6366f1"), 1.6)
	var epos := Vector3(bb.position.x + 0.04, sh - 0.08, c.y)
	ArchGeom.part(parent, ArchGeom.box(Vector3(0.08, 0.10, bb.size.y)), edge_led, epos)
	var lpos := Vector3(bb.position.x + 1.0, sh + 0.58, c.y)
	ArchGeom.part(parent, ArchGeom.box(Vector3(0.65, 1.15, 0.9)), _mats.material("mullion"), lpos)
	var screen_w := maxf(bb.size.y * 0.84, 5.5)
	var screen_h := 3.1
	var sx := bb.end.x - 0.35
	var sy := sh + screen_h * 0.5 + 0.45
	var fsz := Vector3(0.18, screen_h + 0.28, screen_w + 0.28)
	ArchGeom.part(parent, ArchGeom.box(fsz), _mats.material("mullion"), Vector3(sx + 0.05, sy, c.y))
	var screen_mat := _mats.emissive(Color("#1e3a8a"), 1.15)
	screen_mat.albedo_color = Color("#1e40af")
	var smesh := ArchGeom.box(Vector3(0.08, screen_h, screen_w))
	var scr := ArchGeom.part(parent, smesh, screen_mat, Vector3(sx - 0.05, sy, c.y))
	scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _assets.has_model("projector_screen"):
		var pscr := _assets.spawn_fitted("projector_screen", screen_h)
		if pscr != null:
			pscr.position = Vector3(sx - 0.18, sh, c.y)
			pscr.rotation.y = -PI * 0.5
			parent.add_child(pscr)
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
	for dz in [-bb.size.y * 0.28, bb.size.y * 0.28]:
		var spot := OmniLight3D.new()
		spot.light_color = Color(1.0, 0.90, 0.72)
		spot.light_energy = 2.1
		spot.omni_range = 12.0
		spot.position = Vector3(c.x - 1.2, sh + 3.4, c.y + dz)
		parent.add_child(spot)


func _build_office_desk(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := ArchGeom.bbox(poly)
	if bb.size == Vector2.ZERO:
		return
	var c := bb.get_center()
	var w := maxf(bb.size.x, 0.8)
	var d := maxf(bb.size.y, 0.6)
	var top_h := clampf(oh, 0.72, 1.2)
	if _assets.has_model("desk"):
		var desk := _assets.spawn_in_box("desk", Vector3(w, top_h, d), true, false)
		if desk != null:
			desk.position = Vector3(c.x, 0.0, c.y)
			parent.add_child(desk)
			if _assets.has_model("laptop"):
				var lap := _assets.spawn_fitted("laptop", 0.28)
				if lap != null:
					lap.position = Vector3(c.x, top_h, c.y)
					parent.add_child(lap)
			return
	var tmesh := ArchGeom.box(Vector3(w, 0.06, d))
	ArchGeom.part(parent, tmesh, _mats.material("desk_top"), Vector3(c.x, top_h - 0.03, c.y))
	var fm := _mats.material("mullion")
	var lmesh := ArchGeom.box(Vector3(0.06, top_h - 0.06, 0.06))
	for sx in [-w * 0.44, w * 0.44]:
		for sz in [-d * 0.40, d * 0.40]:
			ArchGeom.part(parent, lmesh, fm, Vector3(c.x + sx, (top_h - 0.06) * 0.5, c.y + sz))


func _build_office_shelf(parent: Node3D, poly: PackedVector2Array, oh: float) -> void:
	var bb := ArchGeom.bbox(poly)
	if bb.size == Vector2.ZERO:
		return
	var c := bb.get_center()
	var sh := maxf(oh, 1.8)
	var ssz := Vector3(maxf(bb.size.x, 0.7), sh, maxf(bb.size.y, 0.45))
	var shelf_key := "steel_shelf" if _assets.has_model("steel_shelf") else "shelf"
	if _assets.has_model(shelf_key):
		var snode := _assets.spawn_in_box(shelf_key, ssz, true, false)
		if snode != null:
			snode.position = Vector3(c.x, 0.0, c.y)
			parent.add_child(snode)
			return
	ArchGeom.part(parent, ArchGeom.box(ssz), _mats.material("desk_top"), Vector3(c.x, sh * 0.5, c.y))
