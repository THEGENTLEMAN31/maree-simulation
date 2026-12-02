extends RefCounted
## Catalogue typé des assets 3D CC0 (Kenney + Poly Haven) avec cache d'instanciation
## et normalisation AABB (mise à l'échelle par hauteur ou boîte cible).

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")

const PH_BASE := "res://assets/models/poly_haven/"
const K_BASE := "res://assets/models/kenney/"

const MODELS := {
	# Kenney modular-buildings
	"door_glass": K_BASE + "modular-buildings/door-white-glass.glb",
	"window_large": K_BASE + "modular-buildings/window-white-large.glb",
	"building_window": K_BASE + "modular-buildings/building-window-large.glb",
	# Kenney building-kit
	"stairs_open": K_BASE + "building-kit/stairs-open.glb",
	"stairs_sides": K_BASE + "building-kit/stairs-sides.glb",
	"wall_low": K_BASE + "building-kit/wall-low.glb",
	# Kenney platformer-kit
	"ramp": K_BASE + "platformer-kit/platform-ramp.glb",
	"sign": K_BASE + "platformer-kit/sign.glb",
	# Poly Haven interior props, furniture, safety & lighting
	"bench": PH_BASE + "painted_wooden_bench_1k/painted_wooden_bench_1k.gltf",
	"planter": PH_BASE + "planter_box_02_1k/planter_box_02_1k.gltf",
	"trash": PH_BASE + "metal_trash_can_1k/metal_trash_can_1k.gltf",
	"shelf": PH_BASE + "wooden_display_shelves_01_1k/wooden_display_shelves_01_1k.gltf",
	"ceiling_lamp": PH_BASE + "modern_ceiling_lamp_01_1k/modern_ceiling_lamp_01_1k.gltf",
	"desk": PH_BASE + "metal_office_desk_1k/metal_office_desk_1k.gltf",
	"arm_chair": PH_BASE + "modern_arm_chair_01_1k/modern_arm_chair_01_1k.gltf",
	"lounge_chair": PH_BASE + "mid_century_lounge_chair_1k/mid_century_lounge_chair_1k.gltf",
	"sofa": PH_BASE + "sofa_03_1k/sofa_03_1k.gltf",
	"wood_table": PH_BASE + "WoodenTable_02_1k/WoodenTable_02_1k.gltf",
	"cabinet": PH_BASE + "modern_wooden_cabinet_1k/modern_wooden_cabinet_1k.gltf",
	"steel_shelf": PH_BASE + "steel_frame_shelves_01_1k/steel_frame_shelves_01_1k.gltf",
	"projector_screen": PH_BASE + "projector_screen_1k/projector_screen_1k.gltf",
	"laptop": PH_BASE + "classic_laptop_1k/classic_laptop_1k.gltf",
	"fluorescent_light":
		PH_BASE + "mounted_fluorescent_lights_1k/mounted_fluorescent_lights_1k.gltf",
	"street_seating": PH_BASE + "modular_street_seating_1k/modular_street_seating_1k.gltf",
	"potted_plant": PH_BASE + "potted_plant_04_1k/potted_plant_04_1k.gltf",
	"wall_clock": PH_BASE + "wall_clock_1k/wall_clock_1k.gltf",
	"picture_frame": PH_BASE + "standing_picture_frame_01_1k/standing_picture_frame_01_1k.gltf",
	"chalkboard": PH_BASE + "standing_chalkboard_01_1k/standing_chalkboard_01_1k.gltf",
	"fire_alarm": PH_BASE + "fire_alarm_1k/fire_alarm_1k.gltf",
	"security_camera": PH_BASE + "security_camera_01_1k/security_camera_01_1k.gltf",
	"wet_floor_sign": PH_BASE + "WetFloorSign_01_1k/WetFloorSign_01_1k.gltf",
	# Poly Haven exterior urban facades & street props
	"factory_facade": PH_BASE + "modular_factory_facade_1k/modular_factory_facade_1k.gltf",
	"fire_escape": PH_BASE + "modular_fire_escape_1k/modular_fire_escape_1k.gltf",
	"street_lamp": PH_BASE + "street_lamp_01_1k/street_lamp_01_1k.gltf",
	"road_barrier": PH_BASE + "concrete_road_barrier_1k/concrete_road_barrier_1k.gltf",
}

const DEFAULT_HEIGHT := {
	"bench": 0.86,
	"planter": 0.92,
	"trash": 0.82,
	"shelf": 1.85,
	"ceiling_lamp": 0.55,
	"fluorescent_light": 0.18,
	"sign": 1.45,
	"wall_low": 1.05,
	"desk": 0.76,
	"arm_chair": 0.86,
	"lounge_chair": 0.84,
	"sofa": 0.86,
	"wood_table": 0.76,
	"cabinet": 1.15,
	"steel_shelf": 1.90,
	"projector_screen": 2.80,
	"laptop": 0.28,
	"street_seating": 0.82,
	"potted_plant": 1.25,
	"wall_clock": 0.52,
	"picture_frame": 1.65,
	"chalkboard": 1.35,
	"fire_alarm": 0.24,
	"security_camera": 0.30,
	"wet_floor_sign": 0.65,
	"street_lamp": 4.60,
	"road_barrier": 0.95,
}

var _model_cache: Dictionary = {}
var _aabb_cache: Dictionary = {}
var _extra_models: Dictionary = {}


func register_model(key: String, path: String) -> void:
	_extra_models[key] = path


func path_for(key: String) -> String:
	if _extra_models.has(key):
		return str(_extra_models[key])
	return str(MODELS.get(key, ""))


func has_model(key: String) -> bool:
	var p := path_for(key)
	if p.is_empty():
		return false
	return ResourceLoader.exists(p) or FileAccess.file_exists(p)


func instantiate_path(path: String) -> Node3D:
	if path.is_empty():
		return null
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
	var cached: Dictionary = _model_cache[path]
	if cached.has("scene"):
		return (cached["scene"] as PackedScene).instantiate() as Node3D
	if cached.has("doc"):
		return (cached["doc"] as GLTFDocument).generate_scene(cached["state"] as GLTFState) as Node3D
	return null


func model_aabb(node: Node3D) -> AABB:
	var meshes: Array = []
	ArchGeom.find_nodes(node, "MeshInstance3D", meshes)
	var box := AABB()
	var first := true
	for m in meshes:
		var mi: MeshInstance3D = m
		if mi.mesh == null:
			continue
		var b := mi.mesh.get_aabb()
		var xform := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != node:
			if cur is Node3D:
				xform = (cur as Node3D).transform * xform
			cur = cur.get_parent()
		b = xform * b
		box = b if first else box.merge(b)
		first = false
	return box


func _cached_aabb(path: String, inst: Node3D) -> AABB:
	if _aabb_cache.has(path):
		return _aabb_cache[path] as AABB
	var box := model_aabb(inst)
	_aabb_cache[path] = box
	return box


func spawn_fitted(key: String, target_h: float = -1.0) -> Node3D:
	var p := path_for(key)
	var inst := instantiate_path(p)
	if inst == null:
		return null
	var root := Node3D.new()
	root.name = "Asset_" + key
	root.add_child(inst)
	var box := _cached_aabb(p, inst)
	var h := target_h if target_h > 0.0 else float(DEFAULT_HEIGHT.get(key, 1.0))
	if box.size.y > 0.005:
		var s := h / box.size.y
		inst.scale = Vector3.ONE * s
		var center := box.get_center()
		inst.position = Vector3(-center.x * s, -box.position.y * s, -center.z * s)
	return root


func spawn_in_box(
	key: String,
	target_size: Vector3,
	allow_non_uniform: bool = true,
	disable_shadow: bool = false
) -> Node3D:
	var p := path_for(key)
	var inst := instantiate_path(p)
	if inst == null:
		return null
	var root := Node3D.new()
	root.name = "Asset_" + key
	root.add_child(inst)
	var box := _cached_aabb(p, inst)
	if box.size.x > 0.005 and box.size.y > 0.005 and box.size.z > 0.005:
		var sx := target_size.x / box.size.x
		var sy := target_size.y / box.size.y
		var sz := target_size.z / box.size.z
		var sc := Vector3(sx, sy, sz) if allow_non_uniform else Vector3.ONE * minf(sx, minf(sy, sz))
		inst.scale = sc
		var center := box.get_center()
		inst.position = Vector3(-center.x * sc.x, -box.position.y * sc.y, -center.z * sc.z)
	if disable_shadow:
		set_shadows(root, false)
	return root


func spawn_ceiling_hung(key: String, target_h: float = 0.55) -> Node3D:
	var p := path_for(key)
	var inst := instantiate_path(p)
	if inst == null:
		return null
	var root := Node3D.new()
	root.name = "Ceiling_" + key
	root.add_child(inst)
	var box := _cached_aabb(p, inst)
	if box.size.y > 0.005:
		var s := target_h / box.size.y
		inst.scale = Vector3.ONE * s
		var center := box.get_center()
		var top_y := box.position.y + box.size.y
		inst.position = Vector3(-center.x * s, -top_y * s, -center.z * s)
	set_shadows(root, false)
	return root


func set_shadows(node: Node3D, enabled: bool) -> void:
	var meshes: Array = []
	ArchGeom.find_nodes(node, "MeshInstance3D", meshes)
	var mode := (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if enabled
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	for m in meshes:
		(m as MeshInstance3D).cast_shadow = mode
