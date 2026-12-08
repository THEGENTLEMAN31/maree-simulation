extends RefCounted
## Registre de matériaux PBR et palettes par lieu (Poly Haven + ambientCG).
## Aucune surface mur/sol principale n'utilise de couleur unie sans texture.

const POLY_HAVEN := "res://assets/textures/poly_haven/"
const AMBIENT := "res://assets/textures/ambientcg/"
const EXIT_SIGN_TEX := "res://assets/signage/kenney_game_icons/exit.png"

const KIND_TEX := {
	"hall": "marble_01",
	"atrium": "marble_01",
	"rotonde": "marble_01",
	"foyer": "marble_01",
	"concourse": "interior_tiles",
	"quai": "concrete_floor_01",
	"entree": "interior_tiles",
	"passage": "interior_tiles",
	"food": "interior_tiles",
	"galerie": "herringbone_parquet",
	"gallery": "herringbone_parquet",
	"musee": "herringbone_parquet",
	"auditorium": "Carpet016",
	"boutique": "Carpet016",
	"shop": "Carpet016",
	"bureau": "herringbone_parquet",
	"reunion": "Carpet016",
	"appart": "herringbone_parquet",
	"palier": "concrete_floor_01",
	"couloir": "interior_tiles",
}

var _mat_cache: Dictionary = {}
var _tex_cache: Dictionary = {}


func clear_materials() -> void:
	_mat_cache.clear()


func load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_tex_cache[path] = tex
	return tex


func pbr(
	tex_name: String,
	uv_scale: float,
	triplanar: bool,
	tint: Color = Color.WHITE,
	rough_mult: float = 1.0,
	metallic: float = 0.0
) -> StandardMaterial3D:
	var key := "pbr:%s:%.2f:%s:%s:%.2f:%.2f" % [
		tex_name, uv_scale, str(triplanar), tint.to_html(true), rough_mult, metallic
	]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	var color_p := ""
	var nor_p := ""
	var rough_p := ""
	var ao_p := ""
	if tex_name == "Carpet016":
		color_p = AMBIENT + "Carpet016/Carpet016_Color.jpg"
		nor_p = AMBIENT + "Carpet016/Carpet016_NormalGL.jpg"
		rough_p = AMBIENT + "Carpet016/Carpet016_Roughness.jpg"
		ao_p = AMBIENT + "Carpet016/Carpet016_AmbientOcclusion.jpg"
	else:
		var base := POLY_HAVEN + "%s/%s_" % [tex_name, tex_name]
		color_p = base + "diff_1k.jpg"
		nor_p = base + "nor_gl_1k.jpg"
		rough_p = base + "arm_1k.jpg"
	var albedo_tex := load_tex(color_p)
	if albedo_tex != null:
		mat.albedo_texture = albedo_tex
	var nor_tex := load_tex(nor_p)
	if nor_tex != null:
		mat.normal_enabled = true
		mat.normal_texture = nor_tex
		mat.normal_scale = 0.85
	var rough_tex := load_tex(rough_p)
	if rough_tex != null:
		mat.roughness_texture = rough_tex
		mat.roughness_texture_channel = (
			BaseMaterial3D.TEXTURE_CHANNEL_RED
			if tex_name == "Carpet016"
			else BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		)
	if not ao_p.is_empty():
		var ao_tex := load_tex(ao_p)
		if ao_tex != null:
			mat.ao_enabled = true
			mat.ao_texture = ao_tex
	mat.roughness = rough_mult
	mat.metallic = metallic
	mat.uv1_triplanar = triplanar
	mat.uv1_scale = Vector3.ONE * uv_scale
	_mat_cache[key] = mat
	return mat


func floor_material_for_space(theme: String, sid: String, kind: String) -> StandardMaterial3D:
	var res: StandardMaterial3D = null
	match theme:
		"immeuble_aubel":
			if sid.contains("HALL") or kind == "hall":
				res = pbr("marble_01", 1.0, false, Color(0.76, 0.74, 0.70))
			elif sid.contains("COULOIR") or kind in ["passage", "couloir"]:
				res = pbr("interior_tiles", 1.0, false, Color(0.70, 0.68, 0.65))
			elif sid.contains("REUNION") or kind == "reunion":
				res = pbr("Carpet016", 1.0, false, Color("#2c3a4b"))
			elif sid.contains("PALIER") or kind == "palier":
				res = pbr("concrete_floor_01", 1.0, false, Color(0.62, 0.61, 0.60))
			else:
				res = pbr("herringbone_parquet", 1.0, false, Color(0.76, 0.68, 0.56))
		"mall_aubel":
			if kind in ["hall", "atrium"]:
				res = pbr("marble_01", 1.0, false, Color(0.78, 0.76, 0.72))
			elif kind in ["passage", "food", "galerie"]:
				res = pbr("interior_tiles", 1.0, false, Color(0.74, 0.72, 0.68))
		"museum_aubel":
			if sid.contains("ENTREE") or kind == "hall":
				res = pbr("concrete_floor_01", 1.0, false, Color("#2a303c"))
			elif sid.contains("ROTONDE") or kind == "rotonde":
				res = pbr("marble_01", 1.0, false, Color(0.70, 0.68, 0.64))
			else:
				res = pbr("herringbone_parquet", 1.0, false, Color(0.74, 0.62, 0.46))
		"station_aubel":
			if sid.contains("QUAI"):
				res = pbr("concrete_floor_01", 1.0, false, Color(0.54, 0.58, 0.63))
			elif sid.contains("PORTIQUES"):
				res = pbr("interior_tiles", 1.0, false, Color(0.64, 0.69, 0.74))
			else:
				res = pbr("concrete_floor_01", 1.0, false, Color(0.62, 0.65, 0.69))
		"conference_aubel":
			if sid.contains("AUDITORIUM"):
				res = pbr("Carpet016", 1.0, false, Color("#1e2d45"))
			elif sid.contains("FOYER") or kind == "entree":
				res = pbr("marble_01", 1.0, false, Color(0.74, 0.75, 0.77))
			else:
				res = pbr("interior_tiles", 1.0, false, Color(0.68, 0.70, 0.74))
	return res if res != null else _floor_material_by_kind(kind)


func _floor_material_by_kind(kind: String) -> StandardMaterial3D:
	var tex: String = str(KIND_TEX.get(kind, ""))
	if tex.is_empty():
		for k in KIND_TEX:
			if kind.contains(str(k)):
				tex = str(KIND_TEX[k])
				break
	if tex.is_empty():
		tex = "concrete_floor_01"
	var tint := Color(0.72, 0.68, 0.62) if tex == "herringbone_parquet" else Color(0.74, 0.73, 0.70)
	return pbr(tex, 1.0, false, tint)


func wall_material_for_theme(theme: String) -> StandardMaterial3D:
	match theme:
		"immeuble_aubel":
			return material("terracotta_brick")
		"station_aubel":
			return material("station_tile_white")
		"museum_aubel":
			return material("museum_wall")
		"conference_aubel":
			return material("conference_wall")
		_:
			return material("plaster")


func material(key: String) -> StandardMaterial3D:
	var k := "mat:" + key
	if _mat_cache.has(k):
		return _mat_cache[k] as StandardMaterial3D
	var m := _build_material(key)
	_mat_cache[k] = m
	return m


func _build_material(key: String) -> StandardMaterial3D:
	var m: StandardMaterial3D = null
	match key:
		"terracotta_brick":
			m = pbr("brick_wall_001", 0.42, true, Color("#b56548"), 0.88)
		"terracotta_shell":
			m = _alpha_mat(Color(0.64, 0.31, 0.19, 0.24), 0.76, 0.0)
		"facade_glass":
			m = _alpha_mat(Color(0.36, 0.56, 0.72, 0.42), 0.10, 0.22)
		"facade_concrete_tile":
			m = pbr("concrete_tile_facade", 0.26, true, Color("#8f98a3"), 0.82)
		"facade_rect_tiles":
			m = pbr("rectangular_facade_tiles", 0.28, true, Color("#a39c92"), 0.80)
		"plaza_paving":
			m = pbr("precast_stone_paving", 0.25, true, Color("#7e8286"), 0.86)
		"drywall":
			m = pbr("white_plaster_02", 0.35, true, Color("#c9c3b8"))
		"door_frame":
			m = _metal_mat(Color("#3b2f2a"), 0.46, 0.12)
		"desk_top":
			m = pbr("wooden_panels", 0.4, true, Color("#ad8962"))
		"plaster":
			m = pbr("white_plaster_02", 0.3, true, Color("#ccc6bc"))
		"ceiling":
			m = pbr("ceiling_interior", 0.35, true, Color("#c8c6c0"), 0.92)
		"museum_wall":
			m = pbr("white_plaster_02", 0.3, true, Color("#b5b0a6"))
		"museum_charcoal":
			m = pbr("white_plaster_02", 0.35, true, Color("#2c333f"), 0.80)
		"museum_basalt":
			m = pbr("concrete_floor_01", 0.4, true, Color("#232934"), 0.62)
		"station_tile_white":
			m = pbr("interior_tiles", 0.45, true, Color("#bfc8d1"))
		"station_metro_blue":
			m = _metal_mat(Color("#1d4ed8"), 0.32, 0.12)
		"conference_wall":
			m = pbr("wooden_panels", 0.32, true, Color("#56483e"), 0.78)
		"auditorium_riser":
			m = pbr("Carpet016", 0.5, true, Color("#1b2538"), 0.90)
		"stage_wood":
			m = pbr("wooden_panels", 0.35, true, Color("#5c4033"))
		"wood":
			m = pbr("wooden_panels", 0.3, true, Color("#b09c80"))
		"concrete":
			m = pbr("concrete_panels", 0.3, true, Color("#98a0ab"))
		"slab":
			m = pbr("concrete_floor_01", 0.25, true, Color("#7c848f"))
		"steel":
			m = _metal_mat(Color("#4a5568"), 0.36, 0.72)
		"mullion":
			m = _metal_mat(Color("#242c37"), 0.34, 0.55)
		"brass":
			m = _metal_mat(Color("#c89b3c"), 0.26, 0.80)
		"plinth_dark":
			m = pbr("concrete_panels", 0.5, true, Color("#374151"), 0.68)
		"glass":
			m = _alpha_mat(Color(0.55, 0.78, 0.94, 0.32), 0.08, 0.10)
		"storefront_glass":
			m = _alpha_mat(Color(0.62, 0.80, 0.92, 0.36), 0.08, 0.18)
		"interior_glow":
			m = _alpha_mat(Color(1.0, 0.93, 0.78, 0.28), 0.5, 0.0)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.90, 0.72)
			m.emission_energy_multiplier = 0.45
		"cutaway_deck":
			m = _alpha_mat(Color(0.76, 0.86, 0.96, 0.22), 0.2, 0.05)
		"asphalt":
			m = pbr("asphalt_02", 0.18, true, Color(0.24, 0.27, 0.31), 0.95)
		"plaza_ground":
			m = pbr("asphalt_02", 0.08, true, Color(0.22, 0.25, 0.29), 0.95)
		"plaza_accent":
			m = pbr("precast_stone_paving", 0.35, true, Color(0.62, 0.65, 0.69), 0.85)
		"track_ballast":
			m = pbr("concrete_floor_01", 0.6, true, Color(0.22, 0.21, 0.20), 0.96)
		"grass":
			m = _metal_mat(Color("#3f743b"), 0.92, 0.0)
		"bark":
			m = pbr("wooden_panels", 0.8, true, Color("#5b4433"), 0.92)
		"foliage":
			m = _metal_mat(Color("#34683a"), 0.88, 0.0)
		"water":
			m = _alpha_mat(Color(0.18, 0.42, 0.56, 0.78), 0.08, 0.15)
		"context_building":
			m = pbr("concrete_panels", 0.22, true, Color(0.32, 0.36, 0.42), 0.90)
		"context_window":
			m = _metal_mat(Color(0.13, 0.17, 0.23), 0.42, 0.15)
		"crosswalk_white":
			m = _metal_mat(Color(0.84, 0.86, 0.88), 0.72, 0.0)
		"dark":
			m = _metal_mat(Color("#262b33"), 0.65, 0.05)
		"white":
			m = pbr("white_plaster_02", 0.4, true, Color("#c8c4bc"), 0.72)
		_:
			m = StandardMaterial3D.new()
	return m


func _metal_mat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m


func _alpha_mat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = rough
	m.metallic = met
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func unshaded(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	if col.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
