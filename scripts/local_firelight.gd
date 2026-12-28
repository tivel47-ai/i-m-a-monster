extends Sprite2D
## World-sized pool of light. Inherits visibility and cutaway opacity from its source.

var tint := Color("ff9e43")
var radius := 54.0:
	set(value):
		radius = value
		if is_inside_tree():
			global_scale = Vector2(1.0, 0.951) * radius / 64.0
var intensity := 0.18
var flicker := 0.12
var speed := 5.0
var phase := 0.0
var activation := 1.0
var response := 0.8
var core: CanvasItem
var follow: Callable
var _hotspot: Sprite2D
var _strength := 0.0
var _spill: Sprite2D


func _ready() -> void:
	global_scale = Vector2(1.0, 0.951) * radius / 64.0


func _glow(size: Vector2, offset: Vector2) -> Sprite2D:
	var glow := Sprite2D.new()
	glow.texture = texture
	glow.material = material
	add_child(glow)
	glow.global_scale = size / 64.0
	glow.global_position = global_position + offset
	return glow


func accent(size: Vector2, strength: float, floor_offset := 0.0) -> void:
	_hotspot = _glow(size, Vector2.ZERO)
	_strength = strength
	if floor_offset > 0.0:
		_spill = _glow(Vector2(51, 35), Vector2.DOWN * floor_offset)


static func make_falloff() -> GradientTexture2D:
	var falloff := GradientTexture2D.new()
	falloff.width = 128
	falloff.height = 128
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	falloff.gradient = Gradient.new()
	falloff.gradient.offsets = PackedFloat32Array([0.0, 0.09, 0.28, 0.56, 0.82, 1.0])
	falloff.gradient.colors = PackedColorArray([Color.WHITE, Color(Color.WHITE, 0.88),
		Color(Color.WHITE, 0.58), Color(Color.WHITE, 0.22), Color(Color.WHITE, 0.035), Color(Color.WHITE, 0.0)])
	return falloff


static func variation(time: float, rate: float, amount: float, offset: float) -> float:
	var t := time * rate + offset
	return 1.0 + amount * (0.54 * sin(t) + 0.31 * sin(t * 1.73 + 0.8) + 0.15 * sin(t * 0.43))


func illuminate(clock: float, darkness: float, overlap := 1.0) -> void:
	visible = activation > 0.0
	if follow.is_valid() and visible:
		global_position = follow.call()
	var gain := activation * variation(clock, speed, flicker, phase)
	if core != null:
		core.set_instance_shader_parameter(&"fire_gain", gain)
	var ambient := lerpf(1.0 - response, 1.0, darkness)
	self_modulate = Color(tint, intensity * gain * ambient * overlap)
	if _hotspot != null:
		_hotspot.self_modulate = Color(1.0, 0.40, 0.10, _strength * gain * lerpf(0.58, 1.0, darkness))
	if _spill != null:
		_spill.self_modulate = Color(tint, 0.22 * gain * ambient)
