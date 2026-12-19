# Godot --headless --path . --fixed-fps 60 --script tests/combat_movement_validation.gd
extends "res://tests/melee_contact_validation.gd"

const MOVEMENT = preload("res://scripts/combat_movement.gd")


func run() -> void:
	_progress()
	await start_mission()
	# Wait for the playable navigation surface, including the initial obstacle update.
	var nav := mission.get_world_2d().navigation_map
	for i in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
			and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	await _chase("", false)
	await _chase("hound", true)
	await _chase("hound", true, true)
	await _natural_pursuit(false)
	await _natural_pursuit(true)
	await _surrounded()
	await _panic()
	await _guard_retreat()
	await _guard_decision()
	await _civilian_retreat()
	await _crossbow_retreat()
	await _player_retreat()
	await _late_order()
	mission.queue_free()
	await frames(4)
	print("Combat movement: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _progress() -> void:
	var movement := MOVEMENT.new()
	movement.update_retreat(true, Vector2.ZERO, 0.1)
	check(not movement.can_counterattack(), "A voluntary retreat suspends only the retreating fighter's attack")
	movement.update_retreat(true, Vector2.ONE, 0.2)
	check(movement.can_counterattack(), "Jitter in a crowd is not an escape")
	movement.update_retreat(true, Vector2(4, 0), 0.1)
	check(not movement.can_counterattack(), "Progress restores the retreat")
	movement.update_retreat(false, Vector2.ZERO, 0.0)
	check(movement.can_counterattack(), "No route permits immediate defense")


func _pursuer(form: String, point: Vector2) -> Node2D:
	var unit := ZOMBIE.instantiate()
	BUILD.apply_form(unit, form, true)
	unit.position = point
	unit.infection_chance = 0.0
	mission.add_child(unit)
	unit.get_node("AggroArea").monitoring = false
	return unit


func _flee(person: Node2D, enemy: Node2D) -> void:
	person.autonomous_movement_enabled = true
	var reaction = person.threat_reaction
	reaction._begin_threat_episode(enemy)
	reaction._enter_reaction(reaction.Reaction.FLEEING)
	check(reaction.has_route, "A route exists before contact")


func _chase(form: String, hit: bool, infect := false) -> void:
	var person := resident("peasant")
	var enemy := _pursuer(form, ARENA - Vector2(18, 0))
	enemy.infection_chance = 1.0 if infect or not hit else 0.0
	_flee(person, enemy)
	_attack(enemy, [person])
	check(person.is_encounter_owner(enemy) and person.threat_reaction.has_route
		and person.encounter_attack_timer.is_stopped() and not enemy.attack_cycle.is_stopped(),
		"Contact preserves flight and starts only the attacker's swing")
	await frames(35)
	print("RESULT ", form, " infection=", infect, " positions=", person.position, " / ", enemy.position, " hp=", person.current_health)
	check(person.position.x > ARENA.x + 25.0 and enemy.current_health == enemy.max_health,
		"Flight makes real progress without striking back")
	if hit:
		check(person.current_health == person.max_health - enemy.attack_damage and enemy.position.x > ARENA.x,
			"The fast pursuer keeps up and lands exactly one hit")
		if infect:
			var point: Vector2 = person.position
			await frames(5)
			check(not person.transformation_timer.is_stopped() and not person.threat_reaction.has_route
				and point.distance_to(person.position) < 0.1, "Successful infection stops movement and starts conversion")
	else:
		check(not person.is_in_collision() and person.threat_reaction.episode_active and enemy.aggro_target == person
			and person.current_health == person.max_health and person.transformation_timer.is_stopped(),
			"The slower pursuer loses reach and keeps chasing without remote damage or infection")
	await _clear_pair(person, enemy)


func _natural_pursuit(can_pounce: bool) -> void:
	# Reverse scene order and use perception and autonomous aggro, without a player order.
	var enemy := _pursuer("hound", ARENA - Vector2(26, 0))
	var person := resident("peasant")
	enemy.unit_vision.face(Vector2.RIGHT)
	person.unit_vision.face_for_pose(Vector2.LEFT)
	person.autonomous_movement_enabled = true
	person.threat_detection.detection_enabled = true
	person.threat_reaction.hesitation_probability = 0.0
	person.threat_reaction.recognize_threat(enemy)
	person.unit_vision.face_for_pose(Vector2.ZERO)
	if not can_pounce:
		enemy._last_pounce_target = person
	enemy._on_aggro_area_body_entered(person)
	check(person.threat_reaction.is_escaping(), "Real recognition initiates flight before contact")
	var start: Vector2 = person.position
	var contact := Vector2.INF
	var jumped := false
	for i in 300:
		await frames(1)
		if enemy._pounce_elapsed >= 0.0:
			jumped = true
		if person.is_in_collision() and not contact.is_finite():
			contact = person.position
			var left: float = enemy.attack_cycle.time_left
			paused = true
			await frames(5)
			check(person.position == contact and is_equal_approx(left, enemy.attack_cycle.time_left),
				"Pause freezes both the escape and the incoming attack")
			paused = false
		if person.current_health < person.max_health: break
	print("RESULT autonomous start=", start, " contact=", contact, " end=", person.position, " enemy=",enemy.position, " hp=", person.current_health)
	check(jumped == can_pounce, "Pursuit respects pounce readiness")
	check(contact.is_finite() and contact.distance_to(start) > 5.0
		and person.current_health == person.max_health - enemy.attack_damage,
		"Autonomous pursuit catches the target and lands one hit")
	if not can_pounce:
		check(contact.distance_to(person.position) > 15.0, "Both units keep moving during the swing")
	await _clear_pair(person, enemy)


func _surrounded() -> void:
	var person := resident("artisan")
	var enemy := monster(ARENA - Vector2(10, 0))
	enemy.attack_damage = 1.0
	_flee(person, enemy)
	var front := monster(ARENA + Vector2(9, 0))
	var above := monster(ARENA + Vector2(0, -17))
	var below := monster(ARENA + Vector2(0, 17))
	_attack(enemy, [person])
	await frames(48)
	check(person.is_in_collision() and person.position.distance_to(ARENA) < 3.0
		and enemy.current_health == enemy.max_health - person.attack_damage,
		"A trapped fighter defends without moving through enemy bodies")
	front.queue_free()
	above.queue_free()
	below.queue_free()
	await frames(20)
	check(person.position.distance_to(ARENA) > 12.0 and not person.is_in_collision(),
		"An opening lets the fighter leave without a new order")
	await _clear_pair(person, enemy)


func _panic() -> void:
	var person := resident("peasant")
	var enemy := monster(ARENA - Vector2(12, 0))
	person.autonomous_movement_enabled = true
	_attack(enemy, [person])
	await frames(15)
	check(not person.encounter_attack_timer.is_stopped(), "A surprised resident initially fights back")
	var left: float = enemy.attack_cycle.time_left
	person.escort.panic(enemy)
	check(person.is_encounter_owner(enemy) and person.threat_reaction.has_route
		and is_equal_approx(left, enemy.attack_cycle.time_left), "Panic does not reset the attacker's swing")
	await frames(7)
	check(person.current_health == person.max_health - enemy.attack_damage
		and enemy.current_health == enemy.max_health, "A late escape remains vulnerable until out of reach")
	await _clear_pair(person, enemy)


func _guard_retreat() -> void:
	var actor: Node2D = mission._spawn_reinforcement(&"sword", ARENA, null)
	var guard = actor.guard_ai
	var enemy := monster(ARENA - Vector2(18, 0))
	guard.retreat_point = ARENA + Vector2(70, 0)
	guard.retreat_until = guard.now() + guard.commitment_seconds
	guard.set_state(guard.State.RETREAT)
	_attack(enemy, [actor])
	await frames(18)
	check(actor.position.x > ARENA.x + 10 and not actor.is_in_collision() and guard.state == guard.State.RETREAT,
		"A committed guard retreat survives contact")
	await _clear_pair(actor, enemy)


func _guard_decision() -> void:
	var actor: Node2D = mission._spawn_reinforcement(&"sword", ARENA, null)
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(18, 0))
	var other := monster(ARENA + Vector2(40, 0))
	actor.unit_vision.face(Vector2.RIGHT)
	await frames(2)
	_attack(enemy, [actor])
	guard.visible_enemies.assign([enemy, other])
	guard.confirmed_danger = true
	guard.danger_sample = true
	guard.next_decision = guard.now()
	guard.seen_since[enemy.get_instance_id()] = guard.now() - 3.0
	guard.seen_since[other.get_instance_id()] = guard.now() - 3.0
	await frames(3)
	check(guard.state == guard.State.RETREAT and guard.retreat_point.is_finite() and actor.has_destination,
		"Confirmed local danger allows a guard to choose retreat inside melee")
	other.queue_free()
	await _clear_pair(actor, enemy)


func _civilian_retreat() -> void:
	var person := resident("peasant")
	choose_weapon(person, &"sling")
	person.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	person.unit_vision.face_at_rest(Vector2.RIGHT)
	var enemy := monster(ARENA + Vector2(30, 0))
	await frames(2)
	var local := func(point: Vector2): return point.distance_to(ARENA) <= 80.0
	check(person.escort.support_ranged(enemy, 1.0 / 60.0, local) and person.escort.has_ranged_retreat(),
		"A civilian shooter has a valid escape point")
	person.autonomous_movement_enabled = true
	enemy.position = ARENA + Vector2(18, 0)
	_attack(enemy, [person])
	await frames(8)
	check(not person.is_in_collision() and person.position.x < ARENA.x - 3.0,
		"A sling user keeps the planned step away during contact")
	await _clear_pair(person, enemy)


func _crossbow_retreat() -> void:
	var actor: Node2D = mission._spawn_reinforcement(&"crossbow", ARENA, null)
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(55, 0))
	actor.unit_vision.face(Vector2.RIGHT)
	guard.set_state(guard.State.COMBAT)
	guard.visible_enemies.assign([enemy])
	guard.next_decision = guard.now() + 1.0
	await frames(3)
	var spent: float = guard.crossbow.spent
	var goal: Vector2 = guard.crossbow.goal
	check(goal.is_finite() and spent > 0.0, "Crossbow retreat reserves its route")
	enemy.position = actor.position + Vector2(18, 0)
	_attack(enemy, [actor])
	await frames(12)
	check(guard.crossbow.goal == goal and guard.crossbow.spent == spent and not actor.is_in_collision(),
		"A close attacker neither cancels nor renews the crossbow budget")
	await _clear_pair(actor, enemy)


func _player_retreat() -> void:
	var person := resident("peasant")
	var enemy := _pursuer("", ARENA - Vector2(12, 0))
	_attack(enemy, [person])
	enemy.issue_player_move_order(ARENA - Vector2(90, 0))
	check(person.try_melee_contact(enemy) and not person.is_encounter_owner(enemy)
		and enemy.has_player_order and enemy.attack_cycle.is_stopped(), "A defender may threaten a moving unit without taking over its order")
	await frames(28)
	check(enemy.position.x < ARENA.x - 25.0 and enemy.current_health == enemy.max_health
		and not person.is_in_collision(), "The player can leave melee before the counterattack")
	await _clear_pair(person, enemy)


func _late_order() -> void:
	var person := resident("peasant")
	var enemy := _pursuer("", ARENA - Vector2(12, 0))
	_attack(enemy, [person])
	await frames(20)
	var left: float = person.encounter_attack_timer.time_left
	enemy.issue_player_move_order(ARENA - Vector2(100, 0))
	check(left > 0.0 and is_equal_approx(left, person.encounter_attack_timer.time_left),
		"A late order cannot postpone the defender's hit")
	await frames(6)
	check(enemy.current_health == enemy.max_health - person.attack_damage,
		"The defender hits a retreating unit still within reach")
	await _clear_pair(person, enemy)


func _clear_pair(person: Node2D, enemy: Node2D) -> void:
	person.queue_free()
	enemy.queue_free()
	await frames(3)
