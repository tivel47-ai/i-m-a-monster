extends Node2D

const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const ESCAPE_ROUTE = preload("res://scripts/civilian_escape_route.gd")
const SHELTER = preload("res://scripts/civilian_shelter.gd")
const HIT_RESPONSE_SECONDS := 0.15
const LOOK_BACK_WINDOW := 0.75

signal warning_attempted(threat_position: Vector2)

enum Reaction { NONE, FLEEING, SEEKING_SHELTER, WARNING, FROZEN, REPORTING }

@export var reactions_enabled: bool = true
@export var flee_weight: float = 50.0
@export var shelter_weight: float = 25.0
## Obsolete serialized W/weight settings, retained only for old resources.
@export_storage var warning_weight: float = 20.0
@export_storage var frozen_weight: float = 5.0
@export_range(0.0, 1.0) var hesitation_probability: float = 0.05
## Post-flight reporting weight; the initial choice preserves W/Z odds.
@export_range(0.0, 1.0) var reporting_share_of_escape: float = 0.5
@export var fleeing_speed: float = 85.0
@export var escape_distance: float = 180.0
@export var threat_clearance: float = 40.0
@export var home_approach_radius: float = 36.0
@export_storage var warning_duration: float = 1.0 # obsolete; no warning timer
@export var frozen_duration: Vector2 = Vector2(1.0, 3.0)
@export var safety_timeout: float = 3.0
## Reassessment interval, not an end condition while danger remains visible.
@export var max_response_duration: float = 12.0
@export var response_cooldown: float = 4.0
@export var reassess_interval: float = 0.75
@export var threat_movement_threshold: float = 32.0
## Attempts per planning batch; later scheduled batches remain permitted.
@export var max_route_attempts: int = 4
@export var debug_enabled: bool = true

var reaction_state: Reaction = Reaction.NONE
var has_route: bool = false
var route_destination: Vector2
var episode_active: bool = false
var threat_target: Node2D
var _attacker_id := 0
var exposure_retreat := false
var threat_position: Vector2
var route_threat_position: Vector2
var _route_threat_id := 0
var _path_check_remaining := 0.0
var look_back_direction := Vector2.ZERO
var _looked_back := false
var threat_id: int = 0
var episode_targets: Dictionary = {}
var handled_targets: Dictionary = {}
var episode_elapsed: float = 0.0
var safe_elapsed: float = 0.0
var action_remaining: float = 0.0
var cooldown_remaining: float = 0.0
var refresh_remaining: float = 0.0
var reassessment_remaining: float = 0.0
var route_attempts: int = 0
var freeze_used: bool = false
var warning_sent: bool = false
var report_based: bool = false
var after_flight: Reaction = Reaction.NONE
var calm_home: bool = false
## Surviving an encounter changes the civilian's plan for the rest of this mission.
## Cancelling a movement/combat response must not erase this personal decision.
var seeking_home: bool = false
var shelter_after_sighting: bool = false
var sheltered_at_home: bool = false
var home_destination: Vector2 = Vector2.INF
var home_retry_remaining: float = 0.0
var _shelter: SHELTER
var reaction_random := RandomNumberGenerator.new()

@onready var _audio := AUDIO.service() as AUDIO
@onready var villager = get_parent()
@onready var sensor = get_parent().get_node("ThreatDetection")


func _ready() -> void:
	reaction_random.randomize()


func choose_reaction(_allow_reporting: bool = false) -> Reaction:
	return Reaction.FROZEN if reaction_random.randf() < hesitation_probability else Reaction.FLEEING


func recognize_threat(target: Node2D) -> void:
	if _guard_controls_reaction() or not reactions_enabled or not villager.autonomous_movement_enabled or not villager.is_available_for_infection():
		return
	if not sensor._is_visible_target(target):
		return
	if (reaction_state == Reaction.SEEKING_SHELTER and not calm_home and _recent_pursuer(target)
			and not is_instance_valid(villager.building_task)):
		# The same chase briefly came back into view. Keep the decision to seek shelter.
		_begin_threat_episode(target)
		after_flight = Reaction.SEEKING_SHELTER
		if has_route and not _immediate_danger([target]) and _shelter.safe(
				villager, home_destination, [target.global_position], threat_clearance):
			calm_home = true
			return
		_enter_reaction(Reaction.FLEEING)
		return
	if report_based or (_shelter != null and not episode_active):
		cancel_response()
	seeking_home = true
	shelter_after_sighting = true
	sheltered_at_home = false
	if episode_active:
		episode_targets[target.get_instance_id()] = true
		if not _reacting_to_hit():
			_consider_target(target)
		return
	# A returning monster is immediate danger even during the old recovery pause.
	if handled_targets.has(target.get_instance_id()):
		return
	_begin_threat_episode(target)
	if villager.escort != null:
		villager.escort.consider_rare_bell(target)
	var selected := choose_reaction()
	after_flight = Reaction.NONE
	if selected == Reaction.FLEEING and _try_calm_home(): return
	_enter_reaction(selected)
	if _audio != null and _audio.owns(villager) and villager.get_meta("village_role", &"peasant") in [&"peasant", &"artisan"]:
		_audio.play_attached(&"human.civilian.fear", villager, villager.interior_building)


func has_attacker() -> bool:
	return _attacker_id != 0


func react_to_exposure(observer: Node2D) -> void:
	if not reactions_enabled or not villager.autonomous_movement_enabled:
		return
	cancel_response()
	_begin_threat_episode(observer)
	exposure_retreat = true
	seeking_home = true
	warning_sent = true
	_enter_reaction(Reaction.FROZEN)


func is_exposure_frozen() -> bool:
	return exposure_retreat and reaction_state == Reaction.FROZEN


func update_exposure_freeze(delta: float) -> void:
	if not _action_finished(delta):
		return
	if is_instance_valid(villager.interior_building):
		if has_attacker():
			villager.interior_building.request_resident_exit(villager)
			reaction_state = Reaction.FLEEING
			refresh_remaining = 0.0
		else:
			cancel_response()
			seeking_home = false
	else:
		_enter_reaction(Reaction.FLEEING)


func is_escaping() -> bool:
	var escaping := (episode_active and reaction_state == Reaction.FLEEING) or (
		has_route and reaction_state == Reaction.SEEKING_SHELTER)
	return escaping and reactions_enabled and not _guard_controls_reaction() and not is_instance_valid(villager.interior_building)


func on_monster_hit(attacker: Node2D) -> void:
	if (not reactions_enabled or not villager.autonomous_movement_enabled or exposure_retreat
			or not (villager.is_available_for_infection() or villager.infection_state == villager.InfectionState.IN_COLLISION)
			or is_instance_valid(villager.interior_building) or is_instance_valid(villager.building_task)
			or not sensor._is_valid_zombie(attacker)):
		return
	var escort = villager.escort
	if (villager.has_tactical_controller() or escort == null or escort.armed
			or is_instance_valid(escort.leader)):
		# A splash victim has no melee opponent to face. Keep normal combat decisions.
		if not villager.is_in_collision():
			villager.local_warning.notice_hit(attacker.global_position)
		return
	escort.cancel_rare_bell()
	if villager.local_warning.attention_point.is_finite():
		villager.local_warning.cancel_look()
	continue_escape(attacker, HIT_RESPONSE_SECONDS)


func continue_escape(attacker: Node2D, delay := 0.0) -> void:
	# A real contact supersedes a second-hand shelter report or a calm walk home.
	if not episode_active or reaction_state != Reaction.FLEEING:
		var exposed := exposure_retreat
		var returning := _recent_pursuer(attacker)
		cancel_response()
		_begin_threat_episode(attacker)
		if returning:
			after_flight = Reaction.SEEKING_SHELTER
		exposure_retreat = exposed
		seeking_home = true
		shelter_after_sighting = true
		if delay > 0.0:
			# Let a near-complete counterstrike land without waiting for a new swing.
			reaction_state = Reaction.FLEEING
			action_remaining = delay
		else:
			_enter_reaction(Reaction.FLEEING)
	elif villager.defense != null and villager.defense.react_to_monster_hits and not exposure_retreat:
		# Recontact is evidence of danger, not an order to turn around.
		safe_elapsed = 0.0
		if _stable_flight():
			_remember_pursuer(attacker)
		if not look_back_direction.is_zero_approx():
			look_back_direction = Vector2.ZERO
			threat_position = attacker.global_position
			threat_target = attacker
			threat_id = attacker.get_instance_id()
			refresh_remaining = 0.0
	else:
		threat_target = attacker
		threat_id = attacker.get_instance_id()
		episode_targets[threat_id] = true
		threat_position = attacker.global_position
		safe_elapsed = 0.0
		refresh_remaining = 0.0


func flee_attacker(attacker: Node2D) -> void:
	if not reactions_enabled or not villager.autonomous_movement_enabled or not attacker.is_alive(): return
	if not villager.is_available_for_infection() and villager.infection_state != villager.InfectionState.IN_COLLISION: return
	var inside := is_instance_valid(villager.interior_building)
	if not exposure_retreat or not episode_active:
		cancel_response()
		_begin_threat_episode(attacker)
		exposure_retreat = true
		seeking_home = true
		warning_sent = true
	var attacker_id := attacker.get_instance_id()
	if _attacker_id != attacker_id:
		_attacker_id = attacker_id
		threat_target = attacker
		threat_id = attacker_id
		threat_position = attacker.global_position
		episode_targets[attacker_id] = true
		refresh_remaining = 0.0
	safe_elapsed = 0.0
	if is_exposure_frozen():
		return
	if inside:
		villager.interior_building.request_resident_exit(villager)
		reaction_state = Reaction.FLEEING
		refresh_remaining = 0.0
	elif reaction_state != Reaction.FLEEING:
		_enter_reaction(Reaction.FLEEING)


func _begin_threat_episode(target: Node2D) -> void:
	villager._stop_movement()
	if _stable_flight():
		_remember_pursuer(target)
	threat_target = target
	threat_position = target.global_position
	threat_id = target.get_instance_id()
	episode_targets = {threat_id: true}
	episode_active = true
	report_based = false
	episode_elapsed = 0
	safe_elapsed = 0
	route_attempts = 0
	freeze_used = false
	warning_sent = false
	reassessment_remaining = 0

func _try_calm_home() -> bool:
	if villager.defense == null: return false
	var chance: float = villager.defense.calming(villager)
	if chance <= 0.0: return false
	if _immediate_danger(_visible_threats()): return false
	if not _local_shelter_choice():
		var home = villager.private_shelter_marker()
		if not home is Node2D or _safe_route_length(home.global_position, true, true) == INF: return false
	if reaction_random.randf() >= chance: return false
	_update_home(0.0)
	calm_home = home_destination.is_finite()
	return calm_home

func _immediate_danger(visible: Array[Node2D]) -> bool:
	for enemy in visible:
		if villager.global_position.distance_to(enemy.global_position) <= maxf(threat_clearance, villager.MONSTER_CONTACT_DISTANCE):
			return true
	return false


func _can_report(incident: int) -> bool:
	return villager.escort != null and villager.escort.reporter.can_start(incident)


func _start_reporting() -> bool:
	if villager.escort == null: return false
	if is_instance_valid(threat_target) and sensor._is_visible_target(threat_target):
		villager.local_warning._remember_observation(threat_target)
	return villager.escort.reporter.observe(villager.local_warning.firsthand_report)


func start_guard_run(point: Vector2) -> void:
	cancel_response()
	villager._stop_movement()
	seeking_home = true
	episode_active = true
	threat_position = point
	_enter_reaction(Reaction.REPORTING)


func finish_guard_run(retry_after_flight: bool = false) -> void:
	if reaction_state != Reaction.REPORTING: return
	cancel_response()
	villager._stop_movement()
	var target: Node2D = villager.get_recognized_threat()
	if sensor._is_visible_target(target):
		episode_active = true
		episode_elapsed = 0
		safe_elapsed = 0
		route_attempts = 0
		freeze_used = false
		after_flight = Reaction.REPORTING if retry_after_flight else Reaction.SEEKING_SHELTER
		_consider_target(target)
		_enter_reaction(Reaction.FLEEING)
	else:
		_update_home(0.0)


func respond_to_report(point: Vector2) -> void:
	if exposure_retreat or _guard_controls_reaction() or not reactions_enabled or not villager.autonomous_movement_enabled or not villager.is_available_for_infection():
		return
	seeking_home = true
	var direct: Node2D = villager.get_recognized_threat()
	if is_instance_valid(direct) and sensor._is_visible_target(direct):
		recognize_threat(direct)
		return
	if episode_active:
		if report_based and not point.is_equal_approx(threat_position):
			threat_position = point
			home_retry_remaining = 0
		return
	villager._stop_movement()
	episode_active = true
	report_based = true
	threat_target = null
	threat_position = point
	threat_id = 0
	episode_targets.clear()
	episode_elapsed = 0
	safe_elapsed = 0
	route_attempts = 0
	freeze_used = false
	warning_sent = true
	reassessment_remaining = 0
	reaction_state = Reaction.SEEKING_SHELTER
	home_retry_remaining = 0
	queue_redraw()


func finish_heard_report() -> void:
	if not report_based:
		return
	report_based = false
	episode_active = false
	home_retry_remaining = 0


func _guard_controls_reaction() -> bool:
	return villager.has_tactical_controller() and not exposure_retreat


func _reacting_to_hit() -> bool:
	return reaction_state == Reaction.FLEEING and action_remaining > 0.0


func update_response(delta: float) -> bool:
	if _guard_controls_reaction(): return false
	if not reactions_enabled:
		cancel_response()
		return false
	cooldown_remaining = maxf(0, cooldown_remaining - delta)
	if _reacting_to_hit():
		if _action_finished(delta):
			# Start from the impact snapshot. Normal route safety still checks all local dangers.
			_enter_reaction(Reaction.FLEEING)
		return true
	if reaction_state == Reaction.REPORTING:
		# The reporter owns this route and can request a new escape if it becomes unsafe.
		_stop_velocity()
		return true
	if report_based:
		if villager.local_warning.has_report():
			episode_elapsed += delta
			return _update_home(delta)
		finish_heard_report()
	var visible := _visible_threats()
	var stabilize := episode_active and _stable_flight()
	if stabilize and not visible.is_empty():
		# Record a location without retargeting the flight between route checks.
		var current := is_instance_valid(threat_target) and visible.has(threat_target)
		_remember_pursuer(threat_target if current else visible[0])
		if safe_elapsed > 0.0 and reaction_state == Reaction.FLEEING and not has_route:
			refresh_remaining = 0.0
	if not visible.is_empty() or (stabilize and reaction_state == Reaction.FROZEN):
		safe_elapsed = 0.0
	else:
		safe_elapsed += delta
	if safe_elapsed >= maxf(safety_timeout, 0.1):
		handled_targets.clear()
	if not episode_active:
		var recognized: Node2D = villager.get_recognized_threat()
		if is_instance_valid(recognized):
			recognize_threat(recognized)
		if not episode_active and not seeking_home and villager.local_warning.has_report():
			respond_to_report(villager.local_warning.reported_position)
			if report_based:
				return _update_home(delta)
		if not episode_active:
			if reassessment_remaining > 0:
				reassessment_remaining = maxf(0, reassessment_remaining - delta)
				villager._stop_movement()
				if reassessment_remaining > 0 and safe_elapsed < maxf(safety_timeout, 0.1): return true
			return _update_home(delta) if seeking_home else false
	episode_elapsed += delta
	if safe_elapsed >= maxf(safety_timeout, 0.1):
		if stabilize and calm_home and has_route and after_flight == Reaction.SEEKING_SHELTER:
			cooldown_remaining = maxf(response_cooldown, 0.0)
			_clear_episode()
			return _update_home(delta)
		_finish_episode()
		return true
	if not look_back_direction.is_zero_approx():
		if visible.is_empty():
			return true
		look_back_direction = Vector2.ZERO
	if calm_home:
		if not _immediate_danger(visible):
			_update_home(delta)
			if home_destination.is_finite(): return true
		calm_home = false
		_consider_visible(visible)
		_enter_reaction(Reaction.FLEEING)
	# A time limit is a reassessment boundary, never evidence that danger ended.
	if episode_elapsed >= maxf(max_response_duration, 0.1):
		episode_elapsed = 0
		route_attempts = 0
		refresh_remaining = 0
		if reaction_state != Reaction.FLEEING or not has_route:
			_enter_reaction(Reaction.FLEEING)
	if not sensor._is_valid_threat(threat_target) and not _is_valid_attacker(threat_target):
		threat_target = null
	refresh_remaining = maxf(0, refresh_remaining - delta)
	if _local_flight():
		_check_escape(delta, visible)
	elif refresh_remaining == 0:
		if not report_based:
			_consider_visible(visible)
		if reaction_state in [Reaction.FLEEING, Reaction.SEEKING_SHELTER]:
			if (not has_route and reaction_state == Reaction.FLEEING) or (has_route and villager.global_position.distance_to(route_destination) > maxf(villager.arrival_tolerance, 0.5) and (
				threat_position.distance_to(route_threat_position) >= maxf(threat_movement_threshold, 1)
				or not _route_is_safe(route_destination))):
				_plan_route()
		refresh_remaining = maxf(reassess_interval, 0.1)
	if reaction_state == Reaction.FROZEN:
		if _action_finished(delta):
			_enter_reaction(Reaction.FLEEING)
	elif has_route:
		var result: int = villager._advance_navigation(route_destination, fleeing_speed, delta)
		if result != villager.NavigationResult.MOVING:
			has_route = false
			_stop_velocity()
			if result == villager.NavigationResult.ARRIVED and reaction_state == Reaction.SEEKING_SHELTER:
				_try_enter_shelter(route_destination)
			elif result == villager.NavigationResult.FAILED:
				_enter_reaction(Reaction.FLEEING)
			elif stabilize and reaction_state == Reaction.FLEEING and visible.is_empty():
				_finish_quiet_leg()
			elif reaction_state == Reaction.FLEEING and not visible.is_empty():
				# Continue past this waypoint without waiting for the refresh interval.
				route_attempts = 0
				if _local_flight():
					_consider_visible(visible)
					_plan_route(_escape_dangers(visible))
				else:
					_plan_route()
	queue_redraw()
	return true


func _action_finished(delta: float) -> bool:
	action_remaining = maxf(0, action_remaining - delta)
	return action_remaining == 0.0


func _visible_threats() -> Array[Node2D]:
	var result: Array[Node2D] = []
	# Physical contact is immediate local evidence even when running away.
	for opponent in villager.encounter_participants:
		if is_instance_valid(opponent) and opponent.is_alive():
			result.append(opponent)
	for candidate in sensor.nearby_threats():
		if candidate is Node2D and not result.has(candidate) and sensor._is_visible_target(candidate):
			result.append(candidate)
	if has_attacker():
		var attacker := instance_from_id(_attacker_id) as Node2D
		if _is_valid_attacker(attacker) and sensor.can_see(attacker) and not result.has(attacker):
			result.append(attacker)
	return result


func _is_valid_attacker(target: Variant) -> bool:
	return _attacker_id != 0 and is_instance_valid(target) and target.get_instance_id() == _attacker_id and target.is_alive()


func _sees_response_threat(target: Variant) -> bool:
	return sensor._is_visible_target(target) or (_is_valid_attacker(target) and sensor.can_see(target))

func _consider_visible(visible: Array[Node2D]) -> void:
	if _local_flight():
		if visible.is_empty():
			return
		# Compare the nearest with the current threat once, independent of query order.
		var nearest := visible[0]
		for enemy in visible:
			if villager.global_position.distance_squared_to(enemy.global_position) < villager.global_position.distance_squared_to(nearest.global_position):
				nearest = enemy
		_consider_target(nearest)
		if is_instance_valid(threat_target) and visible.has(threat_target):
			threat_position = threat_target.global_position
		return
	for candidate in visible:
		_consider_target(candidate)
	if _sees_response_threat(threat_target):
		threat_position = threat_target.global_position


func _consider_target(candidate: Node2D) -> void:
	if not _sees_response_threat(threat_target) or (
		villager.global_position.distance_to(candidate.global_position) + 25 < villager.global_position.distance_to(threat_target.global_position)):
		threat_target = candidate
		threat_id = candidate.get_instance_id()
		episode_targets[threat_id] = true
		threat_position = candidate.global_position


func _enter_reaction(state: Reaction) -> void:
	# Legacy W requests no longer create a stationary action.
	if state == Reaction.WARNING: state = Reaction.FLEEING
	if state == Reaction.FLEEING and _shelter != null and _shelter.marker != null and _stable_flight():
		# A nearby attacker does not by itself make the distant entrance unsafe.
		_drop_shelter(0.0)
	reaction_state = state
	action_remaining = 0.0
	has_route = false
	_stop_velocity()
	refresh_remaining = maxf(reassess_interval, 0.1)
	if state == Reaction.FROZEN:
		freeze_used = true
		var minimum := maxf(frozen_duration.x, 0)
		action_remaining = reaction_random.randf_range(minimum, maxf(frozen_duration.y, minimum))
	elif state != Reaction.REPORTING:
		_plan_route()
	queue_redraw()


func _local_flight() -> bool:
	return reaction_state == Reaction.FLEEING and villager.defense != null and villager.defense.local_escape_routes


func _stable_flight() -> bool:
	return villager.defense != null and villager.defense.stable_civilian_flight and _local_shelter_choice() \
			and not is_instance_valid(villager.escort.leader)


func _recent_pursuer(enemy: Node2D) -> bool:
	return _shelter != null and cooldown_remaining > 0.0 and _stable_flight() \
			and _shelter.last_threat_id == enemy.get_instance_id() and villager.defense.elapsed < _shelter.danger_until


func _finish_quiet_leg() -> void:
	# Never stop mid-route. Use only the end of the existing quiet interval.
	var remaining := maxf(safety_timeout, 0.1) - safe_elapsed
	var last := _shelter.last_danger if _shelter != null else threat_position
	if remaining > LOOK_BACK_WINDOW or villager.global_position.distance_to(last) < threat_clearance:
		_plan_route([last])
		return
	if _looked_back or remaining < 0.15 or villager.unit_vision == null:
		refresh_remaining = remaining
		return
	_looked_back = true
	look_back_direction = villager.global_position.direction_to(last)
	if villager._body_sprite == null:
		villager.unit_vision.face_at_rest(look_back_direction)


func _escape_dangers(visible: Array[Node2D]) -> Array[Vector2]:
	var dangers: Array[Vector2] = [threat_position]
	# When a new monster cuts us off, don't turn straight back into the previous one.
	var remember_previous := _route_threat_id != 0 and _route_threat_id != threat_id
	for enemy in visible:
		if enemy.get_instance_id() == _route_threat_id:
			remember_previous = false
			route_threat_position = enemy.global_position
		if enemy.global_position != threat_position:
			dangers.append(enemy.global_position)
	if remember_previous:
		dangers.append(route_threat_position)
	return dangers


func _check_escape(delta: float, visible: Array[Node2D]) -> void:
	_path_check_remaining = maxf(0.0, _path_check_remaining - delta)
	var full_check := refresh_remaining <= 0.0
	if not full_check and (_path_check_remaining > 0.0 or not has_route or visible.is_empty()):
		return
	_path_check_remaining = ESCAPE_ROUTE.CHECK_INTERVAL
	if full_check:
		refresh_remaining = maxf(reassess_interval, 0.1)
		_consider_visible(visible)
	if has_route:
		if visible.is_empty():
			return
		var agent: NavigationAgent2D = villager.navigation_agent
		var distance := INF if full_check else fleeing_speed * reassess_interval
		if ESCAPE_ROUTE.clear_path(villager.global_position, agent.get_current_navigation_path(),
				agent.get_current_navigation_path_index(), _escape_dangers(visible), threat_clearance, distance):
			return
		if not full_check:
			_consider_visible(visible)
	_plan_route(_escape_dangers(visible))


func _plan_route(dangers: Array[Vector2] = []) -> void:
	if route_attempts >= maxi(max_route_attempts, 1):
		# Each call has a finite candidate set; renew the batch instead of stalling.
		route_attempts = 0
	route_attempts += 1
	if _local_flight():
		if dangers.is_empty():
			dangers = _escape_dangers(_visible_threats())
		var goal := ESCAPE_ROUTE.choose(villager, dangers, maxf(escape_distance, 40.0), threat_clearance)
		_path_check_remaining = ESCAPE_ROUTE.CHECK_INTERVAL
		refresh_remaining = maxf(reassess_interval, 0.1)
		if goal.is_finite():
			_set_route(goal)
		else:
			has_route = false
			_stop_velocity()
		return
	var choices: Array[Vector2] = []
	var own_home := Vector2.INF
	if reaction_state == Reaction.SEEKING_SHELTER:
		var home: Node2D = villager.private_shelter_marker()
		if home is Marker2D:
			own_home = home.global_position
			choices.append(own_home)
		var points := villager.get_node_or_null(villager.points_of_interest_path) if not villager.points_of_interest_path.is_empty() else null
		if points != null:
			for marker in points.get_children():
				if marker is Marker2D and marker.is_in_group("civilian_shelter_points") and not choices.has(marker.global_position):
					choices.append(marker.global_position)
	else:
		var away: Vector2 = threat_position.direction_to(villager.global_position)
		if away.is_zero_approx():
			away = Vector2.RIGHT
		var navigation_map: RID = villager.navigation_agent.get_navigation_map()
		for distance in [maxf(escape_distance, 40), maxf(escape_distance * 0.5, 40)]:
			for angle in [0.0, 0.5, -0.5, 1.0, -1.0, 1.57, -1.57]:
				var raw: Vector2 = villager.global_position + away.rotated(angle) * distance
				var point := NavigationServer2D.map_get_closest_point(navigation_map, raw)
				if point.distance_to(raw) <= 48:
					choices.append(point)
	var best: Array[Vector2] = []
	var best_score := -INF
	var current_distance: float = villager.global_position.distance_to(threat_position)
	for point in choices:
		var gain: float = point.distance_to(threat_position) - current_distance
		if point == own_home:
			if _safe_route_length(point, true, true) == INF: continue
		elif gain < 10 or point.distance_to(threat_position) < maxf(threat_clearance, 1) or not _route_is_safe(point):
			continue
		if reaction_state == Reaction.SEEKING_SHELTER:
			best = [point]
			break
		var score: float = gain - villager.global_position.distance_to(point) * 0.15
		if score > best_score:
			best_score = score
			best = [point]
	if best.is_empty():
		has_route = false
		_stop_velocity()
		if reaction_state == Reaction.SEEKING_SHELTER:
			_enter_reaction(Reaction.FLEEING)
		return
	_set_route(best[0])


func _set_route(goal: Vector2) -> void:
	route_destination = goal
	route_threat_position = threat_position
	_route_threat_id = threat_id
	villager.navigation_agent.target_position = route_destination
	villager.progress_position = villager.global_position
	villager.stalled_seconds = 0
	has_route = true


func _route_is_safe(point: Vector2, remember_last_position: bool = true) -> bool:
	return _safe_route_length(point, remember_last_position) < INF


func _safe_route_length(point: Vector2, remember_last_position: bool = true, clear_destination: bool = false) -> float:
	if not point.is_finite(): return INF
	var navigation_map: RID = villager.navigation_agent.get_navigation_map()
	var distance: float = villager.global_position.distance_to(point)
	var path := PackedVector2Array()
	if distance > villager.arrival_tolerance:
		path = villager._validated_path_to(point, navigation_map)
		if path.is_empty(): return INF
	var dangers: Array[Vector2] = []
	if remember_last_position: dangers.append(threat_position)
	for candidate in _visible_threats():
		dangers.append(candidate.global_position)
	for danger in dangers:
		if clear_destination and point.distance_to(danger) < threat_clearance:
			return INF
		var clearance := minf(maxf(threat_clearance, 1), maxf(villager.global_position.distance_to(danger) - 4, 1))
		for index in range(1, path.size()):
			if Geometry2D.get_closest_point_to_segment(danger, path[index - 1], path[index]).distance_to(danger) < clearance:
				return INF
	var length := 0.0
	for index in range(1, path.size()):
		length += path[index - 1].distance_to(path[index])
	return length if not path.is_empty() else distance


func _stop_velocity() -> void:
	villager.velocity = Vector2.ZERO
	villager.navigation_agent.velocity = Vector2.ZERO


func _remember_pursuer(enemy: Node2D) -> void:
	if _shelter == null:
		_shelter = SHELTER.new()
	_shelter.last_threat_id = enemy.get_instance_id()
	_shelter.last_danger = enemy.global_position
	_shelter.danger_until = villager.defense.elapsed + villager.local_warning.report_duration


func _finish_episode() -> void:
	if villager.escort != null:
		villager.escort.bell_targets.clear()
	if not exposure_retreat and villager.escort != null and villager.escort.rare_bell_pending:
		cancel_response()
		villager.escort.rare_bell_ready = true
		return
	var warn_guard := false
	if not exposure_retreat and reaction_state == Reaction.FLEEING and after_flight != Reaction.SEEKING_SHELTER:
		var observation: Dictionary = villager.local_warning.firsthand_report
		if _can_report(int(observation.get("incident", 0))):
			var weight := maxf(flee_weight, 0) * clampf(reporting_share_of_escape, 0, 1)
			warn_guard = after_flight == Reaction.REPORTING or reaction_random.randf() * (weight + maxf(shelter_weight, 0)) < weight
	var completed_targets := episode_targets.duplicate()
	var retreat_home := exposure_retreat
	var from_flight := reaction_state == Reaction.FLEEING
	var shelter_plan := _shelter
	cancel_response()
	exposure_retreat = retreat_home
	if safe_elapsed < maxf(safety_timeout, 0.1):
		handled_targets.merge(completed_targets)
	else:
		handled_targets.clear()
	cooldown_remaining = maxf(response_cooldown, 0)
	villager.wait_remaining = 0
	if warn_guard and _start_reporting(): return
	if from_flight and _local_shelter_choice():
		# A hit from behind gives the victim a location, even without an eyewitness report.
		if shelter_plan != null and _stable_flight():
			_shelter = shelter_plan
		else:
			_shelter = SHELTER.new()
			_shelter.last_danger = threat_position
			_shelter.danger_until = villager.defense.elapsed - safe_elapsed + villager.local_warning.report_duration
	_update_home(0.0)


func _update_home(delta: float) -> bool:
	# Both a heard warning and recovery from an encounter use the personal plan.
	if villager.has_destination or villager.current_activity != villager.Activity.NONE:
		villager._stop_movement()
	reaction_state = Reaction.SEEKING_SHELTER
	home_retry_remaining = maxf(home_retry_remaining - delta, 0.0)
	if _local_shelter_choice():
		queue_redraw()
		return _update_shelter(delta)
	var report: Dictionary = villager.local_warning.firsthand_report
	var remember_last = villager.local_warning.has_report() or (not report.is_empty() and villager.defense != null
		and villager.defense.elapsed - float(report.observed_at) <= villager.local_warning.report_duration)
	var home: Node2D = villager.private_shelter_marker(exposure_retreat)
	if exposure_retreat and home == null:
		cancel_response()
		seeking_home = false
		return false
	var reassess_home := home_retry_remaining == 0.0
	if reassess_home and home_destination.is_finite():
		home_retry_remaining = maxf(reassess_interval, 0.1)
		if _safe_route_length(home_destination, remember_last, true) == INF:
			has_route = false
			sheltered_at_home = false
			home_destination = Vector2.INF
			if villager.defense != null: villager.defense.release_safety(villager)
	if not has_route:
		_stop_velocity()
		if home_destination.is_finite() and villager.global_position.distance_to(home_destination) <= villager.arrival_tolerance:
			sheltered_at_home = true
			if reassess_home:
				_try_enter_shelter(home_destination, true, remember_last)
			queue_redraw()
			return true
		if home_retry_remaining > 0: return true
		home_retry_remaining = maxf(reassess_interval, 0.1)
		if home == null: return true
		var point: Vector2 = home.global_position
		var building: InteractiveBuilding = villager.defense.get_parent().shelter_buildings.get(home) if exposure_retreat and villager.defense != null else null
		if building != null:
			point = building.shelter_approach()
			if _safe_route_length(point, remember_last, true) == INF:
				point = Vector2.INF
		elif villager.defense != null:
			var safe := func(candidate: Vector2) -> bool: return _safe_route_length(candidate, remember_last, true) < INF
			point = villager.defense.reserve_safety(villager, home, reaction_random, false, 40.0, maxf(home_approach_radius, 0.0), safe)
		elif _safe_route_length(point, remember_last, true) == INF:
			point = Vector2.INF
		if not point.is_finite():
			return true
		home_destination = point
		route_destination = point
		villager.navigation_agent.target_position = point
		villager.progress_position = villager.global_position
		villager.stalled_seconds = 0
		has_route = true
	var result: int = villager._advance_navigation(home_destination, fleeing_speed, delta)
	if result != villager.NavigationResult.MOVING:
		has_route = false
		_stop_velocity()
		sheltered_at_home = result == villager.NavigationResult.ARRIVED
		if sheltered_at_home:
			_try_enter_shelter(home_destination, true, remember_last)
		else:
			home_destination = Vector2.INF
			if villager.defense != null: villager.defense.release_safety(villager)
	queue_redraw()
	return true


func _local_shelter_choice() -> bool:
	return not exposure_retreat and villager.defense != null and villager.defense.local_shelter_choice \
			and villager.escort != null and villager.escort.role() in ["peasant", "artisan"]


func _shelter_dangers() -> Array[Vector2]:
	var dangers: Array[Vector2] = []
	var warning = villager.local_warning
	if warning.has_report():
		dangers.append(warning.reported_position)
	var report: Dictionary = warning.firsthand_report
	if villager.defense.elapsed < _shelter.danger_until:
		dangers.append(_shelter.last_danger)
	elif not report.is_empty() and villager.defense.elapsed - float(report.observed_at) <= warning.report_duration:
		dangers.append(report.point)
	for enemy in _visible_threats():
		dangers.append(enemy.global_position)
	return dangers


func _drop_shelter(retry_after := SHELTER.RETRY_SECONDS) -> void:
	_shelter.reject(villager.defense.elapsed, retry_after)
	villager.defense.release_safety(villager)
	home_destination = Vector2.INF
	has_route = false
	sheltered_at_home = false
	_stop_velocity()


func _update_shelter(delta: float) -> bool:
	if _shelter == null:
		_shelter = SHELTER.new()
	if home_retry_remaining <= 0.0:
		home_retry_remaining = maxf(reassess_interval, 0.1)
		var dangers := _shelter_dangers()
		if has_route and not _shelter.safe(villager, home_destination, dangers, threat_clearance):
			# Alternating reports must not send the resident straight back.
			_drop_shelter(villager.local_warning.remaining if villager.local_warning.has_report() else reassess_interval)
		if not has_route:
			home_destination = _shelter.choose(villager, dangers, threat_clearance)
			if home_destination.is_finite():
				_set_route(home_destination)
	if not has_route:
		_stop_velocity()
		return true
	var result: int = villager._advance_navigation(home_destination, fleeing_speed, delta)
	if result == villager.NavigationResult.MOVING:
		return true
	has_route = false
	_stop_velocity()
	if result == villager.NavigationResult.ARRIVED and _shelter.safe(villager, home_destination, _shelter_dangers(), threat_clearance):
		if _shelter.building.request_shelter(villager):
			sheltered_at_home = true
			return true
	# No admission or a stalled approach. Leave the outside place for someone else.
	_drop_shelter()
	home_retry_remaining = 0.0
	return true


func leave_shelter_queue(house: InteractiveBuilding, delta: float) -> bool:
	# A personal plan can still change while waiting outside, before crossing starts.
	if not _local_shelter_choice() or not villager.autonomous_movement_enabled:
		return false
	if reaction_state in [Reaction.FLEEING, Reaction.FROZEN]:
		return true
	if _shelter == null or _shelter.building != house:
		return false
	home_retry_remaining = maxf(home_retry_remaining - delta, 0.0)
	if home_retry_remaining > 0.0:
		return false
	if house.shelter_entry_clear() and _shelter.safe(villager, villager.global_position, _shelter_dangers(), threat_clearance):
		home_retry_remaining = maxf(reassess_interval, 0.1)
		return false
	_drop_shelter()
	return true


func _try_enter_shelter(point: Vector2, assigned_home := false, remember_last := true) -> void:
	if villager.defense == null:
		return
	var mission = villager.defense.get_parent()
	var marker: Node2D = villager.private_shelter_marker(exposure_retreat)
	if not assigned_home and (marker == null or not marker.global_position.is_equal_approx(point)):
		marker = null
		for candidate in mission.shelter_buildings:
			if candidate.global_position.is_equal_approx(point):
				marker = candidate
				break
	var building: InteractiveBuilding = mission.shelter_buildings.get(marker)
	if building != null and _safe_route_length(building.shelter_approach(), remember_last, true) < INF:
		building.request_shelter(villager)


func cancel_response() -> void:
	_shelter = null
	if reaction_state == Reaction.REPORTING and villager.escort != null:
		villager.escort.reporter.cancel()
	if villager.defense != null and seeking_home: villager.defense.release_safety(villager)
	if not villager.is_alive() or villager.infection_state == villager.InfectionState.TRANSFORMING:
		seeking_home = false
		shelter_after_sighting = false
	home_destination = Vector2.INF
	sheltered_at_home = false
	home_retry_remaining = 0.0
	_clear_episode()
	reaction_state = Reaction.NONE
	has_route = false
	_stop_velocity()
	queue_redraw()


func _clear_episode() -> void:
	_attacker_id = 0
	_route_threat_id = 0
	exposure_retreat = false
	look_back_direction = Vector2.ZERO
	_looked_back = false
	episode_active = false
	report_based = false
	after_flight = Reaction.NONE
	calm_home = false
	threat_target = null
	threat_id = 0
	episode_targets.clear()
	action_remaining = 0
	reassessment_remaining = 0


func request_reassessment() -> void:
	if reactions_enabled:
		handled_targets.clear()
		cooldown_remaining = 0
		reassessment_remaining = maxf(safety_timeout, 0.1)
		villager.wait_remaining = 0

func complete_investigation(incident: int, resolved: Array = []) -> bool:
	if exposure_retreat or not villager.is_available_for_infection() or villager.get_recognized_threat() != null: return false
	var known = resolved.duplicate()
	if not known.has(incident): known.append(incident)
	if villager.escort != null and not villager.escort.reported_danger.is_empty() and not known.has(int(villager.escort.reported_danger.incident)): return false
	var firsthand: Dictionary = villager.local_warning.firsthand_report
	if not firsthand.is_empty() and not known.has(int(firsthand.incident)): return false
	for id in known: villager.local_warning.cleared_incidents[id] = villager.defense.elapsed
	villager.local_warning.clear_report()
	villager.local_warning.firsthand_report.clear()
	cancel_response()
	seeking_home = false
	shelter_after_sighting = false
	handled_targets.clear()
	cooldown_remaining = 0.0
	villager._stop_movement()
	villager.wait_remaining = 0.0
	if is_instance_valid(villager.interior_building):
		villager.interior_building.request_resident_exit(villager)
	return true


func interrupt_warning() -> void:
	if episode_active and reaction_state == Reaction.WARNING:
		warning_sent = true
		_enter_reaction(Reaction.FLEEING)


func _draw() -> void:
	if is_instance_valid(villager.interior_building): return
	if reaction_state in [Reaction.NONE, Reaction.REPORTING] or not (debug_enabled or sensor.debug_enabled):
		return
	var labels := ["", "F", "S", "W", "Z"]
	var colors := [Color.WHITE, Color.CYAN, Color.CORNFLOWER_BLUE, Color.ORANGE, Color.MEDIUM_PURPLE]
	draw_string(ThemeDB.fallback_font, Vector2(6, -20 + villager.visual_ui_offset_y),
		labels[reaction_state], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, colors[reaction_state])
