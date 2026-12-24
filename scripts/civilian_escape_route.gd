extends RefCounted

## Geometry only. The caller supplies one snapshot of locally known dangers.
const CHECK_INTERVAL := 0.20
const ANGLES := [0.0, PI / 6, -PI / 6, PI / 3, -PI / 3, PI / 2, -PI / 2]
const MIN_GAIN := 10.0
const DETOUR_COST := 0.15


static func nearest_distance(point: Vector2, dangers: Array[Vector2]) -> float:
	var nearest := INF
	for danger in dangers:
		nearest = minf(nearest, point.distance_squared_to(danger))
	return sqrt(nearest)


## Check the remaining polyline, including the first step from the actor's actual position.
## Someone already inside the clearance radius must still be able to run out of it.
static func clear_path(start: Vector2, path: PackedVector2Array, index: int,
		dangers: Array[Vector2], clearance: float, remaining := INF) -> bool:
	var previous := start
	for i in range(index, path.size()):
		var step := path[i] - previous
		if step.is_zero_approx():
			continue
		var end := previous + step.limit_length(remaining)
		for danger in dangers:
			# A reported location may coincide with the actor waiting at a door.
			var distance := start.distance_to(danger)
			var radius := minf(clearance, maxf(minf(1.0, distance), distance - 4.0))
			if Geometry2D.get_closest_point_to_segment(danger, previous, end).distance_squared_to(danger) < radius * radius:
				return false
		remaining -= step.length()
		if remaining <= 0.0:
			break
		previous = end
	return true


static func choose(actor: Node2D, dangers: Array[Vector2], distance: float, clearance: float) -> Vector2:
	var start := actor.global_position
	var away := dangers[0].direction_to(start)
	if away.is_zero_approx():
		away = Vector2.RIGHT
	var nav: RID = actor.navigation_agent.get_navigation_map()
	var initial := nearest_distance(start, dangers)
	var best := Vector2.INF
	var best_score := -INF
	# Try the shorter fan only if the full length offers no usable exit.
	for reach in [distance, maxf(40.0, distance * 0.5)]:
		for angle in ANGLES:
			var raw: Vector2 = start + away.rotated(angle) * reach
			var point := NavigationServer2D.map_get_closest_point(nav, raw)
			if point.distance_to(raw) > 48.0:
				continue
			var nearest := nearest_distance(point, dangers)
			var gain := nearest - initial
			if nearest < clearance or gain < MIN_GAIN:
				continue
			# Even a perfectly straight path could not beat the current option.
			if gain - start.distance_to(point) * DETOUR_COST <= best_score:
				continue
			var path: PackedVector2Array = actor._validated_path_to(point, nav)
			if path.is_empty() or not clear_path(start, path, 0, dangers, clearance):
				continue
			var length := 0.0
			var previous := start
			for corner in path:
				length += previous.distance_to(corner)
				previous = corner
			var score := gain - length * DETOUR_COST
			if score > best_score:
				best_score = score
				best = point
				if score >= reach * (1.0 - DETOUR_COST) - 0.01:
					return best
		if best.is_finite() or reach <= 40.0:
			break
	return best
