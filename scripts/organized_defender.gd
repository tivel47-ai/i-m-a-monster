extends RefCounted
## Per-resident decisions. All opponents and helpers come from personal, local perception.
const RESIDENT_BODY_LAYER := 4
var formation: Node
var actor: Node2D
var enemies: Array[Node2D] = []
var allies: Array[Node2D] = []
var seen_since: Dictionary = {}
var failed: Dictionary = {}
var blocked_targets: Dictionary = {}
var goal: Vector2 = Vector2.INF
var travel_goal: Vector2 = Vector2.INF
var target: Node2D
var mode: String = "travel"
var immediate_until: float = 0.0
var next_decision: float = 0.0
var next_position_retry := 0.0
var next_plan: float = 0.0
var crossbow_return_allowed := false
var help_sector: int = -1
var transfer_sector: int = -1
var help_origin: Vector2 = Vector2.INF
var dash_until: float = 0.0
var started: bool = false
var regroup_until: float = 0.0
var next_gap_check: float = 0.0
var journey_target: Vector2 = Vector2.INF
var journey_best: float = INF
var journey_progress_at: float = 0.0
var route_history: Array[Vector2] = []
var post_retry := 0.0
var post_target := Vector2.INF
var post_best_distance := INF
var post_progress_at := 0.0
var post_crossing := false
var escort_route_retry := 0.0

func _init(owner: Node, resident: Node2D) -> void:
	formation = owner
	actor = resident

func now() -> float:
	return formation.service.elapsed

func activate() -> void:
	if started or not formation.eligible(actor) or actor.threat_reaction.exposure_retreat: return
	started = true
	if is_instance_valid(formation.service.last_stand):
		next_decision = now() + formation.decision_interval * float(actor.get_instance_id() % 23) / 23.0
	actor.threat_reaction.cancel_response()
	actor.threat_reaction.seeking_home = false
	actor.threat_reaction.sheltered_at_home = false
	if not actor.is_in_collision(): actor._stop_movement()
	if actor.escort != null:
		actor.escort.cancel_rare_bell()
		actor.escort.reporter.cancel()
		if is_instance_valid(actor.escort.leader): actor.escort.mode = actor.escort.Mode.FOLLOWING
	if actor.guard_ai != null:
		actor.guard_ai.suspend()
		actor.guard_ai.mobilizing = false
		actor.guard_ai.mobilization_goal = Vector2.INF

func failed_point(point: Vector2) -> bool:
	for key in failed:
		if now() < float(failed[key]) and point.distance_to(key) < formation.spacing * 0.7: return true
	return false

func remember_failure(point: Vector2) -> void:
	failed[point] = now() + formation.failed_route_memory
	travel_goal = Vector2.INF
	goal = Vector2.INF
	next_plan = now() + formation.decision_interval
	if transfer_sector < 0 and mode not in ["combat", "assist", "local_rescue"]: formation.release_place(actor)

func sense() -> void:
	enemies.clear()
	allies.clear()
	if not actor.threat_detection.detection_enabled: return
	var present: Dictionary = {}
	var candidates: Array[Node2D] = formation.service.nearby(actor, actor.threat_detection.detection_radius, 2 | 8)
	for carrier in actor.threat_detection.known_exposed_threats():
		if not candidates.has(carrier): candidates.append(carrier)
	for other in candidates:
		if actor.threat_detection.knows_exposure(other):
			if actor.threat_detection._is_visible_target(other): enemies.append(other)
		elif other.is_in_group("player_units"):
			if not actor.threat_detection._is_visible_target(other): continue
			var id = other.get_instance_id()
			present[id] = true
			if not seen_since.has(id): seen_since[id] = now() + actor.threat_detection.recognition_delay_max
			var contact = actor.global_position.distance_to(other.global_position) <= other.INFECTION_DISTANCE
			var known = contact or other == actor.get_recognized_threat() or actor.encounter_participants.has(other)
			if actor.guard_ai != null:
				known = known or actor.guard_ai.visible_enemies.has(other) or remembers_crossbow_threat(other)
			if known or now() >= float(seen_since[id]): enemies.append(other)
			elif formation.arrived(actor) and actor.global_position.distance_to(other.global_position) <= formation.intercept_distance:
				enemies.append(other)
	for other in candidates:
		if not actor.threat_detection.knows_exposure(other) and formation.eligible(other) and formation.service.visible(actor, other, actor.threat_detection.detection_radius):
			allies.append(other)
	for id in seen_since.keys():
		if not present.has(id): seen_since.erase(id)
	for point in failed.keys():
		if now() >= float(failed[point]): failed.erase(point)
	for id in blocked_targets.keys():
		if now() >= float(blocked_targets[id]): blocked_targets.erase(id)
	# Witnessing an attack on a nearby ally is immediate local evidence.
	for ally in allies:
		if actor.global_position.distance_to(ally.global_position) > formation.intercept_distance: continue
		for enemy in ally.encounter_participants:
			if not is_instance_valid(enemy) or enemies.has(enemy): continue
			if present.has(enemy.get_instance_id()): enemies.append(enemy)
	for enemy in enemies:
		if actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance:
			immediate_until = now() + formation.decision_interval * 2.0

func halt() -> void:
	if actor.has_destination or not actor.velocity.is_zero_approx(): actor._stop_movement()
	goal = Vector2.INF

func move_to(point: Vector2, delta: float, fast: bool = false, remember_unreachable: bool = true) -> int:
	if not point.is_finite():
		halt()
		return actor.NavigationResult.FAILED
	if actor.global_position.distance_to(point) <= actor.arrival_tolerance:
		halt()
		return actor.NavigationResult.ARRIVED
	if not actor.has_destination or not goal.is_finite() or goal.distance_to(point) > 8.0:
		if not formation.service.reachable(actor, point):
			if remember_unreachable: remember_failure(point)
			halt()
			return actor.NavigationResult.FAILED
		actor._stop_movement()
		actor._set_peaceful_destination(point)
		goal = point
	var result = actor._advance_navigation(goal, movement_speed(fast), delta)
	if result == actor.NavigationResult.FAILED:
		if remember_unreachable: remember_failure(goal)
		halt()
	elif result == actor.NavigationResult.ARRIVED: halt()
	return result

func movement_speed(fast: bool) -> float:
	var speed = actor.tactical_move_speed(actor.move_speed)
	if actor.escort != null: speed = actor.escort.movement_speed
	if actor.guard_ai != null:
		speed = actor.guard_ai.tactical_speed
		for follower in actor.guard_ai.followers:
			if is_instance_valid(follower): speed = minf(speed, follower.movement_speed * actor.guard_ai.escort_speed_factor)
	if fast and actor.guard_ai == null: speed = maxf(speed, actor.threat_reaction.fleeing_speed)
	return speed

func home() -> Vector2:
	return formation.places.get(actor.get_instance_id(), actor.global_position)

func own_sector_coverage() -> int:
	var count = 1
	for ally in allies:
		if not formation.arrived(ally) or formation.central_role(ally): continue
		var peer = formation.controller(ally)
		if peer == null or peer.help_sector >= 0 or ally.is_in_collision(): continue
		if formation.sector(peer.home()) == formation.sector(home()) and ally.global_position.distance_to(peer.home()) <= formation.spacing: count += 1
	return count

func assistance_sector() -> int:
	var own = formation.sector(home())
	var counts = [0, 0, 0]
	for enemy in enemies:
		if not formation.inside(enemy.global_position, formation.intercept_distance): continue
		if home().distance_to(enemy.global_position) > formation.assistance_distance: continue
		counts[formation.sector(enemy.global_position)] += 1
	if counts[own] > 0:
		help_sector = -1
		return own
	if own_sector_coverage() <= 1:
		help_sector = -1
		return own
	var best = own
	for sector in range(3):
		if absi(sector - own) <= 1 and counts[sector] > counts[best]: best = sector
	if help_sector >= 0 and counts[help_sector] > 0 and counts[best] < counts[help_sector] + formation.assistance_switch_margin:
		return help_sector
	help_sector = best if best != own else -1
	return best

func combat_limit() -> float:
	var limit: float = formation.assistance_distance if transfer_sector >= 0 or help_sector >= 0 else formation.intercept_distance
	return actor.guard_pursuit_limit(limit)

func can_leave_for_reinforcement(destination_sector: int) -> bool:
	for enemy in enemies:
		if (
			formation.sector(enemy.global_position) != destination_sector
			or actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance
		):
			return false
	return true

func target_load(enemy: Node2D) -> int:
	var count = 0
	for ally in allies:
		var peer = formation.controller(ally)
		if ally.encounter_participants.has(enemy) or (peer != null and not peer.ranged() and peer.target == enemy): count += 1
	return count

func supports_companion(enemy: Node2D) -> bool:
	for ally in allies:
		if ally.encounter_participants.has(enemy) and ally.global_position.distance_to(actor.global_position) <= formation.intercept_distance:
			return true
	return false

func choose_target(defending: bool) -> Node2D:
	var best: Node2D
	var value = INF
	var chosen_sector = transfer_sector if transfer_sector >= 0 else (assistance_sector() if defending else -1)
	for enemy in enemies:
		var distance = actor.global_position.distance_to(enemy.global_position)
		if failed_point(enemy.global_position) or blocked_targets.has(enemy.get_instance_id()): continue
		var firing = ranged() and distance <= actor.defense_weapon_range
		if transfer_sector >= 0 and ranged() and not firing: continue
		var load := target_load(enemy)
		var supporting := supports_companion(enemy)
		if defending:
			var limit := combat_limit()
			if not firing and (distance > limit or home().distance_to(enemy.global_position) > limit): continue
			if not firing and formation.sector(enemy.global_position) != chosen_sector:
				# A fight beside this post is local defense even across a sector edge.
				var support_limit: float = limit if transfer_sector >= 0 else formation.intercept_distance
				if not supporting or home().distance_to(enemy.global_position) > support_limit: continue
		else:
			if distance > formation.intercept_distance or not supporting: continue
		var depth := enemy.global_position.distance_to(formation.center)
		if not formation.inside(enemy.global_position): depth += formation.spacing
		var score = depth + distance * 0.5 + load * formation.spacing
		if supporting: score -= formation.intercept_distance + actor.guard_support_priority()
		if score < value:
			best = enemy
			value = score
	return best

func ranged() -> bool:
	return actor.defense_ranged_weapon and (actor.guard_ai != null or actor.priest_guard != null or actor.has_civilian_ranged_weapon())

func shoot(enemy: Node2D) -> bool:
	if not ranged() or not actor.threat_detection._is_visible_target(enemy): return false
	if actor.global_position.distance_to(enemy.global_position) > actor.defense_weapon_range: return false
	if actor.has_destination or not actor.velocity.is_zero_approx():
		halt()
		return true
	return actor.try_fire_defense_bolt(enemy)


func crossbow_in_sector(point: Vector2, post: Vector2) -> bool:
	return (point.distance_to(post) <= formation.intercept_distance
		and formation.inside(point) and formation.sector(point) == formation.sector(post))


func _retreat_from_contact(delta: float, decision: bool) -> bool:
	if actor.guard_ai == null or actor.guard_ai.crossbow == null: return false
	actor.guard_ai.crossbow.note_contact(now())
	if (formation.arrived(actor) and transfer_sector < 0 and formation.places.has(actor.get_instance_id())
		and defend_crossbow_post(home(), delta, decision)):
		return true
	actor.guard_ai.crossbow.interrupt()
	return false


func defend_crossbow_post(post: Vector2, delta: float, decision: bool) -> bool:
	var crossbow: RefCounted = actor.guard_ai.crossbow
	var sector: int = formation.sector(post)
	var allowed := crossbow_in_sector.bind(post)
	var threat_in_sector := func(point: Vector2) -> bool:
		return formation.sector(point) == sector
	var protectors: Array[Node2D] = []
	if decision and not enemies.is_empty():
		# Use the nearby physics set, not the list of every defender.
		for ally in formation.service.nearby(actor, crossbow.TUNING.protection_radius):
			var peer = formation.controller(ally)
			if peer != null and formation.arrived(ally) and peer.transfer_sector < 0 and formation.sector(peer.home()) == sector:
				protectors.append(ally)
	if crossbow.step(now(), delta, enemies, protectors, [&"defense", post], allowed, move_to.bind(true, false), halt,
			formation.decision_interval, decision, threat_in_sector):
		mode = "combat"
		target = null
		if not crossbow.goal.is_finite(): next_decision = now()
		return true
	if actor.is_in_collision(): return false
	if decision and enemies.is_empty():
		crossbow.end_if_quiet(now(), post)
	if crossbow.hold_position.is_finite() and not allowed.call(actor.global_position):
		crossbow.hold_position = Vector2.INF
	var at_post: bool = actor.global_position.distance_to(post) <= actor.arrival_tolerance
	if not at_post and crossbow.hold_position.is_finite():
		if decision:
			crossbow_return_allowed = crossbow.can_recover(post, now(), enemies, allowed)
		if crossbow_return_allowed:
			mode = "return"
			crossbow_return_allowed = move_to(post, delta, true, false) != actor.NavigationResult.FAILED
			return true
	if at_post or crossbow.hold_position.is_finite():
		if decision: target = choose_fortified_target(post)
		if fortified_target_in_range(target, post) and shoot(target):
			mode = "combat"
			return true
	if not at_post and crossbow.hold_position.is_finite():
		halt()
		return true
	if at_post:
		crossbow.hold_position = Vector2.INF
		crossbow_return_allowed = false
	return false

func approach_point(enemy: Node2D) -> Vector2:
	var limit := combat_limit()
	if enemy.is_in_group("player_units") and enemy.is_assaulting_building():
		var approach: Vector2 = formation.service.combat_approach(actor, enemy, goal)
		if not approach.is_finite() or failed_point(approach) or (formation.arrived(actor) and approach.distance_to(home()) > limit):
			return Vector2.INF
		return approach
	var direction := enemy.global_position.direction_to(actor.global_position)
	var reach: float = actor.melee_reach() - actor.arrival_tolerance - 1.0
	var best := Vector2.INF
	var best_score := INF
	for angle in [0.0, -PI / 3, PI / 3, -2 * PI / 3, 2 * PI / 3]:
		var point: Vector2 = enemy.global_position + direction.rotated(angle) * reach
		if formation.arrived(actor) and is_instance_valid(formation.service.last_stand) and not formation.inside(point): continue
		if formation.arrived(actor) and point.distance_to(home()) > limit: continue
		if failed_point(point) or not formation.service.reachable(actor, point): continue
		var score := actor.global_position.distance_to(point)
		for ally in allies:
			score += maxf(formation.spacing - point.distance_to(ally.global_position), 0.0) * 3.0
		if score < best_score:
			best = point
			best_score = score
	return best

func engage(enemy: Node2D, delta: float) -> bool:
	if actor.threat_detection.knows_exposure(enemy) and not (ranged() or actor.has_civilian_melee_weapon() or actor.guard_ai != null or actor.priest_guard != null):
		return false
	target = enemy
	mode = "assist" if help_sector >= 0 else "combat"
	if actor.has_civilian_ranged_weapon() and formation.arrived(actor):
		var post := home()
		if not post.is_finite() or not crossbow_in_sector(actor.global_position, post):
			return false
		var allowed := crossbow_in_sector.bind(post)
		return actor.escort.support_ranged(enemy, delta, allowed)
	if shoot(enemy): return true
	if ranged() and formation.arrived(actor):
		target = null
		halt() # A moving target cannot pull a ranged defender out of its position.
		return false
	var uses_civilian_contact: bool = actor.has_civilian_melee_weapon() or actor.threat_detection.knows_exposure(enemy)
	var in_contact: bool = (actor.try_melee_contact(enemy) if uses_civilian_contact
		else actor.global_position.distance_to(enemy.global_position) <= actor.MONSTER_CONTACT_DISTANCE)
	if in_contact:
		if not uses_civilian_contact: enemy.engage_defender(actor)
		halt()
	elif actor._uses_local_melee_route(enemy):
		var defending: bool = formation.arrived(actor)
		if not actor._advance_melee_route(enemy, movement_speed(defending), delta, home() if defending else Vector2.INF, combat_limit()):
			blocked_targets[enemy.get_instance_id()] = now() + formation.decision_interval * 2.0
			target = null
			return false
	else:
		var approach := goal
		if not approach.is_finite() or approach.distance_to(enemy.global_position) > actor.melee_reach() - actor.arrival_tolerance:
			approach = approach_point(enemy)
		if move_to(approach, delta, formation.arrived(actor)) == actor.NavigationResult.FAILED:
			failed[enemy.global_position] = now() + formation.decision_interval
			help_sector = -1
			target = null
			return false
	return true

func inspect_break_in(delta: float) -> bool:
	if actor.guard_ai == null or not enemies.is_empty():
		return false
	var guard_ai = actor.guard_ai
	var anchor := home()
	for task in guard_ai.memory.tasks.duplicate():
		if task.report.get("kind", "") != &"break_in" or task.point.distance_to(anchor) > formation.intercept_distance:
			continue
		if not safe_path(task.point):
			continue
		mode = "inspect_break_in"
		var result := move_to(task.point, delta)
		if result == actor.NavigationResult.FAILED:
			guard_ai.memory.finish(task, "infeasible", "entrance unreachable")
		elif result == actor.NavigationResult.ARRIVED:
			task.progress += delta
			if task.progress >= guard_ai.observation_seconds:
				guard_ai.memory.finish(task, "completed", "entrance inspected")
		return true
	return false


func safe_path(point: Vector2) -> bool:
	var path = actor._validated_path_to(point, actor.navigation_agent.get_navigation_map())
	if path.is_empty(): return actor.global_position.distance_to(point) <= actor.arrival_tolerance
	var previous = actor.global_position
	for waypoint in path:
		for enemy in enemies:
			var closest = Geometry2D.get_closest_point_to_segment(enemy.global_position, previous, waypoint)
			var clearance = maxf(actor.MONSTER_CONTACT_DISTANCE + actor.navigation_agent.radius, actor.threat_reaction.threat_clearance)
			# A trapped actor may move AWAY from an adjacent threat, never through it.
			if closest.distance_to(enemy.global_position) < clearance and waypoint.distance_to(enemy.global_position) <= previous.distance_to(enemy.global_position) + 1.0: return false
		previous = waypoint
	return true

func move_in_formation(point: Vector2, delta: float, tolerance := 1.0, gathering := false) -> int:
	var origin: Vector2 = actor.global_position
	var distance := origin.distance_to(point)
	if point != post_target:
		post_target = point
		post_best_distance = INF
		post_crossing = false
		post_retry = 0.0
	if now() < post_retry: return actor.NavigationResult.MOVING
	if distance < post_best_distance - 2.0:
		post_best_distance = distance
		post_progress_at = now()
	if distance <= tolerance:
		post_best_distance = INF
		post_crossing = false
		halt()
		return actor.NavigationResult.ARRIVED
	if formation.inside(origin, formation.post_spacing()):
		# The actual body fits in some gaps that circular avoidance cannot use.
		if not actor.test_move(actor.global_transform, point - origin):
			step_to_post(point, delta)
			return actor.NavigationResult.MOVING
		if (post_crossing or now() - post_progress_at >= formation.decision_interval * 4.0) and pass_friendly_line(point, delta, gathering):
			post_crossing = true
			return actor.NavigationResult.MOVING
	var result := move_to(point, delta, false, false)
	if result == actor.NavigationResult.FAILED:
		post_retry = now() + formation.decision_interval
	return result

func pass_friendly_line(point: Vector2, delta: float, gathering: bool) -> bool:
	# In a settled friendly line a free post may be isolated by the other
	# ranks. Yield friendly body blocking only for this step to a free post.
	var mask: int = actor.collision_mask
	if not gathering:
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = actor.get_node("CollisionShape2D").shape
		query.collision_mask = mask
		query.exclude = [actor.get_rid()]
		query.transform = Transform2D(actor.global_rotation, point)
		if not actor.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty(): return false
	actor.set_collision_mask_value(RESIDENT_BODY_LAYER, false)
	var clear: bool = not actor.test_move(actor.global_transform, point - actor.global_position)
	if clear: step_to_post(point, delta)
	actor.collision_mask = mask
	return clear

func step_to_post(point: Vector2, delta: float) -> void:
	if actor.has_destination: halt()
	var motion: Vector2 = (point - actor.global_position).limit_length(movement_speed(false) * actor.barricade_speed_factor() * delta)
	actor.velocity = motion / delta
	actor.move_and_collide(motion)

func travel(destination: Vector2, delta: float) -> void:
	mode = "travel"
	if not journey_target.is_finite() or journey_target.distance_to(destination) > formation.spacing:
		journey_target = destination
		travel_goal = Vector2.INF
		next_plan = 0.0
		journey_best = actor.global_position.distance_to(destination)
		journey_progress_at = now()
		route_history.clear()
	var distance = actor.global_position.distance_to(destination)
	if distance < journey_best - actor.arrival_tolerance:
		journey_best = distance
		journey_progress_at = now()
	elif distance > actor.arrival_tolerance and now() - journey_progress_at >= formation.failed_route_memory:
		for point in route_history: failed[point] = now() + formation.failed_route_memory
		route_history.clear()
		journey_progress_at = now()
		travel_goal = Vector2.INF
		next_plan = 0.0
	if travel_goal.is_finite() and now() < next_plan:
		var result = move_to(travel_goal, delta, now() < dash_until)
		if result != actor.NavigationResult.MOVING: travel_goal = Vector2.INF
		return
	if now() < next_plan:
		halt()
		return
	next_plan = now() + formation.decision_interval * 2.0
	travel_goal = Vector2.INF
	var options: Array[Vector2] = [destination]
	# Side paths are considered before a fight/dash, using only personally seen enemies.
	var toward = actor.global_position.direction_to(destination)
	for angle in [0.0, -PI / 3, PI / 3, -PI / 2, PI / 2, PI]:
		for reach in [formation.intercept_distance, formation.assistance_distance]:
			var point = actor.global_position + toward.rotated(angle) * reach
			var snapped = NavigationServer2D.map_get_closest_point(actor.navigation_agent.get_navigation_map(), point)
			if snapped.distance_to(point) < actor.arrival_tolerance: options.append(snapped)
	var best_score = INF
	for point in options:
		if failed_point(point) or not formation.service.reachable(actor, point) or not safe_path(point): continue
		var score = point.distance_to(destination) + point.distance_to(actor.global_position) * 0.2
		if score < best_score:
			best_score = score
			travel_goal = point
	if travel_goal.is_finite():
		if not route_history.has(travel_goal): route_history.append(travel_goal)
		move_to(travel_goal, delta)
		return
	# Guard B2 evaluates actual local support/health; civilians use nearby allies/equipment.
	var can_fight = actor.priest_routine == null and not enemies.is_empty()
	if actor.guard_ai != null: can_fight = can_fight and not actor.guard_ai.dangerous()
	else: can_fight = can_fight and enemies.size() <= allies.size() + (2 if actor.escort != null and actor.escort.armed else 1)
	if can_fight:
		var nearest: Node2D
		for enemy in enemies:
			if blocked_targets.has(enemy.get_instance_id()) or failed_point(enemy.global_position): continue
			if actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance and (nearest == null or actor.global_position.distance_to(enemy.global_position) < actor.global_position.distance_to(nearest.global_position)): nearest = enemy
		if nearest != null and engage(nearest, delta):
			return
	# Physical dash past a locally observed blockade. Failed endpoints are temporarily excluded.
	var clearance_best = -INF
	for point in options:
		if failed_point(point) or not formation.service.reachable(actor, point): continue
		if point.distance_to(destination) >= actor.global_position.distance_to(destination): continue
		var clearance = INF
		for enemy in enemies:
			clearance = minf(clearance, Geometry2D.get_closest_point_to_segment(enemy.global_position, actor.global_position, point).distance_to(enemy.global_position))
		if clearance > actor.navigation_agent.radius * 2.0 and clearance > clearance_best:
			travel_goal = point
			clearance_best = clearance
	if travel_goal.is_finite():
		dash_until = now() + formation.decision_interval * 2.0
		mode = "dash"
		move_to(travel_goal, delta, true)
	else:
		mode = "reassess"
		halt() # Next local observation always revisits this decision; no indefinite waiting state.

func escort_destination() -> Vector2:
	var escort = actor.escort
	if escort == null or not is_instance_valid(escort.leader): return Vector2.INF
	var leader = escort.leader
	if formation.service.visible(actor, leader.actor, escort.contact_radius):
		if not formation.eligible(leader.actor):
			escort.release("personally observed unavailable leader")
			return Vector2.INF
		escort.last_contact = now()
		escort.last_leader_point = leader.actor.global_position
		# The guard's forward side lets followers enter the arrival area while the guard waits.
		return leader.actor.global_position + leader.actor.global_position.direction_to(formation.center) * escort.follow_distance
	if now() - escort.last_contact >= escort.separation_seconds:
		escort.release("local escort contact expired")
		return Vector2.INF
	return escort.last_leader_point

func escort_wait(delta: float) -> bool:
	if actor.guard_ai == null: return false
	var guard = actor.guard_ai
	for index in range(guard.followers.size() - 1, -1, -1):
		if not is_instance_valid(guard.followers[index]): guard.followers.remove_at(index)
	for follower in guard.followers.duplicate():
		if not formation.service.visible(actor, follower.actor, guard.communication_radius): continue
		if not formation.eligible(follower.actor):
			follower.release("observed casualty during church escort")
			continue
		if follower.actor.is_in_collision():
			for enemy in enemies:
				if follower.actor.encounter_participants.has(enemy) and actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance:
					engage(enemy, delta)
					return true
	if formation.arrived(actor) and not guard.followers.is_empty():
		mode = "escort_arrival"
		travel(formation.center, delta)
		return true
	if guard.maintain_followers():
		mode = "escort_wait"
		return true
	return false

func rescue_target() -> Node2D:
	if own_sector_coverage() <= 1: return null
	for enemy in enemies:
		if formation.inside(enemy.global_position, actor.MONSTER_CONTACT_DISTANCE): return null
	for ally in allies:
		if not formation.arrived(ally) or formation.inside(ally.global_position) or not ally.is_in_collision(): continue
		if home().distance_to(ally.global_position) > formation.assistance_distance: continue
		for enemy in enemies:
			if not blocked_targets.has(enemy.get_instance_id()) and ally.encounter_participants.has(enemy) and actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance:
				for other in enemies:
					if other != enemy and actor.global_position.distance_to(other.global_position) <= formation.intercept_distance: return null
				return enemy
	return null

func sample_fortified_threats() -> void:
	enemies.clear()
	var present: Dictionary = {}
	if actor.threat_detection.detection_enabled:
		for carrier in actor.threat_detection.known_exposed_threats():
			if actor.threat_detection._is_visible_target(carrier): enemies.append(carrier)
		for enemy in formation.exterior_monsters():
			if not actor.threat_detection._is_visible_target(enemy): continue
			var id: int = enemy.get_instance_id()
			present[id] = true
			if not seen_since.has(id): seen_since[id] = now() + actor.threat_detection.recognition_delay_max
			if (enemy == actor.get_recognized_threat() or now() >= float(seen_since[id])
				or actor.global_position.distance_to(enemy.global_position) <= formation.intercept_distance
				or remembers_crossbow_threat(enemy)):
				enemies.append(enemy)
	for id in seen_since.keys():
		if not present.has(id): seen_since.erase(id)
	for id in blocked_targets.keys():
		if now() >= float(blocked_targets[id]): blocked_targets.erase(id)
	for point in failed.keys():
		if now() >= float(failed[point]): failed.erase(point)

func remembers_crossbow_threat(enemy: Node2D) -> bool:
	return actor.guard_ai != null and actor.guard_ai.crossbow != null and actor.guard_ai.crossbow.remembers(enemy, now())

func fortified_target_in_range(enemy: Variant, post: Vector2) -> bool:
	if not is_instance_valid(enemy) or not enemy.is_alive() or is_instance_valid(enemy.interior_building): return false
	if actor.unit_vision != null and not actor.unit_vision.contains(enemy.global_position): return false
	if formation.sector(enemy.global_position) != formation.sector(post): return false
	if ranged():
		if actor.has_civilian_ranged_weapon():
			return crossbow_in_sector(actor.global_position, post) and actor.global_position.distance_to(enemy.global_position) <= actor.defense_weapon_range
		var crossbow = actor.guard_ai.crossbow if actor.guard_ai != null else null
		var at_post = actor.global_position.distance_to(post) <= actor.arrival_tolerance
		return ((at_post or (crossbow != null and crossbow.hold_position.is_finite()))
			and actor.global_position.distance_to(enemy.global_position) <= actor.defense_weapon_range)
	var reach: float = actor.guard_pursuit_limit(formation.intercept_distance)
	return formation.inside(enemy.global_position) and actor.global_position.distance_to(enemy.global_position) <= reach and post.distance_to(enemy.global_position) <= reach

func choose_fortified_target(post: Vector2) -> Node2D:
	var nearest: Node2D
	var best := INF
	var support: float = actor.guard_support_priority()
	for enemy in enemies:
		if not fortified_target_in_range(enemy, post) or blocked_targets.has(enemy.get_instance_id()) or failed_point(enemy.global_position): continue
		if actor.has_civilian_ranged_weapon():
			var cover: Array[RID] = formation.service.last_stand.cover_for_shot(actor.global_position, enemy.global_position)
			if not actor.civilian_attack_line_clear(enemy, cover): continue
		var score: float = actor.global_position.distance_to(enemy.global_position)
		if support > 0.0 and enemy.is_in_group("player_units"):
			var companion: Node2D = enemy.aggro_target
			if (companion != actor and formation.eligible(companion) and companion.is_encounter_owner(enemy)
				and formation.service.visible(actor, companion, formation.intercept_distance)):
				score -= support
		if score >= best or (not ranged() and not formation.melee_support_available(actor, enemy)): continue
		nearest = enemy
		best = score
	return nearest

func defend_civilian_ranged_post(post: Vector2, delta: float) -> bool:
	var enemy := target
	var cover: Array[RID] = formation.service.last_stand.cover_for_shot(actor.global_position, enemy.global_position)
	if not actor.civilian_attack_line_clear(enemy, cover):
		return false
	if cover.is_empty():
		var gap: float = actor.global_position.distance_to(enemy.global_position)
		if gap < actor.defense_weapon_range * actor.escort.catalog.retreat_fraction:
			var allowed := crossbow_in_sector.bind(post)
			if not actor.escort.support_ranged(enemy, delta, allowed):
				return false
			mode = "combat"
			return true
		if not actor.escort.can_resist(enemy):
			return false
	halt()
	if not actor.try_fire_defense_bolt(enemy, cover):
		return false
	mode = "combat"
	return true

func update_fortified(delta: float) -> bool:
	var decision := now() >= next_decision
	if decision:
		next_decision = now() + formation.decision_interval
		sample_fortified_threats()
	for enemy in actor.encounter_participants.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_alive() or not formation.service.visible(actor, enemy, maxf(actor.MONSTER_CONTACT_DISTANCE, actor.melee_reach()) + actor.arrival_tolerance):
			actor.leave_encounter(enemy)
	if not actor.is_in_collision() and actor.priest_routine == null and actor.threat_detection.detection_enabled and not actor.has_civilian_ranged_weapon():
		for enemy in formation.exterior_monsters():
			if (is_instance_valid(enemy)
				and actor.global_position.distance_squared_to(enemy.global_position) <= enemy.INFECTION_DISTANCE * enemy.INFECTION_DISTANCE
				and (actor.unit_vision == null or actor.threat_detection._is_visible_target(enemy))
				and actor.try_melee_contact(enemy)):
				break
	if actor.is_in_collision():
		if _retreat_from_contact(delta, decision): return true
		mode = "hold_contact"
		target = null
		halt()
		return true
	if not formation.arrived(actor):
		target = null
		if actor.guard_ai != null and not actor.guard_ai.followers.is_empty() and actor.guard_ai.maintain_followers():
			mode = "escort_wait"
			return true
		mode = "travel"
		var escort_point := escort_destination()
		if escort_point.is_finite() and now() >= escort_route_retry:
			var nav: RID = actor.navigation_agent.get_navigation_map()
			var point := NavigationServer2D.map_get_closest_point(nav, escort_point)
			if point.distance_to(escort_point) <= actor.arrival_tolerance:
				if move_in_formation(point, delta, actor.arrival_tolerance, true) != actor.NavigationResult.FAILED:
					return true
			escort_route_retry = now() + formation.decision_interval * 4.0
		move_in_formation(formation.center, delta, actor.arrival_tolerance, true)
		return true
	var post: Vector2 = formation.position_for(actor)
	if transfer_sector >= 0 and (not post.is_finite() or actor.global_position.distance_to(post) <= actor.arrival_tolerance):
		transfer_sector = -1
		target = null
	if actor.priest_routine == null and post.is_finite():
		if actor.guard_ai != null and actor.guard_ai.crossbow != null:
			if transfer_sector < 0 and defend_crossbow_post(post, delta, decision): return true
		elif actor.has_civilian_ranged_weapon():
			if transfer_sector < 0:
				# Retain the current firing lane across reloads and small changes in enemy positions.
				if decision and not fortified_target_in_range(target, post):
					target = choose_fortified_target(post)
				if fortified_target_in_range(target, post) and defend_civilian_ranged_post(post, delta):
					return true
		else:
			if decision: target = choose_fortified_target(post)
			if fortified_target_in_range(target, post) and engage(target, delta): return true
		target = null
		if decision and transfer_sector < 0 and formation._reinforcement_flank >= 0 and actor.global_position.distance_to(post) <= actor.arrival_tolerance:
			var flank: int = formation.reinforcement_target(actor)
			if flank >= 0 and can_leave_for_reinforcement(flank):
				post = formation.position_for(actor, Vector2.INF, INF, true, true, flank)
	if transfer_sector < 0 and formation.service.last_stand.update_work(self, delta): return true
	mode = "position"
	if post.is_finite(): move_in_formation(post, delta)
	else: halt()
	return true

func update(delta: float) -> bool:
	activate()
	if mode == "barricade": mode = "position"
	if NavigationServer2D.map_get_iteration_id(actor.navigation_agent.get_navigation_map()) == 0: return true
	if is_instance_valid(formation.service.last_stand): return update_fortified(delta)
	var decision = now() >= next_decision
	if decision:
		next_decision = now() + formation.decision_interval
		sense()
	enemies = enemies.filter(func(enemy): return is_instance_valid(enemy) and actor.threat_detection._is_visible_target(enemy))
	allies = allies.filter(func(ally): return formation.eligible(ally) and formation.service.visible(actor, ally, actor.threat_detection.detection_radius))
	for enemy in actor.encounter_participants.duplicate():
		if not is_instance_valid(enemy) or not enemy.is_alive() or not formation.service.visible(actor, enemy, maxf(actor.MONSTER_CONTACT_DISTANCE, actor.melee_reach()) + actor.arrival_tolerance): actor.leave_encounter(enemy)
	# Contact is immediate evidence even before the recognition delay elapses.
	if actor.get_tree().get_first_node_in_group("player_units") != null:
		for enemy in actor.threat_detection.nearby_threats():
			if actor.global_position.distance_to(enemy.global_position) <= actor.MONSTER_CONTACT_DISTANCE and actor.threat_detection._is_visible_target(enemy):
				immediate_until = now() + formation.decision_interval * 2.0
				if actor.priest_routine == null and not actor.has_civilian_ranged_weapon(): actor.try_melee_contact(enemy)
	if actor.is_in_collision():
		if _retreat_from_contact(delta, decision): return true
		if dash_until > now() and travel_goal.is_finite():
			if move_to(travel_goal, delta, true) == actor.NavigationResult.MOVING: return true
			remember_failure(travel_goal)
		dash_until = 0.0
		mode = "hold_contact"
		help_sector = -1
		halt()
		return true
	if is_instance_valid(target) and not actor.threat_detection._is_visible_target(target): target = null
	if transfer_sector >= 0:
		var still_assigned: bool = formation.places.has(actor.get_instance_id()) and formation.sector(home()) == transfer_sector
		if not still_assigned or actor.global_position.distance_to(home()) <= actor.arrival_tolerance:
			transfer_sector = -1
			target = null
	var defending = formation.arrived(actor) and (formation.places.has(actor.get_instance_id()) or formation.inside(actor.global_position, formation.intercept_distance))
	if defending and not formation.places.has(actor.get_instance_id()): formation.position_for(actor)
	var mission_crossbow: bool = actor.guard_ai != null and actor.guard_ai.crossbow != null
	if mission_crossbow and defending and formation.places.has(actor.get_instance_id()) and transfer_sector < 0:
		if defend_crossbow_post(home(), delta, decision): return true
	if actor.priest_routine == null and not mission_crossbow:
		if decision or not is_instance_valid(target): target = choose_target(defending)
		if target != null:
			# Never let a moving target drag the defender beyond its original local area.
			var limit := combat_limit()
			if (defending and (ranged() or target.global_position.distance_to(home()) <= limit)) or (not defending and actor.global_position.distance_to(target.global_position) <= formation.intercept_distance):
				if engage(target, delta):
					if transfer_sector >= 0:
						travel_goal = Vector2.INF
						next_plan = 0.0
					return true
			target = null
	if transfer_sector >= 0:
		travel(home(), delta)
		return true
	if escort_wait(delta): return true
	if not formation.arrived(actor):
		var escorted_goal = escort_destination()
		travel(escorted_goal if escorted_goal.is_finite() else formation.center, delta)
		return true
	if actor.priest_routine != null:
		# Once arrived, move only to the assigned place in the common geometry.
		var priest_place: Vector2 = formation.position_for(actor)
		mode = "position"
		if priest_place.is_finite() and (enemies.is_empty() or safe_path(priest_place)): move_to(priest_place, delta)
		else: halt()
		return true
	if not defending:
		# Rejoin physically before reserving an interior place from a distant position.
		formation.release_place(actor)
		travel(formation.center, delta)
		return true
	if defending and actor.priest_routine == null and not mission_crossbow:
		var rescue = rescue_target()
		if rescue != null and engage(rescue, delta):
			mode = "local_rescue"
			return true
		if inspect_break_in(delta): return true
	help_sector = -1
	var point = formation.position_for(actor)
	# A free rear defender can fill a gap or reinforce a distant threatened flank.
	if decision and now() >= next_gap_check:
		next_gap_check = now() + formation.decision_interval
		if point.is_finite() and actor.global_position.distance_to(point) <= actor.arrival_tolerance:
			var previous: Vector2 = point
			var reinforce: int = formation.reinforcement_target(actor)
			if reinforce >= 0 and not can_leave_for_reinforcement(reinforce):
				reinforce = -1
			point = formation.position_for(actor, Vector2.INF, INF, true, enemies.is_empty() or reinforce >= 0, reinforce)
			if point != previous: next_gap_check = now() + formation.contraction_delay
	if point.is_finite():
		if transfer_sector >= 0:
			travel(point, delta)
			return true
		mode = "return" if not formation.inside(actor.global_position) else "position"
		if enemies.is_empty() or safe_path(point): move_to(point, delta)
		else: halt()
	else:
		# Never funnel a full arrival crowd onto the same center coordinate.
		var separate = actor.global_position
		for ally in allies:
			if actor.global_position.distance_to(ally.global_position) < formation.spacing:
				separate += ally.global_position.direction_to(actor.global_position) * formation.spacing
		if separate != actor.global_position and formation.service.reachable(actor, separate): travel(separate, delta)
		else: halt()
	return true
