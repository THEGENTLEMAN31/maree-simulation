class_name MareeProtocolClient
extends RefCounted
## Client WebSocket MARÉE v3 : connexion, reconnexion, routage des trames et état synchronisé.
## Gère les champs v3 `world` (`portals`, `vertical`, `level.name`), playback et sessions.

signal hello_received(payload: Dictionary)
signal world_received(world_id: String, world_data: Dictionary)
signal snapshot_received(tick: int, agents_list: Array, snap: Dictionary)
signal decision_received(aid: String, entry: Dictionary, raw: Dictionary)
signal evacuated_received(aid: String, entry: Dictionary)
signal smoke_received(pos: Vector2, radius: float, tick: int)
signal hazards_updated(hazards_map: Dictionary)
signal hazards_cleared()
signal cells_updated(cells_map: Dictionary)
signal exit_closed_received(exit_id: String)
signal announcement_received(text: String, at_s: float)
signal speech_received(emitter_aid: String, receivers: Array, content: String)
signal crowd_received(indicators: Dictionary, closed_exits: Dictionary)
signal dossier_received(aid: String, dossier: Dictionary, entry: Dictionary)
signal playback_received(paused: bool, speed: float)
signal sessions_updated(sessions: Array)
signal session_saved(meta: Dictionary, sessions: Array)
signal run_reset_requested()
signal demo_launch_requested(world_id: String, level: String)
signal toast_requested(msg: String, duration_s: float)
signal trace_received(trace: Dictionary)

const WorldStore = preload("res://scripts/v3/protocol_world_store.gd")
const DEFAULT_WS_URL: String = "ws://127.0.0.1:8766"

var ws: WebSocketPeer = WebSocketPeer.new()
var demo: bool = false
var live: bool = false
var is_replay: bool = false
var paused: bool = false
var sim_speed: float = 1.0
var protocol_v: int = 3
var status: String = "connexion…"
var run_id: String = ""
var world_id: String = ""
var world: Dictionary = {}
var available_worlds: Array = []
var policies: Array = []
var policy: String = ""
var caps: Array = []
var last_cmd: Dictionary = {}
var sim_level: String = "L0"
var snap: Dictionary = {}
var tick: int = 0
var agents: Dictionary = {}
var closed_exits: Dictionary = {}
var smoke: Dictionary = {}
var cells: Dictionary = {}
var hazards: Dictionary = {}
var ind: Dictionary = {}
var evacuated: int = 0
var total_agents: int = 0
var dossier: Dictionary = {}
var saved_sessions: Array = []
var announcement: String = ""
var announcement_at: float = -1000.0
var notes: Array[String] = []
var pending_launch: Dictionary = {}
var last_reconnect_ms: int = 0
var llm_live_count: int = 0
var llm_fallback_count: int = 0
var local_worlds: Dictionary = {}
var world_bounds: Rect2 = Rect2(0, 0, 50, 34)
var _trace: Dictionary = {}


static func aid_of(raw: String) -> String:
	if raw.is_valid_int():
		return "A%02d" % int(raw)
	return raw


func connect_ws() -> Error:
	last_reconnect_ms = Time.get_ticks_msec()
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 8 * 1024 * 1024
	ws.outbound_buffer_size = 1 * 1024 * 1024
	var env_url: String = OS.get_environment("MAREE_WS_URL")
	var url: String = DEFAULT_WS_URL if env_url.is_empty() else env_url
	var err: Error = ws.connect_to_url(url)
	status = "connexion…" if err == OK else "hors-ligne · démo prête"
	return err


func is_open() -> bool:
	return ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func poll_socket() -> void:
	if demo:
		return
	ws.poll()
	while ws.get_available_packet_count() > 0:
		handle_frame(ws.get_packet().get_string_from_utf8())
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if status in ["connexion…", "hors-ligne · démo", "hors-ligne · démo prête"]:
				status = "connecté"
		WebSocketPeer.STATE_CLOSED:
			if not pending_launch.is_empty():
				_flush_pending_to_demo()
			elif status != "terminé" and not demo:
				status = "hors-ligne · démo"
	if not pending_launch.is_empty():
		if Time.get_ticks_msec() > int(pending_launch.get("deadline_ms", 0)):
			_flush_pending_to_demo()


func send_cmd(command: Dictionary, quiet: bool = false) -> bool:
	last_cmd = command
	if not is_open():
		if not quiet:
			add_note("[ERR] socket fermée : rien n'a été envoyé")
		return false
	ws.send_text(JSON.stringify(command))
	return true


func add_note(text: String) -> void:
	notes.append(text)
	while notes.size() > 3:
		notes.pop_front()


func reset_run_state() -> void:
	agents.clear()
	closed_exits.clear()
	smoke.clear()
	cells.clear()
	hazards.clear()
	snap.clear()
	ind.clear()
	evacuated = 0
	total_agents = 0
	tick = 0
	llm_live_count = 0
	llm_fallback_count = 0
	dossier = {}
	announcement = ""
	announcement_at = -1000.0
	run_reset_requested.emit()


func scan_local_worlds() -> Dictionary:
	local_worlds = WorldStore.scan_local_worlds()
	return local_worlds


func handle_frame(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var m: Dictionary = parsed
	match WorldStore.str_of(m, "type"):
		"hello":
			_handle_hello(m)
		"world":
			_handle_world(m)
		"snapshot":
			_handle_snapshot(m)
		"decision":
			_handle_decision(m)
		"evacuated":
			_handle_evacuated(m)
		"hazard":
			_handle_hazard(m)
		"message":
			_handle_message(m)
		"crowd":
			_handle_crowd(m)
		"agent_dossier":
			_handle_dossier(m)
		"ack":
			_handle_ack(m)
		"error":
			_handle_error(m)
		"end":
			status = "terminé"
		"injection":
			add_note("injecté : %s" % WorldStore.str_of(m, "kind", "?"))
		"trace":
			_handle_trace(m)
		"playback":
			_handle_playback(m)
		"session_saved":
			_handle_session_saved(m)
		"sessions_list":
			_handle_sessions_list(m)


func level_dict(lid: String) -> Dictionary:
	return WorldStore.level_dict(world, lid)


func elev_of(lid: String) -> float:
	return WorldStore.elev_of(world, lid)


func all_hazards() -> Array:
	return WorldStore.all_hazards(world)


func request_switch_world(wid: String, level: String = "", pol: String = "") -> void:
	if demo:
		demo_launch_requested.emit(wid, level)
		return
	var cmd: Dictionary = {"type": "switch_world", "world": wid}
	if not level.is_empty():
		cmd["level"] = level
	if not pol.is_empty():
		cmd["policy"] = pol
	send_cmd(cmd)


func launch_from_lobby(wid: String, level: String, pol: String) -> void:
	if is_open() and ("switch_world" in caps):
		demo = false
		pending_launch.clear()
		request_switch_world(wid, level, pol)
		return
	if OS.get_environment("MAREE_DEMO") == "1":
		demo_launch_requested.emit(wid, level)
		return
	var st: WebSocketPeer.State = ws.get_ready_state()
	var err: Error = OK
	if st == WebSocketPeer.STATE_CLOSED or st == WebSocketPeer.STATE_CLOSING:
		err = connect_ws()
	if err == OK:
		demo = false
		pending_launch = {
			"world": wid, "level": level, "policy": pol,
			"deadline_ms": Time.get_ticks_msec() + 1800,
		}
		toast_requested.emit("Connexion au serveur live…", 2.0)
	else:
		pending_launch.clear()
		demo_launch_requested.emit(wid, level)


func _flush_pending_to_demo() -> void:
	var pl: Dictionary = pending_launch.duplicate()
	pending_launch.clear()
	demo_launch_requested.emit(str(pl.get("world", world_id)), str(pl.get("level", "")))


func _handle_ack(m: Dictionary) -> void:
	var q: Variant = m.get("queued", {})
	var k_def: String = WorldStore.str_of(m, "kind", "")
	var kind: String = k_def
	if typeof(q) == TYPE_DICTIONARY:
		kind = WorldStore.str_of(q as Dictionary, "kind", k_def)
	if kind in ["restart", "switch_world", "replay_session"]:
		reset_run_state()
	add_note("[OK] %s en file" % (kind if not kind.is_empty() else "?"))


func _handle_error(m: Dictionary) -> void:
	var msg: String = WorldStore.str_of(m, "reason", "")
	if msg.is_empty() and typeof(m.get("error")) == TYPE_DICTIONARY:
		msg = WorldStore.str_of(m["error"] as Dictionary, "message", "erreur")
	add_note("[ERR] %s" % (msg if not msg.is_empty() else "erreur"))


func _handle_hello(m: Dictionary) -> void:
	var new_run: String = WorldStore.str_of(m, "run_id")
	var wi: Variant = m.get("world", {})
	var wid: String = world_id
	var wlevels: Array = []
	if typeof(wi) == TYPE_DICTIONARY:
		wid = WorldStore.str_of(wi as Dictionary, "id", wid)
		if typeof((wi as Dictionary).get("levels")) == TYPE_ARRAY:
			wlevels = (wi as Dictionary)["levels"]
	if (wid != world_id and not world_id.is_empty()) or (new_run != run_id and not run_id.is_empty()):
		reset_run_state()
	protocol_v = 3
	caps = m["capabilities"] if typeof(m.get("capabilities")) == TYPE_ARRAY else []
	live = ("inject" in caps) if m.has("capabilities") else bool(m.get("live", false))
	total_agents = int(m.get("agents", total_agents))
	is_replay = bool(m.get("replay", false))
	paused = bool(m.get("paused", paused)) if m.has("paused") else paused
	if m.has("speed") and m.get("speed") != null:
		sim_speed = clampf(float(m.get("speed", 1.0)), 0.25, 4.0)
	if typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		saved_sessions = m["saved_sessions"]
	run_id = new_run
	world_id = wid
	var lvl: String = WorldStore.str_of(m, "level")
	if lvl.is_empty() and wlevels.size() == 1:
		lvl = str(wlevels[0])
	if not lvl.is_empty():
		sim_level = lvl
	if typeof(m.get("available_worlds")) == TYPE_ARRAY:
		available_worlds = m["available_worlds"]
	if typeof(m.get("policies")) == TYPE_ARRAY:
		policies = m["policies"]
	elif typeof(m.get("available_policies")) == TYPE_ARRAY:
		policies = m["available_policies"]
	if m.get("policy") != null:
		policy = str(m.get("policy"))
	status = "rejeu" if is_replay else ("live" if live else "rejeu")
	hello_received.emit(m)
	_try_pending_launch()


func _try_pending_launch() -> void:
	if pending_launch.is_empty():
		return
	var pw: String = str(pending_launch.get("world", ""))
	var pl: String = str(pending_launch.get("level", ""))
	var pp: String = str(pending_launch.get("policy", ""))
	pending_launch.clear()
	if "switch_world" in caps and not pw.is_empty():
		request_switch_world(pw, pl, pp)


func _handle_world(m: Dictionary) -> void:
	var res: Dictionary = WorldStore.resolve_world_frame(m, world_id)
	if not bool(res.get("ok", false)):
		var note: String = str(res.get("note", ""))
		if not note.is_empty():
			add_note(note)
		return
	if bool(res.get("reset", false)):
		reset_run_state()
	world_id = str(res["wid"])
	world = res["world"]
	world_received.emit(world_id, world)


func _handle_snapshot(m: Dictionary) -> void:
	tick = int(m.get("tick", m.get("t_trait", 0)))
	var lv_map: Dictionary = m["levels"] if typeof(m.get("levels")) == TYPE_DICTIONARY else {}
	var list: Array = WorldStore.parse_snapshot_agents(
		m.get("agents", {}), agents, sim_level, aid_of, lv_map
	)
	total_agents = maxi(total_agents, list.size())
	snap = {"tick": tick, "agents": list, "smoke_active": not smoke.is_empty(), "smoke": smoke}
	var cells_v: Variant = m.get("cells")
	if typeof(cells_v) == TYPE_ARRAY:
		var cmap: Dictionary = {}
		for c in cells_v:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var lv: String = str(c.get("level", sim_level))
			var arr: Array = cmap.get(lv, [])
			arr.append(
				{
					"x": float(c.get("x", 0.0)),
					"y": float(c.get("y", 0.0)),
					"density": clampf(float(c.get("density", 0.0)), 0.0, 1.0),
				}
			)
			cmap[lv] = arr
		cells = cmap
		cells_updated.emit(cells.duplicate())
	snapshot_received.emit(tick, list, snap)


func _handle_decision(m: Dictionary) -> void:
	var res: Dictionary = WorldStore.apply_decision_patch(m, agents, policy, aid_of)
	if res.is_empty():
		return
	llm_live_count += int(res["live_inc"])
	llm_fallback_count += int(res["fb_inc"])
	decision_received.emit(str(res["aid"]), res["entry"] as Dictionary, m)


func _handle_evacuated(m: Dictionary) -> void:
	var aid: String = aid_of(WorldStore.str_of(m, "agent"))
	if aid.is_empty():
		return
	var e: Dictionary = agents.get(aid, {"id": aid})
	if not bool(e.get("evacuated", false)):
		e["evacuated"] = true
		evacuated += 1
	agents[aid] = e
	evacuated_received.emit(aid, e)


func _handle_hazard(m: Dictionary) -> void:
	var res: Dictionary = WorldStore.parse_hazard_frame(
		m, hazards, world, sim_level, world_bounds
	)
	match str(res.get("action", "none")):
		"clear":
			smoke.clear()
			add_note("Dangers effacés")
			hazards_cleared.emit()
		"exit_closed":
			var ex: String = str(res.get("exit", ""))
			if not ex.is_empty():
				closed_exits[ex] = true
				add_note("Sortie %s fermée" % ex)
				exit_closed_received.emit(ex)
		"sync":
			_sync_primary_smoke()
			hazards_updated.emit(hazards)
		"single":
			var entry: Dictionary = res["entry"]
			_sync_primary_smoke()
			var label: String = "Feu détecté" if str(entry["kind"]) == "fire" else "Fumée détectée"
			add_note(label)
			smoke_received.emit(
				entry["pos"] as Vector2, float(entry["radius"]), int(entry["tick"])
			)
			hazards_updated.emit(hazards)


func _sync_primary_smoke() -> void:
	smoke.clear()
	for hid in hazards:
		smoke = (hazards[hid] as Dictionary).duplicate()
		return


func _handle_message(m: Dictionary) -> void:
	var emitter: String = WorldStore.str_of(m, "emitter")
	var content: String = WorldStore.str_of(m, "content")
	if emitter == "autorite" or emitter.is_empty():
		announcement = content
		announcement_at = Time.get_ticks_msec() / 1000.0
		add_note("Annonce : %s" % content)
		announcement_received.emit(content, announcement_at)
		return
	var aid: String = aid_of(emitter)
	var recv: Array = WorldStore.extract_receivers(m, aid_of)
	speech_received.emit(aid, recv, content)


func _handle_crowd(m: Dictionary) -> void:
	for k in ["I1", "I2", "I3", "I4", "I5", "I6", "I7"]:
		if m.get(k) != null:
			ind[k] = float(m[k])
	for ex in (m["closed_exits"] if typeof(m.get("closed_exits")) == TYPE_ARRAY else []):
		closed_exits[str(ex)] = true
	crowd_received.emit(ind, closed_exits)


func _handle_dossier(m: Dictionary) -> void:
	dossier = m
	var res: Dictionary = WorldStore.apply_dossier_patch(m, agents, aid_of)
	if not res.is_empty():
		dossier_received.emit(str(res["aid"]), m, res["entry"] as Dictionary)


func _handle_playback(m: Dictionary) -> void:
	if m.has("paused"):
		paused = bool(m.get("paused", false))
	if m.has("speed") and m.get("speed") != null:
		sim_speed = clampf(float(m.get("speed", 1.0)), 0.25, 4.0)
	playback_received.emit(paused, sim_speed)


func _handle_session_saved(m: Dictionary) -> void:
	if typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		saved_sessions = m["saved_sessions"]
	elif typeof(m.get("session")) == TYPE_DICTIONARY:
		saved_sessions.append(m["session"])
	var meta: Dictionary = m["session"] if typeof(m.get("session")) == TYPE_DICTIONARY else {}
	var sname: String = WorldStore.str_of(meta, "name", WorldStore.str_of(meta, "world_id", "session"))
	toast_requested.emit("Session sauvegardée · %s" % sname, 4.0)
	session_saved.emit(meta, saved_sessions)


func _handle_sessions_list(m: Dictionary) -> void:
	if typeof(m.get("sessions")) == TYPE_ARRAY:
		saved_sessions = m["sessions"]
	elif typeof(m.get("saved_sessions")) == TYPE_ARRAY:
		saved_sessions = m["saved_sessions"]
	sessions_updated.emit(saved_sessions)


func _handle_trace(m: Dictionary) -> void:
	_trace = m.duplicate() if typeof(m) == TYPE_DICTIONARY else {}
	trace_received.emit(_trace)
