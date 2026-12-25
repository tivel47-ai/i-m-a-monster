# Godot --headless --path . --script tests/warning_and_idle_validation.gd --fixed-fps 60
extends "res://tests/local_combat_noise_validation.gd"

var guard: Node2D


func run() -> void:
	for scenario in [real_cry, competing_reports, blocked_view, messenger, sheltered_listener, quiet_activity, conversation, interruption]:
		seed(293)
		await setup()
		for attempt in 120:
			if source.local_warning._valid_position(ORIGIN + Vector2(90, -43)): break
			await frames(1)
		source.defense.observation_rng.seed = 34
		source.defense.idle_rng.seed = 51
		guard = map.villagers.filter(func(a): return a.guard_variant == &"sword")[0]
		guard.guard_ai.rng.seed = 121
		await scenario.call()
		await clear_map()
	print("Warning and idle validation finished, failures: ", failures)
	quit(1 if failures else 0)


func heading(actor) -> Vector2:
	return Vector2.from_angle(actor.unit_vision.facing_angle())


func report(id: int, point: Vector2) -> Dictionary:
	return {"incident": id, "source": source.get_instance_id(), "observed_at": source.defense.elapsed,
		"point": point, "count": 1, "credibility": 0.75, "relay": 0, "help": false}


func real_cry() -> void:
	guard.position = ORIGIN + Vector2(90, 90)
	await frames(3)
	enable(source, ORIGIN)
	source.threat_reaction.hesitation_probability = 0.0
	source.threat_reaction.reporting_share_of_escape = 0.0
	source.escort.rng.seed = 60
	enable(guard, guard.position)
	guard.guard_patrol.pause_remaining = 2.8
	await frames(4)
	zombie.position = ORIGIN + Vector2(90, -43)
	var origin: Vector2 = guard.position
	for tick in 90:
		await frames(1)
		if guard.local_warning.reports_received > 0: break
	print("Escape cry: ", guard.name, ", deliveries ", source.local_warning.notifications_delivered,
		", reports ", guard.local_warning.reports_received, ", alert ", source.defense.alert.level)
	check(source.local_warning.notifications_delivered > 0 and guard.local_warning.reports_received == 1,
		"Real escape cry reaches the stationary guard")
	check(guard.local_warning.attention_point == zombie.position and not guard.threat_detection.can_see(zombie),
		"Guard gets only the reported position before turning")
	check(guard.guard_ai.memory.tasks.is_empty() and not guard.local_warning.has_report()
		and source.defense.alert.level == 1, "No automatic investigation or civilian shelter response")
	await frames(38)
	check(guard.position == origin and guard.threat_detection.can_see(zombie),
		"Guard sees the monster without leaving the stop")
	await frames(65)
	check(not guard.guard_ai.peaceful_duty() and not guard.local_warning.attention_point.is_finite(),
		"Personal recognition takes over before patrol was due to move")


func competing_reports() -> void:
	var point := ORIGIN - Vector2(135, 0)
	enable(guard, ORIGIN + Vector2(70, 0))
	var patrol = guard.guard_patrol
	var goal := ORIGIN + Vector2(190, 0)
	patrol._set_steps(PackedVector2Array([ORIGIN, goal]), patrol.State.PATROL, 1)
	await frames(8)
	guard.local_warning.hear_noise(ORIGIN + Vector2(130, 0), noise._rng)
	await frames(32)
	var stopped: Vector2 = guard.position
	var first := report(101, point)
	check(guard.guard_ai.receive_message(first, source), "Speaker is in range even if danger is farther away")
	await frames(24)
	check(heading(guard).dot(Vector2.LEFT) > 0.99 and guard.position == stopped,
		"Eyewitness overrides ambiguous noise without stepping forward")
	var end: float = guard.local_warning._watch_until
	check(not guard.guard_ai.receive_message(first, source), "Duplicate evidence rejected")
	guard.guard_ai.receive_message(report(102, goal), source)
	guard.guard_ai.receive_message(report(101, goal), source)
	guard.local_warning.hear_noise(goal, noise._rng)
	await frames(28)
	check(guard.local_warning.attention_point == point and guard.local_warning._watch_until == end
		and heading(guard).dot(Vector2.LEFT) > 0.99, "Other sources cannot redirect or extend a warning")
	check(guard.guard_ai.memory.tasks.is_empty() and guard.guard_ai.outbox.is_empty()
		and guard.get_recognized_threat() == null, "No follow-up search, broadcast or forged target")
	await frames(110)
	check(guard.position.x > stopped.x and guard.destination == goal and patrol._cursor == 1,
		"Unverified warning releases the original patrol path")
	await frames(125)
	guard.guard_ai.receive_message(report(101, point), source)
	check(not guard.local_warning.attention_point.is_finite(), "Same incident cannot restart the look")
	var old := report(103, point)
	old.observed_at -= 12.0
	guard.guard_ai.receive_message(old, source)
	check(not guard.local_warning.attention_point.is_finite(), "Old information cannot start a fresh turn")


func blocked_view() -> void:
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(6, 90)
	wall.add_child(shape)
	wall.position = ORIGIN - Vector2(40, 0)
	map.add_child(wall)
	enable(guard, ORIGIN + Vector2(55, 0))
	zombie.position = ORIGIN - Vector2(105, 0)
	await frames(4)
	guard.guard_ai.receive_message(report(zombie.get_instance_id(), zombie.position), source)
	await frames(86)
	check(guard.unit_vision.contains(zombie.position) and not guard.threat_detection.can_see(zombie),
		"Guard looks towards the report but cannot see through a wall")
	check(guard.guard_ai.visible_enemies.is_empty() and guard.guard_ai.last_seen_id == 0
		and guard.guard_ai.memory.tasks.is_empty(), "Blocked target never becomes personal evidence")


func messenger() -> void:
	enable(guard, ORIGIN + Vector2(70, 0))
	enable(source, ORIGIN)
	var message := report(105, ORIGIN - Vector2(100, 0))
	check(source.escort.reporter.observe(message), "A messenger has a live report")
	check(guard.guard_ai.receive_message(message, source)
		and guard.guard_ai.investigation.phase == guard.guard_ai.investigation.Phase.CONTACT,
		"A real meeting still starts the existing investigation")
	check(not guard.local_warning.attention_point.is_finite(), "No competing look during messenger contact")


func sheltered_listener() -> void:
	var listener = map.villagers[1]
	enable(listener, ORIGIN + Vector2(55, 0))
	var point := ORIGIN - Vector2(105, 0)
	source.local_warning.firsthand_report = report(106, point)
	source.local_warning.sending_escape_warning = true
	var warning = listener.local_warning
	check(warning.receive_warning(source, point) and listener.threat_reaction.report_based
		and listener.threat_reaction.seeking_home, "Civilians still seek shelter immediately")
	var previous: float = warning.remaining
	var stale := report(107, ORIGIN + Vector2(100, 0))
	stale.observed_at -= 12.0
	source.local_warning.firsthand_report = stale
	check(not warning.receive_warning(source, stale.point) and warning.remaining == previous
		and warning.reported_position == point and listener.threat_reaction.report_based,
		"Expired warning does not erase fresh evidence")
	source.local_warning.sending_escape_warning = false
	await frames(10)
	check(warning.notifications_delivered == 0 and listener.get_recognized_threat() == null,
		"Second-hand evidence does not become a new cry or a visual target")


func make_zone(activity: int) -> ActivityZone2D:
	var zone := ActivityZone2D.new()
	zone.position = ORIGIN
	zone.polygon = PackedVector2Array([Vector2(-120,-120), Vector2(120,-120), Vector2(120,120), Vector2(-120,120)])
	zone.activity = activity
	zone.duration_override = Vector2(15, 15)
	zone.local_pause_duration = Vector2(5, 5)
	zone.local_move_probability = 0.0
	map.add_child(zone)
	return zone


func rest(actor, zone, point: Vector2, chance := 1.0) -> void:
	enable(actor, point)
	actor.idle_glance_chance = chance
	actor.current_activity = zone.activity
	actor.current_zone = zone
	actor._begin_wait(true)


func quiet_activity() -> void:
	var artisan = map.villagers.filter(func(a): return a.get_meta("village_role") == "artisan")[0]
	rest(source, make_zone(source.Activity.HOME), ORIGIN)
	rest(artisan, make_zone(source.Activity.WORK), ORIGIN + Vector2(55, 0))
	var walker = map.villagers[2]
	var zone := make_zone(source.Activity.WANDER)
	zone.local_pause_duration = Vector2(2, 2)
	rest(walker, zone, ORIGIN - Vector2(65, 0))
	var initial := [heading(source), heading(artisan), heading(walker)]
	check(walker._glance_at_remaining < 0, "Short pauses never schedule turns")
	await frames(60)
	check(heading(source) == initial[0] and heading(artisan) == initial[1], "No immediate turn on arrival")
	paused = true
	var remaining: float = source.local_wait_remaining
	await frames(25)
	paused = false
	check(source.local_wait_remaining == remaining, "Tactical pause freezes ordinary activity")
	await frames(326)
	for actor in [source, artisan]:
		var before: Vector2 = initial[0 if actor == source else 1]
		check(absf(absf(before.angle_to(heading(actor))) - PI / 4) < 0.01,
			"One small side glance during " + str(actor.current_activity))
		check(not actor.has_destination and actor._glance_at_remaining < 0 and absf(actor.wait_remaining - 8.57) < 0.04
			and not actor.local_warning.attention_point.is_finite(), "Activity duration and attention slot unchanged")
	check(heading(walker) == initial[2] and source.defense.alert.level == 0, "No repeated scanning or false suspicion")


func conversation() -> void:
	var zone := make_zone(source.Activity.SOCIAL)
	var neighbor = map.villagers[1]
	rest(source, zone, ORIGIN)
	var toward := heading(source).rotated(deg_to_rad(-80))
	rest(neighbor, zone, ORIGIN + toward * 55, 0.0)
	var original := heading(neighbor)
	await frames(200)
	check(heading(source).dot(toward) > 0.95 and heading(neighbor) == original,
		"Social glance faces a visible neighbor without commanding them")
	var fixed := heading(source)
	neighbor.position = ORIGIN + Vector2(0, 100)
	await frames(65)
	check(heading(source) == fixed and source.position == ORIGIN, "No tracking or following a departing neighbor")


func interruption() -> void:
	rest(source, make_zone(source.Activity.SOCIAL), ORIGIN)
	check(source._glance_at_remaining > 0.0, "A long pause can schedule a glance")
	source.local_warning.hear_noise(ORIGIN + Vector2(70, 0), noise._rng)
	await frames(46)
	check(source._glance_at_remaining < 0 and heading(source).dot(Vector2.RIGHT) > 0.99,
		"Combat noise cancels the planned peaceful turn")
	await frames(260)
	check(heading(source).dot(Vector2.RIGHT) > 0.99 and source.current_activity == source.Activity.SOCIAL,
		"Interrupted glance is not queued after the sound")
