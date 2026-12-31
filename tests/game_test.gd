extends SceneTree

var game
var failures := 0

func _initialize() -> void:
    call_deferred("run_tests")

func check(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        push_error(message)

func step_strategy(seconds: float) -> void:
    for i in range(int(round(seconds * 10.0))):
        game.attacker._update_strategy(0.1)

func clear_enemies() -> void:
    for enemy in game.enemies:
        enemy.node.queue_free()
    game.enemies.clear()

func test_strategy_and_limits() -> void:
    var attacker = game.attacker
    game.start_role("attacker")
    game._refresh_hud()
    var planner = attacker.planner
    check(planner.visible, "The strategy planner opens before the battle")
    planner.choice_buttons.trigger.start.pressed.emit()
    planner.choice_buttons.unit.Shield.pressed.emit()
    planner.choice_buttons.count[4].pressed.emit()
    planner.choice_buttons.place.inner_entry.pressed.emit()
    planner.add_button.pressed.emit()
    check(attacker.rules.size() == 1 and attacker.rules[0] == {"trigger": "start", "unit": "Shield", "count": 4, "place": "inner_entry"}, "Icon buttons build a strategy rule")
    check(game.enemies.is_empty() and attacker.credits == 3000, "Planning spawns nothing")
    attacker.add_rule("start", "Virus", 3, "all")
    planner.get_node("StartBattle").pressed.emit()
    game._refresh_hud()
    check(game.state == "playing" and not planner.visible, "Start launches the battle and closes the planner")
    step_strategy(0.1)
    check(game.enemies.size() == 4, "Rules run together and all muscles spawn at once")
    var bases_used := {}
    for enemy in game.enemies:
        if enemy.kind == "Virus":
            bases_used["entry" if enemy.route not in ["inner_entry", "right_entry"] else enemy.route] = true
    check(bases_used.size() == 3, "An all-muscle rule uses every muscle")
    step_strategy(3.0)
    check(game.enemies.filter(func(enemy): return enemy.kind == "Shield" and enemy.route == "inner_entry").size() == 4, "A row sends the chosen number from one muscle")
    check(game.enemies.size() == 13 and attacker.credits == 3000 - 600 - 540 and attacker.volleys.is_empty(), "Rows are charged per invader and then stop")

    game.restart_game()
    check(attacker.rules.size() == 2, "The plan is kept for the next battle")
    attacker.rules.clear()
    for trigger in ["timer", "pulse", "clear", "escape", "jam"]:
        attacker.add_rule(trigger, "Virus", 1, "entry")
    attacker.start_battle()
    step_strategy(9.8)
    check(game.enemies.is_empty(), "Timed rules wait for their interval")
    step_strategy(0.4)
    check(game.enemies.size() == 1, "A timed rule fires every 10 seconds")
    clear_enemies()
    step_strategy(0.1)
    check(game.enemies.size() == 1, "A cleared field triggers its rule")
    for trigger in ["pulse", "escape", "jam"]:
        var before: int = game.enemies.size()
        match trigger:
            "pulse":
                game.pulse_clock = 0.01
                game.update_pulse(0.02)
            "escape":
                attacker.on_escape()
            "jam":
                attacker.deploy("Fungi", "entry")
                before += 1
                game.enemies.back().node.position = game.towers.filter(func(tower): return tower.kind == "Laser")[0].pos
                attacker._update_abilities(0.1)
        step_strategy(0.1)
        check(game.enemies.size() == before + 1, "The %s trigger spawns invaders" % trigger)
    for i in range(10):
        attacker.add_rule("start", "Virus", 1, "entry")
    check(attacker.rules.size() == attacker.MAX_RULES, "The number of rules is limited")
    game.restart_game()
    attacker.rules.clear()
    attacker.add_rule("start", "Fungi", 5, "all")
    attacker.start_battle()
    step_strategy(4.0)
    check(game.enemies.size() == 12 and attacker.credits == 0 and attacker.volleys.is_empty(), "Auto spawning stops when credits run out")
    attacker.rules.clear()

    game.start_role("defender")
    check(game.credits == 400, "The defender starts with 400 energy")
    game.spawn_enemy()
    game.credits = 799
    game._hit_enemy(0, {"kind": "Phagocyte", "damage": 0.0})
    check(game.credits == 800, "Kill rewards cannot exceed the limit")
    game.spawn_enemy()
    game.credits = 100
    var reward: int = game.enemies[0].reward
    game._hit_enemy(0, {"kind": "Phagocyte", "damage": 0.0})
    check(game.credits == 100 + reward, "Kills still earn credits below the limit")

    game.build_tower("Laser", 5)
    game.spawn_enemy()
    var laser: Dictionary = game.towers[0]
    var target: Dictionary = game.enemies[0]
    target.hp = 100000.0
    target.max = 100000.0
    for i in range(14):
        game._hit_enemy(0, {"kind": "Laser", "damage": 1.0, "tower": laser})
    check(laser.overheat == 0.0, "A laser keeps firing for 14 hits")
    laser.cool = 0.0
    target.node.position = laser.pos + Vector3(1.0, 0.3, 0.0)
    game.update_towers(0.01)
    check(game.shots.size() == 1 and game.shots[0].tower == laser, "Laser shots count toward their own tower")
    game.update_shots(1.0)
    check(laser.overheat == 2.0 and laser.hits == 0, "The 15th hit overheats a laser")
    laser.cool = 0.0
    target.node.position = laser.pos + Vector3(1.0, 0.3, 0.0)
    game.update_towers(1.9)
    check(game.shots.is_empty() and laser.steam.visible, "A cooling laser does not fire")
    game.update_towers(0.2)
    check(game.shots.size() == 1 and not laser.steam.visible, "The laser fires again after 2 seconds")
    game.restart_game()
    var previous_size := 0
    for number in range(1, game.MAX_WAVES + 1):
        var plan: Array = game._plan_wave(number)
        var kinds: Array = plan.map(func(entry): return entry.kind)
        var pairs: Array = range(plan.size()).filter(func(i): return plan[i].paired)
        check(plan.size() > previous_size, "Wave %d swarms harder than the one before" % number)
        check(kinds.has("Parasite") == (number >= 3) and kinds.has("Fungi") == (number >= 5), "Wave %d has the right special germs" % number)
        check(pairs.is_empty() == (number < 6), "Fungus and parasite pairs start at wave 6 (wave %d)" % number)
        for i in pairs:
            check(plan[i].kind == "Fungi" and plan[i + 1].kind == "Parasite" and plan[i + 1].route == plan[i].route, "A pair shares one route")
        previous_size = plan.size()

    game.build_tower("Phagocyte", 5)
    game.state = "playing"
    game.wave = 3
    attacker.add_rule("jam", "Virus", 1, "entry")
    game.spawn_enemy("Parasite", "main")
    check(game.enemies[0].reward == 7, "Defender kill rewards are reduced")
    game.towers[0].pos = game.enemies[0].node.position
    game.spawn_left = 1
    game.spawn_clock = 100.0
    game._process(0.01)
    check(game.towers.is_empty(), "Parasites eat phagocytes in defender waves")
    game.build_tower("Laser", 5)
    game.spawn_enemy("Fungi", "main")
    game.enemies.back().node.position = game.towers[0].pos
    attacker._update_abilities(0.01)
    check(game.towers[0].stun > 0.0 and attacker.volleys.is_empty(), "Fungi jam weapons in defender waves without running attacker rules")
    attacker.rules.clear()

    game.restart_game()
    for kind in ["Laser", "Freeze", "Phagocyte"]:
        clear_enemies()
        for tower in game.towers.duplicate():
            game.remove_tower(tower)
        game.build_tower(kind, 5)
        var tower: Dictionary = game.towers[0]
        game.spawn_enemy("Virus", "main")
        game.spawn_enemy("Shield", "main")
        game.enemies[0].node.position = tower.pos + Vector3(0.8, 0.3, 0.0)
        game.enemies[1].node.position = tower.pos + Vector3(1.4, 0.3, 0.0)
        tower.cool = 0.0
        game.update_towers(0.01)
        if kind == "Phagocyte":
            check(game.enemies[0].engulfed and not game.enemies[1].engulfed, "A shield does not distract phagocytes")
        else:
            check(game.shots.back().target_id == game.enemies[1].id, "A shield draws %s fire away from nearer germs" % kind)
    game.role = "attacker"
    game.credits = 499
    game.spawn_enemy("Virus", "main")
    game._hit_enemy(game.enemies.size() - 1, {"kind": "Phagocyte", "damage": 0.0})
    check(game.credits == 500, "The AI defender keeps its 500 limit")
    game.show_menu()

func muscle_screen_pos(segment_name: String) -> Vector2:
    for pump in game.muscles:
        if pump.segment == segment_name:
            var mesh: MeshInstance3D = pump.node.find_children("*", "MeshInstance3D", true, false)[0]
            return game.camera.unproject_position(mesh.global_transform * mesh.get_aabb().get_center())
    return Vector2.ZERO

func test_attacker_mode() -> void:
    var attacker = game.attacker
    game.show_menu()
    check(game.state == "menu" and game.towers.is_empty(), "Returning to the menu clears the stage")
    game.menu.get_node("attacker").pressed.emit()
    check(game.role == "attacker" and game.state == "ready" and attacker.credits == 3000, "The attacker starts with 3000 credits")
    check(game.towers.size() == attacker.AI_OPENING.size() and not game.start_button.visible and not game.cards.Laser.visible, "The AI owns the defense")
    var opening: int = game.towers.size()
    var pad_click := InputEventMouseButton.new()
    pad_click.button_index = MOUSE_BUTTON_LEFT
    pad_click.pressed = true
    pad_click.position = game.camera.unproject_position(game.cells[5].pos)
    game._unhandled_input(pad_click)
    check(game.towers.size() == opening, "The attacker cannot place defenders")
    for segment_name in ["entry", "inner_entry", "right_entry"]:
        game.restart_game()
        var muscle_click := InputEventMouseButton.new()
        muscle_click.button_index = MOUSE_BUTTON_LEFT
        muscle_click.pressed = true
        muscle_click.position = muscle_screen_pos(segment_name)
        check(game.pick_muscle(muscle_click.position) == segment_name, "%s muscle can be picked with the mouse" % segment_name)
        game.highlight_muscle(game.pick_muscle(muscle_click.position))
        for pump in game.muscles:
            var mesh: MeshInstance3D = pump.node.find_children("*", "MeshInstance3D", true, false)[0]
            check((mesh.material_overlay != null) == (pump.segment == segment_name), "Only the hovered muscle is highlighted")
        attacker.select_unit("Shield")
        game._unhandled_input(muscle_click)
        check(game.enemies.size() == 1 and game.enemies[0].kind == "Shield" and game.enemies[0].route in attacker.BASES[segment_name].routes and attacker.credits == 2850, "Clicking the %s muscle spawns the chosen invader there" % segment_name)
    check(game.pick_muscle(Vector2(5, 5)) == "", "Empty space is not a muscle")
    game.restart_game()
    check(game.muscles.all(func(pump): return pump.node.find_children("*", "MeshInstance3D", true, false)[0].material_overlay == null), "Restart clears the muscle highlight")
    check(attacker.deploy("Shield", "right_entry") and attacker.credits == 2850 and game.state == "playing", "Deploying charges credits and starts the battle")
    check(game.enemies[0].route == "right_entry" and game.towers.size() == opening, "Invaders leave from the chosen muscle")
    check(not attacker.deploy("Virus", "right_entry"), "Deployment has a short cooldown")
    attacker.cooldown = 0.0
    attacker.credits = 100
    check(not attacker.deploy("Fungi", "entry") and attacker.credits == 100, "Unaffordable invaders are refused")

    game.enemies[0].distance = game.routes.right_entry.get_baked_length() - 0.001
    game.update_enemies(0.1)
    check(attacker.escapes == 1 and attacker.credits == 1100 and attacker.bonus == 1000 and game.hp == 100, "An escape pays a 1000 credit bonus")
    for i in range(2):
        attacker.cooldown = 0.0
        attacker.deploy("Virus", "right_entry")
        game.enemies.back().distance = game.routes.right_entry.get_baked_length() - 0.001
        game.update_enemies(0.1)
    check(game.state == "victory" and attacker.escapes == 3, "Three escapes win for the attacker")
    game._refresh_hud()
    check(game.overlay_title.text.contains("ATTACKER WINS"), "The victory screen names the attacker")

    game.restart_game()
    check(game.role == "attacker" and attacker.credits == 3000 and attacker.escapes == 0 and game.towers.size() == opening, "Restart keeps the attacker role")
    attacker.deploy("Parasite", "entry")
    var parasite: Dictionary = game.enemies[0]
    var phagocyte: Dictionary = game.towers.filter(func(tower): return tower.kind == "Phagocyte")[0]
    var laser: Dictionary = game.towers.filter(func(tower): return tower.kind == "Laser")[0]
    parasite.node.position = phagocyte.pos + Vector3(1.0, 0.3, 0.0)
    phagocyte.cool = 0.0
    game.update_towers(0.01)
    check(not parasite.engulfed, "Phagocytes cannot engulf parasites")
    attacker._update_abilities(0.1)
    check(not game.towers.has(phagocyte) and not game.cells[phagocyte.cell_index].used and game.towers.size() == opening - 1, "A parasite destroys a nearby phagocyte")
    parasite.ability = 0.0
    parasite.node.position = laser.pos
    for tower in game.towers.filter(func(tower): return tower.kind == "Phagocyte"):
        tower.pos += Vector3(100.0, 0.0, 0.0)
    attacker._update_abilities(0.1)
    check(game.towers.has(laser), "Parasites cannot destroy weapons")
    for weapon_hits in [["Laser", 6], ["Freeze", 12]]:
        game.restart_game()
        attacker.deploy("Parasite", "entry")
        for i in range(weapon_hits[1]):
            check(game.enemies.size() == 1, "A parasite survives %d %s hits" % [i, weapon_hits[0]])
            game._hit_enemy(0, {"kind": weapon_hits[0], "damage": 1000.0})
        check(game.enemies.is_empty(), "%s kills a parasite on hit %d" % weapon_hits)
    game.restart_game()
    attacker.deploy("Parasite", "entry")
    game._hit_enemy(0, {"kind": "Freeze", "damage": 4.4})
    check(game.enemies[0].slow > 0.0, "Freeze slows a parasite")

    game.restart_game()
    attacker.deploy("Fungi", "entry")
    var fungus: Dictionary = game.enemies[0]
    phagocyte = game.towers.filter(func(tower): return tower.kind == "Phagocyte")[0]
    laser = game.towers.filter(func(tower): return tower.kind == "Laser")[0]
    fungus.node.position = laser.pos
    attacker._update_abilities(0.1)
    var jammed: Array = game.towers.filter(func(tower): return tower.stun > 0.0)
    check(jammed.size() == 1 and jammed[0].kind != "Phagocyte" and jammed[0].stun >= 3.0 and jammed[0].stun <= 5.0, "Fungi jam one weapon for 3 to 5 seconds")
    var weapon: Dictionary = jammed[0]
    weapon.cool = 0.0
    fungus.node.position = weapon.pos
    game.update_towers(0.01)
    check(weapon.cool == 0.0 and weapon.spores.visible, "A jammed weapon cannot fire")
    game.update_towers(5.0)
    check(weapon.stun == 0.0 and not weapon.spores.visible, "Jammed weapons recover")
    fungus.ability = 0.0
    fungus.node.position = phagocyte.pos
    for tower in game.towers.filter(func(tower): return tower.kind != "Phagocyte"):
        tower.pos += Vector3(100.0, 0.0, 0.0)
    attacker._update_abilities(0.1)
    check(phagocyte.stun == 0.0, "Fungi cannot stop a phagocyte")

    game.restart_game()
    attacker.deploy("Shield", "entry")
    game.credits = 200
    attacker.ai_clock = 0.0
    attacker._update_ai(0.1)
    check(game.towers.size() == opening + 1 and game.credits < 200, "The AI builds more defenses during an attack")

    game.restart_game()
    attacker.credits = 60
    attacker.deploy("Virus", "entry")
    attacker.check_defeat()
    check(game.state == "playing", "Invaders still on the field keep the attack alive")
    game._fire({"pos": game.enemies[0].node.position, "kind": "Laser", "damage": 10000.0}, game.enemies[0])
    game.update_shots(0.1)
    attacker.check_defeat()
    check(game.state == "defeat", "A broke attacker with no invaders loses")
    game.show_menu()


func run_tests() -> void:
    root.size = Vector2i(1280, 720)
    game = load("res://Main.tscn").instantiate()
    root.add_child(game)
    game.set_process(false)
    await physics_frame

    check(game.state == "menu" and game.menu.visible, "The game opens on the role selection page")
    game.menu.get_node("defender").pressed.emit()
    check(game.role == "defender" and game.state == "ready" and not game.menu.visible, "Choosing Defender starts the defense mode")
    check(game is Node3D and game.camera is Camera3D, "The stage must be a 3D scene with a camera")
    check(game.cells.size() == game.CELL_COUNT and game.cells[0].body is StaticBody3D, "Every route must provide physical build pads")
    var main_path: Curve3D = game.routes.main
    var shortcut: Curve3D = game.routes.shortcut
    check(game.point_at(0.0).distance_to(game.point_at(1.0)) > 4.0, "Entrance and exit must be separate")
    check(game.segments.shortcut.get_baked_length() < game.segments.main.get_baked_length() * 0.8, "The shortcut must be materially shorter than the main route")
    check(main_path.sample_baked(0.0).distance_to(shortcut.sample_baked(0.0)) < 0.01, "Both routes start at the entrance")
    check(main_path.sample_baked(main_path.get_baked_length()).distance_to(shortcut.sample_baked(shortcut.get_baked_length())) < 0.01, "Both routes end at the exit")
    check(main_path.sample_baked(2.0).distance_to(shortcut.sample_baked(2.0)) < 0.05, "Both routes share the entrance segment")
    check(main_path.sample_baked(main_path.get_baked_length() - 2.0).distance_to(shortcut.sample_baked(shortcut.get_baked_length() - 2.0)) < 0.05, "Both routes share the exit segment")
    for route_name in ["shortcut", "near"]:
        var path: Curve3D = game.routes[route_name]
        check(path.sample_baked(0.0).distance_to(main_path.sample_baked(0.0)) < 0.01 and path.sample_baked(path.get_baked_length()).distance_to(main_path.sample_baked(main_path.get_baked_length())) < 0.01, "Every branch connects the common entrance and exit")
    for spec in [["main", "entry", "right_escape"], ["shortcut", "entry", "right_escape"], ["near", "entry", "right_escape"], ["far_exit", "entry", "left_escape"], ["inner_entry", "inner_entry", "right_escape"], ["right_entry", "right_entry", "right_escape"]]:
        var path: Curve3D = game.routes[spec[0]]
        check(path.sample_baked(0.0).distance_to(game._point_on(game.segments[spec[1]], 0.0)) < 0.01, "%s starts at its muscle" % spec[0])
        check(path.sample_baked(path.get_baked_length()).distance_to(game._point_on(game.segments[spec[2]], 1.0)) < 0.01, "%s ends at its exit" % spec[0])
        for sample in range(41):
            var point: Vector3 = path.sample_baked(path.get_baked_length() * sample / 40.0)
            var closest := INF
            for segment in game.segments.values():
                closest = minf(closest, point.distance_to(segment.get_closest_point(point)))
            check(closest < 0.2, "%s remains on a visible vessel" % spec[0])
    check(game.muscles.size() == 4 and game.muscles[0].scale.x > 1.0, "The three entry muscles and supporting muscle network are present")
    var support: Dictionary = game.muscles[3]
    check(support.segment == "" and support.ring == null, "The supporting muscle network does not create an entry point")
    check(support.node.find_children("*", "MeshInstance3D", true, false).size() == 1, "The supporting branches form a single joined mesh")
    check(support.node.find_children("*", "CollisionObject3D", true, false).is_empty(), "Supporting tissue does not obstruct placement")
    for pump in game.muscles:
        for mesh in pump.node.find_children("*", "MeshInstance3D", true, false):
            check(mesh.get_active_material(0).vertex_color_use_as_albedo, "Muscle tissue displays its Blender vertex colors")
    for label in game.world.find_children("*", "Label3D", true, false):
        check(label.text not in ["EXIT", "ENTRANCE"], "Entrance and exit labels are not displayed")
    check(game.pad_normal.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and game.pad_normal.albedo_color.a < 0.5, "Placement cells must be translucent")
    var cell_ranges := [[0, game.MAIN_CELL_COUNT], [game.MAIN_CELL_COUNT, game.MAIN_CELL_COUNT + game.BRANCH_CELL_COUNT], [game.MAIN_CELL_COUNT + game.BRANCH_CELL_COUNT, game.MAIN_CELL_COUNT + 2 * game.BRANCH_CELL_COUNT]]
    var next_cell: int = game.MAIN_CELL_COUNT + 2 * game.BRANCH_CELL_COUNT
    for key in game.EXTRA_CELLS:
        cell_ranges.append([next_cell, next_cell + game.EXTRA_CELLS[key]])
        next_cell += game.EXTRA_CELLS[key]
    check(next_cell == game.CELL_COUNT, "All new branch cells are included")
    for cell_range in cell_ranges:
        check(is_zero_approx(game.cells[cell_range[0]].start) and is_equal_approx(game.cells[cell_range[1] - 1].end, 1.0), "Placement cells span their complete vessel segment")
        for i in range(cell_range[0], cell_range[1] - 1):
            check(is_equal_approx(game.cells[i].end, game.cells[i + 1].start), "Adjacent placement cells must meet without gaps")
            var vertices: PackedVector3Array = game.cells[i].top.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            var next_vertices: PackedVector3Array = game.cells[i + 1].top.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            for side in range(7):
                var edge: Vector3 = game.cells[i].body.to_global(vertices[vertices.size() - 7 + side])
                var next_edge: Vector3 = game.cells[i + 1].body.to_global(next_vertices[side])
                check(edge.distance_to(next_edge) < 0.001, "Adjacent cell mesh edges must touch")
    for i in range(game.cells.size()):
        var cell_screen: Vector2 = game.camera.unproject_position(game.cells[i].pos)
        check(cell_screen.x >= 0.0 and cell_screen.x < 1280.0 and cell_screen.y >= 115.0 and cell_screen.y < 590.0 and game.pick_cell(cell_screen) == i, "Build pad %d must be visible and independently clickable" % i)
    var first_vertices: PackedVector3Array = game.cells[0].top.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
    check(first_vertices[3].y > first_vertices[0].y + 0.1, "Placement cells curve over the rounded vessel")
    var first_material: ShaderMaterial = game.vessel_materials[0]
    game.elapsed = 1.0
    game._animate_world()
    check(is_equal_approx(float(first_material.get_shader_parameter("pulse_time")), 1.0) and not is_equal_approx(game.muscle.scale.x, game.muscles[0].scale.x), "Vessel and muscle animate between pulses")
    var screen_pos: Vector2 = game.camera.unproject_position(game.cells[5].pos)
    check(game.pick_cell(screen_pos) == 5, "A screen click must select the corresponding 3D pad")
    var ray_origin: Vector3 = game.camera.project_ray_origin(screen_pos)
    var ray_end: Vector3 = ray_origin + game.camera.project_ray_normal(screen_pos) * 100.0
    var ray_query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
    var ray_hit: Dictionary = game.get_world_3d().direct_space_state.intersect_ray(ray_query)
    check(not ray_hit.is_empty() and ray_hit.collider.get_meta("cell_index", -1) == 5, "Cells retain physical raycast surfaces")
    var click := InputEventMouseButton.new()
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    click.position = screen_pos
    game._unhandled_input(click)
    check(game.state == "playing" and game.wave == 1, "Clicking a pad places a defender and starts wave one")
    check(game.credits == 350 and game.cells[5].used and game.towers[0].node is Node3D, "Placement creates a 3D defender and charges energy")
    check(game.towers[0].pivot.get_child(0).scene_file_path.ends_with("phagocyte.glb"), "The placed defender uses the Blender model")
    check(game.cells[5].body.get_child(0).scene_file_path.ends_with("build_pad.glb"), "Build pads use the Blender model")
    game._handle_cell_click(5)
    game._handle_cell_click(6)
    check(not game.cells[5].used and game.cells[6].used and game.towers[0].cell_index == 6 and game.credits == 350, "Defenders can move to another pad for free")
    check(game.towers[0].node.position.distance_to(game.cells[6].pos + Vector3.UP * 0.16) < 0.001, "Moving updates the 3D defender position")
    game.selected = "Laser"
    game.credits = 70
    game.place_tower(7)
    check(game.towers.size() == 1 and not game.cells[7].used, "Unaffordable placement must fail")
    game._toggle_pause()
    var paused_wave: int = game.wave
    var paused_elapsed: float = game.elapsed
    game._process(2.0)
    check(game.state == "paused" and game.wave == paused_wave and game.elapsed == paused_elapsed, "Pause freezes gameplay and vessel animation")
    game._toggle_pause()

    seed(12345)
    for spawn_wave in [1, 2]:
        game.restart_game()
        game.state = "playing"
        game.wave = spawn_wave
        var unlocked := {}
        for i in range(80):
            game.spawn_enemy()
            unlocked[game.enemies.back().route] = true
        check(not unlocked.has("right_entry") and unlocked.has("inner_entry") == (spawn_wave >= 2), "New muscle spawners unlock on their announced waves")
    game.restart_game()
    game.state = "playing"
    game.wave = 3
    var seen_routes := {}
    var seen_spawn_kinds := {}
    for i in range(160):
        game.spawn_enemy()
        var enemy: Dictionary = game.enemies.back()
        seen_routes[enemy.route] = true
        seen_spawn_kinds[enemy.route + ":" + enemy.kind] = true
        var spawn_path: Curve3D = game.routes[enemy.route]
        check(enemy.node.position.distance_to(spawn_path.sample_baked(0.0) + Vector3.UP * (1.28 + sin(enemy.phase) * 0.08)) < 0.01, "Enemies spawn at the beginning of their selected route")
        enemy.distance = game.segments.entry.get_baked_length() + 1.0
        game._position_enemy(enemy)
        check(enemy.node.position.distance_to(game.routes[enemy.route].sample_baked(enemy.distance) + Vector3.UP * (1.28 + sin(enemy.phase) * 0.08)) < 0.01, "Enemies follow their selected route")
    for route_name in game.routes:
        check(seen_routes.has(route_name), "Enemies can choose the %s route" % route_name)
    for route_name in ["inner_entry", "right_entry"]:
        check(seen_spawn_kinds.has(route_name + ":Shield") and seen_spawn_kinds.has(route_name + ":Virus"), "Both shields and viruses spawn at %s" % route_name)
    game.restart_game()
    game.state = "playing"
    game.wave = 1
    game.spawn_enemy()
    game.enemies[0].route = "main"
    game.enemies[0].distance = game.curve.get_baked_length() * 0.3
    var initial_distance: float = game.enemies[0].distance
    game.pulse_clock = 0.01
    game.update_pulse(0.02)
    check(is_equal_approx(game.enemies[0].distance, initial_distance - game.curve.get_baked_length() * 0.015), "Muscle pulse pushes enemies backward")
    check(game.pulse_resistance > 0.0, "Pulse applies ongoing resistance")
    game._animate_world()
    for pump in game.muscles:
        check(pump.node.scale.x < pump.scale.x and (pump.ring == null or pump.ring.visible), "Pulse visibly contracts every 3D muscle")
    var previous_elapsed: float = game.elapsed
    game.elapsed = PI
    game._animate_world()
    var support_mesh: MeshInstance3D = game.muscles[3].node.find_children("*", "MeshInstance3D", true, false)[0]
    var support_edge: Vector3 = support_mesh.to_global(Vector3(support_mesh.get_aabb().position.x, 0, 0))
    check(game.camera.unproject_position(support_edge).x < 0.0, "Supporting tissue reaches beyond the screen during contraction")
    game.elapsed = previous_elapsed
    game.spawn_enemy()
    var speed: float = game.enemies[1].speed
    game.update_enemies(1.0)
    check(is_equal_approx(game.enemies[1].distance, speed * 0.5), "New enemies are affected during a pulse")
    game.enemies[1].slow = 1.0
    var previous_distance: float = game.enemies[1].distance
    game.update_enemies(0.5)
    check(is_equal_approx(game.enemies[1].distance - previous_distance, speed * 0.25 * 0.5), "Freeze and pulse resistance stack")
    check(game.enemies[1].slow_ring.visible, "Frozen enemies visibly react")

    game.restart_game()
    game.place_tower(5)
    game.spawn_enemy()
    var phagocyte: Dictionary = game.towers[0]
    var prey: Dictionary = game.enemies[0]
    prey.kind = "Fungi"
    prey.hp = 270.0
    prey.max = 270.0
    prey.node.position = phagocyte.pos + Vector3(3.0, 0.0, 0.0)
    phagocyte.cool = 0.0
    game.update_towers(0.01)
    check(not prey.engulfed and game.shots.is_empty(), "A distant enemy cannot be engulfed or shot by a phagocyte")
    prey.node.position = phagocyte.pos + Vector3(1.0, 0.3, 0.0)
    phagocyte.cool = 0.0
    game.update_towers(0.01)
    check(prey.engulfed and phagocyte.engulf_bubble.visible and game.shots.is_empty(), "A nearby germ is engulfed without a projectile")
    var prey_distance: float = prey.distance
    var prey_position: Vector3 = prey.node.position
    game.update_enemies(0.2)
    game.update_towers(0.2)
    check(is_equal_approx(prey.distance, prey_distance) and prey.node.position.distance_to(prey_position) > 0.1 and prey.visual.scale.x < 1.12, "Engulfing holds, pulls and shrinks the prey")
    game.update_towers(0.4)
    check(not prey.engulfed and is_equal_approx(prey.hp, 180.0) and not phagocyte.engulf_bubble.visible and phagocyte.digest == 0.0, "Fungi survive the first bite")
    for bite in range(2):
        check(game.enemies.size() == 1, "Fungi survive %d bites" % (bite + 1))
        prey.node.position = phagocyte.pos + Vector3(1.0, 0.3, 0.0)
        phagocyte.cool = 0.0
        game.update_towers(0.01)
        game.update_towers(0.6)
    check(game.enemies.is_empty() and game.kills == 1 and phagocyte.digest == 5.0, "The third bite swallows fungi and starts a 5 second digestion")
    phagocyte.digest = 0.0
    game.spawn_enemy()
    prey = game.enemies[0]
    prey.kind = "Shield"
    prey.node.position = phagocyte.pos + Vector3(1.0, 0.3, 0.0)
    phagocyte.cool = 0.0
    var engulf_reward: int = game.credits + prey.reward
    game.update_towers(0.01)
    game.update_towers(0.6)
    check(game.enemies.is_empty() and game.credits == engulf_reward and phagocyte.digest == 3.0, "One bite swallows a germ and starts a 3 second digestion")
    game.spawn_enemy()
    prey = game.enemies[0]
    prey.node.position = phagocyte.pos + Vector3(1.0, 0.3, 0.0)
    game.update_towers(2.9)
    check(not prey.engulfed and phagocyte.engulf_bubble.visible, "A digesting phagocyte stops and waits")
    game.update_towers(0.2)
    check(prey.engulfed, "The phagocyte eats again after digesting")
    prey.node.queue_free()
    game.enemies.clear()
    game.update_towers(0.1)
    check(phagocyte.engulf_id == -1 and not phagocyte.engulf_bubble.visible, "Engulfing safely stops if another defender removes the prey")

    game.restart_game()
    game.state = "playing"
    game.wave = 1
    game.spawn_enemy()
    var target: Dictionary = game.enemies[0]
    check(target.visual.scene_file_path.ends_with("virus.glb"), "Enemies use the Blender model")
    target.hp = 1.0
    game._fire({"pos": target.node.position, "kind": "Laser", "damage": 5.0}, target)
    check(game.effects.size() == 1 and game.effects[0].get("beam", false), "Laser fire creates an animated beam")
    game.credits = 100
    var before: int = game.credits
    game.update_shots(0.1)
    check(game.enemies.is_empty() and game.credits > before and game.kills == 1, "Projectile kills its target and awards energy")
    game.spawn_enemy()
    target = game.enemies[0]
    game._fire({"pos": target.node.position, "kind": "Laser", "damage": 1000.0}, target)
    target.node.queue_free()
    game.enemies.clear()
    game.spawn_enemy()
    var health: float = game.enemies[0].hp
    game.update_shots(0.1)
    check(game.enemies[0].hp == health and game.shots.is_empty(), "A lost target cannot damage another enemy")
    game.enemies[0].distance = game.routes[game.enemies[0].route].get_baked_length() - 0.001
    game.hp = 1
    game.update_enemies(1.0)
    check(game.state == "defeat" and game.hp == 0, "Escaping enemies can defeat the player")

    for route_name in game.routes:
        game.restart_game()
        game.state = "playing"
        game.wave = 1
        game.spawn_enemy()
        game.enemies[0].route = route_name
        game.enemies[0].distance = game.routes[route_name].get_baked_length() - 0.001
        game.update_enemies(0.1)
        check(game.enemies.is_empty() and game.hp == 92, "An enemy reaching the exit via %s must deal damage" % route_name)

    for route_name in game.routes:
        game.restart_game()
        game.state = "playing"
        game.wave = 1
        game.spawn_enemy()
        var enemy: Dictionary = game.enemies[0]
        enemy.route = route_name
        if route_name in ["main", "far_exit"]:
            enemy.kind = "Shield"
        enemy.speed = 0.0
        enemy.phase = 0.0
        var path: Curve3D = game.routes[route_name]
        var view: Rect2 = game.get_viewport().get_visible_rect().grow(game.ESCAPE_MARGIN)
        var crossing: float = game.escape_starts[route_name]
        while crossing < path.get_baked_length() and view.has_point(game.camera.unproject_position(path.sample_baked(crossing) + Vector3.UP * 1.28)):
            crossing += 0.1
        check(crossing < path.get_baked_length(), "%s leaves the screen before its route ends" % route_name)
        enemy.distance = crossing - 0.2
        game.update_enemies(0.0)
        check(game.enemies.size() == 1 and game.hp == 100, "Visible %s invaders have not escaped" % route_name)
        enemy.distance = crossing + 0.2
        game.update_enemies(0.0)
        var expected_hp := 88 if route_name in ["main", "far_exit"] else 92
        check(game.enemies.is_empty() and game.hp == expected_hp, "%s invaders escape after leaving the screen" % route_name)

    for kind in ["Phagocyte", "Laser", "Freeze"]:
        game.restart_game()
        game.selected = kind
        game.place_tower(5)
        game.spawn_enemy()
        game.enemies[0].node.position = game.towers[0].pos + Vector3(1.0, 0.3, 0.0)
        game.towers[0].cool = 0.0
        game.update_towers(0.01)
        for other in game.sounds:
            check(game.sounds[other].playing == (other == kind), "A %s attack plays only its own sound (%s)" % [kind, other])

    game.restart_game()
    check(game.sounds.values().all(func(player): return not player.playing), "Restart silences defender sounds")
    check(game.state == "ready" and game.hp == 100 and game.towers.is_empty() and game.enemies.is_empty(), "Restart resets gameplay")
    game.state = "playing"
    game.wave = game.MAX_WAVES
    game.spawn_left = 0
    game.break_clock = 0.01
    game.update_wave(0.02)
    check(game.state == "victory", "Clearing the last wave wins")

    for run_seed in [41, 12345, 90210]:
        seed(run_seed)
        game.restart_game()
        game.selected = "Laser"
        game.place_tower(1)
        game.place_tower(28)
        var build_order = [23, 15, 8, 30, 4, 19, 25, 11, 27, 0, 3, 6, 9, 12, 14, 17, 20, 22, 26, 29, 31]
        var next_build := 0
        for step in range(12000):
            if game.state != "playing":
                break
            if next_build < build_order.size() and game.credits >= 75:
                game.selected = "Laser"
                game.place_tower(build_order[next_build])
                next_build += 1
            game._process(0.1)
            if step % 100 == 0:
                await process_frame
        check(game.state == "victory" and game.wave == 10, "A ten-wave run should be winnable with earned energy (seed %d)" % run_seed)

    test_attacker_mode()
    test_strategy_and_limits()

    if failures == 0:
        print("All 3D gameplay checks passed.")
    # Let the audio thread release active playbacks before exiting.
    for player in game.sounds.values():
        player.stop()
    await create_timer(0.2).timeout
    game.queue_free()
    await process_frame
    quit(1 if failures else 0)
