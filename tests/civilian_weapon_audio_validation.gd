extends "res://tests/civilian_armament_validation.gd"

const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const R = AUDIO.REGISTRY
const TORCH_KEY := &"civilian_torch"
var audio: AUDIO


func run() -> void:
	await start_mission()
	mission.configure_progression(PROGRESSION.new("user://civilian_weapon_audio_validation.cfg"))
	audio = AUDIO.service()
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.position_smoothing_enabled = false
	camera.global_position = ARENA
	camera.call("_set_zoom_level", 1.85)
	check_registry()
	await melee_sounds()
	await ranged_sounds(&"sling", "wind_sling")
	await ranged_sounds(&"hunting_bow", "draw_bow")
	await torch_lifecycle()
	check_budget()
	mission.queue_free()
	await frames(2)
	check(audio.diagnostics().loops.is_empty() and audio.diagnostics().voices == 0, "Leaving Mission 1 cleans up all voices")
	await start_mission()
	check(not audio.diagnostics().loops.has(TORCH_KEY) and started(R.TORCH_LOOP) == 0, "Restart has no inherited torch")
	mission.queue_free()
	await frames(2)
	var map := LEGACY.instantiate()
	root.add_child(map)
	check(map.mission_audio == null and audio.diagnostics().voices == 0, "The test map does not install civilian weapon audio")
	map.queue_free()
	await frames(2)
	print("Civilian weapon audio: %d/%d passed" % [checks - failures, checks])
	quit(int(failures > 0))


func check_registry() -> void:
	var valid := true
	var count := 0
	var weapons: Dictionary = mission.civilian_weapon_catalog.weapons
	for id in weapons:
		check(R.CIVILIAN_WEAPONS.has(id), "Audio profile exists for " + String(id))
		for event in R.CIVILIAN_WEAPONS[id].values():
			var definition: Dictionary = R.EVENTS[event]
			for index in int(definition.count):
				var stream: AudioStreamWAV = audio._streams[event].get(index)
				valid = valid and stream != null and stream.format == AudioStreamWAV.FORMAT_16_BITS \
					and not stream.stereo and stream.mix_rate == 48000 and stream.get_length() > 0.0
				count += 1
	var loop: AudioStreamWAV = audio._streams[R.TORCH_LOOP].get(0)
	check(valid and count == 36, "36 short mono 48 kHz PCM16 variants are available")
	check(loop != null and loop.loop_mode == AudioStreamWAV.LOOP_FORWARD and is_equal_approx(loop.get_length(), 8.4),
		"Torch loop imports as a continuous 8.4-second stream")


func started(event: StringName) -> int:
	return int(audio.diagnostics().started.get(event, 0))


func clear_one_shots() -> void:
	for voice in audio._voices:
		if voice.active:
			audio._release(voice)


func armed(id: StringName, source, role := "peasant", point := ARENA) -> Node2D:
	var unit := resident(role, point)
	choose_weapon(unit, id)
	unit.escort.arm_from(source)
	return unit


func melee_sounds() -> void:
	for id in [&"pitchfork", &"axe", &"torch", &"hammer", &"club"]:
		var unit := armed(id, WEAPONS.Source.RECRUITMENT, "artisan" if id == &"hammer" else "peasant")
		var enemy := monster(ARENA + Vector2(13, 0))
		var profile: Dictionary = R.CIVILIAN_WEAPONS[id]
		var swing_before := started(profile.swing)
		var impact_before := started(profile.impact)
		var flesh_before := started(R.FLESH)
		await frames(2)
		unit.try_melee_contact(enemy)
		var hp: float = enemy.current_health
		unit._on_encounter_attack_timer_timeout()
		check(started(profile.swing) == swing_before + 1 and started(profile.impact) == impact_before + 1,
			"One movement and one actual impact for " + String(id))
		check(is_equal_approx(hp - enemy.current_health, unit.attack_damage) and started(R.FLESH) == flesh_before,
			"Armed contact has its normal damage and no duplicate generic impact")
		unit.cancel_encounter()
		unit._on_encounter_attack_timer_timeout()
		check(started(profile.impact) == impact_before + 1, "Canceled melee produces no impact")
		if id == &"pitchfork":
			var variants: Dictionary = audio._streams[profile.impact]
			audio._streams[profile.impact] = {}
			unit.try_melee_contact(enemy)
			hp = enemy.current_health
			unit._on_encounter_attack_timer_timeout()
			audio._streams[profile.impact] = variants
			check(is_equal_approx(hp - enemy.current_health, unit.attack_damage) and started(R.FLESH) == flesh_before + 1,
				"An absent weapon clip preserves damage and uses the existing contact")
		unit.queue_free()
		enemy.queue_free()
		await frames(2)
		clear_one_shots()


func ranged_sounds(id: StringName, phase: String) -> void:
	var unit := armed(id, WEAPONS.Source.SHELTER)
	var profile: Dictionary = R.CIVILIAN_WEAPONS[id]
	var enemy := monster(ARENA + Vector2(95, 0))
	var friend := resident("artisan", ARENA + Vector2(47, 0))
	unit.unit_vision.face_at_rest(Vector2.RIGHT)
	unit._civilian_visual._set_action_heading(Vector2.RIGHT)
	unit.civilian_projectile_released.connect(func(shot): projectile = shot)
	await frames(3)
	unit.ranged_ready_at = unit.defense.elapsed + 0.30
	var before := started(profile[phase])
	for index in 7:
		unit.try_fire_defense_bolt(enemy)
		await frames(1)
	check(started(profile[phase]) == before + 1, "Actual preparation plays once for %s (started %d, visual phase %s, last rejection %s)" %
		[id, started(profile[phase]) - before, unit._civilian_visual._equipment_phase, audio.diagnostics().rejection])
	var releases := started(profile.release)
	await frames(7)
	var preparation_active := false
	for voice in audio._voices:
		preparation_active = preparation_active or (voice.event == profile[phase] and not voice.retiring)
	check(not preparation_active and started(profile.release) == releases, "Canceled preparation stops without release")
	unit.ranged_ready_at = 0.0
	aim(unit, false)
	var inside := started(profile.impact)
	unit.try_fire_defense_bolt(enemy)
	check(started(profile.release) == releases + 1 and started(profile.impact) == inside, "Physical creation plays release only")
	var start: Vector2 = projectile.global_position
	mission.toggle_tactical_pause()
	await frames(5)
	check(paused and projectile.global_position == start and started(profile.release) == releases + 1,
		"Pause holds a pending projectile without repeat audio")
	mission.toggle_tactical_pause()
	await frames(38)
	check(started(profile.impact) == inside + 1 and friend.current_health == friend.max_health,
		"Hit is audible only on the actual monster after pass-through")
	clear_one_shots()

	unit.ranged_ready_at = 0.0
	aim(unit, true)
	var obstacles := started(profile.obstacle)
	unit.try_fire_defense_bolt(enemy)
	await frames(60)
	check(not is_instance_valid(projectile) and started(profile.impact) == inside + 1
		and started(profile.obstacle) == obstacles, "Expiration after a miss produces no impact")
	clear_one_shots()

	unit.ranged_ready_at = 0.0
	aim(unit, true)
	unit.try_fire_defense_bolt(enemy)
	var incidental := monster(ARENA + projectile.direction * 57.0)
	await frames(24)
	var impact_position := Vector2.INF
	for voice in audio._voices:
		if voice.event == profile.impact:
			impact_position = voice.position
	check(started(profile.impact) == inside + 2 and impact_position.distance_to(incidental.global_position) < 20.0,
		"A deviant shot sounds at the incidental collider")
	incidental.queue_free()
	await frames(2)
	clear_one_shots()

	unit.ranged_ready_at = 0.0
	aim(unit, false)
	unit.try_fire_defense_bolt(enemy)
	var wall := StaticBody2D.new()
	wall.collision_layer = 32
	wall.position = ARENA + Vector2(43, 0)
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(6, 30)
	collider.shape = shape
	wall.add_child(collider)
	mission.add_child(wall)
	await frames(22)
	check(started(profile.obstacle) == obstacles + 1 and started(profile.impact) == inside + 2,
		"An intervening solid runs the obstacle event only")
	wall.queue_free()
	await frames(2)
	clear_one_shots()

	enemy.global_position = ARENA + Vector2(13, 0)
	unit.begin_encounter(Color.WHITE, enemy, true)
	unit.ranged_ready_at = 0.0
	var flesh := started(R.FLESH)
	var shots := started(profile.release)
	unit._on_encounter_attack_timer_timeout()
	check(started(R.FLESH) == flesh + 1 and started(profile.release) == shots and unit.escort.weapon == id,
		"Ranged fallback uses the existing unarmed impact and retains the weapon")
	unit.cancel_encounter()
	enemy.global_position = ARENA + Vector2(95, 0)
	unit.ranged_ready_at = 0.0
	aim(unit, false)
	await frames(2)
	var normal_speed := Engine.time_scale
	Engine.time_scale = 2.0
	unit.try_fire_defense_bolt(enemy)
	check(started(profile.release) == shots + 1, "Ranged presentation resumes after melee")
	var pitch := 0.0
	for voice in audio._voices:
		if voice.event == profile.release:
			pitch = voice.player.pitch_scale
	var launch: Vector2 = projectile.global_position
	var speed: float = projectile.speed
	await frames(4)
	Engine.time_scale = normal_speed
	check(pitch >= 0.96 and pitch <= 1.04 and projectile.global_position.distance_to(launch) > speed * 0.06,
		"At 2x simulation speed the projectile advances faster while release pitch stays in range")
	unit.queue_free()
	enemy.queue_free()
	friend.queue_free()
	await frames(2)
	if is_instance_valid(projectile):
		projectile.queue_free()
	clear_one_shots()


func torch_lifecycle() -> void:
	var system = mission.mission_audio._weapon_audio
	var first := armed(&"torch", WEAPONS.Source.RECRUITMENT)
	var second := armed(&"torch", WEAPONS.Source.CHURCH, "artisan", ARENA + Vector2(68, 0))
	var before := started(R.TORCH_LOOP)
	system.sample_torches(ARENA)
	check(system._torch_source == first.get_instance_id() and started(R.TORCH_LOOP) == before + 1,
		"Two torches start one loop at the nearest carrier")
	var voice = audio._loops.get(TORCH_KEY)
	first.global_position += Vector2(2, 4)
	system.follow_torch(ARENA)
	check(voice != null and voice.position.is_equal_approx(first.civilian_torch_world_point())
		and started(R.TORCH_LOOP) == before + 1, "Loop follows the torch head without restarting")
	await frames(3)
	mission.toggle_tactical_pause()
	await frames(4)
	check(voice != null and voice.player.stream_paused, "Tactical pause freezes the playing flame")
	mission.toggle_tactical_pause()
	first.note_barricade_work_visual()
	check(not audio._loops.has(TORCH_KEY) and first.escort.weapon == &"torch", "Work stops the loop while equipment is retained")
	await frames(4)
	system.sample_torches(ARENA)
	check(system._torch_source == first.get_instance_id(), "Flame returns with the equipment after work")
	var workshop: InteractiveBuilding
	for building in mission.buildings:
		if building.get_parent().name == &"Blacksmith":
			workshop = building
			break
	check(workshop != null, "The authored workshop is available for indoor audio")
	if workshop != null:
		first.interior_building = workshop
		first._civilian_visual.set_equipment_room(workshop.layout)
		workshop.show_interior(false)
		workshop.layout.set_roof_alpha(1.0)
		check(system._torch_source == 0, "An opaque roof immediately suppresses the current indoor flame")
		workshop.layout.set_roof_alpha(0.4)
		system.sample_torches(ARENA)
		check(system._torch_source == second.get_instance_id(), "An unexposed room has no precise torch source")
		workshop.show_interior(true)
		workshop.layout.set_roof_alpha(0.0)
		system.sample_torches(ARENA)
		check(system._torch_source == first.get_instance_id(), "A revealed room restores the nearest flame")
		first.interior_building = null
		first._civilian_visual.set_equipment_room(null)
	first._die()
	check(not audio._loops.has(TORCH_KEY), "Death immediately removes its flame")
	system.sample_torches(ARENA)
	check(system._torch_source == second.get_instance_id(), "Another visible carrier can take the flame slot")
	second._complete_conversion()
	check(not audio._loops.has(TORCH_KEY) and system._visible_torches.is_empty(), "Conversion leaves no human torch audio")
	first.queue_free()
	second.queue_free()
	await frames(2)


func check_budget() -> void:
	for event in R.EVENTS:
		if R.EVENTS[event].get("budget") != R.CIVILIAN_BUDGET:
			continue
		for index in 4:
			audio.play_at(event, ARENA + Vector2(index, 0))
	var count := 0
	for voice in audio._voices:
		if voice.active and not voice.retiring and R.EVENTS[voice.event].get("budget") == R.CIVILIAN_BUDGET:
			count += 1
	check(count == AUDIO.BUDGET_LIMITS[R.CIVILIAN_BUDGET], "Different civilian weapons share a bounded voice budget")
	var release: StringName = R.CIVILIAN_WEAPONS[&"sling"].release
	check(not audio.play_at(release, ARENA + Vector2(4000, 0)), "Camera distance rejects inaudible fire")
