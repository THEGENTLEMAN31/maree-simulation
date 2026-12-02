class_name ActorScriptModels
extends RefCounted
## Chargement, normalisation AABB (HUMAN_H = 1.72 m), liaison d'animations squelettiques
## (idle/walk/sprint/emote) et tenue d'archétype pour les personnages Quaternius CC0.

const ActorScript = preload("res://scripts/v3/actor_node.gd")
const HUMAN_H: float = 1.72
const CHAR_DIR: String = "res://assets/models/characters/"
const CHAR_FALLBACK_DIR: String = "res://assets/models/kenney/mini-characters/"

const ARCHETYPE_MODEL: Dictionary = {
	"visiteur": 0, "habitue": 1, "famille": 2, "agent_de_securite": 3,
}
const ARCHETYPE_QUATERNIUS: Dictionary = {
	"agent_de_securite": ["quaternius_worker_m.glb"],
	"habitue": ["quaternius_suit_m.glb", "quaternius_suit_f.glb"],
	"famille": ["quaternius_casual_f.glb", "quaternius_casual_m.glb"],
	"visiteur": [
		"quaternius_casual_m.glb", "quaternius_casual_f.glb",
		"quaternius_suit_f.glb", "quaternius_suit_m.glb",
	],
}
const ARCHETYPE_TINT: Dictionary = {
	"visiteur": Color("#64748b"),
	"habitue": Color("#2563eb"),
	"famille": Color("#9333ea"),
	"agent_de_securite": Color("#facc15"),
}

var char_models: Array[String] = []
var _model_cache: Dictionary = {}


static func find_nodes(n: Node, type_name: String, out: Array) -> void:
	if n.is_class(type_name):
		out.append(n)
	for c in n.get_children():
		find_nodes(c, type_name, out)


func scan_character_models() -> Array[String]:
	char_models.clear()
	for base_dir in [CHAR_DIR, CHAR_FALLBACK_DIR]:
		var dir: DirAccess = DirAccess.open(base_dir)
		if dir == null:
			continue
		var files: Array[String] = []
		for f in dir.get_files():
			if f.ends_with(".glb") or f.ends_with(".gltf"):
				files.append(f)
		files.sort()
		for f in files:
			char_models.append(base_dir + f)
		if not char_models.is_empty():
			return char_models
	return char_models


func attach_body(a: ActorScript) -> void:
	var path: String = model_for(a.archetype, a.aid)
	var model: Node3D = instantiate_model(path) if not path.is_empty() else null
	if model != null:
		a.body.add_child(model)
		var box: AABB = model_aabb(model)
		if box.size.y > 0.01:
			var s: float = HUMAN_H / box.size.y
			model.scale = Vector3.ONE * s
			model.position.y = -box.position.y * s
		bind_animations(a, model)
		apply_archetype_outfit(a, model, path)
	else:
		fallback_body(a)


func model_for(archetype: String, aid: String) -> String:
	if char_models.is_empty():
		return ""
	var salt: int = 0
	for ch in aid.to_utf8_buffer():
		salt += ch
	var pref: Array = ARCHETYPE_QUATERNIUS.get(archetype, [])
	if not pref.is_empty():
		var matched: Array[String] = []
		for fn in pref:
			var full: String = CHAR_DIR + str(fn)
			if full in char_models:
				matched.append(full)
		if not matched.is_empty():
			return matched[salt % matched.size()]
	var idx: int = int(ARCHETYPE_MODEL.get(archetype, 0))
	if archetype != "agent_de_securite":
		var n: int = maxi(char_models.size() - 1, 1)
		idx = (idx + salt) % n
	return char_models[idx % char_models.size()]


func instantiate_model(path: String) -> Node3D:
	if not _model_cache.has(path):
		var entry: Dictionary = {}
		if ResourceLoader.exists(path):
			var ps: PackedScene = load(path) as PackedScene
			if ps != null:
				entry = {"scene": ps}
		if entry.is_empty() and FileAccess.file_exists(path):
			var doc: GLTFDocument = GLTFDocument.new()
			var state: GLTFState = GLTFState.new()
			if doc.append_from_file(path, state) == OK:
				entry = {"doc": doc, "state": state}
		_model_cache[path] = entry
	var e: Dictionary = _model_cache[path]
	if e.has("scene"):
		return (e["scene"] as PackedScene).instantiate() as Node3D
	if e.has("doc"):
		return (e["doc"] as GLTFDocument).generate_scene(e["state"]) as Node3D
	return null


func model_aabb(n: Node3D) -> AABB:
	var meshes: Array = []
	find_nodes(n, "MeshInstance3D", meshes)
	var box: AABB = AABB()
	var first: bool = true
	for m in meshes:
		var mi: MeshInstance3D = m
		if mi.mesh == null:
			continue
		var b: AABB = mi.mesh.get_aabb()
		var t: Transform3D = Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != n:
			if cur is Node3D:
				t = (cur as Node3D).transform * t
			cur = cur.get_parent()
		b = t * b
		box = b if first else box.merge(b)
		first = false
	return box


func bind_animations(a: ActorScript, model: Node3D) -> void:
	var players: Array = []
	find_nodes(model, "AnimationPlayer", players)
	if players.is_empty():
		return
	a.anim = players[0]
	var names: PackedStringArray = a.anim.get_animation_list()
	var want: Dictionary = {
		"idle": ["idle"], "walk": ["walk"], "sprint": ["sprint", "run"],
		"emote": ["emote-yes", "wave", "emote", "interact-right"],
	}
	for role in want:
		for cand in want[role]:
			var found: String = ""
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
			var an: Animation = a.anim.get_animation(str(a.roles[role]))
			if an != null:
				an.loop_mode = Animation.LOOP_LINEAR


func apply_archetype_outfit(a: ActorScript, model: Node3D, model_path: String) -> void:
	if a.archetype == "agent_de_securite":
		if model_path.contains("quaternius_worker"):
			return
		var vest: MeshInstance3D = MeshInstance3D.new()
		var vb: BoxMesh = BoxMesh.new()
		vb.size = Vector3(0.36, 0.34, 0.24)
		vest.mesh = vb
		var vm: StandardMaterial3D = StandardMaterial3D.new()
		vm.albedo_color = Color("#facc15")
		vm.emission_enabled = true
		vm.emission = Color("#facc15")
		vm.emission_energy_multiplier = 0.22
		vm.roughness = 0.55
		vest.material_override = vm
		vest.position = Vector3(0.0, 1.15, 0.0)
		vest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		a.body.add_child(vest)
	elif char_models.size() <= 2:
		var tint: Color = ARCHETYPE_TINT.get(a.archetype, Color.WHITE)
		var meshes: Array = []
		find_nodes(model, "MeshInstance3D", meshes)
		for m in meshes:
			var mi: MeshInstance3D = m
			if mi.mesh == null:
				continue
			for si in range(mi.mesh.get_surface_count()):
				var orig: Material = mi.get_active_material(si)
				if orig is StandardMaterial3D:
					var dup: StandardMaterial3D = (orig as StandardMaterial3D).duplicate()
					dup.albedo_color = dup.albedo_color.lerp(tint, 0.28)
					mi.set_surface_override_material(si, dup)


func fallback_body(a: ActorScript) -> void:
	var cols: Dictionary = {
		"visiteur": Color("#8b7e74"), "habitue": Color("#5f7a8a"),
		"famille": Color("#8a6f8f"), "agent_de_securite": Color("#2f4a7a"),
	}
	var skin: StandardMaterial3D = StandardMaterial3D.new()
	skin.albedo_color = Color("#d8b393")
	var cloth: StandardMaterial3D = StandardMaterial3D.new()
	cloth.albedo_color = cols.get(a.archetype, Color("#8b7e74"))
	cloth.roughness = 0.8
	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color("#1e293b")
	var torso: CapsuleMesh = CapsuleMesh.new()
	torso.radius = 0.2
	torso.height = 0.85
	_add_part(a.body, torso, cloth, Vector3(0.0, 1.05, 0.0))
	var legs: CapsuleMesh = CapsuleMesh.new()
	legs.radius = 0.15
	legs.height = 0.8
	_add_part(a.body, legs, dark, Vector3(0.0, 0.4, 0.0))
	var head: SphereMesh = SphereMesh.new()
	head.radius = 0.12
	head.height = 0.24
	_add_part(a.body, head, skin, Vector3(0.0, 1.58, 0.0))
	if a.archetype == "agent_de_securite":
		var vm: StandardMaterial3D = StandardMaterial3D.new()
		vm.albedo_color = Color("#facc15")
		vm.emission_enabled = true
		vm.emission = Color("#facc15")
		vm.emission_energy_multiplier = 0.25
		var vb: BoxMesh = BoxMesh.new()
		vb.size = Vector3(0.44, 0.36, 0.3)
		_add_part(a.body, vb, vm, Vector3(0.0, 1.1, 0.0))
	a.fallback_rig = true


func _add_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi
