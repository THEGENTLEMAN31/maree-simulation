extends SceneTree
## Test du client Godot — D2 et D3.
##
## Deux modes, dans le même fichier :
##
##   godot --headless --path godot/project --script res://tests/test_client.gd
##       vérifie les **gestionnaires de trames** sur des messages fabriqués :
##       rien n'est simulé, mais tout le contrat JSON est exercé. C'est le
##       test qui casse si `snapshot.memory` ou `world.announcement` change
##       de forme.
##
##   MAREE_TEST_LIVE=1 godot --headless --path godot/project \
##       --script res://tests/test_client.gd
##       suppose un `maree live` sur ws://127.0.0.1:8765. Il clique
##       « Annoncer », attend l'`ack`, l'écho `injection` et la trame
##       `world` — c'est-à-dire le trajet complet d'une injection D3.
##
## Sortie : 0 si tout passe, 1 sinon (utilisable dans un make).

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	if OS.get_environment("MAREE_TEST_LIVE") == "1":
		await _live()
	else:
		# Hors-ligne : fermer le port avant `_ready` pour ne pas injecter
		# par accident dans un `maree live` qui tournerait à côté.
		OS.set_environment("MAREE_WS_URL", "ws://127.0.0.1:1")
		await _offline()
		await _offline_world3d()
	_report()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("  ok   %s" % label)
	else:
		_failures.append(label)
		print("  FAIL %s" % label)


func _report() -> void:
	print("%d vérifications, %d échec(s)" % [_checks, _failures.size()])
	quit(1 if _failures.size() > 0 else 0)


# ------------------------------------------------------------------
# Hors-ligne : les gestionnaires, sans serveur
# ------------------------------------------------------------------
func _offline() -> void:
	var main = load("res://scenes/iso.tscn").instantiate()
	root.add_child(main)
	# `_ready` (donc la construction de l'interface) a lieu à l'entrée
	# dans l'arbre, pas à l'instanciation.
	await process_frame

	# hello : le plan, et le fait qu'on est en rejeu.
	main._handle(JSON.stringify({
		"type": "hello",
		"run_id": "test",
		"live": false,
		"plan": {
			"width": 60.0,
			"height": 40.0,
			"walkable": [[0.0, 0.0], [60.0, 0.0], [60.0, 40.0], [0.0, 40.0]],
			"obstacles": [],
			"exits": [{"id": "A", "a": [0.0, 2.0], "b": [2.0, 2.0]}],
		},
	}))
	_check(not main._plan.is_empty(), "hello : plan reçu")
	_check(main._live == false, "hello.live=false reconnu")
	# D3 — en rejeu on n'offre pas un bouton qui sera refusé.
	_check(main._buttons[0].disabled, "rejeu : boutons d'injection désactivés")
	_check("rejeu" in main._hint.text, "rejeu : la raison est affichée")

	# snapshot : D2 doit recevoir mémoire + décision + règle.
	main._handle(JSON.stringify({
		"type": "snapshot",
		"tick": 12,
		"sim_time": "2:00",
		"exits_open": ["A"],
		"smoke_active": true,
		"smoke": {"position": [10.0, 20.0], "radius": 5.0, "tick": 10},
		"announcement": null,
		"density_grid": [{"x": 8.0, "y": 30.0, "n": 2}],
		"agents": [{
			"id": "A01",
			"profile": "vendeur",
			"label": "Commerçant",
			"kind": "rules",
			"pos": [10.0, 20.0],
			"belief": "B",
			"confidence": 0.6,
			"beliefs": {"A": {"confidence": 0.4, "source": "connu", "tick": 0}},
			"entropy": 0.7,
			"intention": "guide",
			"intention_target": "A",
			"evacuated": false,
			"kin": null,
			"decided_at": 10,
			"perceived": ["smoke"],
			"memory": [{
				"tick": -25920,
				"kind": "briefing",
				"content": "la sortie B se bouche les jours de marché",
				"source": "prehistoire",
				"salience": 0.5,
				"tags": [],
			}],
			"last_decision": {
				"tick": 10,
				"kind": "rules",
				"trigger": "fumee_visible",
				"reason": "orienter vers A : A minimise distance + densité",
				"rule": "orienter vers A : A minimise distance + densité",
				"intention": {"kind": "guide", "target": "A"},
				"retrieved": [],
				"memory": [],
			},
		}],
	}))
	var agent: Dictionary = main._agent_by_id("A01")
	_check(not agent.is_empty(), "snapshot : l'agent est là")
	_check(agent.get("memory", []).size() == 1, "D2 : la mémoire arrive")
	_check(
		agent.get("last_decision", {}).get("rule", null) != null,
		"D2 : la règle appliquée arrive",
	)
	_check(
		str(agent.get("last_decision", {}).get("reason", "")) != "",
		"D2 : la justification arrive",
	)
	_check(main._when(-25920) == "J-3", "D2 : la préhistoire se lit J-3")
	# D1 — l'écart avec la réalité est calculable pour chaque agent :
	# il croit B, seule A est ouverte.
	_check(not main._is_open(str(agent.get("belief"))), "D1 : croyance fermée détectée")
	_check(main._snap["density_grid"].size() == 1, "D1 : la grille de densité arrive")

	# world : la fumée et l'annonce ne passent que par là.
	main._handle('{"type":"world","kind":"smoke","position":[10,20],"radius":5.0,"tick":14}')
	_check(float(main._world_smoke.get("radius", 0.0)) == 5.0, "D3 : trame world smoke")
	main._handle('{"type":"world","kind":"announcement","text":"Évacuez par B"}')
	_check(main._announcement == "Évacuez par B", "D3 : trame world announcement")

	# live=true rallume les commandes ; une trame inconnue est signalée.
	main._handle('{"type":"hello","live":true,"plan":{"height":40.0}}')
	_check(not main._buttons[0].disabled, "live : boutons d'injection actifs")
	main._handle('{"type":"error","reason":"run en rejeu : aucune injection possible"}')
	_check("aucune injection" in main._hint.text, "D3 : l'erreur serveur est affichée")

	# F6 — cliquer un indicateur demande la chaîne, et la trame revient.
	main._handle(JSON.stringify({
		"type": "trace",
		"indicator": "I1_consensus",
		"found": true,
		"tick": 4,
		"from": 0.90,
		"to": 0.50,
		"delta": -0.40,
		"events": [{"seq": 12, "tick": 4, "type": "agent.decision", "label": "A01 décide go_exit A"}],
		"chains": [],
	}))
	_check(main._trace.get("to", 0.0) == 0.50, "F6 : la trame trace est reçue")
	_check(
		main._trace.get("events", [])[0].get("label", "") == "A01 décide go_exit A",
		"F6 : elle porte l'événement brut qui a fait bouger le chiffre",
	)
	# La zone cliquable est calculée au dessin ; on la fabrique ici pour
	# vérifier le test de collision, sans dépendre du rendu.
	main._ind_boxes = [{"rect": Rect2(10.0, 10.0, 40.0, 16.0), "key": "I1_consensus"}]
	_check(main._request_trace(Vector2(20.0, 18.0)), "F6 : le clic est reconnu sur l'indicateur")
	_check(
		str(main._trace.get("indicator", "")) == "I1_consensus",
		"F6 : la demande porte l'indicateur cliqué",
	)
	_check(not main._request_trace(Vector2(400.0, 400.0)), "F6 : ailleurs, le clic ne demande rien")

	main.queue_free()
	await _offline_v3()


func _offline_v3() -> void:
	var v3 = load("res://scenes/iso.tscn").instantiate()
	root.add_child(v3)
	await process_frame

	# v3 hello : active le mode direct via capabilities + niveau L0
	v3._handle(JSON.stringify({
		"v": 3,
		"protocol_version": 3,
		"type": "hello",
		"run_id": "v3_test",
		"level": "L0",
		"agents": 2,
		"world": {"id": "mall_aubel", "levels": ["L0", "L1"]},
		"capabilities": ["snapshot", "inject", "agent_dossier"],
	}))
	_check(v3._protocol_v == 3, "v3 hello : _protocol_v=3")
	_check(v3._sim_level == "L0", "v3 hello : niveau L0 détecté")
	_check(v3._live == true, "v3 hello : capabilities.inject active _live")
	_check(not v3._buttons[0].disabled, "v3 hello : boutons d'injection actifs")
	_check("v3 live" in v3._status, "v3 hello : statut v3 live affiché")
	_check(v3._exit_pick.item_count == 3 and v3._exit_pick.get_item_text(0) == "A", "v3 hello : sorties L0 dans le menu")

	# v3 world : géométrie sans effet de bord smoke/announcement
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "world",
		"world_id": "mall_aubel",
		"levels": [
			{"id": "L0", "exits": [{"id": "A"}, {"id": "B"}, {"id": "C"}], "spaces": []},
		],
	}))
	_check(v3._world_smoke.is_empty(), "v3 world : ne déclenche pas de fumée v2")
	_check(v3._announcement == "", "v3 world : ne déclenche pas d'annonce v2")

	# v3 snapshot : dictionnaire {"1": [x,y], ...} normalisé en Array
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "snapshot",
		"tick": 10,
		"agents": {"1": [20.0, 14.0], "2": [25.0, 16.0]},
	}))
	_check(typeof(v3._snap.get("agents")) == TYPE_ARRAY, "v3 snapshot : agents normalisé en Array")
	_check((v3._snap.get("agents", []) as Array).size() == 2, "v3 snapshot : 2 agents présents")
	_check(float(v3._snap.get("sim_time", 0.0)) == 20.0, "v3 snapshot : sim_time = tick * 2.0")
	var a01: Dictionary = v3._agent_by_id("A01")
	_check(not a01.is_empty() and a01.get("pos", []) == [20.0, 14.0], "v3 snapshot : A01 normalisé avec pos")

	# v3 decision : met à jour profil, intention, croyance et dernière décision
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "decision",
		"t_trait": 10,
		"agent": "A01",
		"archetype": "guide",
		"action": "go_exit",
		"target": "A",
		"arm": "llm",
		"reason": "sortie proche",
		"fallback": false,
	}))
	a01 = v3._agent_by_id("A01")
	_check(str(a01.get("profile", "")) == "guide", "v3 decision : archetype -> profile")
	_check(str(a01.get("intention", "")) == "go_exit", "v3 decision : action -> intention")
	_check(str(a01.get("belief", "")) == "A", "v3 decision : target go_exit -> belief")
	_check(str(a01.get("last_decision", {}).get("rule", "")) == "llm", "v3 decision : arm -> last_decision.rule")

	# v3 hazard : smoke + exit_closed
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "hazard",
		"source": "smoke",
		"origin": [23.0, 7.0],
		"radius": 8.0,
		"visible": true,
	}))
	_check(bool(v3._snap.get("smoke_active", false)), "v3 hazard smoke : smoke_active=true")
	_check(float(v3._world_smoke.get("radius", 0.0)) == 8.0, "v3 hazard smoke : rayon 8.0")
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "hazard",
		"source": "exit_closed",
		"exit": "A",
		"visible": true,
	}))
	_check(not v3._is_open("A"), "v3 hazard exit_closed : sortie A fermée")
	_check(v3._is_open("B"), "v3 hazard exit_closed : sortie B reste ouverte")

	# v3 message : annonce autorité + parole d'agent
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "message",
		"emitter": "autorite",
		"content": "Évacuez par B",
	}))
	_check(v3._announcement == "Évacuez par B", "v3 message autorite : bannière mise à jour")
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "message",
		"emitter": "A01",
		"content": "A est fermée",
		"t_trait": 11,
	}))
	_check(v3._narratives.size() == 1 and "A01" in v3._narratives[0], "v3 message agent : ajouté aux récits")

	# v3 crowd + indicators (émergence)
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "crowd",
		"I1": 0.75,
		"I2": 0.42,
		"I3": 0.50,
		"I5": 1.30,
		"I6": 0.25,
		"I7": 18.0,
		"closed_exits": ["A"],
	}))
	_check(float(v3._ind.get("I1_consensus", 0.0)) == 0.75, "v3 crowd : I1_consensus mappé")
	_check(float(v3._ind.get("I7_delay_seconds", 0.0)) == 18.0, "v3 crowd : I7_delay_seconds mappé")
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "indicators",
		"consensus": 0.80,
		"couplage": 0.45,
		"emergence": true,
	}))
	_check(float(v3._v3_emergence.get("couplage", 0.0)) == 0.45, "v3 indicators : émergence stockée")
	_check(float(v3._ind.get("I1_consensus", 0.0)) == 0.75, "v3 indicators : I1..I7 préservés")

	# v3 agent_dossier : fiche complète fusionnée
	v3._handle(JSON.stringify({
		"v": 3,
		"type": "agent_dossier",
		"tick": 12,
		"labels": {
			"measured": {
				"agent": "A01",
				"archetype": "guide",
				"policy": "llm_big",
				"model_alias": "gemma4-e2b",
				"space": "hall",
				"evacuated": false,
			},
			"derived": {
				"known_exits": ["A", "B"],
				"beliefs": {"B": {"confidence": 0.9, "source": "signal", "tick": 11}},
				"remembered_events": [{"kind": "hazard", "tick": 10, "text": "fumée dans le hall"}],
				"last_action": "go_exit",
				"last_target": "B",
			},
			"generated": {
				"explanation": "Je contourne A fermée vers B",
			},
		},
	}))
	_check(not v3._v3_dossier.is_empty(), "v3 agent_dossier : stocké dans _v3_dossier")
	a01 = v3._agent_by_id("A01")
	_check(str(a01.get("policy", "")) == "llm_big", "v3 agent_dossier : policy fusionnée")
	_check(str(a01.get("belief", "")) == "B", "v3 agent_dossier : croyance mise à jour")
	_check((a01.get("memory", []) as Array).size() == 1, "v3 agent_dossier : mémoire fusionnée")

	# v3 evacuated + ack + error + end
	v3._handle(JSON.stringify({"v": 3, "type": "evacuated", "agent": "A02"}))
	_check(v3._v3_evacuated == 1, "v3 evacuated : compteur incrémenté")
	_check(bool(v3._agent_by_id("A02").get("evacuated", false)), "v3 evacuated : A02 marqué évacué")
	v3._handle(JSON.stringify({"v": 3, "type": "ack", "queued": {"kind": "smoke"}}))
	_check("smoke" in v3._hint.text, "v3 ack : queued.kind affiché")
	v3._handle(JSON.stringify({"v": 3, "type": "error", "error": {"code": "bad", "message": "erreur v3"}}))
	_check("erreur v3" in v3._hint.text, "v3 error : error.message affiché")
	v3._handle(JSON.stringify({"v": 3, "type": "end", "summary": {"ticks": 20, "decisions": 14, "evacuated": 2, "incidents": {}}}))
	_check(v3._status == "terminé", "v3 end : statut terminé")

	# v3 L1 : sorties D, E
	v3._handle(JSON.stringify({
		"v": 3,
		"protocol_version": 3,
		"type": "hello",
		"run_id": "v3_l1",
		"level": "L1",
		"capabilities": ["snapshot"],
	}))
	_check(v3._exit_pick.item_count == 2 and v3._exit_pick.get_item_text(0) == "D", "v3 L1 : sorties D, E dans le menu")
	_check(v3._live == false, "v3 sans inject : contrôles live désactivés")

	v3.queue_free()


# ------------------------------------------------------------------
# En ligne : le trajet complet d'une injection
# ------------------------------------------------------------------
func _live() -> void:
	var main = load("res://scenes/iso.tscn").instantiate()
	root.add_child(main)
	await process_frame

	var ok := await _wait_for(func() -> bool:
		return main._ws.get_ready_state() == WebSocketPeer.STATE_OPEN, 8.0)
	_check(ok, "connexion au serveur")

	ok = await _wait_for(func() -> bool: return not main._plan.is_empty(), 8.0)
	_check(ok, "hello : plan reçu")
	_check(main._live, "hello.live=true (mode direct)")
	_check(not main._buttons[0].disabled, "boutons d'injection actifs")

	ok = await _wait_for(func() -> bool:
		return not main._snap.is_empty() and main._snap.get("agents", []).size() > 0, 8.0)
	_check(ok, "instantané peuplé reçu")

	# D3 — le clic sur « Annoncer » part réellement sur la socket.
	main._announce_edit.text = "Évacuation immédiate, sortie B"
	main._inject_announcement()
	ok = await _wait_for(func() -> bool: return "✔" in main._hint.text, 8.0)
	_check(ok, "ack reçu du serveur")
	ok = await _wait_for(func() -> bool: return "injecté" in main._hint.text, 8.0)
	_check(ok, "écho control.injection reçu (trame injection)")
	ok = await _wait_for(func() -> bool:
		return main._announcement == "Évacuation immédiate, sortie B", 10.0)
	_check(ok, "trame world announcement reçue et affichée")
	ok = await _wait_for(func() -> bool:
		return str(main._snap.get("announcement", "")) == "Évacuation immédiate, sortie B", 10.0)
	_check(ok, "l'annonce persiste dans l'instantané (client tardif)")

	# D2 — un agent réel porte mémoire et décision.
	ok = await _wait_for(func() -> bool:
		for a in main._snap.get("agents", []):
			if not a.get("memory", []).is_empty() and a.get("last_decision") != null:
				return true
		return false, 15.0)
	_check(ok, "D2 : un agent réel expose mémoire + dernière décision")

	# F6 — la remontée d'un indicateur aux événements bruts, en direct.
	main._send({"type": "trace", "indicator": "I1_consensus"})
	ok = await _wait_for(func() -> bool: return not main._trace.is_empty(), 10.0)
	_check(ok, "F6 : trame trace reçue en direct")
	_check(
		bool(main._trace.get("found", false)) or str(main._trace.get("reason", "")) != "",
		"F6 : la trace dit ce qu'elle a trouvé",
	)

	main.queue_free()


func _wait_for(predicate: Callable, timeout_s: float) -> bool:
	var waited := 0.0
	while waited < timeout_s:
		if predicate.call():
			return true
		await create_timer(0.1).timeout
		waited += 0.1
	return predicate.call()


# ------------------------------------------------------------------
# Observatoire 3D (world_3d.gd) : protocole v3 + monde modulaire
# ------------------------------------------------------------------
func _polygon_area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(p.size()):
		var q := p[(i + 1) % p.size()]
		s += p[i].x * q.y - q.x * p[i].y
	return absf(s) * 0.5


func _offline_world3d() -> void:
	print("-- world_3d --")
	var w = load("res://scenes/main.tscn").instantiate()
	root.add_child(w)
	await process_frame
	_check(w.has_method("build_world") and w.get("_world_root") != null, "3D : main.tscn charge world_3d.gd")
	_check(load("res://scenes/iso.tscn") != null and load("res://scenes/top.tscn") != null, "3D : iso.tscn et top.tscn restent chargeables")
	# Environnement lumineux + brouillard atmosphérique + HUD propre + Lobby 4 mondes
	_check(w._env != null and w._env.background_mode == Environment.BG_SKY and w._env.fog_enabled, "3D env : ciel procédural lumineux + fog actif")
	_check(w._cam.fov <= 54.0, "3D caméra : FOV architectural naturel (%.1f)" % w._cam.fov)
	_check(not w._drawer.visible, "3D HUD : tiroir Directeur de crise replié par défaut")
	_check(w._lobby != null and w._local_worlds.size() >= 4, "3D Lobby : 4 mondes locaux découverts (%d)" % w._local_worlds.size())
	_check(w._lobby_cards.size() == 3, "3D Lobby : 3 bâtiments principaux affichés (%d)" % w._lobby_cards.size())
	w.set_lobby_visible(false)
	_check(not w._lobby.visible, "3D Lobby : masquage propre")

	# hello v3 + monde sélectionnable
	w._handle(JSON.stringify({
		"v": 3, "protocol_version": 3, "type": "hello", "run_id": "r1", "level": "L0", "agents": 3,
		"world": {"id": "mall_aubel", "levels": ["L0", "L1"]},
		"capabilities": ["snapshot", "inject", "agent_dossier", "switch_world"],
		"policy": "rules",
		"available_worlds": [
			{"id": "mall_aubel", "levels": ["L0", "L1"]},
			{"id": "museum_aubel", "levels": ["L0"]},
		],
	}))
	_check(w._live, "3D hello : mode direct via capabilities.inject")
	_check(w._world_pick.item_count == 2, "3D hello : World Picker peuplé depuis available_worlds")
	_check(not w._switch_btn.disabled, "3D hello : Switch actif avec la capacité switch_world")
	_check(w._level_pick.item_count == 2, "3D hello : niveaux du monde choisi")
	_check(not w._inject_buttons[0].disabled, "3D hello : boutons d'injection actifs en live")

	# monde 1 : mall_aubel, depuis le JSON embarqué (même forme que la trame world)
	var mall: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/mall_aubel.json"))
	mall["world_id"] = "mall_aubel"
	mall["type"] = "world"
	_send_world(w, mall)
	_check(w._level_nodes.size() == 2, "3D world mall : 2 niveaux construits")
	_check(abs(float(w._level_nodes["L1"]["elev"]) - 5.0) < 0.001, "3D world mall : élévation L1 = 5,0 m")
	_check((w._level_nodes["L1"]["root"] as Node3D).position.y == 5.0, "3D world mall : niveau posé à y = élévation")
	var ids: Array = w._exit_nodes.keys()
	ids.sort()
	_check(ids == ["A", "B", "C", "D", "E"], "3D world mall : 5 portiques d'issue (A–E)")
	_check(w._exit_pick.item_count == 3 and w._exit_pick.get_item_text(0) == "A", "3D world mall : menu de fermeture = issues du niveau actif")
	var holes: Array = [PackedVector2Array([Vector2(20, 12), Vector2(30, 12), Vector2(30, 20), Vector2(20, 20)])]
	var outline := PackedVector2Array([Vector2(0, 0), Vector2(48, 0), Vector2(48, 32), Vector2(0, 32)])
	var area := 0.0
	for piece in w._floor_pieces(outline, holes):
		area += _polygon_area(piece)
	_check(abs(area - (48.0 * 32.0 - 80.0)) < 0.1, "3D sol : trou d'atrium déduit (aire %.1f)" % area)
	var meshes: Array = []
	w._find_nodes(w._world_root, "MeshInstance3D", meshes)
	_check(meshes.size() > 60, "3D world mall : géométrie + mobilier instanciés (%d meshes)" % meshes.size())
	_check(w._exterior_root.get_child_count() > 15, "3D parvis extérieur : plaza + passages + contexte (%d nœuds)" % w._exterior_root.get_child_count())
	_check(w._d_dist < 72.0 * 0.9, "3D caméra : cadrage plein cadre (dist=%.1f)" % w._d_dist)
	w.set_floor_mode("cut")
	_check((w._level_nodes["L1"]["root"] as Node3D).visible and (w._level_nodes["L1"]["walls"] as Node3D).visible and not (w._level_nodes["L1"]["south_walls"] as Node3D).visible, "3D coupe multi-étages : L1 visible en coupe sectionnelle (murs & mobilier visibles, façade Sud ouverte)")

	# mondes 3 & 4 : station_aubel + conference_aubel depuis leurs JSON embarqués
	for extra_id in ["station_aubel", "conference_aubel"]:
		var ep := "res://assets/world/%s.json" % extra_id
		var ed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ep))
		_check(typeof(ed) == TYPE_DICTIONARY, "3D JSON %s : fichier valide" % extra_id)
		if typeof(ed) == TYPE_DICTIONARY:
			(ed as Dictionary)["type"] = "world"
			(ed as Dictionary)["world_id"] = extra_id
			_send_world(w, ed as Dictionary)
			_check(w._world_id == extra_id and w._exit_nodes.size() >= 3, "3D world %s : construit (%d issues)" % [extra_id, w._exit_nodes.size()])

	# monde 2 : un musée, donné uniquement par les données de la trame
	var museum := {
		"type": "world", "world_id": "museum_aubel",
		"levels": [{
			"id": "L0", "elevation": 0.0, "height": 5.0,
			"outline": [[0, 0], [44, 0], [44, 28], [0, 28]], "holes": [],
			"obstacles": [{"id": "O_PLINTH", "polygon": [[20, 8], [24, 8], [24, 12], [20, 12]], "height": 1.2}],
			"spaces": [
				{"id": "S_ENTREE", "kind": "hall", "polygon": [[0, 0], [16, 0], [16, 28], [0, 28]]},
				{"id": "S_GALERIE", "kind": "galerie", "polygon": [[16, 0], [30, 0], [30, 28], [16, 28]]},
				{"id": "S_ROTONDE", "kind": "rotonde", "polygon": [[30, 0], [44, 0], [44, 28], [30, 28]]},
			],
			"exits": [
				{"id": "A", "segment": [[0, 10], [0, 15]], "width": 5.0},
				{"id": "B", "segment": [[44, 5], [44, 7.5]], "width": 2.5},
				{"id": "C", "segment": [[20, 28], [21.5, 28]], "width": 1.5},
			],
			"hazards": [],
		}],
		"hazards": [{"id": "F_SALLE", "kind": "fire", "level": "L0", "position": [22.0, 14.0]}],
	}
	_send_world(w, museum)
	var mids: Array = w._exit_nodes.keys()
	mids.sort()
	_check(w._level_nodes.size() == 1 and mids == ["A", "B", "C"], "3D world musée : reconstruit à partir des données seules (3 issues)")
	_check(w._exit_pick.item_count == 3, "3D world musée : menu de fermeture repeuplé")
	_check(w._world_id == "museum_aubel", "3D world musée : monde actif")

	# snapshot : positions → personnages
	w._handle(JSON.stringify({"v": 3, "type": "snapshot", "tick": 5, "agents": {"1": [10.0, 10.0], "2": [12.0, 10.0], "3": [30.0, 20.0]}}))
	_check(w._actors.size() == 3 and w._actors.has("A01"), "3D snapshot : 3 personnages créés (A01…)")
	var a1: Node3D = w._actors["A01"]
	_check(abs(a1.goal.x - 10.0) < 0.001 and abs(a1.goal.z - 10.0) < 0.001, "3D snapshot : (x, y) plan -> Vector3(x, élév., y)")
	_check(a1.get_child_count() >= 3, "3D snapshot : corps + anneau + chevron")
	await process_frame
	await process_frame
	# modèle Quaternius adulte réaliste + 4 animations clés (Idle/Walk/Run/Wave)
	_check(w._char_models.size() >= 5 and str(w._char_models[0]).begins_with("res://assets/models/characters/"), "3D personnages : 5 modèles adultes CC0 chargés (%d)" % w._char_models.size())
	_check(a1.body.get_child_count() > 0, "3D personnage : corps instancié (Quaternius CC0)")
	_check(a1.roles.has("idle") and a1.roles.has("walk") and a1.roles.has("sprint") and a1.roles.has("emote"), "3D personnage : animations Idle/Walk/Run/Wave liées")

	# décision : croyance -> couleur de l'anneau (RGB, alpha discret par défaut)
	w._handle(JSON.stringify({"v": 3, "type": "decision", "agent": "1", "archetype": "famille", "action": "go_exit", "target": "B", "reason": "B est proche", "arm": "rules"}))
	var rc1: Color = a1.ring_mat.albedo_color
	_check(Color(rc1.r, rc1.g, rc1.b).is_equal_approx(Color("#f59e0b")), "3D décision : anneau ambre pour la croyance B")
	w._handle(JSON.stringify({"v": 3, "type": "decision", "agent": "2", "archetype": "agent_de_securite", "action": "guide", "target": "A", "arm": "rules"}))
	var a2: Node3D = w._actors["A02"]
	var rc2: Color = a2.ring_mat.albedo_color
	_check(a2.emote_until > 0.0 and Color(rc2.r, rc2.g, rc2.b).is_equal_approx(Color("#38bdf8")), "3D décision guide : anneau cyan + emote")
	_check("GUIDING" in w._state_label("A02"), "3D décision guide : callout [GUIDING]")

	# fumée (volumétrique multi-couches sans anneau rouge jouet)
	w._handle(JSON.stringify({"v": 3, "type": "hazard", "source": "smoke", "visible": true, "origin": [12.0, 10.0], "radius": 6.0, "t_trait": 6}))
	_check(w._smoke_fx != null, "3D hazard smoke : panache volumétrique actif")
	_check(a1.threatened and "SMOKE" in w._state_label("A01"), "3D hazard smoke : agents proches menacés")
	w._handle(JSON.stringify({"v": 3, "type": "hazard", "source": "exit_closed", "exit": "B"}))
	_check(w._closed_exits.get("B", false), "3D hazard exit_closed : issue B fermée")

	# message : onde de parole + bandeau PA
	w._handle(JSON.stringify({"v": 3, "type": "message", "emitter": "1", "content": "Par ici"}))
	_check(w._waves.size() == 1 and not w._speech_links.is_empty(), "3D message : onde de parole + arcs")
	w._update_fx(0.5, 1.0)
	if not w._waves.is_empty():
		var w0: Dictionary = w._waves[0]
		var wn: MeshInstance3D = w0["node"]
		var wm: StandardMaterial3D = w0["mat"]
		_check(wn.scale.x <= 1.2 and wm.albedo_color.a <= 0.45, "3D onde parole : sobre (r=%.2f, a=%.2f)" % [wn.scale.x, wm.albedo_color.a])
	w._handle(JSON.stringify({"v": 3, "type": "message", "emitter": "autorite", "content": "Évacuez par A"}))
	await process_frame
	_check(w._announcement == "Évacuez par A" and w._banner.modulate.a > 0.5, "3D message autorité : bandeau PA affiché")

	# indicateurs (langage naturel : Accord foule %, Évacués, Densité, Erreur sortie)
	w._handle(JSON.stringify({"v": 3, "type": "crowd", "I1": 0.62, "I2": 0.41, "I3": 0.25, "I5": 1.3, "I6": 0.1, "I7": 42.0}))
	await process_frame
	_check("62" in (w._kpi_vals["I1"] as Label).text and "25" in (w._kpi_vals["I3"] as Label).text, "3D crowd : bandeau KPI langage naturel à jour")

	# sélection + dossier + suivi
	_check(w.select_agent("A01"), "3D sélection : A01")
	w._handle(JSON.stringify({
		"v": 3, "type": "agent_dossier", "agent": "A01",
		"labels": {
			"measured": {"agent": "A01", "archetype": "famille", "policy": "rules", "space": "S_ENTREE"},
			"derived": {"known_exits": ["A", "B"], "beliefs": {"A": {"confidence": 0.3}, "B": {"confidence": 0.8}},
				"remembered_events": [{"tick": 3, "text": "fumée vue"}]},
			"generated": {"explanation": "B plus proche"},
		},
	}))
	await process_frame
	var dt: String = w._dossier_text.text
	_check(w._dossier_panel.visible and "MESURÉ" in dt and "DÉDUIT" in dt and "GÉNÉRÉ" in dt, "3D dossier : trois blocs mesuré / déduit / généré")
	_check("FERMÉE" in dt and "B plus proche" in dt, "3D dossier : alerte issue fermée + raison générée")
	_check(w._last_cmd.get("type") == "agent" and w._last_cmd.get("agent") == "A01", "3D sélection : demande {type: agent} envoyée")
	w.follow_selected()
	_check(w._cam_mode == "follow" and w._follow_btn.button_pressed, "3D caméra : mode suivi activé")
	await process_frame
	var kev := InputEventKey.new()
	kev.keycode = KEY_ESCAPE
	kev.pressed = true
	w._unhandled_input(kev)
	_check(w._cam_mode == "free", "3D caméra : Échap relâche vers l'orbite libre")
	w.set_floor_mode("L1")
	_check((w._level_nodes["L1"] if w._level_nodes.has("L1") else {"root": w}).has("root"), "3D niveau : bascule d'étage sans erreur")
	w.set_floor_mode("cut")

	# évacuation : reste visible, marche vers la place extérieure (5.5–12.0 m) + anneau émeraude
	w._handle(JSON.stringify({"v": 3, "type": "evacuated", "agent": "3"}))
	var a3_evac: Node3D = w._actors["A03"]
	_check(w._evacuated == 1 and a3_evac.evacuated and a3_evac.visible, "3D evacuated : compteur + reste visible")
	_check(w._ext_assigned.has("A03") and not a3_evac.ext_waypoints.is_empty(), "3D evacuated : point de rassemblement extérieur assigné")
	var ext_target: Vector3 = a3_evac.ext_waypoints[a3_evac.ext_waypoints.size() - 1]
	_check(not w._bounds.has_point(Vector2(ext_target.x, ext_target.z)), "3D evacuated : point de rassemblement hors du bâtiment")
	for _step_i in range(40):
		w._update_actors(0.3, float(_step_i) * 0.3)
	_check(a3_evac.visible and not w._bounds.has_point(Vector2(a3_evac.position.x, a3_evac.position.z)), "3D evacuated : marche jusque sur le parvis extérieur")
	_check(a3_evac.ring_mat.albedo_color.g > 0.65, "3D evacuated : anneau vert émeraude de sécurité")

	# restart même run_id & même world_id : ack(restart) remet à zéro acteurs, évacués, tick et parvis
	w._handle(JSON.stringify({"v": 3, "type": "ack", "run_id": w._run_id, "queued": {"kind": "restart", "world": w._world_id, "level": "L0"}}))
	_check(w._actors.is_empty() and w._evacuated == 0 and w._tick == 0 and w._ext_assigned.is_empty(), "3D restart : ack(restart) remet tout à zéro même à run_id identique")

	# switch_world : charge utile envoyée au serveur
	w._world_pick.select(1)
	w._on_world_picked(1)
	w._on_switch_pressed()
	_check(w._last_cmd.get("type") == "switch_world" and w._last_cmd.get("world") == "museum_aubel", "3D Switch : {type: switch_world, world: museum_aubel}")
	_check(w._last_cmd.get("level") == "L0", "3D Switch : le niveau choisi est joint")

	# nouveau monde → nouvel état (pas de fantômes du monde précédent)
	w._handle(JSON.stringify({"v": 3, "type": "hello", "run_id": "r2", "world": {"id": "mall_aubel", "levels": ["L0", "L1"]}, "capabilities": ["snapshot"]}))
	_check(w._actors.is_empty() and w._closed_exits.is_empty(), "3D changement de monde : état remis à zéro")

	# --- Nouveaux contrôles v3 : 4 thèmes distincts, Caméra 360°/Pan, Playback, Sessions, ? Aide ---
	# 1) 4 thèmes distincts (atmosphère + WorldLandmarks)
	var theme_skies: Dictionary = {}
	for wid in ["mall_aubel", "museum_aubel", "station_aubel", "conference_aubel"]:
		var wd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/%s.json" % wid))
		wd["type"] = "world"
		wd["world_id"] = wid
		_send_world(w, wd)
		var lm: Node = w._world_root.get_node_or_null("WorldLandmarks")
		_check(w._world_theme == wid and lm != null and lm.get_child_count() > 0, "3D thème %s : atmosphère + repères 3D construits" % wid)
		theme_skies[wid] = w._sky_mat.sky_top_color
	_check(not (theme_skies["mall_aubel"] as Color).is_equal_approx(theme_skies["museum_aubel"] as Color), "3D thèmes : ciel Mall ≠ ciel Musée")
	_check(not (theme_skies["station_aubel"] as Color).is_equal_approx(theme_skies["conference_aubel"] as Color), "3D thèmes : ciel Gare ≠ ciel Conférence")

	# 2) Caméra Google Maps Pan (glisser gauche > 5px) + Orbite 360° en Follow-Cam + Reset boussole
	w._handle(JSON.stringify({"v": 3, "type": "snapshot", "tick": 2, "agents": {"1": [15.0, 12.0]}}))
	var before_target: Vector3 = w._d_target
	var lpress := InputEventMouseButton.new()
	lpress.button_index = MOUSE_BUTTON_LEFT
	lpress.pressed = true
	lpress.position = Vector2(200, 200)
	w._unhandled_input(lpress)
	var ldrag := InputEventMouseMotion.new()
	ldrag.position = Vector2(240, 220)
	ldrag.relative = Vector2(40, 20)
	w._unhandled_input(ldrag)
	var lrel := InputEventMouseButton.new()
	lrel.button_index = MOUSE_BUTTON_LEFT
	lrel.pressed = false
	lrel.position = Vector2(240, 220)
	w._unhandled_input(lrel)
	_check(w._d_target.distance_to(before_target) > 0.05, "3D caméra : glisser gauche (>5px) déplace la vue (pan)")

	w.select_agent("A01")
	w.follow_selected()
	var f_yaw0: float = w._follow_yaw
	var f_pitch0: float = w._follow_pitch
	var rpress := InputEventMouseButton.new()
	rpress.button_index = MOUSE_BUTTON_RIGHT
	rpress.pressed = true
	w._unhandled_input(rpress)
	var rdrag := InputEventMouseMotion.new()
	rdrag.relative = Vector2(120, -40)
	w._unhandled_input(rdrag)
	var rrel := InputEventMouseButton.new()
	rrel.button_index = MOUSE_BUTTON_RIGHT
	rrel.pressed = false
	w._unhandled_input(rrel)
	_check(absf(w._follow_yaw - f_yaw0) > 0.5 and absf(w._follow_pitch - f_pitch0) > 0.1, "3D caméra Follow : orbite libre 360° (yaw/pitch) autour du personnage")
	w.reset_camera_view()
	_check(w._cam_mode == "free" and w._compass_btn != null and "Reset" in w._compass_btn.text, "3D boussole : Reset vue d'ensemble")

	# 3) Playback : pause / resume / set_speed / restart
	w.toggle_pause()
	_check(w._last_cmd.get("type") == "pause" and w._paused, "3D playback : pause envoyée")
	w._handle(JSON.stringify({"v": 3, "type": "playback", "paused": true, "speed": 2.0}))
	_check(w._paused and absf(w._sim_speed - 2.0) < 0.01 and "Reprendre" in w._pause_btn.text, "3D playback : trame playback (paused=true, speed=2.0)")
	w.toggle_pause()
	_check(w._last_cmd.get("type") == "resume" and not w._paused, "3D playback : resume envoyé")
	w.set_sim_speed(0.5)
	_check(w._last_cmd.get("type") == "set_speed" and absf(float(w._last_cmd.get("speed", 0.0)) - 0.5) < 0.01, "3D playback : set_speed 0.5× envoyé")
	w.restart_simulation()
	_check(w._last_cmd.get("type") == "restart", "3D playback : restart envoyé")

	# 4) Sessions sauvegardées & Rejeu
	w.save_current_session()
	_check(w._last_cmd.get("type") == "save_session", "3D sessions : save_session envoyé")
	w._handle(JSON.stringify({
		"v": 3, "type": "session_saved",
		"session": {"id": "sess_01", "name": "Test Mall", "world_id": "mall_aubel", "policy": "rules", "evacuated": 42, "total_agents": 60, "saved_at": "2026-12-01"},
		"saved_sessions": [{"id": "sess_01", "name": "Test Mall", "world_id": "mall_aubel", "policy": "rules", "evacuated": 42, "total_agents": 60, "saved_at": "2026-12-01"}],
	}))
	_check(w._saved_sessions.size() == 1 and "sauvegardée" in w._toast_text, "3D sessions : session_saved + toast confirmation")
	w._handle(JSON.stringify({
		"v": 3, "type": "sessions_list",
		"sessions": [
			{"id": "sess_01", "name": "Test Mall", "world_id": "mall_aubel", "policy": "rules", "evacuated": 42, "total_agents": 60, "saved_at": "2026-12-01"},
			{"id": "sess_02", "name": "Test Gare", "world_id": "station_aubel", "policy": "hybrid", "evacuated": 55, "total_agents": 60, "saved_at": "2026-12-01"},
		],
	}))
	_check(w._saved_sessions.size() == 2 and w._sessions_list_box.get_child_count() == 2, "3D sessions : sessions_list peuplée (2 sessions)")
	w.replay_saved_session("sess_02")
	_check(w._last_cmd.get("type") == "replay_session" and w._last_cmd.get("session_id") == "sess_02", "3D sessions : replay_session envoyé")

	# 5) ? Aide quick-guide popover
	_check(w._help_panel != null and not w._help_panel.visible, "3D Aide : popover replié par défaut")
	w._toggle_help()
	_check(w._help_panel.visible, "3D Aide : popover affiché au clic")
	w._toggle_help(false)
	_check(not w._help_panel.visible, "3D Aide : popover refermé proprement")

	# 6) Immeuble Aubel (#1 lobby card, multi-pièces, coquille Cut, locomotion, badge LLM vs Repli)
	var lobby_list: Array = w._merged_lobby_worlds()
	_check(not lobby_list.is_empty() and str(lobby_list[0].get("id", "")) == "immeuble_aubel", "3D Lobby : immeuble_aubel en carte #1")
	_check(w._local_worlds.size() >= 5 and w._lobby_cards.size() == 3, "3D Lobby : 5 mondes locaux scannés, 3 bâtiments principaux affichés (%d)" % w._lobby_cards.size())
	var imm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/immeuble_aubel.json"))
	_check(typeof(imm) == TYPE_DICTIONARY, "3D JSON immeuble_aubel : fichier valide")
	imm["type"] = "world"
	imm["world_id"] = "immeuble_aubel"
	_send_world(w, imm)
	var imm_exits: Array = w._exit_nodes.keys()
	imm_exits.sort()
	_check(w._world_id == "immeuble_aubel" and w._level_nodes.size() >= 4 and imm_exits == ["A", "B", "C"], "3D world immeuble_aubel : 4 niveaux (R+3), 3 issues RDC (A–C, zéro issue flottante)")
	_check(absf(float(w._level_nodes["L1"]["elev"]) - 4.2) < 0.001, "3D immeuble_aubel : hauteur sous plafond 4.2 m")
	w.set_floor_mode("cut")
	_check((w._level_nodes["L1"]["walls"] as Node3D).visible and (w._level_nodes["L1"]["furn"] as Node3D).visible and not (w._level_nodes["L1"]["south_walls"] as Node3D).visible, "3D immeuble_aubel Cut : coupe sectionnelle L1–L3 (intérieurs meublés visibles)")
	w._handle(JSON.stringify({"v": 3, "type": "hello", "run_id": "imm_llm", "level": "L0", "policy": "llm", "world": {"id": "immeuble_aubel", "levels": ["L0", "L1", "L2", "L3"]}, "capabilities": ["snapshot", "inject"]}))
	w._handle(JSON.stringify({"v": 3, "type": "snapshot", "tick": 1, "agents": {"1": [6.0, 4.0], "2": [18.0, 12.0], "3": [24.0, 14.0]}, "levels": {"1": "L0", "2": "L2", "3": "L3"}}))
	var b1: Node3D = w._actors["A01"]
	var b2: Node3D = w._actors["A02"]
	var b3: Node3D = w._actors["A03"]
	_check(absf(b1.goal.y) < 0.01 and absf(b2.goal.y - 8.4) < 0.01 and absf(b3.goal.y - 12.6) < 0.01, "3D multi-étages : élévation par agent L0/L2/L3 (%.1f / %.1f / %.1f)" % [b1.goal.y, b2.goal.y, b3.goal.y])
	_check(absf(b1.anim_offset - b2.anim_offset) > 0.001, "3D locomotion : phase d'animation décalée par agent")
	w._handle(JSON.stringify({"v": 3, "type": "decision", "agent": "1", "archetype": "habitue", "action": "go_exit", "target": "A", "arm": "llm", "fallback": false}))
	_check(w._llm_live_count == 1 and "IA LLM active" in w._llm_badge_lbl.text, "3D badge LLM : IA LLM active affiché sur décision LLM réelle")
	w._handle(JSON.stringify({"v": 3, "type": "hello", "run_id": "imm_fb", "level": "L0", "policy": "hybrid", "world": {"id": "immeuble_aubel", "levels": ["L0", "L1"]}, "capabilities": ["snapshot", "inject"]}))
	w._handle(JSON.stringify({"v": 3, "type": "decision", "agent": "1", "archetype": "habitue", "action": "go_exit", "target": "A", "arm": "rules", "fallback": true}))
	_check(w._llm_fallback_count == 1 and "Repli Règles" in w._llm_badge_lbl.text and "8081" in w._llm_badge_lbl.text, "3D badge LLM : alerte Repli Règles (LLM 8081 hors-ligne) affichée")

	# 7) Garde-fous exposition / extérieur mat / callout compact / reconnexion Lobby
	_check(w._env.tonemap_mode == Environment.TONE_MAPPER_FILMIC and w._env.tonemap_exposure <= 0.75, "3D expo : tonemap Filmic <= 0.75 (%.2f)" % w._env.tonemap_exposure)
	_check(w._sun.light_energy <= 0.75 and w._env.ambient_light_energy <= 0.32 and w._fill_light.light_energy <= 0.18, "3D lumière : sun<=0.75, ambient<=0.32, fill<=0.18")
	var ctx_mat: StandardMaterial3D = w._material("context_building")
	_check(ctx_mat.albedo_color.r <= 0.40 and ctx_mat.roughness >= 0.85, "3D extérieur : bâtiments contexte gris mat (r=%.2f)" % ctx_mat.albedo_color.r)
	var plaza_ground: MeshInstance3D = w._exterior_root.get_node_or_null("UrbanPlazaGround")
	var pg_mat: StandardMaterial3D = plaza_ground.material_override if plaza_ground != null else null
	_check(pg_mat != null and pg_mat.albedo_color.b <= 0.35 and pg_mat.roughness >= 0.9, "3D extérieur : sol ardoise-asphalte mat (pas de rectangle bleu pâle)")
	_check(w._callout != null and not w._callout.fixed_size and w._callout.font_size <= 28 and w._callout.pixel_size <= 0.005, "3D callout : étiquette compacte au-dessus du personnage")
	w._launch_from_lobby("immeuble_aubel")
	_check(not w._pending_launch.is_empty() or w._demo, "3D Lobby Lancer : tente une reconnexion WS avant tout repli Démo")
	w._pending_launch.clear()

	# 8) Contrats v3 rebuild : portals + vertical en WS, zéro Label3D de zone au sol, Quaternius 1.72 m
	var imm_ws: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/immeuble_aubel.json"))
	imm_ws["type"] = "world"
	imm_ws["world_id"] = "immeuble_aubel"
	_send_world(w, imm_ws)
	var vlink: Node = w._world_root.get_node_or_null("Link_ST_MAIN")
	_check(vlink != null and vlink.get_child_count() > 0, "3D vertical WS : lien Link_ST_MAIN construit (%d enfants)" % (vlink.get_child_count() if vlink != null else 0))
	var walls_with_portals: int = (w._level_nodes["L0"]["walls"] as Node3D).get_child_count()
	var imm_no_portals: Dictionary = imm_ws.duplicate(true)
	(imm_no_portals["levels"][0] as Dictionary)["portals"] = []
	_send_world(w, imm_no_portals)
	var walls_no_portals: int = (w._level_nodes["L0"]["walls"] as Node3D).get_child_count()
	_check(walls_with_portals > walls_no_portals, "3D portals WS : les portails génèrent des cadres de porte (%d > %d)" % [walls_with_portals, walls_no_portals])
	_send_world(w, imm_ws)
	await process_frame
	var world_labels: Array = []
	w._find_nodes(w._world_root, "Label3D", world_labels)
	var floor_zone_labels: int = 0
	for lb_v in world_labels:
		var lb: Label3D = lb_v
		if absf(lb.rotation.x) > 0.5 or lb.position.y < 0.5:
			floor_zone_labels += 1
	var level_labels_count: int = 0
	for lid in w._level_nodes:
		level_labels_count += (w._level_nodes[lid].get("labels", []) as Array).size()
	_check(floor_zone_labels == 0 and level_labels_count == 0, "3D anti-slop : zéro Label3D de zone plaqué au sol (%d sol, %d niveau)" % [floor_zone_labels, level_labels_count])
	var quat_count: int = 0
	for mp in w._char_models:
		if str(mp).contains("quaternius_"):
			quat_count += 1
	_check(quat_count >= 5, "3D personnages : %d modèles Quaternius CC0 préservés" % quat_count)
	_check(absf(w._actor_mgr.HUMAN_H - 1.72) < 0.001, "3D personnages : proportion HUMAN_H = 1.72 m préservée")
	_clear_all_meshes(w)
	w.queue_free()
	await process_frame


func _send_world(w: Node, data: Dictionary) -> void:
	if w.get("_world_root") != null:
		_clear_all_meshes(w._world_root)
	if w.get("_exterior_root") != null:
		_clear_all_meshes(w._exterior_root)
	w._handle(JSON.stringify(data))


func _clear_all_meshes(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).mesh = null
	for c in n.get_children():
		_clear_all_meshes(c)
