extends Node2D
## Cosmetic weather for Mission 01. This clock advances only during gameplay.

const SUNLIGHT := preload("res://scripts/mission_sunlight.gdshader")
const SMOKE := preload("res://assets/sprites/buildings/guard_post/chimney_smoke.gdshader")
const LEAVES := preload("res://scripts/mission_wind_leaves.gd")
const WEATHER := preload("res://scripts/mission_weather_profile.gd")
const WEATHER_VISUAL := preload("res://scripts/mission_weather_visual.gd")
const LIGHTING := preload("res://scripts/mission_lighting.gd")
const WILDLIFE := preload("res://scripts/mission_wildlife.gd")
const WILDLIFE_PROFILE := preload("res://scripts/mission_wildlife_profile.gd")
const CLOUD_PERIOD := 3900.0
const REVIEW_ARG := "--mission-atmosphere="
const WEATHER_ARG := "--mission-weather="

signal thunder_due(distance_fraction: float)

enum Gust { CALM, BUILDUP, PEAK, DECAY }

@export var prevailing_angle := -0.24
@export_range(0.0, 1.0) var sunlight_intensity := 1.0
@export_range(0.0, 1.0) var sunlight_warmth := 0.72
@export_range(0.75, 1.0) var environmental_brightness := 1.0
@export_range(0.0, 1.0) var cloud_influence := 1.0
@export var weather_profile: WEATHER
@export var wildlife_profile: WILDLIFE_PROFILE

var wind_strength := 0.10
var wind_direction := Vector2.RIGHT
var prevailing_direction := Vector2.RIGHT
var gust_state := Gust.CALM
var cloud_cover := 0.16
var cloud_offset := Vector2(805.0, 430.0)
var elapsed := 0.0
var initial_weather := WEATHER.Weather.CLEAR
var current_weather := WEATHER.Weather.CLEAR
var rain_intensity := 0.0
var fog_intensity := 0.0
var wetness := 0.0
var lightning := 0.0

var _rng := RandomNumberGenerator.new()
var _weather_rng := RandomNumberGenerator.new()
var _weather_values := Vector4.ZERO
var _weather_from := Vector4.ZERO
var _weather_target := WEATHER.Weather.CLEAR
var _weather_override := false
var _next_weather_check := INF
var _transition_time := 0.0
var _transition_elapsed := 0.0
var _storminess := 0.0
var _storm_from := 0.0
var _lightning_due := INF
var _lightning_started := -INF
var _lightning_duration := 0.0
var _lightning_strength := 0.0
var _second_flash := INF
var _thunder_at := INF
var _thunder_distance := 0.0
var _until_gust := 0.0
var _gust_elapsed := 0.0
var _gust_duration := 0.0
var _gust_amplitude := 0.0
var _gust_turn := 0.0
var _review := Vector2(-1, -1)
var _ground: Polygon2D
var _smoke_materials: Array[ShaderMaterial] = []
var _light: ShaderMaterial
var _leaves: LEAVES
var _weather_visual: WEATHER_VISUAL
var lighting: LIGHTING
var wildlife: WILDLIFE


func _ready() -> void:
	var mission := get_parent()
	if mission.get_meta("baking_exterior_navigation", false):
		set_process(false)
		return
	_ground = mission.get_node("Ground")
	if weather_profile == null:
		weather_profile = WEATHER.new()
	initial_weather = weather_profile.select_weather(_weather_rng)
	_establish_weather(initial_weather)
	_schedule_weather_check()
	prevailing_direction = Vector2.from_angle(prevailing_angle)
	wind_direction = prevailing_direction
	_until_gust = _rng.randf_range(15.0, 40.0)
	_register_smoke(mission.get_node("NavigationRegion2D/Buildings"))
	var bounds: Rect2 = mission.get_node("Camera2D").map_bounds
	var noise := _cloud_texture()
	_add_sunlight(bounds, noise)
	_leaves = LEAVES.new()
	_leaves.name = &"WindblownLeaves"
	add_child(_leaves)
	_weather_visual = WEATHER_VISUAL.new()
	_weather_visual.name = &"WeatherVisual"
	add_child(_weather_visual)
	_weather_visual.install(mission, bounds, noise, _ground.audio_river_geometry(), _ground.forest_centers())
	mission.ready.connect(_install_life.bind(mission), CONNECT_ONE_SHOT)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(REVIEW_ARG):
			set_review_state(StringName(arg.trim_prefix(REVIEW_ARG)))
		elif arg.begins_with(WEATHER_ARG):
			set_weather_override(StringName(arg.trim_prefix(WEATHER_ARG)), true)
	_apply_weather()


func _install_life(mission: Node2D) -> void:
	lighting = LIGHTING.new()
	add_child(lighting)
	lighting.install(mission)
	lighting.advance(elapsed, darkness())
	wildlife = WILDLIFE.new()
	wildlife.name = &"Wildlife"
	add_child(wildlife)
	if wildlife_profile == null:
		wildlife_profile = WILDLIFE_PROFILE.new()
	wildlife.install(mission, wildlife_profile)


func darkness() -> float:
	var shade := cloud_cover * cloud_influence * sunlight_intensity * 0.79
	shade += fog_intensity * 0.39 + rain_intensity * 0.24 + (1.0 - environmental_brightness) * 2.0
	return clampf(shade, 0.0, 1.0) * (1.0 - lightning)


func set_review_state(state: StringName) -> void:
	match state:
		&"calm": _review = Vector2(0.04, 0.12)
		&"breeze": _review = Vector2(0.43, 0.38)
		&"gust": _review = Vector2(0.98, 0.28)
		&"overcast": _review = Vector2(0.34, 0.96)
		_: _review = Vector2(-1, -1)


func wind_audio_gain() -> float:
	return lerpf(0.30, 1.0, smoothstep(0.03, 0.98, wind_strength))


func set_weather_override(id: StringName, instant := false) -> bool:
	if id == &"auto":
		_weather_override = false
		_schedule_weather_check()
		return true
	var index := WEATHER.IDS.find(id)
	if index < 0:
		return false
	_weather_override = true
	if instant:
		_establish_weather(index)
		_apply_weather()
	else:
		_begin_weather_transition(index, WEATHER.sample_time(_weather_rng, weather_profile.transition_duration))
	return true


func _establish_weather(index: int) -> void:
	current_weather = index
	_weather_target = index
	_transition_time = 0.0
	_weather_values = WEATHER.CONDITIONS[index]
	_storminess = float(index == WEATHER.Weather.THUNDERSTORM)
	_lightning_due = elapsed + _weather_rng.randf_range(4.0, 12.0) if _storminess > 0.0 else INF
	_lightning_started = -INF
	_thunder_at = INF
	lightning = 0.0
	rain_intensity = _weather_values.y
	fog_intensity = _weather_values.z
	cloud_cover = _weather_values.x
	wind_strength = maxf(0.10, _weather_values.w)
	wetness = rain_intensity * 0.78


func _schedule_weather_check() -> void:
	_next_weather_check = elapsed + WEATHER.sample_time(_weather_rng, weather_profile.change_interval)


func _begin_weather_transition(index: int, duration: float) -> void:
	_weather_target = index
	_weather_from = _weather_values
	_storm_from = _storminess
	_transition_time = duration
	_transition_elapsed = 0.0


func _advance_weather(delta: float) -> void:
	if _transition_time > 0.0:
		_transition_elapsed += delta
		var phase := clampf(_transition_elapsed / _transition_time, 0.0, 1.0)
		var target: Vector4 = WEATHER.CONDITIONS[_weather_target]
		# Incoming clouds and wind lead the rain. During clearing the rain recedes first.
		var sky := smoothstep(0.0, 0.82, phase) if target.x > _weather_from.x else smoothstep(0.16, 1.0, phase)
		var rain := smoothstep(0.18, 1.0, phase) if target.y > _weather_from.y else smoothstep(0.0, 0.83, phase)
		var blend := smoothstep(0.0, 1.0, phase)
		_weather_values = Vector4(lerpf(_weather_from.x, target.x, sky), lerpf(_weather_from.y, target.y, rain),
			lerpf(_weather_from.z, target.z, blend), lerpf(_weather_from.w, target.w, sky))
		_storminess = lerpf(_storm_from, float(_weather_target == WEATHER.Weather.THUNDERSTORM), blend)
		if phase >= 1.0:
			current_weather = _weather_target
			_transition_time = 0.0
			_schedule_weather_check()
	elif not _weather_override and elapsed >= _next_weather_check:
		_schedule_weather_check()
		if _weather_rng.randf() < weather_profile.change_chance:
			var next := weather_profile.select_weather(_weather_rng, current_weather)
			if next != current_weather:
				_begin_weather_transition(next, WEATHER.sample_time(_weather_rng, weather_profile.transition_duration))

	rain_intensity = _weather_values.y
	var drying := (0.0016 + wind_strength * 0.0032) * (1.0 - rain_intensity)
	wetness = clampf(wetness + delta * (rain_intensity * (1.0 - wetness) * 0.027 - drying), 0.0, 1.0)
	var lingering_mist := smoothstep(0.35, 0.86, wetness) * (1.0 - rain_intensity) * 0.28
	var shelter := 1.0 - smoothstep(0.22, 0.95, wind_strength)
	fog_intensity = maxf(_weather_values.z, lingering_mist) * lerpf(0.34, 1.0, shelter)
	_advance_lightning()


func _advance_lightning() -> void:
	if _storminess < 0.65:
		_lightning_due = INF
	elif not is_finite(_lightning_due):
		_lightning_due = elapsed + _weather_rng.randf_range(4.0, 12.0)
	elif elapsed >= _lightning_due:
		_thunder_distance = _weather_rng.randf()
		_lightning_started = elapsed
		_lightning_strength = lerpf(0.96, 0.58, _thunder_distance) * _weather_rng.randf_range(0.84, 1.0)
		_lightning_duration = _weather_rng.randf_range(0.21, 0.36)
		_second_flash = _weather_rng.randf_range(0.42, 0.57) if _weather_rng.randf() < 0.25 else INF
		_thunder_at = elapsed + lerpf(0.85, 5.2, _thunder_distance)
		_lightning_due = elapsed + _weather_rng.randf_range(16.0, 38.0)
	var age := elapsed - _lightning_started
	var second := 0.53 * _flash(age - _second_flash, _lightning_duration * 0.78) if is_finite(_second_flash) else 0.0
	lightning = _lightning_strength * maxf(_flash(age, _lightning_duration), second)
	if elapsed >= _thunder_at:
		_thunder_at = INF
		thunder_due.emit(_thunder_distance)


func _flash(age: float, duration: float) -> float:
	return smoothstep(0.0, 0.045, age) * (1.0 - smoothstep(0.055, duration, age))


func _process(delta: float) -> void:
	elapsed += delta
	_advance_gust(delta)
	_advance_weather(delta)
	var progress := clampf(_gust_elapsed / maxf(_gust_duration, 1.0), 0.0, 1.0)
	var envelope := smoothstep(0.0, 0.36, progress) * (1.0 - smoothstep(0.46, 1.0, progress))
	var breeze := 0.05 + 0.18 * pow(0.5 + 0.5 * sin(elapsed * 0.23 - 0.7), 2.0)
	var strength := lerpf(maxf(breeze, _weather_values.w + breeze * 0.45), _gust_amplitude, envelope)
	var cover := clampf(_weather_values.x + 0.12 * sin(elapsed * TAU / 104.0), 0.02, 1.0)
	if _review.x >= 0.0:
		strength = _review.x
		cover = _review.y
	wind_strength = lerpf(wind_strength, strength, 1.0 - exp(-delta / 0.25))
	cloud_cover = lerpf(cloud_cover, cover, 1.0 - exp(-delta / 2.0))
	wind_direction = prevailing_direction.rotated(0.23 * sin(elapsed * 0.17) + envelope * _gust_turn)
	cloud_offset += wind_direction * lerpf(3.0, 42.0, wind_strength) * delta
	cloud_offset = cloud_offset.posmod(CLOUD_PERIOD)
	_apply_weather(delta)
	_leaves.advance(delta, wind_direction, wind_strength)
	if wildlife != null:
		wildlife.advance(delta, rain_intensity, wetness, darkness())


func _advance_gust(delta: float) -> void:
	if gust_state == Gust.CALM:
		_until_gust -= delta
		if _until_gust > 0.0:
			return
		_gust_elapsed = -_until_gust
		_gust_duration = _rng.randf_range(5.0, 12.0)
		_gust_amplitude = _rng.randf_range(0.76, 1.0)
		_gust_turn = _rng.randf_range(-0.49, 0.49)
	else:
		_gust_elapsed += delta
	var progress := _gust_elapsed / _gust_duration
	if progress < 0.36:
		gust_state = Gust.BUILDUP
	elif progress < 0.46:
		gust_state = Gust.PEAK
	elif progress < 1.0:
		gust_state = Gust.DECAY
	else:
		gust_state = Gust.CALM
		_until_gust = _rng.randf_range(15.0, 40.0) - (_gust_elapsed - _gust_duration)
		_gust_elapsed = 0.0


func _register_smoke(buildings: Node) -> void:
	var materials := {}
	for smoke: Polygon2D in buildings.find_children("ChimneySmoke", "Polygon2D", true, false):
		var source := smoke.material as ShaderMaterial
		if source == null or source.shader != SMOKE:
			continue
		if not materials.has(source):
			var material := source.duplicate() as ShaderMaterial
			materials[source] = material
			_smoke_materials.append(material)
		smoke.material = materials[source]
		# The shader shears this strip downwind while retaining the flue origin.
		smoke.polygon = PackedVector2Array([
			Vector2(-76.0, -300.0), Vector2(76.0, -300.0),
			Vector2(76.0, 7.0), Vector2(-76.0, 7.0)])


func _cloud_texture() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 10907
	noise.frequency = 0.039
	noise.fractal_octaves = 3
	return ImageTexture.create_from_image(noise.get_seamless_image(128, 128))


func _add_sunlight(bounds: Rect2, noise: Texture2D) -> void:
	_light = ShaderMaterial.new()
	_light.shader = SUNLIGHT
	_light.set_shader_parameter("cloud_pattern", noise)
	_light.set_shader_parameter("cloud_period", CLOUD_PERIOD)
	_light.set_shader_parameter("sunlight_intensity", sunlight_intensity)
	_light.set_shader_parameter("sunlight_warmth", sunlight_warmth)
	_light.set_shader_parameter("environmental_brightness", environmental_brightness)
	_light.set_shader_parameter("cloud_influence", cloud_influence)
	var surface := Polygon2D.new()
	surface.name = &"Sunlight"
	# Blend the scenery before the existing process bars (6), fog (8) and HUD.
	surface.z_index = 5
	surface.z_as_relative = false
	surface.polygon = PackedVector2Array([
		bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end,
		Vector2(bounds.position.x, bounds.end.y)])
	surface.material = _light
	add_child(surface)


func _apply_weather(delta := 0.0) -> void:
	_ground.set_atmosphere_wind(wind_direction, wind_strength)
	_ground.set_surface_weather(elapsed, rain_intensity, wetness)
	_weather_visual.render(delta, elapsed, rain_intensity, wetness, fog_intensity, wind_direction, wind_strength)
	for smoke_material in _smoke_materials:
		smoke_material.set_shader_parameter("weather_time", elapsed)
		smoke_material.set_shader_parameter("wind_velocity", wind_direction * wind_strength)
	_light.set_shader_parameter("cloud_offset", cloud_offset)
	_light.set_shader_parameter("cloud_cover", cloud_cover)
	_light.set_shader_parameter("lightning", lightning)
	if lighting != null:
		lighting.advance(elapsed, darkness())
