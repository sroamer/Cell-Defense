extends Node3D

const CELL_COUNT := 51
const MAIN_CELL_COUNT := 26
const BRANCH_CELL_COUNT := 6
const EXTRA_CELLS := {"inner_entry": 4, "right_entry": 3, "far_exit": 3, "exit_extension": 3}
const ESCAPE_MARGIN := 24.0
const MAX_WAVES := 10
const VESSEL_RADIUS := 0.98
const VESSEL_CENTER_Y := -0.18
const CELL_HEIGHT := 0.84
const COST := {"Phagocyte": 50, "Laser": 75, "Freeze": 80}
const COLORS := {
	"Phagocyte": Color(0.18, 0.72, 1.0),
	"Laser": Color(1.0, 0.66, 0.16),
	"Freeze": Color(0.35, 0.85, 1.0)
}
const PAD_MODEL := preload("res://art/blender_models/build_pad.glb")
const BASE_MODEL := preload("res://art/blender_models/tower_base.glb")
const MUSCLE_MODEL := preload("res://art/blender_models/muscle.glb")
const MUSCLE_NETWORK_MODEL := preload("res://art/blender_models/muscle_network.glb")
const PORTAL_MODEL := preload("res://art/blender_models/vessel_portal.glb")
const RED_CELL_MODEL := preload("res://art/blender_models/red_blood_cell.glb")
const DEFENDER_MODELS := {
	"Phagocyte": preload("res://art/blender_models/phagocyte.glb"),
	"Laser": preload("res://art/blender_models/laser.glb"),
	"Freeze": preload("res://art/blender_models/freeze.glb")
}
const DEFENDER_SOUNDS := {
	"Phagocyte": preload("res://art/sounds/chew.wav"),
	"Laser": preload("res://art/sounds/laser.wav"),
	"Freeze": preload("res://art/sounds/snow_step.wav")
}
const SOUND_VOLUME_DB := {"Phagocyte": -4.0, "Laser": -12.0, "Freeze": -5.0}
const ENEMY_MODELS := {
	"Virus": preload("res://art/blender_models/virus.glb"),
	"Bacteria": preload("res://art/blender_models/bacteria.glb"),
	"Shield": preload("res://art/blender_models/shield.glb"),
	"Parasite": preload("res://art/blender_models/parasite.glb"),
	"Fungi": preload("res://art/blender_models/fungi.glb")
}
const ATTACKER := preload("res://scripts/attacker.gd")
const ONLINE := preload("res://scripts/online.gd")
const DIGEST_TIME := 3.0
const FUNGI_DIGEST_TIME := 5.0
const FUNGI_BITES := 3
const PARASITE_HITS := {"Laser": 6, "Freeze": 12}
const DEFENDER_MAX_CREDITS := 800
const DEFENDER_START_CREDITS := 400
const AI_MAX_CREDITS := 500
const ONLINE_DEFENDER_START_CREDITS := 500
const KILL_REWARDS := {"Virus": 2, "Bacteria": 3, "Shield": 4, "Parasite": 7, "Fungi": 8}
# Per wave: ordinary germs, then lone parasites, lone fungi and fungus + parasite pairs.
const WAVE_SWARMS := [
	[6, 0, 0, 0], [9, 0, 0, 0], [12, 2, 0, 0], [15, 3, 0, 0], [18, 3, 2, 0],
	[21, 0, 0, 3], [26, 0, 0, 4], [31, 0, 0, 5], [36, 0, 0, 7], [42, 0, 0, 9]
]
const LASER_HEAT_HITS := 15
const LASER_COOL_TIME := 2.0

var curve := Curve3D.new()
var segments: Dictionary = {}
var routes: Dictionary = {}
var escape_starts: Dictionary = {}
var cells: Array = []
var towers: Array = []
var enemies: Array = []
var shots: Array = []
var effects: Array = []
var flow_markers: Array = []
var background_cells: Array = []
var vessel_materials: Array[ShaderMaterial] = []
var camera: Camera3D
var muscle: Node3D
var pulse_ring: MeshInstance3D
var muscles: Array = []
var world: Node3D
var hud: Control
var status_label: Label
var wave_label: Label
var pulse_label: Label
var hint_label: Label
var hint_panel: Panel
var overlay: Control
var overlay_title: Label
var overlay_button: Button
var start_button: Button
var cards: Dictionary = {}
var selected := "Phagocyte"
var credits := DEFENDER_START_CREDITS
var wave_plan: Array = []
var hp := 100
var wave := 0
var spawn_left := 0
var spawn_clock := 0.0
var break_clock := 1.0
var pulse_clock := 4.0
var pulse_flash := 0.0
var pulse_resistance := 0.0
var next_enemy_id := 0
var kills := 0
var state := "ready"
var elapsed := 0.0
var hint := "Choose a defender. Protect both exits from every muscle."
var hint_time := 8.0
var hover_index := -1
var moving_from := -1
var pad_normal: StandardMaterial3D
var pad_hover: StandardMaterial3D
var pad_invalid: StandardMaterial3D
var sounds: Dictionary = {}
# Kept separate so sound variation never changes gameplay randomness.
var sound_rng := RandomNumberGenerator.new()
var role := "defender"
var attacker: ATTACKER
var online: ONLINE
## True while in a room. The role is then the local player's side against a human opponent.
var online_match := false
var pause_button: Button
var menu: Control
var menu_button: Button
var title_label: Label
var hover_muscle := ""
var muscle_highlight: StandardMaterial3D


func _ready() -> void:
	randomize()
	_make_sounds()
	attacker = ATTACKER.new()
	attacker.game = self
	add_child(attacker)
	online = ONLINE.new()
	online.game = self
	add_child(online)
	_make_path()
	_make_world()
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_make_color_match()
	_make_hud()
	show_menu()
	online.open_link.call_deferred()


## Attacker-versus-defender rules (escapes and credits) instead of defender waves.
func attack_rules() -> bool:
	return online_match or role == "attacker"


func show_menu() -> void:
	role = "defender"
	restart_game()
	state = "menu"
	_refresh_hud()


func start_role(new_role: String) -> void:
	role = new_role
	restart_game()


func _make_sounds() -> void:
	for kind in DEFENDER_SOUNDS:
		var player := AudioStreamPlayer.new()
		player.name = kind + "Sound"
		player.stream = DEFENDER_SOUNDS[kind]
		player.volume_db = SOUND_VOLUME_DB[kind]
		player.max_polyphony = 4
		add_child(player)
		sounds[kind] = player


func _play_sound(kind: String) -> void:
	sounds[kind].pitch_scale = sound_rng.randf_range(0.93, 1.07)
	sounds[kind].play()


func _make_path() -> void:
	segments = {
		"entry": _make_curve([Vector3(8.5, 0, -2.7), Vector3(5.5, 0, -3.4), Vector3(2.4, 0, -3.7)]),
		"main": _make_curve([Vector3(2.4, 0, -3.7), Vector3(-2.2, 0, -3.8), Vector3(-7.4, 0, -2.9), Vector3(-9.8, 0, 0), Vector3(-7.4, 0, 2.9), Vector3(-2.2, 0, 3.8), Vector3(2.4, 0, 3.6)]),
		"shortcut": _make_curve([Vector3(2.4, 0, -3.7), Vector3(1.0, 0, -3.45), Vector3(-0.5, 0, -2.2), Vector3(-1.3, 0, 0), Vector3(-0.5, 0, 2.2), Vector3(1.0, 0, 3.35), Vector3(2.4, 0, 3.6)]),
		"near": _make_curve([Vector3(2.4, 0, -3.7), Vector3(4.0, 0, -3.1), Vector3(5.2, 0, -1.6), Vector3(5.4, 0, 0.0), Vector3(4.8, 0, 1.8), Vector3(3.9, 0, 2.8), Vector3(2.4, 0, 3.6)]),
		"exit": _make_curve([Vector3(2.4, 0, 3.6), Vector3(5.4, 0, 3.1), Vector3(8.5, 0, 2.4)])
	}
	var main_fork := _point_on(segments.main, 0.5)
	var inner_fork := _point_on(segments.shortcut, 0.5)
	var right_fork := _point_on(segments.near, 0.5)
	segments["far_exit"] = _make_curve([main_fork, Vector3(-11.0, 0, 0.3), Vector3(-13.3, 0, 1.0)])
	segments["inner_entry"] = _make_curve([Vector3(-5.4, 0, -0.3), Vector3(-3.4, 0, -0.1), inner_fork])
	segments["right_entry"] = _make_curve([Vector3(9.0, 0, -0.4), Vector3(7.2, 0, -0.2), right_fork])
	segments["exit_extension"] = _make_curve([_point_on(segments.exit, 1.0), Vector3(10.5, 0, 2.0), Vector3(12.8, 0, 1.5)])
	segments["right_escape"] = _make_curve([_point_on(segments.exit_extension, 1.0), Vector3(30, 0, -2.0), Vector3(100, 0, -16.0)])
	segments["left_escape"] = _make_curve([_point_on(segments.far_exit, 1.0), Vector3(-30, 0, 1.4), Vector3(-100, 0, 2.0)])
	curve = _join_segments([segments.entry, segments.main, segments.exit])
	routes = {
		"main": _join_segments([segments.entry, segments.main, segments.exit, segments.exit_extension, segments.right_escape]),
		"shortcut": _join_segments([segments.entry, segments.shortcut, segments.exit, segments.exit_extension, segments.right_escape]),
		"near": _join_segments([segments.entry, segments.near, segments.exit, segments.exit_extension, segments.right_escape]),
		"far_exit": _join_segments([segments.entry, _slice_curve(segments.main, 0.0, 0.5), segments.far_exit, segments.left_escape]),
		"inner_entry": _join_segments([segments.inner_entry, _slice_curve(segments.shortcut, 0.5, 1.0), segments.exit, segments.exit_extension, segments.right_escape]),
		"right_entry": _join_segments([segments.right_entry, _slice_curve(segments.near, 0.5, 1.0), segments.exit, segments.exit_extension, segments.right_escape])
	}
	for route_name in routes:
		var tail: Curve3D = segments.left_escape if route_name == "far_exit" else segments.right_escape
		var approach: Curve3D = segments.far_exit if route_name == "far_exit" else segments.exit_extension
		escape_starts[route_name] = routes[route_name].get_baked_length() - tail.get_baked_length() - approach.get_baked_length() - 0.1


func _make_curve(points: Array) -> Curve3D:
	var result := Curve3D.new()
	result.bake_interval = 0.08
	for i in range(points.size()):
		var before: Vector3 = points[maxi(i - 1, 0)]
		var after: Vector3 = points[mini(i + 1, points.size() - 1)]
		var handle := (after - before) * 0.22
		result.add_point(points[i], -handle, handle)
	return result


func _join_segments(parts: Array) -> Curve3D:
	var result := Curve3D.new()
	result.bake_interval = 0.08
	for part in parts:
		var steps := maxi(2, int(ceil(part.get_baked_length() / 0.15)))
		for i in range(steps + 1):
			if i == 0 and result.point_count > 0:
				continue
			result.add_point(part.sample_baked(part.get_baked_length() * float(i) / float(steps)))
	return result


func _slice_curve(path: Curve3D, start: float, end: float) -> Curve3D:
	var result := Curve3D.new()
	result.bake_interval = 0.08
	var steps := maxi(2, int(ceil((end - start) * path.get_baked_length() / 0.08)))
	for i in range(steps + 1):
		result.add_point(_point_on(path, lerpf(start, end, float(i) / steps)))
	return result


func _point_on(path: Curve3D, t: float) -> Vector3:
	return path.sample_baked(clampf(t, 0.0, 1.0) * path.get_baked_length())


func _tangent_on(path: Curve3D, t: float) -> Vector3:
	return (_point_on(path, minf(t + 0.003, 1.0)) - _point_on(path, maxf(t - 0.003, 0.0))).normalized()


func point_at(t: float) -> Vector3:
	return _point_on(curve, t)


func tangent_at(t: float) -> Vector3:
	return _tangent_on(curve, t)


func _material(color: Color, emission := 0.0, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.34 if metallic > 0.0 else 0.55
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	return material


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)
	return instance


func _sphere(parent: Node3D, radius: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)
	return instance


func _cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = pos
	parent.add_child(instance)
	return instance


func _make_world() -> void:
	world = Node3D.new()
	world.name = "World"
	add_child(world)

	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.09, 0.012, 0.035)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.9, 0.58, 0.62)
	settings.ambient_light_energy = 0.55
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.tonemap_exposure = 0.8
	settings.glow_enabled = true
	settings.glow_intensity = 0.35
	settings.glow_strength = 0.8
	settings.ssao_enabled = true
	settings.ssao_radius = 0.8
	settings.ssao_intensity = 0.6
	environment.environment = settings
	add_child(environment)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -25, 0)
	light.light_energy = 1.1
	light.shadow_enabled = true
	add_child(light)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-5, 6, 2)
	rim.light_color = Color(0.35, 0.65, 1.0)
	rim.light_energy = 2.0
	rim.omni_range = 18.0
	add_child(rim)
	var warm := OmniLight3D.new()
	warm.position = Vector3(8, 4, -3)
	warm.light_color = Color(1.0, 0.35, 0.19)
	warm.light_energy = 2.0
	warm.omni_range = 10.0
	add_child(warm)

	camera = Camera3D.new()
	camera.name = "StageCamera"
	camera.position = Vector3(-3.0, 14.5, 20.5)
	camera.fov = 34.5
	add_child(camera)
	camera.look_at(Vector3(0, 0, 0), Vector3.UP)
	camera.current = true

	_make_vessel()
	_make_muscle()
	_make_cells()
	_make_background()
	_make_background_network()
	for path in segments.values():
		var count := maxi(2, int(path.get_baked_length() / 2.5))
		for i in range(count):
			var marker := Node3D.new()
			var arrow := _box(marker, Vector3(0.26, 0.035, 0.07), Vector3.ZERO, _material(Color(1.0, 0.57, 0.53), 0.5))
			arrow.rotation.y = 0.35
			var other := _box(marker, Vector3(0.26, 0.035, 0.07), Vector3(0, 0, 0.07), _material(Color(1.0, 0.57, 0.53), 0.5))
			other.rotation.y = -0.35
			world.add_child(marker)
			flow_markers.append({"node": marker, "path": path, "offset": float(i) / float(count)})


func _make_vessel() -> void:
	for key in segments:
		_make_vessel_segment(segments[key], key)
	for key in ["entry", "inner_entry", "right_entry"]:
		_make_portal(segments[key])


func _make_portal(path: Curve3D) -> void:
	var direction := -_tangent_on(path, 0.0)
	var portal := PORTAL_MODEL.instantiate()
	portal.name = "MuscleOpening"
	portal.position = _point_on(path, 0.0) + direction * 0.04 + Vector3.UP * VESSEL_CENTER_Y
	portal.quaternion = Quaternion(Vector3.UP, direction)
	portal.scale = Vector3.ONE * 1.32
	world.add_child(portal)


func _make_vessel_segment(path: Curve3D, segment_name: String) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := maxi(24, int(path.get_baked_length() * 5.0))
	var sides := 32
	for i in range(rings + 1):
		var t := float(i) / float(rings)
		var center := _point_on(path, t)
		var tangent := _tangent_on(path, t)
		var outward := Vector3(-tangent.z, 0, tangent.x)
		for j in range(sides + 1):
			var angle := TAU * float(j) / float(sides)
			var normal := outward * cos(angle) + Vector3.UP * sin(angle)
			surface.set_normal(normal)
			surface.set_uv(Vector2(t * path.get_baked_length() * 0.6, float(j) / float(sides)))
			surface.add_vertex(center + Vector3.UP * VESSEL_CENTER_Y + normal * VESSEL_RADIUS)
	for i in range(rings):
		for j in range(sides):
			var a := i * (sides + 1) + j
			var b := a + sides + 1
			surface.add_index(a)
			surface.add_index(b)
			surface.add_index(a + 1)
			surface.add_index(a + 1)
			surface.add_index(b)
			surface.add_index(b + 1)
	var material := ShaderMaterial.new()
	material.shader = preload("res://art/materials/vessel.gdshader")
	vessel_materials.append(material)
	var vessel := MeshInstance3D.new()
	vessel.name = "BloodVessel_" + segment_name
	vessel.mesh = surface.commit()
	vessel.material_override = material
	world.add_child(vessel)

	_make_vessel_detail(path, segment_name)
	var rim_material := _material(Color(1.0, 0.34, 0.39), 0.6)
	for side in [-1.0, 1.0]:
		_make_vessel_rim(path, side, rim_material)


func _make_vessel_detail(path: Curve3D, segment_name: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(segment_name.hash()) + 271
	var bumps := MultiMesh.new()
	bumps.transform_format = MultiMesh.TRANSFORM_3D
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	bumps.mesh = sphere
	bumps.instance_count = maxi(4, int(path.get_baked_length() * 7.0))
	for i in range(bumps.instance_count):
		var t := rng.randf_range(0.01, 0.99)
		var tangent := _tangent_on(path, t)
		var side := -1.0 if i % 2 == 0 else 1.0
		var outward := Vector3(-tangent.z, 0, tangent.x) * side
		var height := rng.randf_range(-0.42, 0.45)
		var radius := sqrt(VESSEL_RADIUS * VESSEL_RADIUS - height * height)
		var pos := _point_on(path, t) + outward * (radius + 0.018) + Vector3.UP * (height + VESSEL_CENTER_Y)
		var basis := Basis.looking_at(-outward, Vector3.UP) * Basis.from_scale(Vector3(rng.randf_range(0.07, 0.16), rng.randf_range(0.04, 0.10), 0.018))
		bumps.set_instance_transform(i, Transform3D(basis, pos))
	var detail := MultiMeshInstance3D.new()
	detail.multimesh = bumps
	detail.material_override = _material(Color(0.77, 0.075, 0.095), 0.1)
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(detail)


func _make_vessel_rim(path: Curve3D, side: float, material: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := maxi(24, int(path.get_baked_length() * 5.0))
	var sides := 8
	for i in range(rings + 1):
		var t := float(i) / float(rings)
		var tangent := _tangent_on(path, t)
		var outward := Vector3(-tangent.z, 0, tangent.x)
		var center := _point_on(path, t) + outward * side * 0.53 + Vector3.UP * 0.68
		for j in range(sides + 1):
			var angle := TAU * float(j) / float(sides)
			var normal := outward * cos(angle) + Vector3.UP * sin(angle)
			surface.set_normal(normal)
			surface.add_vertex(center + normal * 0.045)
	for i in range(rings):
		for j in range(sides):
			var a := i * (sides + 1) + j
			var b := a + sides + 1
			for index in [a, b, a + 1, a + 1, b, b + 1]:
				surface.add_index(index)
	var rail := MeshInstance3D.new()
	rail.mesh = surface.commit()
	rail.material_override = material
	world.add_child(rail)


func _make_muscle() -> void:
	_add_muscle("entry", Vector3(2.0, 1.25, 1.25))
	_add_muscle("inner_entry", Vector3(0.62, 0.62, 0.62))
	_add_muscle("right_entry", Vector3(0.62, 0.62, 0.62))
	muscle = muscles[0].node
	pulse_ring = muscles[0].ring
	_add_passive_muscle(Vector3(-7.7, -1.05, 0.0))


func _add_passive_muscle(pos: Vector3) -> void:
	var model := MUSCLE_NETWORK_MODEL.instantiate()
	model.name = "SupportingMuscleNetwork"
	model.position = pos
	_apply_tissue_materials(model)
	world.add_child(model)
	muscles.append({"node": model, "ring": null, "scale": Vector3.ONE, "segment": ""})


func _apply_tissue_materials(model: Node, tint: Color = Color.WHITE) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		for surface in range(mesh.mesh.get_surface_count()):
			var source := mesh.get_active_material(surface)
			if source is BaseMaterial3D:
				var material := source.duplicate() as BaseMaterial3D
				material.vertex_color_use_as_albedo = true
				material.albedo_color = tint
				mesh.set_surface_override_material(surface, material)


func _add_muscle(segment_name: String, base_scale: Vector3) -> void:
	var path: Curve3D = segments[segment_name]
	var direction := -_tangent_on(path, 0.0)
	var model := MUSCLE_MODEL.instantiate()
	model.name = "Muscle_" + segment_name
	model.position = _point_on(path, 0.0) + direction * base_scale.x * 1.2 + Vector3.UP * 0.3
	model.rotation.y = -atan2(direction.z, direction.x)
	model.scale = base_scale
	_apply_tissue_materials(model)
	world.add_child(model)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.15
	ring_mesh.outer_radius = 1.2
	var ring := MeshInstance3D.new()
	ring.mesh = ring_mesh
	ring.material_override = _material(Color(1.0, 0.56, 0.2), 1.5)
	ring.position = _point_on(path, 0.0) + Vector3.UP
	ring.visible = false
	world.add_child(ring)
	muscles.append({"node": model, "ring": ring, "scale": base_scale, "segment": segment_name})


func _make_cells() -> void:
	pad_normal = _material(Color(0.85, 0.31, 0.45, 0.24), 0.1)
	pad_normal.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pad_normal.cull_mode = BaseMaterial3D.CULL_DISABLED
	pad_normal.roughness = 0.2
	pad_hover = _material(Color(0.18, 1.0, 0.42), 0.8)
	pad_invalid = _material(Color(1.0, 0.18, 0.2), 0.6)
	var seam_material := _material(Color(1.0, 0.57, 0.67), 0.35)
	for i in range(CELL_COUNT):
		var path: Curve3D = curve
		var t := (float(i) + 0.5) / MAIN_CELL_COUNT
		var start := float(i) / MAIN_CELL_COUNT
		var end := float(i + 1) / MAIN_CELL_COUNT
		if i >= MAIN_CELL_COUNT and i < MAIN_CELL_COUNT + BRANCH_CELL_COUNT * 2:
			var branch_index := (i - MAIN_CELL_COUNT) % BRANCH_CELL_COUNT
			path = segments.shortcut if i < MAIN_CELL_COUNT + BRANCH_CELL_COUNT else segments.near
			t = 0.18 + 0.64 * (float(branch_index) + 0.5) / BRANCH_CELL_COUNT
			start = 0.0 if branch_index == 0 else 0.18 + 0.64 * float(branch_index) / BRANCH_CELL_COUNT
			end = 1.0 if branch_index == BRANCH_CELL_COUNT - 1 else 0.18 + 0.64 * float(branch_index + 1) / BRANCH_CELL_COUNT
		elif i >= MAIN_CELL_COUNT + BRANCH_CELL_COUNT * 2:
			var offset := i - MAIN_CELL_COUNT - BRANCH_CELL_COUNT * 2
			for key in EXTRA_CELLS:
				var count: int = EXTRA_CELLS[key]
				if offset < count:
					path = segments[key]
					t = 0.12 + 0.76 * (float(offset) + 0.5) / count
					start = 0.0 if offset == 0 else 0.12 + 0.76 * float(offset) / count
					end = 1.0 if offset == count - 1 else 0.12 + 0.76 * float(offset + 1) / count
					break
				offset -= count
		var pos := _point_on(path, t) + Vector3.UP * CELL_HEIGHT
		var tangent := _tangent_on(path, t)
		var body := StaticBody3D.new()
		body.name = "BuildPad%02d" % i
		body.position = pos
		body.rotation.y = -atan2(tangent.z, tangent.x)
		body.set_meta("cell_index", i)
		world.add_child(body)
		var model := PAD_MODEL.instantiate()
		body.add_child(model)
		var top := _make_cell_surface(body, path, start, end)
		top.material_override = pad_normal
		top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_make_cell_seam(path, start, seam_material)
		var collision := CollisionShape3D.new()
		var shape := top.mesh.create_trimesh_shape()
		shape.backface_collision = true
		collision.shape = shape
		body.add_child(collision)
		cells.append({"pos": pos, "used": false, "body": body, "top": top, "plus": model, "path": path, "start": start, "end": end})


func _make_cell_surface(body: Node3D, path: Curve3D, start: float, end: float) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(2, int(ceil((end - start) * path.get_baked_length() / 0.15)))
	var subdivisions := 6
	for i in range(steps + 1):
		var t := lerpf(start, end, float(i) / steps)
		var tangent := _tangent_on(path, t)
		var outward := Vector3(-tangent.z, 0, tangent.x)
		for j in range(subdivisions + 1):
			var width := lerpf(-0.51, 0.51, float(j) / subdivisions)
			surface.set_normal((outward * width + Vector3.UP * sqrt(VESSEL_RADIUS * VESSEL_RADIUS - width * width)).normalized())
			surface.add_vertex(body.to_local(_point_on(path, t) + outward * width + Vector3.UP * _cell_height(width)))
	for i in range(steps):
		for j in range(subdivisions):
			var a := i * (subdivisions + 1) + j
			var b := a + subdivisions + 1
			for index in [a, b, a + 1, a + 1, b, b + 1]:
				surface.add_index(index)
	var instance := MeshInstance3D.new()
	instance.mesh = surface.commit()
	body.add_child(instance)
	return instance


func _cell_height(width: float) -> float:
	return VESSEL_CENTER_Y + sqrt(VESSEL_RADIUS * VESSEL_RADIUS - width * width) + 0.04


func _make_cell_seam(path: Curve3D, t: float, material: Material) -> void:
	var tangent := _tangent_on(path, t)
	var outward := Vector3(-tangent.z, 0, tangent.x)
	for j in range(8):
		var a := lerpf(-0.51, 0.51, float(j) / 8.0)
		var b := lerpf(-0.51, 0.51, float(j + 1) / 8.0)
		var start := _point_on(path, t) + outward * a + Vector3.UP * (_cell_height(a) + 0.01)
		var end := _point_on(path, t) + outward * b + Vector3.UP * (_cell_height(b) + 0.01)
		var seam := _box(world, Vector3(0.014, 0.012, start.distance_to(end)), (start + end) * 0.5, material)
		seam.quaternion = Quaternion(Vector3.FORWARD, (end - start).normalized())


func _make_background() -> void:
	var floor_material := ShaderMaterial.new()
	floor_material.shader = preload("res://art/materials/blood_background.gdshader")
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var noise_texture := NoiseTexture2D.new()
	noise_texture.width = 512
	noise_texture.height = 512
	noise_texture.seamless = true
	noise_texture.noise = noise
	floor_material.set_shader_parameter("tissue_noise", noise_texture)
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	var floor := MeshInstance3D.new()
	floor.mesh = plane
	floor.position.y = -2.0
	floor.material_override = floor_material
	world.add_child(floor)
	var rng := RandomNumberGenerator.new()
	rng.seed = 32147
	var red_mat := _material(Color(0.43, 0.025, 0.05), 0.06)
	for i in range(110):
		var x := rng.randf_range(-18.0, 18.0)
		var z := rng.randf_range(-13.0, 13.0)
		var cell := RED_CELL_MODEL.instantiate()
		for mesh in cell.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = red_mat
		cell.position = Vector3(x, rng.randf_range(-1.75, -1.35), z)
		cell.rotation_degrees = Vector3(rng.randf_range(-70, 70), rng.randf_range(0, 360), rng.randf_range(-55, 55))
		var radius := rng.randf_range(0.16, 0.7)
		cell.scale = Vector3.ONE * radius
		world.add_child(cell)
		background_cells.append({"node": cell, "origin": cell.position, "phase": rng.randf_range(0.0, TAU)})


func _make_background_network() -> void:
	var networks := [
		[Vector3(-4.0, -1.65, -5.5), 0.2, Vector3(0.8, 0.35, 0.55), Color(0.55, 0.32, 0.37)],
		[Vector3(-5.0, -1.65, 5.5), -0.4, Vector3(0.7, 0.35, 0.55), Color(0.45, 0.32, 0.65)],
		[Vector3(5.5, -1.65, 4.0), 0.6, Vector3(0.7, 0.35, 0.55), Color(0.55, 0.32, 0.37)]
	]
	for spec in networks:
		var tissue := MUSCLE_NETWORK_MODEL.instantiate()
		tissue.name = "BackgroundTissue"
		tissue.position = spec[0]
		tissue.rotation.y = spec[1]
		tissue.scale = spec[2]
		_apply_tissue_materials(tissue, spec[3])
		for mesh in tissue.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(tissue)


func _ui_label(parent: Control, pos: Vector2, size: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = pos
	label.size = size
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _ui_style(background: Color, border: Color, radius: int = 16) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0.01, 0.01, 0.03, 0.6)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 3)
	return style


func _ui_panel(pos: Vector2, size: Vector2) -> Panel:
	var panel := Panel.new()
	panel.position = pos
	panel.size = size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _ui_style(Color(0.045, 0.055, 0.13, 0.94), Color(0.3, 0.48, 0.67), 19))
	hud.add_child(panel)
	return panel


func _style_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _ui_style(Color(0.045, 0.1, 0.2, 0.96), Color(0.28, 0.58, 0.79)))
	button.add_theme_stylebox_override("hover", _ui_style(Color(0.08, 0.22, 0.36, 0.98), Color(0.58, 0.9, 1.0)))
	button.add_theme_stylebox_override("pressed", _ui_style(Color(0.09, 0.29, 0.37), Color(0.5, 1.0, 0.76)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))


func _make_color_match() -> void:
	# Below the HUD layer, so only the 3D stage is adjusted.
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	var filter := ColorRect.new()
	filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://art/materials/web_color_match.gdshader")
	filter.material = material
	layer.add_child(filter)


func _make_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	_ui_panel(Vector2(16, 14), Vector2(300, 58))
	_ui_panel(Vector2(326, 14), Vector2(195, 58))
	_ui_panel(Vector2(531, 14), Vector2(300, 58))
	_ui_panel(Vector2(841, 14), Vector2(248, 58))
	status_label = _ui_label(hud, Vector2(32, 25), Vector2(280, 36), 22)
	wave_label = _ui_label(hud, Vector2(344, 25), Vector2(170, 36), 22)
	title_label = _ui_label(hud, Vector2(540, 25), Vector2(282, 36), 21)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pulse_label = _ui_label(hud, Vector2(857, 26), Vector2(225, 36), 18)
	pause_button = Button.new()
	pause_button.position = Vector2(1100, 21)
	pause_button.size = Vector2(150, 43)
	pause_button.text = "Pause  [Esc]"
	_style_button(pause_button)
	pause_button.pressed.connect(_pause_pressed)
	hud.add_child(pause_button)
	hint_panel = _ui_panel(Vector2(280, 80), Vector2(720, 36))
	hint_label = _ui_label(hud, Vector2(280, 80), Vector2(720, 32), 17)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var icons := [
		preload("res://art/icons/phagocyte.svg"),
		preload("res://art/icons/laser.svg"),
		preload("res://art/icons/freeze.svg")
	]
	for i in range(3):
		var kind: String = ["Phagocyte", "Laser", "Freeze"][i]
		var button := Button.new()
		button.position = Vector2(24 + i * 165, 592)
		button.size = Vector2(155, 109)
		_style_button(button)
		button.pressed.connect(_select_tower.bind(kind))
		hud.add_child(button)
		var icon := TextureRect.new()
		icon.position = Vector2(51, 5)
		icon.size = Vector2(52, 52)
		icon.texture = icons[i]
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(icon)
		var name_label := _ui_label(button, Vector2(4, 57), Vector2(147, 23), 16)
		name_label.text = "%s  [%d]" % [kind, i + 1]
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var cost_label := _ui_label(button, Vector2(4, 80), Vector2(147, 23), 16)
		cost_label.text = "%d energy" % COST[kind]
		cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
		cards[kind] = button
	start_button = Button.new()
	start_button.position = Vector2(1045, 625)
	start_button.size = Vector2(210, 76)
	start_button.text = "START WAVE\n[Space]"
	_style_button(start_button)
	start_button.pressed.connect(_start_game)
	hud.add_child(start_button)
	attacker.make_hud()
	overlay = ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.015, 0.015, 0.04, 0.8)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_child(overlay)
	overlay_title = _ui_label(overlay, Vector2(340, 275), Vector2(600, 70), 36)
	overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_button = Button.new()
	overlay_button.position = Vector2(510, 385)
	overlay_button.size = Vector2(260, 62)
	_style_button(overlay_button)
	overlay_button.pressed.connect(_overlay_action)
	overlay.add_child(overlay_button)
	menu_button = Button.new()
	menu_button.position = Vector2(510, 463)
	menu_button.size = Vector2(260, 52)
	menu_button.text = "MAIN MENU"
	_style_button(menu_button)
	menu_button.pressed.connect(_menu_pressed)
	overlay.add_child(menu_button)
	overlay.hide()
	_make_menu()
	online.make_ui()


func _make_menu() -> void:
	menu = ColorRect.new()
	menu.name = "StartPage"
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.color = Color(0.015, 0.015, 0.04, 0.84)
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	hud.add_child(menu)
	var title := _ui_label(menu, Vector2(240, 100), Vector2(800, 60), 44)
	title.text = "IMMUNE DEFENSE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var subtitle := _ui_label(menu, Vector2(240, 170), Vector2(800, 34), 22)
	subtitle.text = "Choose your role"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var choices := [
		["defender", "DEFENDER  [D]", "Place phagocytes, lasers and\nfreeze towers on the vessel.\n\nStop germs and viruses from\nreaching the exits.\nSurvive 10 waves."],
		["attacker", "ATTACKER  [A]", "Send shields, viruses, parasites and\nfungi out of the muscles.\n\nPlan auto-spawn strategies.\nEach escape pays +1000 credits.\n3 escapes win."]
	]
	for i in range(choices.size()):
		var button := Button.new()
		button.name = choices[i][0]
		button.position = Vector2(270 + i * 390, 240)
		button.size = Vector2(350, 300)
		_style_button(button)
		button.pressed.connect(start_role.bind(choices[i][0]))
		menu.add_child(button)
		var heading := _ui_label(button, Vector2(10, 30), Vector2(330, 40), 28)
		heading.text = choices[i][1]
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0) if i == 0 else Color(1.0, 0.45, 0.5))
		var description := _ui_label(button, Vector2(10, 100), Vector2(330, 180), 18)
		description.text = choices[i][2]
		description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _select_tower(kind: String) -> void:
	selected = kind
	_refresh_hud()


func _start_game() -> void:
	if state != "ready":
		return
	if online_match:
		online.toggle_ready()
		return
	state = "playing"
	start_wave()


func _pause_pressed() -> void:
	if online_match:
		online.leave()
	else:
		_toggle_pause()


func _menu_pressed() -> void:
	if online_match:
		online.leave()
	else:
		show_menu()


func _toggle_pause() -> void:
	# One player cannot pause an online battle for the other.
	if online_match:
		return
	if state == "playing":
		state = "paused"
	elif state == "paused":
		state = "playing"
	for player in sounds.values():
		player.stream_paused = state == "paused"
	_refresh_hud()


func _overlay_action() -> void:
	if online_match:
		online.request_rematch()
	elif state == "paused":
		_toggle_pause()
	elif state in ["victory", "defeat"]:
		restart_game()


func _refresh_hud() -> void:
	var attacking := role == "attacker"
	if attacking:
		status_label.text = "CREDITS  %d" % attacker.credits
		if attacker.bonus > 0:
			status_label.text += "  (+%d)" % attacker.bonus
		wave_label.text = "ESCAPES  %d / %d" % [attacker.escapes, attacker.ESCAPES_TO_WIN]
		title_label.text = "BREACH THE DEFENSE"
	else:
		status_label.text = "HP %d   ENERGY %d/%d" % [hp, credits, DEFENDER_MAX_CREDITS]
		wave_label.text = "WAVE  %d / %d" % [wave, MAX_WAVES]
		title_label.text = "DEFEND THE VESSEL"
		if online_match:
			status_label.text = "ENERGY %d/%d" % [credits, DEFENDER_MAX_CREDITS]
			wave_label.text = "ESCAPES  %d / %d" % [attacker.escapes, attacker.ESCAPES_TO_WIN]
	pulse_label.text = "MUSCLE PULSE  %ds" % int(ceil(pulse_clock))
	hint_label.text = hint if hint_time > 0 else ""
	hint_panel.visible = hint_time > 0 and state != "menu"
	# The room status bar takes the hint's usual place.
	hint_panel.position.y = 134 if online_match else 80
	hint_label.position.y = hint_panel.position.y
	if online_match and attacker.planner.visible:
		hint_panel.visible = false
	hint_label.visible = hint_panel.visible
	pause_button.text = "LEAVE ROOM" if online_match else "Pause  [Esc]"
	start_button.visible = state == "ready" and not attacking and not online_match
	menu_button.text = "LEAVE ROOM" if online_match else "MAIN MENU"
	overlay_button.disabled = false
	for kind in cards:
		cards[kind].visible = not attacking
		cards[kind].modulate = Color(0.5, 1.0, 1.0) if kind == selected else Color.WHITE
	attacker.refresh_hud()
	menu.visible = state == "menu"
	overlay.visible = state in ["paused", "victory", "defeat"]
	if overlay.visible:
		var titles := {"paused": "PAUSED", "victory": "VESSEL SECURED!", "defeat": "VESSEL LOST"}
		if attacking:
			titles = {"paused": "PAUSED", "victory": "BREAKTHROUGH! ATTACKER WINS", "defeat": "THE DEFENSE HELD"}
		overlay_title.text = titles[state]
		overlay_button.text = "RESUME" if state == "paused" else "PLAY AGAIN"
	online.refresh_hud()


func _show_hint(text: String) -> void:
	hint = text
	hint_time = 2.5


func _unhandled_input(event: InputEvent) -> void:
	if state == "menu":
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode in [KEY_D, KEY_1]:
				start_role("defender")
			elif event.keycode in [KEY_A, KEY_2]:
				start_role("attacker")
		return
	if role == "attacker":
		_attacker_input(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _select_tower("Phagocyte")
			KEY_2: _select_tower("Laser")
			KEY_3: _select_tower("Freeze")
			KEY_SPACE: _start_game()
			KEY_ESCAPE:
				if moving_from >= 0:
					moving_from = -1
					_show_hint("Move cancelled.")
				elif state == "ready" and not online_match:
					show_menu()
				else:
					_toggle_pause()
	if state not in ["ready", "playing"]:
		return
	# Touch taps arrive here too, as emulated mouse clicks.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := pick_cell(event.position)
		if index >= 0:
			_handle_cell_click(index)


func _attacker_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var unit_index: int = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5].find(event.keycode)
		if unit_index >= 0:
			attacker.select_unit(attacker.UNIT_ORDER[unit_index])
		elif event.keycode == KEY_SPACE:
			attacker.start_battle()
		elif event.keycode == KEY_TAB:
			attacker.toggle_planner()
		elif event.keycode == KEY_ESCAPE:
			if state == "ready" and attacker.planner_open:
				attacker.planner_open = false
			elif state == "ready" and not online_match:
				show_menu()
			else:
				_toggle_pause()
	elif state in ["ready", "playing"] and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var segment_name := pick_muscle(event.position)
		if segment_name != "":
			attacker.deploy(attacker.selected, segment_name)


func pick_cell(screen_pos: Vector2) -> int:
	var nearest := -1
	var nearest_distance := 15.0
	for i in range(cells.size()):
		var marker_pos: Vector3 = cells[i].pos + Vector3.UP * 0.025
		if camera.is_position_behind(marker_pos):
			continue
		var distance := camera.unproject_position(marker_pos).distance_to(screen_pos)
		if distance < nearest_distance:
			nearest = i
			nearest_distance = distance
	if nearest >= 0:
		return nearest
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 100.0)
	query.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return -1
	return int(hit.collider.get_meta("cell_index", -1))


func _handle_cell_click(index: int) -> void:
	if online_match and online.locked():
		_show_hint("Your setup is locked. Cancel READY to change it.")
		return
	if cells[index].used:
		moving_from = -1 if moving_from == index else index
		_show_hint("Move cancelled." if moving_from < 0 else "Choose an empty pad to move this defender. Esc cancels.")
	elif moving_from >= 0:
		for tower in towers:
			if tower.cell_index == moving_from:
				cells[moving_from].used = false
				cells[moving_from].plus.visible = true
				cells[index].used = true
				cells[index].plus.visible = false
				tower.cell_index = index
				tower.pos = cells[index].pos + Vector3.UP * 0.16
				tower.node.position = tower.pos
				tower.deploy = 0.35
				moving_from = -1
				_show_hint("Defender relocated.")
				break
	else:
		place_tower(index)


func place_tower(index: int) -> void:
	if state not in ["ready", "playing"] or index < 0 or index >= cells.size() or (online_match and online.locked()):
		return
	if cells[index].used:
		_show_hint("That pad is occupied.")
		return
	if credits < COST[selected]:
		_show_hint("Not enough energy.")
		return
	credits -= COST[selected]
	build_tower(selected, index)
	_show_hint(selected + " deployed!")
	# Online, a battle starts only when both players are ready.
	if not online_match:
		_start_game()
	_refresh_hud()


func build_tower(kind: String, index: int) -> void:
	cells[index].used = true
	cells[index].plus.visible = false
	var root := Node3D.new()
	root.name = kind + "Defender"
	root.position = cells[index].pos + Vector3.UP * 0.16
	world.add_child(root)
	root.add_child(BASE_MODEL.instantiate())
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	root.add_child(pivot)
	pivot.add_child(DEFENDER_MODELS[kind].instantiate())
	var engulf_bubble: MeshInstance3D
	if kind == "Phagocyte":
		var membrane := _material(Color(0.3, 0.8, 1.0, 0.16), 0.3)
		membrane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		engulf_bubble = _sphere(root, 0.55, Vector3(0, 0.74, 0), membrane)
		engulf_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		engulf_bubble.visible = false
	# Cloud shown while fungal spores jam a weapon.
	var spores := Node3D.new()
	spores.visible = false
	root.add_child(spores)
	var spore_material := _material(Color(0.95, 0.75, 0.1), 0.8)
	for i in range(9):
		var angle := TAU * i / 9
		_sphere(spores, 0.11 + 0.03 * (i % 3), Vector3(cos(angle) * 0.45, 0.75 + 0.25 * sin(angle * 2.0), sin(angle) * 0.45), spore_material)
	# Steam shown while an overheated laser cools down.
	var steam := Node3D.new()
	steam.visible = false
	root.add_child(steam)
	if kind == "Laser":
		var steam_material := _material(Color(1.0, 0.42, 0.12), 1.2)
		for i in range(5):
			_sphere(steam, 0.08 + 0.02 * (i % 2), Vector3(sin(i * 2.3) * 0.22, 1.1 + i * 0.16, cos(i * 2.3) * 0.22), steam_material)
	towers.append({
		"hits": 0, "overheat": 0.0, "steam": steam,
		"kind": kind, "pos": root.position, "node": root, "pivot": pivot, "cell_index": index,
		"range": 1.7 if kind == "Phagocyte" else 5.7,
		"damage": 40.0 if kind == "Phagocyte" else (27.0 if kind == "Laser" else 4.4),
		"rate": 0.9 if kind == "Phagocyte" else (0.52 if kind == "Laser" else 0.9),
		"cool": 0.25, "phase": randf() * TAU, "deploy": 0.35, "stun": 0.0, "spores": spores, "digest": 0.0,
		"engulf_id": -1, "engulf_time": 0.0, "engulf_start": Vector3.ZERO, "engulf_bubble": engulf_bubble
	})


func remove_tower(tower: Dictionary) -> void:
	for enemy in enemies:
		if enemy.id == tower.engulf_id:
			enemy.engulfed = false
	cells[tower.cell_index].used = false
	cells[tower.cell_index].plus.visible = true
	tower.node.queue_free()
	towers.erase(tower)


func _process(dt: float) -> void:
	if state == "playing" and online.is_mirror():
		online.mirror_update(dt)
		_update_effects(dt)
	elif state == "playing":
		# A hidden browser window resumes with one huge step.
		var step := minf(dt, 0.1) if online_match else dt
		if not attack_rules():
			update_wave(step)
		update_pulse(step)
		update_enemies(step)
		if state == "playing":
			if attack_rules():
				attacker.update(step)
			else:
				attacker._update_abilities(step)
			update_towers(step)
			update_shots(step)
		if attack_rules():
			attacker.check_defeat()
		_update_effects(step)
	if state != "paused":
		elapsed += dt
		hint_time = maxf(0.0, hint_time - dt)
		pulse_flash = maxf(0.0, pulse_flash - dt * 1.1)
		_animate_world()
	if state in ["ready", "playing"]:
		if role == "defender":
			_update_hover()
		else:
			var mouse := get_viewport().get_mouse_position()
			var covered := attacker.planner.visible and attacker.planner.get_global_rect().has_point(mouse)
			highlight_muscle("" if covered else pick_muscle(mouse))
	_refresh_hud()


## Returns the spawn muscle under the screen position, or "" if there is none.
func pick_muscle(screen_pos: Vector2) -> String:
	var origin := camera.project_ray_origin(screen_pos)
	var direction := camera.project_ray_normal(screen_pos)
	var nearest := ""
	var nearest_distance := INF
	for pump in muscles:
		if pump.segment == "":
			continue
		for mesh: MeshInstance3D in pump.node.find_children("*", "MeshInstance3D", true, false):
			if not pump.has(mesh):
				pump[mesh] = mesh.mesh.generate_triangle_mesh()
			var inverse := mesh.global_transform.affine_inverse()
			var hit: Dictionary = pump[mesh].intersect_ray(inverse * origin, (inverse.basis * direction).normalized())
			if hit.is_empty():
				continue
			var distance := origin.distance_to(mesh.global_transform * hit.position)
			if distance < nearest_distance:
				nearest = pump.segment
				nearest_distance = distance
	return nearest


func highlight_muscle(segment_name: String) -> void:
	if segment_name == hover_muscle:
		return
	hover_muscle = segment_name
	if muscle_highlight == null:
		muscle_highlight = _material(Color(0.3, 1.0, 0.65, 0.42), 0.9)
		muscle_highlight.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for pump in muscles:
		for mesh: MeshInstance3D in pump.node.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = muscle_highlight if pump.segment != "" and pump.segment == segment_name else null


func _update_hover() -> void:
	var index := pick_cell(get_viewport().get_mouse_position())
	if hover_index >= 0 and hover_index != index:
		cells[hover_index].top.material_override = pad_normal
	hover_index = index
	if index >= 0:
		var valid: bool = cells[index].used or moving_from >= 0 or credits >= COST[selected]
		cells[index].top.material_override = pad_hover if valid else pad_invalid


func _animate_world() -> void:
	var breathing := sin(elapsed * 1.5) * 0.045
	for pump in muscles:
		pump.node.scale = pump.scale * Vector3(1.0 + breathing - pulse_flash * 0.18, 1.0 - breathing * 0.5 + pulse_flash * 0.09, 1.0 - breathing * 0.5 + pulse_flash * 0.09)
		if pump.ring != null:
			pump.ring.visible = pulse_flash > 0.0
			pump.ring.scale = Vector3.ONE * (1.0 + (1.0 - pulse_flash) * 1.6)
	for material in vessel_materials:
		material.set_shader_parameter("pulse_time", elapsed)
	pad_normal.emission_energy_multiplier = 0.25 + 0.12 * sin(elapsed * 2.0)
	for item in background_cells:
		item.node.position.x = item.origin.x + sin(elapsed * 0.22 + item.phase) * 0.4
		item.node.position.z = item.origin.z + cos(elapsed * 0.16 + item.phase) * 0.25
	for item in flow_markers:
		var path: Curve3D = item.path
		var t: float = fposmod(item.offset - elapsed * 0.025, 1.0)
		var marker: Node3D = item.node
		var tangent := _tangent_on(path, t)
		var outward := Vector3(-tangent.z, 0, tangent.x)
		marker.position = _point_on(path, t) + outward * 0.52 + Vector3.UP * 0.63
		marker.rotation.y = -atan2(-tangent.z, -tangent.x)


func update_wave(dt: float) -> void:
	if spawn_left > 0:
		spawn_clock -= dt
		if spawn_clock <= 0.0:
			var entry: Dictionary = wave_plan.pop_front()
			spawn_enemy(entry.kind, entry.route)
			spawn_left -= 1
			# A pair's parasite follows right behind its fungus.
			spawn_clock = 0.25 if entry.paired else maxf(0.3, 1.3 - wave * 0.1)
	elif enemies.is_empty():
		break_clock -= dt
		if break_clock <= 0.0:
			if wave >= MAX_WAVES:
				state = "victory"
			else:
				start_wave()


func start_wave() -> void:
	wave += 1
	wave_plan = _plan_wave(wave)
	spawn_left = wave_plan.size()
	spawn_clock = 0.3
	break_clock = 4.0
	match wave:
		2:
			_show_hint("Wave 2: invaders emerge from the inner muscle!")
		3:
			_show_hint("Wave 3: parasites attack phagocytes! The right muscle wakes too.")
		5:
			_show_hint("Wave 5: fungi arrive and jam lasers and freeze towers!")
		6:
			_show_hint("Wave 6: fungi and parasites now attack together!")
		_:
			_show_hint("Wave %d incoming! The swarm is growing." % wave)


func _plan_wave(number: int) -> Array:
	var swarm: Array = WAVE_SWARMS[clampi(number, 1, WAVE_SWARMS.size()) - 1]
	var plan: Array = []
	for i in range(swarm[0]):
		plan.append({"kind": "", "route": "", "paired": false})
	# Lone parasites join the first half and lone fungi the second, so they do not team up early.
	for i in range(swarm[1]):
		plan.insert(2 + i * 3, {"kind": "Parasite", "route": "", "paired": false})
	for i in range(swarm[2]):
		plan.append({"kind": "Fungi", "route": "", "paired": false})
	for i in range(swarm[3]):
		var route_name := _random_route()
		var at: int = (i + 1) * int(swarm[0]) / (int(swarm[3]) + 1) + i * 2
		plan.insert(at, {"kind": "Fungi", "route": route_name, "paired": true})
		plan.insert(at + 1, {"kind": "Parasite", "route": route_name, "paired": false})
	return plan


func spawn_enemy(kind: String = "", route_name: String = "") -> void:
	if kind == "":
		kind = "Virus"
		var roll := randf()
		if wave >= 3 and roll < 0.28:
			kind = "Shield"
		elif wave >= 2 and roll < 0.55:
			kind = "Bacteria"
	var health := 42.0 + wave * 8.0
	var speed := curve.get_baked_length() * (0.075 + minf(0.035, wave * 0.002))
	match kind:
		"Shield":
			health *= 1.45
			speed *= 0.78
		"Bacteria":
			health *= 0.78
			speed *= 1.28
		"Parasite", "Fungi":
			# Equal speed keeps each pair together.
			health *= 1.5
			speed *= 0.9
	if route_name == "":
		route_name = _random_route()
	add_enemy(kind, route_name, health, speed, KILL_REWARDS[kind])


func _random_route() -> String:
	var route_roll := randf()
	var route_name := "main"
	if wave >= 3 and route_roll < 0.12:
		route_name = "right_entry"
	elif wave >= 2 and route_roll < 0.24:
		route_name = "inner_entry"
	elif route_roll >= 0.24 and route_roll < 0.39:
		route_name = "far_exit"
	elif route_roll >= 0.39 and route_roll < 0.55:
		route_name = "shortcut"
	elif route_roll >= 0.55 and route_roll < 0.71:
		route_name = "near"
	return route_name


func add_enemy(kind: String, route_name: String, health: float, speed: float, reward: int) -> void:
	var root := Node3D.new()
	root.name = kind
	world.add_child(root)
	var visual: Node3D = ENEMY_MODELS[kind].instantiate()
	root.add_child(visual)
	var bar := _box(root, Vector3(0.6, 0.06, 0.06), Vector3(0, 0.65, 0), _material(Color(0.3, 1, 0.35), 0.5))
	var slow_mesh := TorusMesh.new()
	slow_mesh.inner_radius = 0.38
	slow_mesh.outer_radius = 0.43
	var slow_ring := MeshInstance3D.new()
	slow_ring.mesh = slow_mesh
	slow_ring.material_override = _material(Color(0.3, 0.85, 1.0), 1.0)
	slow_ring.position.y = -0.25
	slow_ring.visible = false
	root.add_child(slow_ring)
	next_enemy_id += 1
	enemies.append({
		"id": next_enemy_id, "kind": kind, "route": route_name, "distance": 0.0, "hp": health, "max": health,
		"speed": speed, "reward": reward, "slow": 0.0, "flash": 0.0, "engulfed": false,
		"phase": randf() * TAU, "node": root, "visual": visual, "bar": bar, "slow_ring": slow_ring, "ability": 0.0
	})
	_position_enemy(enemies.back())


func _position_enemy(enemy: Dictionary) -> void:
	var path: Curve3D = routes[enemy.route]
	enemy.node.position = path.sample_baked(clampf(enemy.distance, 0.0, path.get_baked_length())) + Vector3.UP * (1.28 + sin(enemy.phase) * 0.08)
	# A shield sways instead of spinning so that its face stays in view.
	enemy.visual.rotation.y = sin(enemy.phase * 0.4) * 0.5 if enemy.kind == "Shield" else enemy.phase * 0.5
	enemy.visual.scale = Vector3.ONE * (1.35 if enemy.flash > 0 else 1.12)
	enemy.bar.scale.x = maxf(0.0, enemy.hp / enemy.max)
	enemy.slow_ring.visible = enemy.slow > 0.0


func update_pulse(dt: float) -> void:
	pulse_resistance = maxf(0.0, pulse_resistance - dt)
	pulse_clock -= dt
	if pulse_clock <= 0.0:
		pulse_clock = 8.0
		pulse_flash = 1.0
		pulse_resistance = 1.8
		_show_hint("Muscle contraction pushes back and slows invaders!")
		if attack_rules():
			attacker.on_event("pulse")
		for enemy in enemies:
			enemy.distance = maxf(0.0, enemy.distance - curve.get_baked_length() * 0.015)


func update_enemies(dt: float) -> void:
	for i in range(enemies.size() - 1, -1, -1):
		var enemy: Dictionary = enemies[i]
		if enemy.engulfed:
			continue
		var factor := 0.5 if enemy.slow > 0.0 else 1.0
		if pulse_resistance > 0.0:
			factor *= 0.5
		enemy.slow = maxf(0.0, enemy.slow - dt)
		enemy.flash = maxf(0.0, enemy.flash - dt)
		enemy.phase += dt * 4.0
		enemy.distance += enemy.speed * factor * dt
		_position_enemy(enemy)
		if _enemy_escaped(enemy):
			enemy.node.queue_free()
			enemies.remove_at(i)
			if attack_rules():
				attacker.on_escape()
			else:
				hp = maxi(0, hp - (12 if enemy.kind in ["Shield", "Parasite", "Fungi"] else 8))
				if hp <= 0:
					state = "defeat"
			if state != "playing":
				break


func _enemy_escaped(enemy: Dictionary) -> bool:
	if enemy.distance < escape_starts[enemy.route]:
		return false
	var view := get_viewport().get_visible_rect().grow(ESCAPE_MARGIN)
	var screen_pos := camera.unproject_position(enemy.node.global_position)
	return not view.has_point(screen_pos)


func update_towers(dt: float) -> void:
	for tower in towers:
		tower.cool = maxf(0.0, tower.cool - dt)
		tower.deploy = maxf(0.0, tower.deploy - dt)
		tower.node.scale = Vector3.ONE * (1.12 - tower.deploy * 0.7)
		tower.stun = maxf(0.0, tower.stun - dt)
		tower.spores.visible = tower.stun > 0.0
		tower.overheat = maxf(0.0, tower.overheat - dt)
		tower.steam.visible = tower.overheat > 0.0
		if tower.overheat > 0.0:
			tower.steam.rotation.y += dt * 4.0
			tower.steam.position.y = fposmod(tower.steam.position.y + dt * 0.4, 0.3)
		if tower.stun > 0.0:
			tower.spores.rotation.y += dt * 2.5
			continue
		if tower.overheat > 0.0:
			continue
		tower.phase += dt * 3.0
		if tower.kind == "Phagocyte":
			tower.pivot.position.y = sin(tower.phase) * 0.07
			if tower.engulf_id >= 0:
				_update_engulf(tower, dt)
				continue
			tower.pivot.position.x = 0.0
			tower.pivot.position.z = 0.0
			tower.pivot.scale = Vector3.ONE
			tower.digest = maxf(0.0, tower.digest - dt)
			tower.engulf_bubble.visible = tower.digest > 0.0
			if tower.digest > 0.0:
				var churn := sin(tower.phase * 2.5) * 0.08
				tower.pivot.scale = Vector3(1.15 + churn, 1.1 - churn, 1.15 + churn)
				tower.engulf_bubble.scale = Vector3.ONE * (1.15 + churn)
				continue
		var best := -1
		var best_distance := INF
		var best_cover := false
		for i in range(enemies.size()):
			var distance: float = tower.pos.distance_to(enemies[i].node.position)
			if distance >= tower.range or (tower.kind == "Phagocyte" and (enemies[i].engulfed or enemies[i].kind == "Parasite")):
				continue
			# Lasers and freeze towers must fire on a shield in range, covering the germs around it.
			var cover: bool = tower.kind != "Phagocyte" and enemies[i].kind == "Shield"
			if (cover and not best_cover) or (cover == best_cover and distance < best_distance):
				best = i
				best_distance = distance
				best_cover = cover
		if best >= 0:
			var target_pos: Vector3 = enemies[best].node.position
			var direction: Vector3 = target_pos - tower.pos
			if tower.kind == "Phagocyte":
				tower.pivot.rotation.y = atan2(direction.x, direction.z)
			else:
				tower.pivot.rotation.y = -atan2(direction.z, direction.x)
			if tower.cool <= 0.0:
				if tower.kind == "Phagocyte":
					_begin_engulf(tower, enemies[best])
				else:
					_fire(tower, enemies[best])
				tower.cool = tower.rate


func _begin_engulf(tower: Dictionary, enemy: Dictionary) -> void:
	enemy.engulfed = true
	tower.engulf_id = enemy.id
	tower.engulf_time = 0.55
	tower.engulf_start = enemy.node.position
	tower.engulf_bubble.visible = true
	_play_sound(tower.kind)


func _update_engulf(tower: Dictionary, dt: float) -> void:
	var index := -1
	for i in range(enemies.size()):
		if enemies[i].id == tower.engulf_id:
			index = i
			break
	if index < 0:
		tower.engulf_id = -1
		tower.engulf_bubble.visible = false
		return
	tower.engulf_time = maxf(0.0, tower.engulf_time - dt)
	var progress: float = 1.0 - tower.engulf_time / 0.55
	var enemy: Dictionary = enemies[index]
	var center: Vector3 = tower.pos + Vector3.UP * 0.75
	enemy.node.position = tower.engulf_start.lerp(center, smoothstep(0.0, 1.0, progress))
	enemy.visual.scale = Vector3.ONE * lerpf(1.12, 0.15, progress)
	var lunge: Vector3 = (tower.engulf_start - center).normalized() * (0.25 * sin(progress * PI))
	tower.pivot.position.x = lunge.x
	tower.pivot.position.z = lunge.z
	tower.pivot.scale = Vector3(1.0 + 0.18 * sin(progress * PI), 1.0 - 0.1 * sin(progress * PI), 1.0 + 0.18 * sin(progress * PI))
	tower.engulf_bubble.scale = Vector3.ONE * (1.0 + 0.25 * sin(progress * PI))
	if tower.engulf_time <= 0.0:
		enemy.engulfed = false
		tower.engulf_id = -1
		tower.engulf_bubble.visible = false
		var kills_before := kills
		_hit_enemy(index, {"kind": "Phagocyte", "damage": tower.damage})
		if kills > kills_before:
			tower.digest = FUNGI_DIGEST_TIME if enemy.kind == "Fungi" else DIGEST_TIME


func _fire(tower: Dictionary, enemy: Dictionary) -> void:
	_play_sound(tower.kind)
	if online.is_host():
		online.fx.append(["fire", tower.cell_index, enemy.id])
	var projectile := _sphere(world, 0.12, tower.pos + Vector3.UP * 0.7, _material(COLORS[tower.kind], 1.7))
	var origin: Vector3 = tower.pos + Vector3.UP * 0.7
	var direction: Vector3 = enemy.node.position - origin
	if direction.length_squared() > 0.0001:
		var beam := Node3D.new()
		beam.position = origin + direction * 0.5
		beam.quaternion = Quaternion(Vector3.UP, direction.normalized())
		world.add_child(beam)
		_cylinder(beam, 0.035, direction.length(), Vector3.ZERO, _material(COLORS[tower.kind].lightened(0.55), 3.0))
		var halo := _material(Color(COLORS[tower.kind], 0.25), 1.4)
		halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_cylinder(beam, 0.09, direction.length(), Vector3.ZERO, halo)
		effects.append({"node": beam, "life": 0.12, "floating": false, "beam": true})
	shots.append({
		"node": projectile, "target_id": enemy.id, "damage": tower.damage,
		"speed": 17.0 if tower.kind != "Freeze" else 13.0,
		"kind": tower.kind, "life": 2.0, "tower": tower
	})


func update_shots(dt: float) -> void:
	for i in range(shots.size() - 1, -1, -1):
		var shot: Dictionary = shots[i]
		var target_index := -1
		for j in range(enemies.size()):
			if enemies[j].id == shot.target_id:
				target_index = j
				break
		shot.life -= dt
		if target_index < 0 or shot.life <= 0.0:
			shot.node.queue_free()
			shots.remove_at(i)
			continue
		var target_pos: Vector3 = enemies[target_index].node.position
		var delta: Vector3 = target_pos - shot.node.position
		if delta.length() <= shot.speed * dt:
			_hit_enemy(target_index, shot)
			shot.node.queue_free()
			shots.remove_at(i)
		else:
			shot.node.position += delta.normalized() * shot.speed * dt


func _hit_enemy(index: int, shot: Dictionary) -> void:
	var enemy: Dictionary = enemies[index]
	# A phagocyte swallows germs whole, except fungi; parasites resist weapons by hit count.
	var amount: float = shot.damage
	if shot.kind == "Phagocyte":
		amount = enemy.max / FUNGI_BITES if enemy.kind == "Fungi" else enemy.hp
	elif enemy.kind == "Parasite":
		amount = enemy.max / PARASITE_HITS[shot.kind]
	# The attacker's online copy only shows the hit; the defender's game decides damage.
	var mirror := online.is_mirror()
	if not mirror:
		enemy.hp -= amount
	enemy.flash = 0.18
	if shot.kind == "Laser" and shot.get("tower", {}).has("hits") and not mirror:
		shot.tower.hits += 1
		if shot.tower.hits >= LASER_HEAT_HITS:
			shot.tower.hits = 0
			shot.tower.overheat = LASER_COOL_TIME
	if shot.kind == "Freeze":
		enemy.slow = maxf(enemy.slow, 1.7)
	if shot.kind != "Phagocyte":
		var flash := _sphere(world, 0.2, enemy.node.position, _material(COLORS[shot.kind], 1.5))
		effects.append({"node": flash, "life": 0.22, "floating": false})
		for i in range(6):
			var spark := _sphere(world, 0.045, enemy.node.position, _material(COLORS[shot.kind].lightened(0.4), 2.0))
			var direction := Vector3(randf_range(-1, 1), randf_range(0.0, 1.0), randf_range(-1, 1)).normalized()
			effects.append({"node": spark, "life": 0.3, "floating": false, "velocity": direction * randf_range(1.0, 3.0)})
	var damage := Label3D.new()
	damage.text = "-%d" % int(amount)
	damage.font_size = 36
	damage.pixel_size = 0.006
	damage.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	damage.no_depth_test = true
	damage.position = enemy.node.position + Vector3.UP * 0.65
	world.add_child(damage)
	effects.append({"node": damage, "life": 0.65, "floating": true})
	if mirror:
		return
	if enemy.hp <= 0.001:
		credits = mini(credits + enemy.reward, credit_cap())
		kills += 1
		enemy.node.queue_free()
		enemies.remove_at(index)
	elif not enemy.engulfed:
		_position_enemy(enemy)


## The AI defender keeps a lower limit than a human defender.
func credit_cap() -> int:
	return AI_MAX_CREDITS if role == "attacker" and not online_match else DEFENDER_MAX_CREDITS


func _update_effects(dt: float) -> void:
	for i in range(effects.size() - 1, -1, -1):
		effects[i].life -= dt
		if effects[i].floating:
			effects[i].node.position.y += dt * 0.8
		elif effects[i].has("velocity"):
			effects[i].node.position += effects[i].velocity * dt
			effects[i].node.scale = Vector3.ONE * maxf(0.0, effects[i].life / 0.3)
		elif effects[i].get("beam", false):
			var width := maxf(0.0, effects[i].life / 0.12)
			effects[i].node.scale = Vector3(width, 1.0, width)
		else:
			effects[i].node.scale += Vector3.ONE * dt * 4.0
		if effects[i].life <= 0.0:
			effects[i].node.queue_free()
			effects.remove_at(i)


func restart_game() -> void:
	for player in sounds.values():
		player.stop()
		player.stream_paused = false
	for collection in [towers, enemies, shots, effects]:
		for item in collection:
			item.node.queue_free()
		collection.clear()
	for cell in cells:
		cell.used = false
		cell.plus.visible = true
	credits = ONLINE_DEFENDER_START_CREDITS if online_match else DEFENDER_START_CREDITS
	wave_plan.clear()
	hp = 100
	wave = 0
	spawn_left = 0
	spawn_clock = 0.0
	break_clock = 1.0
	pulse_clock = 4.0
	pulse_flash = 0.0
	pulse_resistance = 0.0
	next_enemy_id = 0
	kills = 0
	elapsed = 0.0
	selected = "Phagocyte"
	state = "ready"
	moving_from = -1
	hover_index = -1
	for cell in cells:
		cell.top.material_override = pad_normal
	highlight_muscle("")
	_show_hint("Choose a defender. Protect both exits from every muscle.")
	attacker.reset()
	if role == "attacker":
		credits = 0
		if online_match:
			_show_hint("Plan auto-spawn rules, then press READY. Break through 3 times!")
		else:
			attacker.build_opening_defense()
			_show_hint("Plan auto-spawn rules, then click START. Break through 3 times!")
		hint_time = 7.0
	elif online_match:
		_show_hint("Place your defenders, then press READY. Stop 3 breakthroughs!")
		hint_time = 7.0
	_refresh_hud()
