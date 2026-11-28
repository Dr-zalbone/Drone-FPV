extends SceneTree
## Scale survey of one map: orthographic top and side views with a labelled
## metre grid, plus ray-cast height probes, for checking a map's scale
## against real-world references. Needs a window (not --headless).
##   godot --path . --script res://tools/survey_map.gd -- <map_id> <out_dir> [scale] [cx cz half]
## Writes <map_id>_top.png, _side_x.png (looking north) and _side_z.png
## (looking west). Optional cx cz half zooms the views on a square area.

const SIZE := Vector2i(1600, 1600)
const GRID_COLORS := [Color(1, 0.2, 0.2), Color(1, 1, 0.2)]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var id: String = args[0]
	var out: String = args[1]
	var scale := float(args[2]) if args.size() > 2 else 1.0
	root.size = SIZE
	var game: Node = root.get_node("Game")
	var entry: Dictionary = {}
	for m: Dictionary in game.maps:
		if m.get("id", "") == id:
			entry = m
	var holder := Node3D.new()
	root.add_child(holder)
	var env: Environment
	for n in WorldBuilder.make_environment():
		holder.add_child(n)
		if n is WorldEnvironment:
			env = (n as WorldEnvironment).environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.15, 0.15, 0.17)
	var map: Node3D = TestField.build() if entry.get("scene", "") == "" else (load(entry.scene) as PackedScene).instantiate()
	if entry.get("unshaded", false):
		MapDressing.make_unshaded(map)
	map.scale = Vector3.ONE * scale
	holder.add_child(map)
	for i in 3:
		await physics_frame
	var b := WorldBuilder.visual_bounds(map)
	var center := b.get_center()
	var half := maxf(b.size.x, b.size.z) * 0.5
	if args.size() > 5:
		center.x = float(args[3])
		center.z = float(args[4])
		half = float(args[5])
	print("SURVEY %s bounds %s size %s" % [id, b.position, b.size])
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.far = 20000.0
	holder.add_child(cam)
	cam.current = true

	var step := _nice_step(half * 2.0 / 10.0)
	# Top view.
	var grid := _grid_top(center, half, step, b.end.y + 1.0)
	holder.add_child(grid)
	cam.size = half * 2.0
	cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(center.x, b.end.y + 500.0, center.z))
	await _save(out, id + "_top")
	grid.queue_free()
	# Side views: height lines every vstep.
	var vstep := _nice_step(b.size.y / 8.0)
	for side: Array in [["side_x", Vector3(0, 0, 1)], ["side_z", Vector3(1, 0, 0)]]:
		var dir: Vector3 = side[1]
		var g := _grid_side(center, half, b.position.y, b.end.y, vstep, dir)
		holder.add_child(g)
		cam.size = maxf(half * 2.0, b.size.y * 1.1)
		var pos := Vector3(center.x, (b.position.y + b.end.y) * 0.5, center.z) + dir * (half * 4.0 + 100.0)
		cam.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP), pos)
		await _save(out, "%s_%s" % [id, side[0]])
		g.queue_free()
	quit()


func _save(out: String, name: String) -> void:
	for i in 12:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])


static func _nice_step(raw: float) -> float:
	var p := pow(10.0, floorf(log(raw) / log(10.0)))
	for m in [1.0, 2.0, 5.0, 10.0]:
		if raw <= m * p:
			return m * p
	return 10.0 * p


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.no_depth_test = true
	m.render_priority = 10
	return m


func _bar(parent: Node3D, from: Vector3, to: Vector3, w: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(w, w, from.distance_to(to))
	mi.mesh = box
	mi.material_override = mat
	mi.global_transform = MeshKit.between(from, to) if is_instance_valid(parent) else Transform3D()
	parent.add_child(mi)
	mi.global_transform = MeshKit.between(from, to)


func _label(parent: Node3D, text: String, at: Vector3, px: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 32
	l.outline_size = 8
	l.no_depth_test = true
	l.render_priority = 11
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = Color(1, 1, 0.6)
	parent.add_child(l)
	l.global_position = at


func _grid_top(c: Vector3, half: float, step: float, y: float) -> Node3D:
	var g := Node3D.new()
	root.add_child(g)
	g.get_parent().remove_child(g)
	var px := half * 2.0 / SIZE.x
	var w := px * 2.0
	var start_x := ceilf((c.x - half) / step) * step
	var start_z := ceilf((c.z - half) / step) * step
	var k := 0
	var x := start_x
	var holder := Node3D.new()
	g.add_child(holder)
	root.add_child(g)
	while x <= c.x + half:
		_bar(holder, Vector3(x, y, c.z - half), Vector3(x, y, c.z + half), w, _mat(GRID_COLORS[k % 2]))
		_label(holder, "x %d" % int(x), Vector3(x, y, c.z - half + px * 30.0), px)
		x += step
		k += 1
	var z := start_z
	while z <= c.z + half:
		_bar(holder, Vector3(c.x - half, y, z), Vector3(c.x + half, y, z), w, _mat(GRID_COLORS[k % 2]))
		_label(holder, "z %d" % int(z), Vector3(c.x - half + px * 60.0, y, z), px)
		z += step
		k += 1
	_label(holder, "grid %s m" % str(step), Vector3(c.x, y, c.z + half - px * 30.0), px * 1.5)
	g.get_parent().remove_child(g)
	return g


func _grid_side(c: Vector3, half: float, y0: float, y1: float, step: float, dir: Vector3) -> Node3D:
	var g := Node3D.new()
	root.add_child(g)
	var across := Vector3(dir.z, 0, -dir.x)  # horizontal axis on screen
	var px := maxf(half * 2.0, (y1 - y0) * 1.1) / SIZE.x
	var front := Vector3(c.x, 0, c.z) + dir * (half * 2.0)
	var y := floorf(y0 / step) * step
	var k := 0
	while y <= y1 + step:
		_bar(g, front - across * half + Vector3(0, y, 0), front + across * half + Vector3(0, y, 0), px * 2.0, _mat(GRID_COLORS[k % 2]))
		_label(g, "y %d" % int(y), front - across * (half - px * 50.0) + Vector3(0, y + px * 14.0, 0), px)
		y += step
		k += 1
	_label(g, "%s   height lines %s m" % ["looking -Z (north)" if dir.z > 0 else "looking -X (west)", str(step)],
			front + Vector3(0, y1 + px * 30.0, 0), px * 1.2)
	g.get_parent().remove_child(g)
	return g
