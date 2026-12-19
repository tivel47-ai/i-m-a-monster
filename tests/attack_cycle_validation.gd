# Godot --headless --path . --fixed-fps 60 --script tests/attack_cycle_validation.gd
extends "res://tests/melee_contact_validation.gd"

const CYCLE = preload("res://scripts/attack_cycle.gd")


func run() -> void:
	await _independent_weapon()
	await _plain_scene()
	await start_mission()
	await _retarget_before_impact()
	await _death_before_counter()
	await _reenter_after_impact()
	await _lost_contact()
	await _short_weapon()
	mission.queue_free()
	await frames(4)
	print("Attack cycle: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _independent_weapon() -> void:
	# Two identical weapons without any controller, sprites, race or map.
	var opponent := Node.new()
	root.add_child(opponent)
	var fast := CYCLE.new()
	var control := CYCLE.new()
	root.add_child(fast)
	root.add_child(control)
	var hits: Array[int] = []
	var baseline: Array[int] = []
	var start := Engine.get_physics_frames()
	fast.impact_due.connect(func(target):
		check(fast.phase() == CYCLE.Phase.IMPACT and target == opponent, "Only the locked target reaches the impact callback")
		hits.append(Engine.get_physics_frames() - start))
	control.impact_due.connect(func(_target): baseline.append(Engine.get_physics_frames() - start))
	check(fast.phase() == CYCLE.Phase.READY, "An unused weapon is ready")
	fast.track(opponent, 1.0, 0.30, 0.20)
	control.track(opponent, 1.0, 0.30, 0.20, 1.0)
	check(fast.phase() == CYCLE.Phase.WINDUP and control.phase() == CYCLE.Phase.COOLDOWN, "Two opening delays use the same weapon")
	await frames(14)
	check(hits.is_empty(), "Preparation never damages early")
	await frames(9)
	check(hits.size() == 1 and fast.phase() == CYCLE.Phase.RECOVERY, "Impact is followed by recovery")
	await frames(16)
	check(fast.phase() == CYCLE.Phase.COOLDOWN, "Recovery ends before the next preparation")
	await frames(91)
	print("Opening comparison, ticks at 60 Hz: ", hits, " vs ", baseline)
	check(hits.size() == 2 and baseline.size() == 2 and absi(hits[0] - 18) <= 1 and absi(baseline[0] - 60) <= 1,
		"Short preparation changes only the first deadline")
	check(hits.size() == 2 and baseline.size() == 2 and absi(hits[1] - hits[0] - 60) <= 1
		and absi(baseline[1] - baseline[0] - 60) <= 1 and absi(hits[1] - 78) <= 1,
		"Both variants retain the same spacing between impacts")
	opponent.queue_free()
	await frames(16)
	check(hits.size() == 2 and fast.is_stopped(), "Despawn cancels the prepared impact")
	fast.queue_free()
	control.queue_free()


func _plain_scene() -> void:
	var arena := Node2D.new()
	root.add_child(arena)
	var human := preload("res://scenes/villager.tscn").instantiate()
	var enemy := ZOMBIE.instantiate()
	human.autonomous_movement_enabled = false
	enemy.position = Vector2.RIGHT * 18
	enemy.infection_chance = 0.0
	arena.add_child(human)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	human.threat_detection.detection_enabled = false
	check(human.melee_route == null and enemy.melee_route == null and enemy.engage_defender(human),
		"Contact works without map metadata, a mission controller or character sprites")
	await frames(32)
	check(human.current_health == human.max_health - enemy.attack_damage and enemy.current_health == enemy.max_health - human.attack_damage,
		"Both actors attack on an empty scene")
	enemy.position.x = 45
	await frames(3)
	check(not human.is_in_collision() and enemy.attack_cycle.is_stopped() and enemy.attack_cycle.cooldown_left > 0.0,
		"Loss of contact on an empty scene preserves weapon readiness")
	arena.queue_free()
	await frames(3)


func _retarget_before_impact() -> void:
	var a := resident("peasant", ARENA - Vector2(18, 0))
	var b := resident("artisan", ARENA + Vector2(18, 0))
	var unit := monster(ARENA)
	unit.infection_chance = 1.0
	_attack(unit, [a])
	await frames(15)
	_attack(unit, [b])
	await frames(9)
	check(a.current_health == a.max_health and b.current_health == b.max_health
		and a.transformation_timer.is_stopped() and b.transformation_timer.is_stopped(),
		"Switching late cannot transfer damage or infection")
	await frames(14)
	check(b.current_health == b.max_health - unit.attack_damage and not b.transformation_timer.is_stopped(),
		"The new target takes one hit and infection after a fresh windup")
	unit.issue_player_move_order(ARENA + Vector2(100, 0))
	check(not b.transformation_timer.is_stopped(), "Moving after impact preserves an existing infection")
	unit.queue_free()
	a.queue_free()
	b.queue_free()
	await frames(3)


func _death_before_counter() -> void:
	var guard := resident("guard")
	var a := monster(ARENA - Vector2(18, 0))
	var b := monster(ARENA + Vector2(18, 0))
	a.engage_defender(guard)
	b.engage_defender(guard)
	await frames(14)
	a.take_damage(a.max_health)
	await frames(9)
	check(guard.encounter_attack_timer.target == b and b.current_health == b.max_health,
		"A dead attacker cannot pass an imminent counterattack to its ally")
	await frames(13)
	check(b.current_health == b.max_health - guard.attack_damage, "A fresh counterattack reaches the remaining attacker")
	a.queue_free()
	b.queue_free()
	guard.queue_free()
	await frames(3)


func _reenter_after_impact() -> void:
	var a := resident("peasant", ARENA - Vector2(18, 0))
	var b := resident("artisan", ARENA + Vector2(18, 0))
	var unit := monster(ARENA)
	var cycle: CYCLE = unit.attack_cycle
	_attack(unit, [a])
	await frames(23)
	check(a.current_health == a.max_health - unit.attack_damage, "First contact deals a single hit")
	var deadline := cycle.time_left
	unit.issue_player_move_order(ARENA - Vector2(90, 0))
	await frames(7)
	var left := cycle.cooldown_left
	paused = true
	await frames(8)
	check(left > 0.0 and cycle.is_stopped() and is_equal_approx(left, cycle.cooldown_left),
		"Tactical pause freezes the independent cooldown outside contact")
	paused = false
	_attack(unit, [b])
	check(absf(cycle.time_left - deadline + 7.0 / 60.0) < 0.034, "Movement consumes cooldown without resetting it")
	for tick in range(floori(cycle.time_left * 60) - 2):
		_attack(unit, [b])
		await frames(1)
	check(b.current_health == b.max_health, "Repeated orders cannot accelerate a second hit")
	await frames(6)
	check(b.current_health == b.max_health - unit.attack_damage, "Changing target after a hit preserves the personal deadline")
	unit.queue_free()
	a.queue_free()
	b.queue_free()
	await frames(3)


func _lost_contact() -> void:
	var person := resident("peasant")
	var unit := monster(ARENA - Vector2(18, 0))
	unit.infection_chance = 1.0
	_attack(unit, [person])
	await frames(15)
	person.position.x += 40
	await frames(15)
	check(person.current_health == person.max_health and unit.current_health == unit.max_health
		and person.transformation_timer.is_stopped(), "Real elapsed time cannot resolve a canceled swing")
	unit.queue_free()
	person.queue_free()
	await frames(3)


func _short_weapon() -> void:
	var human := resident("artisan")
	choose_weapon(human, &"hammer")
	human.escort.arm_from(WEAPONS.Source.CHURCH)
	var enemy := monster(ARENA + Vector2(17, 0))
	enemy.engage_defender(human)
	await frames(24)
	enemy.position.x = ARENA.x + 20
	await frames(4)
	check(human.encounter_attack_timer.is_stopped() and human.is_encounter_owner(enemy),
		"Leaving hammer range cancels only the shorter attack")
	enemy.position.x = ARENA.x + 17
	await frames(14)
	check(enemy.current_health == enemy.max_health, "Closing the gap cannot finish an interrupted swing")
	await frames(26)
	check(enemy.current_health == enemy.max_health - human.attack_damage, "The hammer lands after a full new preparation")
	human.queue_free()
	enemy.queue_free()
	await frames(3)
