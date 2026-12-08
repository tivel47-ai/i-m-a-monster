extends Control

const DATA = preload("res://scripts/unit_archive_catalog.gd")
const ORDINARY = preload("res://scripts/ordinary_zombie_visual.gd")
const BRUTE = preload("res://scripts/brute_visual.gd")
const INFECTED = preload("res://scripts/infected_form_visual.gd")
const CEMETERY = preload("res://assets/ui/zombie_race_cemetery_v2.png")
const HEIGHTS := {
	"zombie": ORDINARY.ART.STANDING_HEIGHT * ORDINARY.PIXEL_SCALE,
	DATA.PROGRESSION.BRUTE: BRUTE.WORLD_HEIGHT,
	DATA.PROGRESSION.HOUND: INFECTED.RUNNER_HEIGHT,
	DATA.PROGRESSION.CARRIER: INFECTED.CARRIER_HEIGHT,
}
var _portrait: Texture2D
var _world_height := 0.0
var _ground_x := 0.5
var _shadow: GradientTexture2D


func setup(type_id: String, skin: Dictionary) -> void:
	_world_height = HEIGHTS[type_id]
	_portrait = load(DATA.ART + skin.art + ".webp")
	_ground_x = skin.get("ground_x", 0.5)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	gradient.colors = PackedColorArray([Color(0.10, 0.06, 0.06, 0.74),
		Color(0.12, 0.07, 0.06, 0.43), Color(0.13, 0.08, 0.07, 0.0)])
	_shadow = GradientTexture2D.new()
	_shadow.gradient = gradient
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(1.0, 0.5)
	_shadow.width = 128
	_shadow.height = 64
	resized.connect(queue_redraw)


func _draw() -> void:
	var background_size := CEMETERY.get_size()
	var cover := maxf(size.x / background_size.x, size.y / background_size.y)
	var backdrop_size := background_size * cover
	draw_texture_rect(CEMETERY, Rect2((size - backdrop_size) * 0.5, backdrop_size), false)
	if _portrait == null:
		return
	var bounds := _portrait_rect()
	var shadow_size := bounds.size * Vector2(0.91, 0.095)
	var shadow_pos := Vector2(bounds.get_center().x, _ground_point().y - shadow_size.y * 0.18)
	draw_texture_rect(_shadow, Rect2(shadow_pos - shadow_size * 0.5, shadow_size), false)
	draw_texture_rect(_portrait, bounds, false, Color("ede0d9"))


func _ground_point() -> Vector2:
	return size * Vector2(0.50, 0.86)


func _portrait_rect() -> Rect2:
	var tallest := minf(size.y * 0.72, size.x * 0.87)
	var height := tallest * _world_height / BRUTE.WORLD_HEIGHT
	var portrait_size := _portrait.get_size() * (height / _portrait.get_height())
	return Rect2(_ground_point() - portrait_size * Vector2(_ground_x, 1.0), portrait_size)
