extends RefCounted
## Mode démonstration hors-ligne (MAREE_DEMO=1) : 60 agents sur le lieu actif.

const ArchGeom := preload("res://scripts/v3/arch_geometry.gd")
const ProtoScript := preload("res://scripts/v3/protocol_client.gd")
const ActorMgr := preload("res://scripts/v3/actor_manager.gd")
const VfxScript := preload("res://scripts/v3/vfx_overlay.gd")

var demo_agents: Array = []
var demo_t: float = 0.0


func clear() -> void:
	demo_agents.clear()
	demo_t = 0.0


func start_demo(
	proto: ProtoScript,
	actors_mgr: ActorMgr,
	vfx: VfxScript,
	exit_nodes: Dictionary,
	exit_center: Dictionary,
	build_world_fn: Callable,
	wid: String = "",
	lvl: String = ""
) -> void:
	var target_w := wid
	if target_w.is_empty():
		target_w = OS.get_environment("MAREE_WORLD")
	if target_w.is_empty():
		target_w = "mall_aubel"
	var wdata: Dictionary = proto.local_worlds.get(target_w, {})
	if wdata.is_empty() and not proto.local_worlds.is_empty():
		target_w = str(proto.local_worlds.keys()[0])
		wdata = proto.local_worlds[target_w]
	if wdata.is_empty():
		return
	proto.demo = true
	proto.live = false
	proto.world_id = target_w
	proto.sim_level = lvl if not lvl.is_empty() else "L0"
	proto.status = "démo hors-ligne · %s" % target_w
	proto.reset_run_state()
	actors_mgr.clear_all()
	vfx.clear_all()
	clear()
	# wdata est le résumé du magasin local (levels = liste d'IDs, sans géométrie).
	# build_world a besoin du monde complet (wdata["data"]) pour construire les
	# niveaux, murs, sols et issues. Sinon le démo rend une scène vide.
	var world_full: Dictionary = wdata
	if wdata.has("data"):
		world_full = wdata["data"] as Dictionary
	proto.world = world_full
	build_world_fn.call(world_full)
	var lv := proto.level_dict(proto.sim_level)
	var spaces: Array = lv.get("spaces", [])
	if spaces.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var arche: Array[String] = ["visiteur", "habitue", "famille", "agent_de_securite"]
	var n := 0
	var guard := 0
	while n < 60 and guard < 1800:
		guard += 1
		var sp: Dictionary = spaces[rng.randi() % spaces.size()]
		var poly := ArchGeom.pv2(sp.get("polygon", []))
		if poly.size() < 3:
			continue
		var bb := ArchGeom.bbox(poly)
		var p := Vector2(
			rng.randf_range(bb.position.x, bb.end.x),
			rng.randf_range(bb.position.y, bb.end.y)
		)
		if not Geometry2D.is_point_in_polygon(p, poly) or not _walkable(lv, p, 0.6):
			continue
		var ok := true
		for o in demo_agents:
			if ((o as Dictionary)["pos"] as Vector2).distance_to(p) < 0.9:
				ok = false
				break
		if not ok:
			continue
		var aid := "A%02d" % (n + 1)
		var eid := _nearest_exit(p, proto.sim_level, exit_nodes, exit_center)
		demo_agents.append({"id": aid, "pos": p, "exit": eid, "speed": rng.randf_range(0.9, 1.5)})
		proto.agents[aid] = {
			"id": aid, "profile": arche[n % 4], "belief": eid, "confidence": 0.6,
			"intention": "go_exit", "intention_target": eid, "level": proto.sim_level,
		}
		n += 1
	proto.total_agents = n
	if OS.get_environment("MAREE_SMOKE") != "0":
		var origin := _default_hazard_origin(proto)
		proto.smoke = {"origin": [origin.x, origin.y], "radius": 7.0, "tick": 1}
		vfx.set_smoke(origin, 7.0, proto.elev_of(proto.sim_level))
	proto.tick = 1
	demo_t = 0.0
	step(0.0, proto, actors_mgr, exit_center, "")


func step(
	delta: float,
	proto: ProtoScript,
	actors_mgr: ActorMgr,
	exit_center: Dictionary,
	selected: String
) -> void:
	if proto.paused and delta > 0.0:
		return
	var dt := delta * proto.sim_speed
	demo_t += dt
	var moving := demo_t > 2.0
	var list: Array = []
	var lv := proto.level_dict(proto.sim_level)
	for d in demo_agents:
		var dd: Dictionary = d
		var aid := str(dd["id"])
		var e: Dictionary = proto.agents[aid]
		if bool(e.get("evacuated", false)):
			continue
		var p: Vector2 = dd["pos"]
		if moving:
			var c: Vector3 = exit_center.get(dd["exit"], Vector3(p.x, 0.0, p.y))
			var to := Vector2(c.x, c.z) - p
			if to.length() < 1.0:
				e["evacuated"] = true
				proto.evacuated += 1
				var a0: Node3D = actors_mgr.actors.get(aid)
				if a0 != null:
					actors_mgr.mark_actor_evacuated(a0, e)
				continue
			var move := to.normalized() * float(dd["speed"]) * dt
			var np := p + move
			p = np if _walkable(lv, np, 0.35) else (p + Vector2(-move.y, move.x))
			dd["pos"] = p
		e["pos"] = [p.x, p.y]
		list.append(e)
		actors_mgr.apply_position(aid, e, proto.sim_level, selected, proto.smoke)
	if dt > 0.0 and fmod(demo_t, 0.5) < dt:
		proto.tick += 1
	proto.snap = {
		"tick": proto.tick, "agents": list,
		"smoke_active": not proto.smoke.is_empty(), "smoke": proto.smoke,
	}


func _nearest_exit(
	p: Vector2,
	sim_level: String,
	exit_nodes: Dictionary,
	exit_center: Dictionary
) -> String:
	var best := ""
	var bd := INF
	for eid in exit_center:
		var c: Vector3 = exit_center[eid]
		if str((exit_nodes.get(eid, {}) as Dictionary).get("level", sim_level)) != sim_level:
			continue
		var dist := p.distance_to(Vector2(c.x, c.z))
		if dist < bd:
			bd = dist
			best = str(eid)
	return best


func _walkable(lv: Dictionary, p: Vector2, margin: float) -> bool:
	for ob in lv.get("obstacles", []):
		var poly := ArchGeom.pv2((ob as Dictionary).get("polygon", []))
		if Geometry2D.is_point_in_polygon(p, poly) or ArchGeom.dist_poly_edges(p, poly) < margin:
			return false
	for h in lv.get("holes", []):
		var hp := ArchGeom.pv2(h)
		if Geometry2D.is_point_in_polygon(p, hp) or ArchGeom.dist_poly_edges(p, hp) < margin:
			return false
	var outline := ArchGeom.pv2(lv.get("outline", []))
	var inside := Geometry2D.is_point_in_polygon(p, outline)
	return inside and ArchGeom.dist_poly_edges(p, outline) > margin * 0.5


func _default_hazard_origin(proto: ProtoScript) -> Vector2:
	for h in proto.all_hazards():
		var hd: Dictionary = h
		var pos: Variant = hd.get("position")
		if typeof(pos) == TYPE_ARRAY and (pos as Array).size() >= 2:
			var pa: Array = pos
			return Vector2(float(pa[0]), float(pa[1]))
	return proto.world_bounds.get_center()
