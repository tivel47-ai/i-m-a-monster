extends RefCounted
## Short exterior approaches around bodies. Each leg is followed explicitly so
## the static navigation mesh cannot cut the corner through the fighting line.

const ATTACK_CYCLE = preload("res://scripts/attack_cycle.gd")
const PLAN_PHASES := 5
const SLOT_MARGIN := 0.8
const LOCAL_DISTANCE := 110.0
const EXTRA_DISTANCE := 96.0
const BACKSTEP := 25.0
const RETRY_FRAMES := 16
const SLOT_ANGLES := [0.0, -30.0, 30.0, -60.0, 60.0, -90.0, 90.0, -120.0, 120.0, -150.0, 150.0, 180.0]
const LANE_OFFSETS := [19.0, -19.0, 38.0, -38.0, 55.0, -55.0]

var pending := false
var _tracking := false
var target: Node2D
var path := PackedVector2Array()
var next_check := 0
var last_update := -2
var last_position := Vector2.INF
var query := PhysicsShapeQueryParameters2D.new()


func cancel() -> void:
	pending = false
	_tracking = false
	last_update = -2
	path.clear()
	target = null


func move(actor: CharacterBody2D, agent: NavigationAgent2D, speed: float, delta: float) -> void:
	agent.velocity = Vector2.ZERO
	actor.velocity = Vector2.ZERO
	if not path.is_empty():
		if actor.has_method("barricade_speed_factor"):
			speed *= actor.barricade_speed_factor()
		actor.velocity = ((path[0] - actor.global_position) / delta).limit_length(speed)
		actor.move_and_slide()
		if actor.has_method("hit_blocking_barricade"):
			actor.hit_blocking_barricade()


func applies(actor: Node2D, enemy: Node2D, melee_distance: float) -> bool:
	if not is_instance_valid(enemy) or is_instance_valid(actor.interior_building) or is_instance_valid(enemy.interior_building):
		return false
	var limit := LOCAL_DISTANCE
	if target == enemy and not _tracking and not path.is_empty() and last_update >= Engine.get_physics_frames() - 1:
		# The first lateral step can briefly increase the distance to the target.
		limit += BACKSTEP + absf(LANE_OFFSETS[-1])
	var distance_squared := actor.global_position.distance_squared_to(enemy.global_position)
	return (
		distance_squared <= limit * limit and distance_squared > melee_distance * melee_distance
		and _clear_sight(actor.get_world_2d().direct_space_state, actor.global_position, enemy.global_position)
	)


func update(
	actor: CharacterBody2D, enemy: Node2D, melee_distance: float,
	home := Vector2.INF, leash := INF, keep_slot := false
) -> bool:
	var frame := Engine.get_physics_frames()
	var origin := actor.global_position
	var space := actor.get_world_2d().direct_space_state
	var first_check := target != enemy or last_update < frame - 1
	if first_check:
		cancel()
		next_check = frame
		last_position = origin
	target = enemy
	last_update = frame

	# A moving opponent can outrun a stale waypoint. Follow live until the
	# approach is obstructed, then keep the bypass until the lane is clear.
	var center := enemy.global_position
	# Небольшой сдвиг цели не отменяет последний прямой участок к свободному
	# месту удара. Резерв и обычная проверка пути ниже продолжают действовать.
	var moving: bool = enemy.velocity.length_squared() >= 1.0
	var usable_slot := (moving and keep_slot and not _tracking and path.size() == 1
		and path[0].distance_to(home) <= leash and _valid_slot(space, path[0], center, melee_distance))
	if moving and not usable_slot:
		# Aim a little inside reach to account for the target's next step.
		var stride: float = enemy.velocity.length() * actor.get_physics_process_delta_time()
		var point := center.move_toward(origin, maxf(0.0, melee_distance - SLOT_MARGIN - stride))
		if (point.distance_to(home) <= leash and not actor.test_move(actor.global_transform, point - origin)
				and _clear_strike(space, point, center)):
			_tracking = true
			pending = false
			path = PackedVector2Array([point])
			return false
	if _tracking:
		path.clear()
		_tracking = false
		first_check = true
		next_check = frame

	while not path.is_empty() and origin.distance_squared_to(path[0]) <= 0.25:
		path.remove_at(0)
		if path.is_empty():
			next_check = frame
	if not path.is_empty() and path[0].distance_to(home) > leash:
		path.clear()
		next_check = frame
	if frame < next_check:
		return false

	_configure_query(actor)
	if (
		path.is_empty() or origin.distance_squared_to(last_position) < 9.0
		or not _within_leash(path, home, leash)
		or not _valid_slot(space, path[-1], center, melee_distance)
		or not _clear_leg(space, origin, path[0])
	):
		# Direct approaches get first choice. Stagger the more expensive
		# bypass searches so a rear unit cannot reserve the front row first.
		var allies := _nearby_allies(actor, center, melee_distance)
		var defer_bypass := first_check and not allies.is_empty()
		path = _find_path(actor, center, melee_distance, home, leash, allies, defer_bypass)
		if defer_bypass and path.is_empty():
			pending = true
			next_check = frame + 1 + actor.get_instance_id() % PLAN_PHASES
			last_position = origin
			return false
	pending = false
	last_position = origin
	next_check = frame + RETRY_FRAMES + actor.get_instance_id() % PLAN_PHASES
	return true


## По умолчанию заменяем действующий обход только заметно более коротким путём.
## При распределении защитник уже сравнил цели и проверяет только прямой подход.
## Неудачная попытка всегда сохраняет прежний путь и резерв.
func try_target(actor: CharacterBody2D, enemy: Node2D, reach: float, home := Vector2.INF,
		leash := INF, direct_only := false) -> bool:
	var compare_paths := not direct_only and last_update == Engine.get_physics_frames() and not path.is_empty()
	_configure_query(actor)
	var allies := _nearby_allies(actor, enemy.global_position, reach)
	var alternative := _find_path(actor, enemy.global_position, reach, home, leash, allies, direct_only or compare_paths)
	if alternative.is_empty():
		return false
	if compare_paths:
		var length := actor.global_position.distance_to(path[0])
		for index in range(1, path.size()):
			length += path[index - 1].distance_to(path[index])
		if actor.global_position.distance_to(alternative[0]) + reach >= length:
			return false
	target = enemy
	path = alternative
	_tracking = false
	pending = false
	last_position = actor.global_position
	last_update = Engine.get_physics_frames()
	next_check = last_update + RETRY_FRAMES + actor.get_instance_id() % PLAN_PHASES
	return true


func _configure_query(actor: CharacterBody2D) -> void:
	query.shape = actor.get_node("CollisionShape2D").shape
	query.exclude = [actor.get_rid()]
	query.collision_mask = actor.collision_mask
	query.margin = 1.5


func _find_path(
	actor: CharacterBody2D, center: Vector2, melee_distance: float, home: Vector2, leash: float,
	neighbors: Array[Node2D], direct_only: bool
) -> PackedVector2Array:
	var space := actor.get_world_2d().direct_space_state
	var origin := actor.global_position
	var forward := origin.direction_to(center)
	# Anchor lanes to the target, not to the current lateral displacement.
	# Replanning halfway through a bypass must not keep pushing it outward.
	var axis := Vector2.from_angle(snappedf(forward.angle(), PI / 2.0))
	var side := axis.orthogonal()
	var reach := melee_distance - SLOT_MARGIN
	var best := PackedVector2Array()
	var cost := origin.distance_to(center) + EXTRA_DISTANCE
	var reserved: Array[Rect2] = []
	var size: Vector2 = query.shape.get_rect().size
	var frame := Engine.get_physics_frames()
	for ally in neighbors:
		var peer = ally.melee_route
		if peer.last_update >= frame - 1 and not peer.path.is_empty():
			var other_size: Vector2 = ally.get_node("CollisionShape2D").shape.get_rect().size
			var half := (size + other_size) * 0.5 + Vector2.ONE * query.margin
			reserved.append(Rect2(peer.path[-1] - half, 2.0 * half))
	var slots := PackedVector2Array()
	var nearest_angle := snappedf(forward.angle(), PI / 6.0)
	if neighbors.is_empty():
		var straight := center - forward * reach
		if (straight.distance_to(home) <= leash and _valid_slot(space, straight, center, melee_distance)
				and not actor.test_move(actor.global_transform, straight - origin)):
			return PackedVector2Array([straight])
	for angle: float in SLOT_ANGLES:
		# Sample the same ring for the whole group. Approaching from slightly
		# different angles should not leave unusable gaps between reservations.
		var bearing := nearest_angle + deg_to_rad(angle)
		var point := center - Vector2.from_angle(bearing) * reach
		if not _valid_slot(space, point, center, melee_distance) or point.distance_to(home) > leash:
			continue
		if reserved.any(func(area: Rect2) -> bool: return area.has_point(point)):
			continue
		var distance := origin.distance_to(point)
		if (distance < cost and (point - center).dot(origin - point) >= 0.0
				and _clear_leg(space, origin, point) and not actor.test_move(actor.global_transform, point - origin)):
			best = PackedVector2Array([point])
			cost = distance
		slots.append(point)
	if direct_only or slots.is_empty() or not best.is_empty():
		return best

	# Cut across a free shoulder near the opponent before trying a full
	# parallel lane. A turn beside the target avoids a wide outward loop.
	for sign_side: float in [-1.0, 1.0]:
		var shoulder := center + side * sign_side * (reach + size.length() + query.margin)
		if shoulder.distance_to(home) > leash or not _clear_leg(space, origin, shoulder):
			continue
		if actor.test_move(actor.global_transform, shoulder - origin):
			continue
		for point in slots:
			var length := origin.distance_to(shoulder) + shoulder.distance_to(point)
			if length < cost and _clear_leg(space, shoulder, point):
				best = PackedVector2Array([shoulder, point])
				cost = length

	for backstep: float in [0.0, BACKSTEP]:
		var start := origin - forward * backstep
		var prefix := PackedVector2Array()
		if backstep > 0.0:
			if start.distance_to(home) > leash or not _clear_leg(space, origin, start):
				continue
			prefix.append(start)
		for offset: float in LANE_OFFSETS:
			var exit := center + side * offset
			var entry := start + side * (exit - start).dot(side)
			var entry_cost := backstep + start.distance_to(entry)
			if entry_cost >= cost or entry.distance_to(home) > leash or not _clear_leg(space, start, entry):
				continue
			if backstep == 0.0 and actor.test_move(actor.global_transform, entry - origin):
				continue
			var lane_cost := entry_cost + entry.distance_to(exit)
			var lane_clear := lane_cost < cost and exit.distance_to(home) <= leash and _clear_leg(space, entry, exit)
			for point in slots:
				var direct_cost := entry_cost + entry.distance_to(point)
				if direct_cost < cost and _clear_leg(space, entry, point):
					best = prefix + PackedVector2Array([entry, point])
					cost = direct_cost
				var turn_cost := lane_cost + exit.distance_to(point)
				if lane_clear and turn_cost < cost and _clear_leg(space, exit, point):
					best = prefix + PackedVector2Array([entry, exit, point])
					cost = turn_cost
	return best


func _nearby_allies(actor: CharacterBody2D, center: Vector2, reach: float) -> Array[Node2D]:
	var nearby := CircleShape2D.new()
	nearby.radius = LOCAL_DISTANCE + reach
	var scan := PhysicsShapeQueryParameters2D.new()
	scan.shape = nearby
	scan.transform = Transform2D(0.0, center)
	scan.collision_mask = actor.collision_layer
	scan.exclude = query.exclude
	var neighbors: Array[Node2D] = []
	for hit in actor.get_world_2d().direct_space_state.intersect_shape(scan, 64):
		if hit.collider.get("melee_route") != null and not hit.collider.is_queued_for_deletion():
			neighbors.append(hit.collider)
	return neighbors


func _within_leash(points: PackedVector2Array, home: Vector2, leash: float) -> bool:
	for point in points:
		if point.distance_to(home) > leash:
			return false
	return true


func _valid_slot(space: PhysicsDirectSpaceState2D, point: Vector2, center: Vector2, reach: float) -> bool:
	query.motion = Vector2.ZERO
	query.transform = Transform2D(0.0, point)
	return (
		point.distance_squared_to(center) <= reach * reach
		and _clear_strike(space, point, center)
		and space.intersect_shape(query, 1).is_empty()
	)


func _clear_leg(space: PhysicsDirectSpaceState2D, start: Vector2, end: Vector2) -> bool:
	query.motion = Vector2.ZERO
	query.transform = Transform2D(0.0, end)
	if not space.intersect_shape(query, 1).is_empty():
		return false
	query.transform = Transform2D(0.0, start)
	query.motion = end - start
	return space.cast_motion(query)[0] >= 1.0


func _clear_strike(space: PhysicsDirectSpaceState2D, point: Vector2, center: Vector2) -> bool:
	return space.intersect_ray(PhysicsRayQueryParameters2D.create(point, center, ATTACK_CYCLE.BLOCKERS)).is_empty()


func _clear_sight(space: PhysicsDirectSpaceState2D, start: Vector2, end: Vector2) -> bool:
	return space.intersect_ray(PhysicsRayQueryParameters2D.create(start, end, 1)).is_empty()
