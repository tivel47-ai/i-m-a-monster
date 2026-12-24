extends RefCounted

## Один короткий манёвр на устойчивую угрозу. Состоянием боя и сроком
## движения управляет GuardAI, здесь остаются только местные наблюдения.
const ROUTE = preload("res://scripts/civilian_escape_route.gd")
const ASSESSMENT = preload("res://scripts/local_combat_assessment.gd")

var spent := false
var redirected := false
var dangers: Array[Vector2] = []
var _last_danger := -INF
var _checked_bell := Vector2.INF
var _bell_clear := false


func observe(guard: Node) -> void:
	_checked_bell = Vector2.INF
	if guard.confirmed_danger:
		_last_danger = guard.now()
	elif not guard.danger_sample and guard.now() >= maxf(guard.retreat_until, _last_danger) + guard.commitment_seconds:
		spent = false
		dangers.clear()
		return
	var actor: Node2D = guard.actor
	if guard.visible_enemies.is_empty() and actor.encounter_participants.is_empty():
		return # После разворота сохраняются только уже известные точки.
	dangers.clear()
	for enemy in guard.visible_enemies:
		dangers.append(enemy.global_position)
	for enemy in actor.encounter_participants:
		if not guard.visible_enemies.has(enemy):
			dangers.append(enemy.global_position)
	for i in range(1, dangers.size()):
		if actor.global_position.distance_squared_to(dangers[i]) < actor.global_position.distance_squared_to(dangers[0]):
			var previous := dangers[0]
			dangers[0] = dangers[i]
			dangers[i] = previous


func _clear(actor: Node2D, point: Vector2, path: PackedVector2Array, index := 0) -> bool:
	var clearance: float = actor.threat_reaction.threat_clearance
	return (index < path.size() and ROUTE.nearest_distance(point, dangers) >= clearance
		and ROUTE.clear_path(actor.global_position, path, index, dangers, clearance))


func route_clear(actor: Node2D, point: Vector2) -> bool:
	var agent: NavigationAgent2D = actor.navigation_agent
	if actor.has_destination and actor.destination.is_equal_approx(point):
		var path := agent.get_current_navigation_path()
		if not path.is_empty() and path[-1].distance_to(point) <= actor.arrival_tolerance:
			return _clear(actor, point, path, agent.get_current_navigation_path_index())
	return _clear(actor, point, actor._validated_path_to(point, agent.get_navigation_map()))


func allows_bell(actor: Node2D, point: Vector2) -> bool:
	if dangers.is_empty() or not point.is_finite() or actor.defense.at_bell(actor):
		return true
	if _checked_bell != point:
		_checked_bell = point
		var bell = actor.defense.square_bell
		var final_step: bool = is_instance_valid(bell) and point.is_equal_approx(bell.navigation_entry())
		var at_entry: bool = final_step and bell.on_final_approach(actor)
		_bell_clear = at_entry or route_clear(actor, point)
		if _bell_clear and final_step:
			# Последние шаги к верёвке проходят вне навигационной сетки.
			var stance: Vector2 = bell.approach_position()
			var start := actor.global_position if at_entry else point
			var clearance: float = actor.threat_reaction.threat_clearance
			_bell_clear = (ROUTE.nearest_distance(stance, dangers) >= clearance
				and ROUTE.clear_path(start, PackedVector2Array([stance]), 0, dangers, clearance))
	return _bell_clear


func choose(guard: Node, distance: float) -> Vector2:
	if dangers.is_empty() or distance < ROUTE.MIN_GAIN:
		return Vector2.INF
	var actor: Node2D = guard.actor
	var start := actor.global_position
	var agent: NavigationAgent2D = actor.navigation_agent
	var initial := ROUTE.nearest_distance(start, dangers)
	var candidates: Array[Vector2] = []
	# Не занимаем место товарища. Рассматриваем только двух ближайших
	# доступных стражников из текущей выборки, даже в большой толпе.
	for ally in guard.local_allies:
		if (not ASSESSMENT.can_help(ally) or ally.guard_ai == null or ally.guard_ai.avoids_engagement()
				or ally.current_health <= guard.assessment.worst_hit):
			continue
		var point: Vector2 = ally.global_position.move_toward(start, guard.rendezvous_radius)
		var gap := start.distance_to(point)
		if gap > distance or gap <= actor.arrival_tolerance:
			continue
		if candidates.is_empty() or gap < start.distance_to(candidates[0]):
			candidates.push_front(point)
		elif candidates.size() == 1 or gap < start.distance_to(candidates[1]):
			candidates.insert(1, point)
		if candidates.size() > 2:
			candidates.pop_back()
	var patrol = actor.guard_patrol
	if patrol != null and not patrol.post_center_path.is_empty():
		var post := patrol.get_node_or_null(patrol.post_center_path) as Node2D
		if post != null:
			candidates.append(post.global_position)
	if actor.defense.alert.level < actor.defense.alert.Level.ALARM and is_instance_valid(actor.defense.bell):
		if start.distance_to(actor.defense.bell.global_position) <= distance + actor.defense.bell_reach:
			candidates.append(actor.defense.alarm_point(actor))
	var best := Vector2.INF
	var best_score := -INF
	for point in candidates:
		if not point.is_finite() or start.distance_to(point) > distance:
			continue
		var gain := ROUTE.nearest_distance(point, dangers) - initial
		if gain < ROUTE.MIN_GAIN:
			continue
		var path: PackedVector2Array = actor._validated_path_to(point, agent.get_navigation_map())
		if not _clear(actor, point, path):
			continue
		var length := 0.0
		var previous := start
		for corner in path:
			length += previous.distance_to(corner)
			previous = corner
		var score := gain - length * ROUTE.DETOUR_COST
		if length <= distance and score > best_score:
			best = point
			best_score = score
	if best.is_finite():
		return best
	return ROUTE.choose(actor, dangers, distance, actor.threat_reaction.threat_clearance)
