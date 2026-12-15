extends Node2D
## Cosmetic weather for Mission 01. This clock advances only during gameplay.

const SUNLIGHT := preload("res://scripts/mission_sunlight.gdshader")
const SMOKE := preload("res://assets/sprites/buildings/guard_post/chimney_smoke.gdshader")
const LEAVES := preload("res://scripts/mission_wind_leaves.gd")
const CLOUD_PERIOD := 3900.0
const REVIEW_ARG := "--mission-atmosphere="

enum Gust { CALM, BUILDUP, PEAK, DECAY }

@export var prevailing_angle := -0.24
@export_range(0.0, 1.0) var sunlight_intensity := 1.0
@export_range(0.0, 1.0) var sunlight_warmth := 0.72
@export_range(0.75, 1.0) var environmental_brightness := 1.0
@export_range(0.0, 1.0) var cloud_influence := 1.0

var wind_strength := 0.10
var wind_direction := Vector2.RIGHT
var prevailing_direction := Vector2.RIGHT
var gust_state := Gust.CALM
var cloud_cover := 0.16
var cloud_offset := Vector2(805.0, 430.0)
var elapsed := 0.0

var _rng := RandomNumberGenerator.new()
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


func _ready() -> void:
	var mission := get_parent()
	if mission.get_meta("baking_exterior_navigation", false):
		set_process(false)
		return
	_ground = mission.get_node("Ground")
	prevailing_direction = Vector2.from_angle(prevailing_angle)
	wind_direction = prevailing_direction
	_until_gust = _rng.randf_range(15.0, 40.0)
	_register_smoke(mission.get_node("NavigationRegion2D/Buildings"))
	_add_sunlight(mission.get_node("Camera2D").map_bounds)
	_leaves = LEAVES.new()
	_leaves.name = &"WindblownLeaves"
	add_child(_leaves)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(REVIEW_ARG):
			set_review_state(StringName(arg.trim_prefix(REVIEW_ARG)))
	_apply_weather()


func set_review_state(state: StringName) -> void:
	match state:
		&"calm": _review = Vector2(0.04, 0.12)
		&"breeze": _review = Vector2(0.43, 0.38)
		&"gust": _review = Vector2(0.98, 0.28)
		&"overcast": _review = Vector2(0.34, 0.96)
		_: _review = Vector2(-1, -1)


func wind_audio_gain() -> float:
	return lerpf(0.30, 1.0, smoothstep(0.03, 0.98, wind_strength))


func _process(delta: float) -> void:
	elapsed += delta
	_advance_gust(delta)
	var progress := clampf(_gust_elapsed / maxf(_gust_duration, 1.0), 0.0, 1.0)
	var envelope := smoothstep(0.0, 0.36, progress) * (1.0 - smoothstep(0.46, 1.0, progress))
	var breeze := 0.05 + 0.18 * pow(0.5 + 0.5 * sin(elapsed * 0.23 - 0.7), 2.0)
	var strength := lerpf(breeze, _gust_amplitude, envelope)
	var cover := 0.12 + 0.77 * pow(0.5 + 0.5 * sin(elapsed * TAU / 104.0 - 1.05), 1.45)
	if _review.x >= 0.0:
		strength = _review.x
		cover = _review.y
	wind_strength = lerpf(wind_strength, strength, 1.0 - exp(-delta / 0.25))
	cloud_cover = lerpf(cloud_cover, cover, 1.0 - exp(-delta / 2.0))
	wind_direction = prevailing_direction.rotated(0.23 * sin(elapsed * 0.17) + envelope * _gust_turn)
	cloud_offset += wind_direction * lerpf(3.0, 42.0, wind_strength) * delta
	cloud_offset = cloud_offset.posmod(CLOUD_PERIOD)
	_apply_weather()
	_leaves.advance(delta, wind_direction, wind_strength)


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


func _add_sunlight(bounds: Rect2) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 10907
	noise.frequency = 0.039
	noise.fractal_octaves = 3
	_light = ShaderMaterial.new()
	_light.shader = SUNLIGHT
	_light.set_shader_parameter("cloud_pattern", ImageTexture.create_from_image(
		noise.get_seamless_image(128, 128)))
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


func _apply_weather() -> void:
	_ground.set_atmosphere_wind(wind_direction, wind_strength)
	for smoke_material in _smoke_materials:
		smoke_material.set_shader_parameter("weather_time", elapsed)
		smoke_material.set_shader_parameter("wind_velocity", wind_direction * wind_strength)
	_light.set_shader_parameter("cloud_offset", cloud_offset)
	_light.set_shader_parameter("cloud_cover", cloud_cover)
