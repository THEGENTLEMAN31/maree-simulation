extends RefCounted
## Orchestrateur de construction 3D d'un monde MARÉE v3 :
## assemble l'environnement, les niveaux, l'architecture, les décors,
## l'ameublement, les repères, l'extérieur et les liaisons verticales.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const MatLib := preload("res://scripts/v3/material_library.gd")
const AssetCat := preload("res://scripts/v3/asset_catalog.gd")
const ArchBuild := preload("res://scripts/v3/architecture_builder.gd")
const VenueDecor := preload("res://scripts/v3/venue_decorators.gd")
const VenueFurn := preload("res://scripts/v3/venue_furnisher.gd")
const ExtBuild := preload("res://scripts/v3/exterior_builder.gd")

var mats: MatLib = MatLib.new()
var assets: AssetCat = AssetCat.new()
var arch: ArchBuild
var decor: VenueDecor
var furn: VenueFurn
var ext: ExtBuild

var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var fill_light: DirectionalLight3D
var bounce_light: DirectionalLight3D

var level_nodes: Dictionary = {}
var level_order: Array = []
var exit_nodes: Dictionary = {}
var exit_center: Dictionary = {}
var bounds: Rect2 = Rect2(0, 0, 50, 34)
var world_theme: String = "mall_aubel"


func _init() -> void:
	arch = ArchBuild.new(mats, assets)
	decor = VenueDecor.new(mats, assets)
	furn = VenueFurn.new(mats, assets)
	ext = ExtBuild.new(mats, assets)


func build_environment(parent: Node3D) -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_curve = 0.14
	sky_mat.ground_curve = 0.08
	sky_mat.sun_angle_max = 22.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.72
	env.tonemap_white = 4.0
	env.fog_enabled = true
	env.fog_aerial_perspective = 0.35
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	parent.add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 130.0
	sun.shadow_bias = 0.015
	sun.shadow_normal_bias = 0.8
	sun.directional_shadow_blend_splits = true
	parent.add_child(sun)
	fill_light = DirectionalLight3D.new()
	fill_light.name = "SkyFillLight"
	fill_light.rotation_degrees = Vector3(-35, 145, 0)
	parent.add_child(fill_light)
	bounce_light = DirectionalLight3D.new()
	bounce_light.name = "BounceLight"
	bounce_light.rotation_degrees = Vector3(65, 30, 0)
	parent.add_child(bounce_light)
	world_theme = ext.apply_world_atmosphere(
		"mall_aubel", env, sky_mat, sun, fill_light, bounce_light
	)


func clear_world(world_root: Node3D, exterior_root: Node3D) -> void:
	for c in world_root.get_children():
		c.queue_free()
	for c in exterior_root.get_children():
		c.queue_free()
	level_nodes.clear()
	level_order.clear()
	exit_nodes.clear()
	exit_center.clear()
	mats.clear_materials()


func build_world(
	world: Dictionary,
	world_id: String,
	sim_level: String,
	hazards: Array,
	world_root: Node3D,
	exterior_root: Node3D
) -> String:
	clear_world(world_root, exterior_root)
	var wid := ArchGeom.s_get(world, "world_id", ArchGeom.s_get(world, "id", world_id))
	world_theme = ext.apply_world_atmosphere(
		wid, env, sky_mat, sun, fill_light, bounce_light
	)
	var levels: Array = []
	for lv in world.get("levels", []):
		if typeof(lv) == TYPE_DICTIONARY and (lv as Dictionary).has("outline"):
			levels.append(lv)
	levels.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("elevation", 0.0)) < float(b.get("elevation", 0.0))
	)
	var bb := Rect2()
	var first := true
	for lv_idx in range(levels.size()):
		var lvd: Dictionary = levels[lv_idx]
		var lid := ArchGeom.s_get(lvd, "id", "L?")
		var elev := float(lvd.get("elevation", 0.0))
		var root := _make_child(world_root, "Level_%s" % lid, Vector3(0.0, elev, 0.0))
		var walls := _make_child(root, "Walls", Vector3.ZERO)
		var south_walls := _make_child(root, "SouthWalls", Vector3.ZERO)
		var shell := _make_child(root, "Shell", Vector3.ZERO)
		shell.visible = false
		var roof := _make_child(root, "Roof", Vector3.ZERO)
		var furn_n := _make_child(root, "Furniture", Vector3.ZERO)
		level_nodes[lid] = {
			"root": root, "walls": walls, "south_walls": south_walls,
			"shell": shell, "roof": roof, "furn": furn_n,
			"floors": [], "rails": [], "labels": [],
			"elev": elev, "height": float(lvd.get("height", 4.0)),
			"is_top": lv_idx == levels.size() - 1,
			"multi_story": levels.size() > 1,
		}
		level_order.append(lid)
		var ob := ArchGeom.bbox(ArchGeom.pv2(lvd.get("outline", [])))
		bb = ob if first else bb.merge(ob)
		first = false
	if not first:
		bounds = bb
	for lv in levels:
		var lvd: Dictionary = lv
		var info: Dictionary = level_nodes[ArchGeom.s_get(lvd, "id")]
		arch.build_level_structure(lvd, info, world_theme, exit_nodes, exit_center)
		var obstacles: Array = lvd.get("obstacles", [])
		decor.decorate_obstacles(info["walls"] as Node3D, obstacles, world_theme)
		var holes: Array = []
		for hl in lvd.get("holes", []):
			holes.append(ArchGeom.pv2(hl))
		furn.furnish_level(
			info["furn"] as Node3D, lvd, world,
			lvd.get("spaces", []) as Array, obstacles, lvd.get("exits", []) as Array, holes
		)
	furn.build_world_landmarks(world_theme, levels, bounds, world_root)
	ext.build_exterior(exterior_root, world_theme, bounds, levels)
	arch.openings.build_vertical_links(world, levels, level_nodes, world_root)
	arch.openings.build_hazard_markers(hazards, sim_level, level_nodes)
	return wid


func elev_of(lid: String) -> float:
	return float((level_nodes.get(lid, {}) as Dictionary).get("elev", 0.0))


func total_height() -> float:
	var best := 0.0
	for lid in level_nodes:
		var info: Dictionary = level_nodes[lid]
		best = maxf(best, float(info.get("elev", 0.0)) + float(info.get("height", 4.0)))
	return best


func resolve_proxy(
	k: String,
	cam_rig: Object,
	proto: Object,
	actor_mgr: Object,
	vfx: Object,
	hud: Object
) -> Variant:
	var direct := {
		"_env": env, "_sky_mat": sky_mat, "_sun": sun, "_fill_light": fill_light,
		"_level_nodes": level_nodes, "_exit_nodes": exit_nodes, "_bounds": bounds,
		"_world_theme": world_theme,
		"_cam": cam_rig.get("cam"), "_cam_mode": cam_rig.get("cam_mode"),
		"_d_target": cam_rig.get("d_target"), "_d_dist": cam_rig.get("d_dist"),
		"_follow_yaw": cam_rig.get("follow_yaw"), "_follow_pitch": cam_rig.get("follow_pitch"),
		"_live": proto.get("live"), "_demo": proto.get("demo"), "_paused": proto.get("paused"),
		"_sim_speed": proto.get("sim_speed"), "_run_id": proto.get("run_id"),
		"_world_id": proto.get("world_id"), "_tick": proto.get("tick"),
		"_evacuated": proto.get("evacuated"), "_closed_exits": proto.get("closed_exits"),
		"_announcement": proto.get("announcement"), "_last_cmd": proto.get("last_cmd"),
		"_local_worlds": proto.get("local_worlds"), "_saved_sessions": proto.get("saved_sessions"),
		"_pending_launch": proto.get("pending_launch"),
		"_llm_live_count": proto.get("llm_live_count"),
		"_llm_fallback_count": proto.get("llm_fallback_count"),
		"_actors": actor_mgr.get("actors"), "_char_models": actor_mgr.get("char_models"),
		"_ext_assigned": actor_mgr.get("ext_assigned"),
		"_smoke_fx": vfx.get("smoke_fx"), "_smoke_ring": vfx.get("smoke_ring"),
		"_waves": vfx.get("waves"), "_speech_links": vfx.get("speech_links"),
		"_callout": vfx.get("callout"), "_kpi_vals": hud.get("kpi_vals"),
		"_compass_btn": hud.get("compass_btn"), "_pause_btn": hud.get("pause_btn"),
		"_llm_badge_lbl": hud.get("llm_badge_lbl"),
	}
	if direct.has(k):
		return direct[k]
	var panels: Object = hud.get("panels")
	if panels != null:
		var p_map := {
			"_drawer": panels.get("drawer"), "_exit_pick": panels.get("exit_pick"),
			"_inject_buttons": panels.get("inject_buttons"), "_banner": panels.get("banner"),
			"_dossier_panel": panels.get("dossier_panel"),
			"_dossier_text": panels.get("dossier_text"), "_follow_btn": panels.get("follow_btn"),
			"_toast_text": panels.get("toast_text"), "_help_panel": panels.get("help_panel"),
		}
		if p_map.has(k):
			return p_map[k]
	var lobby_ui: Object = hud.get("lobby_ui")
	if lobby_ui != null:
		var l_map := {
			"_lobby": lobby_ui.get("lobby"), "_lobby_cards": lobby_ui.get("lobby_cards"),
			"_world_pick": lobby_ui.get("world_pick"), "_level_pick": lobby_ui.get("level_pick"),
			"_switch_btn": lobby_ui.get("switch_btn"),
			"_sessions_list_box": lobby_ui.get("sessions_list_box"),
		}
		if l_map.has(k):
			return l_map[k]
	return null


func hud_state(proto: Object, cam_rig: Object) -> Dictionary:
	return {
		"paused": proto.get("paused"),
		"status": proto.get("status"),
		"llm_live_count": proto.get("llm_live_count"),
		"llm_fallback_count": proto.get("llm_fallback_count"),
		"policy": proto.get("policy"),
		"demo": proto.get("demo"),
		"tick": proto.get("tick"),
		"evacuated": proto.get("evacuated"),
		"total_agents": proto.get("total_agents"),
		"cardinal": cam_rig.call("compass_cardinal"),
		"ind": proto.get("ind"),
		"announcement": proto.get("announcement"),
		"announcement_at": proto.get("announcement_at"),
		"notes": proto.get("notes"),
		"agents": proto.get("agents"),
		"dossier": proto.get("dossier"),
		"closed_exits": proto.get("closed_exits"),
		"feu_active": _feu_active(proto),
		"feu_cellules": _feu_cellules(proto),
		"feu_etages": _feu_etages(proto),
	}


func _feu_active(proto: Object) -> bool:
	return _feu_cellules(proto) > 0 or _feu_etages(proto).size() > 0


func _feu_cellules(proto: Object) -> int:
	var cm: Variant = proto.get("cells")
	if typeof(cm) != TYPE_DICTIONARY:
		return 0
	var n: int = 0
	for lv in cm:
		var arr: Variant = cm[lv]
		if typeof(arr) == TYPE_ARRAY:
			n += arr.size()
	return n


func _feu_etages(proto: Object) -> Array:
	var out: Array = []
	var cm: Variant = proto.get("cells")
	if typeof(cm) == TYPE_DICTIONARY:
		for lv in cm:
			var arr: Variant = cm[lv]
			if typeof(arr) == TYPE_ARRAY and arr.size() > 0:
				var ls: String = str(lv)
				if not ls.is_empty() and not out.has(ls):
					out.append(ls)
	var hz: Variant = proto.get("hazards")
	if typeof(hz) == TYPE_DICTIONARY:
		for hid in hz:
			var h: Dictionary = hz[hid]
			if str(h.get("kind", "")) == "fire":
				var lv: String = str(h.get("level", ""))
				if not lv.is_empty() and not out.has(lv):
					out.append(lv)
	return out


func place_hazard_at(hp: Vector3, proto: Object, hud_panels: Object, on_updated: Callable) -> void:
	var hk: String = str(hud_panels.get("hazard_kind"))
	var hr: float = float(hud_panels.get("hazard_radius"))
	var hi: float = float(hud_panels.get("hazard_intensity"))
	if bool(proto.get("demo")):
		var hazards: Dictionary = proto.get("hazards") as Dictionary
		var hid := "%s_%d" % [hk, hazards.size() + 1]
		hazards[hid] = {
			"id": hid, "kind": hk, "origin": [hp.x, hp.z], "radius": hr, "intensity": hi
		}
		on_updated.call(hazards)
		return
	proto.call("send_cmd", {
		"type": "inject", "kind": hk, "origin": [hp.x, hp.z], "radius": hr, "intensity": hi,
	})


func handle_escape(
	hud: Object,
	cam_rig: Object,
	release_fn: Callable,
	select_fn: Callable
) -> void:
	if bool(hud.call("is_placement_active")):
		hud.call("set_placement_active", false)
		return
	var panels: Object = hud.get("panels")
	var help_p: Control = panels.get("help_panel") as Control if panels != null else null
	if help_p != null and help_p.visible:
		hud.call("toggle_help", false)
		return
	var lobby_ui: Object = hud.get("lobby_ui")
	var sess_m: Control = lobby_ui.get("sessions_modal") as Control if lobby_ui != null else null
	if sess_m != null and sess_m.visible:
		sess_m.visible = false
		return
	if str(cam_rig.get("cam_mode")) == "follow":
		release_fn.call()
		return
	var lobby_c: Control = lobby_ui.get("lobby") as Control if lobby_ui != null else null
	if lobby_c != null and lobby_c.visible:
		hud.call("set_lobby_visible", false)
	else:
		select_fn.call("")


func handle_scene_click(
	screen_pos: Vector2,
	cam: Camera3D,
	sim_level: String,
	hud: Object,
	proto: Object,
	actor_mgr: Object,
	vfx: Object,
	on_hazards_updated: Callable,
	on_select: Callable
) -> Vector2:
	var elev := elev_of(sim_level)
	var hit: Variant = raycast_floor(cam, screen_pos, elev)
	if bool(hud.call("is_placement_active")):
		if hit is Vector3:
			place_hazard_at(hit as Vector3, proto, hud.get("panels") as Object, on_hazards_updated)
		return Vector2(-1.0, -1.0)
	var best: String = str(actor_mgr.call(
		"pick_actor", cam.project_ray_origin(screen_pos), cam.project_ray_normal(screen_pos)
	))
	if not best.is_empty():
		on_select.call(best)
		return Vector2(-1.0, -1.0)
	if hit is Vector3:
		var h: Vector3 = hit
		vfx.call("set_click_marker", Vector3(h.x, elev + 0.05, h.z))
		var panels: Object = hud.get("panels")
		if panels != null:
			var hint_lbl: Label = panels.get("hint") as Label
			if hint_lbl != null:
				hint_lbl.text = "Point (%.1f, %.1f) m — cliquez Placer Feu/Fumée" % [h.x, h.z]
		return Vector2(h.x, h.z)
	return Vector2(-1.0, -1.0)


func raycast_floor(cam: Camera3D, screen_pos: Vector2, elev: float) -> Variant:
	if cam == null:
		return null
	return Plane(Vector3.UP, elev).intersects_ray(
		cam.project_ray_origin(screen_pos),
		cam.project_ray_normal(screen_pos)
	)


func _make_child(parent: Node3D, node_name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n
