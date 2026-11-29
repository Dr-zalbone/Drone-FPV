class_name MapBoundary
extends Node3D
## Edge of the playable area: a rounded rectangle (superellipse) just outside
## the map's footprint, with a fog bank along it that hides where the scan
## ends, and an altitude ceiling. main.gd warns the pilot when the drone is
## outside it.

## Superellipse exponent: 2 = ellipse, higher = closer to a rectangle.
const EXPONENT := 4.0
## Back inside only once the drone is this far in (ratio), so the warning
## does not flicker on the line.
const RETURN_RATIO := 0.97
const SEGMENTS := 128

## Map centre (x, z) and half extents of the boundary.
var center := Vector2.ZERO
var half := Vector2.ONE
## Highest allowed altitude (world y).
var ceiling := 500.0
var _mat: ShaderMaterial


## Boundary for a map's visual bounds; ground_y is where the fog bank starts.
static func build(bounds: AABB, ground_y: float) -> MapBoundary:
	var b := MapBoundary.new()
	b.name = "MapBoundary"
	b.center = Vector2(bounds.get_center().x, bounds.get_center().z)
	var margin := maxf(15.0, 0.06 * maxf(bounds.size.x, bounds.size.z))
	b.half = Vector2(bounds.size.x, bounds.size.z) * 0.5 + Vector2.ONE * margin
	b.ceiling = bounds.end.y + maxf(150.0, bounds.size.y)
	var height := maxf(bounds.end.y - ground_y, 40.0) * 1.1 + 10.0
	b._make_curtain(ground_y - 10.0, height)
	return b


## Superellipse radius of an offset from the centre: <1 inside, 1 on the edge.
static func superellipse_r(dx: float, dz: float, a: float, b: float) -> float:
	return pow(pow(absf(dx / a), EXPONENT) + pow(absf(dz / b), EXPONENT), 1.0 / EXPONENT)


## Out-of-bounds state with hysteresis.
static func next_out_state(ratio: float, above_ceiling: bool, was_out: bool) -> bool:
	if above_ceiling or ratio > 1.0:
		return true
	return was_out and ratio > RETURN_RATIO


func edge_ratio(p: Vector3) -> float:
	return superellipse_r(p.x - center.x, p.z - center.y, half.x, half.y)


## Roughly how many metres outside the boundary (or above the ceiling) p is; 0 inside.
func outside_by(p: Vector3) -> float:
	var r := edge_ratio(p)
	var side := 0.0
	if r > 1.0:
		var nx := absf(p.x - center.x) / half.x
		var nz := absf(p.z - center.y) / half.y
		side = (r - 1.0) * (half.x if nx >= nz else half.y)
	return maxf(side, p.y - ceiling)


func set_fog_color(c: Color) -> void:
	if _mat:
		_mat.set_shader_parameter(&"fog_color", c)


func _make_curtain(bottom: float, height: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring: Array[Vector2] = []
	for i in SEGMENTS + 1:
		var t := TAU * i / SEGMENTS
		var c := cos(t)
		var s := sin(t)
		# Superellipse point: sign(c)|c|^(2/n) a, sign(s)|s|^(2/n) b.
		var e := 2.0 / EXPONENT
		ring.append(center + Vector2(signf(c) * pow(absf(c), e) * half.x, signf(s) * pow(absf(s), e) * half.y))
	for i in SEGMENTS:
		var p0 := ring[i]
		var p1 := ring[i + 1]
		var u0 := float(i) / SEGMENTS
		var u1 := float(i + 1) / SEGMENTS
		var a := Vector3(p0.x, bottom, p0.y)
		var b := Vector3(p1.x, bottom, p1.y)
		var c := Vector3(p1.x, bottom + height, p1.y)
		var d := Vector3(p0.x, bottom + height, p0.y)
		for v: Array in [[a, Vector2(u0, 0)], [b, Vector2(u1, 0)], [c, Vector2(u1, 1)],
				[a, Vector2(u0, 0)], [c, Vector2(u1, 1)], [d, Vector2(u0, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.name = "EdgeFog"
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/edge_fog.gdshader")
	mi.material_override = _mat
	add_child(mi)
