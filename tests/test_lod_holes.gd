extends SceneTree
## LOD meshes must not tear holes in the terrain: for every map chunk, the
## total length of open edges (edges with one triangle, vertices welded by
## position) in LOD1/LOD2 may not grow much past LOD0's. Collapse decimation
## of unwelded photogrammetry used to multiply it ("swiss cheese" on Quest).
##   godot --headless --path . --script res://tests/test_lod_holes.gd [-- map_id]

## Allowed open-edge length of an LOD relative to LOD0 (whole map).
const MAX_GROWTH := 1.25

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _run() -> void:
	await process_frame
	var game: Node = root.get_node("Game")
	var only: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else ""
	for m: Dictionary in game.maps:
		if m.get("scene", "") == "" or (only != "" and m.id != only):
			continue
		if not m.get("lods", true):
			continue
		var map: Node3D = (load(m.scene) as PackedScene).instantiate()
		var per_level := {}  # level -> open edge length
		for node in map.find_children("*_lod*", "MeshInstance3D", true, false):
			var parsed := MapLod.parse_name(String(node.name))
			if parsed[1] < 0:
				continue
			per_level[parsed[1]] = per_level.get(parsed[1], 0.0) + open_edge_length((node as MeshInstance3D).mesh)
		var base: float = per_level.get(0, 0.0)
		for level: int in [1, 2]:
			if not per_level.has(level) or base <= 0.0:
				continue
			var growth: float = per_level[level] / base
			print("%s LOD%d open edges x%.2f of LOD0" % [m.id, level, growth])
			check(growth <= MAX_GROWTH, "%s LOD%d open edges x%.2f (max %.2f)" % [m.id, level, growth, MAX_GROWTH])
		map.free()
	print("test_lod_holes: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## Total length of edges used by exactly one triangle, with vertices welded by
## quantised position (so UV / normal splits do not count as holes).
static func open_edge_length(mesh: Mesh) -> float:
	if mesh == null:
		return 0.0
	var aabb := mesh.get_aabb()
	var q := maxf(aabb.size.length() * 1e-5, 1e-6)
	var ids := {}
	var points: Array[Vector3] = []
	var edges := {}
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if index.is_empty():
			index.resize(verts.size())
			for i in verts.size():
				index[i] = i
		var remap := PackedInt32Array()
		remap.resize(verts.size())
		for i in verts.size():
			var v := verts[i]
			var key := Vector3i(roundi(v.x / q), roundi(v.y / q), roundi(v.z / q))
			if not ids.has(key):
				ids[key] = points.size()
				points.append(v)
			remap[i] = ids[key]
		for t in range(0, index.size() - 2, 3):
			var a := remap[index[t]]
			var b := remap[index[t + 1]]
			var c := remap[index[t + 2]]
			if a == b or b == c or a == c:
				continue
			for e: Vector2i in [Vector2i(mini(a, b), maxi(a, b)), Vector2i(mini(b, c), maxi(b, c)), Vector2i(mini(a, c), maxi(a, c))]:
				edges[e] = edges.get(e, 0) + 1
	var total := 0.0
	for e: Vector2i in edges:
		if edges[e] == 1:
			total += points[e.x].distance_to(points[e.y])
	return total
