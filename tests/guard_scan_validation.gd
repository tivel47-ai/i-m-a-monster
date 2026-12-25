# Godot --headless --path . --script tests/guard_scan_validation.gd --fixed-fps 60
extends "res://tests/local_combat_noise_validation.gd"


func run() -> void:
	for scenario in [check_variants, check_short_stop, check_sighting, check_lost_target,
			check_repeated_sightings, check_distraction, check_retry, check_post]:
		await setup()
		source.position = Vector2(220, 130)
		await scenario.call()
		await clear_map()
	print("Guard scan validation finished, failures: ", failures)
	quit(1 if failures else 0)


func guard_for(variant: StringName) -> Node2D:
	return map.villagers.filter(func(a): return a.guard_variant == variant)[0]


func station(guard, point := ORIGIN) -> void:
	enable(guard, point)
	var patrol = guard.guard_patrol
	patrol._scan_rng.seed = 13
	patrol._route().observation_indices = PackedInt32Array([1])
	patrol._route().observation_pause = Vector2(3, 3)
	var steps := PackedVector2Array([point - Vector2(40, 0), point, point + Vector2(100, 0)])
	patrol._set_steps(steps, patrol.State.PATROL, 1)


func facing(guard) -> Vector2:
	return Vector2.from_angle(guard.unit_vision.facing_angle())


func check_variants() -> void:
	var guards := {}
	for variant in [&"sword", &"shield", &"spear", &"crossbow"]:
		var guard = guard_for(variant)
		station(guard, ORIGIN + Vector2(0, guards.size() * 32 - 48))
		guards[guard] = {}
	await frames(9)
	for guard in guards:
		guards[guard] = {"start": facing(guard), "point": guard.position}
		check(guard.guard_patrol.look_direction.is_zero_approx(), "%s settles first" % guard.guard_variant)
	await frames(47)
	for guard in guards:
		guards[guard].first = facing(guard)
		var turn := absf(guards[guard].start.angle_to(guards[guard].first))
		check(turn >= PI / 4 - 0.001 and turn <= PI / 2 + 0.001, "%s looks to one side" % guard.guard_variant)
	paused = true
	var sword = guard_for(&"sword")
	var remaining: float = sword.guard_patrol.pause_remaining
	await frames(47)
	paused = false
	check(remaining == sword.guard_patrol.pause_remaining and facing(sword).is_equal_approx(guards[sword].first),
		"Tactical pause freezes both heading and timer")
	await frames(70)
	for guard in guards:
		var initial: Vector2 = guards[guard].start
		check(initial.cross(guards[guard].first) * initial.cross(facing(guard)) < 0,
			"%s looks to the other side" % guard.guard_variant)
		check(guard.position == guards[guard].point and guard.guard_patrol._cursor == 2
			and guard.guard_ai.memory.incidents.is_empty(), "%s stays put without intel" % guard.guard_variant)
	await frames(52)
	for guard in guards:
		check(facing(guard).is_equal_approx(guards[guard].start) and guard.guard_patrol.pause_remaining > 0,
			"%s prepares for departure" % guard.guard_variant)
	await frames(9)
	for guard in guards:
		check(guard.has_destination and guard.destination == guards[guard].point + Vector2(100, 0)
			and guard.guard_patrol.look_direction.is_zero_approx(), "%s resumes on time" % guard.guard_variant)


func check_short_stop() -> void:
	var guard = guard_for(&"crossbow")
	var disabled = guard_for(&"shield")
	disabled.guard_patrol.scan_enabled = false
	source.defense.alert.set_debug_level(source.defense.alert.Level.SUSPICION)
	station(guard)
	station(disabled, ORIGIN - Vector2(0, 60))
	await frames(6)
	var initial := facing(guard)
	var other := facing(disabled)
	check(absf(guard.guard_patrol.pause_remaining - 1.72) < 0.04, "Suspicion still shortens the pause")
	await frames(40)
	var side := facing(guard)
	await frames(36)
	check(not side.is_equal_approx(initial) and facing(guard).is_equal_approx(side),
		"Short stop uses only one side")
	check(facing(disabled).is_equal_approx(other), "Mission can opt a guard out")
	await frames(33)
	check(guard.has_destination and disabled.has_destination, "Neither stop was extended")


func check_sighting() -> void:
	var guard = guard_for(&"spear")
	var sensor = guard.threat_detection
	sensor.recognition_delay_min = 0.9
	sensor.recognition_delay_max = 0.9
	station(guard)
	await frames(12)
	var side := signf(guard.guard_patrol._scan_offset)
	zombie.position = ORIGIN + facing(guard).rotated(side * deg_to_rad(110)) * 105
	await frames(5)
	check(not sensor.can_see(zombie) and sensor.awareness == sensor.Awareness.UNAWARE,
		"Monster outside original sector is unknown")
	await frames(23)
	check(sensor.pending_target == zombie and guard.guard_ai.memory.incidents.is_empty(),
		"First glimpse starts normal recognition without instant intel")
	var fixed := facing(guard)
	await frames(20)
	check(facing(guard).is_equal_approx(fixed) and guard.guard_patrol.look_direction.is_zero_approx(),
		"Stops turning as soon as the monster enters the sector")
	await frames(60)
	check(guard.guard_ai.memory.incidents.has(zombie.get_instance_id()) and not guard.guard_ai.peaceful_duty()
		and guard.guard_patrol.look_direction.is_zero_approx(), "Confirmed sighting hands control to GuardAI")


func check_lost_target() -> void:
	var guard = guard_for(&"sword")
	guard.threat_detection.recognition_delay_min = 1.0
	station(guard)
	await frames(153)
	var fixed := facing(guard)
	zombie.position = ORIGIN + fixed * 110
	await frames(33)
	check(guard.threat_detection.pending_target == zombie and facing(guard).is_equal_approx(fixed)
		and not guard.has_destination, "Late sighting holds through scheduled departure")
	zombie.position = Vector2(100, 1600)
	await frames(7)
	check(guard.has_destination and guard.guard_patrol._cursor == 2 and guard.guard_ai.memory.incidents.is_empty(),
		"Losing an unconfirmed target releases the route without a search")


func check_repeated_sightings() -> void:
	var guard = guard_for(&"shield")
	guard.threat_detection.recognition_delay_min = 1.0
	station(guard)
	await frames(171)
	var point := ORIGIN + facing(guard) * 110
	for enemy in [zombie, map.get_node("Zombie2"), map.get_node("Zombie3")]:
		enemy.position = point
		await frames(33)
		check(guard.threat_detection.pending_target == enemy, "New glimpse remains unconfirmed")
		enemy.position = Vector2(100, 1600)
	check(guard.has_destination and guard.guard_ai.memory.incidents.is_empty(),
		"Successive glimpses share a single bounded extension")


func check_distraction() -> void:
	var guard = guard_for(&"shield")
	station(guard)
	await frames(49)
	source.position = ORIGIN - facing(guard) * 70
	noise.emit_from(source, NOISE.CRY)
	await frames(45)
	check(guard.guard_patrol.look_direction.is_zero_approx() and facing(guard).dot(ORIGIN.direction_to(source.position)) > 0.99,
		"Cry overrides a planned turn")
	await frames(155)
	check(not guard.local_warning.attention_point.is_finite() and guard.guard_patrol.look_direction.is_zero_approx()
		and guard.guard_patrol._cursor == 2, "Old scan does not restart after a distraction")
	station(guard)
	await frames(45)
	source.defense.alert.set_debug_level(source.defense.alert.Level.ALARM)
	await frames(3)
	check(guard.guard_patrol.look_direction.is_zero_approx(), "Alarm overrides routine scanning")


func check_retry() -> void:
	var guard = guard_for(&"sword")
	station(guard)
	var patrol = guard.guard_patrol
	patrol._steps[1] = ORIGIN + Vector2(60, 0)
	patrol._retries = 2
	guard._set_peaceful_destination(patrol._steps[1])
	guard.stalled_seconds = guard.MOVEMENT_STALL_TIMEOUT
	await frames(50)
	check(patrol._retries == 3 and patrol.look_direction.is_zero_approx(),
		"Skipping an unreachable observation point never starts a scan")
	station(guard)
	await frames(50)
	source.position = ORIGIN + facing(guard).rotated(PI / 4) * 65
	source._complete_conversion()
	await frames(40)
	check(guard.local_warning.attention_point == source.position and patrol.look_direction.is_zero_approx()
		and facing(guard).dot(ORIGIN.direction_to(source.position)) > 0.99,
		"Visible conversion replaces the planned turn")


func check_post() -> void:
	var guard = guard_for(&"crossbow")
	var patrol = guard.guard_patrol
	var zone = patrol._zone()
	zone.local_pause_duration = Vector2(3, 3)
	zone.local_move_probability = 0.0
	enable(guard, zone.global_position)
	guard.current_zone = zone
	guard._using_zone = true
	patrol._arrive_post()
	var duty: float = patrol.duty_remaining
	await frames(12)
	var start := facing(guard)
	await frames(128)
	check(not start.is_equal_approx(facing(guard)) and not guard.has_destination and patrol.state == patrol.State.POST,
		"Sentry scans during a yard pause")
	check(absf(duty - patrol.duty_remaining - 140.0 / 60) < 0.04, "Duty time continues during scan")
	var first := facing(guard)
	await frames(262)
	check(not facing(guard).is_equal_approx(first) and patrol.post_visits == 1, "Next yard pause gets one new look")
	var relief = guard_for(&"sword")
	enable(relief, zone.global_position + Vector2(24, 0))
	relief.current_zone = zone
	relief._using_zone = true
	relief.guard_patrol._arrive_post()
	check(patrol.state == patrol.State.LEAVING_POST and patrol.look_direction.is_zero_approx()
		and relief.guard_patrol.state == patrol.State.POST, "Physical relief cancels the previous sentry's look")
