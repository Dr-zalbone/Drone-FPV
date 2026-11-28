class_name MenuInfo
extends RefCounted
## Text and numbers shown by the menus and the loading screen.

const TIPS := [
	"Right grip recenters the view if the horizon feels off.",
	"Cine mode is the smoothest way to film: slow, gentle and steady.",
	"In FPV, Normal and Sport modes turn the drone where you look.",
	"Manual (acro) has no self-levelling: let go of the stick and it keeps its angle.",
	"Strong wind pushes light drones: the Mini drifts, the FlyCart barely notices.",
	"In a thunderstorm, stay below 60 m: higher up, lightning can hit the drone.",
	"Rings glow cyan when they are next. Fly through START to begin the timer.",
	"Press B (or R) to put a crashed drone back on its pad.",
	"Live weather pulls the current conditions from Open-Meteo for the chosen place.",
	"Gusts come in waves: wait for a lull before threading a tight ring.",
]


static func map_size_text(entry: Dictionary) -> String:
	if not entry.has("bounds"):
		return "1.4 × 1.4 km"
	var mn: Array = entry.bounds.min
	var mx: Array = entry.bounds.max
	var w: float = mx[0] - mn[0]
	var d: float = mx[2] - mn[2]
	var h: float = mx[1] - mn[1]
	if maxf(w, d) >= 1000.0:
		return "%.1f × %.1f km, %d m tall" % [w / 1000.0, d / 1000.0, int(h)]
	return "%d × %d m, %d m tall" % [int(w), int(d), int(h)]


static func map_detail_text(entry: Dictionary) -> String:
	if not entry.has("visual_tris"):
		return "Built in code"
	return "%dk triangles, %d chunks" % [int(entry.visual_tris / 1000.0), int(entry.get("chunks", 1))]


static func map_kind_text(entry: Dictionary) -> String:
	if entry.get("scene", "") == "":
		return "Procedural valley · ring time-trial"
	var place: Dictionary = Game.MAP_LOCATIONS.get(entry.get("id", ""), {})
	var where: String = place.get("name", "Scanned scene")
	return where + (" · night scan" if entry.get("night", false) else "")


static func top_speed(spec: DroneSpec) -> float:
	var v := 0.0
	for p: Dictionary in spec.angle_modes.values():
		v = maxf(v, p.max_speed)
	if spec.has_mode(GameEnums.FlightMode.MANUAL):
		v = maxf(v, spec.manual_max_speed)
	return v


## Wind speed (m/s) at which drag needs all of the strongest mode's
## acceleration: above this the drone cannot hold position.
static func wind_limit(spec: DroneSpec) -> float:
	var a := 0.0
	for p: Dictionary in spec.angle_modes.values():
		a = maxf(a, p.accel)
	return sqrt(2.0 * spec.mass * a / (WeatherPhysics.AIR_DENSITY * 1.1 * spec.drag_area))


static func agility(spec: DroneSpec) -> float:
	if spec.has_mode(GameEnums.FlightMode.MANUAL):
		return clampf(spec.manual_rates_deg.z / 700.0, 0.0, 1.0)
	var yaw := 0.0
	for p: Dictionary in spec.angle_modes.values():
		yaw = maxf(yaw, p.yaw_rate_deg)
	return clampf(yaw / 250.0, 0.0, 1.0)


## Gentle response and a Cine mode make a drone easy to fly.
static func ease(spec: DroneSpec) -> float:
	var r := 0.0
	for p: Dictionary in spec.angle_modes.values():
		r = maxf(r, p.response)
	var e := clampf(r / 1.0, 0.0, 0.9)
	if spec.has_mode(GameEnums.FlightMode.MANUAL):
		e *= 0.6
	return e + (0.1 if spec.has_mode(GameEnums.FlightMode.CINE) else 0.0)


static func drone_blurb(spec: DroneSpec) -> String:
	match spec.id:
		&"mini5pro":
			return "Sub-250 g camera drone with a big 1\" gimbal camera. Smooth, forgiving and quiet, but light enough that strong wind pushes it around."
		&"dji_fpv":
			return "Hybrid FPV racer: angle modes for cruising, full Manual acro for flips and dives. 0-100 km/h in about 2 seconds."
		&"flycart":
			return "Coaxial octocopter delivery lifter with 54\" props and a 30 kg payload. Slow and heavy, rock-steady in wind."
	return ""


static func modes_text(spec: DroneSpec) -> String:
	var names := PackedStringArray()
	for m in spec.flight_modes:
		names.append(GameEnums.FLIGHT_NAMES[m])
	return " / ".join(names)


static func size_text(spec: DroneSpec) -> String:
	if spec.mass < 1.0:
		return "%d g · %d mm diagonal" % [int(round(spec.mass * 1000.0)), int(round(spec.span * 1000.0))]
	return "%d kg · %.1f m wheelbase" % [int(spec.mass), spec.span]
