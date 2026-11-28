class_name MeshKit
extends RefCounted
## Small procedural-mesh toolkit for the drone models: rounded "blob"
## shells (superellipsoids with taper), twisted propeller blades and a
## batcher that merges parts per material, so a whole drone is a handful
## of draw calls (important on Quest).
##
## Axes: -Z forward, +X right, +Y up. Godot front faces wind clockwise.


## Rounded shell. `size` is the full bounding size; `n` the superellipse
## exponent (2 = ellipsoid, 3-4 = rounded box). taper_* scale the x/y
## cross-section at the front (-Z) / back (+Z) end; lift_front raises the
## nose (fraction of the half height); flat_bottom squashes the lower half.
static func blob(size: Vector3, n := 2.5, taper_front := 1.0, taper_back := 1.0,
		lift_front := 0.0, flat_bottom := 1.0, rings := 12, segs := 20) -> ArrayMesh:
	var s := size * 0.5
	var verts := PackedVector3Array()
	verts.append(_blob_point(Vector3.UP, s, n, taper_front, taper_back, lift_front, flat_bottom))
	for i in range(1, rings):
		var lat := PI * i / rings
		for j in segs:
			var lon := TAU * j / segs
			var d := Vector3(sin(lat) * sin(lon), cos(lat), -sin(lat) * cos(lon))
			verts.append(_blob_point(d, s, n, taper_front, taper_back, lift_front, flat_bottom))
	verts.append(_blob_point(Vector3.DOWN, s, n, taper_front, taper_back, lift_front, flat_bottom))
	var bottom := verts.size() - 1
	var idx := PackedInt32Array()
	for j in segs:
		var j1 := (j + 1) % segs
		idx.append_array([0, 1 + j, 1 + j1])
	for i in rings - 2:
		var up := 1 + i * segs
		var lo := up + segs
		for j in segs:
			var j1 := (j + 1) % segs
			idx.append_array([up + j, lo + j1, up + j1])
			idx.append_array([up + j, lo + j, lo + j1])
	var last := 1 + (rings - 2) * segs
	for j in segs:
		var j1 := (j + 1) % segs
		idx.append_array([bottom, last + j1, last + j])
	return _indexed(verts, idx)


static func _blob_point(d: Vector3, s: Vector3, n: float, tf: float, tb: float, lift: float, flat: float) -> Vector3:
	var f := pow(absf(d.x / s.x), n) + pow(absf(d.y / s.y), n) + pow(absf(d.z / s.z), n)
	var p := d / pow(f, 1.0 / n)
	var along := -p.z / s.z  # +1 nose, -1 tail
	var k := lerpf(1.0, tf, along) if along > 0.0 else lerpf(1.0, tb, -along)
	p.x *= k
	p.y *= k
	if p.y < 0.0:
		p.y *= flat
	p.y += lift * maxf(along, 0.0) * s.y
	return p


## One propeller blade lying in the XZ plane along +X, from the hub radius
## to `radius`. Twisted (pitch high at the root) and tapered with a
## rounded tip. `ccw` mirrors it for counter-rotating props.
static func blade(radius: float, chord: float, hub: float, ccw := false, steps := 9) -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var mirror := -1.0 if ccw else 1.0
	for i in steps + 1:
		var t := float(i) / steps
		var r := lerpf(hub, radius, t)
		# Chord: narrow root, widest at ~40 %, rounded tip.
		var c := chord * clampf(0.55 + 1.3 * t - 1.45 * t * t, 0.18, 1.0)
		if t > 0.92:
			c *= lerpf(1.0, 0.45, (t - 0.92) / 0.08)
		var pitch := deg_to_rad(lerpf(28.0, 9.0, t))
		var sweep := chord * 0.25 * t * t
		var lead := Vector3(r, sin(pitch) * c * 0.4, -cos(pitch) * c * 0.4 * mirror + sweep * mirror)
		var trail := Vector3(r, -sin(pitch) * c * 0.6, cos(pitch) * c * 0.6 * mirror + sweep * mirror)
		verts.append(lead)
		verts.append(trail)
		if i > 0:
			var a := (i - 1) * 2
			if ccw:
				idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
			else:
				idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	return _indexed(verts, idx)


static func _indexed(verts: PackedVector3Array, idx: PackedInt32Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for v in verts:
		st.add_vertex(v)
	for i in idx:
		st.add_index(i)
	st.generate_normals()
	return st.commit()


static func cylinder(r_top: float, r_bottom: float, height: float, segs := 16) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = height
	c.radial_segments = segs
	c.rings = 1
	return c


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func sphere(radius: float, segs := 12) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segs
	s.rings = maxi(segs / 2, 4)
	return s


## Transform placing a part at `pos`, rotated by Euler angles in degrees (YXZ).
static func at(pos: Vector3, rot_deg := Vector3.ZERO) -> Transform3D:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	return Transform3D(b, pos)


## Transform for a long part whose local +Z runs from `a` to `b`.
static func between(a: Vector3, b: Vector3) -> Transform3D:
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	return Transform3D(Basis.looking_at(-dir, up), (a + b) * 0.5)


## Merges parts per material key into one MeshInstance3D each.
class Batch:
	var _tools := {}
	var _mats := {}

	func material(key: String, mat: Material) -> void:
		_mats[key] = mat

	func add(key: String, mesh: Mesh, xf := Transform3D.IDENTITY) -> void:
		if not _tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_tools[key] = st
		var tool: SurfaceTool = _tools[key]
		for s in mesh.get_surface_count():
			tool.append_from(mesh, s, xf)

	## Adds one MeshInstance3D per material to `parent`.
	func build(parent: Node3D) -> void:
		for key: String in _tools:
			var st: SurfaceTool = _tools[key]
			var mi := MeshInstance3D.new()
			mi.name = key.capitalize().replace(" ", "")
			mi.mesh = st.commit()
			mi.material_override = _mats.get(key)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
