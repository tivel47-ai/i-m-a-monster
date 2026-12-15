extends SceneTree

const MISSION := preload("res://scenes/village_simulation_map.tscn")
const TEST_MAP := preload("res://scenes/test_map.tscn")
const ATMOSPHERE := preload("res://scripts/mission_atmosphere.gd")
const AUDIO := preload("res://scripts/audio/audio_manager.gd")
const PROFILE := preload("res://scripts/zombie_progression.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(label)


func _run() -> void:
	var mission := MISSION.instantiate() as Node2D
	mission.configure_progression(PROFILE.new("res://.godot/mission_atmosphere_validation.cfg"))
	var weather := mission.get_node("MissionAtmosphere") as ATMOSPHERE
	weather.weather_profile = ATMOSPHERE.WEATHER.new()
	weather.weather_profile.initial_weights = PackedFloat32Array([1.0])
	root.add_child(mission)
	var camera := mission.get_node("Camera2D") as Camera2D
	var light := weather.get_node("Sunlight") as Polygon2D
	var ground := mission.get_node("Ground")
	var ambient := mission.get_node("MissionAudio")
	var audio := AUDIO.service() as AUDIO
	var smoke := mission.find_child("ChimneySmoke", true, false) as Polygon2D
	_check(is_instance_valid(weather) and light.polygon.size() == 4 and weather._smoke_materials.size() >= 2,
		"Mission 01 installs sunlight and groups the existing chimney materials")
	_check(mission.find_children("ChimneySmoke", "Polygon2D", true, false).size() == 15,
		"All authored smoke sources remain present")
	_check(weather._until_gust >= 15.0 and weather._until_gust <= 40.0,
		"First natural gust waits between 15 and 40 seconds")
	_check(light.z_index < mission.command_overlay.z_index
		and light.z_index < mission.get_node("LastStand").z_index
		and mission.get_node("CanvasLayer").layer > 0, "Orders, process bars and HUD are above sunlight")
	var has_wind := audio.has_recordings(&"ambience.wind.base")
	_check(audio._loops.has(&"wind") == has_wind, "The wind loop starts when its optional recording is available")
	var wind_voice = audio._loops.get(&"wind")
	await process_frame
	await process_frame

	weather._rng.seed = 827
	weather._until_gust = 0.02
	var visited := {}
	var peak := 0.0
	var max_step := 0.0
	for index in 850:
		var before := weather.wind_strength
		weather._process(0.02)
		peak = maxf(peak, weather.wind_strength)
		max_step = maxf(max_step, absf(weather.wind_strength - before))
		visited[weather.gust_state] = true
	_check(visited.size() == 4 and weather.gust_state == ATMOSPHERE.Gust.CALM,
		"Natural gust progresses through buildup, peak and decay")
	_check(weather._gust_duration >= 5.0 and weather._gust_duration <= 12.0 and peak >= 0.75
		and max_step < 0.06, "Natural gust is long, visible and continuous")
	_check(weather._until_gust > 0.0 and weather._until_gust <= 40.0,
		"After decay, the next gust is scheduled during a new calm interval")
	_check(is_equal_approx(weather.wind_direction.length(), 1.0)
		and absf(weather.wind_direction.angle_to(weather.prevailing_direction)) <= 0.73,
		"Wind stays normalized and close to the prevailing direction")

	weather.set_review_state(&"calm")
	for index in 240:
		weather._process(1.0 / 60.0)
	ambient._sample()
	var calm_gain := weather.wind_audio_gain()
	var calm_volume := 0.0
	if has_wind:
		audio._process(1.8)
		calm_volume = wind_voice.player.volume_db
	_check(weather.wind_strength < 0.05 and weather._leaves.multimesh.visible_instance_count <= 1,
		"Calm weather leaves the air nearly clear")
	weather.set_review_state(&"breeze")
	for index in 260:
		weather._process(1.0 / 60.0)
	_check(is_equal_approx(weather.wind_strength, 0.43) and weather.wind_audio_gain() > calm_gain
		and weather._leaves.multimesh.visible_instance_count > 0, "Moderate wind moves occasional leaves")
	weather.set_review_state(&"gust")
	for index in 260:
		weather._process(1.0 / 60.0)
	ambient._sample()
	var gust_gain := weather.wind_audio_gain()
	_check(gust_gain > calm_gain * 2.8, "Calm and gust have distinct wind gains")
	if has_wind:
		_check(wind_voice == audio._loops[&"wind"] and is_equal_approx(wind_voice.target, gust_gain),
			"The same loop responds to the gust without restarting")
		audio._process(0.1)
		var rising_volume: float = wind_voice.player.volume_db
		audio._process(1.8)
		_check(calm_volume < rising_volume and rising_volume < wind_voice.player.volume_db,
			"The audio mixer ramps the existing stream through intermediate volume levels")
	_check(weather._leaves.multimesh.visible_instance_count > 8
		and weather._leaves.multimesh.visible_instance_count <= weather._leaves.MAX_LEAVES,
		"Gust displays a bounded population of leaves")
	for wind: ShaderMaterial in ground._vegetation_wind:
		_check(is_equal_approx(wind.get_shader_parameter("wind_strength"), weather.wind_strength)
			and wind.get_shader_parameter("wind_direction").is_equal_approx(weather.wind_direction),
			"Every vegetation material receives the shared wind state")
	_check(is_equal_approx(smoke.material.get_shader_parameter("weather_time"), weather.elapsed)
		and smoke.material.get_shader_parameter("wind_velocity").is_equal_approx(
			weather.wind_direction * weather.wind_strength), "Smoke uses the weather clock and the shared wind")
	var cloud_start := weather.cloud_offset
	weather._process(0.02)
	_check((weather.cloud_offset - cloud_start).normalized().dot(weather.wind_direction) > 0.999,
		"Cloud shadows move downwind")
	weather.set_review_state(&"overcast")
	for index in 400:
		weather._process(1.0 / 60.0)
	_check(weather.cloud_cover > 0.90 and weather.wind_strength < 0.36
		and is_equal_approx(light.material.get_shader_parameter("cloud_cover"), weather.cloud_cover),
		"Heavy cloud cover can develop without a gust")

	var alert := mission.get_node("VillageAlert")
	var state := Vector4(weather.wind_strength, weather.wind_direction.x, weather.wind_direction.y, weather.cloud_cover)
	var nav = mission.get_node("NavigationRegion2D").navigation_polygon
	var resident: CharacterBody2D = mission.villagers[0]
	var resident_position := resident.global_position
	var collision := resident.collision_layer
	alert.set_debug_level(alert.Level.ALARM)
	ambient._sample()
	_check(state == Vector4(weather.wind_strength, weather.wind_direction.x, weather.wind_direction.y, weather.cloud_cover)
		and (not has_wind or is_equal_approx(wind_voice.target, weather.wind_audio_gain())),
		"Alert changes do not feed back into weather or its audio")
	alert.set_debug_level(alert.Level.NORMAL)
	weather._process(0.02)
	_check(mission.get_node("NavigationRegion2D").navigation_polygon == nav
		and resident.global_position == resident_position and resident.collision_layer == collision
		and weather.find_children("*", "CollisionObject2D", true, false).is_empty(),
		"Weather leaves actors, collisions and navigation alone")

	weather.set_review_state(&"gust")
	for index in 130:
		weather._process(1.0 / 60.0)
	mission.toggle_tactical_pause()
	var clock := weather.elapsed
	var cloud := weather.cloud_offset
	var smoke_time: float = smoke.material.get_shader_parameter("weather_time")
	var leaves := weather._leaves.multimesh
	var leaf_position: Vector2 = weather._leaves._leaves[0].position
	var leaf_count := leaves.visible_instance_count
	var plant_time: float = ground._vegetation_wind[0].get_shader_parameter("motion_time")
	var light_mesh := light.global_transform
	camera.global_position = Vector2(2600, 1300)
	camera._set_zoom_level(camera.max_zoom)
	await create_timer(0.28).timeout
	_check(paused and weather.elapsed == clock and weather.cloud_offset == cloud
		and leaves.visible_instance_count == leaf_count and weather._leaves._leaves[0].position == leaf_position
		and smoke.material.get_shader_parameter("weather_time") == smoke_time
		and ground._vegetation_wind[0].get_shader_parameter("motion_time") == plant_time,
		"Tactical pause freezes wind, cloud motion, smoke and leaves")
	if has_wind:
		_check(wind_voice.player.can_process() and is_equal_approx(wind_voice.target, weather.wind_audio_gain() * 0.62),
			"The paused ambience is smoothly ducked at the frozen wind strength")
	camera._set_zoom_level(camera.min_zoom)
	_check(light.global_transform == light_mesh and light.material.get_shader_parameter("cloud_offset").is_equal_approx(cloud)
		and light.polygon[2].is_equal_approx(camera.map_bounds.end),
		"Panning and both zoom limits preserve the world-space shadow pattern")
	mission.toggle_tactical_pause()
	await create_timer(0.1).timeout
	_check(weather.elapsed > clock and weather.cloud_offset != cloud,
		"Resuming advances the same atmospheric state")
	ambient.shutdown()
	mission.queue_free()
	await process_frame
	var other := TEST_MAP.instantiate()
	root.add_child(other)
	_check(not other.has_node("MissionAtmosphere") and not audio._loops.has(&"wind"),
		"The test map has no Mission 01 weather or wind loop")
	other.queue_free()
	await process_frame
	print("Mission atmosphere: %d / %d checks passed." % [_checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
