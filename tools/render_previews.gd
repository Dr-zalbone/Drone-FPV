extends SceneTree
## Renders the aerial preview image of every map for the loading screen:
##   godot --path . --script res://tools/render_previews.gd [-- map_id]
## Writes assets/previews/<id>.jpg (run on a desktop, not headless).

const OUT_DIR := "res://assets/previews/"
const SIZE := Vector2i(960, 600)
## Per-map framing: < 1 moves the camera closer (lakeside has a huge water plane).
const ZOOM := {"lakeside_exterior_scene": 0.28}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	root.size = SIZE
	var game: Node = root.get_node("Game")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var only := OS.get_cmdline_user_args()
	var env: Environment
	var sun: DirectionalLight3D
	var holder := Node3D.new()
	root.add_child(holder)
	for n in WorldBuilder.make_environment():
		holder.add_child(n)
		if n is WorldEnvironment:
			env = (n as WorldEnvironment).environment
		elif n is DirectionalLight3D:
			sun = n
	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.far = 8000.0
	holder.add_child(cam)
	cam.current = true
	for entry: Dictionary in game.maps:
		var id: String = entry.get("id", "")
		if not only.is_empty() and id not in only:
			continue
		var map: Node3D
		var path: String = entry.get("scene", "")
		if path == "":
			map = TestField.build()
		else:
			map = (load(path) as PackedScene).instantiate()
		if entry.get("facade_detail", false):
			FacadeDetail.apply(map)
		elif entry.get("unshaded", false):
			MapDressing.make_unshaded(map)
		holder.add_child(map)
		WorldBuilder.apply_sky(env, sun, entry.get("night", false))
		var b := WorldBuilder.visual_bounds(map)
		if path == "":
			# Valley Town: frame the town and the lookout, not the whole terrain.
			b = AABB(Vector3(-360, -10, -200), Vector3(620, 60, 560))
			var course := RaceCourse.new()
			map.add_child(course)
			course.build(RaceCourse.valley_course(), RaceCourse.valley_medals())
		var center := b.get_center()
		var radius: float = Vector2(b.size.x, b.size.z).length() * 0.5 * ZOOM.get(id, 1.0)
		var dir := Vector3(0.55, 0.62, 0.75).normalized()
		cam.global_position = center + dir * radius * 1.35
		cam.look_at(center, Vector3.UP)
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = WorldBuilder.fog_color(entry.get("night", false))
		env.fog_depth_begin = radius * 2.0
		env.fog_depth_end = radius * 4.5
		for i in 30:
			await process_frame
		var img := root.get_texture().get_image()
		img.save_jpg(ProjectSettings.globalize_path(OUT_DIR + id + ".jpg"), 0.82)
		print("preview ", id)
		map.queue_free()
		await process_frame
	quit()
