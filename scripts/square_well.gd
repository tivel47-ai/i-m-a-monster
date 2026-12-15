extends Node2D
## One resident operates the mechanism at a time. The activity zone owns the visit.

const PEASANT_POSES = preload("res://assets/sprites/characters/well_work/peasant.png")
const ARTISAN_POSES = preload("res://assets/sprites/characters/well_work/artisan.png")
const PEASANT_SKINS = preload("res://scripts/peasant_skins.gd")
const PAIL_TEXTURE = preload("res://assets/sprites/buildings/square_well/pail.png")
const POSE_SIZE := Vector2(128, 128)
const POSE_FEET := Vector2(52, 114)
const ARRIVAL_DISTANCE := 1.5
const APPROACH_DISTANCE := 8.0
const QUEUE_DISTANCE := 4.5

const WORK_POINT := Vector2(-42, -29)
const APPROACH_POINT := Vector2(-63, -39)
const QUEUE_POINTS := [Vector2(-55, 2), Vector2(-77, 9), Vector2(-98, 13)]
const AXLE := Vector2(-22.3, -46.0)
const ROPE_ORIGIN := Vector2(0, -45)
const WATER_LEVEL_Y := -30.6
const HANGING_BAIL := Vector2(0, -42.8)
const SUBMERGED_BAIL := Vector2(0, WATER_LEVEL_Y + 1.0)
const UNHOOK_BAIL := Vector2(-32, -34)
const GROUND_BAIL := Vector2(-32, -30)
const PAIL_OFFSET := Vector2(-3.45, 1.1)
const PAIL_SIZE := Vector2(6.9, 7.1)
const LOWER_START := 0.32
const LOWER_END := 1.65
const LIFT_START := 1.92
const LIFT_END := 3.05
const UNHOOK_AT := 3.50
const PUT_DOWN_AT := 4.02
const FINISH_AT := 4.78
const PICKUP_TIME := 1.1
const POSE_TIMES := [0.0, 0.16, LOWER_START, 0.48, 0.67, 0.88, 1.14, 1.40,
	2.08, 2.25, 2.43, 2.65, 2.87, LIFT_END, 3.28, 3.53, 3.73, PUT_DOWN_AT, 4.15, 4.29, 4.50]
const POSE_ORDER := [0, 1, 2, 3, 4, 5, 6, 7, 6, 5, 4, 3, 2, 8, 9, 10, 11, 12, 13, 14, 15]
const CRANK_CONTACTS := {
	2: Vector2(6.2, -16.7), 3: Vector2(6.0, -15.3), 4: Vector2(5.3, -13.7),
	5: Vector2(3.5, -10.3), 6: Vector2(6.0, -16.4), 7: Vector2(5.7, -21.0),
}

var _worker: Node2D
var _next_worker: Node2D
var _queue: Array[Node2D] = []
var _queue_requests: Dictionary = {}
var _last_work_frame := -1
var _elapsed := 0.0
var _picking_up := false
var _grounded := false
var _time := 0.0
var _bail := HANGING_BAIL
var _rope_end := HANGING_BAIL
var _crank_angle := 0.7
var _contact := Vector2.INF
var _full := false
var _water_touched_at := -1.0

@onready var _mechanism: Node2D = $Visual/Mechanism
@onready var _ground_bucket: Node2D = $GroundBucket


func _ready() -> void:
	_mechanism.draw.connect(_draw_mechanism)
	_ground_bucket.draw.connect(_draw_ground_bucket)
	process_physics_priority = 10
	set_physics_process(false)


func work_position() -> Vector2:
	return to_global(WORK_POINT)


func approach_position() -> Vector2:
	return to_global(APPROACH_POINT)


func is_free() -> bool:
	return not is_instance_valid(_worker)


func join_queue(actor: Node2D) -> bool:
	if not _can_visit(actor) or actor.global_position.distance_to(approach_position()) > APPROACH_DISTANCE + 0.5:
		return false
	if actor == _worker or actor == _next_worker or _queue.has(actor):
		return true
	if is_free() and not is_instance_valid(_next_worker):
		_next_worker = actor
	elif _queue.size() < QUEUE_POINTS.size():
		_queue.append(actor)
	else:
		return false
	_queue_requests[actor] = Engine.get_physics_frames()
	set_physics_process(true)
	return true


func visit_position(actor: Node2D) -> Vector2:
	if actor == _worker:
		return work_position()
	if actor == _next_worker:
		_queue_requests[actor] = Engine.get_physics_frames()
		return work_position()
	var index := _queue.find(actor)
	if index == -1:
		return Vector2.INF
	_queue_requests[actor] = Engine.get_physics_frames()
	return to_global(QUEUE_POINTS[index])


func work(actor: Node2D, delta: float) -> bool:
	if not _can_operate(actor) or (not is_free() and _worker != actor):
		return false
	if is_free():
		if _next_worker != actor:
			return false
		_next_worker = null
		_queue_requests.erase(actor)
		_worker = actor
		_elapsed = 0.0
		_picking_up = _grounded
	_last_work_frame = Engine.get_physics_frames()
	_elapsed += delta
	_time = _elapsed - (PICKUP_TIME if _picking_up else 0.0)
	if _time >= FINISH_AT:
		release(actor)
		return false
	if _time < 0.0:
		_animate_pickup()
	else:
		_animate_drawing()
	_mechanism.queue_redraw()
	_ground_bucket.queue_redraw()
	return true


func release(actor: Node2D) -> void:
	_queue.erase(actor)
	_queue_requests.erase(actor)
	if actor == _next_worker:
		_next_worker = null
	if actor == _worker:
		_clear_worker()
	_advance_queue()


func _advance_queue() -> void:
	if not is_free() or is_instance_valid(_next_worker):
		return
	if _queue.is_empty():
		set_physics_process(false)
	else:
		_next_worker = _queue.pop_front()


func _clear_worker() -> void:
	if is_instance_valid(_worker):
		_worker.clear_well_pose()
	_worker = null
	_last_work_frame = -1
	_time = 0.0
	_water_touched_at = -1.0
	_crank_angle = 0.7
	_contact = Vector2.INF
	_bail = HANGING_BAIL
	_rope_end = HANGING_BAIL
	_grounded = _grounded or _picking_up
	_picking_up = false
	_full = _grounded
	_mechanism.queue_redraw()
	_ground_bucket.queue_redraw()


func _physics_process(_delta: float) -> void:
	# Tactical controllers can preempt peaceful work before the activity update runs.
	var frame := Engine.get_physics_frames()
	if _last_work_frame >= 0 and (not _can_operate(_worker) or frame - _last_work_frame > 1):
		_clear_worker()
	if not _can_visit(_next_worker) or frame - _queue_requests.get(_next_worker, -1) > 1:
		_queue_requests.erase(_next_worker)
		_next_worker = null
	for index in range(_queue.size() - 1, -1, -1):
		var actor := _queue[index]
		if not _can_visit(actor) or frame - _queue_requests.get(actor, -1) > 1:
			_queue_requests.erase(actor)
			_queue.remove_at(index)
	_advance_queue()


func _can_visit(actor) -> bool:
	return is_instance_valid(actor) and not actor.is_queued_for_deletion() \
		and actor.autonomous_movement_enabled and actor.is_available_for_infection() \
		and (actor.civilian_profile == "Peasant" or actor.civilian_profile == "Craftsman") \
		and not is_instance_valid(actor.building_task) and not is_instance_valid(actor.interior_building)


func _can_operate(actor) -> bool:
	return _can_visit(actor) and actor.global_position.distance_to(work_position()) <= ARRIVAL_DISTANCE + 0.75


func _animate_pickup() -> void:
	var progress := clampf(_elapsed / PICKUP_TIME, 0.0, 1.0)
	const PICKUP_POSES := [15, 14, 13, 12, 11, 10, 9, 8]
	_show_pose(PICKUP_POSES[mini(int(progress * PICKUP_POSES.size()), PICKUP_POSES.size() - 1)])
	_grounded = progress < 0.40
	var lift := smoothstep(0.40, 0.62, progress)
	var swing := smoothstep(0.62, 0.96, progress)
	_bail = GROUND_BAIL.lerp(UNHOOK_BAIL, lift).lerp(HANGING_BAIL, swing)
	_bail.y -= 6.0 * sin(PI * swing)
	_rope_end = HANGING_BAIL.lerp(_bail, smoothstep(0.82, 0.96, progress))
	_full = true


func _animate_drawing() -> void:
	var frame := 0
	while frame + 1 < POSE_TIMES.size() and _time >= POSE_TIMES[frame + 1]:
		frame += 1
	_show_pose(POSE_ORDER[frame])
	var lowering := smoothstep(LOWER_START, LOWER_END, _time)
	var raising := smoothstep(LIFT_START, LIFT_END, _time)
	var payout := lowering - raising
	_crank_angle = 0.7 + payout * TAU
	var swing := smoothstep(LIFT_END, UNHOOK_AT, _time)
	_bail = HANGING_BAIL.lerp(SUBMERGED_BAIL, payout)
	if _water_touched_at < 0.0 and _bail.y + PAIL_OFFSET.y + PAIL_SIZE.y >= WATER_LEVEL_Y:
		_water_touched_at = _time
	_bail = _bail.lerp(UNHOOK_BAIL, swing)
	_bail.y -= 4.0 * sin(PI * swing)
	_bail = _bail.lerp(GROUND_BAIL, smoothstep(UNHOOK_AT, PUT_DOWN_AT, _time))
	_rope_end = _bail if _time < UNHOOK_AT else UNHOOK_BAIL.lerp(
		HANGING_BAIL, smoothstep(UNHOOK_AT, UNHOOK_AT + 0.42, _time))
	_full = _picking_up or _time >= LOWER_END
	_grounded = _time >= PUT_DOWN_AT


static func poses_for(actor: Node2D) -> Texture2D:
	if actor.civilian_profile == "Craftsman":
		return ARTISAN_POSES
	return PEASANT_SKINS.atlas(actor.peasant_skin, &"well", PEASANT_POSES)


func _show_pose(index: int) -> void:
	var atlas := poses_for(_worker)
	var cell := Vector2(index % 4, floori(index / 4.0))
	_worker.show_well_pose(atlas, Rect2(cell * POSE_SIZE, POSE_SIZE), POSE_FEET)
	_contact = Vector2.INF
	if CRANK_CONTACTS.has(index):
		var point: Vector2 = CRANK_CONTACTS[index]
		if _worker.civilian_profile == "Peasant":
			var outfit_grips := PEASANT_SKINS.grips(_worker.peasant_skin)
			if outfit_grips != null:
				point = outfit_grips.CRANK[index - 2]
		_contact = to_local(_worker.to_global(point + Vector2(0, 5.5)))


func _draw_mechanism() -> void:
	var elbow := AXLE + Vector2(-6.7, 1.4)
	var grip := elbow + Vector2(cos(_crank_angle) * 1.45 - 1.4, sin(_crank_angle) * 6.1)
	if _contact.is_finite():
		grip.y = clampf(_contact.y, elbow.y - 8.0, elbow.y + 8.0)
	_mechanism.draw_polyline(PackedVector2Array([AXLE, elbow, grip]), Color("2e2a28"), 2.1, true)
	_mechanism.draw_polyline(PackedVector2Array([AXLE, elbow, grip]), Color("6d6356"), 0.85, true)
	_mechanism.draw_line(grip + Vector2(-4.6, 0), grip, Color("49321e"), 2.8, true)
	_mechanism.draw_line(grip + Vector2(-4.6, -0.35), grip + Vector2(0, -0.35), Color("7b6044"), 1.1, true)
	var over_water := _time >= LOWER_START and _time <= LIFT_END
	var rope_tip := _rope_end
	if over_water:
		rope_tip.y = minf(rope_tip.y, WATER_LEVEL_Y)
	_mechanism.draw_line(ROPE_ORIGIN, rope_tip, Color("403427"), 1.15, true)
	_mechanism.draw_line(ROPE_ORIGIN + Vector2(-0.18, 0), rope_tip, Color("967c57"), 0.55, true)
	if _grounded or (_time >= UNHOOK_AT and not is_free()) or _time < 0.0:
		_mechanism.draw_arc(_rope_end, 0.95, 0.0, PI * 1.45, 8, Color("938575"), 0.65, true)
	var water_age := _time - _water_touched_at
	if _water_touched_at >= 0.0 and water_age < 0.65:
		var fade := 1.0 - water_age / 0.65
		_mechanism.draw_set_transform(Vector2(0, WATER_LEVEL_Y - 0.3), 0.0, Vector2(1, 0.45))
		_mechanism.draw_arc(Vector2.ZERO, 1.4 + water_age * 6.0, 0, TAU, 20, Color(0.50, 0.61, 0.59, fade * 0.70), 0.70, true)
		_mechanism.draw_set_transform(Vector2.ZERO)
	if not _grounded:
		_draw_pail(_mechanism, _bail, _full, WATER_LEVEL_Y if over_water else INF)


func _draw_ground_bucket() -> void:
	if _grounded:
		_ground_bucket.draw_set_transform(Vector2(0, 5.3), 0.0, Vector2(1, 0.42))
		_ground_bucket.draw_circle(Vector2.ZERO, 3.2, Color(0.08, 0.06, 0.04, 0.5), true, -1.0, true)
		_ground_bucket.draw_set_transform(Vector2.ZERO)
		_draw_pail(_ground_bucket, Vector2.ZERO, true)


func _draw_pail(canvas: Node2D, bail: Vector2, full: bool, waterline := INF) -> void:
	var top := bail + PAIL_OFFSET
	var visible_height := clampf(waterline - top.y, 0.0, PAIL_SIZE.y)
	if visible_height > 0.0:
		var source_size := PAIL_TEXTURE.get_size() * Vector2(1.0, visible_height / PAIL_SIZE.y)
		canvas.draw_texture_rect_region(PAIL_TEXTURE, Rect2(top, Vector2(PAIL_SIZE.x, visible_height)),
			Rect2(Vector2.ZERO, source_size), Color("ded5c8"))
	if not full and bail.y + 4.1 < waterline:
		canvas.draw_set_transform(bail + Vector2(0.0, 3.1), 0.0, Vector2(1.0, 0.51))
		canvas.draw_circle(Vector2.ZERO, 1.95, Color(0.18, 0.13, 0.09, 0.87), true, -1.0, true)
		canvas.draw_set_transform(Vector2.ZERO)
	if bail.y < waterline:
		var rim := bail + Vector2(0.0, 2.65)
		var cut := asin(clampf((waterline - rim.y) / 2.65, -1.0, 0.0))
		canvas.draw_arc(rim, 2.65, PI - cut, TAU + cut, 12, Color("9c9081"), 0.7, true)
