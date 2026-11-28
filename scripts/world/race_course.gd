class_name RaceCourse
extends Node3D
## A line of racing gates: visuals, collision, fly-through detection and timing.
## The game calls update_racer() once per physics frame with the drone's
## previous and current global positions.
##
## Gate dictionaries: "pos" (Vector3), "yaw" and "pitch" (radians; the gate
## faces -Z, rotated by yaw around Y then pitch around X), "radius" (inner
## opening, m), "kind" ("ring" or "gate" = square frame of side 2*radius),
## and optionally "pole" (bool) with "ground_y" for a support pole.

signal gate_passed(index: int, count: int, split: float)
signal race_started
signal race_finished(time: float, medal: int, record: bool)
signal wrong_gate(index: int, expected: int)

const WORLD_MASK := 1
const RING_THICK_SMALL := 0.35
const RING_THICK_LARGE := 0.5
const RING_SEGMENTS := 12
const POLE_RADIUS := 0.22
const COLOR_NEXT := Color(0.3, 0.95, 1.0)
const COLOR_UPCOMING := Color(1.0, 0.45, 0.1)
const COLOR_EDGE := Color(0.95, 0.95, 0.95)
const COLOR_PASSED := Color(0.3, 1.0, 0.45, 0.3)
const COLOR_PASSED_EMIT := Color(0.3, 1.0, 0.45)

## Hand-placed Valley Town course: [x, z, desired y, radius, kind, pitch].
## build-time clearance rules in valley_course() may raise y.
const VALLEY_WAYPOINTS := [
	[56.3, 309.1, 50.0, 4.5, "ring", 0.0],     # START, 25 m in front of the lookout pilot
	[15.0, 240.0, 48.0, 4.5, "ring", 0.0],     # hillside descent
	[-40.0, 240.0, 26.0, 4.5, "ring", 0.0],    # valley south of town
	[-70.0, 120.0, 38.0, 5.0, "ring", 0.0],    # weave over town roofs
	[-150.0, 130.0, 36.0, 4.5, "gate", 0.0],   # square frame over town
	[-225.0, 90.0, 48.0, 5.0, "ring", 0.61],   # tall tilted ring (35 deg) on the west edge
	[-120.0, 40.0, 108.0, 8.0, "ring", 0.0],   # big ring above the skyline (towers reach ~94 m)
	[-190.0, -60.0, 34.0, 2.5, "ring", 0.0],   # tight pair, first
	[-178.0, -70.0, 34.0, 2.5, "ring", 0.0],   # tight pair, second (on the line to the north)
	[-20.0, -200.0, 40.0, 4.5, "ring", 0.0],   # north of town
	[153.0, -170.0, 14.0, 5.0, "ring", 0.0],   # low ring over the river
	[250.0, -90.0, 26.0, 4.5, "gate", 0.0],    # east bank, square frame
	[330.0, 80.0, 30.0, 4.5, "ring", 0.0],     # east
	[240.0, 220.0, 30.0, 4.5, "ring", 0.0],    # back across the river
	[130.0, 290.0, 28.0, 4.5, "ring", 0.0],    # back over the forest
	[96.0, 318.0, 52.0, 4.5, "ring", 0.0],     # FINISH near the lookout
]

var course_id := "valley_rings"
var drone_id := ""
var record_path := "user://records.cfg"
var logic: RaceLogic
var gates: Array[Dictionary] = []

var _xforms: Array[Transform3D] = []
var _visuals: Array[Node3D] = []
var _mats: Array[StandardMaterial3D] = []
var _pole_mat: StandardMaterial3D
var _time := 0.0
## Cached personal best (NAN = not read yet), so status_text() avoids disk reads.
var _best := NAN


func build(defs: Array[Dictionary], medals: Array[float]) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	gates.clear()
	_xforms.clear()
	_visuals.clear()
	_mats.clear()
	for d in defs:
		gates.append(d)
	logic = RaceLogic.new(gates.size(), medals)
	_pole_mat = StandardMaterial3D.new()
	_pole_mat.albedo_color = Color(0.5, 0.5, 0.52)
	_pole_mat.roughness = 0.9
	var count := gates.size()
	for i in count:
		_xforms.append(gate_transform(i))
		var g := gates[i]
		var radius := float(g["radius"])
		var thick := RING_THICK_SMALL if radius <= 4.0 else RING_THICK_LARGE
		var node := Node3D.new()
		node.name = "Gate%02d" % (i + 1)
		node.transform = _xforms[i]
		add_child(node)
		var mat := StandardMaterial3D.new()
		mat.emission_enabled = true
		mat.roughness = 0.5
		_mats.append(mat)
		var visual := Node3D.new()
		visual.name = "Visual"
		node.add_child(visual)
		_visuals.append(visual)
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_layer = WORLD_MASK
		node.add_child(body)
		if _is_square(i):
			_add_frame(visual, body, radius, thick, mat)
		else:
			_add_ring(visual, body, radius, thick, mat)
		_add_label(node, _label_text(i, count), radius + thick + 1.2)
		if g.get("pole", false):
			_add_pole(g, i, thick)
	_recolour()


## Gate pose in course space: yaw around Y, then pitch around X.
func gate_transform(i: int) -> Transform3D:
	var g := gates[i]
	var basis := Basis(Vector3.UP, float(g.get("yaw", 0.0))) * Basis(Vector3.RIGHT, float(g.get("pitch", 0.0)))
	return Transform3D(basis, g["pos"])


func next_gate_position() -> Vector3:
	if logic == null or gates.is_empty():
		return Vector3.ZERO
	return gates[logic.next_gate]["pos"]


func status_text() -> String:
	if logic == null:
		return ""
	if is_nan(_best):
		_best = RaceLogic.best_time(course_id, drone_id, record_path)
	var best := _best
	var best_part := "" if is_inf(best) else "   best " + RaceLogic.format_time(best)
	match logic.state:
		RaceLogic.State.READY:
			return "Fly through START" + best_part
		RaceLogic.State.RUNNING:
			return "Gate %d/%d   %s%s" % [logic.next_gate + 1, gates.size(), RaceLogic.format_time(logic.elapsed), best_part]
		_:
			return "Finished %s%s" % [RaceLogic.format_time(logic.elapsed), best_part]


func reset_race() -> void:
	if logic == null:
		return
	logic.restart()
	_recolour()


## Called every physics frame with the racer's previous and current global positions.
func update_racer(prev_pos: Vector3, cur_pos: Vector3, dt: float) -> void:
	if logic == null or gates.is_empty():
		return
	logic.tick(dt)
	var a := to_local(prev_pos)
	var b := to_local(cur_pos)
	# Only the gates that can change the race state: the next gate, and START
	# (for wrong-gate reporting while running).
	var candidates: Array[int] = [0]
	if logic.state == RaceLogic.State.RUNNING:
		candidates = [logic.next_gate, 0]
	for idx in candidates:
		if crossed(_xforms[idx], float(gates[idx]["radius"]), _is_square(idx), a, b):
			_on_gate(idx)
			break


## True if the segment prev -> cur passes forward (local z from + to -) through
## the gate opening: a circle of `radius` for rings, a square of half-size
## `radius` for frames.
static func crossed(gate_xf: Transform3D, radius: float, square: bool, prev: Vector3, cur: Vector3) -> bool:
	var inv := gate_xf.affine_inverse()
	var a := inv * prev
	var b := inv * cur
	if not (a.z > 0.0 and b.z <= 0.0):
		return false
	var t := a.z / (a.z - b.z)
	var p := a.lerp(b, t)
	if square:
		return absf(p.x) <= radius and absf(p.y) <= radius
	return Vector2(p.x, p.y).length() <= radius


## Gate list for Valley Town. Heights are raised where the ground or water
## would otherwise be too close; yaw points each gate at the next one.
static func valley_course() -> Array[Dictionary]:
	var pts: Array[Vector3] = []
	var info: Array[Dictionary] = []
	for w in VALLEY_WAYPOINTS:
		var x: float = w[0]
		var z: float = w[1]
		var radius: float = w[3]
		var ground := TestField.height_at(x, z)
		var y: float = maxf(w[2], maxf(ground + radius + 1.5, TestField.WATER_LEVEL + radius + 1.5))
		pts.append(Vector3(x, y, z))
		info.append({"ground": ground, "radius": radius, "kind": w[4], "pitch": float(w[5])})
	var out: Array[Dictionary] = []
	for i in pts.size():
		# Aim along prev -> next so the drone can arrive from behind the gate.
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, pts.size() - 1)]
		var d := b - a
		var yaw := atan2(-d.x, -d.z)
		var ground: float = info[i]["ground"]
		out.append({
			"pos": pts[i],
			"yaw": yaw,
			"pitch": info[i]["pitch"],
			"radius": info[i]["radius"],
			"kind": info[i]["kind"],
			"pole": pts[i].y - ground < 25.0,
			"ground_y": ground,
		})
	return out


## Estimated medal times from the gate-to-gate path length L: gold L/16, silver L/12, bronze L/9
## for a fast drone (top speed >= 27 m/s). Slower drones get proportionally
## more time (down to 40 % of the pace), so every drone can earn gold.
static func valley_medals(top_speed := 27.0) -> Array[float]:
	var pace := clampf(top_speed / 27.0, 0.4, 1.0)
	var gates_list := valley_course()
	var length := 0.0
	for i in range(1, gates_list.size()):
		var p: Vector3 = gates_list[i]["pos"]
		var q: Vector3 = gates_list[i - 1]["pos"]
		length += p.distance_to(q)
	var out: Array[float] = []
	out.append(snappedf(length / (16.0 * pace), 0.1))
	out.append(snappedf(length / (12.0 * pace), 0.1))
	out.append(snappedf(length / (9.0 * pace), 0.1))
	return out


func _on_gate(idx: int) -> void:
	var ev := logic.on_gate(idx)
	var count := gates.size()
	if ev == RaceLogic.Event.STARTED:
		race_started.emit()
		gate_passed.emit(idx, count, 0.0)
	elif ev == RaceLogic.Event.SPLIT:
		gate_passed.emit(idx, count, logic.elapsed)
	elif ev == RaceLogic.Event.FINISHED:
		var t := logic.elapsed
		var record := RaceLogic.submit_time(course_id, drone_id, t, record_path)
		_best = NAN
		gate_passed.emit(idx, count, t)
		race_finished.emit(t, logic.medal(), record)
	elif ev == RaceLogic.Event.WRONG_GATE:
		wrong_gate.emit(idx, logic.next_gate)
	else:
		return
	_recolour()


func _process(delta: float) -> void:
	if logic == null:
		return
	_time += delta
	for i in _visuals.size():
		var s := 1.0
		if i == logic.next_gate:
			s = 1.0 + 0.08 * sin(_time * 6.0)
		_visuals[i].scale = Vector3.ONE * s


func _recolour() -> void:
	if logic == null:
		return
	var done := logic.state == RaceLogic.State.FINISHED
	for i in _mats.size():
		var mat := _mats[i]
		var edge := i == 0 or i == _mats.size() - 1
		if i == logic.next_gate:
			_style(mat, COLOR_NEXT, COLOR_NEXT, 2.5, false)
		elif done or (logic.state == RaceLogic.State.RUNNING and i < logic.next_gate):
			_style(mat, COLOR_PASSED, COLOR_PASSED_EMIT, 0.25, true)
		elif edge:
			_style(mat, COLOR_EDGE, COLOR_UPCOMING, 0.8, false)
		else:
			_style(mat, COLOR_UPCOMING, COLOR_UPCOMING, 0.8, false)


func _style(mat: StandardMaterial3D, albedo: Color, emit: Color, energy: float, passed: bool) -> void:
	mat.albedo_color = albedo
	mat.emission = emit
	mat.emission_energy_multiplier = energy
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if passed else BaseMaterial3D.TRANSPARENCY_DISABLED


func _is_square(i: int) -> bool:
	return String(gates[i].get("kind", "ring")) == "gate"


func _label_text(i: int, count: int) -> String:
	if i == 0:
		return "START"
	if i == count - 1:
		return "FINISH"
	return str(i + 1)


func _add_ring(visual: Node3D, body: StaticBody3D, radius: float, thick: float, mat: Material) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + thick
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.rotation = Vector3(PI * 0.5, 0.0, 0.0)  # hole axis along Z (flight direction)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(mi)
	# Collision: segments around the tube centre line, in the XY plane.
	var mid := radius + thick * 0.5
	var seg_len := TAU * mid / RING_SEGMENTS * 1.1
	for k in RING_SEGMENTS:
		var a := TAU * k / RING_SEGMENTS
		var box := BoxShape3D.new()
		box.size = Vector3(seg_len, thick, thick)
		var cs := CollisionShape3D.new()
		cs.shape = box
		cs.transform = Transform3D(Basis(Vector3.BACK, a + PI * 0.5), Vector3(cos(a) * mid, sin(a) * mid, 0.0))
		body.add_child(cs)


func _add_frame(visual: Node3D, body: StaticBody3D, radius: float, thick: float, mat: Material) -> void:
	var span := radius + thick * 0.5
	var side := 2.0 * radius + thick
	_add_bar(visual, body, Vector3(thick, side, thick), Vector3(-span, 0.0, 0.0), mat)
	_add_bar(visual, body, Vector3(thick, side, thick), Vector3(span, 0.0, 0.0), mat)
	_add_bar(visual, body, Vector3(side, thick, thick), Vector3(0.0, span, 0.0), mat)
	_add_bar(visual, body, Vector3(side, thick, thick), Vector3(0.0, -span, 0.0), mat)


func _add_bar(visual: Node3D, body: StaticBody3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)


func _add_label(node: Node3D, text: String, height: float) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.02
	label.outline_size = 16
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = Vector3(0.0, height, 0.0)
	node.add_child(label)


func _add_pole(g: Dictionary, index: int, thick: float) -> void:
	var pos: Vector3 = g["pos"]
	var ground_y := float(g.get("ground_y", 0.0))
	var top := pos.y - float(g["radius"]) - thick - 0.3
	var h := top - ground_y
	if h < 0.5:
		return
	var cyl := CylinderMesh.new()
	cyl.top_radius = POLE_RADIUS
	cyl.bottom_radius = POLE_RADIUS * 1.4
	cyl.height = h
	cyl.radial_segments = 8
	var mi := MeshInstance3D.new()
	mi.name = "Pole%02d" % (index + 1)
	mi.mesh = cyl
	mi.material_override = _pole_mat
	mi.position = Vector3(pos.x, ground_y + h * 0.5, pos.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = WORLD_MASK
	var shape := CylinderShape3D.new()
	shape.radius = POLE_RADIUS
	shape.height = h
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	mi.add_child(body)
