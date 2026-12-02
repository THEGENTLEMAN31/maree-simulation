extends RefCounted
## Utilitaires géométriques partagés par l'architecture, les décors et l'extérieur.


static func s_get(d: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = d.get(key)
	return fallback if v == null else str(v)


static func pv2(arr: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if typeof(arr) != TYPE_ARRAY:
		return out
	for p in arr as Array:
		if typeof(p) == TYPE_ARRAY and (p as Array).size() >= 2:
			var pt: Array = p
			out.append(Vector2(float(pt[0]), float(pt[1])))
	return out


static func bbox(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


static func poly_area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(p.size()):
		var q := p[(i + 1) % p.size()]
		s += p[i].x * q.y - q.x * p[i].y
	return s * 0.5


static func dist_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


static func dist_poly_edges(p: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in range(poly.size()):
		best = minf(best, dist_seg(p, poly[i], poly[(i + 1) % poly.size()]))
	return best


static func floor_pieces(poly: PackedVector2Array, holes: Array) -> Array:
	var pieces: Array = [poly]
	for hole in holes:
		var hole_p: PackedVector2Array = hole
		var next: Array = []
		for p in pieces:
			var pp: PackedVector2Array = p
			var res: Array = Geometry2D.clip_polygons(pp, hole_p)
			var has_inner := false
			for r in res:
				if Geometry2D.is_polygon_clockwise(r as PackedVector2Array):
					has_inner = true
			if not has_inner:
				next.append_array(res)
				continue
			var hb := bbox(hole_p)
			var big := 10000.0
			var strips: Array[Rect2] = [
				Rect2(-big, -big, big + hb.position.x, 2.0 * big),
				Rect2(hb.end.x, -big, big, 2.0 * big),
				Rect2(hb.position.x, -big, hb.size.x, big + hb.position.y),
				Rect2(hb.position.x, hb.end.y, hb.size.x, big),
			]
			for s in strips:
				var sr := PackedVector2Array([
					s.position, Vector2(s.end.x, s.position.y), s.end, Vector2(s.position.x, s.end.y)
				])
				for piece in Geometry2D.intersect_polygons(pp, sr):
					next.append_array(Geometry2D.clip_polygons(piece, hole_p))
		pieces = next
	var out: Array = []
	for p in pieces:
		var pp: PackedVector2Array = p
		if pp.size() >= 3 and not Geometry2D.is_polygon_clockwise(pp):
			out.append(pp)
		elif pp.size() >= 3:
			var rev := PackedVector2Array(pp)
			rev.reverse()
			out.append(rev)
	return out


static func add_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	n: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2
) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var tb := b
		b = c
		c = tb
		var tu := ub
		ub = uc
		uc = tu
	st.set_normal(n)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(uc)
	st.add_vertex(c)


static func flat_mesh(poly: PackedVector2Array, y: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tri.size(), 3):
		var p0 := poly[tri[i]]
		var p1 := poly[tri[i + 1]]
		var p2 := poly[tri[i + 2]]
		add_tri(
			st,
			Vector3(p0.x, y, p0.y),
			Vector3(p1.x, y, p1.y),
			Vector3(p2.x, y, p2.y),
			Vector3.UP,
			p0 / 3.5,
			p1 / 3.5,
			p2 / 3.5
		)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


static func prism(
	poly: PackedVector2Array,
	h: float,
	mat: Material,
	y0: float,
	shadow: bool
) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y1 := y0 + h
	var tri := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tri.size(), 3):
		var p0 := poly[tri[i]]
		var p1 := poly[tri[i + 1]]
		var p2 := poly[tri[i + 2]]
		add_tri(
			st,
			Vector3(p0.x, y1, p0.y),
			Vector3(p1.x, y1, p1.y),
			Vector3(p2.x, y1, p2.y),
			Vector3.UP,
			p0 / 3.5,
			p1 / 3.5,
			p2 / 3.5
		)
	var cw := Geometry2D.is_polygon_clockwise(poly)
	for i in range(poly.size()):
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var e := b - a
		if e.length() < 0.001:
			continue
		var nrm2 := Vector2(-e.y, e.x).normalized() if cw else Vector2(e.y, -e.x).normalized()
		var n := Vector3(nrm2.x, 0.0, nrm2.y)
		var seg_l := e.length()
		var a0 := Vector3(a.x, y0, a.y)
		var a1 := Vector3(a.x, y1, a.y)
		var b0 := Vector3(b.x, y0, b.y)
		var b1 := Vector3(b.x, y1, b.y)
		add_tri(
			st, a0, a1, b1, n,
			Vector2(0, y0) / 3.0, Vector2(0, y1) / 3.0, Vector2(seg_l, y1) / 3.0
		)
		add_tri(
			st, a0, b1, b0, n,
			Vector2(0, y0) / 3.0, Vector2(seg_l, y1) / 3.0, Vector2(seg_l, y0) / 3.0
		)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if shadow
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	return mi


static func box_between(
	a: Vector2,
	b: Vector2,
	h: float,
	t: float,
	mat: Material,
	y0: float
) -> MeshInstance3D:
	var seg_l := a.distance_to(b)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(maxf(seg_l, 0.01), h, t)
	mi.mesh = bm
	mi.material_override = mat
	var mid := (a + b) * 0.5
	mi.position = Vector3(mid.x, y0 + h * 0.5, mid.y)
	mi.rotation.y = atan2(-(b.y - a.y), b.x - a.x)
	return mi


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func find_nodes(n: Node, type_name: String, out: Array) -> void:
	if n.is_class(type_name):
		out.append(n)
	for c in n.get_children():
		find_nodes(c, type_name, out)
