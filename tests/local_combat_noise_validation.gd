# Godot --headless --path . --script tests/local_combat_noise_validation.gd --fixed-fps 60
extends "res://tests/villager_movement_validation.gd"

const NOISE = preload("res://scripts/combat_noise.gd")
const ORIGIN := Vector2(1450, 960)
var source: Node2D
var zombie: Node2D
var noise: NOISE


func setup() -> void:
	map = load("res://tests/fixtures/mission_one_with_zombies.tscn").instantiate()
	root.add_child(map)
	for actor in map.villagers:
		actor.autonomous_movement_enabled = false
		actor.threat_detection.detection_enabled = false
		actor.position = Vector2(120, 130)
	for enemy in get_nodes_in_group("player_units"):
		enemy.set_physics_process(false)
		enemy.position = Vector2(100, 1600)
		enemy.infection_chance = 0.0
	zombie = map.get_node("Zombie1")
	source = map.villagers[0]
	source.position = ORIGIN
	noise = source.defense.combat_noise
	noise._rng.seed = 23
	await frames(5)


func enable(actor: Node2D, point: Vector2) -> void:
	actor.position = point
	actor._stop_movement()
	actor.wait_remaining = 20.0
	actor.autonomous_movement_enabled = true
	actor.threat_detection.detection_enabled = true
	actor.threat_detection.recognition_random.seed = 1234
	actor.threat_reaction.reaction_random.seed = 15
	if actor.guard_patrol != null:
		actor.guard_patrol.pause_remaining = 20.0


func run() -> void:
	await setup()
	await check_roles()
	await clear_map()
	await setup()
	await check_movement()
	await clear_map()
	await setup()
	await check_patrol()
	await clear_map()
	await setup()
	await check_shot()
	await clear_map()
	await setup()
	await check_wall()
	await clear_map()
	await setup()
	await check_surprise()
	await clear_map()
	print("Local combat noise validation finished, failures: ", failures)
	quit(1 if failures else 0)


func check_roles() -> void:
	var listeners := {}
	for actor in map.villagers:
		if actor == source: continue
		var role = actor.guard_variant if actor.guard_ai != null else actor.get_meta("village_role")
		if listeners.has(role): continue
		listeners[role] = actor
		enable(actor, ORIGIN + Vector2(65, -70 + listeners.size() * 16))
	var distant = map.villagers[4]
	enable(distant, ORIGIN + Vector2(101, 0))
	await frames(5)
	noise.emit_from(source, NOISE.MELEE)
	check(not distant.local_warning.attention_point.is_finite(), "Melee radius uses the listener centre")
	check(listeners.size() == 8, "Two civilian roles, four guards, priest and personal guard")
	for role in listeners:
		var actor = listeners[role]
		var expected: bool = role not in ["priest", "priest_guard"]
		check(actor.local_warning.attention_point.is_finite() == expected, "%s hearing eligibility" % role)
		check(actor.local_warning.look_direction.is_zero_approx(), "%s no instant turn" % role)
	await frames(55)
	for role in listeners:
		if role in ["priest", "priest_guard"]: continue
		var actor = listeners[role]
		var facing := Vector2.from_angle(actor.unit_vision.facing_angle())
		check(facing.dot(actor.position.direction_to(ORIGIN)) > 0.82, "%s faces sound" % role)
		check(not actor.local_warning.has_report() and actor.get_recognized_threat() == null,
			"%s has no intel" % role)
		if actor.guard_ai != null:
			check(actor.guard_ai.memory.tasks.is_empty() and actor.guard_ai.memory.incidents.is_empty(),
				"%s keeps patrol without investigation" % role)
	check(source.defense.alert.level == 0, "No escalation")
	var observer = listeners["peasant"]
	observer.local_warning._accept_report(ORIGIN)
	await frames(2)
	check(not observer.local_warning.attention_point.is_finite() and observer.threat_reaction.episode_active,
		"Confirmed warning overrides observation")
	source.defense.alert.set_debug_level(source.defense.alert.Level.ALARM)
	await frames(2)
	check(not listeners["artisan"].local_warning.attention_point.is_finite(), "Alarm cancels observation")


func check_movement() -> void:
	var walker = map.villagers[1]
	enable(walker, ORIGIN + Vector2(48, 0))
	var goal := ORIGIN + Vector2(175, 0)
	walker._set_peaceful_destination(goal)
	await frames(6)
	var other = map.villagers[2]
	other.position = ORIGIN + Vector2(154, 0)
	noise.emit_from(source, NOISE.MELEE)
	noise.emit_from(other, NOISE.CRY)
	await frames(52)
	var stopped: Vector2 = walker.position
	check(stopped.x > ORIGIN.x + 48 and stopped.x < goal.x, "Walks until reaction delay expires")
	check(walker.local_warning.attention_point == ORIGIN and walker.has_destination and walker.destination == goal,
		"First sound wins, peaceful destination retained")
	var remaining: float = walker.local_warning.local_time
	paused = true
	await frames(15)
	paused = false
	check(walker.local_warning.local_time == remaining, "Pause freezes attention clock")
	await frames(15)
	check(walker.position.is_equal_approx(stopped), "Avoidance cannot slide observer")
	noise.emit_from(other, NOISE.CRY)
	await frames(98)
	check(not walker.local_warning.attention_point.is_finite() and walker.position.x > stopped.x,
		"No queued look, original walk resumes")
	noise.emit_from(other, NOISE.CROSSBOW)
	check(not walker.local_warning.attention_point.is_finite(), "Cooldown blocks immediate new distraction")


func check_patrol() -> void:
	var guard = map.villagers.filter(func(a): return a.guard_variant == &"sword")[0]
	enable(guard, ORIGIN + Vector2(47, 0))
	var patrol = guard.guard_patrol
	var goal := ORIGIN + Vector2(167, 0)
	patrol._set_steps(PackedVector2Array([ORIGIN, goal]), patrol.State.PATROL, 1)
	var other = map.villagers[2]
	other.position = ORIGIN + Vector2(153, 0)
	await frames(9)
	check(guard.velocity.x > 0.0, "Patrol moving before distraction")
	noise.emit_from(source, NOISE.CRY)
	var changes := 0
	var previous: float = guard.unit_vision.facing_angle()
	var stable := true
	for tick in 95:
		noise.emit_from(other if tick % 2 == 0 else source, NOISE.MELEE)
		await frames(1)
		var current: float = guard.unit_vision.facing_angle()
		if not is_equal_approx(previous, current): changes += 1
		previous = current
		if tick >= 45:
			stable = stable and guard.velocity.is_zero_approx() and cos(current) < -0.99
	check(stable and changes == 4, "One half turn, no oscillation under alternating noise")
	check(patrol.state == patrol.State.PATROL and patrol._cursor == 1 and guard.destination == goal,
		"Observation retains current patrol waypoint")
	var stopped: Vector2 = guard.position
	await frames(90)
	check(guard.position.x > stopped.x and guard.destination == goal and guard.velocity.x > 0,
		"Patrol resumes towards the same waypoint")


func check_wall() -> void:
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(6, 90)
	wall.add_child(shape)
	wall.position = ORIGIN + Vector2(45, 0)
	map.add_child(wall)
	var observer = map.villagers[1]
	enable(observer, ORIGIN + Vector2(125, 0))
	zombie.position = ORIGIN + Vector2(-19, 0)
	await frames(4)
	noise.emit_from(source, NOISE.CROSSBOW)
	check(not observer.local_warning.attention_point.is_finite(), "Outside crossbow range")
	source.take_damage(999.0, zombie, true)
	await frames(65)
	check(observer.local_warning.attention_point == ORIGIN, "Fatal first hit is audible behind wall")
	check(observer.unit_vision.contains(zombie.position) and not observer.threat_detection.can_see(zombie),
		"Turns to sound, wall still blocks sight")
	await frames(105)
	check(not observer.threat_reaction.episode_active and not observer.local_warning.has_report()
		and source.defense.alert.level == 0, "No false alarm or flight behind wall")


func check_shot() -> void:
	var shooter = map.villagers.filter(func(a): return a.guard_variant == &"crossbow")[0]
	shooter.position = ORIGIN
	shooter._stop_movement()
	shooter.unit_vision.face_at_rest(Vector2.RIGHT)
	zombie.position = ORIGIN + Vector2(150, 0)
	source.position = Vector2(250, 150)
	var listener = map.villagers[1]
	enable(listener, ORIGIN + Vector2(-115, 0))
	await frames(4)
	check(shooter.try_fire_defense_bolt(zombie) and listener.local_warning.attention_point == ORIGIN,
		"Actual crossbow release is audible beyond melee range")
	check(not shooter.local_warning.attention_point.is_finite(), "Shooter does not react to own shot")
	enable(shooter, ORIGIN)
	noise.emit_from(listener, NOISE.CRY)
	check(not shooter.local_warning.attention_point.is_finite(), "Reload takes priority over sound")

	# Stationary listeners in a separate area test local delivery beyond 64 hits.
	var crowd: Array[Node2D] = []
	var scene := load("res://scenes/villager.tscn") as PackedScene
	var center := Vector2(4100, 2100)
	for i in 72:
		var extra := scene.instantiate() as Node2D
		extra.set_meta(&"village_role", &"peasant")
		extra.position = center + Vector2((i % 9 - 4) * 17, (i / 9 - 3.5) * 19)
		map.add_child(extra)
		source.defense.register_resident(extra)
		enable(extra, extra.position)
		crowd.append(extra)
	source.position = center
	await frames(3)
	noise.emit_from(source, NOISE.CRY)
	check(crowd.all(func(a): return a.local_warning.attention_point == center),
		"One local query reaches all 72 nearby residents")


func check_surprise() -> void:
	var neighbor = map.villagers[1]
	enable(source, ORIGIN)
	enable(neighbor, ORIGIN + Vector2(70, 50))
	await frames(4)
	zombie.position = ORIGIN - Vector2.from_angle(source.unit_vision.facing_angle()) * 19
	zombie.aggro_target = source
	check(not neighbor.threat_detection.can_see(zombie), "Attack begins behind neighbor")
	zombie.set_physics_process(true)
	var saw_turn := false
	for tick in 135:
		await frames(1)
		if not neighbor.local_warning.look_direction.is_zero_approx() and neighbor.threat_detection.can_see(zombie):
			saw_turn = true
		if neighbor.threat_reaction.episode_active: break
	check(saw_turn and neighbor.threat_reaction.episode_active and not neighbor.threat_reaction.report_based,
		"Real attack leads to turn and personal recognition")
	check(source.local_warning.notifications_delivered == 0 and neighbor.local_warning.reports_received == 0,
		"Neighbor did not get a fabricated warning")
