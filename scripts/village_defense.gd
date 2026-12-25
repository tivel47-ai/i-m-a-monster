extends Node
## Mission-scoped clock and physical queries, never a shared tactical blackboard.
const CORPSE = preload("res://scripts/corpse_perception.gd")
const COMBAT_NOISE = preload("res://scripts/combat_noise.gd")
const VISION = preload("res://scripts/unit_vision.gd")
const GUARD = preload("res://scripts/guard_ai.gd")
const ESCORT = preload("res://scripts/civilian_escort.gd")
const PRIEST = preload("res://scripts/priest_ai.gd")
const SQUARE_BELL = preload("res://scripts/square_alarm_bell.gd")
signal priest_registered(ai: Node)

@export var bell_reach: float = 24.0
@export var bell_interaction_seconds: float = 1.0
@export var bell_path: NodePath
@export var safety_spacing: float = 24.0
@export var safety_radius: float = 75.0
var safety_reservations: Dictionary = {}
var has_guards: bool = false
var guard_posts: Array[Vector2] = []
var elapsed: float = 0.0
var alert: Node
var bell: Node2D
var square_bell: SQUARE_BELL
var organized: Node
var priest_ai: Node
var last_stand: Node
var _priests: Array[Node] = []
var guard_group_combat := false
var local_combat_assessment := false
var react_to_monster_hits := false
var local_escape_routes := false
var local_shelter_choice := false
var stable_civilian_flight := false
var combat_noise: COMBAT_NOISE
var observation_rng := RandomNumberGenerator.new()
var idle_rng := RandomNumberGenerator.new()

func initialize(residents: Array[Node], village_alert: Node) -> void:
	alert = village_alert
	guard_group_combat = get_parent().get_meta("guard_group_combat", false)
	local_combat_assessment = guard_group_combat and get_parent().get_meta("local_combat_assessment", false)
	react_to_monster_hits = get_parent().get_meta("react_to_monster_hits", false)
	local_escape_routes = get_parent().get_meta("local_escape_routes", false)
	local_shelter_choice = get_parent().get_meta("local_shelter_choice", false)
	stable_civilian_flight = local_escape_routes and local_shelter_choice and get_parent().get_meta("stable_civilian_flight", false)
	if get_parent().get_meta("local_combat_noise", false):
		combat_noise = COMBAT_NOISE.new()
	if not bell_path.is_empty(): bell = get_node_or_null(bell_path)
	if bell == null: bell = get_parent().get_node_or_null("VillagePointsOfInterest/Bell")
	if bell == null: bell = get_parent().get_node_or_null("PointsOfInterest/Bell")
	if bell == null: bell = get_parent().get_node_or_null("NavigationRegion2D/Solids/Bell")
	square_bell = bell as SQUARE_BELL
	for actor in residents:
		register_resident(actor)
	organized = get_node_or_null("OrganizedDefense")
	if organized == null:
		organized = preload("res://scripts/organized_defense.gd").new()
		organized.name = "OrganizedDefense"
		add_child(organized)
	organized.initialize(residents)
	for actor in residents:
		if actor.priest_routine != null:
			_register_priest(actor)

func uses_local_assessment() -> bool:
	return local_combat_assessment and (organized == null or not organized.active())

func register_resident(actor: Node) -> void:
	actor.defense = self
	if actor.unit_vision == null and guard_group_combat and (actor.guard_patrol != null or actor.priest_guard != null):
		actor.threat_detection.radius_multiplier = 1.15
	var perception = actor.get_node_or_null("CorpsePerception")
	if perception == null:
		perception = CORPSE.new()
		perception.name = "CorpsePerception"
		actor.add_child(perception)
	if actor.priest_guard == null:
		if actor.guard_patrol != null:
			has_guards = true
			var ai = actor.get_node_or_null("GuardAI")
			if ai == null:
				ai = GUARD.new()
				ai.name = "GuardAI"
				actor.add_child(ai)
			actor.guard_ai = ai
			var access = actor.guard_patrol._access()
			if access != null:
				var approach: PackedVector2Array = access.world_points()
				if not approach.is_empty() and not guard_posts.has(approach[-1]): guard_posts.append(approach[-1])
		else:
			var escort = actor.get_node_or_null("CivilianEscort")
			if escort == null:
				escort = ESCORT.new()
				escort.name = "CivilianEscort"
				actor.add_child(escort)
			actor.escort = escort
	if organized != null:
		organized.register_resident(actor)
		if actor.priest_routine != null:
			_register_priest(actor)


func _register_priest(actor: Node) -> void:
	var ai := actor.get_node_or_null("PriestAI")
	if ai == null:
		ai = PRIEST.new()
		ai.name = "PriestAI"
		actor.add_child(ai)
	actor.priest_ai = ai
	ai.initialize(actor, self)
	_priests.append(ai)
	ai.tree_exiting.connect(func(): _priests.erase(ai))
	if not is_instance_valid(priest_ai):
		priest_ai = ai
	priest_registered.emit(ai)

func report_exposure(priest: Node2D, carrier: Node2D) -> void:
	for guard in get_tree().get_nodes_in_group(&"priest_personal_guards"):
		if guard.priest == priest and guard.actor.defense == self:
			guard.receive_exposure(carrier)
	priest.local_warning.announce_exposure(carrier)

func _physics_process(delta: float) -> void:
	elapsed += delta
	for ai in _priests:
		ai.refresh(organized.residents)


func steadfast(actor: Node2D) -> bool:
	if is_instance_valid(last_stand) and last_stand.supports(actor):
		return true
	return is_instance_valid(priest_ai) and priest_ai.steadfast(actor)


func calming(actor: Node2D) -> float:
	return priest_ai.calming(actor) if is_instance_valid(priest_ai) else 0.0


func crossing_speed(actor: Node2D) -> float:
	return last_stand.crossing_speed(actor) if is_instance_valid(last_stand) else 1.0

func notice_conversion(resident: Node2D) -> void:
	if alert.level >= alert.Level.ALARM:
		return
	# Two opportunities per clip, with no polling of the population or hidden infections.
	var room = resident.interior_building
	var candidates: Array = room.residents if is_instance_valid(room) else nearby(resident, VISION.RESIDENT_RADIUS, 8, 1024)
	for witness in candidates:
		if (is_instance_valid(witness) and witness != resident and witness.is_in_group(&"civilian_warning_receivers")
				and witness.defense == self):
			witness.local_warning.notice_conversion(resident, observation_rng)


func nearby(actor: Node2D, radius: float, mask: int = 8, limit: int = 64) -> Array[Node2D]:
	var result: Array[Node2D] = []
	var shape = CircleShape2D.new()
	shape.radius = maxf(radius, 0.1)
	var query = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0, actor.global_position)
	query.collision_mask = mask
	query.exclude = [actor.get_rid()]
	for hit in actor.get_world_2d().direct_space_state.intersect_shape(query, limit):
		var body = hit.collider
		if body is Node2D and get_parent().is_ancestor_of(body) and not result.has(body): result.append(body)
	return result

func release_safety(actor: Node2D) -> void:
	safety_reservations.erase(actor.get_instance_id())

func reserved_safety_points(actor: Node2D) -> PackedVector2Array:
	# Movement reservations only, never enemy knowledge or an NPC command bus.
	var reserved = PackedVector2Array()
	for id in safety_reservations.keys():
		var entry: Dictionary = safety_reservations[id]
		var owner = entry.owner.get_ref()
		if not is_instance_valid(owner) or not owner.is_alive() or owner.escort == null or is_instance_valid(owner.escort.leader):
			safety_reservations.erase(id)
		elif id != actor.get_instance_id(): reserved.append(entry.point)
	return reserved

func claim_safety_point(actor: Node2D, point: Vector2) -> void:
	safety_reservations[actor.get_instance_id()] = {"owner": weakref(actor), "point": point}

func reserve_safety(actor: Node2D, marker: Node2D, random: RandomNumberGenerator, local: bool = false, local_radius: float = 40.0, marker_radius: float = INF, allowed: Callable = Callable(), area_center: Vector2 = Vector2.INF, area_radius: float = 0.0, area_spacing: float = 0.0) -> Vector2:
	var reserved := reserved_safety_points(actor)
	var zones: Array[Node] = []
	if not area_center.is_finite():
		for path in actor.activity_zone_paths:
			var zone = actor.get_node_or_null(path)
			if zone == null or not zone.allows_resident(actor): continue
			if zone.get_node_or_null(zone.location_path) == marker or zone.contains_world_point(marker.global_position): zones.append(zone)
	var separation := maxf(safety_spacing, area_spacing)
	for attempt in range(40):
		var point: Vector2
		if area_center.is_finite():
			var desired := area_center + Vector2.from_angle(random.randf() * TAU) * sqrt(random.randf()) * area_radius
			point = NavigationServer2D.map_get_closest_point(actor.navigation_agent.get_navigation_map(), desired)
			if point.distance_to(desired) > actor.arrival_tolerance or point.distance_to(area_center) > area_radius: continue
		elif not zones.is_empty():
			var zone = zones[attempt % zones.size()]
			var sample = zone.sample_local_destination(actor, local_radius, 10.0, Vector2.INF, reserved, random) if local else zone.sample_destination(actor, reserved, random, actor.arrival_tolerance + 1, actor.arrival_tolerance + 1)
			if sample.is_empty(): continue
			point = sample[0]
		else:
			var origin = actor.global_position if local else marker.global_position
			point = origin + Vector2.from_angle(random.randf() * TAU) * sqrt(random.randf()) * (local_radius if local else safety_radius)
			if local and (point.distance_to(marker.global_position) > safety_radius or point.distance_to(actor.global_position) < 10): continue
			var snapped = NavigationServer2D.map_get_closest_point(actor.navigation_agent.get_navigation_map(), point)
			if snapped.distance_to(point) > actor.arrival_tolerance: continue
			point = snapped
		if point.distance_to(marker.global_position) > marker_radius: continue
		var free = true
		for other in reserved:
			if point.distance_to(other) < separation: free = false
		if not free: continue
		if not (allowed.call(point) if allowed.is_valid() else reachable(actor, point)): continue
		claim_safety_point(actor, point)
		return point
	return Vector2.INF

func visible(actor: Node2D, other: Node2D, radius: float) -> bool:
	if not is_instance_valid(other) or actor.global_position.distance_to(other.global_position) > radius: return false
	var ray = PhysicsRayQueryParameters2D.create(actor.global_position, other.global_position, 1, [actor.get_rid()])
	return actor.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

func reachable(actor: Node2D, point: Vector2) -> bool:
	if not point.is_finite(): return false
	if actor.global_position.distance_to(point) <= actor.arrival_tolerance: return true
	return actor._is_destination_valid(point, actor.navigation_agent.get_navigation_map())


func combat_approach(actor: Node2D, enemy: Node2D, previous_goal := Vector2.INF) -> Vector2:
	if enemy.is_in_group("player_units") and not enemy.is_assaulting_building() and not actor.has_civilian_melee_weapon():
		return enemy.global_position
	var reach: float = maxf(actor.melee_reach() - actor.arrival_tolerance - 0.5, 1.0)
	if previous_goal.is_finite() and previous_goal.distance_to(enemy.global_position) <= reach:
		if _melee_line_clear(actor, previous_goal, enemy.global_position):
			return previous_goal
	var nav: RID = actor.navigation_agent.get_navigation_map()
	var direction := enemy.global_position.direction_to(actor.global_position)
	var best := Vector2.INF
	var distance := INF
	for angle in [0.0, -PI / 4, PI / 4, -PI / 2, PI / 2, -3 * PI / 4, 3 * PI / 4, PI]:
		var sample: Vector2 = enemy.global_position + direction.rotated(angle) * reach
		var point := NavigationServer2D.map_get_closest_point(nav, sample)
		var score := actor.global_position.distance_squared_to(point)
		if score >= distance or point.distance_to(enemy.global_position) > reach:
			continue
		if reachable(actor, point) and _melee_line_clear(actor, point, enemy.global_position):
			best = point
			distance = score
	return best


func _melee_line_clear(actor: Node2D, start: Vector2, end: Vector2) -> bool:
	var ray := PhysicsRayQueryParameters2D.create(start, end, 1, [actor.get_rid()])
	return actor.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

func sample_points(actor: Node2D, center: Vector2, radius: float, count: int = 3) -> PackedVector2Array:
	var candidates: Array[Dictionary] = []
	var nav: RID = actor.navigation_agent.get_navigation_map()
	for i in range(12):
		var desired = center + Vector2.from_angle(float(i) * TAU / 12.0) * radius * (0.55 if i % 2 else 1.0)
		var point = NavigationServer2D.map_get_closest_point(nav, desired)
		if point.distance_to(desired) > radius * 0.5 or not reachable(actor, point): continue
		# Prefer a useful view toward the area rather than points behind opaque walls.
		var ray = PhysicsRayQueryParameters2D.create(point, center, 1, [actor.get_rid()])
		var score = point.distance_to(actor.global_position)
		if not actor.get_world_2d().direct_space_state.intersect_ray(ray).is_empty(): score += radius * 2
		candidates.append({"point": point, "score": score, "index": i})
	candidates.sort_custom(func(a, b): return a.score < b.score if a.score != b.score else a.index < b.index)
	var points = PackedVector2Array()
	for candidate in candidates:
		var distinct = true
		for point in points:
			if point.distance_to(candidate.point) < radius * 0.45: distinct = false
		if distinct: points.append(candidate.point)
		if points.size() >= count: break
	return points

func ring(actor: Node2D) -> bool:
	if not can_process() or not is_instance_valid(bell) or not actor.is_available_for_infection() or actor.global_position.distance_to(bell.global_position) > bell_reach:
		return false
	if not bell_visible(actor): return false
	if not alert.activate_bell(actor): return false
	if is_instance_valid(square_bell): square_bell.strike(actor, alert.bell_audio)
	return true


func at_bell(actor: Node2D, legacy_point := Vector2.INF) -> bool:
	if not is_instance_valid(bell): return false
	if is_instance_valid(square_bell) and not square_bell.at_rope(actor): return false
	if bell_path.is_empty() and legacy_point.is_finite():
		return actor.global_position.distance_to(legacy_point) <= bell_reach
	return actor.global_position.distance_to(bell.global_position) <= bell_reach and bell_visible(actor)


func advance_bell_pull(actor: Node2D, delta: float, previous_elapsed: float) -> float:
	if not is_instance_valid(square_bell): return previous_elapsed + delta
	return square_bell.pull(actor, delta, bell_interaction_seconds)


func move_to_bell(actor: Node2D, point: Vector2, delta: float, mover: Callable, speed := -1.0) -> int:
	if is_instance_valid(square_bell) and square_bell.on_final_approach(actor):
		return square_bell.step_to_rope(actor, delta)
	return mover.call(point, delta, speed)


func operating_bell(actor: Node2D) -> bool:
	return is_instance_valid(square_bell) and square_bell.is_operating(actor)

func bell_visible(actor: Node2D) -> bool:
	return _bell_visible_from(actor, actor.global_position)

func _bell_visible_from(actor: Node2D, point: Vector2) -> bool:
	if not is_instance_valid(bell): return false
	var excluded: Array[RID] = [actor.get_rid()]
	if bell is CollisionObject2D: excluded.append(bell.get_rid())
	var ray = PhysicsRayQueryParameters2D.create(point, bell.global_position, 1, excluded)
	return actor.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

func alarm_point(actor: Node2D) -> Vector2:
	if not is_instance_valid(bell): return Vector2.INF
	if is_instance_valid(square_bell):
		var stance := square_bell.approach_position()
		if stance.distance_to(bell.global_position) > bell_reach or not _bell_visible_from(actor, stance):
			return Vector2.INF
		var point := square_bell.navigation_entry()
		if actor.has_destination and actor.destination.is_equal_approx(point): return point
		return point if reachable(actor, point) else Vector2.INF
	if not bell_path.is_empty():
		if actor.global_position.distance_to(bell.global_position) <= bell_reach and bell_visible(actor):
			return actor.global_position
		var radius: float = bell_reach - actor.arrival_tolerance
		for point in sample_points(actor, bell.global_position, radius, 12):
			if point.distance_to(bell.global_position) <= radius and _bell_visible_from(actor, point):
				return point
		return Vector2.INF
	if reachable(actor, bell.global_position): return bell.global_position
	for point in sample_points(actor, bell.global_position, bell_reach, 8):
		if point.distance_to(bell.global_position) <= bell_reach: return point
	return Vector2.INF

func broadcast(sender: Node2D, message: Dictionary, radius: float) -> void:
	broadcast_reports(sender, [message], radius)

func broadcast_reports(sender: Node2D, messages: Array[Dictionary], radius: float) -> void:
	if not can_process() or not sender.is_alive() or not sender.local_warning.communication_enabled: return
	# No recursive delivery: recipients only store, relay on their next decision tick.
	var recipients := nearby(sender, radius)
	for message in messages:
		for other in recipients:
			if not other.is_alive(): continue
			if other.guard_ai != null: other.guard_ai.receive_message(message, sender)
			elif other.escort != null: other.escort.receive_message(message, sender)

func mobilize_civilians() -> void:
	# Compatibility hook: equipment is only granted at physical church arrival.
	if organized == null or not organized.active(): return
	for actor in get_parent().villagers:
		if is_instance_valid(actor) and organized.members.has(actor.get_instance_id()) and actor.escort != null and actor.is_available_for_infection() and actor.escort.can_recruit():
			actor.escort.arm_on_arrival()
