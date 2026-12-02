class_name MareeHudSessions
extends RefCounted
## Modal et listes de sessions sauvegardées & rejeu pour le HUD MARÉE v3.

const S = preload("res://scripts/v3/hud_styles.gd")


static func build_sessions_modal(root: Control) -> Dictionary:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "SessionsModal"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.05, 0.09, 0.56)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	root.add_child(backdrop)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var modal: PanelContainer = S.panel()
	modal.custom_minimum_size = Vector2(680.0, 400.0)
	modal.add_theme_stylebox_override(
		"panel", S.style(Color(0.045, 0.072, 0.118, 0.96), S.CYAN, 14.0)
	)
	center.add_child(modal)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	modal.add_child(vbox)
	var hrow: HBoxContainer = HBoxContainer.new()
	vbox.add_child(hrow)
	var title: Label = S.label("Sessions sauvegardées & Rejeu", 16, S.CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(title)
	var close_btn: Button = S.button("Fermer")
	close_btn.pressed.connect(func() -> void: backdrop.visible = false)
	hrow.add_child(close_btn)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	var list_box: VBoxContainer = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(list_box)
	return {"modal": backdrop, "list_box": list_box}


static func populate_sessions(
	container: VBoxContainer, saved_sessions: Array, on_replay: Callable
) -> void:
	if container == null:
		return
	for c in container.get_children():
		container.remove_child(c)
		c.queue_free()
	if saved_sessions.is_empty():
		var empty: Label = S.label(
			"Aucune session sauvegardée. Cliquez « Sauvegarder » "
			+ "pendant une simulation pour l'enregistrer.",
			12, S.DIM
		)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		container.add_child(empty)
		return
	for s in saved_sessions:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var sd: Dictionary = s
		var sid: String = S.str_of(sd, "id")
		var wid: String = S.str_of(sd, "world_id", "—")
		var meta: Dictionary = S.WORLD_META.get(wid, {})
		var wtitle: String = S.str_of(meta, "title", wid)
		var row_panel: PanelContainer = PanelContainer.new()
		row_panel.add_theme_stylebox_override(
			"panel", S.style(Color(0.08, 0.12, 0.18, 0.92), S.SLATE, 8.0)
		)
		container.add_child(row_panel)
		var r: HBoxContainer = HBoxContainer.new()
		r.add_theme_constant_override("separation", 10)
		row_panel.add_child(r)
		var col: VBoxContainer = VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		col.add_child(S.label("%s  ·  %s" % [S.str_of(sd, "name", wtitle), wtitle], 13, S.INK))
		col.add_child(S.label(
			"Politique: %s  ·  Évacués: %d/%d  ·  %s" % [
				S.str_of(sd, "policy", "rules"),
				int(sd.get("evacuated", 0)),
				int(sd.get("total_agents", 0)),
				S.str_of(sd, "saved_at", "—"),
			], 11, S.DIM
		))
		r.add_child(col)
		var rbtn: Button = S.button("Rejouer")
		rbtn.add_theme_stylebox_override(
			"normal", S.style(Color(0.07, 0.28, 0.34, 0.95), S.CYAN, 7.0)
		)
		rbtn.pressed.connect(func() -> void: on_replay.call(sid))
		r.add_child(rbtn)
