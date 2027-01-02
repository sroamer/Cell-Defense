extends SceneTree
## End-to-end online match: two games play through a running Stiray server and Nakama.
## Set STIRAY_URL (e.g. http://localhost:8090), then run with --headless --script res://tests/online_test.gd

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
	else:
		print("ok - ", message)

func until(condition: Callable, what: String, seconds := 60.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			check(false, "Timed out waiting for " + what)
			return false
		await process_frame
	return true

func make_game(player: String):
	var game = load("res://Main.tscn").instantiate()
	root.add_child(game)
	game.online.name_edit.text = player
	return game

func run() -> void:
	if OS.get_environment("STIRAY_URL") == "":
		push_error("Set STIRAY_URL to a running Stiray server.")
		quit(1)
		return
	var attacker = make_game("Ann")
	var defender = make_game("Dan")
	# Loading the scenes stalls a frame, which would count against request timeouts.
	for i in range(5):
		await process_frame

	# The attacker hosts, plans and readies while waiting.
	attacker.online.create_room("attacker")
	if not await until(func(): return attacker.online.phase() == "waiting", "the room"):
		return finish()
	check(attacker.online_match and attacker.role == "attacker", "The host enters the room as attacker")
	check(attacker.towers.is_empty(), "Online matches have no AI defender")
	for i in range(3):
		attacker.attacker.add_rule("start", "Bacteria", 5, "all")
	attacker.attacker.start_battle()
	await until(func(): return attacker.online.locked(), "the attacker to be ready")
	check(attacker.state == "ready" and attacker.enemies.is_empty(), "One ready player does not start the battle")

	defender.online.join_room(attacker.online.room.id)
	if not await until(func(): return defender.online.phase() == "setup" and attacker.online.phase() == "setup", "the defender to join"):
		return finish()
	check(defender.role == "defender" and defender.credits == 500, "The defender joins with 500 energy")
	check("Dan joined" in attacker.online.room.notice, "The host is told who joined")
	defender.selected = "Laser"
	defender.place_tower(5)
	check(defender.state == "ready" and defender.credits == 425, "Placing a defender does not start the battle")
	defender.online.toggle_ready()
	var started := Time.get_ticks_msec()
	if not await until(func(): return defender.online.phase() == "countdown" and attacker.online.phase() == "countdown", "the countdown"):
		return finish()
	defender.place_tower(8)
	check(defender.towers.size() == 1, "Setup is locked during the countdown")
	await until(func(): return defender.state == "playing" and attacker.state == "playing", "the battle")
	check(Time.get_ticks_msec() - started >= 5500, "The battle starts after the 6 second countdown")

	# Both sides add items while the battle runs and stay in step.
	await until(func(): return attacker.towers.size() == 1 and attacker.enemies.size() > 5, "the mirrored battle")
	check(attacker.towers[0].kind == "Laser" and attacker.towers[0].cell_index == 5, "The attacker sees the defense")
	defender.selected = "Phagocyte"
	defender.place_tower(8)
	await until(func(): return attacker.towers.size() == 2, "a defender added mid-battle")
	var credits: int = attacker.attacker.credits
	attacker.attacker.cooldown = 0.0
	check(attacker.attacker.deploy("Virus", "entry"), "The attacker can spawn mid-battle")
	await until(func(): return attacker.attacker.credits == credits - 60, "the spawn to be charged")
	check(defender.attacker.credits == attacker.attacker.credits, "Credits stay in step")

	Engine.time_scale = 4.0
	if not await until(func(): return defender.online.phase() == "finished" and attacker.online.phase() == "finished", "the result", 120.0):
		return finish()
	Engine.time_scale = 1.0
	var winner: String = attacker.online.room.winner
	check(attacker.state == defender.state and attacker.attacker.escapes == defender.attacker.escapes, "Both games agree on the result (%s wins)" % winner)
	attacker._refresh_hud()
	check(attacker.overlay.visible and attacker.overlay_button.text == "REMATCH", "A rematch is offered")

	attacker.online.request_rematch()
	await until(func(): return "wants a rematch" in defender.online.room.notice, "the rematch request")
	check(defender.online.phase() == "finished", "A rematch needs both players")
	defender.online.request_rematch()
	await until(func(): return defender.online.phase() == "setup" and attacker.online.phase() == "setup", "the rematch")
	check(defender.state == "ready" and attacker.state == "ready" and defender.towers.is_empty() and attacker.towers.is_empty() and attacker.enemies.is_empty() and defender.credits == 500, "A rematch starts again from setup")
	check(attacker.attacker.rules.size() == 3, "The attack plan is kept for the rematch")

	defender.online.leave()
	await until(func(): return attacker.online.phase() == "waiting", "the opponent leaving")
	check(defender.state == "menu" and not defender.online_match and "Dan left" in attacker.online.room.notice, "Leaving is reported to the other player")
	attacker.online.leave()
	finish()

func finish() -> void:
	Engine.time_scale = 1.0
	if failures == 0:
		print("Online match checks passed.")
	quit(1 if failures > 0 else 0)
