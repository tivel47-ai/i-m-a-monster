# Godot --headless --path . --fixed-fps 60 --script tests/attack_move_validation.gd
extends "res://tests/combat_movement_validation.gd"

const GOAL := ARENA + Vector2(155, 0)


func run() -> void:
	seed(423)
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for step in 120:
		if NavigationServer2D.map_get_iteration_id(nav) > 0 and not NavigationServer2D.map_get_path(nav, ARENA, GOAL, true).is_empty():
			break
		await frames(1)
	await _march_and_fight()
	await _escape()
	await _limits()
	await _help()
	await _forms()
	await _obstruction()
	await _withdraw()
	mission.queue_free()
	await frames(3)
	print("Attack move: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _clear(units: Array) -> void:
	for actor in units:
		actor.queue_free()
	await frames(4)


func _advance(units: Array[Node], point := GOAL) -> void:
	mission.horde_commands.issue_attack_move(point, 24.0, units)


func _march_and_fight() -> void:
	# Isolate the route from the village population, keep real Area2D detection.
	for villager in mission.villagers:
		villager.set_collision_layer_value(4, false)
	var unit := _pursuer("", ARENA - Vector2(125, 0))
	unit.get_node("AggroArea").monitoring = true
	var enemy := resident("peasant")
	enemy.current_health = unit.attack_damage
	enemy.attack_damage = 0.0
	_advance([unit])
	await frames(9)
	check(unit.follows_horde_order and unit.has_player_order and unit.aggro_target == null
		and unit.aggro_candidates.has(enemy), "Personal vision beyond acquisition range does not divert the march")
	for step in 230:
		await frames(1)
		if enemy.is_encounter_owner(unit):
			break
	check(enemy.is_encounter_owner(unit) and unit.follows_horde_order and not unit.has_player_order,
		"Approaching the resident starts real contact without losing the order")
	if unit.attack_move == null:
		await _clear([unit, enemy])
		return
	await frames(4)
	var remaining: float = unit.attack_cycle.time_left
	var origin: Vector2 = unit.attack_move.origin
	_advance([unit], GOAL + Vector2(0, 25))
	var slot: Vector2 = unit.target_position
	check(remaining > 0.0 and is_equal_approx(remaining, unit.attack_cycle.time_left)
		and unit.attack_move.origin == origin, "Redirecting preserves the attack deadline and pursuit origin")
	await frames(48)
	check(enemy.is_dead() and unit.has_player_order and unit.aggro_target == null
		and unit.navigation_agent.target_position == slot, "A kill resumes the updated destination")
	for step in 260:
		if not unit.follows_horde_order:
			break
		await frames(1)
	print("RESULT arrival ", unit.position, " slot ", slot, " distance ", unit.global_position.distance_to(slot))
	check(unit.last_move_reached and unit.attack_move == null and not unit.has_player_order
		and unit.global_position.distance_to(slot) <= 8.1, "Individual arrival ends attack-move mode")
	var late := monster(ARENA)
	mission.horde_commands.inherit(late)
	check(late.attack_move != null and late.follows_horde_order and late.target_position != slot,
		"The destination remains inheritable after arrival")
	await _clear([unit, late, enemy])


func _escape() -> void:
	var person := resident("peasant")
	var unit := _pursuer("", ARENA - Vector2(18, 0))
	unit.aggro_candidates.append(person)
	_flee(person, unit)
	_advance([unit], ARENA + Vector2(30, 120))
	await frames(5)
	check(unit.aggro_target == person, "The march first engages a fleeing enemy in reach")
	var origin: Vector2 = unit.attack_move.origin
	var current: Vector2 = unit.position
	var elapsed: float = unit.attack_move.elapsed
	paused = true
	await frames(15)
	check(unit.position == current and unit.attack_move.elapsed == elapsed, "Pause freezes advance and pursuit")
	paused = false
	var max_distance := 0.0
	for step in 190:
		await frames(1)
		max_distance = maxf(max_distance, origin.distance_to(unit.position))
		if unit.has_player_order:
			break
	check(unit.has_player_order and unit.aggro_target == null and person.current_health == person.max_health
		and max_distance < 121.0 and person.position.distance_to(origin) > 120,
		"A real escape breaks contact and pursuit before the slow zombie leaves its leash")
	var resumed: Vector2 = unit.position
	await frames(35)
	check(unit.position.distance_to(unit.target_position) < resumed.distance_to(unit.target_position)
		and unit.aggro_target == null, "After escape the zombie moves toward the slot")
	await _clear([unit, person])


func _limits() -> void:
	var unit := monster(ARENA)
	var first := resident("peasant", ARENA + Vector2(55, 0))
	var other := resident("artisan", ARENA + Vector2(80, 10))
	unit.aggro_candidates.assign([first, other])
	_advance([unit])
	unit._update_aggro_target(0.01)
	unit._update_aggro_target(1.6)
	check(unit.aggro_target == first, "A visible opponent on the route is selected")
	unit.position += Vector2(15, 0)
	first.position += Vector2(80, 0)
	unit._update_aggro_target(0.1)
	check(unit.aggro_target == other and unit.attack_move.origin == ARENA and unit.attack_move.elapsed > 1.6,
		"The opponent crossing the original leash is dropped without resetting the chase on retarget")
	unit._update_aggro_target(1.4)
	check(unit.has_player_order and unit.aggro_target == null and unit.navigation_agent.target_position == unit.target_position,
		"Three seconds of unsuccessful pursuit force a return to the march")
	first.position = ARENA + Vector2(55, 0)
	unit._update_aggro_target(1.8)
	check(unit.aggro_target == null, "Neither abandoned opponent immediately lures the unit back")
	unit._update_aggro_target(0.3)
	check(unit.aggro_target == first, "After the grace period the opponent can be considered again")
	first.interior_building = mission.buildings[0]
	other.position = ARENA - Vector2(60, 0)
	unit._update_aggro_target(0.1)
	check(unit.has_player_order and unit.aggro_target == null and unit.building_task == null,
		"Shelter ends the diversion, with no automatic assault or chase into the rear")
	first.interior_building = null
	await _clear([unit, first, other])


func _help_route(rear_offset: float, goal_offset: float) -> Array[Node]:
	var person := resident("peasant")
	person.current_health = 5000.0
	person.attack_damage = 0.0
	var lead := _pursuer("", ARENA - Vector2(18, 0))
	var helper := _pursuer("", ARENA + Vector2(-32, 34))
	var rear := _pursuer("", ARENA + Vector2(-40, rear_offset))
	var units: Array[Node] = [lead, helper, rear]
	for unit in units:
		unit.aggro_candidates.append(person)
	_advance(units, GOAL + Vector2(0, goal_offset))
	return [lead, helper, rear, person]


func _help() -> void:
	var actors := _help_route(112, 112)
	var lead := actors[0]
	var helper := actors[1]
	var rear := actors[2]
	var person := actors[3]
	await frames(10)
	check(person.is_encounter_owner(lead) and helper.aggro_target == person
		and rear.aggro_target == null and rear.has_player_order, "Only a nearby ally diverts to help")
	await frames(193)
	check(person.is_encounter_owner(lead) and person.is_encounter_owner(helper)
		and lead.attack_move.elapsed < 0.1, "Time spent fighting does not expire the pursuit budget")
	check(rear.global_position.x > ARENA.x + 70 and rear.aggro_target == null,
		"A unit passing outside the support radius advances during the fight")
	mission.horde_commands.cancel()
	check(lead.attack_move == null and not lead.follows_horde_order and not person.is_encounter_owner(lead),
		"Global cancellation releases a local fighter")
	await _clear(actors)

	# The closer route brings the rear unit within 80 / sqrt(2) of the target.
	actors = _help_route(84, 80)
	lead = actors[0]
	helper = actors[1]
	rear = actors[2]
	person = actors[3]
	await frames(10)
	check(rear.aggro_target == null and rear.has_player_order,
		"The rear unit starts outside the reduced support radius")
	await frames(193)
	check(person.is_encounter_owner(lead) and person.is_encounter_owner(helper)
		and person.is_encounter_owner(rear), "The rear unit joins the fight after entering support range")
	await _clear(actors)

	# Reverse scene order. A rear unit must also disengage when closer allies
	# start helping on the same physics tick.
	person = resident("peasant")
	rear = _pursuer("", ARENA + Vector2(-40, 84))
	helper = _pursuer("", ARENA + Vector2(-32, 34))
	lead = _pursuer("", ARENA - Vector2(18, 0))
	var units: Array[Node] = [rear, helper, lead]
	for unit in units:
		unit.aggro_candidates.append(person)
	_advance(units, GOAL + Vector2(0, 80))
	await frames(20)
	check(rear.aggro_target == null and rear.has_player_order and helper.aggro_target == person,
		"The rear keeps advancing even when it processes the enemy first")
	await _clear([lead, helper, rear, person])


func _forms() -> void:
	var person := resident("peasant", ARENA + Vector2(52, 0))
	var runner := _pursuer("hound", ARENA)
	runner.aggro_candidates.append(person)
	_advance([runner])
	await frames(5)
	var progress: float = runner._pounce_elapsed
	_advance([runner])
	check(progress > 0.0 and runner._pounce_elapsed == progress and runner.attack_move.leash > 120.0,
		"Runner keeps its leap on reissue and has extra pursuit distance")
	await frames(24)
	check(person.current_health == person.max_health - runner.attack_damage, "Runner lands one normal leap hit")
	_attack(runner, [person])
	check(runner.attack_move == null and runner.priority_targets == [person] and person.is_encounter_owner(runner),
		"Explicit attack replaces the march while retaining a valid contact")
	await _clear([runner, person])

	var single := resident("peasant", ARENA + Vector2(44, -15))
	var pair := resident("peasant", ARENA + Vector2(56, 20))
	var neighbor := resident("artisan", ARENA + Vector2(72, 20))
	for form in ["", "brute", "carrier"]:
		var unit := _pursuer(form, ARENA)
		unit.set_physics_process(false)
		unit.aggro_candidates.assign([single, pair, neighbor])
		_advance([unit])
		unit._update_aggro_target(0.01)
		check(unit.aggro_target == (single if form.is_empty() else pair),
			"Ordinary prefers nearest, Brute and Carrier favor the cluster: " + form)
		await _clear([unit])
	await _clear([single, pair, neighbor])


func _obstruction() -> void:
	var unit := monster(ARENA)
	var enemy := resident("peasant", ARENA + Vector2(60, 0))
	unit.aggro_candidates.append(enemy)
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	wall.add_child(shape)
	wall.position = ARENA + Vector2(30, 0)
	mission.add_child(wall)
	await frames(2)
	_advance([unit])
	unit._update_aggro_target(0.1)
	check(unit.aggro_target == null and unit.has_player_order, "A wall blocks local acquisition")
	await _clear([unit, enemy, wall])


func _withdraw() -> void:
	var unit := _pursuer("", ARENA)
	var enemy := resident("peasant", ARENA + Vector2(18, 0))
	unit.aggro_candidates.append(enemy)
	_advance([unit])
	await frames(6)
	check(enemy.is_encounter_owner(unit) and unit.attack_cycle.time_left > 0, "Windup starts on the march")
	var units: Array[Node] = [unit]
	mission.horde_commands.issue_move(ARENA - Vector2(100, 0), 24.0, units)
	await frames(43)
	check(unit.attack_move == null and unit.aggro_target == null and enemy.current_health == enemy.max_health
		and unit.global_position.x < ARENA.x - 20, "Ordinary move immediately withdraws and cancels outgoing damage")
	await _clear([unit, enemy])
