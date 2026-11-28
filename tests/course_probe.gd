extends SceneTree
## Headless check that every Valley Town ring has a clear flight path:
## rays from each ring to the next must not hit terrain or buildings.
##   godot --headless --path . --script res://tests/course_probe.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	world.add_child(TestField.build())
	for i in 3:
		await physics_frame
	var space := world.get_world_3d().direct_space_state
	var gates := RaceCourse.valley_course()
	var bad := 0
	for i in gates.size():
		var g: Dictionary = gates[i]
		var p: Vector3 = g.pos
		# Opening must be empty.
		var q := PhysicsShapeQueryParameters3D.new()
		var s := SphereShape3D.new()
		s.radius = float(g.radius) * 0.8
		q.shape = s
		q.transform = Transform3D(Basis.IDENTITY, p)
		q.collision_mask = 1
		var inside := space.intersect_shape(q, 4)
		var path_hit := {}
		if i + 1 < gates.size():
			var to: Vector3 = gates[i + 1].pos
			for off: Vector3 in [Vector3.ZERO, Vector3(0, 1.5, 0), Vector3(0, -1.5, 0)]:
				var rq := PhysicsRayQueryParameters3D.create(p + off, to + off, 1)
				var h := space.intersect_ray(rq)
				if not h.is_empty():
					path_hit = h
		var ground := TestField.height_at(p.x, p.z)
		print("%2d %s r=%.1f agl=%.1f  opening_blocked=%s  path_to_next=%s" % [i + 1, p, g.radius, p.y - ground,
				not inside.is_empty(), "clear" if path_hit.is_empty() else "HIT at %s" % path_hit.position])
		if not inside.is_empty() or not path_hit.is_empty():
			bad += 1
	print("PROBE: %d gates with problems" % bad)
	quit(1 if bad > 0 else 0)
