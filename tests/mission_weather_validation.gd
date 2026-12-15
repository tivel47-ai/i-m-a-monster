extends SceneTree

const MISSION := preload("res://scenes/village_simulation_map.tscn")
const MAP_WITHOUT_WEATHER := preload("res://scenes/test_map.tscn")
const ATMOSPHERE := preload("res://scripts/mission_atmosphere.gd")
const WEATHER := preload("res://scripts/mission_weather_profile.gd")
const PROFILE := preload("res://scripts/zombie_progression.gd")
const AUDIO := preload("res://scripts/audio/audio_manager.gd")
const RAIN := &"ambience.weather.rain"
const THUNDER := [&"ambience.weather.thunder_near", &"ambience.weather.thunder_far"]

var _checks := 0
var _failures := 0
var _weather: ATMOSPHERE
var _mission: Node2D
var _audio: AUDIO


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _profile_with(initial: int) -> WEATHER:
	var profile := WEATHER.new()
	profile.initial_weights.resize(WEATHER.IDS.size())
	profile.initial_weights.fill(0.0)
	profile.initial_weights[initial] = 100.0
	return profile


func _start_mission(profile: WEATHER) -> void:
	_mission = MISSION.instantiate() as Node2D
	_mission.configure_progression(PROFILE.new("res://.godot/mission_weather_validation.cfg"))
	_weather = _mission.get_node("MissionAtmosphere") as ATMOSPHERE
	_weather.weather_profile = profile
	root.add_child(_mission)


func _distribution() -> void:
	var profile := WEATHER.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 137243
	var counts := PackedInt32Array()
	counts.resize(WEATHER.IDS.size())
	for index in 18000:
		counts[profile.select_weather(rng)] += 1
	for index in counts.size():
		_check(absf(float(counts[index]) / 18000.0 - profile.initial_weights[index] / 100.0) < 0.012,
			"Initial selections use the configured distribution for %s" % WEATHER.IDS[index])
	var forced := _profile_with(WEATHER.Weather.FOGGY)
	_check(forced.select_weather(rng) == WEATHER.Weather.FOGGY,
		"A mission profile can choose a deterministic initial condition")
	_check(forced.select_weather(rng, WEATHER.Weather.FOGGY) == WEATHER.Weather.FOGGY,
		"A profile with no alternate candidates stays in the current condition")


func _transitions() -> void:
	var profile := _weather.weather_profile
	_check(_weather._next_weather_check >= 300.0 and _weather._next_weather_check <= 600.0,
		"The first opportunity is at 5–10 minutes")
	profile.change_chance = 0.0
	_weather.elapsed = _weather._next_weather_check
	_weather._advance_weather(0.0)
	var wait := _weather._next_weather_check - _weather.elapsed
	_check(_weather._transition_time == 0.0 and wait >= 300.0 and wait <= 600.0,
		"A missed opportunity schedules another interval without changing weather")
	profile.change_chance = 1.0
	profile.initial_weights = _profile_with(WEATHER.Weather.THUNDERSTORM).initial_weights
	_weather.elapsed = _weather._next_weather_check
	_weather._advance_weather(0.0)
	var duration := _weather._transition_time
	_check(_weather._weather_target == WEATHER.Weather.THUNDERSTORM and duration >= 20.0 and duration <= 60.0,
		"The next opportunity uses the configured chance and duration")
	_weather._advance_weather(duration * 0.18)
	_check(_weather._weather_values.x > 0.13 and _weather._weather_values.w > 0.0
		and is_zero_approx(_weather.rain_intensity), "Clouds and wind build before the rain")
	_weather._advance_weather(duration * 0.40)
	_check(_weather.rain_intensity > 0.0 and _weather.rain_intensity < 1.0
		and _weather.current_weather == WEATHER.Weather.CLEAR, "Transition interpolates rain without changing the initial state early")
	_weather._advance_weather(duration * 0.42 + 0.001)
	_check(_weather.current_weather == WEATHER.Weather.THUNDERSTORM and _weather.initial_weather == WEATHER.Weather.CLEAR
		and is_equal_approx(_weather.rain_intensity, 1.0), "Transition settles at its target, separately from initial weather")


func _rain_and_fog() -> void:
	var previous := 0.0
	var ambient := _mission.get_node("MissionAudio")
	var ground := _mission.get_node("Ground")
	var air := _weather._weather_visual._air
	for id in [&"light-rain", &"moderate-rain", &"heavy-rain"]:
		_weather.set_weather_override(id, true)
		ambient._sample()
		_check(_weather.rain_intensity > previous and _weather.wetness > 0.0
			and is_equal_approx(air.material.get_shader_parameter("rain"), _weather.rain_intensity),
			"%s has a distinct initial intensity and starts wet" % id)
		previous = _weather.rain_intensity
	_weather.weather_profile.transition_duration = Vector2(30, 30)
	_weather.set_weather_override(&"moderate-rain")
	_weather._advance_weather(15.0)
	_check(_weather.rain_intensity > 0.61 and _weather.rain_intensity < 0.90,
		"A transition between rain levels stays wet and interpolates its density")
	_weather.set_weather_override(&"heavy-rain", true)
	var river_material: ShaderMaterial = ground.get_node("RiverWater").material
	var puddles := ground.get_node("Puddles")
	_check(puddles.get_child_count() > 0 and puddles.get_child(0).material == ground._puddle_weather
		and int(ground._puddle_weather.get_shader_parameter("surface_kind")) == 2,
		"Existing puddle sprites use the atlas-masked water surface")
	_check(int(river_material.get_shader_parameter("surface_kind")) == 3
		and river_material.get_shader_parameter("edge_map") != null
		and is_equal_approx(river_material.get_shader_parameter("weather_rain"), previous),
		"Animated river uses its original shoreline mask and receives rain")
	_check(is_equal_approx(ground.material.get_shader_parameter("weather_wetness"), _weather.wetness)
		and is_equal_approx(_weather._weather_visual._roof.get_shader_parameter("weather_wetness"), _weather.wetness),
		"Ground and roofs receive the same wetness")

	var first_wetness := _weather.wetness
	for index in 350:
		_weather._advance_weather(0.1)
	_check(_weather.wetness > first_wetness and _weather.wetness <= 1.0, "Sustained rain builds wetness")
	_weather.set_weather_override(&"clear")
	for index in 310:
		_weather._advance_weather(0.1)
	var wet_after_rain := _weather.wetness
	_check(_weather.rain_intensity < 0.001 and wet_after_rain > 0.30 and _weather.fog_intensity > 0.0,
		"Rain leaves drying surfaces and a little lingering mist")
	for index in 600:
		_weather._advance_weather(0.1)
	_check(_weather.wetness < wet_after_rain and _weather.wetness >= 0.0, "Dry surfaces recover gradually")
	_weather.set_weather_override(&"foggy", true)
	_weather._advance_weather(0.0)
	var calm_fog := _weather.fog_intensity
	_weather.wind_strength = 0.93
	_weather._advance_weather(0.0)
	_check(calm_fog > 0.82 and _weather.fog_intensity < calm_fog * 0.52,
		"Fog starts visibly present and dissipates under strong wind")

	var visual := _weather._weather_visual
	var building: InteractiveBuilding = _mission.buildings[0]
	var layout := building.layout
	var point := Vector2.ZERO
	for vertex in layout.outline:
		point += vertex
	point = layout.to_global(point / layout.outline.size())
	var texel := Vector2i((point - visual._bounds.position) / visual.SHELTER_TEXEL)
	var open := Vector2i((Vector2(314, 1525) - visual._bounds.position) / visual.SHELTER_TEXEL)
	_check(visual._shelter.get_pixelv(texel).r > 0.9 and visual._shelter.get_pixelv(open).r < 0.1,
		"Building shelter comes from actual footprints and leaves the field open")
	_check(visual._mist.multimesh.instance_count >= _mission.get_node("Ground").forest_centers().size() + 4
		and air.z_index < _mission.command_overlay.z_index, "Local mist uses bounded patches and rain is below the interface")


func _thunder_count() -> int:
	var played: Dictionary = _audio.diagnostics().started
	return int(played.get(THUNDER[0], 0)) + int(played.get(THUNDER[1], 0))


func _rain_wind_motion() -> void:
	var visual := _weather._weather_visual
	var air := visual._air.material as ShaderMaterial
	var wind := Vector2(0.6, 0.8)
	var step := 1.0 / 60.0
	visual.render(0.0, 240.0, 0.9, 0.0, 0.0, wind, 0.65)
	var start: Vector2 = air.get_shader_parameter("rain_offset")
	var dense_start: Vector2 = air.get_shader_parameter("dense_rain_offset")
	visual.render(step, 240.0 + step, 0.9, 0.0, 0.0, wind, 0.65)
	var forward: Vector2 = air.get_shader_parameter("rain_offset")
	var dense_forward: Vector2 = air.get_shader_parameter("dense_rain_offset")
	visual.render(0.0, 240.0 + step, 0.9, 0.0, 0.0, -wind, 0.98)
	_check(forward == air.get_shader_parameter("rain_offset")
		and dense_forward == air.get_shader_parameter("dense_rain_offset")
		and float(air.get_shader_parameter("rain_lean")) < 0.0,
		"Changing wind can tilt rain immediately without changing the accumulated travel")
	visual.render(step, 240.0 + step * 2.0, 0.9, 0.0, 0.0, -wind, 0.98)
	var back: Vector2 = air.get_shader_parameter("rain_offset")
	var dense_back: Vector2 = air.get_shader_parameter("dense_rain_offset")
	_check(forward.x > start.x and back.x < forward.x and dense_forward.x > dense_start.x and dense_back.x < dense_forward.x
		and back.y > forward.y and back.y - forward.y < forward.y - start.y
		and dense_back.y > dense_forward.y and dense_back.y - dense_forward.y < dense_forward.y - dense_start.y,
		"Reversing and strengthening the wind changes drift and slows both layers without reversing their fall")


func _render_rain_wind_probe() -> void:
	var visual := _weather._weather_visual
	var air := visual._air.material as ShaderMaterial
	var shelter: Texture2D = air.get_shader_parameter("shelter_map")
	var clear_shelter := Image.create_empty(1, 1, false, Image.FORMAT_L8)
	air.set_shader_parameter("shelter_map", ImageTexture.create_from_image(clear_shelter))
	_weather.set_process(false)
	var view := SubViewport.new()
	view.size = Vector2i(320, 256)
	view.transparent_bg = true
	view.disable_3d = true
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	view.add_child(visual._air.duplicate())
	view.canvas_transform.origin = Vector2(-154.0, -1397.0)

	var shift := 8
	var step := float(shift) / 238.0
	visual.render(0.0, 240.0, 0.30, 0.0, 0.0, Vector2.DOWN, 0.85)
	await RenderingServer.frame_post_draw
	var before := view.get_texture().get_image()
	before.convert(Image.FORMAT_RGBA8)
	visual.render(step, 240.0 + step, 0.30, 0.0, 0.0, Vector2.UP, 0.85)
	await RenderingServer.frame_post_draw
	var after := view.get_texture().get_image()
	after.convert(Image.FORMAT_RGBA8)
	var before_pixels := before.get_data()
	var after_pixels := after.get_data()
	var row := view.size.x * 4
	var down_error := 0
	var up_error := 0
	var visible := 0
	for index in range(row * shift + 3, after_pixels.size() - row * shift, 4):
		var alpha := int(after_pixels[index])
		visible += alpha
		down_error += absi(alpha - int(before_pixels[index - row * shift]))
		up_error += absi(alpha - int(before_pixels[index + row * shift]))
	print("Rain wind probe: down error %d, up error %d, opacity %d" % [down_error, up_error, visible])
	_check(visible > 1000 and down_error < visible * 0.02 and up_error > visible * 0.5,
		"Rendered drops travel down by eight pixels when an opposing wind begins mid-mission")
	view.queue_free()
	air.set_shader_parameter("shelter_map", shelter)
	_weather.set_process(true)


func _render_water_probe(original: Node2D, center: Vector2, label: String) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(320, 256)
	view.transparent_bg = true
	view.disable_3d = true
	view.world_2d = World2D.new()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var surface := original.duplicate() as Node2D
	surface.transform = original.global_transform
	surface.material = original.material.duplicate()
	view.add_child(surface)
	view.canvas_transform = Transform2D(0.0, Vector2(2.0, 2.0), 0.0, Vector2(view.size) * 0.5 - center * 2.0)
	surface.material.set_shader_parameter("weather_rain", 0.0)
	surface.material.set_shader_parameter("weather_wetness", 0.0)
	await RenderingServer.frame_post_draw
	var dry := view.get_texture().get_image()
	dry.convert(Image.FORMAT_RGBA8)
	var dry_pixels := dry.get_data()
	surface.material.set_shader_parameter("weather_rain", 0.94)
	var changed := 0
	var boundary_changes := 0
	for phase in [4.1, 4.7, 5.2]:
		surface.material.set_shader_parameter("weather_time", phase)
		await RenderingServer.frame_post_draw
		var falling := view.get_texture().get_image()
		falling.convert(Image.FORMAT_RGBA8)
		var rain_pixels := falling.get_data()
		for index in range(0, rain_pixels.size(), 4):
			var alpha := dry_pixels[index + 3]
			if abs(int(alpha) - int(rain_pixels[index + 3])) > 1:
				boundary_changes += 1
			if alpha >= 165 and abs(rain_pixels[index + 2] - dry_pixels[index + 2]) >= 3:
				changed += 1
	print("%s probe: %d ripple pixels, %d changed shoreline pixels" % [label, changed, boundary_changes])
	_check(changed > 24 and boundary_changes == 0,
		"%s renders real ripple pixels while retaining the visible water boundary" % label)
	view.queue_free()


func _storm_pause_and_camera() -> void:
	var ambient := _mission.get_node("MissionAudio")
	var camera := _mission.get_node("Camera2D")
	_weather.set_weather_override(&"light-rain", true)
	ambient._sample()
	var rain_started := int(_audio.diagnostics().started.get(RAIN, 0))
	var light_target: float = _audio._loops[RAIN].target
	_audio._process(2.2)
	var light_volume: float = _audio._loops[RAIN].player.volume_db
	_weather.set_weather_override(&"thunderstorm", true)
	ambient._sample()
	_check(_audio._loops[RAIN].target > light_target and _audio.diagnostics().started.get(RAIN, 0) == rain_started,
		"The same global loop tracks rainfall continuously")
	_audio._process(0.14)
	var increasing: float = _audio._loops[RAIN].player.volume_db
	_audio._process(2.2)
	_check(light_volume < increasing and increasing < _audio._loops[RAIN].player.volume_db,
		"The mixer reaches the storm through intermediate gains")
	camera.global_position = Vector2(2750.0, 1150.0)
	camera._set_zoom_level(2.0)
	ambient._sample()
	_check(_audio.has_loop(&"ambience.weather.water"), "Camera near the river fades in the spatial water-rain loop")
	_check(is_equal_approx(_weather.wind_strength, 0.53) and _weather.cloud_cover >= 0.96,
		"Storm starts windy and overcast")
	var delayed := []
	_weather.thunder_due.connect(func(distance: float): delayed.append(distance))
	_weather._lightning_due = _weather.elapsed + 0.01
	_weather._process(0.09)
	_weather._process(0.06)
	var thunder_delay := _weather._thunder_at - _weather._lightning_started
	_check(_weather.lightning > 0.15 and thunder_delay >= 0.85 and thunder_delay <= 5.2
		and _weather._lightning_due - _weather.elapsed >= 15.0, "A world flash schedules delayed thunder and a long quiet interval")
	var flash := _weather.lightning
	var clock := _weather.elapsed
	var air := _weather._weather_visual._air.material as ShaderMaterial
	var rain_offset: Vector2 = air.get_shader_parameter("rain_offset")
	var dense_rain_offset: Vector2 = air.get_shader_parameter("dense_rain_offset")
	var fog_offset: Vector2 = _weather._weather_visual._mist_offset
	var baseline := _thunder_count()
	_weather._thunder_at = clock + 0.03
	_mission.toggle_tactical_pause()
	camera.global_position = Vector2(1300.0, 860.0)
	camera._set_zoom_level(camera.min_zoom)
	await create_timer(0.25).timeout
	_check(paused and _weather.elapsed == clock and _weather.lightning == flash and delayed.is_empty()
		and _weather._weather_visual._mist_offset == fog_offset
		and rain_offset == air.get_shader_parameter("rain_offset")
		and dense_rain_offset == air.get_shader_parameter("dense_rain_offset"),
		"Zooming and panning while paused freeze precipitation, fog, lightning and pending thunder")
	_check(_thunder_count() == baseline, "Paused weather emits no thunder")
	_mission.toggle_tactical_pause()
	await create_timer(0.16).timeout
	_check(delayed.size() == 1 and _thunder_count() == baseline + 1,
		"The pending thunder is dispatched to the mixer once after resume")


func _run() -> void:
	_distribution()
	_audio = AUDIO.service() as AUDIO
	_start_mission(_profile_with(WEATHER.Weather.CLEAR))
	_check(_weather.initial_weather == WEATHER.Weather.CLEAR and _weather.rain_intensity == 0.0
		and not _audio.has_loop(RAIN), "A clear mission has no audible or visible rainfall on entry")
	_check(_audio.has_recordings(RAIN) and THUNDER.all(func(event: StringName): return _audio.has_recordings(event)),
		"Weather synthesis imports the rain and both thunder families")
	if not _audio.has_recordings(RAIN):
		quit(1)
		return
	_transitions()
	_rain_and_fog()
	_rain_wind_motion()
	await _storm_pause_and_camera()
	if DisplayServer.get_name() != "headless":
		await _render_rain_wind_probe()
		var ground := _mission.get_node("Ground")
		var river: PackedVector2Array = ground.audio_river_geometry()
		var banks := _weather._weather_visual._river_crossing(river, 1310.0)
		await _render_water_probe(ground.get_node("RiverWater"), Vector2((banks.x + banks.y) * 0.5, 1310.0), "River")
		var puddle: Sprite2D = ground.get_node("Puddles").get_child(0)
		await _render_water_probe(puddle, puddle.global_position, "Puddle")
	var navigation = _mission.get_node("NavigationRegion2D").navigation_polygon
	var alert := _mission.get_node("VillageAlert")
	var resident: CharacterBody2D = _mission.villagers[0]
	var before := resident.global_position
	var intensity := _weather.rain_intensity
	alert.set_debug_level(alert.Level.ALARM)
	_mission.get_node("MissionAudio")._sample()
	_check(is_equal_approx(_weather.rain_intensity, intensity)
		and _mission.get_node("NavigationRegion2D").navigation_polygon == navigation
		and resident.global_position == before
		and _weather.find_children("*", "CollisionObject2D", true, false).is_empty(),
		"Weather and alert are independent and weather adds no movement or collision state")
	_mission.free()
	_start_mission(_profile_with(WEATHER.Weather.HEAVY_RAIN))
	_check(_weather.initial_weather == WEATHER.Weather.HEAVY_RAIN and _weather.elapsed < 0.1
		and _weather.rain_intensity > 0.85 and _weather.wetness > 0.69 and _audio.has_loop(RAIN)
		and _thunder_count() == 0, "Restart applies a fresh starting condition, wetness and audio before the first tick")
	_mission.free()
	var other := MAP_WITHOUT_WEATHER.instantiate()
	root.add_child(other)
	_check(not other.has_node("MissionAtmosphere") and not _audio.has_loop(RAIN),
		"Weather is exclusive to Mission 01")
	other.queue_free()
	await process_frame
	print("Mission weather: %d / %d checks passed." % [_checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
