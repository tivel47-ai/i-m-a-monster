# Godot --headless --path . --fixed-fps 60 --script tests/group_combat_validation.gd
extends "res://tests/combat_movement_validation.gd"


func run() -> void:
	await start_mission()
	await _group()
	await _overtake()
	await _passage()
	await _other_opponent()
	await _shorter_approach()
	await _guard_flank()
	await _guard_alternative()
	mission.queue_free()
	await frames(4)
	await _plain_scene_approach()
	print("Group combat: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _clear_group(units: Array) -> void:
	for unit in units:
		unit.queue_free()
	await frames(4)


func _group() -> void:
	# Two ranks on one side of the same opponent. Keep it alive for the whole sample.
	var person := resident("peasant")
	person.current_health = 5000.0
	var group: Array[Node] = []
	for i in 8:
		var offset := Vector2(-72.0 if i % 2 == 0 else -92.0, -30.0 + 20.0 * floori(i / 2.0))
		group.append(_pursuer("", ARENA + offset))
	var targets: Array[Node2D] = [person]
	mission.horde_commands.issue_attack(targets, group)
	await frames(7)
	var slots: Array[Vector2] = []
	var distinct := true
	for unit in group:
		var path: PackedVector2Array = unit.melee_route.path
		if path.is_empty():
			continue
		for other in slots:
			if other.distance_to(path[-1]) < 1.0:
				distinct = false
		slots.append(path[-1])
	check(distinct and slots.size() >= 3, "Allies reserve separate destinations")
	await frames(129)
	print("RESULT step 135 contacts=", person.encounter_participants.size())
	await frames(134)
	print("RESULT step 269 contacts=", person.encounter_participants.size())
	var reached := 0
	var from_rear := false
	var invalid_swing := false
	for i in group.size():
		var unit := group[i]
		if person.is_encounter_owner(unit):
			reached += 1
			from_rear = from_rear or i % 2 == 1
		if not unit.attack_cycle.is_stopped() and not unit._can_reach_melee(person):
			invalid_swing = true
	check(reached >= 5 and from_rear, "The back rank joins a sustained fight via the flanks")
	check(not invalid_swing, "Waiting attackers cannot swing from beyond their own reach")
	await _clear_group(group + [person])


func _overtake() -> void:
	var person := resident("peasant")
	var lead := _pursuer("", ARENA - Vector2(18, 0))
	var rear := _pursuer("hound", ARENA - Vector2(27, 0))
	rear._last_pounce_target = person
	_flee(person, lead)
	_attack(lead, [person])
	_attack(rear, [person])
	var lateral := 0.0
	var overlap := false
	var speed_ok := true
	for i in 112:
		var previous := rear.position
		var jumping: bool = rear._pounce_elapsed >= 0.0
		await frames(1)
		lateral = maxf(lateral, absf(rear.position.y - ARENA.y))
		var gap := (lead.position - rear.position).abs()
		overlap = overlap or (gap.x < 7.7 and gap.y < 15.5)
		if not jumping:
			speed_ok = speed_ok and previous.distance_to(rear.position) <= rear.running_speed() / 60.0 + 0.1
	print("RESULT overtake lead=", lead.position, " rear=", rear.position, " target=", person.position)
	check(lateral > 15.5 and rear.position.x > lead.position.x + 8.0 and person.position.x > ARENA.x + 100.0,
		"The Runner passes its slower ally while the resident is still escaping")
	check(not overlap and speed_ok, "Passing respects bodies and normal speed outside the Runner's own pounce")
	check(person.current_health == person.max_health and not person.is_in_collision(),
		"Getting past an ally does not guarantee a hit")
	await _clear_group([person, lead, rear])


func _wall(y: float) -> StaticBody2D:
	var wall := StaticBody2D.new()
	wall.position = ARENA + Vector2(-30, y)
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(190, 6)
	collider.shape = shape
	wall.add_child(collider)
	mission.add_child(wall)
	return wall


func _passage() -> void:
	var upper := _wall(-14)
	var lower := _wall(14)
	var person := resident("peasant")
	person.current_health = 500.0
	var lead := monster(ARENA - Vector2(18, 0))
	var rear := _pursuer("", ARENA - Vector2(48, 0))
	_attack(lead, [person])
	_attack(rear, [person])
	var start := rear.position
	await frames(48)
	check(rear.position.distance_to(start) < 0.1 and rear.melee_route.path.is_empty()
		and not person.is_encounter_owner(rear) and person.current_health == 500.0 - lead.attack_damage,
		"A narrow passage permits only the front fighter to land the first hit")
	lower.queue_free()
	await frames(30)
	check(rear.position.y > ARENA.y + 3.0 and person.is_encounter_owner(lead),
		"Opening one side releases the queue without moving the front fighter")
	var planned: PackedVector2Array = rear.melee_route.path.duplicate()
	_attack(rear, [person])
	check(not planned.is_empty() and rear.melee_route.path == planned,
		"Repeating an attack preserves an active bypass")
	await frames(100)
	check(person.is_encounter_owner(rear) and person.is_encounter_owner(lead),
		"Both fighters enter real reach through the open flank")
	await _clear_group([upper, person, lead, rear])


func _other_opponent() -> void:
	var upper := _wall(-14)
	var lower := _wall(14)
	var first := resident("peasant")
	var lead := monster(ARENA - Vector2(18, 0))
	var rear := _pursuer("", ARENA - Vector2(48, 0))
	var incidental := resident("artisan", ARENA - Vector2(61, 0))
	var second := resident("peasant", ARENA - Vector2(84, 0))
	_attack(lead, [first])
	_attack(rear, [first, second])
	await frames(30)
	check(rear.aggro_target == first and not incidental.is_in_collision() and rear.attack_cycle.is_stopped(),
		"An unmarked resident cannot divert an order, even when both marked approaches are blocked")
	incidental.queue_free()
	await frames(55)
	check(rear.aggro_target == second and second.is_encounter_owner(rear) and rear.priority_targets == [first, second],
		"An accessible marked opponent replaces the blocked one without rewriting the order")
	_attack(rear, [first, second])
	check(rear.aggro_target == second and not rear.attack_cycle.is_stopped(),
		"Repeating the list preserves the chosen opponent")
	await _clear_group([upper, lower, first, second, lead, rear])


func _shorter_approach() -> void:
	var first := resident("peasant")
	var lead := monster(ARENA - Vector2(18, 0))
	var rear := _pursuer("", ARENA - Vector2(48, 0))
	var second := resident("artisan", ARENA - Vector2(78, 0))
	_attack(lead, [first])
	_attack(rear, [first, second])
	await frames(9)
	check(rear.aggro_target == second and rear.position.x < ARENA.x - 48.0,
		"A short direct approach to another marked target beats a long detour")
	rear.issue_player_move_order(ARENA + Vector2(0, 100))
	check(rear.melee_route.path.is_empty() and rear.melee_route.target == null and rear.has_player_order,
		"A move order immediately releases the reservation")
	await _clear_group([first, second, lead, rear])


func _guard_flank() -> void:
	var enemy := monster(ARENA)
	enemy.current_health = 500.0
	var lead: Node2D = mission._spawn_reinforcement(&"sword", ARENA - Vector2(18, 0), null)
	var rear: Node2D = mission._spawn_reinforcement(&"spear", ARENA - Vector2(48, 0), null)
	for unit in [lead, rear]:
		unit.autonomous_movement_enabled = false
		unit.threat_detection.detection_enabled = false
	check(lead.try_melee_contact(enemy), "The front guard holds the opponent")
	var anchor := rear.position
	var guard = rear.guard_ai
	for i in 26:
		guard.engage_target(enemy, 1.0 / 60.0, anchor, 22.0)
		await frames(1)
	check(rear.position == anchor and rear.melee_route.path.is_empty(),
		"A possible detour beyond the post's radius is rejected")
	var stayed_near := true
	for i in 120:
		guard.engage_target(enemy, 1.0 / 60.0, anchor, 55.0)
		await frames(1)
		stayed_near = stayed_near and rear.position.distance_to(anchor) <= 55.0
		if rear.is_in_collision():
			break
	check(stayed_near and rear.is_in_collision() and lead.is_in_collision(),
		"A guard can flank within the permitted radius without displacing another guard")
	await _clear_group([enemy, lead, rear])


func _guard_alternative() -> void:
	var upper := _wall(-14)
	var lower := _wall(14)
	var first := monster(ARENA)
	var second := monster(ARENA + Vector2(26, 0))
	var actor: Node2D = mission._spawn_reinforcement(&"sword", ARENA - Vector2(48, 0), null)
	actor.autonomous_movement_enabled = false
	var guard = actor.guard_ai
	guard.visible_enemies.assign([first, second])
	guard.pursuit_started = guard.now()
	guard.pursuit_target = first.get_instance_id()
	guard.pursuit_origin = actor.position
	guard.pursuit_started_outside_territory = true
	actor.unit_vision.face(Vector2.RIGHT)
	check(actor.threat_detection._is_visible_target(second) and not guard._try_other_combat_target(first, 1.0 / 60.0)
		and guard.pursuit_target == first.get_instance_id(), "A visible but blocked alternative cannot steal the guard's pursuit")
	lower.queue_free()
	await frames(2)
	actor.unit_vision.face(Vector2.RIGHT)
	check(guard._try_other_combat_target(first, 1.0 / 60.0) and guard.pursuit_target == second.get_instance_id()
		and not actor.melee_route.path.is_empty(), "A guard can switch when the same alternative becomes reachable")
	await _clear_group([upper, actor, first, second])


func _plain_scene_approach() -> void:
	var arena := Node2D.new()
	root.add_child(arena)
	var person := preload("res://scenes/villager.tscn").instantiate()
	person.autonomous_movement_enabled = false
	arena.add_child(person)
	person.threat_detection.detection_enabled = false
	var lead := ZOMBIE.instantiate()
	var rear := ZOMBIE.instantiate()
	lead.position = Vector2(-18, 0)
	rear.position = Vector2(-48, 0)
	for unit in [lead, rear]:
		unit.infection_chance = 0.0
		arena.add_child(unit)
		unit.get_node("AggroArea").monitoring = false
		unit._on_aggro_area_body_entered(person)
		unit.attack_damage = 1.0
	var lateral := 0.0
	for i in 90:
		await frames(1)
		lateral = maxf(lateral, absf(rear.position.y))
		if person.is_encounter_owner(rear):
			break
	check(lateral > 15.5 and person.is_encounter_owner(rear) and person.is_encounter_owner(lead),
		"Autonomous flanking works without mission metadata, a command controller or a navmesh")
	arena.queue_free()
	await frames(3)
