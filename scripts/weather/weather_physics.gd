class_name WeatherPhysics
extends RefCounted
## Pure wind / rain / lightning math for the weather sim. No nodes, no state:
## everything is a function of WeatherState, time and height, so it is
## unit-testable headless (see tests/test_weather.gd).

const AIR_DENSITY := 1.225
## Metres above ground below which no lightning strikes.
const LIGHTNING_MIN_HEIGHT := 60.0
## Strikes per second just above LIGHTNING_MIN_HEIGHT.
const LIGHTNING_RATE_AT_MIN := 0.004
## Strikes per second at and above LIGHTNING_TOP_HEIGHT.
const LIGHTNING_RATE_MAX := 0.03
const LIGHTNING_TOP_HEIGHT := 200.0
## Slow direction wobble of the wind, +-degrees, and its period in seconds.
const WOBBLE_DEG := 15.0
const WOBBLE_PERIOD := 41.0
## Thunderstorm downdraft: 0 down to -DOWNDRAFT_MAX m/s, period in seconds.
const DOWNDRAFT_MAX := 2.0
const DOWNDRAFT_PERIOD := 23.0


## Wind power law: wind speed multiplier relative to 10 m above ground.
## Height is clamped to [1, 400] m.
static func height_factor(height_agl: float) -> float:
	var h := clampf(height_agl, 1.0, 400.0)
	return pow(h / 10.0, 0.14)


## 0..1 deterministic gust envelope. Sum of three sines with incommensurate
## periods, pushed through a cube so gusts are short peaks. Returns 0 when
## the state has no gust above the mean wind.
static func gust_factor(state: WeatherState, t: float) -> float:
	if state.gust_speed <= state.wind_speed:
		return 0.0
	var s := sin(TAU * t / 7.3) + sin(TAU * t / 13.1 + 1.3) + sin(TAU * t / 29.7 + 2.7)
	var x := clampf(0.5 + s / 6.0, 0.0, 1.0)
	return pow(x, 3.0)


## Air velocity (world, m/s) at time `t` and `height_agl` metres.
## Horizontal part blows towards WeatherState.wind_direction(); the vertical
## part is only non-zero in thunderstorms (downdraft).
static func wind_at(state: WeatherState, t: float, height_agl: float) -> Vector3:
	var storm := state.thunderstorm
	if state.wind_speed <= 0.0 and state.gust_speed <= 0.0 and not storm:
		return Vector3.ZERO
	var speed := state.wind_speed + maxf(state.gust_speed - state.wind_speed, 0.0) * gust_factor(state, t)
	speed *= height_factor(height_agl)
	var wobble := deg_to_rad(WOBBLE_DEG) * sin(TAU * t / WOBBLE_PERIOD)
	var dir := state.wind_direction().rotated(Vector3.UP, wobble)
	var air := dir * speed
	if storm:
		air.y = -DOWNDRAFT_MAX * (0.5 + 0.5 * sin(TAU * t / DOWNDRAFT_PERIOD))
	return air


## Quadratic aerodynamic drag on a body moving at `body_velocity` through
## air moving at `air_velocity`. Returns the force (N) on the body.
static func drag_force(air_velocity: Vector3, body_velocity: Vector3, area_m2: float, drag_coeff := 1.1) -> Vector3:
	var v_rel := air_velocity - body_velocity
	return 0.5 * AIR_DENSITY * drag_coeff * area_m2 * v_rel.length() * v_rel


## Extra drag from rain: 1.0 when dry, rising linearly to 1.15 at 30 mm/h.
static func rain_drag_factor(state: WeatherState) -> float:
	return clampf(1.0 + 0.15 * state.rain_mm_h / 30.0, 1.0, 1.15)


## Expected lightning strikes per second for a column at `height_agl`.
## Zero outside thunderstorms and below LIGHTNING_MIN_HEIGHT.
static func lightning_rate(state: WeatherState, height_agl: float) -> float:
	if not state.thunderstorm or height_agl < LIGHTNING_MIN_HEIGHT:
		return 0.0
	var k := clampf((height_agl - LIGHTNING_MIN_HEIGHT) / (LIGHTNING_TOP_HEIGHT - LIGHTNING_MIN_HEIGHT), 0.0, 1.0)
	return lerpf(LIGHTNING_RATE_AT_MIN, LIGHTNING_RATE_MAX, k)


## Poisson draw: true if at least one strike happens during `dt` seconds.
static func roll_lightning(rng: RandomNumberGenerator, state: WeatherState, height_agl: float, dt: float) -> bool:
	var rate := lightning_rate(state, height_agl)
	if rate <= 0.0:
		return false
	return rng.randf() < 1.0 - exp(-rate * dt)


## HUD text, e.g. "Wind 7.2 m/s W". The compass name is the direction the
## wind comes FROM; the speed is the horizontal air speed at that height.
static func gust_label(state: WeatherState, t: float, height_agl: float) -> String:
	var air := wind_at(state, t, height_agl)
	var speed := Vector2(air.x, air.z).length()
	return "Wind %.1f m/s %s" % [speed, WeatherState.compass(state.wind_dir_deg)]
