extends RefCounted

## Eye centers in source pixels, in the same row and column order as frames.gd.
## Only the visible face views have coordinates. Plain SW uses the flipped SE sheet.
const SHADER = preload("res://scripts/horde_fury_eyes.gdshader")
const TURN := [
	Vector2(80, 37), Vector2(91, 37), Vector2(96, 34), Vector2.ZERO,
	Vector2.ZERO, Vector2.ZERO, Vector2(64, 34), Vector2(69, 37),
]
const SE := [
	[Vector2(92, 38), Vector2(94, 37), Vector2(94, 34), Vector2(93, 30), Vector2(92, 38), Vector2(91, 40)],
	[Vector2(106, 40), Vector2(103, 39), Vector2(99, 35), Vector2(107, 40), Vector2(98, 42), Vector2(99, 40)],
	[Vector2(120, 50), Vector2(116, 51), Vector2(113, 43), Vector2(125, 53), Vector2(115, 49), Vector2(114, 46)],
	[Vector2(92, 34), Vector2(91, 35), Vector2(93, 35), Vector2(95, 36), Vector2(99, 38), Vector2(92, 34)],
	[Vector2(92, 39), Vector2(91, 37), Vector2(92, 39), Vector2(97, 46), Vector2(97, 54), Vector2(92, 39)],
	[Vector2(92, 36), Vector2(90, 45), Vector2(89, 40), Vector2(90, 46), Vector2(92, 44), Vector2(92, 36)],
	[Vector2(90, 37), Vector2(84, 28), Vector2(74, 25), Vector2(91, 39), Vector2(92, 41), Vector2(90, 39)],
]
const SW := [
	[Vector2(68, 37), Vector2(66, 36), Vector2(65, 36), Vector2(66, 33), Vector2(68, 38), Vector2(67, 38)],
	[Vector2(53, 40), Vector2(55, 39), Vector2(59, 35), Vector2(52, 40), Vector2(62, 42), Vector2(57, 40)],
	[Vector2(39, 50), Vector2(42, 49), Vector2(44, 43), Vector2(35, 51), Vector2(43, 46), Vector2(43, 44)],
	[Vector2(68, 34), Vector2(65, 37), Vector2(66, 35), Vector2(63, 36), Vector2(59, 39), Vector2(67, 34)],
	[Vector2(67, 37), Vector2(66, 37), Vector2(67, 38), Vector2(61, 46), Vector2(60, 53), Vector2(67, 37)],
	[Vector2(67, 36), Vector2(66, 44), Vector2(68, 39), Vector2(66, 45), Vector2(65, 43), Vector2(68, 35)],
	[Vector2(67, 34), Vector2(75, 23), Vector2(84, 21), Vector2(66, 36), Vector2(65, 37), Vector2(65, 37)],
]


static func place(sprite: Sprite2D, material: ShaderMaterial) -> void:
	var art = sprite.ART
	var frame := Vector2i(sprite.region_rect.position / art.CELL)
	var center := Vector2.ZERO
	var spacing := Vector2(3.0, 0.0)
	if sprite.texture == art.TURN[sprite.appearance]:
		center = TURN[frame.x]
		if frame.x in [2, 6]:
			spacing = Vector2.ZERO
	elif frame.y < SE.size():
		var views: Array = art.VIEWS[sprite.appearance]
		if sprite.texture == views[0]:
			center = SE[frame.y][frame.x]
		elif views.size() == 4 and sprite.texture == views[3]:
			center = SW[frame.y][frame.x]
	if center == Vector2.ZERO:
		sprite.material = null
		return
	material.set_shader_parameter("left_eye", center - spacing)
	material.set_shader_parameter("right_eye", center + spacing)
	sprite.material = material
