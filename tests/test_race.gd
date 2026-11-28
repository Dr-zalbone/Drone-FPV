extends SceneTree
## Headless race tests. Run:
##   godot --headless --path . --script res://tests/test_race.gd

const TEST_RECORDS := "user://test_race_records.cfg"

var _passed := 0
var _failed := 0
var _started_count := 0
var _gate_indices: Array[int] = []
var _finished: Array = []  # [time, medal, record] per finish


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_test_logic_sequence()
	_test_medals()
	_test_format_time()
	_test_records()
	_test_crossed()
	_test_valley_course()
	_test_full_flight()
	print("\nRESULT: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_logic_sequence() -> void:
	var r := RaceLogic.new(3, _medals())
	check(r.state == RaceLogic.State.READY and r.next_gate == 0, "logic starts READY at gate 0")
	check(r.on_gate(2) == RaceLogic.Event.NONE, "READY: non-start gate is NONE")
	r.tick(5.0)
	check(near(r.elapsed, 0.0), "tick ignored while READY")
	check(r.on_gate(0) == RaceLogic.Event.STARTED, "gate 0 starts the race")
	check(r.state == RaceLogic.State.RUNNING and r.next_gate == 1, "RUNNING with next gate 1")
	r.tick(1.5)
	check(near(r.elapsed, 1.5), "tick adds time while RUNNING")
	check(r.on_gate(0) == RaceLogic.Event.WRONG_GATE, "RUNNING: START again is WRONG_GATE")
	check(r.on_gate(2) == RaceLogic.Event.WRONG_GATE and r.next_gate == 1, "RUNNING: skipped gate is WRONG_GATE, no change")
	check(r.on_gate(1) == RaceLogic.Event.SPLIT and r.next_gate == 2, "gate 1 is a SPLIT")
	check(r.splits.size() == 1 and near(r.splits[0], 1.5), "split recorded at 1.5 s")
	r.tick(0.5)
	check(r.on_gate(2) == RaceLogic.Event.FINISHED and r.state == RaceLogic.State.FINISHED, "last gate FINISHED")
	r.tick(5.0)
	check(near(r.elapsed, 2.0), "no tick after FINISHED")
	check(r.on_gate(1) == RaceLogic.Event.NONE, "FINISHED: middle gate is NONE")
	check(r.on_gate(0) == RaceLogic.Event.STARTED and r.state == RaceLogic.State.RUNNING, "gate 0 restarts after finish")
	check(near(r.elapsed, 0.0) and r.splits.is_empty(), "restart clears clock and splits")
	r.tick(0.25)
	r.restart()
	check(r.state == RaceLogic.State.READY and r.next_gate == 0, "restart() returns to READY")
	check(near(r.elapsed, 0.0) and r.splits.is_empty(), "restart() clears clock and splits")
	r.tick(1.0)
	check(near(r.elapsed, 0.0), "tick ignored again after restart()")


func _medals() -> Array[float]:
	var m: Array[float] = [10.0, 20.0, 30.0]
	return m


func _medal_after(t: float) -> int:
	var r := RaceLogic.new(2, _medals())
	r.on_gate(0)
	r.tick(t)
	r.on_gate(1)
	return r.medal()


func _test_medals() -> void:
	check(_medal_after(10.0) == 0, "medal: exactly the gold time is gold")
	check(_medal_after(10.01) == 1, "medal: just over gold is silver")
	check(_medal_after(20.0) == 1, "medal: exactly the silver time is silver")
	check(_medal_after(20.01) == 2, "medal: just over silver is bronze")
	check(_medal_after(30.0) == 2, "medal: exactly the bronze time is bronze")
	check(_medal_after(30.01) == 3, "medal: over bronze is no medal")
	var r := RaceLogic.new(2, _medals())
	r.on_gate(0)
	r.tick(5.0)
	check(r.medal() == 3, "no medal while RUNNING")
	check(RaceLogic.medal_name(0) == "Gold", "medal_name 0")
	check(RaceLogic.medal_name(1) == "Silver", "medal_name 1")
	check(RaceLogic.medal_name(2) == "Bronze", "medal_name 2")
	check(RaceLogic.medal_name(3) == "No medal", "medal_name 3")


func _test_format_time() -> void:
	check(RaceLogic.format_time(65.32) == "1:05.32", "format 65.32 -> 1:05.32 (got %s)" % RaceLogic.format_time(65.32))
	check(RaceLogic.format_time(9.5) == "0:09.50", "format 9.5 -> 0:09.50")
	check(RaceLogic.format_time(0.0) == "0:00.00", "format 0 -> 0:00.00")
	check(RaceLogic.format_time(59.999) == "1:00.00", "format 59.999 rounds to 1:00.00")
	check(RaceLogic.format_time(3600.0) == "60:00.00", "format 3600 -> 60:00.00")
	check(RaceLogic.format_time(INF) == "--:--.--", "format INF -> placeholder")


func _test_records() -> void:
	var path := TEST_RECORDS
	_remove_file(path)
	check(is_inf(RaceLogic.best_time("c", "d", path)), "no record file -> INF")
	check(RaceLogic.submit_time("c", "d", 60.0, path), "first time is a record")
	check(near(RaceLogic.best_time("c", "d", path), 60.0), "best stored as 60")
	check(not RaceLogic.submit_time("c", "d", 70.0, path), "slower time is not a record")
	check(near(RaceLogic.best_time("c", "d", path), 60.0), "best unchanged after slower time")
	check(RaceLogic.submit_time("c", "d", 55.0, path), "faster time is a record")
	check(near(RaceLogic.best_time("c", "d", path), 55.0), "best updated to 55")
	check(RaceLogic.submit_time("c", "", 40.0, path), "blank drone id is stored")
	check(near(RaceLogic.best_time("c", "", path), 40.0), "blank drone id read back")
	check(is_inf(RaceLogic.best_time("other", "d", path)), "records are per course")
	check(near(RaceLogic.best_time("c", "d", path), 55.0), "other drone key does not overwrite")
	_remove_file(path)


func _test_crossed() -> void:
	var id := Transform3D.IDENTITY
	var fwd_a := Vector3(0, 0, 1)
	var fwd_b := Vector3(0, 0, -1)
	check(RaceCourse.crossed(id, 2.0, false, fwd_a, fwd_b), "ring: forward through centre is true")
	check(not RaceCourse.crossed(id, 2.0, false, fwd_b, fwd_a), "ring: backward through centre is false")
	check(not RaceCourse.crossed(id, 2.0, false, Vector3(3, 0, 1), Vector3(3, 0, -1)), "ring: outside radius is false")
	check(RaceCourse.crossed(id, 2.0, false, Vector3(1, 1, 1), Vector3(1, 1, -1)), "ring: off-centre inside is true")
	check(not RaceCourse.crossed(id, 2.0, false, Vector3(1.8, 1.8, 1), Vector3(1.8, 1.8, -1)), "ring: corner (outside circle) is false")
	check(RaceCourse.crossed(id, 2.0, true, Vector3(1.8, 1.8, 1), Vector3(1.8, 1.8, -1)), "square: same corner is true")
	check(not RaceCourse.crossed(id, 2.0, true, Vector3(2.2, 0, 1), Vector3(2.2, 0, -1)), "square: outside half-size is false")
	check(not RaceCourse.crossed(id, 2.0, false, Vector3(0, 3, 1), Vector3(0, 3, -1)), "ring: above the opening is false")
	check(not RaceCourse.crossed(id, 2.0, false, fwd_a, Vector3(0, 0, 0.5)), "segment that does not reach the plane is false")
	check(not RaceCourse.crossed(id, 2.0, false, Vector3(0, 0, -0.5), Vector3(0, 0, -1)), "segment starting behind the plane is false")
	var xf := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(10, 0, 0))
	check(RaceCourse.crossed(xf, 2.0, false, Vector3(12, 0, 0), Vector3(8, 0, 0)), "yawed gate: flying -X through it is true")
	check(not RaceCourse.crossed(xf, 2.0, false, Vector3(8, 0, 0), Vector3(12, 0, 0)), "yawed gate: flying +X through it is false")
	var tilt := Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3.ZERO)
	check(RaceCourse.crossed(tilt, 2.0, false, Vector3(0, 0, 0.5).rotated(Vector3.RIGHT, 0.6), Vector3(0, 0, -0.5).rotated(Vector3.RIGHT, 0.6)), "tilted gate: centre crossing is true")


func _test_valley_course() -> void:
	var gates := RaceCourse.valley_course()
	check(gates.size() >= 10 and gates.size() <= 16, "valley: 10-16 gates (got %d)" % gates.size())
	var ground_ok := true
	var radius_ok := true
	for g in gates:
		var p: Vector3 = g["pos"]
		var r: float = g["radius"]
		if p.y < TestField.height_at(p.x, p.z) + r + 1.5 - 0.001 or p.y < TestField.WATER_LEVEL + r + 1.5:
			ground_ok = false
		if r < 2.0 or r > 8.5:
			radius_ok = false
	check(ground_ok, "valley: every gate clears ground and water by radius+1.5")
	check(radius_ok, "valley: radii in 2-8.5 m")
	var spacing_ok := true
	for i in range(1, gates.size()):
		var d: float = (gates[i]["pos"] as Vector3).distance_to(gates[i - 1]["pos"])
		if d < 15.0 or d > 250.0:
			spacing_ok = false
	check(spacing_ok, "valley: consecutive gates 15-250 m apart")
	var facing_ok := true
	var behind_ok := true
	for i in gates.size():
		var g := gates[i]
		var p: Vector3 = g["pos"]
		var fwd := (Basis(Vector3.UP, float(g["yaw"])) * Basis(Vector3.RIGHT, float(g["pitch"]))) * Vector3(0, 0, -1)
		if i + 1 < gates.size():
			var nxt: Vector3 = gates[i + 1]["pos"]
			var to_next := Vector3(nxt.x - p.x, 0.0, nxt.z - p.z).normalized()
			if Vector3(fwd.x, 0.0, fwd.z).normalized().dot(to_next) <= 0.0:
				facing_ok = false
		if i > 0:
			var prev_p: Vector3 = gates[i - 1]["pos"]
			if (p - prev_p).dot(fwd) <= 0.0:
				behind_ok = false  # previous gate must be on the back side
	check(facing_ok, "valley: each gate's forward points toward the next gate")
	check(behind_ok, "valley: previous gate is behind each gate (flyable in order)")
	var first: Vector3 = gates[0]["pos"]
	check(Vector2(first.x, first.z).distance_to(TestField.LOOKOUT) <= 40.0, "valley: START within 40 m of the lookout (xz)")
	var medals := RaceCourse.valley_medals()
	check(medals.size() == 3 and medals[0] > 0.0 and medals[0] < medals[1] and medals[1] < medals[2], "valley: medal times ordered gold < silver < bronze")
	print("Valley Town gate list (%d gates, medals gold/silver/bronze = %s):" % [gates.size(), str(medals)])
	for i in gates.size():
		var g := gates[i]
		var p: Vector3 = g["pos"]
		print("  %2d  pos=(%.1f, %.1f, %.1f)  radius=%.1f  kind=%s  pitch=%.2f  pole=%s" % [
			i + 1, p.x, p.y, p.z, float(g["radius"]), String(g["kind"]), float(g["pitch"]), str(g["pole"])])


## Straight-line flight through every gate centre, 0.5 m steps at 0.05 s per step.
func _flight_path(course: RaceCourse) -> Array[Vector3]:
	var path: Array[Vector3] = []
	path.append(course.gate_transform(0) * Vector3(0, 0, 10.0))  # 10 m behind START
	for i in course.gates.size():
		path.append(course.gate_transform(i).origin)
	var last := course.gate_transform(course.gates.size() - 1)
	path.append(last * Vector3(0, 0, -5.0))  # overshoot so the finish is registered
	return path


func _fly(course: RaceCourse, path: Array[Vector3]) -> void:
	var prev := path[0]
	for k in range(1, path.size()):
		var a := path[k - 1]
		var b := path[k]
		var steps := maxi(1, ceili(a.distance_to(b) / 0.5))
		for s in range(1, steps + 1):
			var cur := a.lerp(b, float(s) / float(steps))
			course.update_racer(prev, cur, 0.05)
			prev = cur


func _on_started() -> void:
	_started_count += 1


func _on_gate_passed(index: int, _count: int, _split: float) -> void:
	_gate_indices.append(index)


func _on_finished(time: float, medal: int, record: bool) -> void:
	_finished.append([time, medal, record])


func _fly_course(path: String) -> RaceCourse:
	_started_count = 0
	_gate_indices.clear()
	_finished.clear()
	var course := RaceCourse.new()
	course.record_path = path
	course.build(RaceCourse.valley_course(), RaceCourse.valley_medals())
	root.add_child(course)
	course.race_started.connect(_on_started)
	course.gate_passed.connect(_on_gate_passed)
	course.race_finished.connect(_on_finished)
	_fly(course, _flight_path(course))
	return course


func _expected_medal(t: float, medals: Array[float]) -> int:
	for i in medals.size():
		if t <= medals[i]:
			return i
	return 3


func _test_full_flight() -> void:
	_remove_file(TEST_RECORDS)
	var medals := RaceCourse.valley_medals()
	var course := _fly_course(TEST_RECORDS)
	check(_started_count == 1, "flight: race_started fired once (got %d)" % _started_count)
	check(_gate_indices.size() == course.gates.size() and _gate_indices[0] == 0 and _gate_indices[-1] == course.gates.size() - 1, "flight: gate_passed fired for every gate in order (got %d)" % _gate_indices.size())
	check(_finished.size() == 1, "flight: race_finished fired exactly once (got %d)" % _finished.size())
	if _finished.size() == 1:
		var t: float = _finished[0][0]
		var medal: int = _finished[0][1]
		var record: bool = _finished[0][2]
		print("Simulated flight: %.2f s, medal %s, record %s" % [t, RaceLogic.medal_name(medal), str(record)])
		check(medal == _expected_medal(t, medals), "flight: medal matches time")
		check(record, "flight: first run is a new record")
		check(near(RaceLogic.best_time(course.course_id, course.drone_id, TEST_RECORDS), t, 0.001), "flight: stored best equals the flight time")
	# Same flight again: identical time, so not a new record.
	_fly_course(TEST_RECORDS)
	check(_finished.size() == 1 and _finished[0][2] == false, "flight: identical second flight is not a record")
	_remove_file(TEST_RECORDS)
