class_name Hud
extends Node3D
## Head-locked flight read-out plus short toast messages.

## Height of the flight data at 1 m in front of the eyes (metres, negative = below).
const FLIGHT_DATA_Y := -0.5

var drone: Drone
var origin_height := 0.0
## Race course of the current map (null = free flight).
var course: RaceCourse

var _label: Label3D
var _toast: Label3D
var _race: Label3D
var _arrow: Node3D
var _toast_time := 0.0
var _tick := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Flight data low in the view (~27 deg down); toasts above the centre, clear
	# of the 3rd person drone.
	position = Vector3(0, 0, -1.0)
	_label = _make_label(Vector3(0, FLIGHT_DATA_Y, 0), 22)
	_toast = _make_label(Vector3(0, 0.25, 0), 36)
	_race = _make_label(Vector3(0, 0.36, 0), 30)
	_race.modulate = Color(0.6, 0.95, 1.0)
	_arrow = _make_arrow()
	_arrow.position = Vector3(0, 0.44, 0)
	visible = false


func _make_label(pos: Vector3, font_size: int) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.font_size = font_size
	l.pixel_size = 0.0012
	l.outline_size = 8
	l.no_depth_test = true
	l.fixed_size = false
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.render_priority = 10
	l.outline_render_priority = 9
	l.shaded = false
	add_child(l)
	return l


## Cyan arrow above the view pointing at the next ring.
func _make_arrow() -> Node3D:
	var pivot := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.3, 0.95, 1.0, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 10
	var head := MeshInstance3D.new()
	head.mesh = MeshKit.cylinder(0.0, 0.03, 0.07, 12)
	head.material_override = mat
	head.rotation.x = -PI / 2
	head.position = Vector3(0, 0, -0.03)
	pivot.add_child(head)
	var shaft := MeshInstance3D.new()
	shaft.mesh = MeshKit.cylinder(0.01, 0.01, 0.06, 8)
	shaft.material_override = mat
	shaft.rotation.x = -PI / 2
	shaft.position = Vector3(0, 0, 0.03)
	pivot.add_child(shaft)
	for mi: MeshInstance3D in [head, shaft]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.visible = false
	add_child(pivot)
	return pivot


func toast(text: String, seconds := 2.0) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_time = seconds


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			_toast.visible = false
	var racing := course != null and is_instance_valid(course) and drone != null and is_instance_valid(drone)
	_arrow.visible = racing and visible
	if _arrow.visible:
		var target := course.next_gate_position()
		var from := _arrow.global_position
		if from.distance_to(target) > 0.5:
			# Point from the drone's direction to the ring, shown at the head.
			var dir := (target - drone.global_position).normalized()
			_arrow.look_at(from + dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD)
	_tick -= delta
	if drone == null or not is_instance_valid(drone) or _tick > 0.0:
		return
	_tick = 0.1
	_race.visible = racing
	if racing:
		var dist := drone.global_position.distance_to(course.next_gate_position())
		_race.text = "%s    ▸ %d m" % [course.status_text(), int(dist)]
	# In Flyer view the RC shows telemetry; keep the head clear.
	_label.visible = Game.show_flight_data and Game.view_mode != GameEnums.ViewMode.FLYER
	var v := drone.linear_velocity
	var lines := PackedStringArray([
		"%s  |  %s  |  %s" % [
			drone.spec.display_name,
			GameEnums.FLIGHT_NAMES[drone.flight_mode],
			GameEnums.VIEW_NAMES[Game.view_mode],
		],
		"SPD %4.1f m/s (%3d km/h)   ALT %5.1f m   VS %+4.1f" % [
			v.length(), int(v.length() * 3.6), drone.global_position.y - origin_height, v.y],
	])
	if Game.view_mode == GameEnums.ViewMode.FPV:
		lines.append("Look steers drone" if PlayerRig.fpv_look_steers(drone.flight_mode) else "View turns with drone")
	if drone.weather != null and (drone.wind.length() > 0.5 or drone.weather.thunderstorm):
		var w := drone.wind
		var from_deg := rad_to_deg(atan2(-w.x, w.z))
		var line := "WIND %4.1f m/s from %s" % [Vector2(w.x, w.z).length(), WeatherState.compass(from_deg)]
		if drone.weather.thunderstorm:
			var risky := drone.height_agl >= WeatherPhysics.LIGHTNING_MIN_HEIGHT
			line += "   AGL %d m %s" % [int(drone.height_agl), "⚡ LIGHTNING RISK" if risky else ""]
		lines.append(line)
	if drone.is_crashed:
		lines.append("CRASHED - press B / R to reset")
	_label.text = "\n".join(lines)
