class_name DroneVisual
extends RefCounted
## Builds a drone's visual: the imported model when assets/drones/<id>.glb
## exists, otherwise a detailed procedural model (MeshKit) sized from the
## real aircraft:
##   DJI Mini 5 Pro: unfolded 304 x 380 x 91 mm with props, 249.9 g, 6" 2-blade props.
##   DJI FPV:        255 x 312 x 127 mm with props, 245 mm diagonal, 795 g, 5.3" 3-blade props.
##   DJI FlyCart 30: 2800 x 3085 x 947 mm unfolded, 2200 mm wheelbase, coaxial
##                   octocopter with 54" props, 65 kg with two batteries.
## Parts are merged per material, so each drone is ~8 draw calls plus props.

const PROP_META := "is_prop"
const BLUR_META := "blur_materials"

const BLADE_ALPHA := 0.95
const DISC_ALPHA := 0.32


static func build(spec: DroneSpec) -> Node3D:
	var root: Node3D
	if spec.model_path != "":
		root = _load_model(spec)
	if root == null:
		match spec.id:
			&"mini5pro":
				root = _mini(spec)
			&"dji_fpv":
				root = _fpv(spec)
			&"flycart":
				root = _flycart(spec)
			_:
				root = _mini(spec)
	root.name = "Visual"
	_set_layer(root, 1 << 1)
	return root


static func find_props(root: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in root.find_children("*", "Node3D", true, false):
		if node.has_meta(PROP_META) or String(node.name).to_lower().begins_with("prop"):
			out.append(node)
	return out


## Spinning props: fade the blades out and the blur disc in (0 = stopped,
## 1 = full speed). Works on procedural models only (others have no meta).
static func set_prop_blur(root: Node, amount: float) -> void:
	if root == null or not root.has_meta(BLUR_META):
		return
	var mats: Array = root.get_meta(BLUR_META)
	var a := clampf(amount, 0.0, 1.0)
	var blade := mats[0] as StandardMaterial3D
	var disc := mats[1] as StandardMaterial3D
	blade.albedo_color.a = lerpf(BLADE_ALPHA, 0.18, a)
	disc.albedo_color.a = DISC_ALPHA * a


# --------------------------------------------------------------------------
# Imported models
# --------------------------------------------------------------------------
static func _load_model(spec: DroneSpec) -> Node3D:
	var packed := load(spec.model_path) as PackedScene
	if packed == null:
		return null
	var model := packed.instantiate() as Node3D
	var holder := Node3D.new()
	holder.add_child(model)
	# Auto-scale so the model's largest horizontal extent matches the real span.
	var aabb := _combined_aabb(model)
	var extent := maxf(aabb.size.x, aabb.size.z)
	if extent > 0.0001:
		var s := spec.span / extent
		model.scale = Vector3.ONE * s
		model.position = -aabb.get_center() * s
	return holder


static func _combined_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for node in root.find_children("*", "VisualInstance3D", true, false):
		var vi := node as VisualInstance3D
		var xf := _relative_transform(root, vi)
		var box := xf * vi.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


static func _relative_transform(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


static func _set_layer(root: Node, layer: int) -> void:
	for node in root.find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = layer
	if root is VisualInstance3D:
		(root as VisualInstance3D).layers = layer


# --------------------------------------------------------------------------
# Materials
# --------------------------------------------------------------------------
static func _mat(color: Color, roughness := 0.55, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func _glow(color: Color, energy := 2.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


static func _glass() -> StandardMaterial3D:
	var m := _mat(Color(0.02, 0.025, 0.04), 0.08, 0.6)
	m.rim_enabled = true
	m.rim = 0.5
	return m


static func _prop_materials(color: Color) -> Array[StandardMaterial3D]:
	var blade := _mat(Color(color, BLADE_ALPHA), 0.45)
	blade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blade.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := StandardMaterial3D.new()
	disc.albedo_color = Color(color.lightened(0.25), 0.0)
	disc.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc.albedo_texture = _disc_texture()
	return [blade, disc]


static var _disc_tex: ImageTexture


## Radial gradient for the motion-blur disc: faint centre, denser ring
## near the tips (where blades sweep the most area), soft outer edge.
static func _disc_texture() -> ImageTexture:
	if _disc_tex:
		return _disc_tex
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - size * 0.5, y + 0.5 - size * 0.5).length() / (size * 0.5)
			var a := 0.0
			if d < 1.0:
				a = smoothstep(0.1, 0.75, d) * (1.0 - smoothstep(0.9, 1.0, d)) * 0.8 + 0.15
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_disc_tex = ImageTexture.create_from_image(img)
	return _disc_tex


## A spinning prop node at `pos`: blades + blur disc + hub.
static func _prop(root: Node3D, name: String, pos: Vector3, radius: float, blades: int,
		chord: float, cw: bool, mats: Array[StandardMaterial3D], hub_mat: Material,
		tip_mat: Material = null) -> void:
	var prop := Node3D.new()
	prop.name = name
	prop.position = pos
	prop.set_meta(PROP_META, true)
	prop.set_meta("cw", cw)
	var batch := MeshKit.Batch.new()
	batch.material("blades", mats[0])
	batch.material("hub", hub_mat)
	var blade := MeshKit.blade(radius, chord, radius * 0.12, not cw)
	for b in blades:
		batch.add("blades", blade, Transform3D(Basis(Vector3.UP, TAU * b / blades), Vector3.ZERO))
		if tip_mat:
			batch.material("tips", tip_mat)
			var tip := MeshKit.box(Vector3(radius * 0.08, chord * 0.04, chord * 0.32))
			batch.add("tips", tip, Transform3D(Basis(Vector3.UP, TAU * b / blades), Vector3(radius * 0.93, 0, 0)))
	batch.add("hub", MeshKit.cylinder(radius * 0.09, radius * 0.11, chord * 0.5), MeshKit.at(Vector3(0, chord * 0.1, 0)))
	batch.build(prop)
	var disc := MeshInstance3D.new()
	disc.name = "BlurDisc"
	var quad := PlaneMesh.new()
	quad.size = Vector2(radius * 2.0, radius * 2.0)
	disc.mesh = quad
	disc.material_override = mats[1]
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	prop.add_child(disc)
	root.add_child(prop)


# --------------------------------------------------------------------------
# DJI Mini 5 Pro: light-grey teardrop body, big 1" gimbal camera on the
# nose, front arms fold out from the top deck and rear arms from the belly.
# --------------------------------------------------------------------------
static func _mini(spec: DroneSpec) -> Node3D:
	var root := Node3D.new()
	var b := MeshKit.Batch.new()
	var grey := spec.body_color
	b.material("shell", _mat(grey, 0.42))
	b.material("deck", _mat(grey.lightened(0.12), 0.35))
	b.material("dark", _mat(Color(0.1, 0.1, 0.11), 0.6))
	b.material("metal", _mat(Color(0.55, 0.56, 0.6), 0.3, 0.8))
	b.material("glass", _glass())
	b.material("led_front", _glow(Color(0.2, 1.0, 0.35)))
	b.material("led_rear", _glow(Color(1.0, 0.12, 0.1)))

	# Body: tapered pod, nose low and narrow, battery at the back.
	var body_c := Vector3(0, 0.004, 0.006)
	b.add("shell", MeshKit.blob(Vector3(0.078, 0.056, 0.158), 2.6, 0.72, 0.9, -0.15, 0.85), MeshKit.at(body_c))
	b.add("deck", MeshKit.blob(Vector3(0.062, 0.016, 0.11), 3.0, 0.8, 0.9), MeshKit.at(body_c + Vector3(0, 0.026, 0.012)))
	# Battery seam + rear status LED.
	b.add("dark", MeshKit.box(Vector3(0.07, 0.003, 0.003)), MeshKit.at(body_c + Vector3(0, 0.012, 0.042)))
	b.add("led_rear", MeshKit.box(Vector3(0.012, 0.004, 0.002)), MeshKit.at(body_c + Vector3(0, 0.006, 0.085)))
	# Forward and rear vision sensors (paired black lenses).
	for side in [-1.0, 1.0]:
		b.add("glass", MeshKit.cylinder(0.0055, 0.0055, 0.004, 12),
				MeshKit.at(body_c + Vector3(side * 0.016, 0.018, -0.068), Vector3(90 - 20, 0, 0)))
		b.add("glass", MeshKit.cylinder(0.004, 0.004, 0.003, 10),
				MeshKit.at(body_c + Vector3(side * 0.014, 0.012, 0.083), Vector3(90, 0, 0)))
	# Top-down sensor and the belly ToF window.
	b.add("glass", MeshKit.blob(Vector3(0.018, 0.004, 0.01), 2.5), MeshKit.at(body_c + Vector3(0, 0.035, -0.035)))
	b.add("glass", MeshKit.blob(Vector3(0.022, 0.004, 0.014), 2.5), MeshKit.at(body_c + Vector3(0, -0.023, -0.005)))

	# Gimbal: yoke under the nose holding a rounded camera with a big lens.
	var cam_c := Vector3(0, -0.006, -0.082)
	b.add("dark", MeshKit.blob(Vector3(0.026, 0.014, 0.016), 2.5), MeshKit.at(cam_c + Vector3(0, 0.014, 0.01)))
	for side in [-1.0, 1.0]:
		b.add("dark", MeshKit.box(Vector3(0.004, 0.026, 0.012)), MeshKit.at(cam_c + Vector3(side * 0.019, 0.004, 0.004)))
	b.add("shell", MeshKit.blob(Vector3(0.032, 0.03, 0.028), 3.2), MeshKit.at(cam_c))
	b.add("metal", MeshKit.cylinder(0.0115, 0.0115, 0.004, 20), MeshKit.at(cam_c + Vector3(0, 0, -0.0145), Vector3(90, 0, 0)))
	b.add("glass", MeshKit.cylinder(0.0095, 0.0095, 0.003, 20), MeshKit.at(cam_c + Vector3(0, 0, -0.017), Vector3(90, 0, 0)))

	# Arms + motors. Front pair high, rear pair low (they fold over each other).
	var motors := [
		[Vector3(-0.111, 0.014, -0.074), Vector3(-0.026, 0.014, -0.045), true, true],
		[Vector3(0.111, 0.014, -0.074), Vector3(0.026, 0.014, -0.045), false, true],
		[Vector3(-0.111, -0.002, 0.074), Vector3(-0.024, -0.012, 0.05), false, false],
		[Vector3(0.111, -0.002, 0.074), Vector3(0.024, -0.012, 0.05), true, false],
	]
	var pm := _prop_materials(Color(0.12, 0.12, 0.13))
	var i := 0
	for m: Array in motors:
		var tip: Vector3 = m[0]
		var base: Vector3 = m[1]
		var front: bool = m[3]
		var arm := MeshKit.blob(Vector3(0.013, 0.01, (tip - base).length() + 0.012), 3.0, 0.85, 1.0)
		b.add("shell", arm, MeshKit.between(base, tip))
		b.add("dark", MeshKit.cylinder(0.0115, 0.0125, 0.012, 16), MeshKit.at(tip + Vector3(0, 0.008, 0)))
		b.add("metal", MeshKit.cylinder(0.0105, 0.0115, 0.004, 16), MeshKit.at(tip + Vector3(0, 0.0155, 0)))
		if front:
			# Fold-down leg with the front LED under each front motor.
			b.add("shell", MeshKit.blob(Vector3(0.008, 0.03, 0.01), 2.6), MeshKit.at(tip + Vector3(0, -0.012, 0.002)))
			b.add("led_front", MeshKit.sphere(0.0035, 8), MeshKit.at(tip + Vector3(0, -0.027, -0.004)))
		else:
			b.add("led_rear", MeshKit.sphere(0.003, 8), MeshKit.at(tip + Vector3(0, -0.006, 0.006)))
		_prop(root, "Prop%d" % i, tip + Vector3(0, 0.021, 0), 0.076, 2, 0.017, m[2], pm, b._mats["dark"])
		i += 1
	# Rear feet under the belly.
	for side in [-1.0, 1.0]:
		b.add("dark", MeshKit.blob(Vector3(0.008, 0.014, 0.02), 2.4), MeshKit.at(body_c + Vector3(side * 0.02, -0.026, 0.05)))
	b.build(root)
	root.set_meta(BLUR_META, pm)
	return root


# --------------------------------------------------------------------------
# DJI FPV: dark angular shell, top-loading battery, single-axis camera on
# the nose, arm LED strips and landing legs under all four motors.
# --------------------------------------------------------------------------
static func _fpv(spec: DroneSpec) -> Node3D:
	var root := Node3D.new()
	var b := MeshKit.Batch.new()
	var dark := spec.body_color
	b.material("shell", _mat(dark, 0.4, 0.1))
	b.material("panel", _mat(Color(0.32, 0.33, 0.35), 0.5))
	b.material("battery", _mat(Color(0.42, 0.43, 0.45), 0.45))
	b.material("black", _mat(Color(0.04, 0.04, 0.045), 0.7))
	b.material("metal", _mat(Color(0.5, 0.5, 0.55), 0.3, 0.85))
	b.material("glass", _glass())
	b.material("accent", _glow(Color(1.0, 0.32, 0.08), 1.6))
	b.material("led_front", _glow(Color(0.2, 1.0, 0.35)))
	b.material("led_rear", _glow(Color(1.0, 0.12, 0.1)))

	var c := Vector3(0, 0.005, 0.005)
	# Main fuselage: low wedge, nose dips forward.
	b.add("shell", MeshKit.blob(Vector3(0.082, 0.05, 0.18), 3.4, 0.62, 0.85, -0.25, 0.7), MeshKit.at(c))
	# Top cowl and side panels.
	b.add("panel", MeshKit.blob(Vector3(0.06, 0.02, 0.08), 3.2, 0.7, 1.0, -0.2), MeshKit.at(c + Vector3(0, 0.024, -0.04)))
	# Battery slides in from the back, sitting on top of the rear half.
	b.add("battery", MeshKit.blob(Vector3(0.064, 0.036, 0.1), 3.6, 0.95, 0.85), MeshKit.at(c + Vector3(0, 0.03, 0.045)))
	b.add("black", MeshKit.box(Vector3(0.05, 0.004, 0.012)), MeshKit.at(c + Vector3(0, 0.049, 0.07)))
	b.add("accent", MeshKit.box(Vector3(0.066, 0.003, 0.003)), MeshKit.at(c + Vector3(0, 0.03, -0.004)))
	b.add("led_rear", MeshKit.box(Vector3(0.03, 0.006, 0.002)), MeshKit.at(c + Vector3(0, 0.018, 0.096)))
	# Belly vision sensors + auxiliary light.
	for side in [-1.0, 1.0]:
		b.add("glass", MeshKit.cylinder(0.005, 0.005, 0.003, 10), MeshKit.at(c + Vector3(side * 0.018, -0.019, -0.02)))
	b.add("accent", MeshKit.box(Vector3(0.014, 0.002, 0.006)), MeshKit.at(c + Vector3(0, -0.019, 0.02)))
	# Nose camera: single-axis gimbal between two guards.
	var cam := Vector3(0, 0.004, -0.098)
	for side in [-1.0, 1.0]:
		b.add("shell", MeshKit.blob(Vector3(0.008, 0.03, 0.03), 2.8), MeshKit.at(cam + Vector3(side * 0.021, 0, 0.004)))
	b.add("black", MeshKit.blob(Vector3(0.032, 0.026, 0.028), 3.0), MeshKit.at(cam, Vector3(spec.camera_tilt_deg, 0, 0)))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(spec.camera_tilt_deg))
	b.add("metal", MeshKit.cylinder(0.0105, 0.0105, 0.004, 20),
			Transform3D(tilt * Basis(Vector3.RIGHT, PI / 2), cam + tilt * Vector3(0, 0, -0.0145)))
	b.add("glass", MeshKit.cylinder(0.0085, 0.0085, 0.003, 20),
			Transform3D(tilt * Basis(Vector3.RIGHT, PI / 2), cam + tilt * Vector3(0, 0, -0.017)))
	# Front and rear antennas pointing down/back.
	for side in [-1.0, 1.0]:
		b.add("black", MeshKit.box(Vector3(0.004, 0.004, 0.04)), MeshKit.at(c + Vector3(side * 0.03, -0.01, 0.1), Vector3(-25, 0, 0)))

	var pm := _prop_materials(Color(0.08, 0.08, 0.09))
	var motors := [
		[Vector3(-0.094, 0.012, -0.066), true, true],
		[Vector3(0.094, 0.012, -0.066), false, true],
		[Vector3(-0.088, 0.012, 0.068), false, false],
		[Vector3(0.088, 0.012, 0.068), true, false],
	]
	var i := 0
	for m: Array in motors:
		var tip: Vector3 = m[0]
		var front: bool = m[2]
		var base := Vector3(signf(tip.x) * 0.03, 0.0, tip.z * 0.45)
		var arm_len := (tip - base).length()
		# Thick tapered arm with an LED strip on top.
		b.add("shell", MeshKit.blob(Vector3(0.022, 0.016, arm_len + 0.02), 3.2, 0.8, 1.0), MeshKit.between(base, tip - Vector3(0, 0.002, 0)))
		var strip := MeshKit.between(base.lerp(tip, 0.25) + Vector3(0, 0.008, 0), base.lerp(tip, 0.8) + Vector3(0, 0.007, 0))
		b.add("led_front" if front else "led_rear", MeshKit.box(Vector3(0.004, 0.002, arm_len * 0.55)), strip)
		# Motor pod, bell and landing leg.
		b.add("shell", MeshKit.cylinder(0.016, 0.018, 0.012, 18), MeshKit.at(tip))
		b.add("black", MeshKit.cylinder(0.0145, 0.0155, 0.014, 18), MeshKit.at(tip + Vector3(0, 0.013, 0)))
		b.add("metal", MeshKit.cylinder(0.006, 0.006, 0.004, 10), MeshKit.at(tip + Vector3(0, 0.022, 0)))
		b.add("shell", MeshKit.blob(Vector3(0.01, 0.06, 0.016), 2.6, 1.0, 1.0, 0.0, 1.0), MeshKit.at(tip + Vector3(0, -0.035, 0.002), Vector3(0, 0, signf(tip.x) * -8)))
		b.add("black", MeshKit.sphere(0.0065, 8), MeshKit.at(tip + Vector3(signf(tip.x) * 0.004, -0.064, 0.002)))
		_prop(root, "Prop%d" % i, tip + Vector3(0, 0.027, 0), 0.067, 3, 0.019, m[1], pm, b._mats["black"])
		i += 1
	b.build(root)
	root.set_meta(BLUR_META, pm)
	return root


# --------------------------------------------------------------------------
# DJI FlyCart 30: white fuselage with two DB2000 batteries on top, radar
# pods front and rear, four carbon arms with coaxial motors and 54" props,
# splayed landing legs and the 70 L cargo case underneath.
# --------------------------------------------------------------------------
static func _flycart(spec: DroneSpec) -> Node3D:
	var root := Node3D.new()
	var b := MeshKit.Batch.new()
	b.material("shell", _mat(spec.body_color, 0.4))
	b.material("grey", _mat(Color(0.5, 0.51, 0.53), 0.5))
	b.material("carbon", _mat(Color(0.07, 0.07, 0.08), 0.35, 0.3))
	b.material("metal", _mat(Color(0.55, 0.56, 0.6), 0.3, 0.85))
	b.material("glass", _glass())
	b.material("cargo", _mat(Color(0.93, 0.93, 0.9), 0.75))
	b.material("orange", _mat(Color(1.0, 0.48, 0.08), 0.5))
	b.material("led_front", _glow(Color(0.2, 1.0, 0.35), 3.0))
	b.material("led_rear", _glow(Color(1.0, 0.12, 0.1), 3.0))

	var half_h := spec.body_size.y * 0.5
	var floor_y := -half_h
	var c := Vector3(0, floor_y + 0.62, 0)
	# Fuselage and the two batteries side by side on top.
	b.add("shell", MeshKit.blob(Vector3(0.62, 0.3, 0.86), 3.2, 0.82, 0.9, 0.0, 0.8), MeshKit.at(c))
	b.add("grey", MeshKit.blob(Vector3(0.56, 0.05, 0.7), 4.0), MeshKit.at(c + Vector3(0, -0.13, 0)))
	for side in [-1.0, 1.0]:
		var bat := c + Vector3(side * 0.13, 0.2, 0.02)
		b.add("carbon", MeshKit.blob(Vector3(0.22, 0.13, 0.44), 4.0), MeshKit.at(bat))
		b.add("grey", MeshKit.box(Vector3(0.12, 0.025, 0.03)), MeshKit.at(bat + Vector3(0, 0.075, -0.12)))
		b.add("orange", MeshKit.box(Vector3(0.18, 0.012, 0.012)), MeshKit.at(bat + Vector3(0, 0.068, 0.2)))
	# Phased-array radar pods (front and rear) and the FPV camera ball.
	b.add("grey", MeshKit.blob(Vector3(0.2, 0.1, 0.08), 3.0), MeshKit.at(c + Vector3(0, 0.07, -0.45), Vector3(15, 0, 0)))
	b.add("grey", MeshKit.blob(Vector3(0.2, 0.1, 0.08), 3.0), MeshKit.at(c + Vector3(0, 0.07, 0.45), Vector3(-15, 0, 0)))
	b.add("carbon", MeshKit.sphere(0.065, 16), MeshKit.at(c + Vector3(0, -0.12, -0.38)))
	b.add("glass", MeshKit.cylinder(0.03, 0.03, 0.012, 16), MeshKit.at(c + Vector3(0, -0.12, -0.442), Vector3(90, 0, 0)))
	b.add("led_front", MeshKit.box(Vector3(0.16, 0.012, 0.01)), MeshKit.at(c + Vector3(0, 0.0, -0.435)))
	b.add("led_rear", MeshKit.box(Vector3(0.16, 0.012, 0.01)), MeshKit.at(c + Vector3(0, 0.0, 0.435)))

	# Arms (2200 mm wheelbase) with coaxial motors and orange-tipped props.
	var arm_r := 1.1
	var pm := _prop_materials(Color(0.1, 0.1, 0.11))
	var tip_mat: Material = b._mats["orange"]
	var i := 0
	for a in 4:
		var angle := PI / 4.0 + a * TAU / 4.0
		var dir := Vector3(sin(angle), 0, -cos(angle))
		var base := c + dir * 0.3 + Vector3(0, 0.05, 0)
		var tip := c + dir * arm_r + Vector3(0, 0.08, 0)
		b.add("carbon", MeshKit.cylinder(0.04, 0.04, (tip - base).length(), 14),
				Transform3D(MeshKit.between(base, tip).basis * Basis(Vector3.RIGHT, PI / 2), (base + tip) * 0.5))
		# Folding joint + motor mount.
		b.add("shell", MeshKit.blob(Vector3(0.12, 0.11, 0.16), 3.0), MeshKit.between(base, tip).translated_local(Vector3(0, 0, -0.12)))
		b.add("grey", MeshKit.blob(Vector3(0.12, 0.34, 0.12), 3.0), MeshKit.at(tip))
		for layer in 2:
			var y := 0.21 if layer == 0 else -0.21
			b.add("carbon", MeshKit.cylinder(0.095, 0.1, 0.09, 20), MeshKit.at(tip + Vector3(0, y * 0.7, 0)))
			_prop(root, "Prop%d_%d" % [a, layer], tip + Vector3(0, y, 0), 0.686, 2, 0.11,
					(a + layer) % 2 == 0, pm, b._mats["carbon"], tip_mat)
			i += 1
		var front := dir.z < 0.0
		b.add("led_front" if front else "led_rear", MeshKit.sphere(0.03, 10), MeshKit.at(tip + Vector3(0, -0.32, 0)))

	# Landing legs: four splayed struts down to the floor, with feet.
	for a in 4:
		var angle := PI / 4.0 + a * TAU / 4.0
		var dir := Vector3(sin(angle), 0, -cos(angle))
		var top := c + dir * 0.28 + Vector3(0, -0.1, 0)
		var foot := Vector3(dir.x * 0.62, floor_y + 0.03, dir.z * 0.62)
		b.add("grey", MeshKit.cylinder(0.025, 0.025, (foot - top).length(), 10),
				Transform3D(MeshKit.between(top, foot).basis * Basis(Vector3.RIGHT, PI / 2), (top + foot) * 0.5))
		b.add("carbon", MeshKit.blob(Vector3(0.09, 0.05, 0.09), 2.4), MeshKit.at(foot))
	# Cargo case slung under the fuselage, with latches and a hazard stripe.
	var case_c := Vector3(0, floor_y + 0.3, 0)
	b.add("cargo", MeshKit.blob(Vector3(0.5, 0.36, 0.64), 5.0), MeshKit.at(case_c))
	b.add("orange", MeshKit.box(Vector3(0.505, 0.04, 0.645)), MeshKit.at(case_c + Vector3(0, 0.1, 0)))
	for side in [-1.0, 1.0]:
		b.add("grey", MeshKit.box(Vector3(0.06, 0.06, 0.02)), MeshKit.at(case_c + Vector3(side * 0.14, 0.05, -0.325)))
	b.add("grey", MeshKit.box(Vector3(0.04, 0.12, 0.04)), MeshKit.at(case_c + Vector3(0, 0.22, 0)))
	b.build(root)
	root.set_meta(BLUR_META, pm)
	return root
