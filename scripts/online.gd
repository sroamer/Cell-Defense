extends Node
## Online matches through the Stiray platform. The platform server owns the room, ready state,
## countdown and rematch. The defender's game simulates the battle and streams it to the attacker.

const DEVICE_KEY := "@stiray/guest-device"
const OLD_DEVICE_KEY := "@immune-platform/guest-device"
const NAME_KEY := "@stiray/player-name"
const SNAPSHOT_INTERVAL := 1.0 / 15.0
const ROOM_LIST_INTERVAL := 3.0
const COUNTDOWN := 6.0
const STALL_AFTER := 2.0
const OTHER := {"attacker": "defender", "defender": "attacker"}
const PLAN_NAMES := {"attacker": "attack strategy", "defender": "defense strategy"}

var game
var base_url := ""
var room: Dictionary = {}
var player_name := ""
var device := ""
var socket: WebSocketPeer
var request: Dictionary = {}
var hello: Dictionary = {}
var solo_rules: Array = []
var fx: Array = []
var result_sent := false
var snapshot_clock := 0.0
var countdown_left := 0.0
var list_clock := 0.0
var silence := 0.0

var auth_request: HTTPRequest
var list_request: HTTPRequest
var name_edit: LineEdit
var message_label: Label
var join_panel: Panel
var join_list: VBoxContainer
var join_empty: Label
var bar: Panel
var bar_label: Label
var bar_detail: Label
var ready_button: Button
var countdown_label: Label


func _ready() -> void:
	if OS.has_feature("web"):
		# Rooms only exist when Stiray serves the game.
		if str(JavaScriptBridge.eval("window.location.pathname", true)).begins_with("/games/"):
			base_url = str(JavaScriptBridge.eval("window.location.origin", true))
	else:
		base_url = OS.get_environment("STIRAY_URL").trim_suffix("/")
	auth_request = HTTPRequest.new()
	auth_request.timeout = 10.0
	auth_request.request_completed.connect(_signed_in)
	add_child(auth_request)
	list_request = HTTPRequest.new()
	list_request.timeout = 10.0
	list_request.request_completed.connect(_rooms_listed)
	add_child(list_request)


func available() -> bool:
	return base_url != ""


func is_host() -> bool:
	return game.online_match and game.role == "defender"


func is_mirror() -> bool:
	return game.online_match and game.role == "attacker"


func phase() -> String:
	return room.get("phase", "")


func _player(role: String) -> Dictionary:
	var player = room.get("players", {}).get(role)
	return player if player is Dictionary else {}


## Setup cannot change once this player is ready or the countdown runs.
func locked() -> bool:
	return phase() == "countdown" or (phase() in ["waiting", "setup"] and _player(game.role).get("ready", false))


func create_room(role: String) -> void:
	_open({"type": "create", "role": role})


func join_room(id: String) -> void:
	_open({"type": "join", "room": id})


func toggle_ready() -> void:
	if phase() not in ["waiting", "setup"]:
		return
	var ready: bool = not _player(game.role).get("ready", false)
	var message := {"type": "ready", "ready": ready}
	if game.role == "attacker":
		message["rules"] = game.attacker.rules
		game.attacker.planner_open = not ready
	game.moving_from = -1
	_send(message)


func request_rematch() -> void:
	if phase() == "finished":
		_send({"type": "rematch"})


func send_spawn(kind: String, place: String) -> bool:
	var attacker = game.attacker
	if phase() != "battle" or game.state != "playing":
		game._show_hint("Invaders can be spawned once the battle starts.")
		return false
	if attacker.cooldown > 0.0:
		return false
	if attacker.credits < attacker.UNITS[kind].cost:
		game._show_hint("Not enough credits for %s." % kind)
		return false
	attacker.cooldown = attacker.DEPLOY_COOLDOWN
	_send({"type": "cmd", "unit": kind, "place": place})
	game._show_hint("%s deployed from the %s!" % [kind, attacker.BASES[place].name])
	return true


func leave(message := "") -> void:
	_send({"type": "leave"})
	_close()
	room = {}
	fx.clear()
	if game.online_match:
		game.online_match = false
		game.attacker.rules = solo_rules
		game.attacker.planner._rebuild()
		game.show_menu()
	_show_message(message)


func _open(next: Dictionary) -> void:
	if not available() or game.online_match:
		return
	_close()
	request = next
	join_panel.hide()
	var typed := name_edit.text.strip_edges()
	_store(NAME_KEY, typed)
	hello = {"type": "hello", "name": typed}
	_show_message("Connecting…")
	if device == "":
		device = _stored(DEVICE_KEY)
		if device == "":
			device = _stored(OLD_DEVICE_KEY)
		if device == "":
			device = Crypto.new().generate_random_bytes(16).hex_encode()
		_store(DEVICE_KEY, device)
	auth_request.cancel_request()
	var error := auth_request.request(base_url + "/v2/account/authenticate/device?create=true",
		["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify({"id": device}))
	if error != OK:
		_show_message("Could not reach Stiray.")


func _signed_in(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var reply = JSON.parse_string(body.get_string_from_utf8())
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary or not reply.has("token"):
		_show_message("Could not sign in to Nakama (%d)." % code)
		return
	hello["token"] = reply.token
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.outbound_buffer_size = 1 << 20
	# "http" becomes "ws" and "https" becomes "wss".
	if socket.connect_to_url("ws" + base_url.trim_prefix("http") + "/rooms/ws") != OK:
		socket = null
		_show_message("Could not open the room connection.")


func _send(message: Dictionary) -> void:
	if socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(message))


func _close() -> void:
	auth_request.cancel_request()
	if socket != null:
		socket.close()
		# Flush the close frame before the peer is dropped.
		socket.poll()
		socket = null


func _process(dt: float) -> void:
	if join_panel != null and join_panel.visible and game.state == "menu":
		list_clock -= dt
		if list_clock <= 0.0:
			list_clock = ROOM_LIST_INTERVAL
			list_request.request(base_url + "/api/rooms")
	countdown_left = maxf(0.0, countdown_left - dt)
	silence += dt
	_poll()
	if is_host() and phase() == "battle":
		_stream(dt)


func _poll() -> void:
	var peer := socket
	if peer == null:
		return
	peer.poll()
	if peer.get_ready_state() == WebSocketPeer.STATE_OPEN and not hello.is_empty():
		peer.send_text(JSON.stringify(hello))
		hello = {}
	# A handled message may close or replace the socket.
	while socket == peer and peer.get_available_packet_count() > 0:
		var message = JSON.parse_string(peer.get_packet().get_string_from_utf8())
		if message is Dictionary:
			_handle(message)
	if socket == peer and peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		socket = null
		leave("Connection to the room was lost.")


func _handle(message: Dictionary) -> void:
	match message.get("type", ""):
		"welcome":
			player_name = message.name
			_send(request)
		"room":
			_update_room(message.room)
		"cmd":
			if is_host() and game.state == "playing":
				game.attacker.cooldown = 0.0
				game.attacker.deploy(message.unit, message.place)
		"state":
			if is_mirror() and phase() == "battle" and message.data is Dictionary:
				_apply(message.data)
		"error":
			if game.online_match:
				game._show_hint(message.message)
			else:
				_close()
				_show_message(message.message)


func _update_room(next: Dictionary) -> void:
	var previous := phase()
	room = next
	var current := phase()
	if not game.online_match:
		solo_rules = game.attacker.rules.duplicate(true)
		game.online_match = true
		_show_message("")
		game.start_role(room.you)
	elif current in ["waiting", "setup"] and previous in ["battle", "finished"]:
		game.restart_game()
	if current == previous:
		return
	if previous == "countdown" and current == "waiting":
		game.attacker.planner_open = true
	match current:
		"countdown":
			countdown_left = COUNTDOWN
			game.attacker.planner_open = false
			game.moving_from = -1
		"battle":
			_start_battle()
		"finished":
			game.state = "victory" if room.winner == "attacker" else "defeat"
			game.attacker.planner_open = false


func _start_battle() -> void:
	game.state = "playing"
	game.attacker.planner_open = false
	result_sent = false
	snapshot_clock = 0.0
	silence = 0.0
	fx.clear()
	game._show_hint("The battle begins!")
	if is_host():
		var rules: Array = room.get("rules", [])
		for rule in rules:
			rule.count = int(rule.count)
		game.attacker.rules = rules
		game.attacker.on_event("start")


func _stream(dt: float) -> void:
	if game.state in ["victory", "defeat"]:
		if not result_sent:
			result_sent = true
			_send({"type": "result", "winner": "attacker" if game.state == "victory" else "defender", "data": _snapshot()})
		return
	snapshot_clock -= dt
	if snapshot_clock <= 0.0:
		snapshot_clock = SNAPSHOT_INTERVAL
		_send({"type": "state", "data": _snapshot()})


func _snapshot() -> Dictionary:
	var attacker = game.attacker
	var enemies: Array = game.enemies.map(func(e):
		return [e.id, e.kind, e.route, snappedf(e.distance, 0.01), snappedf(e.hp, 0.1), e.max, e.speed, snappedf(e.slow, 0.01), e.engulfed])
	var towers: Array = game.towers.map(func(t):
		return [t.cell_index, t.kind, snappedf(t.stun, 0.01), snappedf(t.overheat, 0.01), t.engulf_id, snappedf(t.digest, 0.01), snappedf(t.pivot.rotation.y, 0.01)])
	var data := {
		"p": game.pulse_clock, "a": [attacker.credits, attacker.bonus, attacker.escapes],
		"e": enemies, "t": towers, "fx": fx.duplicate()
	}
	fx.clear()
	return data


func _apply(data: Dictionary) -> void:
	silence = 0.0
	if data.p > game.pulse_clock + 1.0:
		game.pulse_flash = 1.0
		game._show_hint("Muscle contraction pushes back and slows invaders!")
	game.pulse_clock = data.p
	game.attacker.credits = int(data.a[0])
	game.attacker.bonus = int(data.a[1])
	game.attacker.escapes = int(data.a[2])
	_apply_enemies(data.e)
	_apply_towers(data.t)
	for event in data.fx:
		match event[0]:
			"fire":
				var tower := _tower_at(int(event[1]))
				var enemy := _enemy(int(event[2]))
				if not tower.is_empty() and not enemy.is_empty():
					game._fire(tower, enemy)
			"burst":
				game.attacker._burst(Vector3(event[1], event[2], event[3]), Color(event[4]))
			"msg":
				game._show_hint(event[1])


func _apply_enemies(list: Array) -> void:
	var known := {}
	for enemy in game.enemies:
		known[enemy.id] = enemy
	var next: Array = []
	for item in list:
		var id := int(item[0])
		var enemy: Dictionary = known.get(id, {})
		if enemy.is_empty():
			game.add_enemy(item[1], item[2], item[5], item[6], 0)
			enemy = game.enemies.pop_back()
			enemy.id = id
			enemy.distance = item[3]
		known.erase(id)
		enemy.target = item[3]
		enemy.hp = item[4]
		enemy.slow = item[7]
		enemy.engulfed = item[8]
		next.append(enemy)
	for enemy in known.values():
		enemy.node.queue_free()
	game.enemies = next


func _apply_towers(list: Array) -> void:
	var wanted := {}
	for item in list:
		wanted[int(item[0])] = item
	for i in range(game.towers.size() - 1, -1, -1):
		var tower: Dictionary = game.towers[i]
		if not wanted.has(tower.cell_index) or wanted[tower.cell_index][1] != tower.kind:
			game.remove_tower(tower)
	for cell in wanted:
		var item: Array = wanted[cell]
		var tower := _tower_at(cell)
		if tower.is_empty():
			game.build_tower(item[1], cell)
			tower = game.towers.back()
		tower.stun = item[2]
		tower.overheat = item[3]
		tower.digest = item[5]
		tower.pivot.rotation.y = item[6]
		var prey := int(item[4])
		if prey >= 0 and prey != tower.get("last_prey", -1):
			var enemy := _enemy(prey)
			if not enemy.is_empty():
				tower.last_prey = prey
				game._begin_engulf(tower, enemy)


func _tower_at(cell: int) -> Dictionary:
	for tower in game.towers:
		if tower.cell_index == cell:
			return tower
	return {}


func _enemy(id: int) -> Dictionary:
	for enemy in game.enemies:
		if enemy.id == id:
			return enemy
	return {}


## Animates the attacker's copy of the battle between snapshots. Outcomes come from the defender.
func mirror_update(dt: float) -> void:
	game.attacker.cooldown = maxf(0.0, game.attacker.cooldown - dt)
	game.pulse_clock = maxf(0.0, game.pulse_clock - dt)
	for enemy in game.enemies:
		enemy.flash = maxf(0.0, enemy.flash - dt)
		enemy.phase += dt * 4.0
		if not enemy.engulfed:
			enemy.distance = lerpf(enemy.distance, enemy.get("target", enemy.distance), minf(1.0, dt * 12.0))
			game._position_enemy(enemy)
	for tower in game.towers:
		tower.deploy = maxf(0.0, tower.deploy - dt)
		tower.node.scale = Vector3.ONE * (1.12 - tower.deploy * 0.7)
		tower.spores.visible = tower.stun > 0.0
		tower.spores.rotation.y += dt * 2.5
		tower.steam.visible = tower.overheat > 0.0
		tower.steam.rotation.y += dt * 4.0
		if tower.kind != "Phagocyte":
			continue
		tower.phase += dt * 3.0
		tower.pivot.position.y = sin(tower.phase) * 0.07
		if tower.engulf_id >= 0:
			game._update_engulf(tower, dt)
			continue
		tower.pivot.position.x = 0.0
		tower.pivot.position.z = 0.0
		tower.pivot.scale = Vector3.ONE * (1.15 if tower.digest > 0.0 else 1.0)
		tower.engulf_bubble.visible = tower.digest > 0.0
	game.update_shots(dt)


func make_ui() -> void:
	if not available():
		return
	var menu: Control = game.menu
	for i in range(2):
		var role: String = ["defender", "attacker"][i]
		var button := _button(menu, Vector2(270 + i * 390, 550), Vector2(350, 48), "CREATE ONLINE ROOM", create_room.bind(role))
		button.name = "Create_" + role
	_button(menu, Vector2(510, 610), Vector2(260, 48), "JOIN A ROOM", _show_rooms)
	name_edit = LineEdit.new()
	name_edit.position = Vector2(510, 668)
	name_edit.size = Vector2(260, 40)
	name_edit.max_length = 20
	name_edit.placeholder_text = "Your name (optional)"
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.text = _stored(NAME_KEY)
	menu.add_child(name_edit)
	message_label = game._ui_label(menu, Vector2(140, 206), Vector2(1000, 28), 17)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))

	join_panel = game._ui_panel(Vector2(320, 120), Vector2(640, 500))
	join_panel.reparent(menu)
	join_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style: StyleBoxFlat = game._ui_style(Color(0.03, 0.04, 0.1, 1.0), Color(0.3, 0.58, 0.79), 19)
	join_panel.add_theme_stylebox_override("panel", style)
	var title: Label = game._ui_label(join_panel, Vector2(20, 14), Vector2(600, 32), 24)
	title.text = "OPEN ROOMS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(20, 60)
	scroll.size = Vector2(600, 360)
	join_panel.add_child(scroll)
	join_list = VBoxContainer.new()
	join_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(join_list)
	join_empty = game._ui_label(join_panel, Vector2(20, 180), Vector2(600, 32), 17)
	join_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(join_panel, Vector2(240, 434), Vector2(160, 48), "CLOSE", join_panel.hide)
	join_panel.hide()

	bar = game._ui_panel(Vector2(140, 78), Vector2(1000, 52))
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar_label = game._ui_label(bar, Vector2(14, 2), Vector2(810, 24), 16)
	bar_detail = game._ui_label(bar, Vector2(14, 26), Vector2(810, 22), 14)
	bar_detail.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	ready_button = _button(bar, Vector2(834, 6), Vector2(156, 40), "READY", toggle_ready)
	bar.hide()
	countdown_label = game._ui_label(game.hud, Vector2(240, 250), Vector2(800, 200), 64)
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	countdown_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
	countdown_label.add_theme_constant_override("outline_size", 12)
	countdown_label.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.08))
	countdown_label.hide()


## Follows a "?online=create&role=…" or "?online=join&room=…" link from the platform.
func open_link() -> void:
	if not OS.has_feature("web") or not available():
		return
	# A long first frame would count against the sign-in timeout.
	for i in range(3):
		await get_tree().process_frame
	var query := {}
	for pair in str(JavaScriptBridge.eval("window.location.search", true)).trim_prefix("?").split("&", false):
		var parts := pair.split("=")
		if parts.size() == 2:
			query[parts[0]] = parts[1].uri_decode()
	if not query.has("online"):
		return
	# A reload must not create or join again.
	JavaScriptBridge.eval("window.history.replaceState(null, '', window.location.pathname)", true)
	if query.online == "create" and query.get("role", "") in OTHER:
		create_room(query.role)
	elif query.online == "join" and query.has("room"):
		join_room(query.room)


func refresh_hud() -> void:
	if bar == null:
		return
	var online: bool = game.online_match
	bar.visible = online and game.state != "menu"
	countdown_label.visible = online and phase() == "countdown"
	if game.attacker.planner != null:
		var start: Button = game.attacker.planner.get_node("StartBattle")
		start.text = "READY [Space]" if online else "START [Space]"
	if not bar.visible:
		return
	var mine := _player(game.role)
	var other := _player(OTHER[game.role])
	var other_name: String = other.get("name", "your opponent")
	var setting_up: bool = phase() in ["waiting", "setup"]
	ready_button.visible = setting_up
	ready_button.text = "CANCEL READY" if mine.get("ready", false) else "READY [Space]"
	countdown_label.text = "BATTLE STARTS IN\n%d" % int(ceil(countdown_left))
	var status := ""
	if other.is_empty():
		status = "Waiting for another player to join as %s…" % OTHER[game.role]
	elif setting_up:
		if other.get("ready", false):
			status = "%s completed setup and is ready to start." % other_name
		else:
			status = "%s is setting up the %s…" % [other_name, PLAN_NAMES[OTHER[game.role]]]
	elif phase() == "countdown":
		status = "Both players are ready!"
	elif phase() == "battle":
		status = "%s is %sing." % [other_name, "attack" if game.role == "defender" else "defend"]
		if is_mirror() and silence > STALL_AFTER:
			status = "Waiting for %s's game… (it pauses while its window is hidden)" % other_name
	else:
		status = "Battle over."
	bar_label.text = "ROOM %s  ·  %s (you, %s)  ·  %s" % [room.get("id", ""), player_name, game.role, status]
	var detail: String = room.get("notice", "")
	if setting_up:
		var own := "You are ready." if mine.get("ready", false) else "Set up your %s, then press READY." % PLAN_NAMES[game.role]
		detail = own if detail == "" else detail + "  " + own
	bar_detail.text = detail

	if phase() != "finished":
		return
	var won: bool = room.winner == game.role
	game.overlay_title.text = "VICTORY! You beat %s" % other_name if won else "DEFEAT. %s wins" % other_name
	game.overlay_button.disabled = mine.get("rematch", false)
	if mine.get("rematch", false):
		game.overlay_button.text = "WAITING FOR REPLY…"
	else:
		game.overlay_button.text = "ACCEPT REMATCH" if other.get("rematch", false) else "REMATCH"


func _show_rooms() -> void:
	for child in join_list.get_children():
		child.queue_free()
	join_empty.text = "Looking for rooms…"
	list_clock = 0.0
	join_panel.show()


func _rooms_listed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var rooms = JSON.parse_string(body.get_string_from_utf8())
	for child in join_list.get_children():
		join_list.remove_child(child)
		child.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not rooms is Array:
		join_empty.text = "Could not load the room list."
		return
	join_empty.text = "" if not rooms.is_empty() else "No open rooms yet. Create one!"
	for item in rooms:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 52)
		button.focus_mode = Control.FOCUS_NONE
		button.text = "Join %s  (room %s) as %s" % [item.host, item.id, item.openRole]
		game._style_button(button)
		button.pressed.connect(join_room.bind(item.id))
		join_list.add_child(button)


func _show_message(message: String) -> void:
	if message_label != null:
		message_label.text = message


func _button(parent: Control, pos: Vector2, area: Vector2, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.position = pos
	button.size = area
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	game._style_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _stored(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var value = JavaScriptBridge.eval("window.localStorage.getItem(%s)" % JSON.stringify(key), true)
	return "" if value == null else str(value)


func _store(key: String, value: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.localStorage.setItem(%s, %s)" % [JSON.stringify(key), JSON.stringify(value)], true)
