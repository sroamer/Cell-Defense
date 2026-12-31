extends SceneTree

const OUTPUT := "res://art/models/"


func _initialize() -> void:
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if err != OK:
		push_error("Could not create model directory: " + error_string(err))
		quit(1)
		return
	var models := [
		["build_pad", _pad], ["phagocyte", _phagocyte],
		["laser", _turret.bind(false)], ["freeze", _turret.bind(true)],
		["virus", _virus.bind(Color(0.94, 0.045, 0.12))],
		["bacteria", _virus.bind(Color(0.72, 0.12, 0.9))],
		["gem", _gem], ["muscle", _muscle]
	]
	for model in models:
		err = _save(model[0], model[1].call())
		if err != OK:
			quit(1)
			return
	print("Generated Godot model scenes in ", OUTPUT)
	quit()


func _save(name: String, root: Node3D) -> Error:
	_set_owners(root, root)
	var scene := PackedScene.new()
	var err := scene.pack(root)
	if err != OK:
		push_error("Could not pack %s: %s" % [name, error_string(err)])
	else:
		err = ResourceSaver.save(scene, OUTPUT + name + ".tscn")
		if err != OK:
			push_error("Could not save %s: %s" % [name, error_string(err)])
	root.free()
	return err


func _set_owners(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		_set_owners(child, root)


func _mat(color: Color, metallic := 0.0, emission := 0.0, roughness := 0.28) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = emission
	return mat


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, node_name := "") -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	if not node_name.is_empty():
		instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, node_name := "") -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return _mesh(parent, shape, pos, mat, node_name)


func _ball(parent: Node3D, radius: float, pos: Vector3, mat: Material, node_name := "") -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 32
	shape.rings = 16
	return _mesh(parent, shape, pos, mat, node_name)


func _cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, sides := 24) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = sides
	return _mesh(parent, shape, pos, mat)


func _ring(parent: Node3D, radius: float, thickness: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var shape := TorusMesh.new()
	shape.inner_radius = radius - thickness
	shape.outer_radius = radius
	shape.rings = 32
	shape.ring_segments = 8
	return _mesh(parent, shape, pos, mat)


func _rod(parent: Node3D, start: Vector3, end: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var direction := end - start
	var rod := _cylinder(parent, radius, direction.length(), (start + end) * 0.5, mat, 12)
	rod.quaternion = Quaternion(Vector3.UP, direction.normalized())
	return rod


func _pad() -> Node3D:
	var root := Node3D.new()
	root.name = "BuildPadModel"
	var rim := _mat(Color(0.8, 0.67, 1.0), 0.3, 0.35)
	var panel := _mat(Color(0.57, 0.27, 0.58), 0.15, 0.25)
	var pale := _mat(Color(1.0, 0.74, 1.0), 0.05, 0.8)
	_box(root, Vector3(1.04, 0.12, 0.83), Vector3.ZERO, _mat(Color(0.3, 0.15, 0.28), 0.35))
	_box(root, Vector3(1.0, 0.045, 0.79), Vector3(0, 0.075, 0), rim)
	_box(root, Vector3(0.91, 0.045, 0.7), Vector3(0, 0.105, 0), panel, "Panel")
	var plus := Node3D.new()
	plus.name = "Plus"
	root.add_child(plus)
	_box(plus, Vector3(0.28, 0.026, 0.075), Vector3(0, 0.14, 0), pale)
	_box(plus, Vector3(0.075, 0.026, 0.28), Vector3(0, 0.14, 0), pale)
	for x in [-0.43, 0.43]:
		for z in [-0.32, 0.32]:
			_ball(root, 0.022, Vector3(x, 0.14, z), pale)
	return root


func _base(root: Node3D) -> void:
	var dark := _mat(Color(0.045, 0.09, 0.15), 0.65)
	var steel := _mat(Color(0.23, 0.36, 0.45), 0.8)
	var bright := _mat(Color(0.32, 0.82, 1.0), 0.3, 0.9)
	_cylinder(root, 0.49, 0.15, Vector3(0, 0.08, 0), dark, 8)
	_cylinder(root, 0.43, 0.12, Vector3(0, 0.19, 0), steel, 8)
	_ring(root, 0.43, 0.04, Vector3(0, 0.255, 0), bright)
	_cylinder(root, 0.3, 0.16, Vector3(0, 0.31, 0), dark, 12)
	for a in range(4):
		var angle := TAU * float(a) / 4.0
		_ball(root, 0.045, Vector3(cos(angle) * 0.38, 0.27, sin(angle) * 0.38), bright)


func _phagocyte() -> Node3D:
	var root := Node3D.new()
	root.name = "PhagocyteModel"
	_base(root)
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	root.add_child(pivot)
	var blue := _mat(Color(0.12, 0.54, 0.95), 0.12, 0.25, 0.16)
	var shell := _mat(Color(0.36, 0.79, 1.0, 0.25), 0.05, 0.18, 0.12)
	var dark := _mat(Color(0.015, 0.055, 0.13), 0.15)
	var shine := _mat(Color(0.85, 0.98, 1.0), 0.0, 0.5)
	var face := _ball(pivot, 0.37, Vector3(0, 0.74, 0), blue)
	face.scale = Vector3(1.0, 0.95, 1.0)
	_ball(pivot, 0.42, Vector3(0, 0.74, 0), shell)
	_ring(pivot, 0.43, 0.025, Vector3(0, 0.74, 0), _mat(Color(0.46, 0.9, 1.0), 0.0, 0.6))
	for side in [-1.0, 1.0]:
		_ball(pivot, 0.09, Vector3(side * 0.4, 0.66, 0.02), blue)
		_ball(pivot, 0.09, Vector3(side * 0.15, 0.78, 0.32), shine)
		_ball(pivot, 0.057, Vector3(side * 0.15, 0.78, 0.39), dark)
		_ball(pivot, 0.019, Vector3(side * 0.13, 0.8, 0.44), shine)
	_ball(pivot, 0.07, Vector3(0, 0.64, 0.36), dark).scale = Vector3(1.4, 0.55, 0.4)
	_ball(pivot, 0.065, Vector3(-0.2, 0.96, 0.25), shine).scale = Vector3(1.5, 0.65, 0.35)
	return root


func _turret(is_freeze: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "FreezeModel" if is_freeze else "LaserModel"
	_base(root)
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	root.add_child(pivot)
	var steel := _mat(Color(0.25, 0.39, 0.49), 0.85)
	var dark := _mat(Color(0.05, 0.09, 0.14), 0.75)
	var accent := _mat(Color(0.25, 0.85, 1.0) if is_freeze else Color(1.0, 0.65, 0.13), 0.25, 1.2)
	var blue := _mat(Color(0.15, 0.72, 1.0), 0.25, 0.9)
	_box(pivot, Vector3(0.56, 0.4, 0.5), Vector3(0, 0.59, 0), steel)
	_box(pivot, Vector3(0.43, 0.1, 0.53), Vector3(0, 0.83, 0), dark)
	for z in [-0.255, 0.255]:
		_box(pivot, Vector3(0.32, 0.18, 0.035), Vector3(-0.05, 0.61, z), dark)
		_box(pivot, Vector3(0.14, 0.08, 0.04), Vector3(-0.05, 0.62, z * 1.1), blue)
	var sleeve := _cylinder(pivot, 0.16, 0.58, Vector3(0.4, 0.65, 0), dark)
	sleeve.rotation.z = PI / 2.0
	var barrel := _cylinder(pivot, 0.11, 0.58, Vector3(0.55, 0.65, 0), steel)
	barrel.rotation.z = PI / 2.0
	var muzzle := _cylinder(pivot, 0.15, 0.11, Vector3(0.84, 0.65, 0), accent)
	muzzle.rotation.z = PI / 2.0
	var muzzle_inner := _cylinder(pivot, 0.07, 0.12, Vector3(0.9, 0.65, 0), dark)
	muzzle_inner.rotation.z = PI / 2.0
	_ball(pivot, 0.11, Vector3(-0.12, 0.9, 0), blue)
	if is_freeze:
		for i in range(6):
			var angle := TAU * float(i) / 6.0
			_rod(pivot, Vector3(0, 1.02, 0), Vector3(cos(angle) * 0.27, 1.02, sin(angle) * 0.27), 0.025, accent)
		_ball(pivot, 0.08, Vector3(0, 1.02, 0), accent)
	return root


func _virus(color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "VirusModel"
	var body := _mat(color, 0.15, 0.2, 0.22)
	var tip := _mat(color.lightened(0.28), 0.1, 0.35)
	var black := _mat(Color(0.09, 0.015, 0.04))
	var white := _mat(Color(1, 0.88, 0.85), 0.0, 0.3)
	_ball(root, 0.31, Vector3.ZERO, body)
	for i in range(18):
		var y := 1.0 - 2.0 * (float(i) + 0.5) / 18.0
		var radius := sqrt(1.0 - y * y)
		var a := float(i) * 2.399963
		var dir := Vector3(cos(a) * radius, y, sin(a) * radius)
		_rod(root, dir * 0.27, dir * 0.43, 0.035, body)
		_ball(root, 0.075, dir * 0.43, tip)
	for side in [-1.0, 1.0]:
		_ball(root, 0.08, Vector3(side * 0.13, 0.08, 0.27), white)
		_ball(root, 0.045, Vector3(side * 0.13, 0.08, 0.337), black)
		var brow := _box(root, Vector3(0.14, 0.04, 0.035), Vector3(side * 0.13, 0.18, 0.3), black)
		brow.rotation.z = -side * 0.25
	_ball(root, 0.09, Vector3(0, -0.1, 0.29), black).scale = Vector3(1.5, 0.55, 0.35)
	return root


func _gem() -> Node3D:
	var root := Node3D.new()
	root.name = "GemModel"
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points: Array[Vector3] = []
	for i in range(6):
		var angle := TAU * float(i) / 6.0
		points.append(Vector3(cos(angle) * 0.34, 0, sin(angle) * 0.34))
	for i in range(6):
		for tip in [Vector3(0, 0.42, 0), Vector3(0, -0.42, 0)]:
			var a := points[i]
			var b := points[(i + 1) % 6]
			var normal: Vector3 = (a - tip).cross(b - tip).normalized()
			if normal.dot(tip + a + b) < 0:
				normal = -normal
			var color := Color(0.12, 0.68 + float(i % 3) * 0.1, 0.23 + float(i % 2) * 0.1)
			for vertex in [tip, a, b]:
				surface.set_normal(normal)
				surface.set_color(color)
				surface.add_vertex(vertex)
	var crystal := _mat(Color.WHITE, 0.3, 0.3, 0.13)
	crystal.vertex_color_use_as_albedo = true
	crystal.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(root, surface.commit(), Vector3.ZERO, crystal)
	var edge := _mat(Color(0.6, 1, 0.65), 0.1, 0.7)
	for i in range(6):
		_rod(root, points[i], points[(i + 1) % 6], 0.012, edge)
		_rod(root, points[i], Vector3(0, 0.42, 0), 0.012, edge)
		_rod(root, points[i], Vector3(0, -0.42, 0), 0.012, edge)
	return root


func _muscle() -> Node3D:
	var root := Node3D.new()
	root.name = "MuscleModel"
	var flesh := _mat(Color(0.64, 0.055, 0.09), 0.05, 0.05, 0.3)
	var fiber := _mat(Color(0.98, 0.29, 0.26), 0.05, 0.18)
	var highlight := _mat(Color(1.0, 0.57, 0.47), 0.0, 0.3)
	var body := _ball(root, 1.0, Vector3.ZERO, flesh)
	body.scale = Vector3(1.65, 1.22, 1.6)
	for i in range(24):
		var angle := TAU * float(i) / 24.0
		var previous := Vector3.ZERO
		for j in range(19):
			var u := -0.92 + float(j) * 1.84 / 18.0
			var radius := sqrt(1.0 - u * u)
			var p := Vector3(u * 1.65, cos(angle) * radius * 1.23, sin(angle) * radius * 1.61)
			if j > 0:
				_rod(root, previous, p, 0.045 if i % 3 == 0 else 0.025, highlight if i % 3 == 0 else fiber)
			previous = p
	return root
