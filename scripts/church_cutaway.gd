class_name ChurchCutaway
extends Node2D

const ART := preload("res://assets/sprites/buildings/church/interior.png")
const DOOR_WOOD := preload("res://assets/sprites/buildings/church/door.png")
const PRIEST_HEARTH := preload("res://assets/sprites/characters/priest/hearth.png")
const BELL := preload("res://scripts/square_alarm_bell.gd")
const WELL := preload("res://scripts/square_well.gd")

const BELL_POINT := Vector2(-23, -99)
const HEARTH_POINT := Vector2(9, -98)
const WING_FACE_TOP := 400.0 # Source row in exterior.png.
const WING_FACE_BOTTOM := 474.0
const REST_WORK_CLEARANCE := 24.0
const ALTAR_BASE := Rect2(-89, -149, 40, 18)
const FLOOR_OBSTACLES: Array[Rect2] = [
	# The raised inner faces extend into the original cruciform footprint.
	Rect2(-97, -219, 122, 84),
	Rect2(-184, -87, 80, 12), Rect2(32, -87, 80, 12),
	ALTAR_BASE,
	Rect2(-15, -142, 30, 19), # Fireplace
	Rect2(-84, 45, 24, 6), Rect2(-14, 45, 25, 6),
	Rect2(-84, 84, 24, 6), Rect2(-14, 84, 25, 6),
]
const ROPE_TOP := Vector2(-28.9, -199.3)
const ROPE_GUIDE := Vector2(-28.9, -168.4)
const ROPE_REST := Vector2(-28.9, -117.0)
const FIRE := Vector2(0.6, -114.0)
const GRATE := Rect2(-9, -117, 19, 5)
const PULL_ROW := 2
const PRIEST_TAPER_TIP := Vector2(28, 106)

var _bell_actor: Node2D
var _hearth_actor: Node2D
var _rope := ROPE_REST
var _embers := 0.0
var _ember_time := 0.0
var _taper_origin := Vector2.INF


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_physics_process(false)


func preserve_wing_facades(body: StaticBody2D, roof: Array[CanvasItem]) -> void:
	for wing_path in [^"WestWing", ^"EastWing"]:
		var wing := body.get_node(wing_path) as Sprite2D
		var region := wing.region_rect
		var stone := Rect2(region.position.x, WING_FACE_TOP, region.size.x, WING_FACE_BOTTOM - WING_FACE_TOP)
		var eave := stone
		# The inner crop edges include a narrow part of the nave's overhanging roof.
		if wing_path == ^"WestWing":
			eave.position.x = 164.0
			eave.size.x = stone.end.x - eave.position.x
			stone.size.x -= eave.size.x
		else:
			eave.size.x = 431.0 - eave.position.x
			stone.position.x += eave.size.x
			stone.size.x -= eave.size.x
		_add_wing_slice(wing, "Facade", stone)
		roof.append(_add_wing_slice(wing, "Eave", eave))
		wing.region_rect.size.y = WING_FACE_TOP - region.position.y


func _add_wing_slice(wing: Sprite2D, suffix: String, region: Rect2) -> Sprite2D:
	var slice := wing.duplicate() as Sprite2D
	slice.name = String(wing.name) + suffix
	slice.region_rect = region
	slice.offset += region.position - wing.region_rect.position
	wing.get_parent().add_child(slice)
	return slice


func permits_rest_at(point: Vector2) -> bool:
	# Keep idle residents on the hall floor and clear of both tower mechanisms.
	if point.y < -90.0 or point.distance_to(BELL_POINT) < REST_WORK_CLEARANCE \
		or point.distance_to(HEARTH_POINT) < REST_WORK_CLEARANCE:
		return false
	for bounds in FLOOR_OBSTACLES:
		if bounds.grow(12.0).has_point(point):
			return false
	return true


func bell_pose(actor: Node2D, frame: int) -> void:
	_bell_actor = actor
	actor.show_bell_pose(BELL.CIVILIAN_POSES, Rect2(Vector2(frame, PULL_ROW) * BELL.CELL, BELL.CELL),
		BELL.FEET, Vector2(-1.0, -1.0))
	_rope = ROPE_REST
	if frame in [1, 2, 3]:
		var hand: Vector2 = BELL.CIVILIAN_HANDS[PULL_ROW][frame - 1]
		var offset := (hand - BELL.FEET) * BELL.POSE_SCALE + Vector2.DOWN * BELL.HUMAN_VISUAL.FEET_Y
		_rope = to_local(actor.to_global(offset))
	queue_redraw()


func release_bell() -> void:
	if is_instance_valid(_bell_actor):
		_bell_actor.clear_bell_pose()
	_bell_actor = null
	if _rope != ROPE_REST:
		_rope = ROPE_REST
		queue_redraw()


func hearth_pose(actor: Node2D, frame: int) -> void:
	_hearth_actor = actor
	var tip := Vector2.INF
	if actor.priest_routine != null:
		actor.show_hearth_pose(PRIEST_HEARTH, Rect2(Vector2(frame, 0) * BELL.CELL, BELL.CELL), BELL.FEET)
		tip = PRIEST_TAPER_TIP - BELL.FEET
	else:
		var role: StringName = actor.bell_pose_role()
		var guard_row := BELL.GUARD_ROLES.find(role)
		var reach: int = [0, 2, 3, 3, 2, 4][frame]
		if guard_row >= 0:
			actor.show_hearth_pose(BELL.GUARD_POSES, Rect2(Vector2(reach, guard_row) * BELL.CELL, BELL.CELL), BELL.FEET)
			tip = BELL.GUARD_HANDS[guard_row][2] - BELL.FEET
		elif role == BELL.BALANCE.CROSSBOW:
			var visual = BELL.CROSSBOW_VISUAL
			actor.show_hearth_pose(visual.ATLAS, Rect2(Vector2(reach, visual.BELL_ROW) * visual.CELL, visual.CELL), visual.ANCHOR)
			tip = BELL.CROSSBOW_HANDS[2] - visual.ANCHOR
		else:
			var atlas := WELL.poses_for(actor)
			var pose: int = [0, 10, 13, 13, 14, 15][frame]
			@warning_ignore("integer_division")
			var cell := Vector2(pose % 4, pose / 4)
			var mirrored_feet := Vector2(WELL.POSE_SIZE.x - WELL.POSE_FEET.x, WELL.POSE_FEET.y)
			actor.show_hearth_pose(atlas, Rect2(cell * WELL.POSE_SIZE, WELL.POSE_SIZE), mirrored_feet, true)
			tip = Vector2(-17, -35)
			if actor.civilian_profile == "Peasant":
				var outfit_grips := WELL.PEASANT_SKINS.grips(actor.peasant_skin)
				if outfit_grips != null:
					tip = outfit_grips.HEARTH
	var contact := tip * BELL.POSE_SCALE + Vector2.DOWN * BELL.HUMAN_VISUAL.FEET_Y
	_taper_origin = to_local(actor.to_global(contact)) if frame == 3 else Vector2.INF
	queue_redraw()


func release_hearth() -> void:
	if is_instance_valid(_hearth_actor):
		_hearth_actor.clear_hearth_pose()
	_hearth_actor = null
	if _taper_origin.is_finite():
		_taper_origin = Vector2.INF
		queue_redraw()


func set_embers(level: float) -> void:
	if not is_equal_approx(_embers, level):
		_embers = level
		set_physics_process(level > 0.0)
		queue_redraw()


func _physics_process(delta: float) -> void:
	_ember_time += delta
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(ART, Rect2(-184.0, -219.0, 296.0, 349.0), false)
	var rope := PackedVector2Array([ROPE_TOP, ROPE_GUIDE, _rope])
	draw_polyline(rope, Color("39291f"), 2.05, true)
	var highlight := Vector2.LEFT * 0.3
	draw_polyline(PackedVector2Array([ROPE_TOP + highlight, ROPE_GUIDE + highlight, _rope + highlight]),
		Color("b38a55"), 1.05, true)
	if _rope == ROPE_REST:
		draw_arc(_rope + Vector2.DOWN * 1.5, 1.75, 0.0, TAU, 16, Color("ad8251"), 1.15, true)
	if _taper_origin.is_finite():
		var tip := FIRE + Vector2.DOWN * 4.0
		draw_line(_taper_origin, tip, Color("a07749"), 0.9, true)
		draw_circle(tip, 1.0, Color("ffbb60"), true, -1.0, true)
	if _embers <= 0.0:
		return
	var intensity := _embers * 0.89 * preload("res://scripts/local_firelight.gd").variation(_ember_time, 5.0, 0.12, 0.0)
	for radius in range(20, 3, -3):
		draw_circle(FIRE, float(radius), Color(0.93, 0.33, 0.08, 0.015 * intensity), true, -1.0, true)
	for i in 7:
		var ember := FIRE + Vector2((i - 3) * 2.2, float(i % 2) * 1.6)
		draw_circle(ember, 0.85 + float(i % 3) * 0.28, Color(1.0, 0.37 + float(i % 3) * 0.14, 0.12, intensity))
	# The light sits behind the iron grille baked into the cutaway.
	var origin := Vector2(-184.0, -219.0)
	for i in 5:
		var bar := Rect2(GRATE.position + Vector2(0.9 + 4.0 * i, 0.0), Vector2(0.75, GRATE.size.y))
		var source := Rect2((bar.position - origin) * 3.0, bar.size * 3.0)
		draw_texture_rect_region(ART, bar, source)
