class_name MareeHudController
extends RefCounted
## Orchestrateur HUD MARÉE v3 : barre supérieure, KPI, dock lecture/sessions, boussole,
## et délégation vers MareeHudLobby et MareeHudPanels.

signal floor_mode_requested(mode: String)
signal restart_requested()
signal pause_toggled()
signal speed_selected(speed: float)
signal save_session_requested()
signal replay_session_requested(session_id: String)
signal list_sessions_requested()
signal reset_camera_requested()
signal follow_toggled(on: bool)
signal launch_requested(world_id: String, level: String, policy: String)
signal switch_requested(world_id: String, level: String, policy: String)
signal inject_smoke_requested()
signal inject_exit_closed_requested(exit_id: String)
signal inject_announcement_requested(text: String)
signal placement_mode_changed(active: bool, kind: String, radius: float, intensity: float)
signal clear_hazards_requested()
signal belief_rings_toggled(show_all: bool)
signal lobby_opened()
signal trace_requested(indicator: String)

const S = preload("res://scripts/v3/hud_styles.gd")
const LobbyScript = preload("res://scripts/v3/hud_lobby.gd")
const PanelsScript = preload("res://scripts/v3/hud_panels.gd")

var hud: CanvasLayer
var lobby_ui: LobbyScript
var panels: PanelsScript

var status_lbl: Label
var stats_lbl: Label
var llm_badge: PanelContainer
var llm_badge_lbl: Label
var pills: Dictionary = {}
var kpi_vals: Dictionary = {}
var lobby_btn: Button
var rings_btn: Button
var drawer_toggle: Button
var help_btn: Button
var compass_btn: Button
var playback_dock: PanelContainer
var restart_btn: Button
var pause_btn: Button
var save_btn: Button
var sessions_btn: Button
var speed_btns: Dictionary = {}
var dock_tick_lbl: Label

var _pills_box: HBoxContainer
var _fps_lbl: Label
var _dossier_dirty: bool = true
var _dossier_t: float = 0.0

# Clé HUD (ex. I3) → clé d'indicateur transmise à la commande `trace`.
const INDICATOR_OF_KPI: Dictionary = {
	"I1": "I1_consensus", "I2": "I2_entropy", "I3": "I3_evacuated",
	"I5": "I5_max_density", "I6": "I6_belief_gap", "I7": "I7_delay_seconds",
}


func build(parent: Node, local_world_count: int) -> void:
	hud = CanvasLayer.new()
	hud.name = "HUD"
	hud.tree_exiting.connect(_on_hud_exiting)
	parent.add_child(hud)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)
	_build_top_bar(root, local_world_count)
	_build_kpi_bar(root)
	_build_playback_dock(root)
	_build_compass(root)
	panels = PanelsScript.new()
	panels.build(root)
	panels.inject_smoke_requested.connect(func() -> void: inject_smoke_requested.emit())
	panels.inject_exit_closed_requested.connect(
		func(ex: String) -> void: inject_exit_closed_requested.emit(ex)
	)
	panels.inject_announcement_requested.connect(
		func(txt: String) -> void: inject_announcement_requested.emit(txt)
	)
	panels.placement_mode_changed.connect(
		func(a: bool, k: String, r: float, inten: float) -> void:
			placement_mode_changed.emit(a, k, r, inten)
	)
	panels.clear_hazards_requested.connect(func() -> void: clear_hazards_requested.emit())
	panels.follow_toggled.connect(func(on: bool) -> void: follow_toggled.emit(on))
	lobby_ui = LobbyScript.new()
	lobby_ui.build(root)
	lobby_ui.launch_requested.connect(
		func(wid: String, lvl: String, pol: String) -> void: launch_requested.emit(wid, lvl, pol)
	)
	lobby_ui.switch_requested.connect(
		func(wid: String, lvl: String, pol: String) -> void: switch_requested.emit(wid, lvl, pol)
	)
	lobby_ui.replay_session_requested.connect(
		func(sid: String) -> void: replay_session_requested.emit(sid)
	)
	lobby_ui.list_sessions_requested.connect(func() -> void: list_sessions_requested.emit())
	lobby_ui.lobby_opened.connect(func() -> void: lobby_opened.emit())


func mark_dossier_dirty() -> void:
	_dossier_dirty = true


func set_lobby_visible(vis: bool) -> void:
	if lobby_ui != null:
		lobby_ui.set_lobby_visible(vis)


func open_sessions_modal(saved_sessions: Array) -> void:
	if lobby_ui != null:
		lobby_ui.toggle_sessions_modal(saved_sessions, sessions_btn)


func toggle_help(force: Variant = null) -> void:
	if panels != null:
		panels.toggle_help(help_btn, force)


func sync_playback_ui(paused: bool, sim_speed: float) -> void:
	if pause_btn != null:
		pause_btn.text = "Reprendre" if paused else "Pause"
		pause_btn.set_pressed_no_signal(paused)
	for spd in speed_btns:
		var b: Button = speed_btns[spd]
		b.set_pressed_no_signal(absf(float(spd) - sim_speed) < 0.05)


func sync_floor_pills(mode: String) -> void:
	for k in pills:
		(pills[k] as Button).set_pressed_no_signal(str(k) == mode)


func rebuild_floor_pills(level_order: Array, active_mode: String) -> void:
	if _pills_box == null:
		return
	for c in _pills_box.get_children():
		_pills_box.remove_child(c)
		c.queue_free()
	pills.clear()
	var modes: Array[String] = []
	for lid in level_order:
		modes.append(str(lid))
	if modes.is_empty():
		modes = ["L0", "L1"]
	modes.append("cut")
	for mode in modes:
		var pb: Button = S.button("Cut" if mode == "cut" else mode, true)
		pb.pressed.connect(func() -> void: floor_mode_requested.emit(mode))
		_pills_box.add_child(pb)
		pills[mode] = pb
	sync_floor_pills(active_mode)


func sync_follow_button(following: bool) -> void:
	if panels != null:
		panels.sync_follow_button(following)


func apply_live_state(is_live: bool, can_switch: bool) -> void:
	if panels != null:
		panels.apply_live_state(is_live)
	if lobby_ui != null and lobby_ui.switch_btn != null:
		lobby_ui.switch_btn.disabled = not can_switch


func show_toast(msg: String, duration_s: float = 4.0) -> void:
	if panels != null:
		panels.show_toast(msg, duration_s)


func set_fps_text(text: String) -> void:
	if _fps_lbl != null:
		_fps_lbl.text = text


func show_trace(trace: Dictionary) -> void:
	if panels != null:
		panels.show_trace(trace)


func is_placement_active() -> bool:
	return panels != null and panels.placement_active


func set_placement_active(active: bool) -> void:
	if panels != null:
		panels.set_placement_active(active)


func get_hazard_params() -> Dictionary:
	return panels.get_hazard_params() if panels != null else {}


func _set_badge_style(bg: Color, border: Color, fg: Color, txt: String) -> void:
	llm_badge.add_theme_stylebox_override("panel", S.style(bg, border, 5.0))
	llm_badge_lbl.add_theme_color_override("font_color", fg)
	llm_badge_lbl.text = txt


func refresh_llm_badge(
	live_count: int, fallback_count: int, policy: String, demo: bool
) -> void:
	if llm_badge == null or llm_badge_lbl == null:
		return
	var g_bg: Color = Color(0.04, 0.24, 0.14, 0.94)
	var w_bg: Color = Color(0.30, 0.18, 0.03, 0.94)
	if live_count > 0 and fallback_count == 0:
		_set_badge_style(g_bg, S.GREEN, Color("#bbf7d0"), "IA LLM active (%d)" % live_count)
	elif policy in ["llm", "hybrid"] and fallback_count > 0 and live_count == 0:
		var fb_msg: String = "[!] Repli Règles (LLM 8081 hors-ligne · %d)" % fallback_count
		_set_badge_style(w_bg, S.WARN, Color("#fde68a"), fb_msg)
	elif live_count > 0 and fallback_count > 0:
		if fallback_count > live_count:
			var msg: String = (
				"[!] Repli Règles (LLM 8081 hors-ligne · %d/%d)"
				% [fallback_count, live_count + fallback_count]
			)
			_set_badge_style(w_bg, S.WARN, Color("#fde68a"), msg)
		else:
			var msg2: String = "IA LLM active (%d · repli %d)" % [live_count, fallback_count]
			_set_badge_style(g_bg, S.GREEN, Color("#bbf7d0"), msg2)
	elif policy in ["llm", "hybrid"]:
		var w_txt: String = "IA %s (en attente)" % policy
		_set_badge_style(Color(0.06, 0.16, 0.24, 0.92), S.CYAN, Color("#a5f3fc"), w_txt)
	else:
		var d_txt: String = "Démo" if demo else "Règles"
		_set_badge_style(Color(0.08, 0.12, 0.18, 0.90), S.SLATE, S.DIM, d_txt)


func update_hud(
	now: float,
	state: Dictionary,
	selected: String,
	actors: Dictionary,
	exit_center: Dictionary,
	aid_of_fn: Callable,
) -> void:
	var paused: bool = bool(state.get("paused", false))
	var st_txt: String = str(state.get("status", ""))
	status_lbl.text = (st_txt + " · PAUSE") if paused else st_txt
	refresh_llm_badge(
		int(state.get("llm_live_count", 0)),
		int(state.get("llm_fallback_count", 0)),
		str(state.get("policy", "")),
		bool(state.get("demo", false)),
	)
	var tick_val: int = int(state.get("tick", 0))
	var evac: int = int(state.get("evacuated", 0))
	var tot: int = maxi(int(state.get("total_agents", 0)), actors.size())
	var secs: int = tick_val * 2
	var time_str: String = "t %d · %d:%02d" % [tick_val, secs / 60, secs % 60]
	stats_lbl.text = "%s · évacués %d/%d" % [time_str, evac, tot]
	if dock_tick_lbl != null:
		dock_tick_lbl.text = time_str
	if compass_btn != null:
		compass_btn.text = "%s · Reset" % str(state.get("cardinal", "N"))
	_update_kpis(state.get("ind", {}) as Dictionary, evac, tot)
	var feu_cellules: int = int(state.get("feu_cellules", 0))
	var feu_etages: Variant = state.get("feu_etages", [])
	var feu_niv: int = feu_etages.size() if typeof(feu_etages) == TYPE_ARRAY else 0
	if kpi_vals.has("FEU"):
		var lbl: Label = kpi_vals["FEU"]
		if feu_cellules > 0:
			lbl.text = "Feu : %d cell. / %d ét." % [feu_cellules, feu_niv]
			lbl.add_theme_color_override("font_color", Color("#ef4444"))
		else:
			lbl.text = "Feu : —"
			lbl.add_theme_color_override("font_color", S.DIM)
	panels.update_overlays(
		now,
		str(state.get("announcement", "")),
		float(state.get("announcement_at", -1000.0)),
		state.get("notes", []) as Array[String],
	)
	var agents: Dictionary = state.get("agents", {})
	var sel_ok: bool = not selected.is_empty() and agents.has(selected)
	panels.dossier_panel.visible = sel_ok
	if sel_ok and (_dossier_dirty or now - _dossier_t > 0.5):
		_dossier_dirty = false
		_dossier_t = now
		panels.render_dossier(
			selected,
			agents,
			state.get("dossier", {}) as Dictionary,
			actors.get(selected) as Node3D,
			exit_center,
			state.get("closed_exits", {}) as Dictionary,
			aid_of_fn,
		)


func _on_hud_exiting() -> void:
	panels = null
	lobby_ui = null


func _update_kpis(ind: Dictionary, evac: int, tot: int) -> void:
	if kpi_vals.has("I3"):
		var lbl_i3: Label = kpi_vals["I3"]
		if ind.has("I3"):
			var pct: float = float(ind["I3"])
			lbl_i3.text = "%d/%d (%.0f%%)" % [evac, tot, pct * 100.0 if pct <= 1.0 else pct]
		else:
			lbl_i3.text = "%d/%d" % [evac, tot]
	if kpi_vals.has("I5"):
		(kpi_vals["I5"] as Label).text = "%.1f p/m²" % float(ind["I5"]) if ind.has("I5") else "—"
	for k in ["I1", "I6"]:
		if kpi_vals.has(k):
			var v: Variant = ind.get(k)
			(kpi_vals[k] as Label).text = (
				"%.0f %%" % (float(v) * 100.0 if float(v) <= 1.0 else float(v)) if v != null else "—"
			)


func _build_top_bar(root: Control, local_world_count: int) -> void:
	var top: PanelContainer = S.panel()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 12
	top.offset_right = -12
	top.offset_top = 8
	top.offset_bottom = 52
	root.add_child(top)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	top.add_child(row)
	row.add_child(S.label("MARÉE v3", 15, S.CYAN))
	var badge: PanelContainer = PanelContainer.new()
	badge.add_theme_stylebox_override(
		"panel", S.style(Color(0.05, 0.2, 0.25, 0.9), S.CYAN, 5.0)
	)
	status_lbl = S.label("connexion…", 11, Color("#a5f3fc"))
	badge.add_child(status_lbl)
	row.add_child(badge)
	stats_lbl = S.label("t 0 · 0:00 · 0/0", 12, S.INK)
	row.add_child(stats_lbl)
	llm_badge = PanelContainer.new()
	llm_badge.name = "LlmStatusBadge"
	llm_badge.add_theme_stylebox_override(
		"panel", S.style(Color(0.08, 0.12, 0.18, 0.90), S.SLATE, 5.0)
	)
	llm_badge_lbl = S.label("Règles", 11, S.DIM)
	llm_badge.add_child(llm_badge_lbl)
	row.add_child(llm_badge)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_pills_box = HBoxContainer.new()
	_pills_box.add_theme_constant_override("separation", 4)
	row.add_child(_pills_box)
	rebuild_floor_pills(["L0", "L1"], "cut")
	row.add_child(VSeparator.new())
	lobby_btn = S.button("Mondes (%d)" % maxi(local_world_count, 4))
	lobby_btn.add_theme_stylebox_override(
		"normal", S.style(Color(0.08, 0.26, 0.34, 0.95), S.CYAN, 7.0)
	)
	lobby_btn.pressed.connect(func() -> void:
		set_lobby_visible(lobby_ui.lobby == null or not lobby_ui.lobby.visible)
	)
	row.add_child(lobby_btn)
	rings_btn = S.button("Anneaux", true)
	rings_btn.tooltip_text = "Afficher / masquer les anneaux de croyance au sol"
	rings_btn.toggled.connect(func(on: bool) -> void: belief_rings_toggled.emit(on))
	row.add_child(rings_btn)
	drawer_toggle = S.button("Crise")
	drawer_toggle.pressed.connect(func() -> void: panels.toggle_drawer(drawer_toggle))
	row.add_child(drawer_toggle)
	help_btn = S.button("? Aide", true)
	help_btn.pressed.connect(func() -> void: toggle_help())
	row.add_child(help_btn)
	_fps_lbl = S.label("FPS —", 11, S.DIM)
	_fps_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_fps_lbl)


func _build_kpi_bar(root: Control) -> void:
	var kpi: PanelContainer = S.panel(false)
	kpi.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	kpi.offset_left = 12
	kpi.offset_right = 382
	kpi.offset_top = -54
	kpi.offset_bottom = -10
	root.add_child(kpi)
	var krow: HBoxContainer = HBoxContainer.new()
	krow.add_theme_constant_override("separation", 10)
	kpi.add_child(krow)
	for def in [
		["I3", "Évacués", "I3 — Part de la foule ayant atteint une sortie"],
		["I5", "Densité", "I5 — Densité maximale de foule (personnes par m²)"],
		["I1", "Accord foule", "I1 — Consensus de la foule sur le choix des sorties"],
		["I6", "Erreur sortie", "I6 — Part des agents visant une sortie déjà fermée"],
		["FEU", "Feu", "Feu — cellules actives et étages touchés"],
	]:
		var cell: VBoxContainer = VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cell.tooltip_text = def[2]
		var kl: Label = S.label(def[1], 10, S.DIM)
		kl.tooltip_text = def[2]
		cell.add_child(kl)
		var v: Label = S.label("—", 13, S.INK)
		v.tooltip_text = def[2]
		v.mouse_filter = Control.MOUSE_FILTER_STOP
		v.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				var key: String = INDICATOR_OF_KPI.get(def[0], def[0])
				trace_requested.emit(key)
		)
		cell.add_child(v)
		kpi_vals[def[0]] = v
		krow.add_child(cell)


func _build_playback_dock(root: Control) -> void:
	playback_dock = S.panel(false)
	playback_dock.name = "PlaybackDock"
	playback_dock.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	playback_dock.offset_left = -265
	playback_dock.offset_right = 265
	playback_dock.offset_top = -54
	playback_dock.offset_bottom = -10
	root.add_child(playback_dock)
	var prow: HBoxContainer = HBoxContainer.new()
	prow.add_theme_constant_override("separation", 5)
	playback_dock.add_child(prow)
	restart_btn = S.button("Recommencer")
	restart_btn.tooltip_text = "Redémarrer la simulation depuis t 0"
	restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	prow.add_child(restart_btn)
	pause_btn = S.button("Pause", true)
	pause_btn.tooltip_text = "Mettre en pause ou reprendre (Espace)"
	pause_btn.pressed.connect(func() -> void: pause_toggled.emit())
	prow.add_child(pause_btn)
	speed_btns.clear()
	for sdef in [[0.5, "0.5×"], [1.0, "1×"], [2.0, "2×"]]:
		var spd: float = float(sdef[0])
		var sb: Button = S.button(str(sdef[1]), true)
		sb.tooltip_text = "Vitesse de simulation %s" % str(sdef[1])
		sb.pressed.connect(func() -> void: speed_selected.emit(spd))
		prow.add_child(sb)
		speed_btns[spd] = sb
	dock_tick_lbl = S.label("t 0 · 0:00", 11, Color("#a5f3fc"))
	prow.add_child(dock_tick_lbl)
	save_btn = S.button("Sauvegarder")
	save_btn.tooltip_text = "Enregistrer cette session pour la rejouer plus tard"
	save_btn.pressed.connect(func() -> void: save_session_requested.emit())
	prow.add_child(save_btn)
	sessions_btn = S.button("Sessions")
	sessions_btn.tooltip_text = "Ouvrir la bibliothèque des sessions sauvegardées"
	sessions_btn.pressed.connect(func() -> void: list_sessions_requested.emit())
	prow.add_child(sessions_btn)


func _build_compass(root: Control) -> void:
	var compass_panel: PanelContainer = S.panel(false)
	compass_panel.name = "CompassWidget"
	compass_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	compass_panel.offset_left = -332
	compass_panel.offset_right = -12
	compass_panel.offset_top = -64
	compass_panel.offset_bottom = -10
	root.add_child(compass_panel)
	var cbox: VBoxContainer = VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 2)
	compass_panel.add_child(cbox)
	var ctop: HBoxContainer = HBoxContainer.new()
	ctop.alignment = BoxContainer.ALIGNMENT_END
	cbox.add_child(ctop)
	compass_btn = S.button("N · Reset")
	compass_btn.tooltip_text = "Recentrer la vue d'ensemble (Home)"
	compass_btn.pressed.connect(func() -> void: reset_camera_requested.emit())
	ctop.add_child(compass_btn)
	var chint: Label = S.label(
		"Glisser: Déplacer · Clic droit: Orbite 360° · Molette: Zoom", 10, S.DIM
	)
	chint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cbox.add_child(chint)
