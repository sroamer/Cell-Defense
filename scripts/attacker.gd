extends Node
## Attacker role: the player sends invaders from the muscles against an AI defender.

const START_CREDITS := 3000
const ESCAPE_BONUS := 1000
const ESCAPES_TO_WIN := 3
const DEPLOY_COOLDOWN := 0.6

const UNIT_ORDER := ["Virus", "Bacteria", "Shield", "Parasite", "Fungi"]
# speed is a fraction of the main route per second; bounty is what the AI earns for a kill.
const UNITS := {
	"Virus": {"cost": 60, "hp": 90.0, "speed": 0.085, "bounty": 8, "trait": "Cheap swarm"},
	"Bacteria": {"cost": 90, "hp": 85.0, "speed": 0.125, "bounty": 11, "trait": "Very fast"},
	"Shield": {"cost": 150, "hp": 290.0, "speed": 0.062, "bounty": 20, "trait": "Draws weapon fire"},
	"Parasite": {"cost": 220, 	"hp": 240.0, "speed": 0.078, "bounty": 28, "trait": "Eats phagocytes"},
		"Fungi": {"cost": 250, "hp": 270.0, "speed": 0.068, "bounty": 32, "trait": "Jams weapons"}
}
const BASES := {
		"entry": {"name": "Big Muscle", "routes": ["main", "shortcut", "near", "far_exit"]},
		"inner_entry": {"name": "Inner Muscle", "routes": ["inner_entry"]},
		"right_entry": {"name": "Right Muscle", "routes": ["right_entry"]}
}

const PARASITE_REACH := 2.4
const PARASITE_REST := 1.5
const FUNGI_REACH := 3.6
const FUNGI_REST := 6.0
const STUN_MIN := 3.0
const STUN_MAX := 5.0

const AI_OPENING := [["Phagocyte", "right_entry"], ["Phagocyte", "inner_entry"], ["Laser", "right_entry"], ["Laser", "inner_entry"], ["Freeze", ""], ["Laser", "entry"], ["Phagocyte", "entry"]]
const AI_RESERVE := 200
const AI_CYCLE := ["Laser", "Phagocyte", "Laser", "Freeze"]
const AI_MAX_TOWERS := 12
const AI_INCOME := 7.0
const AI_BUILD_INTERVAL := 2.0

const PLANNER := preload("res://scripts/planner.gd")
# Auto-spawn rules: every rule listens for one trigger, and all matching rules run side by side.
const TRIGGERS := {
	"start": {"label": "Start", "text": "At battle start", "tip": "Once, when the battle starts"},
	"timer": {"label": "10 sec", "text": "Every 10 seconds", "tip": "Repeats every 10 seconds"},
	"pulse": {"label": "Pulse", "text": "After a muscle pulse", "tip": "Repeats after each muscle contraction"},
	"clear": {"label": "Cleared", "text": "When the field is clear", "tip": "When none of your invaders are left"},
	"escape": {"label": "Escape", "text": "After an escape", "tip": "Follow up each breakthrough"},
	"jam": {"label": "Jammed", "text": "When a weapon jams", "tip": "Rush in while fungi hold a weapon"}
}
const COUNTS := [1, 3, 4, 5]
const PLACES := ["entry", "inner_entry", "right_entry", "all"]
const MAX_RULES := 6
const TIMER_INTERVAL := 10.0
const ROW_GAP := 0.45

var game
var credits := START_CREDITS
var bonus := 0
var escapes := 0
var selected := "Virus"
var cooldown := 0.0
var ai_income := 0.0
var ai_clock := 0.0
var ai_builds := 0

var panel: Control
var unit_buttons: Dictionary = {}
var spawn_label: Label
var planner: PLANNER
var planner_button: Button
var planner_open := true
var rules: Array = []
var volleys: Array = []
var timer_clock := TIMER_INTERVAL
var field_busy := false


func reset() -> void:
	credits = START_CREDITS
	bonus = 0
	escapes = 0
	selected = "Virus"
	cooldown = 0.0
	ai_income = 0.0
	ai_clock = AI_BUILD_INTERVAL
	ai_builds = 0
	# Rules are kept so a plan can be retried or adjusted after each battle.
	volleys.clear()
	timer_clock = TIMER_INTERVAL
	field_busy = false
	planner_open = true


func build_opening_defense() -> void:
	# Each side muscle gets a phagocyte and a laser before the shared vessel is reinforced.
	for entry in AI_OPENING:
		game.build_tower(entry[0], _best_cell(entry[0], BASES[entry[1]].routes if entry[1] != "" else []))
	game.credits = AI_RESERVE


func deploy(kind: String, segment_name: String) -> bool:
	if game.online.is_mirror():
		return game.online.send_spawn(kind, segment_name)
	if game.state not in ["ready", "playing"] or cooldown > 0.0:
		return false
	if not _spawn(kind, segment_name):
		game._show_hint("Not enough credits for %s." % kind)
		return false
	cooldown = DEPLOY_COOLDOWN
	game._show_hint("%s deployed from the %s!" % [kind, BASES[segment_name].name])
	start_battle()
	return true


func _spawn(kind: String, segment_name: String) -> bool:
	var unit: Dictionary = UNITS[kind]
	if credits < unit.cost:
		return false
	credits -= unit.cost
	var routes: Array = BASES[segment_name].routes
	var route_name: String = routes[randi() % routes.size()]
	game.add_enemy(kind, route_name, unit.hp, game.curve.get_baked_length() * unit.speed, unit.bounty)
	field_busy = true
	return true


func start_battle() -> void:
	if game.state != "ready":
		return
	if game.online_match:
		game.online.toggle_ready()
		return
	game.state = "playing"
	on_event("start")


func add_rule(trigger: String, unit: String, count: int, place: String) -> bool:
	if rules.size() >= MAX_RULES:
		return false
	rules.append({"trigger": trigger, "unit": unit, "count": count, "place": place})
	return true


func rule_text(rule: Dictionary) -> String:
	var place: String = "all muscles" if rule.place == "all" else BASES[rule.place].name
	return "%s: %d x %s from %s" % [TRIGGERS[rule.trigger].text, rule.count, rule.unit, place]


func rule_cost(rule: Dictionary) -> int:
	return UNITS[rule.unit].cost * rule.count * (BASES.size() if rule.place == "all" else 1)


func on_event(trigger: String) -> void:
	for rule in rules:
		# A rule still sending its previous row does not stack another one.
		if rule.trigger == trigger and not volleys.any(func(volley): return is_same(volley.rule, rule)):
			volleys.append({"rule": rule, "remaining": rule.count, "clock": 0.0})


func select_unit(kind: String) -> void:
	selected = kind
	game._show_hint("%s ready. Click a muscle to spawn it." % kind)


func update(dt: float) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	_update_strategy(dt)
	_update_abilities(dt)
	_update_income(dt)
	# Online, the defender is the other player.
	if not game.online_match:
		_update_ai(dt)


func _update_strategy(dt: float) -> void:
	timer_clock -= dt
	if timer_clock <= 0.0:
		timer_clock += TIMER_INTERVAL
		on_event("timer")
	if field_busy and game.enemies.is_empty() and volleys.is_empty():
		field_busy = false
		on_event("clear")
	for i in range(volleys.size() - 1, -1, -1):
		var volley: Dictionary = volleys[i]
		volley.clock -= dt
		if volley.clock > 0.0:
			continue
		volley.clock = ROW_GAP
		volley.remaining -= 1
		var places: Array = BASES.keys() if volley.rule.place == "all" else [volley.rule.place]
		for place in places:
			if not _spawn(volley.rule.unit, place):
				volley.remaining = 0
				game._show_hint("Not enough credits for the auto %s." % volley.rule.unit)
		if volley.remaining <= 0:
			volleys.remove_at(i)


func on_escape() -> void:
	escapes += 1
	credits += ESCAPE_BONUS
	bonus += ESCAPE_BONUS
	if escapes >= ESCAPES_TO_WIN:
		game.state = "victory"
	else:
		game._show_hint("Breakthrough! +%d credit bonus." % ESCAPE_BONUS)
		on_event("escape")


func check_defeat() -> void:
	if game.state == "playing" and game.enemies.is_empty() and credits < UNITS[UNIT_ORDER[0]].cost:
		game.state = "defeat"


func _update_abilities(dt: float) -> void:
	for enemy in game.enemies:
		if enemy.kind not in ["Parasite", "Fungi"] or enemy.engulfed:
			continue
		enemy.ability = maxf(0.0, enemy.ability - dt)
		if enemy.ability > 0.0:
			continue
		if enemy.kind == "Parasite":
			var prey := _nearest_tower(enemy.node.position, ["Phagocyte"], PARASITE_REACH)
			if not prey.is_empty():
				enemy.ability = PARASITE_REST
				_burst(prey.pos + Vector3.UP * 0.7, Color(0.45, 1.0, 0.3))
				game.remove_tower(prey)
				_announce("A parasite destroyed a phagocyte!")
		else:
			var weapon := _nearest_tower(enemy.node.position, ["Laser", "Freeze"], FUNGI_REACH)
			if not weapon.is_empty():
				enemy.ability = FUNGI_REST
				weapon.stun = randf_range(STUN_MIN, STUN_MAX)
				_burst(weapon.pos + Vector3.UP * 0.9, Color(1.0, 0.82, 0.25))
				_announce("Fungal spores jammed a weapon!")
				# Waves in defender mode use these abilities too, but never the attacker's rules.
				if game.attack_rules():
					on_event("jam")


func _nearest_tower(from: Vector3, kinds: Array, reach: float) -> Dictionary:
	var best := {}
	var best_distance := reach
	for tower in game.towers:
		if tower.kind not in kinds or tower.stun > 0.0:
			continue
		var distance: float = tower.pos.distance_to(from)
		if distance < best_distance:
			best = tower
			best_distance = distance
	return best


func _announce(text: String) -> void:
	game._show_hint(text)
	if game.online.is_host():
		game.online.fx.append(["msg", text])


func _burst(pos: Vector3, color: Color) -> void:
	if game.online.is_host():
		game.online.fx.append(["burst", pos.x, pos.y, pos.z, color.to_html()])
	for i in range(10):
		var spore: MeshInstance3D = game._sphere(game.world, 0.07, pos, game._material(color, 1.5))
		var direction := Vector3(randf_range(-1, 1), randf_range(0.0, 1.0), randf_range(-1, 1)).normalized()
		game.effects.append({"node": spore, "life": 0.3, "floating": false, "velocity": direction * randf_range(1.0, 3.0)})


func _update_income(dt: float) -> void:
	# Income only flows while invaders are on the field, so waiting never strengthens the defense.
	if not game.enemies.is_empty():
		ai_income += AI_INCOME * dt
		var whole := int(ai_income)
		game.credits = mini(game.credits + whole, game.credit_cap())
		ai_income -= whole


func _update_ai(dt: float) -> void:
	ai_clock -= dt
	if ai_clock > 0.0 or game.towers.size() >= AI_MAX_TOWERS:
		return
	var kind := _ai_choice()
	if game.credits < game.COST[kind]:
		return
	var index := _best_cell(kind)
	if index < 0:
		return
	game.credits -= game.COST[kind]
	game.build_tower(kind, index)
	ai_builds += 1
	ai_clock = AI_BUILD_INTERVAL


func _ai_choice() -> String:
	var parasites := 0
	var fungi := 0
	for enemy in game.enemies:
		parasites += int(enemy.kind == "Parasite")
		fungi += int(enemy.kind == "Fungi")
	if parasites > fungi:
		return "Laser"
	if fungi > parasites:
		return "Phagocyte"
	return AI_CYCLE[ai_builds % AI_CYCLE.size()]


## Picks the free pad covering the most vessel, favoring the road ahead of current invaders.
func _best_cell(kind: String, only_routes: Array = []) -> int:
	var reach: float = 1.7 if kind == "Phagocyte" else 5.7
	var samples: Array = []
	for route_name in game.routes:
		if not only_routes.is_empty() and route_name not in only_routes:
			continue
		var path: Curve3D = game.routes[route_name]
		var distance := 1.0
		while distance < game.escape_starts[route_name]:
			var weight := 0.15
			for enemy in game.enemies:
				if enemy.route == route_name and distance > enemy.distance + 2.0:
					weight += 1.0
			samples.append([path.sample_baked(distance) + Vector3.UP * 1.28, weight])
			distance += 1.0
	var best := -1
	var best_score := -INF
	for i in range(game.cells.size()):
		if game.cells[i].used:
			continue
		var pos: Vector3 = game.cells[i].pos
		var score := 0.0
		for sample in samples:
			if pos.distance_to(sample[0]) < reach:
				score += sample[1]
		for tower in game.towers:
			if tower.pos.distance_to(pos) < 3.0:
				score *= 0.7
		if score > best_score:
			best = i
			best_score = score
	return best


func make_hud() -> void:
	panel = Control.new()
	panel.name = "AttackerPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game.hud.add_child(panel)
	var icons := {
		"Virus": preload("res://art/icons/virus.svg"),
		"Bacteria": preload("res://art/icons/bacteria.svg"),
		"Shield": preload("res://art/icons/shield.svg"),
		"Parasite": preload("res://art/icons/parasite.svg"),
		"Fungi": preload("res://art/icons/fungi.svg")
	}
	for i in range(UNIT_ORDER.size()):
		var kind: String = UNIT_ORDER[i]
		var button := _button(Vector2(20 + i * 163, 578), Vector2(155, 128), select_unit.bind(kind))
		var icon := TextureRect.new()
		icon.position = Vector2(56, 6)
		icon.size = Vector2(44, 44)
		icon.texture = icons[kind]
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(icon)
		_caption(button, 52, 16, "%s  [%d]" % [kind, i + 1])
		_caption(button, 77, 13, UNITS[kind].trait).add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
		_caption(button, 100, 16, "%d credits" % UNITS[kind].cost).add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
		unit_buttons[kind] = button
	spawn_label = game._ui_label(panel, Vector2(850, 590), Vector2(410, 62), 17)
	spawn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	planner_button = _button(Vector2(940, 660), Vector2(230, 46), toggle_planner)
	planner_button.text = "STRATEGY  [Tab]"
	planner_button.icon = preload("res://art/icons/when_timer.svg")
	planner_button.expand_icon = true
	planner = PLANNER.new()
	planner.attacker = self
	planner.game = game
	panel.add_child(planner)


func toggle_planner() -> void:
	if game.state == "ready" and not (game.online_match and game.online.locked()):
		planner_open = not planner_open


func refresh_hud() -> void:
	panel.visible = game.role == "attacker" and game.state != "menu"
	planner.visible = panel.visible and game.state == "ready" and planner_open
	planner_button.visible = game.state == "ready"
	if game.hover_muscle == "":
		spawn_label.text = "Click a muscle to spawn: %s" % selected
	else:
		spawn_label.text = "Spawn %s from the %s" % [selected, BASES[game.hover_muscle].name]
	if not rules.is_empty():
		spawn_label.text += "\nAuto-spawn rules: %d" % rules.size()
	for kind in UNIT_ORDER:
		var tint := Color(0.4, 1.0, 0.7) if kind == selected else Color.WHITE
		unit_buttons[kind].modulate = tint if credits >= UNITS[kind].cost else tint.darkened(0.5)


func _button(pos: Vector2, size: Vector2, action: Callable) -> Button:
	var button := Button.new()
	button.position = pos
	button.size = size
	button.focus_mode = Control.FOCUS_NONE
	game._style_button(button)
	button.pressed.connect(action)
	panel.add_child(button)
	return button


func _caption(parent: Control, y: float, font_size: int, text: String) -> Label:
	var label: Label = game._ui_label(parent, Vector2(4, y), Vector2(147, 23), font_size)
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
