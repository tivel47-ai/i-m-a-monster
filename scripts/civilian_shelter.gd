extends RefCounted

## Personal choice only. A house decides whether to admit the resident at the door.
const ROUTE = preload("res://scripts/civilian_escape_route.gd")
const NEIGHBOR_RADIUS := 600.0
const NEIGHBOR_LIMIT := 3
const RETRY_SECONDS := 10.0
const STANDING_PLACES := [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN,
		Vector2(-1, 1), Vector2(1, 1)]

var marker: Node2D
var building: InteractiveBuilding
var last_danger := Vector2.INF
var last_threat_id := 0
var danger_until := -INF
var _retry_at := {}


func reject(now: float, duration := RETRY_SECONDS) -> void:
	if is_instance_valid(marker):
		_retry_at[marker.get_instance_id()] = now + minf(duration, RETRY_SECONDS)
	marker = null
	building = null


func _available(actor: Node2D, site: Node2D) -> bool:
	return is_instance_valid(site) and actor.defense.elapsed >= _retry_at.get(site.get_instance_id(), 0.0) \
			and (actor.escort == null or not actor.escort.site_is_unsafe(site))


func _neighbors(actor: Node2D, homes: Array[Node2D]) -> Array[Node2D]:
	# Only static landmarks. No occupancy, door state or distant enemies.
	var nearest: Array[Node2D] = []
	var distances: Array[float] = []
	for site in actor.defense.get_parent().shelter_buildings:
		if not site.is_in_group("civilian_shelter_points") or homes.has(site):
			continue
		var distance := actor.global_position.distance_squared_to(site.global_position)
		if distance > NEIGHBOR_RADIUS * NEIGHBOR_RADIUS or not _available(actor, site):
			continue
		var index := distances.bsearch(distance, false)
		if index < NEIGHBOR_LIMIT:
			nearest.insert(index, site)
			distances.insert(index, distance)
			if nearest.size() > NEIGHBOR_LIMIT:
				nearest.pop_back()
				distances.pop_back()
	return nearest


func choose(actor: Node2D, dangers: Array[Vector2], clearance: float) -> Vector2:
	marker = null
	building = null
	var homes: Array[Node2D] = []
	for site in [actor.private_shelter_marker(), actor.private_shelter_marker(true)]:
		if site != null and not homes.has(site):
			homes.append(site)
	var reserved: PackedVector2Array = actor.defense.reserved_safety_points(actor)
	for pass_index in 2:
		var sites := homes if pass_index == 0 else _neighbors(actor, homes)
		for site in sites:
			if not _available(actor, site):
				continue
			var house: InteractiveBuilding = actor.defense.get_parent().shelter_buildings.get(site)
			if not is_instance_valid(house):
				continue
			var point := _approach(actor, house, reserved, dangers, clearance)
			if point.is_finite():
				marker = site
				building = house
				actor.defense.claim_safety_point(actor, point)
				return point
	return Vector2.INF


func _approach(actor: Node2D, house: InteractiveBuilding, reserved: PackedVector2Array,
		dangers: Array[Vector2], clearance: float) -> Vector2:
	var entry := house.shelter_approach()
	if not entry.is_finite() or not _clear_door(house, entry, entry, dangers, clearance):
		return Vector2.INF
	var spacing: float = actor.defense.safety_spacing
	var nav: RID = actor.navigation_agent.get_navigation_map()
	for offset: Vector2 in STANDING_PLACES:
		var point := entry
		if not offset.is_zero_approx():
			point = house.layout.exterior(BuildingInterior.EXTERIOR_OFFSET + offset.y * spacing, offset.x * spacing)
			if point.distance_to(entry) > actor.threat_reaction.home_approach_radius:
				continue
			if not _clear_door(house, point, entry, dangers, clearance):
				continue
		var free := true
		for other in reserved:
			if point.distance_to(other) < spacing - 0.01:
				free = false
				break
		if not free:
			continue
		if actor.global_position.distance_to(point) <= actor.arrival_tolerance:
			return point
		var path: PackedVector2Array = actor._validated_path_to(point, nav)
		if path.is_empty():
			continue
		# A dangerous route rules out this entrance, even if a nearby place is free.
		return point if ROUTE.clear_path(actor.global_position, path, 0, dangers, clearance) else Vector2.INF
	return Vector2.INF


func _clear_door(house: InteractiveBuilding, point: Vector2, entry: Vector2,
		dangers: Array[Vector2], clearance: float) -> bool:
	var door := house.layout.exterior(0.0)
	for danger in dangers:
		if (Geometry2D.get_closest_point_to_segment(danger, entry, door).distance_to(danger) < clearance
				or (point != entry and Geometry2D.get_closest_point_to_segment(danger, point, entry).distance_to(danger) < clearance)):
			return false
	return true


func safe(actor: Node2D, point: Vector2, dangers: Array[Vector2], clearance: float) -> bool:
	if not is_instance_valid(building) or not _available(actor, marker):
		return false
	var entry := building.shelter_approach()
	if not entry.is_finite() or not _clear_door(building, point, entry, dangers, clearance):
		return false
	if actor.building_task == building or actor.global_position.distance_to(point) <= actor.arrival_tolerance:
		# Only at the entrance can the resident discover that it cannot be locked.
		return building.door_hp > 0.0
	var agent: NavigationAgent2D = actor.navigation_agent
	var path := agent.get_current_navigation_path()
	return not path.is_empty() and path[-1].distance_to(point) <= actor.arrival_tolerance \
			and ROUTE.clear_path(actor.global_position, path, agent.get_current_navigation_path_index(), dangers, clearance)
