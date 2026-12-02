# Godot --headless --path . --fixed-fps 60 --script tests/priest_ability_audio_validation.gd
extends "res://tests/priest_corruption_validation.gd"

const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const SETTINGS = preload("res://scripts/game_settings.gd")
const RESIDENT = preload("res://scenes/villager.tscn")
const ROUTINE = preload("res://scripts/priest_routine.gd")
const REGISTRY = AUDIO.REGISTRY
const DETECTION := REGISTRY.CORRUPTION_DETECTED
const SANCTIFICATION := REGISTRY.MALEDICTUM_SUCCEEDED
var audio: AUDIO


func run() -> void:
	audio = AUDIO.service() as AUDIO
	await fixture()
	check_registry()
	await exterior_successes()
	await dispose()
	check(audio.diagnostics().voices == 0 and audio.diagnostics().loops.is_empty(),
		"Unloading the mission stops all audio")
	await fixture()
	await interior_successes()
	await dispose()
	await fixture()
	await registration_and_rejection()
	await dispose()
	print("IDEA-004 audio: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func set_listener(point: Vector2, zoom := 2.0) -> void:
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.position_smoothing_enabled = false
	camera.global_position = point
	camera.call("_set_zoom_level", zoom)
	camera.force_update_scroll()


func started(event: StringName) -> int:
	return int(audio.diagnostics().started.get(event, 0))


func active_voice(event: StringName) -> AUDIO.Voice:
	for voice in audio._voices:
		if voice.event == event and not voice.retiring:
			return voice
	return null


func check_registry() -> void:
	for event: StringName in [DETECTION, SANCTIFICATION]:
		var definition: Dictionary = REGISTRY.EVENTS[event]
		var stream: AudioStreamWAV = audio._streams[event].get(0)
		var duration := 0.420 if event == DETECTION else 1.220
		check(audio.has_recordings(event) and ResourceLoader.exists(REGISTRY.path_for(definition, 0)),
			"Registry can load " + String(event))
		check(stream != null and stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.mix_rate == 48000
			and not stream.stereo and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED
			and is_equal_approx(stream.get_length(), duration), "Imported one-shot is mono PCM16 at 48 kHz")
	var bus := AudioServer.get_bus_index(&"Abilities")
	check(bus != -1 and AudioServer.get_bus_send(bus) == &"Master" and AudioServer.get_bus_volume_db(bus) == -2.0,
		"Abilities bus uses the existing nominal gain and Master route")
	var settings := SETTINGS.new()
	settings.audio_levels[&"Master"] = 0.0
	settings.apply_audio()
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master"))
		and not settings.audio_levels.has(&"Abilities"), "Master mute applies through the route without a new setting")
	settings.audio_levels = SETTINGS.default_audio_levels()
	settings.apply_audio()


func exterior_successes() -> void:
	var a := infect_at(0, Vector2(70, 0))
	set_listener(ORIGIN)
	await sync_space()
	ai.update_corruption(0.0)
	check(started(DETECTION) == 0 and ai._corruption_visual.frame == 0, "Detection starts silently")
	ai.update_corruption(1.0)
	check(started(DETECTION) == 0 and not a.has_exposed_infection(), "Partial detection is silent")
	var wall := blocker(ORIGIN + Vector2(35, 0))
	await sync_space()
	ai.update_corruption(2.0)
	check(started(DETECTION) == 0 and ai.detection_progress.is_empty(), "Occlusion clears detection without a cue")
	wall.queue_free()
	var b := infect_at(1, Vector2(0, 80))
	await sync_space()
	ai.update_corruption(0.0)
	ai.update_corruption(1.99)
	mission.toggle_tactical_pause()
	await sync_space()
	ai.update_corruption(2.0)
	check(paused and started(DETECTION) == 0 and not a.has_exposed_infection(), "Tactical pause emits no exposure or audio")
	mission.toggle_tactical_pause()
	ai.update_corruption(0.01)
	check(detected.size() == 2 and a.has_exposed_infection() and b.has_exposed_infection()
		and ai._corruption_visual.frame == 11 and a.has_node("ExposedInfectionMark") and b.has_node("ExposedInfectionMark"),
		"Both detections commit after resume and update the eye and both seals")
	check(started(DETECTION) == 1 and audio.diagnostics().rejected.get("Интервал повтора", 0) == 1,
		"Simultaneous exposures both request audio but the same-priest duplicate is suppressed")
	var detection := active_voice(DETECTION)
	check(detection != null and detection.position == priest.global_position and detection.source == priest.get_instance_id()
		and detection.following == null and detection.interior == null, "Detection is fixed at the exterior priest position")
	if detection != null:
		check(detection.player is AudioStreamPlayer2D and detection.player.bus == &"Abilities"
			and detection.player.max_distance == 450.0 and is_equal_approx(detection.player.attenuation, 1.35)
			and is_equal_approx(detection.player.panning_strength, 0.65) and detection.player.pitch_scale == 1.0
			and detection.priority == 60 and detection.base_db == -9.0, "Detection voice uses its registered spatial mix")
	ai.update_corruption(2.0)
	check(started(DETECTION) == 1 and detected.size() == 2, "Continued observation produces no new detection")

	b.global_position = ORIGIN + Vector2(0, 251)
	check(ai.update_maledictum(0.0) and ai.maledictum_target == a and started(SANCTIFICATION) == 0,
		"Cast starts silently")
	check(ai.update_maledictum(0.25) and started(SANCTIFICATION) == 0, "Partial cast is silent")
	a.global_position = ORIGIN + Vector2(251, 0)
	check(not ai.update_maledictum(0.25) and started(SANCTIFICATION) == 0
		and not a.has_node("MaledictumBeam") and ai.maledictum_cooldown == 0.0, "Interrupted range check has no sound or beam")
	a.global_position = ORIGIN + Vector2(70, 0)
	ai.update_maledictum(0.0)
	ai.update_maledictum(0.49)
	check(started(SANCTIFICATION) == 0 and not a.has_sanctified_infection(), "Cast remains silent through 0.49 seconds")
	ai.update_maledictum(0.01)
	check(started(SANCTIFICATION) == 1 and a.has_sanctified_infection()
		and a.has_node("MaledictumBeam") and ai.maledictum_cooldown == 10.0, "Sound starts on visual and gameplay commit")
	var holy := active_voice(SANCTIFICATION)
	check(holy != null and active_voice(DETECTION) != null and audio.diagnostics().categories.get(&"Abilities", 0) == 2,
		"Independent registered events overlap")
	if holy == null:
		return
	var origin := a.global_position
	check(holy.position == origin and holy.source == a.get_instance_id() and holy.following == null
		and holy.interior == null and holy.player.bus == &"Abilities", "Maledictum comes from the target")
	check(holy.player.max_distance == 550.0 and is_equal_approx(holy.player.attenuation, 1.35)
		and is_equal_approx(holy.player.panning_strength, 0.75) and holy.player.pitch_scale == 1.0
		and holy.priority == 72 and holy.base_db == -6.0, "Maledictum voice uses its registered spatial mix")

	var held_clock := audio._clock
	mission.toggle_tactical_pause()
	await sync_space()
	check(is_equal_approx(held_clock, audio._clock) and holy.active and not holy.player.can_process(),
		"A pending one-shot and its repeat clock pause with the mission")
	mission.toggle_tactical_pause()
	await sync_space()
	mission.toggle_tactical_pause()
	check(holy.active and holy.player.stream_paused, "A live ability stream pauses after playback has begun")
	mission.toggle_tactical_pause()
	check(not holy.player.stream_paused and holy.player.pitch_scale == 1.0, "Mission one-shot resumes at its original pitch")
	a.global_position += Vector2(30, 0)
	a.take_damage(1000.0)
	a.queue_free()
	check(holy.position == origin and holy.player.global_position == origin and holy.active,
		"The committed tail stays at its original position after target movement and removal")
	for _tick in 10:
		await process_frame
	check(started(DETECTION) == 1 and started(SANCTIFICATION) == 1, "Suppressed repeats are never queued")


func interior_successes() -> void:
	var room: Node2D = priest.defense.last_stand.church
	var carrier := infect_at(0, Vector2.ZERO)
	var occupants := [priest, carrier]
	for index in occupants.size():
		var resident: Node2D = occupants[index]
		resident.global_position = room.layout.interior(float(index) * 15.0, 35.0)
		resident.interior_building = room
		resident.building_task = room
		room.residents.append(resident)
	var original_speed := Engine.time_scale
	Engine.time_scale = 2.0
	var external: Vector2 = room.layout.exterior(85.0)
	set_listener(external)
	await sync_space()
	room.show_interior(false)
	var delta := priest.get_physics_process_delta_time()
	ai.update_corruption(0.0)
	for _tick in roundi(2.0 / delta) - 1:
		ai.update_corruption(delta)
	check(started(DETECTION) == 0 and is_equal_approx(delta, 2.0 / 60.0),
		"At 2× no detection is requested before two simulation seconds")
	ai.update_corruption(delta)
	ai.update_maledictum(0.0)
	for _tick in roundi(0.5 / delta) - 1:
		ai.update_maledictum(delta)
	check(started(DETECTION) == 1 and started(SANCTIFICATION) == 0, "At 2× cast waits its full simulation interval")
	ai.update_maledictum(delta)
	Engine.time_scale = original_speed
	check(carrier.has_sanctified_infection() and started(SANCTIFICATION) == 1
		and not ai._corruption_visual.visible and not carrier.has_node("MaledictumBeam"),
		"Valid same-room successes sound even when the world effects are hidden")
	var detection := active_voice(DETECTION)
	var holy := active_voice(SANCTIFICATION)
	check(detection != null and holy != null and detection.interior != null and holy.interior != null
		and detection.interior.get_ref() == room and holy.interior.get_ref() == room
		and detection.position == priest.global_position and holy.position == carrier.global_position,
		"Each sound captures the correct source and room")
	if detection == null or holy == null:
		return
	var detection_covered: float = detection.player.volume_db
	var holy_covered: float = holy.player.volume_db
	check(not room.audio_is_exposed(audio.listener_position()) and is_equal_approx(detection_covered, detection.base_db - 8.0)
		and is_equal_approx(holy_covered, holy.base_db - 8.0), "The existing concealed room gain applies once")
	room.show_interior(true)
	check(is_equal_approx(audio._voice_db(detection, REGISTRY.EVENTS[DETECTION]), detection_covered + 8.0)
		and is_equal_approx(audio._voice_db(holy, REGISTRY.EVENTS[SANCTIFICATION]), holy_covered + 8.0),
		"Revealing the room restores nominal gains for both cues")


func registration_and_rejection() -> void:
	var bridge: Node = mission.mission_audio
	var defense := mission.get_node("VillageDefense")
	set_listener(ORIGIN)
	bridge.initialize(mission)
	defense.priest_registered.emit(ai)
	check(started(DETECTION) == 0 and started(SANCTIFICATION) == 0 and bridge._priest_ais.size() == 1,
		"Restart begins clean, and repeated initialization and registration are idempotent")
	var carrier := infect_at(0, Vector2(70, 0))
	await sync_space()
	ai.update_corruption(0.0)
	ai.update_corruption(2.0)
	check(started(DETECTION) == 1 and audio.diagnostics().rejected.get("Интервал повтора", 0) == 0,
		"One confirmed event requests the cue exactly once after registration")
	var extra := RESIDENT.instantiate() as Node2D
	var routine := ROUTINE.new()
	routine.name = "PriestRoutine"
	extra.add_child(routine)
	extra.set_meta("village_role", "priest")
	mission.get_node("Villagers").add_child(extra)
	extra.global_position = ORIGIN + Vector2(8, 0)
	extra.set_physics_process(false)
	defense.register_resident(extra)
	extra.priest_ai.corruption_detected.emit(carrier)
	check(started(DETECTION) == 2 and bridge._priest_ais.size() == 2,
		"A newly registered priest uses a separate repeat window")
	var detached_ai: Node = extra.priest_ai
	extra.remove_child(detached_ai)
	check(bridge._priest_ais.size() == 1
		and not detached_ai.corruption_detected.is_connected(bridge._on_corruption_detected.bind(extra)),
		"Removing an AI disconnects its ability audio immediately")
	detached_ai.free()
	extra.queue_free()
	var event: Dictionary = REGISTRY.EVENTS[DETECTION]
	check(audio._audibility(event, ORIGIN) > audio._audibility(event, ORIGIN + Vector2(350, 0))
		and not audio.play_at(DETECTION, ORIGIN + Vector2(500, 0), 0)
		and audio.diagnostics().rejected.get("Вне зоны слышимости", 0) == 1, "Distance attenuates and then rejects the cue")
	check(not audio.play_at(DETECTION, ORIGIN + Vector2(400, 0), 0)
		and audio.diagnostics().rejected.get("Лимит голосов", 0) == 1, "Both active voices block a weaker third detection")
	var variants: Dictionary = audio._streams[SANCTIFICATION]
	audio._streams[SANCTIFICATION] = {}
	ai.update_maledictum(0.0)
	ai.update_maledictum(0.5)
	audio._streams[SANCTIFICATION] = variants
	check(started(SANCTIFICATION) == 0 and audio.diagnostics().rejected.get("Нет записей", 0) == 1
		and carrier.has_sanctified_infection() and carrier.has_node("MaledictumBeam") and ai.maledictum_cooldown == 10.0,
		"A missing cue preserves sanctification, cooldown and visual")
	var dying := infect_at(1, Vector2(0, 80))
	ai.update_corruption(0.0)
	priest.take_damage(1000.0)
	ai.update_corruption(2.0)
	check(started(DETECTION) == 2 and not dying.has_exposed_infection(), "Priest death cannot produce a new exposure cue")
	bridge.shutdown()
	check(bridge._priest_ais.is_empty() and not defense.priest_registered.is_connected(bridge._connect_priest_audio)
		and audio.diagnostics().voices == 0, "Explicit mission shutdown disconnects priests and clears voices")
