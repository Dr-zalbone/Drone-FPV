extends SceneTree
## Desktop (non-headless) look check of the procedural drone models.
##   godot --path . --script res://tests/render_drones.gd -- <out_dir>
## Saves drone_<id>_<angle>.png for each drone from three angles.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out_dir := "user://"
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	root.size = Vector2i(1280, 800)
	var scene := Node3D.new()
	root.add_child(scene)
	for n in WorldBuilder.make_environment():
		scene.add_child(n)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.35, 0.37, 0.36)
	floor_mesh.material_override = fm
	scene.add_child(floor_mesh)
	var cam := Camera3D.new()
	cam.near = 0.01
	scene.add_child(cam)
	cam.current = true
	for id in DroneCatalog.ORDER:
		var spec := DroneCatalog.get_spec(id)
		var vis := DroneVisual.build(spec)
		scene.add_child(vis)
		vis.position = Vector3(0, spec.body_size.y * 0.5, 0)
		var d := spec.span * 1.25 + spec.body_size.y
		for view: Array in [["front", Vector3(0.55, 0.35, -1.0)], ["rear", Vector3(-0.8, 0.45, 0.9)], ["top", Vector3(0.15, 1.4, 0.35)]]:
			var dir: Vector3 = (view[1] as Vector3).normalized()
			cam.global_position = vis.global_position + dir * d
			cam.look_at(vis.global_position, Vector3.UP)
			for i in 6:
				await process_frame
			root.get_texture().get_image().save_png("%s/drone_%s_%s.png" % [out_dir, id, view[0]])
		DroneVisual.set_prop_blur(vis, 1.0)
		cam.global_position = vis.global_position + Vector3(0.55, 0.35, -1.0).normalized() * d
		cam.look_at(vis.global_position, Vector3.UP)
		for i in 6:
			await process_frame
		root.get_texture().get_image().save_png("%s/drone_%s_spin.png" % [out_dir, id])
		vis.queue_free()
		await process_frame
	quit()
