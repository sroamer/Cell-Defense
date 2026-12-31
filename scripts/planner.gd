extends Panel
## Pre-battle strategy builder: pick WHEN, WHAT, HOW MANY and WHERE with icon buttons.

const TRIGGER_ICONS := {
	"start": preload("res://art/icons/when_start.svg"),
	"timer": preload("res://art/icons/when_timer.svg"),
	"pulse": preload("res://art/icons/when_pulse.svg"),
	"clear": preload("res://art/icons/when_clear.svg"),
	"escape": preload("res://art/icons/when_escape.svg"),
	"jam": preload("res://art/icons/when_jam.svg")
}
const UNIT_ICONS := {
	"Virus": preload("res://art/icons/virus.svg"),
	"Bacteria": preload("res://art/icons/bacteria.svg"),
	"Shield": preload("res://art/icons/shield.svg"),
	"Parasite": preload("res://art/icons/parasite.svg"),
	"Fungi": preload("res://art/icons/fungi.svg")
}
const PLACE_ICONS := {
	"entry": preload("res://art/icons/muscle_big.svg"),
	"inner_entry": preload("res://art/icons/muscle_inner.svg"),
	"right_entry": preload("res://art/icons/muscle_right.svg"),
	"all": preload("res://art/icons/muscle_all.svg")
}
const PLACE_LABELS := {"entry": "Big", "inner_entry": "Inner", "right_entry": "Right", "all": "All at once"}

var attacker
var game
var choice := {"trigger": "start", "unit": "Virus", "count": 3, "place": "entry"}
var choice_buttons: Dictionary = {}
var preview: Label
var total: Label
var add_button: Button
var rule_list: Control


func _ready() -> void:
	name = "Planner"
	position = Vector2(100, 124)
	size = Vector2(1080, 446)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", game._ui_style(Color(0.03, 0.04, 0.1, 0.96), Color(0.3, 0.58, 0.79), 19))
	_text(self, Vector2(16, 8), Vector2(670, 30), 20, "PLAN YOUR ATTACK - rules spawn invaders for you")
	_row(0, "1  WHEN", "trigger", attacker.TRIGGERS.keys())
	_row(1, "2  WHAT", "unit", attacker.UNIT_ORDER)
	_row(2, "3  HOW MANY\n    in a row", "count", attacker.COUNTS)
	_row(3, "4  WHERE", "place", attacker.PLACES)
	preview = _text(self, Vector2(16, 382), Vector2(500, 52), 15, "")
	add_button = _button(self, Vector2(524, 382), Vector2(146, 48), "+ ADD RULE", _add)
	add_button.name = "AddRule"

	_text(self, Vector2(700, 8), Vector2(360, 30), 20, "YOUR STRATEGY")
	rule_list = Control.new()
	rule_list.position = Vector2(700, 44)
	rule_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule_list)
	total = _text(self, Vector2(700, 338), Vector2(364, 42), 14, "")
	_button(self, Vector2(700, 382), Vector2(92, 48), "CLEAR", _clear)
	_button(self, Vector2(798, 382), Vector2(110, 48), "CLOSE [Tab]", attacker.toggle_planner)
	var start := _button(self, Vector2(914, 382), Vector2(150, 48), "START [Space]", attacker.start_battle)
	start.name = "StartBattle"
	start.icon = TRIGGER_ICONS.start
	start.add_theme_constant_override("icon_max_width", 24)
	start.size = Vector2(150, 48)
	_rebuild()


func _row(row: int, title: String, key: String, values: Array) -> void:
	var y := 46 + row * 84
	_text(self, Vector2(16, y + 18), Vector2(120, 50), 15, title)
	var group := ButtonGroup.new()
	choice_buttons[key] = {}
	for i in range(values.size()):
		var value = values[i]
		var button := _button(self, Vector2(134 + i * 90, y), Vector2(84, 76), "", _choose.bind(key, value))
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = value == choice[key]
		button.add_theme_stylebox_override("pressed", game._ui_style(Color(0.08, 0.36, 0.3), Color(0.45, 1.0, 0.7)))
		button.add_theme_stylebox_override("hover_pressed", game._ui_style(Color(0.1, 0.42, 0.35), Color(0.6, 1.0, 0.8)))
		match key:
			"trigger":
				_icon(button, TRIGGER_ICONS[value], attacker.TRIGGERS[value].label)
				button.tooltip_text = attacker.TRIGGERS[value].tip
			"unit":
				_icon(button, UNIT_ICONS[value], value)
				button.tooltip_text = "%s - %d credits" % [attacker.UNITS[value].trait, attacker.UNITS[value].cost]
			"count":
				button.text = "x%d" % value
				button.add_theme_font_size_override("font_size", 26)
				button.tooltip_text = "Send %d, one after another" % value
			"place":
				_icon(button, PLACE_ICONS[value], PLACE_LABELS[value])
				button.tooltip_text = "Every muscle together" if value == "all" else "From the %s" % attacker.BASES[value].name
		choice_buttons[key][value] = button


func _icon(button: Button, texture: Texture2D, text: String) -> void:
	button.icon = texture
	button.text = text
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", 38)


func _choose(key: String, value) -> void:
	choice[key] = value
	_update_text()


func _add() -> void:
	attacker.add_rule(choice.trigger, choice.unit, choice.count, choice.place)
	_rebuild()


func _remove(index: int) -> void:
	attacker.rules.remove_at(index)
	_rebuild()


func _clear() -> void:
	attacker.rules.clear()
	_rebuild()


func _rebuild() -> void:
	for child in rule_list.get_children():
		rule_list.remove_child(child)
		child.queue_free()
	for i in range(attacker.rules.size()):
		var rule: Dictionary = attacker.rules[i]
		var y := i * 48
		var picture := TextureRect.new()
		picture.position = Vector2(0, y + 6)
		picture.size = Vector2(32, 32)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.texture = UNIT_ICONS[rule.unit]
		rule_list.add_child(picture)
		var text := _text(rule_list, Vector2(38, y), Vector2(276, 46), 13, attacker.rule_text(rule))
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_button(rule_list, Vector2(322, y + 4), Vector2(42, 38), "X", _remove.bind(i))
	if attacker.rules.is_empty():
		var empty := _text(rule_list, Vector2(0, 20), Vector2(360, 120), 15, "No rules yet.\n\nPick one button in each row, then\npress + ADD RULE. Rules with the same\nWHEN run together.\n\nOr just click muscles yourself.")
		empty.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	_update_text()


func _update_text() -> void:
	preview.text = "%s\nCost each time: %d credits" % [attacker.rule_text(choice), attacker.rule_cost(choice)]
	add_button.disabled = attacker.rules.size() >= attacker.MAX_RULES
	var opening := 0
	for rule in attacker.rules:
		if rule.trigger == "start":
			opening += attacker.rule_cost(rule)
	total.text = "Rules %d / %d\nOpening wave: %d of %d credits" % [attacker.rules.size(), attacker.MAX_RULES, opening, attacker.START_CREDITS]


func _text(parent: Control, pos: Vector2, area: Vector2, font_size: int, text: String) -> Label:
	var label: Label = game._ui_label(parent, pos, area, font_size)
	label.text = text
	return label


func _button(parent: Control, pos: Vector2, area: Vector2, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.position = pos
	button.size = area
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	game._style_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
