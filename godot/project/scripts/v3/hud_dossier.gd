class_name MareeHudDossier
extends RefCounted
## Formatage BBCode du dossier agent (MESURÉ / DÉDUIT / GÉNÉRÉ + rationales LLM),
## ventilé par onglet de l'inspecteur (croyance, intention, position, niveau).

const S = preload("res://scripts/v3/hud_styles.gd")


static func format_dossier(
	selected: String,
	agents: Dictionary,
	dossier: Dictionary,
	actor: Node3D,
	exit_center: Dictionary,
	closed_exits: Dictionary,
	aid_of_fn: Callable,
) -> Dictionary:
	var e: Dictionary = agents.get(selected, {})
	var labels: Dictionary = (
		dossier["labels"] if typeof(dossier.get("labels")) == TYPE_DICTIONARY else {}
	)
	var measured: Dictionary = (
		labels["measured"] if typeof(labels.get("measured")) == TYPE_DICTIONARY else {}
	)
	var derived: Dictionary = (
		labels["derived"] if typeof(labels.get("derived")) == TYPE_DICTIONARY else {}
	)
	var generated: Dictionary = (
		labels["generated"] if typeof(labels.get("generated")) == TYPE_DICTIONARY else {}
	)
	var dossier_for: String = str(
		aid_of_fn.call(S.str_of(measured, "agent", S.str_of(dossier, "agent")))
	)
	if dossier_for != selected:
		measured = {}
		derived = {}
		generated = {}
	var title: String = "%s · %s" % [selected, S.str_of(e, "profile", "—")]

	var full: String = _measured(measured, e, actor)
	full += _derived(derived, e, exit_center, closed_exits)
	full += _generated(generated, e)

	var sections: Dictionary = {
		"croyance": _tab_croyance(derived, e, exit_center),
		"intention": _tab_intention(measured, e, generated),
		"position": _tab_position(measured, e, actor),
		"niveau": _tab_niveau(derived, e, exit_center),
	}

	return {
		"title": title,
		"bbcode": full,
		"sections": sections,
	}


static func _measured(measured: Dictionary, e: Dictionary, actor: Node3D) -> String:
	var t: String = "[b][color=#22d3ee]MESURÉ[/color][/b]\n"
	t += "archétype : %s\n" % S.esc(S.str_of(measured, "archetype", S.str_of(e, "profile", "—")))
	t += "zone : %s\n" % S.esc(S.str_of(measured, "space", S.str_of(e, "space", "—")))
	if actor != null:
		t += "vitesse : %.2f m/s\n" % float(actor.get("speed"))
		t += "position : (%.1f, %.1f)\n" % [actor.position.x, actor.position.z]
	var pol: String = S.str_of(measured, "policy", S.str_of(e, "policy", ""))
	if not pol.is_empty():
		var model: String = S.str_of(measured, "model_alias", "")
		t += "politique : %s%s\n" % [
			S.esc(pol), (" · " + S.esc(model)) if not model.is_empty() else ""
		]
	return t


static func _derived(
	derived: Dictionary, e: Dictionary, exit_center: Dictionary, closed_exits: Dictionary
) -> String:
	var t: String = "\n[b][color=#a78bfa]DÉDUIT[/color][/b]\n"
	var known: Array = (
		derived["known_exits"] if typeof(derived.get("known_exits")) == TYPE_ARRAY else []
	)
	var unknown: Array[String] = []
	for k in exit_center:
		var ks: String = str(k)
		if not (ks in known) and not known.is_empty():
			unknown.append(ks)
	var known_str: String = (
		", ".join(known.map(func(x: Variant) -> String: return str(x)))
		if not known.is_empty() else "—"
	)
	t += "issues connues : %s\n" % known_str
	if not unknown.is_empty():
		t += "issues inconnues : %s\n" % ", ".join(unknown)
	var beliefs: Dictionary = (
		derived["beliefs"] if typeof(derived.get("beliefs")) == TYPE_DICTIONARY else {}
	)
	for b in beliefs:
		var bd: Variant = beliefs[b]
		var conf: float = (
			float((bd as Dictionary).get("confidence", 0.0))
			if typeof(bd) == TYPE_DICTIONARY else 0.0
		)
		var closed: bool = bool(closed_exits.get(str(b), false))
		var col: Color = S.BELIEF_COLORS.get(str(b), S.NO_BELIEF) as Color
		t += "[color=#%s][*][/color] %s : %d %%%s\n" % [
			col.to_html(false), S.esc(str(b)), int(conf * 100.0),
			"  [color=#ef4444][!] FERMÉE[/color]" if closed else "",
		]
	var bel: String = S.str_of(e, "belief")
	if not bel.is_empty() and bool(closed_exits.get(bel, false)):
		t += "[color=#ef4444][!] croit en la sortie %s, déjà fermée[/color]\n" % S.esc(bel)
	var mem: Array = (
		derived["remembered_events"]
		if typeof(derived.get("remembered_events")) == TYPE_ARRAY else []
	)
	if not mem.is_empty():
		t += "mémoire / entendu :\n"
		for i in range(mini(6, mem.size())):
			var ev: Variant = mem[i]
			if typeof(ev) == TYPE_DICTIONARY:
				var evd: Dictionary = ev
				t += " · t%s %s\n" % [
					str(evd.get("tick", "?")),
					S.esc(S.str_of(evd, "text", S.str_of(evd, "content", ""))),
				]
			else:
				t += " · %s\n" % S.esc(str(ev))
	return t


static func _generated(generated: Dictionary, e: Dictionary) -> String:
	var t: String = "\n[b][color=#fbbf24]GÉNÉRÉ[/color][/b]\n"
	var expl: String = S.str_of(generated, "explanation", S.str_of(e, "explanation", ""))
	if expl.is_empty():
		var ld: Variant = e.get("last_decision")
		if typeof(ld) == TYPE_DICTIONARY:
			expl = S.str_of(ld as Dictionary, "reason")
	t += "%s\n" % (S.esc(expl) if not expl.is_empty() else "(aucune explication reçue)")
	return t


# ----- Onglets de l'inspecteur -------------------------------------------

static func _tab_croyance(derived: Dictionary, e: Dictionary, closed_exits: Dictionary) -> String:
	var t: String = ""
	var beliefs: Dictionary = (
		derived["beliefs"] if typeof(derived.get("beliefs")) == TYPE_DICTIONARY else {}
	)
	if not beliefs.is_empty():
		t += "[b][color=#a78bfa]CROYANCES[/color][/b]\n"
		for b in beliefs:
			var bd: Variant = beliefs[b]
			var conf: float = (
				float((bd as Dictionary).get("confidence", 0.0))
				if typeof(bd) == TYPE_DICTIONARY else 0.0
			)
			var closed: bool = bool(closed_exits.get(str(b), false))
			var col: Color = S.BELIEF_COLORS.get(str(b), S.NO_BELIEF) as Color
			t += "[color=#%s][*][/color] %s : %d %%%s\n" % [
				col.to_html(false), S.esc(str(b)), int(conf * 100.0),
				"  [color=#ef4444][!] FERMÉE[/color]" if closed else "",
			]
	var bel: String = S.str_of(e, "belief")
	if not bel.is_empty():
		var closed: bool = bool(closed_exits.get(bel, false))
		t += "croit en : %s%s\n" % [
			S.esc(bel), "  [color=#ef4444][!] sortie fermée[/color]" if closed else "",
		]
	var known: Array = (
		derived["known_exits"] if typeof(derived.get("known_exits")) == TYPE_ARRAY else []
	)
	if not known.is_empty():
		t += "issues connues : %s\n" % ", ".join(known.map(func(x: Variant) -> String: return str(x)))
	var mem: Array = (
		derived["remembered_events"]
		if typeof(derived.get("remembered_events")) == TYPE_ARRAY else []
	)
	if not mem.is_empty():
		t += "mémoire / entendu :\n"
		for i in range(mini(6, mem.size())):
			var ev: Variant = mem[i]
			if typeof(ev) == TYPE_DICTIONARY:
				t += " · t%s %s\n" % [
					str((ev as Dictionary).get("tick", "?")),
					S.esc(S.str_of(ev as Dictionary, "text", S.str_of(ev as Dictionary, "content", ""))),
				]
			else:
				t += " · %s\n" % S.esc(str(ev))
	if t.is_empty():
		t = "(aucune croyance enregistrée)"
	return t


static func _tab_intention(measured: Dictionary, e: Dictionary, generated: Dictionary) -> String:
	var t: String = "[b][color=#a78bfa]INTENTION[/color][/b]\n"
	var intention: String = S.str_of(e, "intention", "")
	var target: String = S.str_of(e, "intention_target", "")
	if not intention.is_empty():
		t += "action : %s%s\n" % [S.esc(intention), (" → " + S.esc(target)) if not target.is_empty() else ""]
	var pol: String = S.str_of(measured, "policy", S.str_of(e, "policy", ""))
	if not pol.is_empty():
		t += "politique : %s\n" % S.esc(pol)
	var ld: Variant = e.get("last_decision")
	if typeof(ld) == TYPE_DICTIONARY and not (ld as Dictionary).is_empty():
		var d: Dictionary = ld
		t += "dernière décision (t%s) : %s\n" % [str(d.get("tick", "?")), S.esc(str(d.get("rule", "?")))]
		var reason: String = S.str_of(d, "reason", "")
		if not reason.is_empty():
			t += "raison : %s\n" % S.esc(reason)
	var expl: String = S.str_of(generated, "explanation", S.str_of(e, "explanation", ""))
	if expl.is_empty() and typeof(ld) == TYPE_DICTIONARY:
		expl = S.str_of(ld as Dictionary, "reason")
	if not expl.is_empty():
		t += "raison générée : %s\n" % S.esc(expl)
	if t == "[b][color=#a78bfa]INTENTION[/color][/b]\n":
		t = "(aucune intention enregistrée)"
	return t


static func _tab_position(measured: Dictionary, e: Dictionary, actor: Node3D) -> String:
	var t: String = "[b][color=#22d3ee]POSITION[/color][/b]\n"
	t += "archétype : %s\n" % S.esc(S.str_of(measured, "archetype", S.str_of(e, "profile", "—")))
	t += "zone : %s\n" % S.esc(S.str_of(measured, "space", S.str_of(e, "space", "—")))
	t += "niveau : %s\n" % S.esc(str(e.get("level", "L0")))
	if actor != null:
		t += "vitesse : %.2f m/s\n" % float(actor.get("speed"))
		t += "position : (%.1f, %.1f)\n" % [actor.position.x, actor.position.z]
	var pol: String = S.str_of(measured, "policy", S.str_of(e, "policy", ""))
	var model: String = S.str_of(measured, "model_alias", "")
	if not pol.is_empty() or not model.is_empty():
		t += "politique : %s%s\n" % [
			S.esc(pol), (" · " + S.esc(model)) if not model.is_empty() else ""
		]
	if t == "[b][color=#22d3ee]POSITION[/color][/b]\n":
		t = "(aucune position mesurée)"
	return t


static func _tab_niveau(derived: Dictionary, e: Dictionary, exit_center: Dictionary) -> String:
	var t: String = "[b][color=#22d3ee]NIVEAU[/color][/b]\n"
	t += "étage : %s\n" % S.esc(str(e.get("level", "L0")))
	var known: Array = (
		derived["known_exits"] if typeof(derived.get("known_exits")) == TYPE_ARRAY else []
	)
	if not known.is_empty():
		t += "issues connues : %s\n" % ", ".join(known.map(func(x: Variant) -> String: return str(x)))
	var open_ids: Array = []
	var closed_ids: Array = []
	for k in exit_center:
		var ks: String = str(k)
		if bool(exit_center.get(k, false)):
			closed_ids.append(ks)
		else:
			open_ids.append(ks)
	if not open_ids.is_empty():
		t += "issues ouvertes : %s\n" % ", ".join(open_ids)
	if not closed_ids.is_empty():
		t += "issues fermées : %s\n" % ", ".join(closed_ids)
	if t == "[b][color=#22d3ee]NIVEAU[/color][/b]\n":
		t = "(aucun niveau renseigné)"
	return t
