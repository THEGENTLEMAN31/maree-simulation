class_name MareeHudLobby
extends RefCounted
## Lobby des mondes, sélecteur rapide (switch_world) et intégration des sessions sauvegardées.

signal launch_requested(world_id: String, level: String, policy: String)
signal switch_requested(world_id: String, level: String, policy: String)
signal replay_session_requested(session_id: String)
signal list_sessions_requested()
signal lobby_opened()

const S = preload("res://scripts/v3/hud_styles.gd")
const Sessions = preload("res://scripts/v3/hud_sessions.gd")

var lobby: Control
var lobby_grid: GridContainer
var lobby_status_lbl: Label
var lobby_cards: Dictionary = {}
var lobby_tab_worlds: Button
var lobby_tab_sessions: Button
var lobby_worlds_wrap: Control
var lobby_sessions_wrap: Control
var lobby_sessions_box: VBoxContainer
var sessions_modal: Control
var sessions_list_box: VBoxContainer
var world_pick: OptionButton
var level_pick: OptionButton
var policy_pick: OptionButton
var switch_btn: Button

var _available_worlds: Array = []
var _level_order: Array = []
var _world_id: String = ""
var _sim_level: String = "L0"


func build(root: Control) -> void:
	var sm: Dictionary = Sessions.build_sessions_modal(root)
	sessions_modal = sm["modal"]
	sessions_list_box = sm["list_box"]
	_build_lobby(root)


func set_lobby_visible(vis: bool) -> void:
	if lobby == null:
		return
	lobby.visible = vis
	if vis:
		lobby_opened.emit()


func toggle_sessions_modal(saved_sessions: Array, sessions_btn: Button) -> void:
	if sessions_modal == null:
		return
	sessions_modal.visible = not sessions_modal.visible
	if sessions_modal.visible:
		refresh_sessions_ui(saved_sessions, sessions_btn)
		list_sessions_requested.emit()


func merged_lobby_worlds(
	local_worlds: Dictionary, available_worlds: Array, is_live_switch: bool
) -> Array:
	# Le lobby ne présente que les 3 bâtiments principaux (SPEC-01).
	# station_aubel / conference_aubel restent scannés en local, mais hors sélection.
	var preferred: Array[String] = [
		"immeuble_aubel", "mall_aubel", "museum_aubel",
	]
	var by_id: Dictionary = {}
	for wid in local_worlds:
		var lw: Dictionary = local_worlds[wid]
		by_id[wid] = {
			"id": wid, "levels": lw["levels"], "exits": lw["exits"],
			"spaces": lw["spaces"], "dims": lw["dims"], "live": false,
		}
	for w in available_worlds:
		if typeof(w) != TYPE_DICTIONARY:
			continue
		var wd: Dictionary = w
		var wid: String = S.str_of(wd, "id")
		if wid.is_empty() or wid == "hall_3":
			continue
		var entry: Dictionary = by_id.get(
			wid, {"id": wid, "levels": ["L0"], "exits": [], "spaces": 0, "dims": "—"}
		)
		if typeof(wd.get("levels")) == TYPE_ARRAY and not (wd["levels"] as Array).is_empty():
			entry["levels"] = wd["levels"]
		if wd.has("title"):
			entry["title"] = str(wd["title"])
		if wd.has("description"):
			entry["description"] = str(wd["description"])
		if typeof(wd.get("dimensions")) == TYPE_ARRAY and (wd["dimensions"] as Array).size() >= 2:
			var dm: Array = wd["dimensions"]
			entry["dims"] = "%d×%d m" % [int(round(float(dm[0]))), int(round(float(dm[1])))]
		if typeof(wd.get("exits")) == TYPE_ARRAY and not (wd["exits"] as Array).is_empty():
			entry["exits"] = wd["exits"]
		if typeof(wd.get("spaces")) == TYPE_ARRAY and not (wd["spaces"] as Array).is_empty():
			entry["spaces"] = (wd["spaces"] as Array).size()
		entry["live"] = is_live_switch
		by_id[wid] = entry
	var out: Array = []
	for pid in preferred:
		if by_id.has(pid):
			out.append(by_id[pid])
	return out


func refresh_lobby(
	local_worlds: Dictionary,
	available_worlds: Array,
	active_world_id: String,
	is_live_switch: bool,
	lobby_btn: Button,
) -> void:
	if lobby_grid == null:
		return
	for c in lobby_grid.get_children():
		c.queue_free()
	lobby_cards.clear()
	var worlds: Array = merged_lobby_worlds(local_worlds, available_worlds, is_live_switch)
	if lobby_status_lbl != null:
		lobby_status_lbl.text = (
			"Serveur Live connecté" if is_live_switch else "Hors-ligne · Démo 60 agents"
		)
		lobby_status_lbl.add_theme_color_override(
			"font_color", S.GREEN if is_live_switch else Color("#a5f3fc")
		)
	if lobby_btn != null:
		lobby_btn.text = "Mondes (%d)" % maxi(worlds.size(), 1)
	if lobby_tab_worlds != null:
		lobby_tab_worlds.text = "Lieux (%d)" % maxi(worlds.size(), 1)
	for w in worlds:
		_add_world_card(w as Dictionary, active_world_id)


func refresh_sessions_ui(saved_sessions: Array, sessions_btn: Button) -> void:
	var cb: Callable = func(sid: String) -> void: replay_session_requested.emit(sid)
	Sessions.populate_sessions(sessions_list_box, saved_sessions, cb)
	Sessions.populate_sessions(lobby_sessions_box, saved_sessions, cb)
	if sessions_btn != null:
		sessions_btn.text = (
			"Sessions (%d)" % saved_sessions.size()
			if not saved_sessions.is_empty() else "Sessions"
		)
	if lobby_tab_sessions != null:
		lobby_tab_sessions.text = "Sessions sauvegardées (%d)" % saved_sessions.size()


func refresh_world_picker(
	available_worlds: Array,
	policies: Array,
	active_world_id: String,
	active_policy: String,
	level_order: Array,
	sim_level: String,
) -> void:
	_available_worlds = available_worlds
	_level_order = level_order
	_world_id = active_world_id
	_sim_level = sim_level
	if world_pick == null:
		return
	world_pick.clear()
	var cur: int = 0
	var ids: Array[String] = []
	for w in available_worlds:
		var wid: String = S.str_of(w, "id") if typeof(w) == TYPE_DICTIONARY else str(w)
		if not wid.is_empty():
			ids.append(wid)
	if ids.is_empty() and not active_world_id.is_empty():
		ids.append(active_world_id)
	for i in range(ids.size()):
		world_pick.add_item(ids[i])
		world_pick.set_item_metadata(i, ids[i])
		if ids[i] == active_world_id:
			cur = i
	if world_pick.item_count > 0:
		world_pick.select(cur)
	fill_level_pick()
	policy_pick.clear()
	policy_pick.add_item("(défaut)")
	var sel: int = 0
	for p in policies:
		var ps: String = (
			S.str_of(p, "id", S.str_of(p, "name", str(p)))
			if typeof(p) == TYPE_DICTIONARY else str(p)
		)
		policy_pick.add_item(ps)
		if ps == active_policy:
			sel = policy_pick.item_count - 1
	if policies.is_empty() and not active_policy.is_empty():
		policy_pick.add_item(active_policy)
		sel = 1
	policy_pick.select(sel)


func fill_level_pick() -> void:
	if level_pick == null or world_pick == null:
		return
	level_pick.clear()
	var wid: String = ""
	if world_pick.selected >= 0 and world_pick.item_count > 0:
		wid = str(world_pick.get_item_metadata(world_pick.selected))
	var levels: Array = []
	for w in _available_worlds:
		if typeof(w) == TYPE_DICTIONARY and S.str_of(w, "id") == wid:
			if typeof((w as Dictionary).get("levels")) == TYPE_ARRAY:
				levels = (w as Dictionary)["levels"]
	if levels.is_empty():
		levels = _level_order.duplicate() if wid == _world_id else []
	if levels.is_empty():
		levels = [_sim_level]
	for l in levels:
		level_pick.add_item(S.str_of(l, "id", str(l)) if typeof(l) == TYPE_DICTIONARY else str(l))
	for i in range(level_pick.item_count):
		if level_pick.get_item_text(i) == _sim_level:
			level_pick.select(i)


func trigger_switch_pressed() -> void:
	if world_pick == null or world_pick.selected < 0:
		return
	var wid: String = str(world_pick.get_item_metadata(world_pick.selected))
	var lvl: String = ""
	if level_pick.selected >= 0 and level_pick.item_count > 0:
		lvl = level_pick.get_item_text(level_pick.selected)
	var pol: String = ""
	if policy_pick.selected >= 0 and policy_pick.item_count > 0:
		pol = policy_pick.get_item_text(policy_pick.selected)
		if pol == "(défaut)":
			pol = ""
	switch_requested.emit(wid, lvl, pol)


func get_card_selection(wid: String) -> Dictionary:
	var lvl: String = "L0"
	var pol: String = "rules"
	if lobby_cards.has(wid):
		var c: Dictionary = lobby_cards[wid]
		var lo: OptionButton = c["level_opt"]
		var po: OptionButton = c["policy_opt"]
		if lo.selected >= 0 and lo.item_count > 0:
			lvl = lo.get_item_text(lo.selected)
		if po.selected >= 0 and po.item_count > 0:
			pol = po.get_item_text(po.selected)
	return {"level": lvl, "policy": pol}


func _build_lobby(root: Control) -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "LobbyOverlay"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.05, 0.09, 0.52)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	lobby = backdrop
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var modal: PanelContainer = S.panel()
	modal.custom_minimum_size = Vector2(920.0, 620.0)
	modal.add_theme_stylebox_override(
		"panel", S.style(Color(0.045, 0.072, 0.118, 0.94), S.CYAN, 16.0)
	)
	center.add_child(modal)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	modal.add_child(vbox)
	_build_lobby_header(vbox)
	_build_lobby_body(vbox)
	_build_lobby_footer(vbox)


func _build_lobby_header(vbox: VBoxContainer) -> void:
	var hrow: HBoxContainer = HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	vbox.add_child(hrow)
	var hcol: VBoxContainer = VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", 2)
	hcol.add_child(S.label("MARÉE v3 — Simulateur d'Évacuation 3D", 19, S.CYAN))
	hcol.add_child(S.label(
		"Choisissez un lieu, lancez la simulation, "
		+ "puis cliquez un personnage ou déclenchez une crise.",
		12, S.DIM
	))
	hrow.add_child(hcol)
	lobby_status_lbl = S.label("Mode Démo hors-ligne prêt", 12, Color("#a5f3fc"))
	hrow.add_child(lobby_status_lbl)
	var close_btn: Button = S.button("Fermer")
	close_btn.pressed.connect(func() -> void: set_lobby_visible(false))
	hrow.add_child(close_btn)
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	vbox.add_child(tabs)
	lobby_tab_worlds = S.button("Lieux (4)", true)
	lobby_tab_worlds.set_pressed_no_signal(true)
	lobby_tab_worlds.pressed.connect(func() -> void: _set_lobby_tab("worlds"))
	tabs.add_child(lobby_tab_worlds)
	lobby_tab_sessions = S.button("Sessions sauvegardées (0)", true)
	lobby_tab_sessions.pressed.connect(func() -> void: _set_lobby_tab("sessions"))
	tabs.add_child(lobby_tab_sessions)


func _build_lobby_body(vbox: VBoxContainer) -> void:
	lobby_worlds_wrap = VBoxContainer.new()
	lobby_worlds_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(lobby_worlds_wrap)
	var wscroll: ScrollContainer = ScrollContainer.new()
	wscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lobby_worlds_wrap.add_child(wscroll)
	lobby_grid = GridContainer.new()
	lobby_grid.columns = 2
	lobby_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_grid.add_theme_constant_override("h_separation", 14)
	lobby_grid.add_theme_constant_override("v_separation", 14)
	wscroll.add_child(lobby_grid)
	var lscroll: ScrollContainer = ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.visible = false
	vbox.add_child(lscroll)
	lobby_sessions_wrap = lscroll
	lobby_sessions_box = VBoxContainer.new()
	lobby_sessions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_sessions_box.add_theme_constant_override("separation", 8)
	lscroll.add_child(lobby_sessions_box)


func _build_lobby_footer(vbox: VBoxContainer) -> void:
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	vbox.add_child(foot)
	foot.add_child(S.label("Sélection rapide :", 11, S.DIM))
	world_pick = S.dropdown(150.0)
	foot.add_child(world_pick)
	level_pick = S.dropdown(65.0)
	foot.add_child(level_pick)
	policy_pick = S.dropdown(105.0)
	foot.add_child(policy_pick)
	switch_btn = S.button("Switch")
	switch_btn.pressed.connect(trigger_switch_pressed)
	switch_btn.disabled = true
	foot.add_child(switch_btn)
	world_pick.item_selected.connect(func(_i: int) -> void: fill_level_pick())
	var fsp: Control = Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)
	foot.add_child(S.label("Glisser: Déplacer · Clic droit: Orbite 360° · F: Suivre", 11, S.DIM))


func _set_lobby_tab(tab: String) -> void:
	var show_sessions: bool = (tab == "sessions")
	if lobby_worlds_wrap != null:
		lobby_worlds_wrap.visible = not show_sessions
	if lobby_sessions_wrap != null:
		lobby_sessions_wrap.visible = show_sessions
	if lobby_tab_worlds != null:
		lobby_tab_worlds.set_pressed_no_signal(not show_sessions)
	if lobby_tab_sessions != null:
		lobby_tab_sessions.set_pressed_no_signal(show_sessions)
	if show_sessions:
		list_sessions_requested.emit()


func _add_world_card(w: Dictionary, active_world_id: String) -> void:
	var wid: String = str(w["id"])
	var meta: Dictionary = S.WORLD_META.get(wid, {})
	var title: String = S.str_of(
		w, "title", S.str_of(meta, "title", wid.capitalize().replace("_", " "))
	)
	var badge_txt: String = S.str_of(meta, "badge", "MODULAIRE")
	var desc: String = S.str_of(
		w, "description", S.str_of(meta, "desc", "Environnement architectural MARÉE v3.")
	)
	var accent: Color = Color(S.str_of(meta, "accent", "#38bdf8"))
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var border_col: Color = accent if wid == active_world_id else S.SLATE
	card.add_theme_stylebox_override(
		"panel", S.style(Color(0.07, 0.105, 0.165, 0.95), border_col, 12.0)
	)
	lobby_grid.add_child(card)
	var cb: VBoxContainer = VBoxContainer.new()
	cb.add_theme_constant_override("separation", 6)
	card.add_child(cb)
	var color_bar: ColorRect = ColorRect.new()
	color_bar.color = accent
	color_bar.custom_minimum_size = Vector2(0.0, 5.0)
	color_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.add_child(color_bar)
	var top_r: HBoxContainer = HBoxContainer.new()
	cb.add_child(top_r)
	var tlbl: Label = S.label(title, 15, S.INK)
	tlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_r.add_child(tlbl)
	var bp: PanelContainer = PanelContainer.new()
	bp.add_theme_stylebox_override(
		"panel", S.style(Color(accent.r, accent.g, accent.b, 0.18), accent, 4.0)
	)
	bp.add_child(S.label(badge_txt, 10, accent))
	top_r.add_child(bp)
	var dlbl: Label = S.label(desc, 11, S.DIM)
	dlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dlbl.custom_minimum_size = Vector2(360.0, 0.0)
	cb.add_child(dlbl)
	var ex_arr: Array = w.get("exits", [])
	var ex_str: String = (
		" · ".join(ex_arr.map(func(x: Variant) -> String: return str(x)))
		if not ex_arr.is_empty() else "A · B · C"
	)
	var info_txt: String = "%d sorties (%s) · %s · %d zones" % [
		maxi(ex_arr.size(), 3), ex_str, str(w.get("dims", "—")), int(w.get("spaces", 0)),
	]
	cb.add_child(S.label(info_txt, 11, Color("#cbd5e1")))
	var ctrl_r: HBoxContainer = HBoxContainer.new()
	ctrl_r.add_theme_constant_override("separation", 6)
	cb.add_child(ctrl_r)
	var lv_opt: OptionButton = S.dropdown(62.0)
	var lvs: Array = w.get("levels", ["L0"])
	if lvs.is_empty():
		lvs = ["L0"]
	for l in lvs:
		lv_opt.add_item(str(l))
	ctrl_r.add_child(lv_opt)
	var pol_opt: OptionButton = S.dropdown(88.0)
	for p in ["rules", "hybrid", "llm"]:
		pol_opt.add_item(p)
	ctrl_r.add_child(pol_opt)
	var spc: Control = Control.new()
	spc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_r.add_child(spc)
	var lbtn: Button = S.button("Lancer ->")
	lbtn.add_theme_stylebox_override(
		"normal", S.style(Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.96), accent, 8.0)
	)
	lbtn.add_theme_color_override("font_color", Color("#ffffff"))
	lbtn.pressed.connect(func() -> void:
		var sel: Dictionary = get_card_selection(wid)
		launch_requested.emit(wid, str(sel["level"]), str(sel["policy"]))
	)
	ctrl_r.add_child(lbtn)
	lobby_cards[wid] = {"level_opt": lv_opt, "policy_opt": pol_opt, "launch_btn": lbtn}
