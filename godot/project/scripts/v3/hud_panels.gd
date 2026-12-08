class_name MareeHudPanels
extends RefCounted
## Panneaux latéraux et surcouches HUD : Directeur de crise (placement Feu/Fumée + rayon
## + intensité + effacement), Dossier agent, popover Aide, bandeau PA et toast.

signal inject_smoke_requested()
signal inject_exit_closed_requested(exit_id: String)
signal inject_announcement_requested(text: String)
signal placement_mode_changed(active: bool, kind: String, radius: float, intensity: float)
signal clear_hazards_requested()
signal follow_toggled(on: bool)

const S = preload("res://scripts/v3/hud_styles.gd")
const DossierFmt = preload("res://scripts/v3/hud_dossier.gd")

var drawer: PanelContainer
var announce_edit: LineEdit
var exit_pick: OptionButton
var inject_buttons: Array[Button] = []
var hint: Label
var notes_lbl: Label
var placement_btn: Button
var clear_hazards_btn: Button
var kind_fire_btn: Button
var kind_smoke_btn: Button
var radius_slider: HSlider
var radius_lbl: Label
var intensity_slider: HSlider
var intensity_lbl: Label
var hazard_kind: String = "fire"
var hazard_radius: float = 8.0
var hazard_intensity: float = 1.2
var placement_active: bool = false

var dossier_panel: PanelContainer
var dossier_title: Label
var dossier_text: RichTextLabel
var follow_btn: Button
var help_panel: PanelContainer
var banner: PanelContainer
var banner_lbl: Label
var toast_panel: PanelContainer
var toast_lbl: Label
var toast_text: String = ""
var toast_until: float = -1000.0


func build(root: Control) -> void:
	_build_help_popover(root)
	_build_crisis_drawer(root)
	_build_dossier_panel(root)
	_build_banner(root)
	_build_toast(root)


func toggle_drawer(drawer_toggle: Button) -> void:
	drawer.visible = not drawer.visible
	if drawer_toggle != null:
		drawer_toggle.text = "Crise [v]" if drawer.visible else "Crise"


func toggle_help(help_btn: Button, force: Variant = null) -> void:
	if help_panel == null:
		return
	var next_vis: bool = not help_panel.visible if force == null else bool(force)
	help_panel.visible = next_vis
	if help_btn != null:
		help_btn.set_pressed_no_signal(next_vis)


func set_placement_active(active: bool) -> void:
	placement_active = active
	if placement_btn != null:
		placement_btn.set_pressed_no_signal(active)
		placement_btn.text = (
			"Placement actif (cliquez le sol)" if active else "Placer Feu / Fumée"
		)
	placement_mode_changed.emit(placement_active, hazard_kind, hazard_radius, hazard_intensity)


func get_hazard_params() -> Dictionary:
	return {
		"active": placement_active,
		"kind": hazard_kind,
		"radius": hazard_radius,
		"intensity": hazard_intensity,
	}


func sync_follow_button(following: bool) -> void:
	if follow_btn != null:
		follow_btn.set_pressed_no_signal(following)
		follow_btn.text = "Suivi actif · Échap" if following else "Suivre (F)"


func apply_live_state(is_live: bool) -> void:
	for b in inject_buttons:
		b.disabled = not is_live
	if not is_live and placement_active:
		set_placement_active(false)
	if hint != null:
		hint.text = (
			"Activez « Placer Feu / Fumée » puis cliquez le sol"
			if is_live else "Rejeu : injection désactivée"
		)


func show_toast(msg: String, duration_s: float = 4.0) -> void:
	toast_text = msg
	toast_until = Time.get_ticks_msec() / 1000.0 + duration_s


func refresh_exit_options(
	level_order: Array, sim_level: String, level_dict_fn: Callable, exit_center: Dictionary
) -> void:
	if exit_pick == null:
		return
	var ids: Array[String] = []
	for lid in level_order:
		if lid != sim_level and level_order.size() > 1 and sim_level in level_order:
			continue
		var lv: Dictionary = level_dict_fn.call(lid)
		for ex in lv.get("exits", []):
			var eid: String = S.str_of(ex as Dictionary, "id")
			if not eid.is_empty() and not (eid in ids):
				ids.append(eid)
	if ids.is_empty():
		for eid in exit_center:
			ids.append(str(eid))
	var same: bool = exit_pick.item_count == ids.size()
	if same:
		for i in range(ids.size()):
			if exit_pick.get_item_text(i) != ids[i]:
				same = false
	if same:
		return
	exit_pick.clear()
	for eid in ids:
		exit_pick.add_item(eid)
	if exit_pick.item_count > 0:
		exit_pick.select(0)


func update_overlays(
	now: float, announcement: String, announcement_at: float, notes: Array[String]
) -> void:
	if notes_lbl != null:
		notes_lbl.text = "\n".join(notes)
	if toast_panel != null:
		var rem: float = toast_until - now
		if not toast_text.is_empty() and rem > 0.0:
			toast_lbl.text = toast_text
			toast_panel.modulate.a = clampf(rem / 0.8, 0.0, 1.0)
		else:
			toast_panel.modulate.a = 0.0
	var age: float = now - announcement_at
	if banner != null:
		if not announcement.is_empty() and age < S.BANNER_S:
			banner_lbl.text = "ANNONCE : " + announcement
			banner.modulate.a = clampf((S.BANNER_S - age) / 1.5, 0.0, 1.0)
		else:
			banner.modulate.a = 0.0


func render_dossier(
	selected: String,
	agents: Dictionary,
	dossier: Dictionary,
	actor: Node3D,
	exit_center: Dictionary,
	closed_exits: Dictionary,
	aid_of_fn: Callable,
) -> void:
	var res: Dictionary = DossierFmt.format_dossier(
		selected, agents, dossier, actor, exit_center, closed_exits, aid_of_fn
	)
	dossier_title.text = str(res["title"])
	dossier_text.text = str(res["bbcode"])


func _set_hazard_kind(kind: String) -> void:
	hazard_kind = "fire" if kind == "fire" else "smoke"
	if kind_fire_btn != null:
		kind_fire_btn.set_pressed_no_signal(hazard_kind == "fire")
	if kind_smoke_btn != null:
		kind_smoke_btn.set_pressed_no_signal(hazard_kind == "smoke")
	placement_mode_changed.emit(placement_active, hazard_kind, hazard_radius, hazard_intensity)


func _build_help_popover(root: Control) -> void:
	help_panel = S.panel()
	help_panel.name = "HelpPopover"
	help_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	help_panel.offset_left = -410
	help_panel.offset_right = -12
	help_panel.offset_top = 60
	help_panel.offset_bottom = 295
	help_panel.visible = false
	root.add_child(help_panel)
	var hbox: VBoxContainer = VBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	help_panel.add_child(hbox)
	var htop: HBoxContainer = HBoxContainer.new()
	hbox.add_child(htop)
	var ht: Label = S.label("Guide rapide — Contrôles 3D", 14, S.CYAN)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	htop.add_child(ht)
	var hclose: Button = S.button("X")
	hclose.pressed.connect(func() -> void: help_panel.visible = false)
	htop.add_child(hclose)
	for tip in [
		"- Glisser gauche : Déplacer la caméra (comme Google Maps)",
		"- Clic droit + glisser (ou Ctrl + glisser) : Orbite libre 360° (même en suivi !)",
		"- Molette : Zoom avant / arrière",
		"- Clic sur un personnage : Ouvrir sa fiche · Touche F pour le suivre",
		"- Crise -> Placer Feu / Fumée : Choisissez type, rayon, intensité et cliquez le sol",
		"- Barre lecture : Recommencer, Pause (Espace), Vitesse, Sauvegarder & Rejouer",
	]:
		var tl: Label = S.label(tip, 11, S.INK)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hbox.add_child(tl)


func _build_crisis_drawer(root: Control) -> void:
	drawer = S.panel()
	drawer.position = Vector2(12.0, 60.0)
	drawer.custom_minimum_size = Vector2(324.0, 0.0)
	drawer.visible = false
	root.add_child(drawer)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	drawer.add_child(box)
	box.add_child(S.label("DIRECTEUR DE CRISE", 12, S.CYAN))
	_build_hazard_controls(box)
	box.add_child(S.label("2. Fermer une sortie", 11, S.WARN))
	var r2: HBoxContainer = HBoxContainer.new()
	r2.add_theme_constant_override("separation", 6)
	box.add_child(r2)
	exit_pick = S.dropdown(96.0)
	r2.add_child(exit_pick)
	var close_btn: Button = S.button("Fermer la sortie")
	close_btn.pressed.connect(func() -> void:
		if exit_pick.selected >= 0:
			inject_exit_closed_requested.emit(exit_pick.get_item_text(exit_pick.selected))
	)
	r2.add_child(close_btn)
	inject_buttons.append(close_btn)
	box.add_child(S.label("3. Annonce micro", 11, S.WARN))
	announce_edit = LineEdit.new()
	announce_edit.text = "Évacuez par la sortie B"
	announce_edit.add_theme_font_size_override("font_size", 12)
	announce_edit.add_theme_stylebox_override(
		"normal", S.style(Color(0.04, 0.06, 0.1, 0.95), S.SLATE, 6.0)
	)
	announce_edit.add_theme_stylebox_override(
		"focus", S.style(Color(0.04, 0.06, 0.1, 0.95), S.CYAN, 6.0)
	)
	box.add_child(announce_edit)
	for preset in [
		"Évacuez par la sortie B",
		"Sortie A bloquée — contournez",
		"Fausse alerte — restez calmes",
	]:
		var pb: Button = S.button("Annonce : " + preset)
		pb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pb.pressed.connect(func() -> void:
			announce_edit.text = preset
			inject_announcement_requested.emit(preset)
		)
		box.add_child(pb)
		inject_buttons.append(pb)
	var send_btn: Button = S.button("Envoyer l'annonce")
	send_btn.pressed.connect(func() -> void:
		inject_announcement_requested.emit(announce_edit.text.strip_edges())
	)
	box.add_child(send_btn)
	inject_buttons.append(send_btn)
	hint = S.label("connexion…", 11, S.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(300.0, 0.0)
	box.add_child(hint)
	notes_lbl = S.label("", 11, S.WARN)
	notes_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes_lbl.custom_minimum_size = Vector2(300.0, 0.0)
	box.add_child(notes_lbl)


func _build_hazard_controls(box: VBoxContainer) -> void:
	box.add_child(S.label("1. Feu / Fumée interactif", 11, S.WARN))
	var krow: HBoxContainer = HBoxContainer.new()
	krow.add_theme_constant_override("separation", 6)
	box.add_child(krow)
	kind_fire_btn = S.button("Feu", true)
	kind_fire_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_fire_btn.set_pressed_no_signal(true)
	kind_fire_btn.pressed.connect(func() -> void: _set_hazard_kind("fire"))
	krow.add_child(kind_fire_btn)
	kind_smoke_btn = S.button("Fumée", true)
	kind_smoke_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_smoke_btn.pressed.connect(func() -> void: _set_hazard_kind("smoke"))
	krow.add_child(kind_smoke_btn)
	radius_lbl = S.label("Rayon : %.1f m" % hazard_radius, 11, S.INK)
	box.add_child(radius_lbl)
	radius_slider = HSlider.new()
	radius_slider.min_value = 3.0
	radius_slider.max_value = 25.0
	radius_slider.step = 0.5
	radius_slider.value = hazard_radius
	radius_slider.value_changed.connect(func(v: float) -> void:
		hazard_radius = v
		radius_lbl.text = "Rayon : %.1f m" % v
		placement_mode_changed.emit(placement_active, hazard_kind, hazard_radius, hazard_intensity)
	)
	box.add_child(radius_slider)
	intensity_lbl = S.label("Intensité : %.1f×" % hazard_intensity, 11, S.INK)
	box.add_child(intensity_lbl)
	intensity_slider = HSlider.new()
	intensity_slider.min_value = 0.5
	intensity_slider.max_value = 3.0
	intensity_slider.step = 0.1
	intensity_slider.value = hazard_intensity
	intensity_slider.value_changed.connect(func(v: float) -> void:
		hazard_intensity = v
		intensity_lbl.text = "Intensité : %.1f×" % v
		placement_mode_changed.emit(placement_active, hazard_kind, hazard_radius, hazard_intensity)
	)
	box.add_child(intensity_slider)
	var arow: HBoxContainer = HBoxContainer.new()
	arow.add_theme_constant_override("separation", 6)
	box.add_child(arow)
	placement_btn = S.button("Placer Feu / Fumée", true)
	placement_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	placement_btn.toggled.connect(func(on: bool) -> void: set_placement_active(on))
	arow.add_child(placement_btn)
	inject_buttons.append(placement_btn)
	clear_hazards_btn = S.button("Effacer")
	clear_hazards_btn.tooltip_text = "Effacer tous les feux et fumées actifs"
	clear_hazards_btn.pressed.connect(func() -> void: clear_hazards_requested.emit())
	arow.add_child(clear_hazards_btn)
	inject_buttons.append(clear_hazards_btn)


func _build_dossier_panel(root: Control) -> void:
	dossier_panel = S.panel()
	dossier_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	dossier_panel.offset_left = -352
	dossier_panel.offset_right = -12
	dossier_panel.offset_top = 60
	dossier_panel.offset_bottom = -74
	dossier_panel.visible = false
	root.add_child(dossier_panel)
	var dbox: VBoxContainer = VBoxContainer.new()
	dbox.add_theme_constant_override("separation", 6)
	dossier_panel.add_child(dbox)
	var head: HBoxContainer = HBoxContainer.new()
	dbox.add_child(head)
	dossier_title = S.label("—", 15, S.CYAN)
	dossier_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(dossier_title)
	follow_btn = S.button("Suivre (F)", true)
	follow_btn.toggled.connect(func(on: bool) -> void: follow_toggled.emit(on))
	head.add_child(follow_btn)
	dossier_text = RichTextLabel.new()
	dossier_text.bbcode_enabled = true
	dossier_text.scroll_active = true
	dossier_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dossier_text.add_theme_font_size_override("normal_font_size", 12)
	dossier_text.add_theme_font_size_override("bold_font_size", 12)
	dbox.add_child(dossier_text)


func _build_banner(root: Control) -> void:
	banner = S.panel()
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -240
	banner.offset_right = 240
	banner.offset_top = 60
	banner.offset_bottom = 98
	banner.modulate.a = 0.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(banner as S.BracketPanel).bracket = S.WARN
	root.add_child(banner)
	banner_lbl = S.label("", 14, Color("#fde68a"))
	banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.add_child(banner_lbl)


func _build_toast(root: Control) -> void:
	toast_panel = S.panel(false)
	toast_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_panel.offset_left = -210
	toast_panel.offset_right = 210
	toast_panel.offset_top = -98
	toast_panel.offset_bottom = -62
	toast_panel.add_theme_stylebox_override(
		"panel", S.style(Color(0.04, 0.22, 0.14, 0.94), S.GREEN, 8.0)
	)
	toast_panel.modulate.a = 0.0
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_panel)
	toast_lbl = S.label("", 12, Color("#bbf7d0"))
	toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_panel.add_child(toast_lbl)
