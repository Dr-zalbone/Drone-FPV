class_name MapDressing
extends RefCounted
## Per-map extras driven by manifest flags (MAP_OVERRIDES in tools/process_models.py):
##   "unshaded": true      photogrammetry already has its lighting baked into
##                         the photos; skip real-time lighting (cheaper, and
##                         it is not lit twice).
##   "surround": "sea"     water / ground plane that fills the empty void
##   "surround": "ground"  around the scanned area out to the horizon.

const WORLD_MASK := 1
const SEA_COLOR := Color(0.13, 0.3, 0.38)
const GROUND_COLOR := Color(0.36, 0.42, 0.3)


## Returns the number of materials switched to unshaded.
## Baked-light models often keep their final colours in the EMISSIVE texture
## with no base colour (e.g. the Cathedral: white base + emission = blown out
## when lit). Those get the emissive texture as their unshaded colour.
static func make_unshaded(map: Node) -> int:
	var cache := {}  # source material -> unshaded copy (keeps sharing intact)
	for node in map.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as BaseMaterial3D
			if src == null:
				continue
			# Base texture only for alpha + emissive colour (e.g. stained glass with
			# a black base): already correct when lit, and unshaded would drop
			# the emission, so leave it.
			if src.albedo_texture != null and src.emission_enabled and src.emission_texture != null:
				continue
			if not cache.has(src):
				var mat := src.duplicate() as BaseMaterial3D
				if mat.albedo_texture == null and mat.emission_enabled and mat.emission_texture != null:
					mat.albedo_texture = mat.emission_texture
					mat.albedo_color = Color(mat.emission.r, mat.emission.g, mat.emission.b, mat.albedo_color.a)
					mat.emission_enabled = false
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				cache[src] = mat
			mi.set_surface_override_material(i, cache[src])
	return cache.size()


## Height for the surround plane: just below the lowest ground found along the
## map's border, so it never pokes through the scanned surface.
static func surround_level(space: PhysicsDirectSpaceState3D, bounds: AABB) -> float:
	var top := bounds.end.y + 10.0
	var bottom := bounds.position.y - 10.0
	var lowest := INF
	var samples := 24
	for i in samples:
		var t := float(i) / samples
		for p: Vector2 in [Vector2(t, 0.03), Vector2(t, 0.97), Vector2(0.03, t), Vector2(0.97, t)]:
			var x := bounds.position.x + bounds.size.x * p.x
			var z := bounds.position.z + bounds.size.z * p.y
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, bottom, z), WORLD_MASK)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				lowest = minf(lowest, (hit.position as Vector3).y)
	if lowest == INF:
		return bounds.position.y
	return lowest - 0.6


static func make_surround(kind: String, level: float, center: Vector3, radius: float) -> Node3D:
	var body := StaticBody3D.new()
	body.name = "Surround"
	body.collision_layer = WORLD_MASK
	body.position = Vector3(center.x, level, center.z)
	# Infinite plane: one cheap shape, and the drone can always land/crash on it.
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * radius * 2.0
	var mi := MeshInstance3D.new()
	mi.name = "SurroundMesh"
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = _sea_material() if kind == "sea" else _ground_material()
	body.add_child(mi)
	return body


static func _detail_noise(frequency: float, as_normal: bool) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.frequency = frequency
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = as_normal
	tex.bump_strength = 4.0
	tex.generate_mipmaps = true
	tex.noise = noise
	return tex


static func _sea_material() -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sea.gdshader")
	mat.set_shader_parameter(&"water_color", SEA_COLOR)
	mat.set_shader_parameter(&"wave_normal", _detail_noise(0.02, true))
	return mat


static func _ground_material() -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/ground.gdshader")
	mat.set_shader_parameter(&"ground_color", GROUND_COLOR)
	mat.set_shader_parameter(&"detail", _detail_noise(0.03, false))
	return mat


## Distance fade of a surround plane (into the sky's far land), matched to the
## depth fog that fades the map itself.
static func set_surround_fade(surround: Node, begin: float, end: float) -> void:
	var mi := surround.get_node_or_null("SurroundMesh") as MeshInstance3D
	if mi and mi.material_override is ShaderMaterial:
		var mat := mi.material_override as ShaderMaterial
		mat.set_shader_parameter(&"fade_begin", begin)
		mat.set_shader_parameter(&"fade_end", end)


## Colours a surround plane fades into: the sky's below-horizon colours.
static func set_surround_sky(surround: Node, haze: Color, land: Color) -> void:
	var mi := surround.get_node_or_null("SurroundMesh") as MeshInstance3D
	if mi and mi.material_override is ShaderMaterial:
		var mat := mi.material_override as ShaderMaterial
		mat.set_shader_parameter(&"haze_color", haze)
		mat.set_shader_parameter(&"land_color", land)
