extends Node3D
## Observatoire 3D MARÉE v3 — orchestrateur léger (<= 450 lignes).
## Assemble les modules spécialisés sous `res://scripts/v3/`.

const ProtoScript := preload("res://scripts/v3/protocol_client.gd")
const CamScript := preload("res://scripts/v3/camera_rig.gd")
const ActorMgr := preload("res://scripts/v3/actor_manager.gd")
const VfxScript := preload("res://scripts/v3/vfx_overlay.gd")
const HudScript := preload("res://scripts/v3/hud_controller.gd")
const DemoScript := preload("res://scripts/v3/demo_runner.gd")
const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const WorldBuild := preload("res://scripts/v3/world_builder.gd")

var _proto: ProtoScript = ProtoScript.new()
var _cam_rig: CamScript = CamScript.new()
var _actor_mgr: ActorMgr = ActorMgr.new()
var _vfx: VfxScript = VfxScript.new()
var _hud: HudScript = HudScript.new()
var _demo_run: DemoScript = DemoScript.new()
var _wb: WorldBuild = WorldBuild.new()

var _world_root: Node3D
var _exterior_root: Node3D
var _actor_root: Node3D
var _fx_root: Node3D
var _selected: String = ""
var _last_click_m: Vector2 = Vector2(-1.0, -1.0)
var _fps_on: bool = false
var _fps_n: int = 0
var _fps_t: float = 0.0
var _fps_frame_times: Array = []
# Hash attendu du monde (hello.world.hash), pour la garde SPEC-07.
var _expected_world_hash: String = ""
# Dernier instantané reflété dans la scène (donne l'état tick/agents/fumée
# pour les outils de capture et de debug).
var _snap: Dictionary = {}


func _get(property: StringName) -> Variant:
	return _wb.resolve_proxy(String(property), _cam_rig, _proto, _actor_mgr, _vfx, _hud)


func _ready() -> void:
	_wb.build_environment(self)
	_cam_rig.setup(self)
	_world_root = _make_root("World")
	_exterior_root = _make_root("Exterior")
	_actor_root = _make_root("Actors")
	_fx_root = _make_root("FX")
	_actor_mgr.setup(_actor_root, Callable(_wb, "elev_of"))
	_vfx.setup(_fx_root)
	_proto.scan_local_worlds()
	_hud.build(self, _proto.local_worlds.size())
	_wire_signals()
	_refresh_lobby()
	var env_lvl := OS.get_environment("MAREE_LEVEL")
	if not env_lvl.is_empty():
		_cam_rig.set_floor_mode(env_lvl)
	_fps_on = OS.get_environment("MAREE_FPS") == "1"
	if OS.get_environment("MAREE_DEMO") == "1":
		_start_demo()
		_hud.set_lobby_visible(false)
	else:
		_proto.connect_ws()
		# MAREE_SKIP_LOBBY=1 : pas d'affichage de lobby, connexion WS immédiate.
		if OS.get_environment("MAREE_SKIP_LOBBY") == "1":
			_hud.set_lobby_visible(false)


func _make_root(node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	add_child(n)
	return n


func _wire_signals() -> void:
	_proto.hello_received.connect(_on_hello)
	_proto.world_received.connect(func(_w: String, d: Dictionary) -> void: _on_world_frame(_w, d))
	_proto.snapshot_received.connect(_on_snapshot)
	_proto.decision_received.connect(_on_decision)
	_proto.evacuated_received.connect(_on_evacuated)
	_proto.smoke_received.connect(_on_smoke)
	_proto.hazards_updated.connect(_on_hazards_updated)
	_proto.hazards_cleared.connect(_on_hazards_cleared)
	_proto.cells_updated.connect(func(cm: Dictionary) -> void: _on_cells_updated(cm))
	_proto.exit_closed_received.connect(func(_e: String) -> void: _hud.mark_dossier_dirty())
	_proto.speech_received.connect(_on_speech)
	_proto.dossier_received.connect(_on_dossier)
	_proto.playback_received.connect(func(p: bool, s: float) -> void: _hud.sync_playback_ui(p, s))
	_proto.sessions_updated.connect(_on_sessions_updated)
	_proto.session_saved.connect(func(_m: Dictionary, s: Array) -> void: _on_sessions_updated(s))
	_proto.run_reset_requested.connect(_on_run_reset)
	_proto.demo_launch_requested.connect(func(w: String, l: String) -> void: _start_demo(w, l))
	_proto.toast_requested.connect(func(msg: String, d: float) -> void: _hud.show_toast(msg, d))
	_proto.trace_received.connect(func(t: Dictionary) -> void: _hud.show_trace(t))
	_hud.trace_requested.connect(func(ind: String) -> void: _proto.send_cmd({"type": "trace", "indicator": ind}))
	_cam_rig.scene_clicked.connect(_on_scene_clicked)
	_cam_rig.mouse_hovered.connect(_on_mouse_hovered)
	_cam_rig.follow_changed.connect(func(on: bool) -> void: _hud.sync_follow_button(on))
	_cam_rig.floor_mode_changed.connect(func(_m: String) -> void: _apply_floor_mode())
	_cam_rig.follow_toggle_requested.connect(toggle_follow)
	_cam_rig.pause_toggle_requested.connect(toggle_pause)
	_cam_rig.escape_pressed.connect(_on_escape)
	_hud.floor_mode_requested.connect(set_floor_mode)
	_hud.restart_requested.connect(restart_simulation)
	_hud.pause_toggled.connect(toggle_pause)
	_hud.speed_selected.connect(set_sim_speed)
	_hud.save_session_requested.connect(save_current_session)
	_hud.replay_session_requested.connect(replay_saved_session)
	_hud.list_sessions_requested.connect(
		func() -> void: _proto.send_cmd({"type": "list_sessions"}, true)
	)
	_hud.reset_camera_requested.connect(reset_camera_view)
	_hud.follow_toggled.connect(_on_follow_toggled)
	_hud.launch_requested.connect(_on_launch_requested)
	_hud.switch_requested.connect(
		func(w: String, l: String, p: String) -> void: _proto.request_switch_world(w, l, p)
	)
	_hud.inject_smoke_requested.connect(_on_inject_smoke)
	_hud.placement_mode_changed.connect(_on_placement_mode_changed)
	_hud.clear_hazards_requested.connect(_on_clear_hazards)
	_hud.belief_rings_toggled.connect(func(on: bool) -> void: _actor_mgr.set_show_all_rings(on))
	_hud.inject_exit_closed_requested.connect(
		func(e: String) -> void: _proto.send_cmd({"type": "inject", "kind": "exit_closed", "exit": e})
	)
	_hud.inject_announcement_requested.connect(
		func(t: String) -> void: _proto.send_cmd({"type": "inject", "kind": "announcement", "text": t})
	)
	_hud.lobby_opened.connect(_refresh_lobby)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if _proto.demo:
		_demo_run.step(delta, _proto, _actor_mgr, _wb.exit_center, _selected)
	else:
		_proto.poll_socket()
	_actor_mgr.update_actors(delta, now, _proto.agents, _proto.paused, _proto.sim_speed)
	_vfx.update_fx(delta, now, _proto.smoke)
	_wb.arch.openings.update_exits(now, _wb.exit_nodes, _proto.closed_exits)
	_snap = _proto.snap
	var tracked: Node3D = _actor_mgr.actors.get(_selected) as Node3D
	_cam_rig.update(delta, get_viewport(), tracked)
	_vfx.update_overlay(
		now, _selected, _actor_mgr.actors, _proto.agents, _wb.exit_center,
		Callable(ActorMgr, "belief_color"), Callable(self, "_state_label")
	)
	_hud.update_hud(
		now, _wb.hud_state(_proto, _cam_rig), _selected, _actor_mgr.actors,
		_wb.exit_center, Callable(ProtoScript, "aid_of")
	)
	var ft_ms: float = delta * 1000.0
	_fps_frame_times.push_back(ft_ms)
	if _fps_frame_times.size() > 120:
		_fps_frame_times.pop_front()
	if now - _fps_t >= 1.0:
		var n: int = _fps_frame_times.size()
		var avg_fps: float = 0.0
		var low_fps: float = 0.0
		if n > 0:
			var total: float = 0.0
			for ft in _fps_frame_times:
				total += ft
			var avg_ms: float = total / float(n)
			avg_fps = 1000.0 / maxf(avg_ms, 0.001)
			var sorted: Array = _fps_frame_times.duplicate()
			sorted.sort()
			var idx: int = clampi(roundi(0.99 * float(n)) - 1, 0, n - 1)
			low_fps = 1000.0 / maxf(float(sorted[idx]), 0.001)
		if _hud != null:
			_hud.set_fps_text("FPS %d · 1%% low %d" % [roundi(avg_fps), roundi(low_fps)])
		if _fps_on:
			print("3d fps : %d (1%% low %d)" % [roundi(avg_fps), roundi(low_fps)])
		_fps_t = now


func _unhandled_input(event: InputEvent) -> void:
	_cam_rig.handle_input(event, get_viewport())


func clear_world() -> void:
	_wb.clear_world(_world_root, _exterior_root)


# Garde hash SPEC-07 : refuse de rendre le monde si hello.world.hash et
# world.world_hash divergent. Affiche un écran d'erreur explicite à la place.
func _on_world_frame(_world_id: String, world: Dictionary) -> void:
	var expected := _expected_world_hash
	var actual := str(world.get("world_hash", ""))
	if not expected.is_empty() and not actual.is_empty() and actual != expected:
		_show_hash_error(expected, actual)
		return
	build_world(world)


func _show_hash_error(expected: String, actual: String) -> void:
	var layer: CanvasLayer = _hud.hud
	var overlay: ColorRect = ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.16, 0.06, 0.06, 0.96)
	overlay.name = "HashErrorOverlay"
	layer.add_child(overlay)
	var label: Label = Label.new()
	label.text = (
		"Hash du monde incohérent — rendu interrompu.\n"
		+ "Attendu : %s\nReçu : %s" % [expected, actual]
	)
	label.set_anchors_preset(Control.PRESET_CENTER)
	label.custom_minimum_size = Vector2(520.0, 160.0)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_font_size_override("font_size", 16)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay.add_child(label)


func build_world(world: Dictionary) -> void:
	_proto.world = world
	var wid := _wb.build_world(
		world, _proto.world_id, _proto.sim_level, _proto.all_hazards(), _world_root, _exterior_root
	)
	if not wid.is_empty():
		_proto.world_id = wid
	_proto.world_bounds = _wb.bounds
	_actor_mgr.set_world_context(_wb.bounds, _wb.exit_nodes, _wb.exit_center)
	if _proto.sim_level.is_empty() or not _wb.level_nodes.has(_proto.sim_level):
		_proto.sim_level = str(_wb.level_order[0]) if not _wb.level_order.is_empty() else "L0"
	if _cam_rig.floor_mode != "cut" and not _wb.level_nodes.has(_cam_rig.floor_mode):
		_cam_rig.floor_mode = _proto.sim_level
	_hud.rebuild_floor_pills(_wb.level_order, _cam_rig.floor_mode)
	_apply_floor_mode()
	var obs: Array = _proto.level_dict(_proto.sim_level).get("obstacles", []) as Array
	_cam_rig.set_world_bounds(_wb.bounds, _wb.elev_of(_proto.sim_level), obs, _wb.total_height())
	_cam_rig.frame_overview()
	_cam_rig.apply_now()
	_hud.panels.refresh_exit_options(
		_wb.level_order, _proto.sim_level, Callable(_proto, "level_dict"), _wb.exit_center
	)


func _apply_floor_mode() -> void:
	_cam_rig.apply_floor_mode(
		_wb.level_nodes, _wb.level_order, _proto.sim_level,
		_wb.mats.material("cutaway_deck"), _actor_mgr.actors
	)
	_wb.arch.openings.apply_floor_mode(
		_cam_rig.floor_mode, _proto.sim_level, _wb.level_order, _wb.level_nodes
	)
	_hud.sync_floor_pills(_cam_rig.floor_mode)


func set_floor_mode(mode: String) -> void:
	_cam_rig.set_floor_mode(mode)


func set_camera_mode(mode: String) -> void:
	var focus: Node3D = _actor_mgr.actors.get(_selected) as Node3D
	if focus == null and not _actor_mgr.actors.is_empty() and mode != "overview":
		select_agent(str(_actor_mgr.actors.keys()[0]))
		focus = _actor_mgr.actors.get(_selected) as Node3D
	_cam_rig.set_camera_mode(mode, focus)


func reset_camera_view() -> void:
	_cam_rig.reset_view()


func follow_selected() -> void:
	var a: Node3D = _actor_mgr.actors.get(_selected) as Node3D
	if a != null:
		_cam_rig.follow_actor(a)


func release_follow() -> void:
	_cam_rig.release_follow()


func toggle_follow() -> void:
	if _cam_rig.cam_mode == "follow":
		release_follow()
	else:
		follow_selected()


func select_agent(aid: String) -> bool:
	if aid.is_empty():
		_selected = ""
		release_follow()
	else:
		if not _actor_mgr.actors.has(aid):
			return false
		_selected = aid
		_proto.send_cmd({"type": "agent", "agent": _selected}, true)
	_actor_mgr.set_selected(_selected)
	_hud.mark_dossier_dirty()
	return true


func set_lobby_visible(vis: bool) -> void:
	_hud.set_lobby_visible(vis)


func toggle_pause() -> void:
	_proto.paused = not _proto.paused
	_hud.sync_playback_ui(_proto.paused, _proto.sim_speed)
	_proto.send_cmd({"type": "pause" if _proto.paused else "resume"})


func set_sim_speed(spd: float) -> void:
	_proto.sim_speed = spd
	_hud.sync_playback_ui(_proto.paused, _proto.sim_speed)
	_proto.send_cmd({"type": "set_speed", "speed": spd})


func restart_simulation() -> void:
	_proto.send_cmd({"type": "restart"})


func save_current_session() -> void:
	_proto.send_cmd({"type": "save_session"})


func replay_saved_session(sid: String) -> void:
	_proto.send_cmd({"type": "replay_session", "session_id": sid})


func _handle(text: String) -> void:
	_proto.handle_frame(text)


func _on_dossier(_a: String, _d: Dictionary, _e: Dictionary) -> void:
	_hud.mark_dossier_dirty()


func _on_follow_toggled(on: bool) -> void:
	if on:
		follow_selected()
	else:
		release_follow()


func _on_hello(_payload: Dictionary) -> void:
	var wi: Variant = _payload.get("world", {})
	if typeof(wi) == TYPE_DICTIONARY:
		_expected_world_hash = str((wi as Dictionary).get("hash", ""))
	_hud.apply_live_state(_proto.live, "switch_world" in _proto.caps)
	_hud.lobby_ui.refresh_world_picker(
		_proto.available_worlds, _proto.policies, _proto.world_id,
		_proto.policy, _wb.level_order, _proto.sim_level
	)
	_refresh_lobby()


func _on_snapshot(_t: int, list: Array, _snap: Dictionary) -> void:
	for item in list:
		var e: Dictionary = item
		_actor_mgr.apply_position(str(e["id"]), e, _proto.sim_level, _selected, _proto.smoke)


func _on_decision(aid: String, e: Dictionary, raw: Dictionary) -> void:
	_actor_mgr.apply_decision(aid, e, ArchGeom.s_get(raw, "action"))
	_hud.refresh_llm_badge(
		_proto.llm_live_count, _proto.llm_fallback_count, _proto.policy, _proto.demo
	)
	_hud.mark_dossier_dirty()


func _on_evacuated(aid: String, e: Dictionary) -> void:
	var a: Node3D = _actor_mgr.actors.get(aid) as Node3D
	if a != null:
		_actor_mgr.mark_actor_evacuated(a, e)


func _on_smoke(pos: Vector2, radius: float, _t: int) -> void:
	_vfx.set_smoke(pos, radius, _wb.elev_of(_proto.sim_level))
	_actor_mgr.refresh_all_threats(_proto.hazards if not _proto.hazards.is_empty() else _proto.smoke)


func _on_hazards_updated(hazards_map: Dictionary) -> void:
	_vfx.sync_hazards(hazards_map, _wb.elev_of(_proto.sim_level))
	_actor_mgr.refresh_all_threats(hazards_map)


func _on_hazards_cleared() -> void:
	_vfx.clear_smoke_fx()
	_actor_mgr.refresh_all_threats({})


func _on_cells_updated(cells_map: Dictionary) -> void:
	_vfx.sync_cells(cells_map, Callable(_wb, "elev_of"))


func _on_speech(emitter_aid: String, receivers: Array, _content: String) -> void:
	_vfx.record_speech(emitter_aid, receivers, _actor_mgr.actors, Time.get_ticks_msec() * 0.001)


func _on_sessions_updated(s: Array) -> void:
	_hud.lobby_ui.refresh_sessions_ui(s, _hud.sessions_btn)


func _on_run_reset() -> void:
	_selected = ""
	_actor_mgr.clear_all()
	_vfx.clear_all()
	_hud.mark_dossier_dirty()


func _on_placement_mode_changed(active: bool, kind: String, radius: float, _inten: float) -> void:
	if not active:
		_vfx.update_placement_reticle(false, Vector3.ZERO, radius, kind)


func _on_mouse_hovered(screen_pos: Vector2) -> void:
	if not _hud.is_placement_active():
		return
	var hit: Variant = _wb.raycast_floor(_cam_rig.cam, screen_pos, _wb.elev_of(_proto.sim_level))
	if hit is Vector3:
		_vfx.update_placement_reticle(
			true, hit as Vector3, _hud.panels.hazard_radius, _hud.panels.hazard_kind
		)


func _on_clear_hazards() -> void:
	if _proto.demo:
		_proto.hazards.clear()
		_proto.smoke.clear()
		_on_hazards_cleared()
	else:
		_proto.send_cmd({"type": "inject", "kind": "clear_hazards"})


func _on_scene_clicked(screen_pos: Vector2) -> void:
	var pt := _wb.handle_scene_click(
		screen_pos, _cam_rig.cam, _proto.sim_level, _hud, _proto, _actor_mgr, _vfx,
		Callable(self, "_on_hazards_updated"), Callable(self, "select_agent")
	)
	if pt.x >= 0.0:
		_last_click_m = pt


func _on_escape() -> void:
	_wb.handle_escape(
		_hud, _cam_rig, Callable(self, "release_follow"), Callable(self, "select_agent")
	)


func _on_launch_requested(wid: String, lvl: String, pol: String) -> void:
	_hud.set_lobby_visible(false)
	_proto.launch_from_lobby(wid, lvl, pol)


func _on_inject_smoke() -> void:
	var pt := _last_click_m if _last_click_m.x >= 0.0 else _wb.bounds.get_center()
	_wb.place_hazard_at(
		Vector3(pt.x, 0.0, pt.y), _proto, _hud.panels, Callable(self, "_on_hazards_updated")
	)


func _start_demo(wid: String = "", lvl: String = "") -> void:
	_demo_run.start_demo(
		_proto, _actor_mgr, _vfx, _wb.exit_nodes, _wb.exit_center,
		Callable(self, "build_world"), wid, lvl
	)


func _refresh_lobby() -> void:
	_hud.lobby_ui.refresh_lobby(
		_proto.local_worlds, _proto.available_worlds, _proto.world_id,
		_proto.live and ("switch_world" in _proto.caps), _hud.lobby_btn
	)


func _floor_pieces(poly: PackedVector2Array, holes: Array) -> Array:
	return ArchGeom.floor_pieces(poly, holes)


func _find_nodes(n: Node, type_name: String, out: Array) -> void:
	ArchGeom.find_nodes(n, type_name, out)


func _material(key: String) -> StandardMaterial3D:
	return _wb.mats.material(key)


func _state_label(aid: String) -> String:
	return _actor_mgr.state_label(aid, _proto.agents)


func _update_fx(delta: float, now: float) -> void:
	_vfx.update_fx(delta, now, _proto.smoke)


func _update_actors(delta: float, now: float) -> void:
	_actor_mgr.update_actors(delta, now, _proto.agents, _proto.paused, _proto.sim_speed)


func _on_world_picked(_idx: int) -> void:
	_hud.lobby_ui.fill_level_pick()


func _on_switch_pressed() -> void:
	_hud.lobby_ui.trigger_switch_pressed()


func _toggle_help(force: Variant = null) -> void:
	_hud.toggle_help(force)


func _merged_lobby_worlds() -> Array:
	return _hud.lobby_ui.merged_lobby_worlds(
		_proto.local_worlds, _proto.available_worlds, _proto.live and ("switch_world" in _proto.caps)
	)


func _launch_from_lobby(wid: String) -> void:
	var sel := _hud.lobby_ui.get_card_selection(wid)
	_on_launch_requested(wid, str(sel.get("level", "L0")), str(sel.get("policy", "")))


# Compatibilité avec tools/capture_scene.gd : bascule de monde depuis la capture.
func request_switch_world(wid: String, level: String = "", pol: String = "") -> void:
	_proto.request_switch_world(wid, level, pol)
