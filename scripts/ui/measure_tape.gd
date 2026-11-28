class_name MeasureTape
extends Node3D
## Measuring tape for checking map scale (pause menu -> Measure).
## Point at the world with the right controller (or the mouse) and click two
## spots: it shows the straight distance plus its vertical and horizontal
## parts. A third click starts a new measurement. Works while paused.

const MAX_DISTANCE := 4000.0
const WORLD_MASK := 1
const COLOR := Color(1.0, 0.85, 0.2)

var rig: PlayerRig
var active := false:
	set(value):
		active = value
		_clear()
		visible = value
## Last finished measurement (a, b), empty when none. For tests and logs.
var last: Array[Vector3] = []

var _a := Vector3.INF
var _b := Vector3.INF
var _hover := Vector3.INF
var _mat: StandardMaterial3D
var _dot_a: MeshInstance3D
var _dot_b: MeshInstance3D
var _cursor: MeshInstance3D
var _line: MeshInstance3D
var _laser: MeshInstance3D
var _label: Label3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = COLOR
	_mat.no_depth_test = true
	_mat.render_priority = 20
	_mat.disable_fog = true
	_dot_a = _make_mesh(MeshKit.sphere(0.5, 12))
	_dot_b = _make_mesh(MeshKit.sphere(0.5, 12))
	_cursor = _make_mesh(MeshKit.sphere(0.5, 12))
	_line = _make_mesh(MeshKit.box(Vector3.ONE))
	_laser = _make_mesh(MeshKit.box(Vector3.ONE))
	_label = Label3D.new()
	_label.top_level = true
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.fixed_size = true
	_label.pixel_size = 0.0009
	_label.font_size = 40
	_label.outline_size = 12
	_label.no_depth_test = true
	_label.render_priority = 21
	_label.outline_render_priority = 20
	_label.modulate = COLOR
	add_child(_label)
	active = false


func _make_mesh(mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


## "12.34 m" plus the vertical / horizontal parts, e.g. for a storey height.
static func distance_text(a: Vector3, b: Vector3) -> String:
	var d := b - a
	var flat := Vector2(d.x, d.z).length()
	return "%s\n↕ %s   ↔ %s" % [_metres(d.length()), _metres(absf(d.y)), _metres(flat)]


static func _metres(m: float) -> String:
	return "%.2f m" % m if m < 100.0 else "%.0f m" % m


func _ray() -> Array[Vector3]:
	if rig == null:
		return []
	if _vr():
		var hand := rig.right_hand
		return [hand.global_position, -hand.global_basis.z]
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		return []
	var mouse := get_viewport().get_mouse_position()
	return [rig.camera.project_ray_origin(mouse), rig.camera.project_ray_normal(mouse)]


## In VR the right controller points; on desktop the mouse does.
func _vr() -> bool:
	return is_inside_tree() and get_viewport().use_xr


## World point under the pointer, or Vector3.INF.
func pick() -> Vector3:
	var ray := _ray()
	if ray.is_empty() or not is_inside_tree():
		return Vector3.INF
	var q := PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * MAX_DISTANCE, WORLD_MASK)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return Vector3.INF if hit.is_empty() else hit.position


func click(pressed: bool) -> void:
	if not active or not pressed or _hover == Vector3.INF:
		return
	place(_hover)


## Adds a point: first A, then B (finishing a measurement), then a new A.
func place(p: Vector3) -> void:
	if _a == Vector3.INF or _b != Vector3.INF:
		_a = p
		_b = Vector3.INF
	else:
		_b = p
		last = [_a, _b]
		print("MEASURE %s -> %s = %.2f m" % [_a, _b, _a.distance_to(_b)])


func _clear() -> void:
	_a = Vector3.INF
	_b = Vector3.INF
	_hover = Vector3.INF


func _process(_delta: float) -> void:
	if not active:
		return
	_hover = pick()
	var eye := rig.camera.global_position if rig else Vector3.ZERO
	_show_dot(_cursor, _hover, eye, 0.012)
	_show_dot(_dot_a, _a, eye, 0.016)
	_show_dot(_dot_b, _b, eye, 0.016)
	var end := _b if _b != Vector3.INF else _hover
	_laser.visible = false
	if _vr() and _hover != Vector3.INF:
		var from := rig.right_hand.global_position
		_stretch(_laser, from, _hover, 0.003)
	if _a != Vector3.INF and end != Vector3.INF:
		var width := maxf(eye.distance_to((_a + end) * 0.5) * 0.004, 0.004)
		_stretch(_line, _a, end, width)
		_label.visible = true
		_label.global_position = (_a + end) * 0.5
		_label.text = distance_text(_a, end)
	else:
		_line.visible = false
		_label.visible = _a == Vector3.INF
		if _label.visible and rig:
			_label.global_position = eye - rig.camera.global_basis.z * 1.5 + Vector3(0, 0.35, 0)
			_label.text = "Measure: click two points\nMenu / Esc to go back"


## Dots keep the same apparent size at any distance.
func _show_dot(dot: MeshInstance3D, p: Vector3, eye: Vector3, angular: float) -> void:
	dot.visible = p != Vector3.INF
	if dot.visible:
		var s := maxf(eye.distance_to(p) * angular, 0.01)
		dot.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * s), p)


func _stretch(mi: MeshInstance3D, a: Vector3, b: Vector3, width: float) -> void:
	var length := a.distance_to(b)
	mi.visible = length > 0.001
	if mi.visible:
		var xf := MeshKit.between(a, b)
		xf.basis = xf.basis.scaled_local(Vector3(width, width, length))
		mi.global_transform = xf
