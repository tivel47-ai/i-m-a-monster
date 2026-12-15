extends Node2D
## Weapon-only layer in the coordinate system and canvas depth of the civilian body.

const GRIPS = preload("res://scripts/civilian_weapon_grips.gd")
const PEASANT_SKINS = preload("res://scripts/peasant_skins.gd")
const ARTISAN_ATLAS = preload("res://assets/sprites/characters/artisan/frames.png")
const FLAME = preload("res://assets/sprites/characters/civilian_equipment/torch_flame.png")
const GLOW = preload("res://assets/sprites/characters/civilian_equipment/torch_glow.png")
const STONE = preload("res://assets/sprites/characters/civilian_equipment/sling_stone.png")
const ARROW = preload("res://assets/sprites/characters/civilian_equipment/hunting_arrow.png")
const ORIGIN := Vector2(80, 116)
const CELL := Vector2(160, 128)

# Texture, pivot within that texture, and the eight angle keys for each strike, in degrees.
# The shared body atlas supplies the shoulders, stance and reaction to the impact.
const ART := {
	&"pitchfork": [preload("res://assets/sprites/characters/civilian_equipment/pitchfork.png"),
		Vector2(20, 82), [[24, 41, 69, 92, 103, 93, 61, 24],
			[26, 61, 86, 82, 89, 65, 51, 26], [24, 31, 46, 78, 83, 101, 55, 24]]],
	&"axe": [preload("res://assets/sprites/characters/civilian_equipment/axe.png"),
		Vector2(15, 56), [[22, 3, -39, -67, 116, 113, 54, 22],
			[22, -23, -55, -92, 128, 108, 62, 22], [22, 49, 72, -40, 98, 87, 37, 22]]],
	&"torch": [preload("res://assets/sprites/characters/civilian_equipment/torch.png"),
		Vector2(12, 54), [[18, 9, -28, -48, 91, 112, 53, 18],
			[18, -8, -42, -62, 120, 108, 47, 18], [18, 46, 64, -26, 83, 79, 43, 18]]],
	&"hammer": [preload("res://assets/sprites/characters/civilian_equipment/hammer.png"),
		Vector2(24, 46), [[23, -8, -41, -73, 127, 114, 71, 23],
			[23, 8, -64, -83, 139, 108, 51, 23], [23, 15, 62, 49, 97, 99, 51, 23]]],
	&"club": [preload("res://assets/sprites/characters/civilian_equipment/club.png"),
		Vector2(11, 53), [[32, 58, 78, -18, 101, 115, 68, 32],
			[32, 25, -19, -49, 116, 103, 44, 32], [32, 12, -28, -62, 128, 110, 49, 32]]],
	&"sling": [preload("res://assets/sprites/characters/civilian_equipment/sling.png"),
		Vector2(5, 3), []],
	&"hunting_bow": [preload("res://assets/sprites/characters/civilian_equipment/hunting_bow.png"),
		Vector2(28, 42), []],
}
const BOW_TOP := Vector2(-22, -40)
const BOW_BOTTOM := Vector2(-21, 38)
const BOW_REST := Vector2(0, -4)
const BOW_ARROW_SCALE := 0.85
const BOW_ARROW_SIZE := Vector2(61.5, 9.2) * BOW_ARROW_SCALE
const BOW_SHOT_TILT := [-14.0, -13.0, -7.0, 9.0, -13.0, -9.0, 7.0, 13.0]
const BOW_CARRY_TILT := [42.0, 39.0, 40.0, 41.0, 42.0, -40.0, -42.0, -42.0,
	-43.0, -42.0, -42.0, -41.0, -40.0, 42.0, 42.0, 42.0]
# Keep tall tools out of the carrier's face. These angles follow the
# visible turntable or gait direction, independent of the wrist swing.
const STAFF_CARRY_TILT := [-15.0, -16.0, -13.0, -14.0, 15.0, 16.0, 16.0, 15.0,
	15.0, 13.0, 10.0, 12.0, 13.0, -16.0, -16.0, -15.0]
const HELD_SCALE := {
	&"pitchfork": Vector2(0.71, 0.80), &"axe": Vector2(0.66, 0.76),
	&"torch": Vector2(0.76, 0.80), &"hammer": Vector2(0.59, 0.72),
	&"club": Vector2(0.72, 0.77), &"sling": Vector2(0.83, 0.83),
	&"hunting_bow": Vector2(0.74, 0.75),
}
const TOOL_TONE := Color("c7bfb1")
const FLAME_TONE := Color("e0cbb0")
const SLING_ANGLES := [-82, -158, 104, 18, 105, 130, 165, 174]
const SLING_LENGTHS := [24, 35, 44, 49, 53, 45, 34, 22]
const STRAP_SHADOW := Color("302219")
const STRAP := Color("987958")

enum Pose { CARRY, MELEE, SHOT, BARE_HANDS }

var weapon: StringName
var torch_tip := Vector2.ZERO
var release_point := Vector2.ZERO
var _body: Sprite2D
var _artisan := false
var _grips: Array
var _bow_grips: Array
var _art: Array
var _held_scale := Vector2.ONE
var _tool_scale := Vector2.ONE
var _strike_projection := 1.0
var _pose_key := Vector4i(-1, -1, -1, -1)
var _frame_time := 0.0
var _flame_frame := 0
var _grip := Vector2.ZERO
var _other_hand := Vector2.ZERO
var _source_grip := Vector2.ZERO
var _source_support := Vector2.ZERO
var _texture_origin := Vector2.ZERO
var _angle := 0.0
var _frame := 0
var _pose := Pose.CARRY
var _mirrored := false
var _view_sign := 1.0
var _sling_pouch := Vector2.ZERO
var _support_grip := false
var _bow_nock := Vector2.ZERO
var _bow_arrow_origin := Vector2.ZERO
var _bow_aim := Vector2.RIGHT
var _bow_projection := 1.0
var _bow_arrow_rect := Rect2()
var peasant_skin: int = PEASANT_SKINS.Variant.BROWN


func _ready() -> void:
	_body = get_parent() as Sprite2D
	_artisan = _body.texture == ARTISAN_ATLAS
	_grips = GRIPS.ARTISAN if _artisan else GRIPS.PEASANT
	_bow_grips = GRIPS.ARTISAN_BOW if _artisan else GRIPS.PEASANT_BOW
	var outfit_grips := PEASANT_SKINS.grips(peasant_skin)
	if outfit_grips != null:
		_grips = outfit_grips.BODY
		_bow_grips = outfit_grips.BOW
	hide()


func equip(id: StringName) -> void:
	weapon = id
	_art = ART.get(id, [])
	_held_scale = HELD_SCALE.get(id, Vector2.ONE)
	_pose_key = Vector4i(-1, -1, -1, -1)
	if _art.is_empty():
		hide()


func tick(delta: float) -> void:
	if weapon != &"torch" or not is_visible_in_tree():
		return
	_frame_time += delta
	var frame := int(_frame_time * 12.0) % 6
	if frame != _flame_frame:
		_flame_frame = frame
		queue_redraw()


func present(column: int, row: int, mirrored: bool, facing: int, pose: Pose, variant: int, strike_projection := 1.0) -> void:
	if _art.is_empty():
		hide()
		return
	if weapon == &"hunting_bow" and pose == Pose.SHOT:
		_present_bow_shot(column, row)
		return
	if _grips[row].is_empty():
		hide()
		return
	# The two central views in the movement atlas are unmirrored. In a
	# transitional sector the bearing may already be on the western side
	# while the visible frame is still facing south or north.
	if row >= 4 and row < 14:
		facing = posmod(facing + 1, 16) & ~1
	elif row in [2, 3]:
		facing = 14 if mirrored else 2
	var key := Vector4i(column, row, facing, int(mirrored) + 2 * int(pose) + 6 * variant)
	if key == _pose_key and strike_projection == _strike_projection:
		show()
		return
	_pose_key = key
	_strike_projection = strike_projection
	_tool_scale = _held_scale
	_pose = pose
	_frame = column
	_mirrored = mirrored
	_view_sign = -1.0 if facing > 8 else 1.0
	var heading_angle := facing * TAU / 16.0
	var heading := Vector2(sin(heading_angle), cos(heading_angle) * 0.64).normalized()

	var palms: Vector4i = _grips[row][column]
	var resting := pose == Pose.CARRY or (column in [0, 7] and pose == Pose.MELEE)
	var right_is_first := _turntable_first_is_right(facing) if row < 2 else not mirrored
	var first := right_is_first != (weapon == &"hunting_bow")
	_source_grip = Vector2(palms.x, palms.y) if first else Vector2(palms.z, palms.w)
	_source_support = Vector2(palms.z, palms.w) if first else Vector2(palms.x, palms.y)
	_grip = _cell_to_local(_source_grip)
	_other_hand = _cell_to_local(_source_support)
	_texture_origin = Vector2(column, row) * CELL
	show_behind_parent = resting and not first and facing not in [0, 8]
	# Base the carry angle on the visible bearing. The wrist can travel
	# across the body center in a stride without reversing the tool.
	var outward := -cos(heading_angle)
	_angle = deg_to_rad(STAFF_CARRY_TILT[facing])
	if weapon == &"torch" and resting:
		_tool_scale.y *= 0.82
		if row in [8, 9] and mirrored:
			# The mirrored gait carries the torch on the leading arm.
			_angle = deg_to_rad(-33.0)
		elif facing in [3, 4, 11, 12]:
			_angle *= 2.5
	if weapon in [&"axe", &"hammer", &"club"]:
		_angle = PI - outward * 0.38 - sin(heading_angle) * 0.30
	elif weapon == &"hunting_bow":
		_angle = deg_to_rad(BOW_CARRY_TILT[facing])
		_view_sign = signf(_angle)
	_support_grip = false
	if pose == Pose.MELEE and not resting:
		var keys: Array = _art[2][variant]
		_angle = _view_sign * deg_to_rad(keys[column])
		if weapon == &"pitchfork" and column in [4, 5, 6]:
			_tool_scale.y *= lerpf(strike_projection, 1.0, [0.0, 0.35, 0.75][column - 4])
		if weapon == &"pitchfork" and column in [2, 3, 4, 5]:
			var line := _other_hand - _grip
			var forward := line if line.dot(heading) >= 0.0 else -line
			var support_offset := forward.length()
			var alignment := 0.86 if column in [4, 5] else 0.6
			if support_offset >= 7.0 and forward.normalized().dot(heading) > alignment:
				# The support palm must lie on wood, between the butt and the fork head.
				var limit := (46.0 if forward == line else 40.0) * _tool_scale.y
				if support_offset <= limit:
					_angle = forward.angle() + PI * 0.5
					_support_grip = true
		if not _support_grip and column in [4, 5]:
			var aim_weight := 0.9 if weapon == &"pitchfork" else (0.42 if facing in [0, 8] else 0.0)
			_angle = lerp_angle(_angle, heading.angle() + PI * 0.5, aim_weight)
	torch_tip = _grip + Vector2(0, -48 * _tool_scale.y).rotated(_angle)
	var sling_angle := deg_to_rad(float(SLING_ANGLES[column])) * _view_sign if pose == Pose.SHOT else 0.0
	if pose == Pose.SHOT and column == 4:
		sling_angle = lerp_angle(sling_angle, heading.angle() + PI * 0.5, 0.72)
	_sling_pouch = _grip + Vector2(0, -float(SLING_LENGTHS[column] if pose == Pose.SHOT else 0) * _held_scale.y).rotated(sling_angle)
	release_point = _sling_pouch
	show()
	queue_redraw()


func _turntable_first_is_right(facing: int) -> bool:
	return facing <= 8 and (_artisan or facing not in [5, 6])


func _present_bow_shot(column: int, direction: int) -> void:
	var key := Vector4i(column, direction, -1, Pose.SHOT)
	if key == _pose_key:
		show()
		return
	_pose_key = key
	_pose = Pose.SHOT
	_frame = column
	_mirrored = false
	var facing := direction * 2
	var resting := column in [0, 7]
	var carry_angle := deg_to_rad(BOW_CARRY_TILT[facing])
	_view_sign = signf(carry_angle) if resting else (1.0 if direction < 4 else -1.0)
	_bow_projection = 0.43 if direction in [0, 4] else 1.0
	_support_grip = column in [2, 3]
	if resting:
		show_behind_parent = facing == 6 or (_turntable_first_is_right(facing) and facing not in [0, 8])
	else:
		show_behind_parent = direction not in [0, 1]
	var palms: Vector4i = _bow_grips[direction][column]
	_source_grip = Vector2(palms.x, palms.y)
	_source_support = Vector2(palms.z, palms.w)
	_texture_origin = Vector2(column, direction) * CELL
	_grip = _cell_to_local(_source_grip)
	_other_hand = _cell_to_local(_source_support)
	_angle = lerpf(carry_angle, deg_to_rad(BOW_SHOT_TILT[direction]),
		[0.0, 0.45, 0.87, 1.0, 1.0, 0.93, 0.55, 0.0][column])
	var heading_angle := facing * TAU / 16.0
	_bow_aim = Vector2(sin(heading_angle), cos(heading_angle) * 0.64).normalized()
	var rest := _grip + BOW_REST
	var reflection := Vector2(_view_sign * _bow_projection, 1.0) * _held_scale
	var string_center := _grip + (((BOW_TOP + BOW_BOTTOM) * 0.5) * reflection).rotated(_angle)
	var palm := _other_hand + Vector2(0, -1)
	_bow_nock = palm if _support_grip else string_center
	_bow_arrow_origin = palm
	var arrow_size := BOW_ARROW_SIZE
	if direction in [0, 4]:
		# Front/rear projections show the short exposed section through the bow,
		# while the string still meets the actual drawing hand.
		_bow_arrow_origin = rest - _bow_aim * 6.0
		arrow_size.x = 26.0 * BOW_ARROW_SCALE
	elif _support_grip or column == 4:
		_bow_aim = palm.direction_to(rest)
	_bow_arrow_rect = Rect2(Vector2(-2, -arrow_size.y * 0.5), arrow_size)
	release_point = _bow_arrow_origin + _bow_arrow_rect.get_center().rotated(_bow_aim.angle())
	show()
	queue_redraw()


func bow_arrow_world_transform() -> Transform2D:
	return global_transform * Transform2D(_bow_aim.angle(), _bow_arrow_rect.size, 0.0, release_point)


func _cell_to_local(point: Vector2) -> Vector2:
	var local := point - ORIGIN
	return Vector2(-local.x, local.y) if _mirrored else local


func _draw() -> void:
	if _art.is_empty():
		return
	match weapon:
		&"sling":
			if _pose == Pose.SHOT:
				_draw_sling()
			else:
				_draw_tool()
		&"hunting_bow":
			_draw_bow()
		_:
			_draw_tool()
	if not show_behind_parent:
		# Sample the original palm above the steel/wood so the shaft meets
		# the hand without covering it. The source includes its own shading.
		_draw_grip(_grip, _source_grip)
		if _support_grip:
			_draw_grip(_other_hand, _source_support)


func _draw_tool() -> void:
	var arm: Texture2D = _art[0]
	var pivot: Vector2 = _art[1]
	var reflection := Vector2(_view_sign, 1.0) if _pose == Pose.MELEE else Vector2.ONE
	draw_set_transform(_grip, _angle, reflection * _tool_scale)
	if weapon == &"torch":
		var center := Vector2(0, -54)
		draw_texture_rect(GLOW, Rect2(center - Vector2(42, 42), Vector2(84, 84)), false, Color(1.0, 1.0, 1.0, 0.8))
	draw_texture(arm, -pivot, TOOL_TONE)
	if weapon == &"torch":
		var size := Vector2(24, 37)
		draw_texture_rect_region(FLAME, Rect2(Vector2(-12, -78), size),
			Rect2(Vector2(_flame_frame * 24, 0), size), FLAME_TONE)
	draw_set_transform(Vector2.ZERO)


func _draw_sling() -> void:
	var toward := _sling_pouch - _grip
	var side := toward.normalized().orthogonal() * 3.0
	var loop := 0.65 if _frame >= 4 else -0.65
	var middle := _grip.lerp(_sling_pouch, 0.5) + side * loop
	draw_polyline(PackedVector2Array([_grip, middle - side, _sling_pouch,
		middle + side, _grip if _frame < 4 else _grip + side * 2.5]), STRAP_SHADOW, 3.5)
	draw_polyline(PackedVector2Array([_grip, middle - side, _sling_pouch,
		middle + side, _grip if _frame < 4 else _grip + side * 2.5]), STRAP, 1.7)
	draw_set_transform(_sling_pouch, toward.angle() - PI * 0.5)
	if _frame < 4:
		draw_texture_rect(STONE, Rect2(Vector2(-5, -4), Vector2(10, 8)), false)
	else:
		draw_rect(Rect2(Vector2(-4, -3), Vector2(8, 6)), STRAP_SHADOW)
	draw_set_transform(Vector2.ZERO)


func _draw_bow() -> void:
	var arm: Texture2D = _art[0]
	var pivot: Vector2 = _art[1]
	var raised := _pose == Pose.SHOT and _frame not in [0, 7]
	var width := _bow_projection if raised else 0.72
	var height := 1.0 if raised else 0.82
	var reflection := Vector2(_view_sign * width, height) * _held_scale
	var top := _grip + (BOW_TOP * reflection).rotated(_angle)
	var bottom := _grip + (BOW_BOTTOM * reflection).rotated(_angle)
	var nock := _bow_nock if raised else (top + bottom) * 0.5
	draw_polyline(PackedVector2Array([top, nock, bottom]), Color("453a2b"), 2.3)
	draw_polyline(PackedVector2Array([top, nock, bottom]), Color("88775b"), 1.05)
	if _pose == Pose.SHOT and _support_grip:
		draw_set_transform(_bow_arrow_origin, _bow_aim.angle())
		draw_texture_rect(ARROW, _bow_arrow_rect, false)
	draw_set_transform(_grip, _angle, reflection)
	draw_texture(arm, -pivot, TOOL_TONE)
	draw_set_transform(Vector2.ZERO)


func _draw_grip(point: Vector2, source: Vector2) -> void:
	var half := Vector2(3, 3)
	draw_set_transform(point, 0.0, Vector2(-1.0 if _mirrored else 1.0, 1.0))
	draw_texture_rect_region(_body.texture, Rect2(-half, half * 2.0),
		Rect2(_texture_origin + source - half, half * 2.0), Color.WHITE, false, true)
	draw_set_transform(Vector2.ZERO)
