class_name MareeProtocolWorldStore
extends RefCounted
## Découverte des mondes locaux, normalisation de la trame v3 `world`
## (`portals`, `vertical`, `level.name`) et extraction des dossiers agents.

const WORLD_DIR: String = "res://assets/world/"


static func str_of(d: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = d.get(key, null)
	return fallback if v == null else str(v)


static func scan_local_worlds() -> Dictionary:
	var out: Dictionary = {}
	var dir: DirAccess = DirAccess.open(WORLD_DIR)
	if dir == null:
		return out
	var files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".json"):
			files.append(f)
	files.sort()
	for f in files:
		var wid: String = f.get_basename()
		if wid == "hall_3":
			continue
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(WORLD_DIR + f))
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		out[wid] = _summarize_local_world(wid, raw as Dictionary)
	return out


static func normalize_world(raw: Dictionary) -> Dictionary:
	var out: Dictionary = raw.duplicate(true)
	if not out.has("vertical") or typeof(out["vertical"]) != TYPE_ARRAY:
		out["vertical"] = []
	var lv_list: Array = out.get("levels", [])
	for lv in lv_list:
		if typeof(lv) != TYPE_DICTIONARY:
			continue
		var ld: Dictionary = lv
		if not ld.has("name") or str(ld["name"]).is_empty():
			ld["name"] = str_of(ld, "id", "L0")
		if not ld.has("portals") or typeof(ld["portals"]) != TYPE_ARRAY:
			ld["portals"] = []
	return out


static func load_local_world_json(wid: String) -> Dictionary:
	var path: String = WORLD_DIR + "%s.json" % wid
	if not FileAccess.file_exists(path):
		return {}
	var local: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(local) != TYPE_DICTIONARY:
		return {}
	return normalize_world(local as Dictionary)


static func level_dict(world: Dictionary, lid: String) -> Dictionary:
	for lv in world.get("levels", []):
		if typeof(lv) == TYPE_DICTIONARY and str_of(lv as Dictionary, "id") == lid:
			return lv as Dictionary
	return {}


static func elev_of(world: Dictionary, lid: String) -> float:
	return float(level_dict(world, lid).get("elevation", 0.0))


static func all_hazards(world: Dictionary) -> Array:
	var out: Array = []
	var top: Variant = world.get("hazards", [])
	if typeof(top) == TYPE_ARRAY:
		for h in top:
			if typeof(h) == TYPE_DICTIONARY:
				out.append(h)
	for lv in world.get("levels", []):
		if typeof(lv) != TYPE_DICTIONARY:
			continue
		var ld: Dictionary = lv
		if typeof(ld.get("hazards")) != TYPE_ARRAY:
			continue
		for h in ld["hazards"]:
			if typeof(h) == TYPE_DICTIONARY:
				var hd: Dictionary = (h as Dictionary).duplicate()
				if not hd.has("level"):
					hd["level"] = str_of(ld, "id")
				out.append(hd)
	return out


static func default_hazard_origin(world: Dictionary, sim_level: String, bounds: Rect2) -> Array:
	for h in all_hazards(world):
		var hd: Dictionary = h
		if str_of(hd, "level", sim_level) == sim_level and typeof(hd.get("position")) == TYPE_ARRAY:
			return hd["position"]
	var c: Vector2 = bounds.get_center()
	return [c.x, c.y]


static func apply_dossier_patch(
	m: Dictionary, agents: Dictionary, aid_of_fn: Callable
) -> Dictionary:
	var labels: Dictionary = m["labels"] if typeof(m.get("labels")) == TYPE_DICTIONARY else {}
	var measured: Dictionary = (
		labels["measured"] if typeof(labels.get("measured")) == TYPE_DICTIONARY else {}
	)
	var derived: Dictionary = (
		labels["derived"] if typeof(labels.get("derived")) == TYPE_DICTIONARY else {}
	)
	var generated: Dictionary = (
		labels["generated"] if typeof(labels.get("generated")) == TYPE_DICTIONARY else {}
	)
	var raw_aid: String = str_of(measured, "agent", str_of(m, "agent"))
	var aid: String = str(aid_of_fn.call(raw_aid))
	if aid.is_empty():
		return {}
	var e: Dictionary = agents.get(aid, {"id": aid})
	if measured.get("archetype") != null:
		e["profile"] = str(measured["archetype"])
	if typeof(derived.get("beliefs")) == TYPE_DICTIONARY:
		var best: String = ""
		var best_c: float = -1.0
		var bl: Dictionary = derived["beliefs"]
		for k in bl:
			if typeof(bl[k]) == TYPE_DICTIONARY:
				var c: float = float((bl[k] as Dictionary).get("confidence", 0.0))
				if c > best_c:
					best_c = c
					best = str(k)
		if not best.is_empty():
			e["belief"] = best
			e["confidence"] = best_c
	if derived.get("last_action") != null:
		e["intention"] = str(derived["last_action"])
	if derived.get("last_target") != null:
		e["intention_target"] = str(derived["last_target"])
	if generated.get("explanation") != null:
		e["explanation"] = str(generated["explanation"])
	agents[aid] = e
	return {"aid": aid, "entry": e}


static func parse_snapshot_agents(
	raw: Variant,
	agents: Dictionary,
	sim_level: String,
	aid_of_fn: Callable,
	levels_map: Dictionary = {},
) -> Array:
	var list: Array = []
	if typeof(raw) == TYPE_DICTIONARY:
		var d: Dictionary = raw
		var keys: Array = d.keys()
		keys.sort_custom(_cmp_agent_key)
		for k in keys:
			var ks: String = str(k)
			var aid: String = str(aid_of_fn.call(ks))
			var e: Dictionary = agents.get(aid, {"id": aid})
			e["pos"] = d[k]
			var lv_raw: Variant = levels_map.get(ks, levels_map.get(aid, null))
			e["level"] = str(lv_raw) if lv_raw != null and not str(lv_raw).is_empty() else sim_level
			agents[aid] = e
			list.append(e)
	elif typeof(raw) == TYPE_ARRAY:
		for a in raw:
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var ad: Dictionary = a
			var raw_id: String = str_of(ad, "id")
			var aid2: String = str(aid_of_fn.call(raw_id))
			var e2: Dictionary = agents.get(aid2, {"id": aid2})
			for k2 in ad:
				e2[k2] = ad[k2]
			e2["id"] = aid2
			var lv2: Variant = levels_map.get(raw_id, levels_map.get(aid2, null))
			if lv2 != null and not str(lv2).is_empty():
				e2["level"] = str(lv2)
			elif not e2.has("level"):
				e2["level"] = sim_level
			agents[aid2] = e2
			list.append(e2)
	return list


static func extract_receivers(m: Dictionary, aid_of_fn: Callable) -> Array:
	var recv: Array = []
	for key in ["to", "receivers", "audience", "heard_by", "listeners"]:
		var v: Variant = m.get(key, null)
		if typeof(v) == TYPE_ARRAY:
			for x in v:
				recv.append(str(aid_of_fn.call(str(x))))
		elif v != null:
			recv.append(str(aid_of_fn.call(str(v))))
	return recv


static func apply_decision_patch(
	m: Dictionary, agents: Dictionary, policy: String, aid_of_fn: Callable
) -> Dictionary:
	var aid: String = str(aid_of_fn.call(str_of(m, "agent")))
	if aid.is_empty():
		return {}
	var e: Dictionary = agents.get(aid, {"id": aid})
	var action: String = str_of(m, "action")
	var target: String = str_of(m, "target")
	e["profile"] = str_of(m, "archetype", str_of(e, "profile", "visiteur"))
	e["intention"] = action
	e["intention_target"] = target
	if action in ["go_exit", "guide"] and not target.is_empty():
		e["belief"] = target
	var arm: String = str_of(m, "arm", "rules")
	var is_fb: bool = bool(m.get("fallback", false))
	var live_inc: int = 1 if (not is_fb and arm != "rules" and not arm.is_empty()) else 0
	var fb_inc: int = 1 if (is_fb and (policy in ["llm", "hybrid"] or arm != "rules")) else 0
	e["last_decision"] = {
		"tick": int(m.get("t_trait", m.get("tick", 0))), "arm": arm,
		"reason": str_of(m, "reason"), "action": action, "target": target, "fallback": is_fb,
	}
	agents[aid] = e
	return {"aid": aid, "entry": e, "live_inc": live_inc, "fb_inc": fb_inc}


static func resolve_world_frame(m: Dictionary, current_wid: String) -> Dictionary:
	var levels: Variant = m.get("levels", [])
	if typeof(levels) != TYPE_ARRAY:
		return {"ok": false}
	var has_geo: bool = false
	for lv in levels:
		if typeof(lv) == TYPE_DICTIONARY and (lv as Dictionary).has("outline"):
			has_geo = true
	var wid: String = str_of(m, "world_id", str_of(m, "id", current_wid))
	if not has_geo:
		var local: Dictionary = load_local_world_json(wid)
		if not local.is_empty():
			return {"ok": true, "wid": wid, "world": local, "reset": false}
		return {"ok": false, "note": "monde %s sans géométrie : rien à construire" % wid}
	return {
		"ok": true, "wid": wid, "world": normalize_world(m),
		"reset": (wid != current_wid and not current_wid.is_empty()),
	}


static func parse_hazard_frame(
	m: Dictionary, hazards: Dictionary, world: Dictionary, sim_level: String, bounds: Rect2
) -> Dictionary:
	var src: String = str_of(m, "source")
	var k_raw: String = str_of(m, "kind")
	if src == "clear_hazards" or k_raw == "clear_hazards":
		hazards.clear()
		return {"action": "clear"}
	if src == "exit_closed":
		return {"action": "exit_closed", "exit": str_of(m, "exit")}
	var list_v: Variant = m.get("hazards", null)
	if typeof(list_v) == TYPE_ARRAY:
		var arr: Array = list_v
		if arr.is_empty():
			hazards.clear()
			return {"action": "clear"}
		hazards.clear()
		for i in range(arr.size()):
			if typeof(arr[i]) != TYPE_DICTIONARY:
				continue
			var item: Dictionary = arr[i]
			var entry: Dictionary = _norm_hazard(item, i, world, sim_level, bounds)
			hazards[str(entry["id"])] = entry
		return {"action": "sync"}
	if src in ["smoke", "fire", "hazard"] or k_raw in ["smoke", "fire"]:
		if not bool(m.get("visible", true)):
			return {"action": "none"}
		var entry2: Dictionary = _norm_hazard(m, hazards.size(), world, sim_level, bounds)
		hazards[str(entry2["id"])] = entry2
		return {"action": "single", "entry": entry2}
	return {"action": "none"}


static func _norm_hazard(
	m: Dictionary, idx: int, world: Dictionary, sim_level: String, bounds: Rect2
) -> Dictionary:
	var origin: Variant = m.get("origin", m.get("position", null))
	if typeof(origin) != TYPE_ARRAY or (origin as Array).size() < 2:
		origin = default_hazard_origin(world, sim_level, bounds)
	var pos: Vector2 = Vector2(float(origin[0]), float(origin[1]))
	var raw_kind: String = str_of(m, "kind", str_of(m, "source", "smoke"))
	var kind: String = "fire" if raw_kind == "fire" else "smoke"
	var hid: String = str_of(m, "id", "%s_%d" % [kind, idx])
	var rad: float = clampf(float(m.get("radius", 8.0)), 2.0, 35.0)
	var inten: float = clampf(float(m.get("intensity", 1.0)), 0.2, 3.0)
	var tk: int = int(m.get("t_trait", m.get("tick", 0)))
	return {
		"id": hid, "kind": kind, "pos": pos, "origin": [pos.x, pos.y],
		"position": [pos.x, pos.y], "radius": rad, "intensity": inten,
		"tick": tk, "level": str_of(m, "level", sim_level),
	}


static func _cmp_agent_key(a: Variant, b: Variant) -> bool:
	var sa: String = str(a)
	var sb: String = str(b)
	if sa.is_valid_int() and sb.is_valid_int():
		return int(sa) < int(sb)
	return sa < sb


static func _summarize_local_world(wid: String, data: Dictionary) -> Dictionary:
	var levels: Array[String] = []
	var exits: Array[String] = []
	var space_count: int = 0
	var dims: String = "—"
	for lv in data.get("levels", []):
		if typeof(lv) != TYPE_DICTIONARY:
			continue
		var ld: Dictionary = lv
		levels.append(str_of(ld, "id", "L0"))
		space_count += (ld.get("spaces", []) as Array).size()
		for ex in ld.get("exits", []):
			if typeof(ex) == TYPE_DICTIONARY:
				var eid: String = str_of(ex as Dictionary, "id")
				if not eid.is_empty() and not (eid in exits):
					exits.append(eid)
		if dims == "—" and typeof(ld.get("outline")) == TYPE_ARRAY:
			var bb: Rect2 = _outline_bbox(ld["outline"] as Array)
			dims = "%d×%d m" % [int(round(bb.size.x)), int(round(bb.size.y))]
	return {
		"id": wid, "levels": levels, "spaces": space_count,
		"exits": exits, "dims": dims, "data": data,
	}


static func _outline_bbox(arr: Array) -> Rect2:
	if arr.is_empty():
		return Rect2()
	var p0: Array = arr[0]
	var lo: Vector2 = Vector2(float(p0[0]), float(p0[1]))
	var hi: Vector2 = lo
	for pt in arr:
		if typeof(pt) == TYPE_ARRAY and (pt as Array).size() >= 2:
			var v: Vector2 = Vector2(float(pt[0]), float(pt[1]))
			lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
			hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	return Rect2(lo, hi - lo)
