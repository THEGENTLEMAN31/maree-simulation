class_name MareeVfxHazards
extends RefCounted
## Effets multi-dangers réalistes : feu multi-couches (flammes additives, braises,
## lumière vacillante, trace carbonisée) et fumée volumétrique à bruit fBM procédural.

var fx_root: Node3D
var hazards: Dictionary = {}

var _smoke_tex: Texture2D
var _flame_tex: Texture2D
var _scorch_tex: Texture2D


func setup(root_node: Node3D) -> void:
	fx_root = root_node
	_ensure_textures()


func clear_all() -> void:
	for hid in hazards:
		var entry: Dictionary = hazards[hid]
		var r: Node3D = entry.get("root")
		if r != null and is_instance_valid(r):
			_clear_meshes(r)
			r.queue_free()
	hazards.clear()


func _clear_meshes(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).mesh = null
	for c in n.get_children():
		_clear_meshes(c)


func first_root() -> Node3D:
	for hid in hazards:
		var r: Node3D = (hazards[hid] as Dictionary).get("root")
		if r != null and is_instance_valid(r):
			return r
	return null


func set_hazard(
	hid: String,
	kind: String,
	pos: Vector2,
	radius: float,
	intensity: float,
	elev: float,
) -> void:
	if fx_root == null:
		return
	_ensure_textures()
	var k_norm: String = "fire" if kind == "fire" else "smoke"
	var rad: float = clampf(radius, 2.0, 35.0)
	var inten: float = clampf(intensity, 0.2, 3.0)
	if hazards.has(hid):
		var old: Dictionary = hazards[hid]
		var same_kind: bool = str(old.get("kind", "")) == k_norm
		var same_rad: bool = absf(float(old.get("radius", 0.0)) - rad) < 0.25
		var same_int: bool = absf(float(old.get("intensity", 0.0)) - inten) < 0.1
		var old_pos: Vector2 = old.get("pos", Vector2.ZERO)
		if same_kind and same_rad and same_int and old_pos.distance_to(pos) < 0.2:
			return
		var old_root: Node3D = old.get("root")
		if old_root != null and is_instance_valid(old_root):
			old_root.queue_free()
	var root: Node3D = Node3D.new()
	root.name = "Hazard_%s" % hid
	root.position = Vector3(pos.x, elev, pos.y)
	fx_root.add_child(root)
	var light: OmniLight3D = null
	var base_energy: float = 0.0
	if k_norm == "fire":
		root.add_child(_build_scorch_decal(rad))
		root.add_child(_build_flame_particles(rad, inten))
		root.add_child(_build_ember_particles(rad, inten))
		light = _build_fire_light(rad, inten)
		base_energy = light.light_energy
		root.add_child(light)
		root.add_child(_build_smoke_column(rad, inten, true))
	else:
		root.add_child(_build_smoke_column(rad, inten, false))
	hazards[hid] = {
		"root": root, "kind": k_norm, "pos": pos, "radius": rad,
		"intensity": inten, "elev": elev, "light": light, "base_energy": base_energy,
	}


func sync_hazards(hazards_map: Dictionary, elev_for_default: float) -> void:
	for hid in hazards.keys():
		if not hazards_map.has(hid):
			var r: Node3D = (hazards[hid] as Dictionary).get("root")
			if r != null and is_instance_valid(r):
				r.queue_free()
			hazards.erase(hid)
	for hid in hazards_map:
		var hd: Dictionary = hazards_map[hid]
		var pos: Vector2 = hd.get("pos", Vector2.ZERO)
		var kind: String = str(hd.get("kind", "smoke"))
		var rad: float = float(hd.get("radius", 8.0))
		var inten: float = float(hd.get("intensity", 1.0))
		var elev: float = float(hd.get("elev", elev_for_default))
		set_hazard(str(hid), kind, pos, rad, inten, elev)


func update(now: float) -> void:
	var idx: int = 0
	for hid in hazards:
		idx += 1
		var entry: Dictionary = hazards[hid]
		var light: OmniLight3D = entry.get("light")
		if light != null and is_instance_valid(light):
			var base_e: float = float(entry.get("base_energy", 1.5))
			var ph: float = float(idx) * 1.7
			var flick: float = (
				0.82
				+ 0.14 * sin(now * 11.3 + ph)
				+ 0.09 * sin(now * 23.7 + ph * 2.1)
				+ 0.05 * cos(now * 37.1 + ph)
			)
			light.light_energy = maxf(base_e * flick, 0.25)


func _build_scorch_decal(radius: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	var sz: float = clampf(radius * 0.62, 1.8, 12.0)
	qm.size = Vector2(sz, sz)
	qm.orientation = PlaneMesh.FACE_Y
	mi.mesh = qm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.04, 0.04, 0.84)
	mat.albedo_texture = _scorch_tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.96
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	mi.position = Vector3(0.0, 0.025, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _build_flame_particles(radius: float, intensity: float) -> GPUParticles3D:
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 22.0
	pm.initial_velocity_min = 1.4 * sqrt(intensity)
	pm.initial_velocity_max = 3.1 * sqrt(intensity)
	pm.gravity = Vector3(0.0, 0.65, 0.0)
	pm.angular_velocity_min = -75.0
	pm.angular_velocity_max = 75.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_height = 0.25
	pm.emission_ring_radius = clampf(radius * 0.22, 0.55, 4.2)
	pm.emission_ring_inner_radius = 0.0
	pm.scale_min = clampf(0.95 * sqrt(intensity), 0.7, 2.2)
	pm.scale_max = clampf(2.15 * sqrt(intensity), 1.3, 4.0)
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, 0.55))
	curve.add_point(Vector2(0.35, 1.05))
	curve.add_point(Vector2(1.0, 0.25))
	var ct: CurveTexture = CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(1.0, 0.97, 0.78, 0.0))
	ramp.add_point(0.12, Color(1.0, 0.92, 0.55, 0.95))
	ramp.add_point(0.42, Color(1.0, 0.48, 0.08, 0.82))
	ramp.add_point(0.75, Color(0.82, 0.14, 0.03, 0.45))
	ramp.set_color(1, Color(0.25, 0.04, 0.02, 0.0))
	var rt: GradientTexture1D = GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.process_material = pm
	gp.amount = clampi(int(round(68.0 * intensity)), 45, 130)
	gp.lifetime = 1.05
	gp.preprocess = 1.2
	gp.visibility_aabb = AABB(Vector3(-16.0, -1.0, -16.0), Vector3(32.0, 12.0, 32.0))
	gp.draw_pass_1 = _make_quad_pass(_flame_tex, true)
	gp.position = Vector3(0.0, 0.28, 0.0)
	return gp


func _build_ember_particles(radius: float, intensity: float) -> GPUParticles3D:
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 38.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 4.5 * sqrt(intensity)
	pm.gravity = Vector3(0.25, -0.35, 0.15)
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = clampf(radius * 0.20, 0.5, 3.6)
	pm.scale_min = 0.06
	pm.scale_max = 0.16
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(1.0, 0.92, 0.55, 0.95))
	ramp.add_point(0.6, Color(1.0, 0.42, 0.08, 0.85))
	ramp.set_color(1, Color(0.6, 0.1, 0.02, 0.0))
	var rt: GradientTexture1D = GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.process_material = pm
	gp.amount = clampi(int(round(50.0 * intensity)), 32, 95)
	gp.lifetime = 2.2
	gp.preprocess = 2.0
	gp.visibility_aabb = AABB(Vector3(-18.0, -1.0, -18.0), Vector3(36.0, 14.0, 36.0))
	gp.draw_pass_1 = _make_quad_pass(_flame_tex, true)
	gp.position = Vector3(0.0, 0.45, 0.0)
	return gp


func _build_smoke_column(radius: float, intensity: float, above_fire: bool) -> GPUParticles3D:
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 28.0 if above_fire else 42.0
	pm.initial_velocity_min = 0.95 if above_fire else 0.55
	pm.initial_velocity_max = (2.1 if above_fire else 1.35) * sqrt(intensity)
	pm.gravity = Vector3(0.18, -0.14, 0.10)
	pm.damping_min = 0.25
	pm.damping_max = 0.55
	pm.angular_velocity_min = -28.0
	pm.angular_velocity_max = 28.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = clampf(radius * (0.28 if above_fire else 0.42), 0.7, 8.5)
	var s_base: float = clampf(radius * 0.26 * sqrt(intensity), 1.6, 6.2)
	pm.scale_min = s_base * 0.65
	pm.scale_max = s_base * 1.25
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, 0.38))
	curve.add_point(Vector2(0.45, 1.0))
	curve.add_point(Vector2(1.0, 1.85))
	var ct: CurveTexture = CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var ramp: Gradient = Gradient.new()
	var peak_a: float = clampf(0.46 + 0.14 * intensity, 0.42, 0.78)
	var dark: Color = (
		Color(0.12, 0.12, 0.13, peak_a) if above_fire else Color(0.24, 0.25, 0.27, peak_a)
	)
	var ash: Color = Color(0.28, 0.28, 0.30, peak_a * 0.55)
	ramp.set_color(0, Color(dark.r, dark.g, dark.b, 0.0))
	ramp.add_point(0.16, dark)
	ramp.add_point(0.62, ash)
	ramp.set_color(1, Color(0.32, 0.33, 0.35, 0.0))
	var rt: GradientTexture1D = GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.process_material = pm
	gp.amount = clampi(int(round(190.0 * clampf(intensity, 0.85, 1.45))), 180, 260)
	gp.lifetime = 5.2
	gp.preprocess = 4.5
	var ext: float = maxf(radius * 2.5, 24.0)
	gp.visibility_aabb = AABB(Vector3(-ext, -2.0, -ext), Vector3(ext * 2.0, 16.0, ext * 2.0))
	gp.draw_pass_1 = _make_quad_pass(_smoke_tex, false)
	gp.position = Vector3(0.0, 1.35 if above_fire else 0.55, 0.0)
	return gp


func _build_fire_light(radius: float, intensity: float) -> OmniLight3D:
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = Color(1.0, 0.42, 0.12)
	light.light_energy = clampf(1.65 * intensity, 0.7, 4.8)
	light.omni_range = clampf(radius * 2.2, 9.0, 42.0)
	light.omni_attenuation = 1.4
	light.position = Vector3(0.0, 1.6, 0.0)
	return light


func _make_quad_pass(tex: Texture2D, additive: bool) -> QuadMesh:
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(1.0, 1.0)
	var qmat: StandardMaterial3D = StandardMaterial3D.new()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.blend_mode = (
		BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	)
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qmat.billboard_keep_scale = true
	qmat.vertex_color_use_as_albedo = true
	qmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	qmat.albedo_texture = tex
	qm.material = qmat
	return qm


func _ensure_textures() -> void:
	if _smoke_tex != null:
		return
	_smoke_tex = _build_fbm_texture(128, 71, 3.4, 1.85, false)
	_flame_tex = _build_fbm_texture(128, 193, 4.2, 1.35, true)
	_scorch_tex = _build_fbm_texture(128, 317, 2.8, 1.45, false)


func _build_fbm_texture(
	sz: int, seed_val: int, freq: float, falloff: float, flame_shape: bool
) -> ImageTexture:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.fractal_lacunarity = 2.1
	noise.fractal_gain = 0.52
	noise.frequency = freq / float(sz)
	var img: Image = Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz) * 0.5
	for y in range(sz):
		for x in range(sz):
			var nx: float = (float(x) - half) / half
			var ny: float = (float(y) - half) / half
			var r: float = sqrt(nx * nx + ny * ny)
			if flame_shape:
				var narrow: float = lerpf(0.75, 1.45, clampf((ny + 1.0) * 0.5, 0.0, 1.0))
				r = sqrt((nx * narrow) * (nx * narrow) + (ny * 0.85) * (ny * 0.85))
			var mask: float = pow(clampf(1.0 - r, 0.0, 1.0), falloff)
			var n01: float = clampf((noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5, 0.0, 1.0)
			var wisp: float = clampf(mask * (0.35 + 0.95 * n01), 0.0, 1.0)
			var lum: float = clampf(0.72 + 0.28 * n01, 0.0, 1.0)
			img.set_pixel(x, y, Color(lum, lum, lum, wisp))
	return ImageTexture.create_from_image(img)
