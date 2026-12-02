class_name MareeActor
extends Node3D
## Un personnage 3D : corps animé Quaternius + anneau discret (sélection/optionnel)
## + dispersion réaliste sur le trottoir puis fondu hors-champ après évacuation.

var aid: String = ""
var archetype: String = "visiteur"
var body: Node3D
var ground: Node3D
var chevron: MeshInstance3D
var ring: MeshInstance3D
var threat: MeshInstance3D
var ring_mat: StandardMaterial3D
var chev_mat: StandardMaterial3D
var threat_mat: StandardMaterial3D
var anim: AnimationPlayer
var roles: Dictionary = {}
var cur_role: String = ""
var fallback_rig: bool = false
var goal: Vector3 = Vector3.ZERO
var vel: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var ground_yaw: float = 0.0
var phase: float = 0.0
var anim_offset: float = 0.0
var speed_jitter: float = 1.0
var speed: float = 0.0
var intention: String = ""
var emote_until: float = 0.0
var hesitate_until: float = 0.0
var evacuated: bool = false
var threatened: bool = false
var selected: bool = false
var show_belief_ring: bool = false
var level_id: String = "L0"
var snapped: bool = false
var ext_waypoints: Array[Vector3] = []
var ext_arrived: bool = false
var ext_fading: bool = false
var ext_fade_t: float = 0.0
var ext_despawned: bool = false
var ext_look_at: Vector3 = Vector3.ZERO
var ext_wave_next: float = 0.0
var ext_wave_period: float = 11.0


func step(delta: float, now: float, face_to: Variant) -> void:
	var show_markers: bool = selected or show_belief_ring
	ring.visible = show_markers
	chevron.visible = show_markers
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	chev_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var prev: Vector3 = position
	if not snapped:
		position = goal
		snapped = true
	else:
		position = position.lerp(goal, 1.0 - exp(-delta * 5.4))
	var v: Vector3 = (position - prev) / maxf(delta, 0.0001)
	vel = vel.lerp(v, 1.0 - exp(-delta * 7.5))
	speed = Vector2(vel.x, vel.z).length()
	if speed > 0.16:
		yaw = lerp_angle(yaw, atan2(vel.x, vel.z), 1.0 - exp(-delta * 8.2))
	elif face_to is Vector3:
		var df: Vector3 = (face_to as Vector3) - position
		if Vector2(df.x, df.z).length() > 0.4:
			yaw = lerp_angle(yaw, atan2(df.x, df.z), 1.0 - exp(-delta * 4.2))
	body.rotation.y = yaw
	var gy: float = yaw
	if face_to is Vector3:
		var d: Vector3 = (face_to as Vector3) - position
		if Vector2(d.x, d.z).length() > 0.5:
			gy = atan2(d.x, d.z)
	ground_yaw = lerp_angle(ground_yaw, gy, 1.0 - exp(-delta * 8.0))
	chevron.rotation.y = ground_yaw
	phase += delta * (4.0 + speed * 3.0)
	var want: String = "idle"
	if emote_until > now or (hesitate_until > now and speed < 0.25):
		want = "emote"
	elif speed > 1.85 or (threatened and speed > 0.45):
		want = "sprint"
	elif speed > 0.22:
		want = "walk"
	_play(want)
	if fallback_rig:
		body.position.y = absf(sin(phase)) * 0.06 * clampf(speed, 0.0, 2.0)
		body.rotation.z = sin(phase) * 0.05 * clampf(speed, 0.0, 2.0)
	var s: float = 1.18 if selected else 1.0
	ring.scale = ring.scale.lerp(Vector3(s, 0.22, s), 1.0 - exp(-delta * 10.0))
	threat.visible = threatened and not evacuated and show_markers
	if threat.visible:
		var k: float = 0.5 + 0.5 * sin(now * 6.0)
		threat_mat.albedo_color = Color(1.0, 0.18, 0.18, 0.28 + 0.35 * k)
		threat.scale = Vector3.ONE * (1.0 + 0.18 * k)


func step_evacuated(delta: float, _now: float) -> void:
	if ext_despawned:
		visible = false
		return
	visible = true
	threatened = false
	threat.visible = false
	ring.visible = selected or show_belief_ring
	chevron.visible = false
	ring_mat.albedo_color = Color(0.06, 0.73, 0.51, 0.65)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if not ext_arrived and not ext_waypoints.is_empty():
		_step_street_dispersal(delta)
	else:
		_step_fade_out(delta)
	if fallback_rig:
		var amp: float = clampf(speed, 0.0, 2.0) if not ext_arrived else 0.0
		body.position.y = absf(sin(phase)) * 0.06 * amp
		body.rotation.z = sin(phase) * 0.05 * amp
	var s: float = 1.18 if selected else 1.0
	ring.scale = ring.scale.lerp(Vector3(s, 0.22, s), 1.0 - exp(-maxf(delta, 0.016) * 10.0))


func set_belief(c: Color) -> void:
	ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.72)
	chev_mat.albedo_color = Color(c.r, c.g, c.b, 0.72)


func _step_street_dispersal(delta: float) -> void:
	var wp: Vector3 = ext_waypoints[0]
	var to_wp: Vector3 = wp - position
	var hdist: float = Vector2(to_wp.x, to_wp.z).length()
	if delta <= 0.0:
		speed = 0.0
		_play("idle")
		return
	if hdist <= 0.18:
		position = wp
		ext_waypoints.remove_at(0)
		if ext_waypoints.is_empty():
			ext_arrived = true
			ext_fading = true
			ext_fade_t = 0.0
		return
	var walk_spd: float = 1.65 * speed_jitter
	var step_d: float = minf(walk_spd * delta, hdist)
	var dir: Vector2 = Vector2(to_wp.x, to_wp.z) / maxf(hdist, 0.0001)
	var ratio: float = clampf(step_d / maxf(hdist, 0.0001), 0.0, 1.0)
	var next_y: float = lerpf(position.y, wp.y, ratio)
	position = Vector3(position.x + dir.x * step_d, next_y, position.z + dir.y * step_d)
	speed = walk_spd
	yaw = lerp_angle(yaw, atan2(dir.x, dir.y), 1.0 - exp(-delta * 8.5))
	ground_yaw = yaw
	chevron.rotation.y = ground_yaw
	body.rotation.y = yaw
	phase += delta * (4.0 + speed * 3.0)
	_play("walk")


func _step_fade_out(delta: float) -> void:
	ext_arrived = true
	ext_fading = true
	if delta <= 0.0:
		return
	ext_fade_t += delta
	var k: float = clampf(1.0 - ext_fade_t / 1.2, 0.0, 1.0)
	body.scale = Vector3.ONE * maxf(k, 0.01)
	_play("walk")
	if ext_fade_t >= 1.2:
		ext_despawned = true
		visible = false


func _play(role: String) -> void:
	var switched: bool = (role != cur_role)
	cur_role = role
	if anim == null or not roles.has(role):
		return
	var anim_name: String = str(roles[role])
	if switched:
		anim.play(anim_name, 0.24)
		if role != "emote":
			var an: Animation = anim.get_animation(anim_name)
			if an != null and an.length > 0.05:
				anim.advance(anim_offset * an.length)
	if role == "walk":
		anim.speed_scale = clampf((speed / 1.35) * speed_jitter, 0.7, 1.6)
	elif role == "sprint":
		anim.speed_scale = clampf((speed / 2.2) * speed_jitter, 0.85, 1.6)
	elif role == "idle":
		anim.speed_scale = clampf(0.85 + 0.3 * anim_offset, 0.8, 1.15)
	else:
		anim.speed_scale = 1.0
