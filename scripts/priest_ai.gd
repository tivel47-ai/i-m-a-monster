extends Node
## ALARM owns the priest's route. OrganizedDefense owns all church mobilization.
const MORALE = preload("res://scripts/priest_morale.gd")
const CORRUPTION_VISUAL = preload("res://scripts/priest_corruption_visual.gd")

signal corruption_detected(target: Node2D)
signal maledictum_succeeded(target: Node2D)

@export_group("Corruption")
@export_range(0.01, 30.0) var zombie_detection_seconds := 2.0
@export_range(0.01, 10.0) var maledictum_cast_seconds := 0.5
@export_range(0.0, 60.0) var maledictum_cooldown_seconds := 10.0

@export_group("Gathering (provisional)")
@export var gathering_radius: float = 105.0
@export var gathering_spacing: float = 25.0
@export var site_marker_radius: float = 75.0
@export var gathering_recheck: float = 0.5

@export_group("Morale")
@export var alarm_morale_radius: float = 120.0
@export var defense_morale_radius: float = 185.0
@export var residual_seconds: float = 10.0
## Provisional reduction of ordinary panic probability under ALARM.
@export_range(0.0, 0.95) var alarm_calming: float = 0.4

var actor: Node2D
var service: Node
var morale: RefCounted
var site: Node2D
var church: Node2D
var square: Node2D
var members: Dictionary = {}
var next_gathering: Dictionary = {}
var next_plan: float = 0.0
var destination := Vector2.INF
var started: bool = false
var corruption_enabled := false
var detection_progress: Dictionary[int, float] = {}
var max_detection_progress := 0.0
var maledictum_target: Node2D:
	get: return instance_from_id(_maledictum_target_id) as Node2D if _maledictum_target_id != 0 else null
var _maledictum_target_id := 0
var maledictum_progress := 0.0
var maledictum_cooldown := 0.0
var last_maledictum_interruption: StringName
var corruption_rng := RandomNumberGenerator.new()
var _corruption_visual: Node2D

func initialize(priest: Node2D, defense: Node) -> void:
	actor = priest
	service = defense
	corruption_enabled = service.get_parent().get("zombie_infection") != null and actor.unit_vision != null
	if corruption_enabled:
		corruption_rng.randomize()
		_corruption_visual = CORRUPTION_VISUAL.new()
		_corruption_visual.name = "CorruptionFeedback"
		_corruption_visual.position.y = actor.HEALTH_BAR_Y + actor.visual_ui_offset_y - 26.0
		actor.add_child(_corruption_visual)
		corruption_detected.connect(_corruption_visual.detection_completed)
		maledictum_succeeded.connect(_corruption_visual.flash_target)
	morale = MORALE.new(self)
	church = service.organized.arrival_marker
	var points = actor.get_node_or_null(actor.points_of_interest_path) if not actor.points_of_interest_path.is_empty() else null
	if points != null: square = points.get_node_or_null("Square")
	actor.died.connect(_source_lost)
	actor.converted.connect(_source_lost)
	actor.tree_exiting.connect(_clear)
	service.alert.level_changed.connect(_alert_changed)

func _source_lost(_resident: Node2D) -> void:
	_clear()

func _clear() -> void:
	interrupt_maledictum(&"priest_unavailable")
	detection_progress.clear()
	max_detection_progress = 0.0
	if is_instance_valid(_corruption_visual):
		_corruption_visual.clear()
	morale.coverage.clear()
	clear_gathering()

func _can_perceive() -> bool:
	return corruption_enabled and actor.can_process() and actor.is_available_for_infection() \
		and not actor.is_queued_for_deletion() and actor.threat_detection.detection_enabled

func _can_see_carrier(target: Node2D) -> bool:
	return target.defense == service and actor.threat_detection.can_see(target)

func update_corruption(delta: float) -> void:
	if not corruption_enabled or not actor.can_process(): return
	maledictum_cooldown = maxf(maledictum_cooldown - delta, 0.0)
	var progress: Dictionary[int, float] = {}
	max_detection_progress = 0.0
	if _can_perceive():
		for target in get_tree().get_nodes_in_group(actor.HIDDEN_INFECTION_GROUP):
			if not target.has_hidden_infection() or not _can_see_carrier(target): continue
			var id := target.get_instance_id()
			var observed := 0.0
			if detection_progress.has(id): observed = detection_progress[id] + delta
			if observed + 0.000001 >= zombie_detection_seconds and target.expose_infection():
				target.threat_reaction.react_to_exposure(actor)
				actor.threat_detection.learn_exposure(target)
				service.report_exposure(actor, target)
				corruption_detected.emit(target)
			else:
				progress[id] = observed
				max_detection_progress = maxf(max_detection_progress, observed / zombie_detection_seconds)
	detection_progress = progress
	_corruption_visual.set_detection_progress(max_detection_progress, not progress.is_empty())

func _valid_maledictum_target(target: Node2D) -> bool:
	return actor.threat_detection.knows_exposure(target) and not target.has_sanctified_infection() \
		and _can_see_carrier(target)

func is_casting_maledictum() -> bool:
	return _maledictum_target_id != 0

func update_maledictum(delta: float) -> bool:
	if not corruption_enabled or not actor.can_process(): return false
	if not _can_perceive() or not actor.autonomous_movement_enabled:
		interrupt_maledictum(&"priest_unavailable")
		return false
	if maledictum_cooldown > 0.000001: return false
	if _maledictum_target_id != 0:
		if not _valid_maledictum_target(maledictum_target):
			interrupt_maledictum(&"target_unavailable")
			return false
		maledictum_progress += delta
		if maledictum_progress + 0.000001 < maledictum_cast_seconds: return true
		var target := maledictum_target
		_maledictum_target_id = 0
		maledictum_progress = 0.0
		if target.sanctify_infection():
			maledictum_cooldown = maledictum_cooldown_seconds
			maledictum_succeeded.emit(target)
		return false
	var candidates: Array[Node2D] = []
	for target in actor.threat_detection.known_exposed_threats():
		if _valid_maledictum_target(target): candidates.append(target)
	if candidates.is_empty(): return false
	_maledictum_target_id = candidates[corruption_rng.randi_range(0, candidates.size() - 1)].get_instance_id()
	actor._stop_movement()
	return true

func interrupt_maledictum(reason: StringName) -> void:
	if _maledictum_target_id != 0:
		last_maledictum_interruption = reason
	_maledictum_target_id = 0
	maledictum_progress = 0.0

func _alert_changed(_previous: int, level: int) -> void:
	if level != service.alert.Level.ALARM: clear_gathering()

func clear_gathering() -> void:
	for id in members.keys(): release_member(id)
	next_gathering.clear()
	site = null

func release_member(id: int) -> void:
	var assignment: Dictionary = members[id]
	members.erase(id)
	if not is_instance_valid(service): return
	var resident = assignment.owner.get_ref()
	# A civilian still sheltering at the same site can keep their current safety
	# reservation as an ordinary shelter position after the gathering dissolves.
	if alarm_active() and is_instance_valid(resident) and not resident.is_queued_for_deletion() \
		and resident.is_available_for_infection() and resident.escort.safety_marker == site \
		and not is_instance_valid(resident.escort.leader) and not resident.threat_reaction.seeking_home \
		and not resident.threat_reaction.episode_active and in_site(site, resident.global_position):
		return
	var reservation: Dictionary = service.safety_reservations.get(id, {})
	if reservation.get("point") == assignment.point: service.safety_reservations.erase(id)

func alarm_active() -> bool:
	return is_instance_valid(actor) and actor.is_alive() and is_instance_valid(service) \
		and is_instance_valid(service.alert) and service.alert.level == service.alert.Level.ALARM

func in_site(marker: Node2D, point: Vector2) -> bool:
	if not is_instance_valid(marker): return false
	var routine = actor.priest_routine
	var paths = routine.chapel_zone_paths if marker == church else routine.public_zone_paths
	for path in paths:
		var zone = routine.get_node_or_null(path)
		if zone != null and zone.contains_world_point(point): return true
	return point.distance_to(marker.global_position) <= site_marker_radius

func safe_site(marker: Node2D) -> bool:
	return is_instance_valid(marker) and not actor.escort.site_is_unsafe(marker) \
		and actor.threat_reaction._safe_route_length(marker.global_position, false, true) < INF

func update_priest(delta: float) -> bool:
	if not alarm_active(): return false
	prepare_alarm_site()
	if not destination.is_finite():
		actor._stop_movement()
		return true
	if actor.escort.move_to(destination, delta) == actor.NavigationResult.FAILED:
		actor._stop_movement()
		clear_gathering()
		destination = Vector2.INF
	return true

func prepare_alarm_site() -> void:
	if not started:
		started = true
		actor.threat_reaction.cancel_response()
		actor._stop_movement()
	if service.elapsed >= next_plan:
		next_plan = service.elapsed + maxf(gathering_recheck, 0.1)
		actor.escort.observe_site_danger()
		if not is_instance_valid(site) or not safe_site(site):
			clear_gathering()
			# Keep the public place already reached. Otherwise prefer the church.
			for marker in [square, church] if in_site(square, actor.global_position) else [church, square]:
				if safe_site(marker):
					site = marker
					break
		if is_instance_valid(site): destination = site.global_position
		else: destination = Vector2.INF

func can_gather(resident: Node2D) -> bool:
	if not alarm_active() or not actor.is_available_for_infection() or not is_instance_valid(site):
		return false
	if not in_site(site, actor.global_position) or not service.visible(actor, site, INF): return false
	if not resident.autonomous_movement_enabled or not resident.is_available_for_infection(): return false
	var escort = resident.escort
	return escort != null and escort.can_recruit() and escort.mode == escort.Mode.INDEPENDENT \
		and not is_instance_valid(escort.leader) and escort.safety_marker == site and escort.safety_point.is_finite() \
		and not resident.threat_reaction.seeking_home and not resident.threat_reaction.episode_active \
		and resident.get_recognized_threat() == null and in_site(site, resident.global_position) \
		and not escort.site_is_unsafe(site) and service.visible(resident, actor, gathering_radius)

func refresh(residents: Array[Node]) -> void:
	morale.refresh(residents)
	for id in members.keys():
		var resident = members[id].owner.get_ref()
		if not is_instance_valid(resident) or resident.is_queued_for_deletion() or not can_gather(resident):
			release_member(id)
	for id in next_gathering.keys():
		if service.elapsed >= float(next_gathering[id]): next_gathering.erase(id)

func update_member(escort: Node, delta: float) -> bool:
	var resident: Node2D = escort.actor
	var id := resident.get_instance_id()
	if not can_gather(resident):
		if members.has(id): release_member(id)
		return false
	var joined := members.has(id)
	if not joined and resident.global_position.distance_to(escort.safety_point) > resident.arrival_tolerance:
		return false
	var anchor: Vector2 = actor.global_position
	if not joined or escort.safety_point.distance_to(anchor) > gathering_radius:
		if service.elapsed < float(next_gathering.get(id, 0.0)): return false
		next_gathering[id] = service.elapsed + maxf(gathering_recheck, 0.1)
		var allowed := func(point: Vector2) -> bool:
			return point.distance_to(anchor) >= gathering_spacing and in_site(site, point) \
				and resident.threat_reaction._safe_route_length(point, false, true) < INF
		var point: Vector2 = service.reserve_safety(resident, site, escort.rng, false, 0.0, INF, allowed,
			anchor, gathering_radius, gathering_spacing)
		if not point.is_finite(): return false
		escort.safety_point = point
		escort.idle_walking = false
		members[id] = {"owner": weakref(resident), "point": point}
		# A nearby prior route may still own the agent's target.
		escort.goal = Vector2.INF
	if resident.threat_reaction._safe_route_length(escort.safety_point, false, true) == INF:
		resident._stop_movement()
		return true
	var result = escort.move_to(escort.safety_point, delta, escort.idle_speed)
	if result == resident.NavigationResult.FAILED:
		release_member(id)
		resident._stop_movement()
	return true

func church_morale_active() -> bool:
	var last_stand = service.last_stand
	return is_instance_valid(last_stand) and last_stand.sheltered_priest == actor and last_stand.has_sheltered_priest()

func calming(resident: Node2D) -> float:
	if (service.alert.level == service.alert.Level.ALARM or church_morale_active()) and morale.supports(resident):
		return alarm_calming
	return 0.0

func steadfast(resident: Node2D) -> bool:
	return (service.organized.active() or church_morale_active()) and morale.supports(resident)
