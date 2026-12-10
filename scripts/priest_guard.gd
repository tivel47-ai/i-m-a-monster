extends Node
## Dedicated protectors: never registered as report recipients or civilian recruits.
const ROUTES = preload("res://scripts/priest_guard_routes.gd")

enum State { PATROL, JOINING, ESCORT, CHURCH_DEFENSE }
@export var priest_path: NodePath = NodePath("../../Priest30")
@export var patrol_points: PackedVector2Array = []
@export var territory: PackedVector2Array = PackedVector2Array([Vector2(1300,180),Vector2(1515,180),Vector2(1515,65),Vector2(2050,65),Vector2(2080,455),Vector2(1605,490),Vector2(1605,690),Vector2(1320,650)])
@export var church_position: Vector2 = Vector2(1420,557)
@export var slot: int = 0
@export var tactical_speed: float = 65.0
@export var exposure_pursuit_speed: float = 105.0
@export var protection_radius: float = 75.0
@export var priest_threat_radius: float = 110.0
@export var joining_distance: float = 55.0
var state: State = State.PATROL
var permanent: bool = false
var joined: bool = false
var patrol_index: int = 0
var movement_goal: Vector2 = Vector2.INF
var recognized: Array[Node2D] = []
var _exposure_sightings: Dictionary[int, Dictionary] = {}
var escort_heading: Vector2 = Vector2.UP
@onready var actor = get_parent()
@onready var priest = get_node_or_null(priest_path)

func _ready() -> void:
	add_to_group(&"priest_personal_guards")
	tactical_speed = actor.tactical_move_speed(tactical_speed)
	exposure_pursuit_speed = actor.running_move_speed(exposure_pursuit_speed)
	if patrol_points.is_empty():
		var map := get_node_or_null("../../..") as Node2D
		if map != null: patrol_points = ROUTES.route_for(map, slot)
	actor.threat_recognized.connect(observe)
	actor.encounter_started.connect(observe)
	actor.died.connect(func(_body): leave_group())
	actor.converted.connect(func(_body): leave_group())

func observe(enemy: Node2D) -> void:
	permanent = true
	if is_instance_valid(enemy) and not recognized.has(enemy): recognized.append(enemy)

func observe_corpse() -> void:
	permanent = true

func receive_exposure(carrier: Node2D) -> void:
	if not actor.is_alive() or not actor.threat_detection.learn_exposure(carrier): return
	_remember_exposure_sighting(carrier)

func _remember_exposure_sighting(carrier: Node2D) -> void:
	_exposure_sightings[carrier.get_instance_id()] = {"point": carrier.global_position,
		"expires": actor.defense.elapsed + actor.local_warning.report_duration}

func priest_alive() -> bool:
	return is_instance_valid(priest) and priest.is_alive()

func inside_territory(point: Vector2) -> bool:
	if is_instance_valid(priest) and priest.priest_routine != null:
		for path in priest.priest_routine.chapel_zone_paths + priest.priest_routine.cemetery_zone_paths:
			var zone = priest.priest_routine.get_node_or_null(path)
			if zone != null and zone.contains_world_point(point): return true
	return Geometry2D.is_point_in_polygon(point, territory)

func leave_group() -> void:
	joined = false
	if is_instance_valid(priest) and priest.priest_routine != null:
		priest.priest_routine.protectors.erase(actor)

func join_group() -> void:
	joined = true
	if priest.priest_routine != null and not priest.priest_routine.protectors.has(actor):
		priest.priest_routine.protectors.append(actor)

func halt() -> void:
	actor._stop_movement()
	movement_goal = Vector2.INF

func move_to(point: Vector2, speed: float, delta: float) -> int:
	if not actor.has_destination or movement_goal.distance_to(point) > 8.0:
		if not actor.defense.reachable(actor, point):
			halt()
			return actor.NavigationResult.FAILED
		actor._stop_movement()
		actor._set_peaceful_destination(point)
		movement_goal = point
	var result = actor._advance_navigation(movement_goal, speed, delta)
	if result != actor.NavigationResult.MOVING: halt()
	return result

func update_ai(delta: float) -> bool:
	if not actor.is_alive() or actor.infection_state == actor.InfectionState.TRANSFORMING:
		leave_group()
		return false
	if NavigationServer2D.map_get_iteration_id(actor.navigation_agent.get_navigation_map()) == 0: return true
	if actor.defense.alert.level >= actor.defense.alert.Level.ALARM: permanent = true
	var organized = actor.defense.organized
	var defending = organized != null and organized.active()
	if defending:
		organized.check_arrival(actor)
		church_position = organized.center
	var last_stand: Node = actor.defense.last_stand
	var guarding_door: bool = is_instance_valid(last_stand) and last_stand.church_posts_active
	var alive := priest_alive()
	var outside := alive and not is_instance_valid(priest.interior_building)
	var exposure_radius: float = priest.unit_vision.radius if outside and not guarding_door and priest.unit_vision != null else 0.0
	var anchor: Vector2 = priest.global_position if outside else church_position
	if guarding_door:
		anchor = last_stand.church.layout.exterior()
		if defending: organized.release_place(actor)
	var previous_state := state
	if guarding_door or not outside:
		leave_group()
		permanent = true
		state = State.CHURCH_DEFENSE
	elif permanent or not inside_territory(priest.global_position):
		if actor.global_position.distance_to(anchor) <= joining_distance: join_group()
		state = State.ESCORT if joined else State.JOINING
	else:
		leave_group()
		state = State.PATROL
	if state != previous_state:
		halt()
		if state == State.PATROL and not patrol_points.is_empty():
			patrol_index = 0
			for i in range(1, patrol_points.size()):
				if actor.global_position.distance_squared_to(patrol_points[i]) < actor.global_position.distance_squared_to(patrol_points[patrol_index]):
					patrol_index = i
	# Retain only live, personally recognized targets still in sight.
	recognized = recognized.filter(func(enemy): return is_instance_valid(enemy) and actor.threat_detection._is_visible_target(enemy))
	for carrier in actor.threat_detection.known_exposed_threats():
		if not actor.threat_detection.detection_enabled or not actor.threat_detection._is_visible_target(carrier): continue
		if not recognized.has(carrier): recognized.append(carrier)
		_remember_exposure_sighting(carrier)
	for enemy in actor.encounter_participants.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_alive() or actor.global_position.distance_to(enemy.global_position) > actor.MONSTER_CONTACT_DISTANCE + actor.arrival_tolerance:
			actor.leave_encounter(enemy)
	if actor.is_in_collision():
		if defending: organized.controller(actor).immediate_until = actor.defense.elapsed + organized.decision_interval * 2.0
		_maintain_melee(anchor, exposure_radius, delta)
		return true
	var target: Node2D = null
	for enemy in recognized:
		if actor.global_position.distance_to(enemy.global_position) <= actor.melee_reach():
			actor.try_melee_contact(enemy)
			if actor.is_in_collision():
				_maintain_melee(anchor, exposure_radius, delta)
				return true
		var pursuit_radius: float = priest_threat_radius
		var pursuing_exposure: bool = exposure_radius > 0.0 and actor.threat_detection.knows_exposure(enemy)
		if pursuing_exposure: pursuit_radius = exposure_radius
		if (joined or state == State.CHURCH_DEFENSE or pursuing_exposure) and enemy.global_position.distance_to(anchor) <= pursuit_radius \
			and (pursuing_exposure or actor.global_position.distance_to(anchor) <= pursuit_radius + actor.arrival_tolerance):
			if target == null or enemy.global_position.distance_to(anchor) < target.global_position.distance_to(anchor): target = enemy
	if target != null:
		if defending:
			var behavior = organized.controller(actor)
			behavior.target = target
			if behavior.shoot(target): return true
		var pursuing_exposure: bool = exposure_radius > 0.0 and actor.threat_detection.knows_exposure(target)
		var local_route: bool = actor._uses_local_melee_route(target)
		var speed := tactical_speed
		if pursuing_exposure and target.velocity.length_squared() > 4.0:
			speed = maxf(tactical_speed, exposure_pursuit_speed)
			if local_route and _step_toward_carrier(target, delta): return true
		if local_route:
			var leash := exposure_radius if pursuing_exposure else priest_threat_radius
			if not actor._advance_melee_route(target, speed, delta, anchor, leash):
				halt()
			return true
		var approach: Vector2 = actor.defense.combat_approach(actor, target)
		if approach.is_finite():
			move_to(approach, speed, delta)
			return true
	var last_seen := _last_exposure_sighting(anchor, priest.unit_vision.radius if outside and priest.unit_vision != null else priest_threat_radius)
	if not guarding_door and last_seen.is_finite():
		if move_to(last_seen, tactical_speed, delta) == actor.NavigationResult.MOVING: return true
	if state == State.PATROL:
		if patrol_points.is_empty():
			halt()
		elif move_to(patrol_points[patrol_index], actor.move_speed, delta) == actor.NavigationResult.ARRIVED:
			patrol_index = (patrol_index + 1) % patrol_points.size()
		return true
	if guarding_door:
		var post: Vector2 = last_stand.door_post(slot)
		if actor.global_position.distance_to(post) <= actor.arrival_tolerance:
			halt()
		elif post.is_finite():
			move_to(post, tactical_speed, delta)
		return true
	# Trail the actual travel direction; fixed southern slots would block a
	# southbound priest and repeatedly invalidate his normal navigation.
	if outside and priest.velocity.length_squared() > 4.0:
		escort_heading = priest.velocity.normalized()
	var offset := -escort_heading * 32.0 + escort_heading.orthogonal() * (-22 if slot == 0 else 22)
	if not outside: offset = Vector2(-22 if slot == 0 else 22,22)
	var goal: Vector2 = anchor + offset
	if defending and organized.arrived(actor) and (not alive or organized.arrived(priest)):
		var place: Vector2 = organized.position_for(actor, anchor, protection_radius * 0.8)
		if place.is_finite(): goal = place
	var nav: RID = actor.navigation_agent.get_navigation_map()
	goal = NavigationServer2D.map_get_closest_point(nav, goal)
	if not actor.defense.reachable(actor, goal): goal = anchor
	if actor.global_position.distance_to(goal) <= 10.0:
		halt()
	else:
		move_to(goal, tactical_speed, delta)
	return true

func _maintain_melee(anchor: Vector2, exposure_radius: float, delta: float) -> void:
	# Keep the existing attack timer running while closing space on a fleeing carrier.
	if exposure_radius > 0.0 and actor.encounter_participants.size() == 1:
		var carrier: Node2D = actor.encounter_participants[0]
		if actor.threat_detection.knows_exposure(carrier) and carrier.velocity.length_squared() > 4.0 \
			and carrier.global_position.distance_to(anchor) <= exposure_radius and _step_toward_carrier(carrier, delta):
			return
	halt()


func _step_toward_carrier(carrier: Node2D, delta: float) -> bool:
	if delta <= 0.0 or not actor.civilian_attack_line_clear(carrier): return false
	var offset: Vector2 = carrier.global_position - actor.global_position
	var follow_distance: float = actor.melee_reach() - actor.arrival_tolerance
	var speed: float = maxf(tactical_speed, exposure_pursuit_speed) * actor.barricade_speed_factor()
	var step := offset.limit_length(clampf(offset.length() - follow_distance, 0.0, speed * delta))
	if step.is_zero_approx() or actor.test_move(actor.global_transform, step): return false
	halt()
	actor.velocity = step / delta
	actor.move_and_slide()
	return true


func _last_exposure_sighting(anchor: Vector2, leash: float) -> Vector2:
	var closest := Vector2.INF
	for id in _exposure_sightings.keys():
		var report := _exposure_sightings[id]
		var point: Vector2 = report.point
		if actor.defense.elapsed >= report.expires or actor.global_position.distance_to(point) <= actor.arrival_tolerance:
			_exposure_sightings.erase(id)
		elif point.distance_to(anchor) <= leash and actor.global_position.distance_to(point) < actor.global_position.distance_to(closest):
			closest = point
	return closest
