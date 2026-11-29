class_name WeatherFx
extends Node3D
## Weather visuals: sky, fog and sun dimming, a CPU rain volume around the
## viewer, and lightning (storm strikes and distant ambient bolts) with
## procedurally generated thunder. Compatibility-renderer safe: CPUParticles3D,
## unshaded StandardMaterial3D, ImmediateMesh, OmniLight3D. No GPU particles.

signal flashed(strength: float)

const MAX_RAIN := 900
const RAIN_PER_MM_H := 150.0
const RAIN_EXTENTS := Vector3(20.0, 14.0, 20.0)
const RAIN_Y_OFFSET := 4.0
const RAIN_FALL_SPEED := 9.0
const STORM_GREY := Color(0.28, 0.30, 0.34)
const FLASH_SKY := Color(0.85, 0.9, 1.0)
const FLASH_LIGHT_ENERGY := 6.0
const FLASH_LIGHT_RANGE := 600.0
const FLASH_DECAY := 2.5
const BOLT_COLOR := Color(0.85, 0.92, 1.0)
const BOLT_FADE := 0.35
const BOLT_LIFE := 0.4
const SOUND_SPEED := 343.0
const AMBIENT_MIN_S := 4.0
const AMBIENT_MAX_S := 14.0
const AMBIENT_MIN_M := 300.0
const AMBIENT_MAX_M := 900.0
const AMBIENT_HEIGHT := 600.0
const SAMPLE_RATE := 22050

## Node the rain volume re-centres on (x/z and a small y offset), and the
## listener used for thunder delay. Optional.
var follow_target: Node3D

## Original look captured in setup().
var _env: Environment
var _sun: DirectionalLight3D
## ProceduralSkyMaterial or SkyLook (same property names; set() / get()).
var _sky_mat: Material
var _o_sky_top := Color.BLACK
var _o_sky_horizon := Color.BLACK
var _o_ground_horizon := Color.BLACK
var _o_ground_bottom := Color.BLACK
var _o_ambient := 0.0
var _o_fog_color := Color.BLACK
var _o_fog_density := 0.0
var _o_sun_energy := 0.0
var _o_sun_color := Color.WHITE
## Sky colours as last applied by weather (before any flash brightening).
var _cur_top := Color.BLACK
var _cur_horizon := Color.BLACK
var _sky_flashing := false

var _rng := RandomNumberGenerator.new()
var _rain: CPUParticles3D
var _light: OmniLight3D
var _flash := 0.0
var _wind := Vector3.ZERO
var _ambient_on := false
var _ambient_timer := 0.0
var _bolts: Array = []   # Dictionary: node, mat, age
var _thunder: Array = [] # Dictionary: t (seconds left), player
var _bolt_count := 0

static var _thunder_cache: AudioStreamWAV


func _ready() -> void:
	_rng.randomize()
	_rain = _make_rain()
	add_child(_rain)
	_light = OmniLight3D.new()
	_light.name = "FlashLight"
	_light.top_level = true
	_light.omni_range = FLASH_LIGHT_RANGE
	_light.light_color = Color(0.8, 0.88, 1.0)
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	add_child(_light)


func _process(delta: float) -> void:
	if follow_target != null and is_instance_valid(follow_target) and is_inside_tree():
		var f := follow_target.global_position
		global_position = Vector3(f.x, f.y + RAIN_Y_OFFSET, f.z)
	_update_flash(delta)
	_update_bolts(delta)
	_update_thunder(delta)
	_update_ambient(delta)


## Captures the original look of the environment and sun. Safe with nulls.
## Call reset() first if a weather look is currently applied: setup() takes
## whatever the environment shows now as the clear-weather original.
func setup(env: Environment, sun: DirectionalLight3D) -> void:
	_env = env
	_sun = sun
	_sky_mat = null
	if env != null and env.sky != null:
		_sky_mat = env.sky.sky_material
	if _sky_mat != null:
		_o_sky_top = _sky_mat.get(&"sky_top_color")
		_o_sky_horizon = _sky_mat.get(&"sky_horizon_color")
		_o_ground_horizon = _sky_mat.get(&"ground_horizon_color")
		_o_ground_bottom = _sky_mat.get(&"ground_bottom_color")
		_cur_top = _o_sky_top
		_cur_horizon = _o_sky_horizon
	if _env != null:
		_o_ambient = _env.ambient_light_energy
		_o_fog_color = _env.fog_light_color
		_o_fog_density = _env.fog_density
	if _sun != null:
		_o_sun_energy = _sun.light_energy
		_o_sun_color = _sun.light_color


## Sets the whole look, rain and lightning for a weather state.
func apply(state: WeatherState) -> void:
	var w := state if state != null else WeatherState.new()
	_apply_look(_darkness(w))
	if _sky_mat is SkyLook:
		(_sky_mat as SkyLook).cloud_coverage = SkyLook.coverage_for(w.cloud_cover)
	_wind = w.wind_direction() * w.wind_speed
	_update_rain(rain_amount(w.rain_mm_h))
	if w.thunderstorm and not _ambient_on:
		_ambient_timer = _rng.randf_range(AMBIENT_MIN_S, AMBIENT_MAX_S)
	_ambient_on = w.thunderstorm


## Restores the original look and stops rain and lightning.
func reset() -> void:
	_apply_look(0.0)
	_ambient_on = false
	_flash = 0.0
	_sky_flashing = false
	_update_rain(0)
	if _light != null:
		_light.light_energy = 0.0
	for b in _bolts:
		(b["node"] as Node3D).queue_free()
	_bolts.clear()
	for t in _thunder:
		var p: AudioStreamPlayer3D = t["player"]
		if is_instance_valid(p):
			p.queue_free()
	_thunder.clear()


## A lightning bolt from (at.x, at.y + from_height, at.z) down to `at`.
func strike(at: Vector3, from_height := 450.0) -> void:
	_strike(at, from_height, 1.0)


## Pure helper: original colour pulled towards storm grey by severity.
static func storm_tint(original: Color, severity: float) -> Color:
	return original.lerp(STORM_GREY, clampf(severity, 0.0, 1.0) * 0.85)


## Pure helper: rain drop count for a rain rate, capped at MAX_RAIN.
static func rain_amount(rain_mm_h: float) -> int:
	if rain_mm_h <= 0.05:
		return 0
	return mini(MAX_RAIN, roundi(rain_mm_h * RAIN_PER_MM_H))


## Mono 16-bit 22050 Hz thunder: low-passed noise with a crack and a rumble
## tail. Generated once and cached.
static func thunder_stream() -> AudioStreamWAV:
	if _thunder_cache != null:
		return _thunder_cache
	var count := int(SAMPLE_RATE * 2.5)
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	var rumble := 0.0
	var crack := 0.0
	for i in count:
		var t := float(i) / SAMPLE_RATE
		var white := rng.randf_range(-1.0, 1.0)
		rumble += (white - rumble) * 0.02
		crack += (white - crack) * 0.35
		var attack := minf(1.0, t / 0.004)
		var rumble_env := exp(-t * 1.4)
		var crack_env := exp(-t * 30.0)
		var s := (rumble * 5.0 * rumble_env * 0.9 + (white - crack) * crack_env * 0.8) * attack
		pcm.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	_thunder_cache = wav
	return wav


func _has_originals() -> bool:
	return _env != null or _sun != null or _sky_mat != null


## 0 for clear skies, 1 for a full thunderstorm.
static func _darkness(w: WeatherState) -> float:
	return clampf((w.severity() - 0.05) / 0.95, 0.0, 1.0)


func _apply_look(dark: float) -> void:
	if _sky_mat != null:
		_cur_top = storm_tint(_o_sky_top, dark)
		_cur_horizon = storm_tint(_o_sky_horizon, dark)
		_sky_mat.set(&"sky_top_color", _cur_top)
		_sky_mat.set(&"sky_horizon_color", _cur_horizon)
		_sky_mat.set(&"ground_horizon_color", storm_tint(_o_ground_horizon, dark))
		_sky_mat.set(&"ground_bottom_color", storm_tint(_o_ground_bottom, dark))
		if _sky_mat is SkyLook:
			(_sky_mat as SkyLook).storm = dark
			if dark == 0.0:
				(_sky_mat as SkyLook).cloud_coverage = SkyLook.CLEAR_COVERAGE
	if _env != null:
		_env.ambient_light_energy = _o_ambient * lerpf(1.0, 0.55, dark)
		_env.fog_light_color = storm_tint(_o_fog_color, dark)
		_env.fog_density = _o_fog_density * lerpf(1.0, 1.8, dark)
	if _sun != null:
		_sun.light_energy = _o_sun_energy * lerpf(1.0, 0.35, dark)
		_sun.light_color = storm_tint(_o_sun_color, dark * 0.6)


func _make_rain() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Rain"
	p.local_coords = false
	p.emitting = false
	p.amount = 1
	p.lifetime = 2.5
	p.preprocess = 2.5
	p.one_shot = false
	p.explosiveness = 0.0
	p.spread = 2.0
	p.direction = Vector3.DOWN
	p.initial_velocity_min = RAIN_FALL_SPEED * 0.9
	p.initial_velocity_max = RAIN_FALL_SPEED * 1.1
	p.gravity = Vector3(0.0, -1.0, 0.0)
	# A ring around the viewer: no drop spawns within 2.5 m of the eyes,
	# where a streak would fill the view as a big pale band.
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = RAIN_EXTENTS.x
	p.emission_ring_inner_radius = 2.5
	p.emission_ring_height = RAIN_EXTENTS.y * 2.0
	p.particle_flag_align_y = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Streaks stay upright but always turn to face the viewer, so they never
	# vanish edge-on.
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	mat.albedo_color = Color(0.75, 0.83, 0.95, 0.45)
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 1.5
	mat.distance_fade_max_distance = 4.0
	quad.material = mat
	p.mesh = quad
	return p


func _update_rain(n: int) -> void:
	if _rain == null:
		return
	_rain.emitting = n > 0
	if n > 0 and _rain.amount != n:
		_rain.amount = n
	# Drops slant with the wind: about 45 degrees at 10 m/s.
	var slant := Vector3(_wind.x * 0.1, -1.0, _wind.z * 0.1)
	_rain.direction = slant.normalized()


func _strike(at: Vector3, from_height: float, strength: float) -> void:
	# Slant in from the side: a bolt straight down a drone's back would pass
	# right next to the chase camera and fill the view.
	var lean := from_height * 0.3
	var top := Vector3(at.x + _rng.randf_range(-lean, lean), at.y + from_height, at.z + _rng.randf_range(-lean, lean))
	if follow_target != null and is_instance_valid(follow_target) and is_inside_tree():
		var away := at - follow_target.global_position
		away.y = 0.0
		if away.length() > 0.1:
			top += away.normalized() * lean
	_spawn_bolt(top, at)
	_flash = maxf(_flash, strength)
	if _light != null and is_inside_tree():
		_light.global_position = at + Vector3(0.0, 40.0, 0.0)
	_queue_thunder(at)
	flashed.emit(strength)


func _queue_thunder(at: Vector3) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = thunder_stream()
	player.unit_size = 40.0
	player.max_distance = 4000.0
	player.volume_db = 6.0
	player.top_level = true
	player.finished.connect(player.queue_free)
	add_child(player)
	if is_inside_tree():
		player.global_position = at
	var delay := 0.0
	if follow_target != null and is_instance_valid(follow_target) and is_inside_tree():
		delay = at.distance_to(follow_target.global_position) / SOUND_SPEED
	_thunder.append({"t": delay, "player": player})


func _update_thunder(delta: float) -> void:
	var i := _thunder.size() - 1
	while i >= 0:
		var item: Dictionary = _thunder[i]
		item["t"] = float(item["t"]) - delta
		if float(item["t"]) <= 0.0:
			var p: AudioStreamPlayer3D = item["player"]
			if is_instance_valid(p):
				p.play()
			_thunder.remove_at(i)
		i -= 1


func _spawn_bolt(top: Vector3, bottom: Vector3) -> void:
	_bolt_count += 1
	var node := Node3D.new()
	node.name = "Bolt%d" % _bolt_count
	node.top_level = true
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = BOLT_COLOR
	mat.emission_enabled = true
	mat.emission = BOLT_COLOR
	mat.emission_energy_multiplier = 3.0
	# Lightning outshines the haze: no fog tint.
	mat.disable_fog = true
	var jitter := maxf(0.5, (top.y - bottom.y) * 0.03)
	var pts := _bolt_points(top, bottom, _rng.randi_range(12, 18), jitter)
	# Solid thin segments (boxes) read well from every angle, unlike flat
	# quads; merged into one mesh so a bolt is a single draw call.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := BoxMesh.new()
	core.size = Vector3(1, 1, 1)
	# Thin where it hits (next to a small drone), thicker high up so the
	# channel still reads from hundreds of metres away.
	for i in range(pts.size() - 1):
		var t := float(i) / (pts.size() - 1)
		_add_segment(st, core, pts[i], pts[i + 1], lerpf(0.7, 0.08, t))
	for _b in range(_rng.randi_range(1, 2)):
		var k := _rng.randi_range(2, pts.size() - 4)
		var p := pts[k]
		for _j in range(_rng.randi_range(3, 5)):
			var q := p + Vector3(_rng.randf_range(-9.0, 9.0), -_rng.randf_range(10.0, 20.0), _rng.randf_range(-9.0, 9.0))
			_add_segment(st, core, p, q, 0.2)
			p = q
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
	add_child(node)
	_bolts.append({"node": node, "mat": mat, "age": 0.0})


func _bolt_points(top: Vector3, bottom: Vector3, n: int, jitter: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	pts.append(top)
	for i in range(1, n):
		var t := float(i) / n
		var p := top.lerp(bottom, t)
		p += Vector3(_rng.randf_range(-jitter, jitter), 0.0, _rng.randf_range(-jitter, jitter))
		pts.append(p)
	pts.append(bottom)
	return pts


## One straight bolt segment as a stretched box of the given thickness.
static func _add_segment(st: SurfaceTool, box: BoxMesh, p0: Vector3, p1: Vector3, width: float) -> void:
	var length := p0.distance_to(p1)
	if length < 0.01:
		return
	var xf := MeshKit.between(p0, p1)
	xf.basis = xf.basis.scaled_local(Vector3(width, width, length + width))
	st.append_from(box, 0, xf)


## Fades: quick full flash, a dip, a second flicker, then fade out.
static func _bolt_alpha(age: float) -> float:
	var fade := clampf(1.0 - age / BOLT_FADE, 0.0, 1.0)
	fade *= fade
	if age >= 0.06 and age < 0.1:
		return fade * 0.3
	if age >= 0.1 and age < 0.16:
		return maxf(fade, 0.7)
	return fade


func _update_bolts(delta: float) -> void:
	var i := _bolts.size() - 1
	while i >= 0:
		var b: Dictionary = _bolts[i]
		var age := float(b["age"]) + delta
		b["age"] = age
		if age >= BOLT_LIFE:
			(b["node"] as Node3D).queue_free()
			_bolts.remove_at(i)
		else:
			var mat: StandardMaterial3D = b["mat"]
			var a := _bolt_alpha(age)
			mat.albedo_color = Color(BOLT_COLOR.r, BOLT_COLOR.g, BOLT_COLOR.b, a)
			mat.emission_energy_multiplier = 3.0 * a
		i -= 1


func _update_flash(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * FLASH_DECAY)
	if _light != null:
		_light.light_energy = _flash * FLASH_LIGHT_ENERGY
	if _sky_mat != null:
		if _flash > 0.0:
			var k := _flash * 0.35
			_sky_mat.set(&"sky_top_color", _cur_top.lerp(FLASH_SKY, k))
			_sky_mat.set(&"sky_horizon_color", _cur_horizon.lerp(FLASH_SKY, k))
			_sky_flashing = true
		elif _sky_flashing:
			_sky_flashing = false
			_sky_mat.set(&"sky_top_color", _cur_top)
			_sky_mat.set(&"sky_horizon_color", _cur_horizon)


func _update_ambient(delta: float) -> void:
	if not _ambient_on:
		return
	_ambient_timer -= delta
	if _ambient_timer > 0.0:
		return
	_ambient_timer = _rng.randf_range(AMBIENT_MIN_S, AMBIENT_MAX_S)
	var ground := Vector3.ZERO
	if follow_target != null and is_instance_valid(follow_target) and is_inside_tree():
		ground = follow_target.global_position
	var bearing := _rng.randf() * TAU
	var dist := _rng.randf_range(AMBIENT_MIN_M, AMBIENT_MAX_M)
	var at := ground + Vector3(cos(bearing) * dist, 0.0, sin(bearing) * dist)
	_strike(at, AMBIENT_HEIGHT, _rng.randf_range(0.4, 0.8))
