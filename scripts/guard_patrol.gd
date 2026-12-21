extends Node
## Peaceful duty only. Villager's existing threat response runs before this component.
enum State { IDLE, PATROL, LEAVING_POST, RETURNING_POST, POST }
const MAX_AT_POST := 2

@export var patrol_enabled: bool = true
@export var route_path: NodePath
@export var post_access_path: NodePath
@export var post_zone_path: NodePath
@export var post_center_path: NodePath
@export var starts_on_duty: bool = false
@export var patrol_speed: float = 45.0
@export var minimum_patrol_seconds: float = 90.0
@export var minimum_post_duration: Vector2 = Vector2(24,40)
@export var post_radius: float = 220.0
@export var suspicion_pause_factor: float = 0.6
@export var scan_enabled := true

var state: State = State.IDLE
var pause_remaining := 0.0
var duty_remaining := 0.0
var patrol_elapsed := 0.0
var patrol_seconds := 0.0
var post_seconds := 0.0
var waypoints_reached := 0
var completed_laps := 0
var post_visits := 0
var _steps := PackedVector2Array()
var _cursor := 0
var _retries := 0
var _first_update := true
var _route_change_pending := false
var look_direction := Vector2.ZERO
var _scan_rng := RandomNumberGenerator.new()
var _scan_duration := 0.0
var _scan_forward := Vector2.ZERO
var _scan_offset := 0.0
var _recognition_grace := 0.0
@onready var actor = get_parent()

func _ready() -> void:
	add_to_group("peaceful_guard_patrols")

func _zone() -> ActivityZone2D:
	return get_node_or_null(post_zone_path) as ActivityZone2D if not post_zone_path.is_empty() else null

func _route() -> GuardPatrolRoute2D:
	return get_node_or_null(route_path) as GuardPatrolRoute2D if not route_path.is_empty() else null

func _access() -> GuardPatrolRoute2D:
	return get_node_or_null(post_access_path) as GuardPatrolRoute2D if not post_access_path.is_empty() else null

func _eligible() -> bool:
	return patrol_enabled and actor.autonomous_movement_enabled and actor.is_available_for_infection() and not actor.threat_reaction.episode_active and (actor.guard_ai == null or not actor.guard_ai.enabled or actor.guard_ai.peaceful_duty())

func _peers() -> Array[Node]:
	var peers: Array[Node]=[]
	for peer in get_tree().get_nodes_in_group("peaceful_guard_patrols"):
		if not peer.is_queued_for_deletion() and peer.actor.get_world_2d()==actor.get_world_2d() and peer._zone()==_zone() and peer._eligible(): peers.append(peer)
	return peers

func is_near_post() -> bool:
	var center := get_node_or_null(post_center_path) as Node2D if not post_center_path.is_empty() else null
	return center!=null and (actor.global_position.distance_to(center.global_position)<=maxf(post_radius,1.0) or (_zone()!=null and _zone().contains_world_point(actor.global_position)))

func _stationed() -> Node:
	for peer in _peers():
		if peer!=self and peer.state==State.POST: return peer
	return null

func _incoming() -> bool:
	for peer in _peers():
		if peer!=self and peer.state==State.RETURNING_POST: return true
	return false

func _can_return() -> bool:
	var load := 0
	for peer in _peers():
		if peer!=self and (peer.state in [State.RETURNING_POST,State.POST] or peer.is_near_post()): load+=1
	return load<MAX_AT_POST and not _incoming()

func cancel_patrol() -> void:
	cancel_scan()
	state=State.IDLE
	pause_remaining=0
	duty_remaining=0
	_steps.clear()
	_cursor=0
	_retries=0

func cancel_scan() -> void:
	_scan_duration = 0.0
	look_direction = Vector2.ZERO

func _start_scan(duration: float) -> void:
	cancel_scan()
	if not scan_enabled or actor.unit_vision == null or duration < 1.0:
		return
	_scan_duration = duration
	_scan_forward = Vector2.ZERO
	# Pick once per stop, independently of navigation and combat randomness.
	var side := -1.0 if _scan_rng.randf() < 0.5 else 1.0
	_scan_offset = side * _scan_rng.randi_range(1, 2) * PI / 4.0
	_recognition_grace = actor.threat_detection.recognition_delay_max
	if actor.guard_ai != null:
		_recognition_grace += actor.guard_ai.decision_interval

# Only a sighting at the end of a stop may briefly delay departure.
func _update_scan(remaining: float, delta: float) -> bool:
	if _scan_duration <= 0.0:
		return false
	var sensor = actor.threat_detection
	var watching: bool = sensor.awareness != sensor.Awareness.UNAWARE
	if remaining <= delta:
		if watching and _recognition_grace > 0.0:
			look_direction = Vector2.ZERO
			_recognition_grace -= delta
			return true
		cancel_scan()
		return false
	if watching:
		look_direction = Vector2.ZERO
		return false
	# Sample the true arrival heading after the final movement frame.
	var settle := _scan_duration * 0.35 if state == State.POST else 0.35
	if _scan_duration - remaining < settle:
		return false
	if _scan_forward.is_zero_approx():
		_scan_forward = Vector2.from_angle(actor.unit_vision.facing_angle())
	var angle := _scan_offset
	if state == State.PATROL:
		if remaining <= 0.25:
			angle = 0.0
		elif _scan_duration >= 2.5 and remaining <= _scan_duration * 0.5:
			angle = -signf(_scan_offset) * PI / 4.0
	look_direction = _scan_forward.rotated(angle)
	return false

func _stop_velocity() -> void:
	actor.has_destination=false
	actor.velocity=Vector2.ZERO
	actor.navigation_agent.velocity=Vector2.ZERO

func _set_steps(points: PackedVector2Array, mode: State, cursor: int = 0) -> void:
	actor._stop_movement()
	state=mode
	_steps=points
	_cursor=cursor
	pause_remaining=0
	actor.current_activity=actor.Activity.WANDER

func _begin_patrol() -> void:
	if _route_change_pending:
		_select_next_route()
		_route_change_pending = false
	var points := _route().world_points()
	var closest := 0
	for index in range(points.size()):
		if actor.global_position.distance_squared_to(points[index])<actor.global_position.distance_squared_to(points[closest]): closest=index
	_set_steps(points,State.PATROL,closest)
	patrol_elapsed=0

func _leave_post() -> void:
	var points := _access().world_points()
	points.reverse()
	_set_steps(points,State.LEAVING_POST)
	patrol_elapsed=0

func _begin_return(direct: bool = false) -> bool:
	if not _can_return(): return false
	var zone := _zone()
	var sample := zone.sample_destination(actor,actor._zone_reservations(zone),null,actor.arrival_tolerance+1,actor.arrival_tolerance+1)
	if sample.is_empty(): return false
	var points := PackedVector2Array() if direct else _access().world_points()
	points.append(sample[0])
	_set_steps(points,State.RETURNING_POST)
	actor.current_zone=zone
	actor._using_zone=true
	actor.current_activity=actor.Activity.HOME
	return true

func _arrive_post() -> void:
	var previous := _stationed()
	state=State.POST
	_stop_velocity()
	actor.is_performing_activity=true
	actor.current_activity=actor.Activity.HOME
	var minimum := maxf(minimum_post_duration.x,1.0)
	duty_remaining=randf_range(minimum,maxf(minimum_post_duration.y,minimum))
	actor.wait_remaining=duty_remaining
	actor._begin_local_pause()
	_start_scan(actor.local_wait_remaining)
	post_visits+=1
	if previous!=null: previous._leave_post()

func update_patrol(delta: float) -> bool:
	if not patrol_enabled or _zone()==null or _route()==null or _access()==null or _route().points.size()<2:
		if state!=State.IDLE: actor._stop_movement()
		return false
	if state==State.IDLE:
		if pause_remaining>0:
			pause_remaining=maxf(pause_remaining-delta,0.0)
			return true
		if _first_update and starts_on_duty and _stationed()==null:
			if _begin_return(is_near_post()):
				_first_update=false
				return true
			# Region synchronization may lag the map iteration at startup.
			# Keep the initial sentry nearby and retry instead of sending everyone away.
			_stop_velocity()
			pause_remaining=1.0
			return true
		_first_update=false
		if is_near_post(): _leave_post()
		else: _begin_patrol()
	if state==State.POST:
		post_seconds+=delta
		duty_remaining=maxf(duty_remaining-delta,0.0)
		actor.wait_remaining=duty_remaining
		# Remain on duty until the relief actually arrives; reuse calm yard movement.
		if _update_scan(actor.local_wait_remaining, delta):
			return true
		var new_pause: bool = actor.has_destination or actor.local_wait_remaining <= delta
		actor._advance_local_zone_cycle(delta)
		if new_pause and not actor.has_destination:
			_start_scan(actor.local_wait_remaining)
		return true
	if state==State.PATROL:
		patrol_seconds+=delta
		patrol_elapsed+=delta
		# Relief can only start at the route's access junction.
		if _cursor==0 and _stationed()==null and not _incoming() and _can_return():
			var nearest: Node=self
			for peer in _peers():
				if peer.state!=State.PATROL: continue
				if peer.actor.global_position.distance_squared_to(_zone().global_position)<nearest.actor.global_position.distance_squared_to(_zone().global_position): nearest=peer
			# Follow the remaining road circuit to its access junction before returning.
			if nearest==self and _begin_return(): return true
	if pause_remaining > 0.0 and _update_scan(pause_remaining, delta):
		return true
	pause_remaining=maxf(pause_remaining-delta,0.0)
	if pause_remaining>0: return true
	if _steps.is_empty():
		actor._stop_movement()
		return true
	if not actor.has_destination: actor._set_peaceful_destination(_steps[_cursor])
	var status: int=actor._advance_navigation(actor.destination,minf(actor.walking_move_speed(patrol_speed),actor.move_speed),delta)
	if status==actor.NavigationResult.MOVING: return true
	_stop_velocity()
	if status==actor.NavigationResult.FAILED:
		_retries+=1
		pause_remaining=1.0
		if _retries<3: return true
		if state==State.RETURNING_POST:
			# Failed travel is not arrival: release the relief claim and keep the sentry.
			_begin_patrol()
			return true
	else:
		waypoints_reached+=1
		_retries=0
	if state==State.PATROL and _route().observation_indices.has(_cursor):
		var interval := _route().observation_pause
		pause_remaining=randf_range(maxf(interval.x,0.0),maxf(interval.y,interval.x))
		if actor.defense != null and actor.defense.alert.level == actor.defense.alert.Level.SUSPICION:
			pause_remaining *= maxf(suspicion_pause_factor, 0.0)
		if status == actor.NavigationResult.ARRIVED:
			_start_scan(pause_remaining)
	_cursor+=1
	if _cursor<_steps.size(): return true
	if state==State.RETURNING_POST:
		_arrive_post()
	elif state==State.LEAVING_POST:
		_begin_patrol()
	else:
		completed_laps+=1
		_route_change_pending = true
		var incumbent := _stationed()
		if patrol_elapsed>=maxf(minimum_patrol_seconds,0.0) and (incumbent==null or incumbent.duty_remaining==0) and _begin_return(): return true
		_begin_patrol()
	return true

func release_for_incident() -> void:
	# Emergency duties may leave the post vacant until ordinary relief arrives.
	_first_update = false
	actor._stop_movement()

func _select_next_route() -> void:
	var current := _route()
	var access := _access()
	var peers := _peers()
	var active_patrols := {}
	for peer in peers:
		if peer == self or peer.state != State.PATROL:
			continue
		var peer_route: GuardPatrolRoute2D = peer._route()
		active_patrols[peer_route] = active_patrols.get(peer_route, 0) + 1

	var routes: Array[GuardPatrolRoute2D] = []
	var least_patrols := peers.size()
	for candidate in current.get_parent().get_children():
		if not candidate is GuardPatrolRoute2D or candidate == current or candidate == access or candidate.points.size() < 2:
			continue
		var count: int = active_patrols.get(candidate, 0)
		if count < least_patrols:
			routes.clear()
			least_patrols = count
		if count == least_patrols:
			routes.append(candidate)
	if not routes.is_empty():
		route_path = get_path_to(routes.pick_random())
