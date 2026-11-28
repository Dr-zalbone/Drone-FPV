class_name RaceLogic
extends RefCounted
## Pure race state machine: gate sequence, splits, finish, medals and records.
## No nodes, so it can be unit-tested headless.

enum State { READY, RUNNING, FINISHED }
enum Event { NONE, STARTED, SPLIT, FINISHED, WRONG_GATE }

const MEDAL_NAMES := ["Gold", "Silver", "Bronze", "No medal"]

var gate_count: int
## While RUNNING: the gate to pass next. READY and FINISHED: 0 (the START gate).
var next_gate := 0
var state := State.READY
var elapsed := 0.0
## Cumulative race time at each split (gates 1 .. count-2, plus the finish).
var splits: PackedFloat32Array = PackedFloat32Array()
## [gold, silver, bronze] limits in seconds.
var medal_times: Array[float] = []


func _init(count: int, medals: Array[float]) -> void:
	gate_count = count
	for t in medals:
		medal_times.append(t)


## Advances the clock; only counts while RUNNING.
func tick(dt: float) -> void:
	if state == State.RUNNING:
		elapsed += dt


## Feed a gate pass. Returns an Event describing what happened.
func on_gate(index: int) -> int:
	match state:
		State.READY:
			if index == 0:
				_start()
				return Event.STARTED
		State.RUNNING:
			if index != next_gate:
				return Event.WRONG_GATE
			splits.append(elapsed)
			if next_gate >= gate_count - 1:
				state = State.FINISHED
				next_gate = 0
				return Event.FINISHED
			next_gate += 1
			return Event.SPLIT
		State.FINISHED:
			if index == 0:
				_start()
				return Event.STARTED
	return Event.NONE


func restart() -> void:
	state = State.READY
	next_gate = 0
	elapsed = 0.0
	splits.clear()


## 0 gold, 1 silver, 2 bronze, 3 none. Only a FINISHED race can earn a medal.
func medal() -> int:
	if state != State.FINISHED:
		return 3
	for i in medal_times.size():
		if elapsed <= medal_times[i]:
			return i
	return 3


static func medal_name(m: int) -> String:
	return MEDAL_NAMES[clampi(m, 0, 3)]


## "1:05.32" (m:ss.cc). Non-finite input (INF) gives "--:--.--".
static func format_time(seconds: float) -> String:
	if not is_finite(seconds):
		return "--:--.--"
	var total := int(roundf(maxf(seconds, 0.0) * 100.0))
	var minutes := floori(float(total) / 6000.0)
	var rem := total - minutes * 6000
	return "%d:%02d.%02d" % [minutes, rem / 100, rem % 100]


## Best recorded time for this course and drone, or INF if none.
static func best_time(course_id: String, drone_id: String, path := "user://records.cfg") -> float:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return INF
	return float(cfg.get_value(course_id, _key(drone_id), INF))


## Stores the time if it beats the record. Returns true only for a new record that was saved.
static func submit_time(course_id: String, drone_id: String, seconds: float, path := "user://records.cfg") -> bool:
	var cfg := ConfigFile.new()
	cfg.load(path)  # a missing file is fine: it starts empty
	var key := _key(drone_id)
	if seconds >= float(cfg.get_value(course_id, key, INF)):
		return false
	cfg.set_value(course_id, key, seconds)
	return cfg.save(path) == OK


static func _key(drone_id: String) -> String:
	return drone_id if drone_id != "" else "default"


func _start() -> void:
	state = State.RUNNING
	elapsed = 0.0
	next_gate = 1
	splits.clear()
