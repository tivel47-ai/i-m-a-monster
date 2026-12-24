extends Node
const CROSSBOW_TACTICS = preload("res://scripts/crossbow_tactics.gd")
const ASSESSMENT = preload("res://scripts/local_combat_assessment.gd")
const COMBAT_TARGET = preload("res://scripts/local_combat_target.gd")
const RETREAT = preload("res://scripts/guard_retreat.gd")
## Reasonable Defender. All tactical evidence is local; peaceful patrol stays separate.
enum State { PATROL, ALERT_PATROL, INVESTIGATE, SEARCH, COMBAT, RETREAT, ASSIST, GROUP_PATROL, RAISE_ALARM, CHURCH_INSPECTION }
const MEMORY = preload("res://scripts/guard_memory.gd")
const INVESTIGATION = preload("res://scripts/guard_investigation.gd")
const DANGER_CONFIRM_SECONDS := 0.35
const HELP_SWITCH_SECONDS := 1.0
const BOUNDARY_WATCH_SECONDS := 3.0
const REPORTS_PER_DECISION := 2
const VISIBILITY_REFRESH_STEPS := 6
@export var investigation_seconds: float = 90.0
@export var verification_seconds: float = 30.0
@export var enabled: bool = true
@export var decision_interval: float = 0.35
@export var alert_recognition_factor: float = 0.75
@export var memory_seconds: float = 45.0
@export var task_capacity: int = 6
@export var commitment_seconds: float = 2.0
@export var communication_radius: float = 180.0
@export var pursuit_seconds: float = 8.0
@export var pursuit_distance: float = 260.0
@export var territory_margin: float = 180.0
@export var search_radius: float = 75.0
@export var search_seconds: float = 12.0
@export var observation_seconds: float = 1.0
@export var tactical_speed: float = 65.0
@export var retreat_distance: float = 180.0
@export var follower_distance: float = 75.0
@export var follower_wait_seconds: float = 5.0
@export var escort_speed_factor: float = 0.9
@export var recruitment_radius: float = 60.0
@export var witness_contact_radius: float = 24.0
@export var recruitment_interval: float = 4.0
@export var mobilization_seconds: float = 30.0
@export var alliance_wait_seconds: float = 6.0
@export var rendezvous_radius: float = 24.0
@export var alliance_cooldown: float = 12.0
@export var debug_enabled: bool = false
var state: State = State.PATROL
var memory = MEMORY.new()
var active: Dictionary = {}
var followers: Array[Node] = []
var alliance: Dictionary = {}
var cooperation_history: Dictionary = {}
var acknowledgements: Dictionary = {}
var cleared_incidents: Dictionary = {}
var outbox: Array[Dictionary] = []
var pending_reports: Dictionary = {}
var seen_since: Dictionary = {}
var visible_enemies: Array[Node2D] = []
var _close_enemies: Array[Node2D] = []
var local_allies: Array[Node2D] = []
var last_seen_id: int = 0
var last_seen_point: Vector2
var last_seen_time: float = -1.0
var pursuit_started: float = -INF
var pursuit_contact_seconds: float = 0.0
var pursuit_origin: Vector2
var pursuit_target: int = 0
var next_help_switch := 0.0
var pursuit_started_outside_territory := false
var _watch_until := -INF
var retreat_until: float = 0.0
var danger_changed_at := -INF
var danger_sample := false
var confirmed_danger := false
var assessment := ASSESSMENT.new()
var retreat_point: Vector2 = Vector2.INF
var withdrawal := RETREAT.new()
var movement_goal: Vector2 = Vector2.INF
var next_decision: float = 0.0
var next_recruitment: float = 0.0
var recruitment_point: Vector2 = Vector2.INF
var recruitment_until: float = 0.0
var church_inspection_until := -1.0
var church_inspection_route := PackedVector2Array()
var church_inspection_index := -1
var church_observed_seconds := 0.0
var mobilizing: bool = false
var mobilization_started: float = 0.0
var mobilization_goal: Vector2 = Vector2.INF
var mobilization_cursor: int = 0
var next_cooperation: float = 0.0
var visibility_phase: int
var selected_at: float = -100.0
var cohesion_started: float = -1.0
var bell_elapsed: float = 0.0
var rng = RandomNumberGenerator.new()
var investigation: RefCounted
var crossbow: RefCounted
var blocked_ranged_approach := 0
var ranged_approach_retry := 0.0
@onready var actor = get_parent()

func _ready() -> void:
	tactical_speed = actor.tactical_move_speed(tactical_speed)
	if actor.has_mission_crossbow():
		crossbow = CROSSBOW_TACTICS.new(actor)
	rng.randomize()
	visibility_phase = actor.get_instance_id() % VISIBILITY_REFRESH_STEPS
	next_decision = now() + _decision_delay()
	investigation = INVESTIGATION.new(self)
	actor.threat_recognized.connect(observe)
	actor.encounter_started.connect(observe) # physical contact is immediate evidence
	actor.defense.alert.level_changed.connect(_on_alert_changed)
	if actor.defense.alert.level >= actor.defense.alert.Level.ALARM: _on_alert_changed(0, actor.defense.alert.level)

func _on_alert_changed(previous: int, current: int) -> void:
	if is_instance_valid(actor.reinforcement_squad): return
	if current != actor.defense.alert.Level.ALARM:
		church_inspection_until = -1.0
	if current < actor.defense.alert.Level.ALARM or previous >= actor.defense.alert.Level.ALARM: return
	investigation.end("interrupted", "physical village alarm supersedes local response")
	var church_alarm: bool = current == actor.defense.alert.Level.ALARM \
		and actor.defense.alert.bell_source == actor.defense.alert.BellSource.CHURCH
	mobilizing = not church_alarm
	if church_alarm:
		church_inspection_until = now() + investigation_seconds
		church_inspection_index = -1
		church_observed_seconds = 0.0
	mobilization_started = now()
	mobilization_goal = Vector2.INF
	next_recruitment = 0.0
	if not active.is_empty() and active.kind in [State.SEARCH, State.INVESTIGATE, State.GROUP_PATROL]: suspend()

func ready_followers() -> int:
	var count = 0
	for follower in followers:
		if is_instance_valid(follower) and actor.defense.visible(actor, follower.actor, follower_distance) and follower.actor.is_available_for_infection() and follower.mode != follower.Mode.FLEEING: count += 1
	return count

func recruitment_site_safe(point: Vector2) -> bool:
	for report in memory.incidents.values():
		if now() - float(report.observed_at) <= memory_seconds and point.distance_to(report.point) <= search_radius: return false
	return true

func mobilize(delta: float) -> bool:
	if not mobilizing: return false
	if ready_followers() >= 2 or now() - mobilization_started >= mobilization_seconds:
		mobilizing = false
		mobilization_goal = Vector2.INF
		return false
	set_state(State.ALERT_PATROL)
	if maintain_followers(): return true
	recruit()
	if ready_followers() >= 2:
		mobilizing = false
		return false
	if recruitment_point.is_finite() and now() < recruitment_until:
		if actor.global_position.distance_to(recruitment_point) <= recruitment_radius * 0.8:
			halt(true)
			next_recruitment = now()
		else: move_to(recruitment_point, delta)
		return true
	# Known public places are map knowledge. No global scan of civilian positions.
	if not mobilization_goal.is_finite():
		var anchors: Array[Vector2] = []
		var points = actor.get_node_or_null(actor.points_of_interest_path)
		if points != null:
			for marker in points.get_children():
				if marker is Marker2D and marker.is_in_group("civilian_social_points") and territory_distance(marker.global_position) <= territory_margin and recruitment_site_safe(marker.global_position) and actor.defense.reachable(actor, marker.global_position): anchors.append(marker.global_position)
		if anchors.is_empty():
			var route = actor.guard_patrol._route() if actor.guard_patrol != null else null
			if route != null:
				for point in route.world_points():
					if recruitment_site_safe(point): anchors.append(point)
		if not anchors.is_empty():
			mobilization_goal = anchors[mobilization_cursor % anchors.size()]
			mobilization_cursor += 1
	if mobilization_goal.is_finite():
		var result = move_to(mobilization_goal, delta)
		if result != actor.NavigationResult.MOVING: mobilization_goal = Vector2.INF
	return true


func inspect_church(delta: float) -> bool:
	if church_inspection_until < 0.0:
		return false
	if church_inspection_index < 0:
		church_inspection_route = actor.defense.last_stand.church_search_route(actor)
		church_inspection_index = 0
	if now() >= church_inspection_until or church_inspection_index >= church_inspection_route.size():
		church_inspection_until = -1.0
		halt()
		return false
	set_state(State.CHURCH_INSPECTION)
	recruit(false)
	var result := move_to(church_inspection_route[church_inspection_index], delta)
	if result == actor.NavigationResult.ARRIVED:
		church_observed_seconds += delta
	else:
		church_observed_seconds = 0.0
	if result == actor.NavigationResult.FAILED or church_observed_seconds >= observation_seconds:
		church_inspection_index += 1
		church_observed_seconds = 0.0
	return true

func now() -> float:
	return actor.defense.elapsed

func _decision_delay() -> float:
	var ticks_per_second := Engine.physics_ticks_per_second
	var interval := maxi(roundi(decision_interval * ticks_per_second), 1)
	var phase := actor.get_instance_id() % interval
	var remaining := posmod(phase - Engine.get_physics_frames(), interval)
	return (remaining if remaining > 0 else interval) / float(ticks_per_second) - 0.000001

func _report(id: Variant, point: Vector2, count: int, help: bool = false) -> Dictionary:
	var report := {"incident": id, "point": point, "count": count, "help": help, "source": actor.get_instance_id(), "observed_at": now(), "credibility": 1.0, "relay": 0}
	if id is int and id > 0 and actor.threat_detection.knows_exposure(instance_from_id(id)):
		report.kind = &"exposed_infection"
	return report

func observe(target: Node2D) -> void:
	if is_instance_valid(actor.reinforcement_squad): return
	if not enabled: return
	if not actor.threat_detection._is_visible_target(target): return
	last_seen_id = target.get_instance_id()
	actor.defense.alert.confirm_threat(actor, last_seen_id)
	if not seen_since.has(last_seen_id): next_decision = 0.0
	seen_since[last_seen_id] = now()
	last_seen_point = target.global_position
	last_seen_time = now()
	for task in memory.tasks.duplicate():
		if task.kind == State.SEARCH and task.incident == last_seen_id:
			memory.finish(task, "completed", "target personally reacquired; threat still active")
			if not active.is_empty() and active.id == task.id: active = {}
	var report = _report(last_seen_id, last_seen_point, maxi(visible_enemies.size(), 1))
	var previous: Dictionary = memory.incidents.get(last_seen_id, {})
	if not previous.is_empty():
		report.help = previous.get("help", false)
		if previous.source != actor.get_instance_id() or int(previous.get("relay", 0)) > 0:
			memory.incidents.erase(last_seen_id) # genuine personal reconfirmation
	if not memory.remember(report, now()) and memory.incidents.has(last_seen_id):
		# Continuing actual observation renews personal evidence, but does not
		# produce repeated assistance messages or fresh hearsay downstream.
		memory.incidents[last_seen_id].observed_at = now()
	# Received reports can replace the incident in tactical memory. Compare
	# broadcasts with our own last published sighting instead.
	if memory.remember_published_sighting(report, now()):
		_queue_report(report)

func receive_message(message: Dictionary, sender: Node2D) -> bool:
	if is_instance_valid(actor.reinforcement_squad): return false
	if message.get("kind", "") == "corpse": return receive_corpse(message, sender)
	if not enabled or not actor.local_warning.communication_enabled or not actor.is_alive() or not is_instance_valid(sender) or sender == actor or sender.defense != actor.defense:
		return false
	if not sender.is_alive() or actor.global_position.distance_to(sender.global_position) > minf(communication_radius, actor.local_warning.hearing_radius): return false
	if message.get("ack", false):
		# An acknowledgement contains no enemy observation and cannot be relayed.
		if not memory.incidents.has(message.incident): return false
		acknowledgements[message.incident] = now()
		return true
	if int(message.get("relay", 0)) > 1: return false
	if not memory.valid_report(message, now()): return false
	if message.get("kind") == &"exposed_infection":
		var carrier := instance_from_id(int(message.incident)) as Node2D
		if carrier == actor or sender.interior_building != actor.interior_building or not sender.threat_detection.knows_exposure(carrier):
			return false
		if actor.threat_detection.learn_exposure(carrier): next_decision = 0.0
	if cleared_incidents.has(message.incident) and float(message.observed_at) <= float(cleared_incidents[message.incident]): return false
	var relay_level := int(message.get("relay", 0))
	var first_report: bool = not memory.incidents.has(message.incident)
	var new_evidence: bool = memory.accept_delivery(message) and memory.remember(message, now())
	if new_evidence: acknowledgements.erase(message.incident)
	var civilian_witness = message.get("kind") != &"exposed_infection" and sender.escort != null and sender.escort.report_to_guard_enabled and sender.escort.can_recruit() and not is_instance_valid(sender.escort.leader) and int(message.get("source", 0)) == sender.get_instance_id()
	if (message.get("witness", false) or civilian_witness) and sender.escort != null and actor.defense.alert.level < actor.defense.alert.Level.ALARM:
		var reporter = sender.escort.reporter
		var new_meeting := false
		if investigation.phase == investigation.Phase.NONE and reporter.has_live_report() and reporter.report.incident == message.incident:
			new_meeting = investigation.begin(message, sender)
		if new_evidence and first_report and civilian_witness and not new_meeting and relay_level == 0:
			actor.local_warning.notice_eyewitness(message)
		if new_evidence or new_meeting: actor.defense.alert.report_delivered(sender, actor, message)
		return new_evidence or new_meeting
	if not new_evidence: return false
	var kind = State.ASSIST if message.get("help", false) else State.INVESTIGATE
	var task = memory.offer(kind, message, now())
	if not task.is_empty() and kind == State.ASSIST and message.get("retreating", false) and message.has("caller_point"):
		# Cover an ally's reported withdrawal point instead of charging the
		# enemy position. The report is a snapshot, not a live ally tracker.
		if actor.defense.reachable(actor, message.caller_point):
			task.point = message.caller_point
			task.support_mode = "cover_withdrawal"
	if relay_level == 0:
		var relay = message.duplicate(true)
		relay.relay = 1
		_queue_report(relay)
	actor.defense.alert.report_delivered(sender, actor, message)
	return true

func receive_eyewitness(message: Dictionary, sender: Node2D) -> bool:
	if is_instance_valid(actor.reinforcement_squad): return false
	if message.get("kind", "") == "corpse": return receive_corpse(message, sender)
	if sender.escort == null or sender.defense != actor.defense or not sender.is_available_for_infection(): return false
	if not sender.local_warning.communication_enabled or not actor.local_warning.communication_enabled: return false
	if not message.has("point") or not message.has("incident") or not message.has("observed_at"): return false
	if int(message.incident) <= 0 or not sender.local_warning._valid_position(message.point) or float(message.observed_at) > now() + 0.1: return false
	if not actor.defense.visible(actor, sender, recruitment_radius) or now() - float(message.observed_at) > memory_seconds: return false
	if message.get("kind") == &"exposed_infection": return receive_message(message, sender)
	if not investigation.begin(message, sender): return false
	memory.remember(message, now())
	actor.defense.alert.report_delivered(sender, actor, message)
	return true

func hear_break_in(incident: int, point: Vector2) -> bool:
	if is_instance_valid(actor.reinforcement_squad): return false
	if not enabled or actor.defense == null or not actor.defense.reachable(actor, point):
		return false
	var report := _report(incident, point, 1)
	report.kind = &"break_in"
	report.credibility = 0.6
	var task: Dictionary = memory.offer(State.INVESTIGATE, report, now())
	if not task.is_empty() and not memory.tasks.has(active):
		next_decision = 0.0
	return not task.is_empty()


func sense() -> void:
	visible_enemies.clear()
	local_allies.clear()
	if not actor.threat_detection.detection_enabled: return
	var candidates = actor.defense.nearby(actor, actor.threat_detection.detection_radius, 2 | 8)
	for carrier in actor.threat_detection.known_exposed_threats():
		if not candidates.has(carrier): candidates.append(carrier)
	var present: Dictionary = {}
	for other in candidates:
		if actor.threat_detection.knows_exposure(other):
			if actor.threat_detection._is_visible_target(other): visible_enemies.append(other)
		elif other.is_in_group("player_units"):
			if not actor.threat_detection._is_visible_target(other): continue
			var id: int = other.get_instance_id()
			present[id] = true
			if not seen_since.has(id):
				var factor = alert_recognition_factor if actor.defense.alert.level >= actor.defense.alert.Level.SUSPICION else 1.0
				seen_since[id] = now() + rng.randf_range(actor.threat_detection.recognition_delay_min, actor.threat_detection.recognition_delay_max) * maxf(factor, 0.0)
			if (now() >= float(seen_since[id]) or actor.get_recognized_threat() == other
				or (crossbow != null and crossbow.remembers(other, now()))):
				visible_enemies.append(other)
		elif other.has_method("is_alive") and other.is_alive() and actor.defense.visible(actor, other, actor.threat_detection.detection_radius):
			local_allies.append(other)
	for id in seen_since.keys():
		if not present.has(id): seen_since.erase(id)
	if is_instance_valid(actor.reinforcement_squad): return
	for enemy in visible_enemies: observe(enemy)
	actor.defense.alert.observe_combat(actor, actor)
	for ally in available_local_allies():
		actor.defense.alert.observe_combat(actor, ally)
	# A target's death is only resolved when directly visible at this location.
	for other in candidates:
		if other.has_method("is_alive") and not other.is_alive() and actor.threat_detection.can_see(other):
			for task in memory.tasks.duplicate():
				if task.incident == other.get_instance_id(): memory.finish(task, "completed", "personally observed death")

func dangerous() -> bool:
	if actor.defense.uses_local_assessment():
		assessment.evaluate(actor, visible_enemies, local_allies)
		return assessment.level == ASSESSMENT.Level.CRITICAL
	var defenders = known_support()
	var incoming = 0.0
	if actor.defense.guard_group_combat:
		# Groups can hold against one extra enemy. Only immediate attacks can
		# threaten the guard's own health while allies occupy the rest.
		if visible_enemies.size() > defenders + int(defenders > 1):
			return true
		for enemy in visible_enemies:
			if not is_instance_valid(enemy) or actor.threat_detection.knows_exposure(enemy):
				continue
			var reach: float = enemy.INFECTION_DISTANCE
			if (
				actor.global_position.distance_squared_to(enemy.global_position) <= reach * reach
				and (not is_instance_valid(enemy.aggro_target) or enemy.aggro_target == actor)
			):
				incoming += float(enemy.attack_damage)
		return incoming > 0.0 and actor.current_health <= incoming
	for enemy in visible_enemies:
		if not actor.threat_detection.knows_exposure(enemy): incoming += float(enemy.attack_damage)
	return visible_enemies.size() > defenders or (incoming > 0 and actor.current_health <= incoming * maxf(actor.attack_interval, 1.0))

func update_confirmed_danger() -> void:
	var sample := dangerous()
	if sample != danger_sample:
		danger_sample = sample
		danger_changed_at = now()
	elif now() - danger_changed_at >= DANGER_CONFIRM_SECONDS:
		confirmed_danger = sample

func danger_response_active() -> bool:
	return confirmed_danger if actor.defense.guard_group_combat else dangerous()

func avoids_engagement() -> bool:
	# Спутники читают подтверждённое решение лидера без пересчёта на каждом кадре.
	return confirmed_danger if actor.defense.uses_local_assessment() else dangerous()

func known_support() -> int:
	var defenders := 1
	var incoming := 0.0
	for enemy in visible_enemies: incoming = maxf(incoming, enemy.attack_damage)
	for ally in available_local_allies():
		if ally.guard_ai != null or (ally.escort != null and ally.escort.leader == self and ally.escort.armed):
			# Injured companions remain group members but aren't treated as a
			# fresh defender simply because they are physically present.
			if ally.current_health > incoming: defenders += 1
	return defenders


func available_local_allies() -> Array[Node2D]:
	return local_allies.filter(func(ally):
		return (is_instance_valid(ally) and not ally.is_queued_for_deletion() and ally.is_alive()
			and not is_instance_valid(ally.interior_building)))

func set_state(value: State) -> void:
	if state == value: return
	if debug_enabled: print(actor.name, " GUARD ", State.keys()[state], " -> ", State.keys()[value])
	if value not in [State.PATROL, State.ALERT_PATROL]:
		actor._stop_movement()
		movement_goal = Vector2.INF
	state = value

func peaceful_duty() -> bool:
	return (state in [State.PATROL, State.ALERT_PATROL] and active.is_empty() and alliance.is_empty()
		and (visible_enemies.is_empty() or _watch_finished()) and actor.defense.alert.level < actor.defense.alert.Level.ALARM)

func suspend() -> void:
	if not active.is_empty() and memory.tasks.has(active): active.status = "interrupted"
	if not alliance.is_empty(): alliance.task.status = "interrupted"
	active = {}

func halt(preserve_goal: bool = false) -> void:
	actor.has_destination = false
	actor.velocity = Vector2.ZERO
	actor.navigation_agent.velocity = Vector2.ZERO
	if not preserve_goal: movement_goal = Vector2.INF

func movement_speed() -> float:
	var squad: Node = actor.reinforcement_squad
	if is_instance_valid(squad) and squad.mode == squad.Mode.MARCH:
		return actor.walking_move_speed(actor.base_tactical_move_speed(tactical_speed))
	var speed := tactical_speed
	if state == State.RETREAT:
		speed = actor.running_move_speed(actor.base_tactical_move_speed(tactical_speed))
	for follower in followers:
		if is_instance_valid(follower) and follower.mode != follower.Mode.FLEEING:
			speed = minf(speed, follower.movement_speed * escort_speed_factor)
	return speed

func move_to(point: Vector2, delta: float, pace := -1.0) -> int:
	if actor.global_position.distance_to(point) <= actor.arrival_tolerance:
		halt()
		return actor.NavigationResult.ARRIVED
	if not movement_goal.is_finite() or movement_goal.distance_to(point) > 8.0 or not actor.has_destination:
		if not actor.defense.reachable(actor, point): return actor.NavigationResult.FAILED
		if pace < 0.0: actor._stop_movement()
		actor._set_peaceful_destination(point)
		movement_goal = point
	if pace >= 0.0:
		return actor._advance_navigation(movement_goal, pace, delta)
	return actor._advance_navigation(point, movement_speed(), delta)


func _select_combat_target(decision := true) -> Node2D:
	var enemy := visible_enemies[0]
	if not actor.defense.guard_group_combat:
		return enemy
	var current := instance_from_id(pursuit_target) as Node2D
	if is_instance_valid(current) and visible_enemies.has(current) and actor.threat_detection._is_visible_target(current):
		if decision and visible_enemies.size() > 1 and COMBAT_TARGET.enabled(actor):
			# Вне дальности выстрела проверяем цели с места с теми же приоритетами.
			var seek_shot := crossbow != null and not _can_hold_fire(current) and now() >= next_help_switch
			var preferred := COMBAT_TARGET.choose(actor, visible_enemies, null if seek_shot else current)
			if seek_shot and not _can_hold_fire(preferred):
				return current
			if (preferred != current and (now() >= next_help_switch or preferred.aggro_target == actor)
					and _can_switch_to(preferred)):
				# При перехвате сохраняются исходная точка и время текущей погони.
				pursuit_target = preferred.get_instance_id()
				next_help_switch = now() + HELP_SWITCH_SECONDS
				return preferred
		return current
	if visible_enemies.size() > 1 and COMBAT_TARGET.enabled(actor):
		# Между решениями часть списка могла скрыться за препятствием.
		var candidates := visible_enemies if decision else visible_enemies.filter(actor.threat_detection._is_visible_target)
		return COMBAT_TARGET.choose(actor, candidates)
	var closest := _combat_target_score(enemy)
	for candidate in visible_enemies:
		var score := _combat_target_score(candidate)
		if score < closest and actor.threat_detection._is_visible_target(candidate):
			enemy = candidate
			closest = score
	return enemy


func _combat_target_score(enemy: Node2D) -> float:
	var distance: float = actor.global_position.distance_to(enemy.global_position)
	var support: float = actor.guard_support_priority()
	if support > 0.0:
		for ally in local_allies:
			if is_instance_valid(ally) and ally.encounter_participants.has(enemy) and actor.threat_detection.can_see(ally):
				return distance - support
	return distance


func _pursuit_time_left() -> bool:
	return pursuit_started == -INF or now() - pursuit_started - pursuit_contact_seconds <= pursuit_seconds


func _within_pursuit_area(point: Vector2, inspecting := false) -> bool:
	return (pursuit_origin.distance_to(point) <= actor.guard_pursuit_limit(pursuit_distance)
		and (pursuit_started_outside_territory or inspecting or territory_distance(point) <= territory_margin))


func _can_pursue(enemy: Node2D) -> bool:
	var point := enemy.global_position
	var local_inspection: bool = (
		investigation.phase != investigation.Phase.NONE
		and point.distance_to(investigation.origin) <= search_radius * 2.0
		and now() - investigation.started <= investigation_seconds
	)
	var local_assault: bool = enemy.is_in_group("player_units") and enemy.is_assaulting_building() and actor.global_position.distance_to(point) <= search_radius
	return ((_pursuit_time_left() or local_inspection or local_assault)
		and _within_pursuit_area(point, local_inspection))


func _can_switch_to(candidate: Node2D) -> bool:
	if not _can_hold_fire(candidate) and not _can_pursue(candidate):
		return false
	if not actor.defense_ranged_weapon and actor._uses_local_melee_route(candidate):
		return actor.melee_route.try_target(actor, candidate, actor.melee_reach(),
			pursuit_origin, actor.guard_pursuit_limit(pursuit_distance))
	return true


func _distribute_melee_target(enemy: Node2D) -> Node2D:
	if visible_enemies.size() < 2 or now() < next_help_switch:
		return enemy
	var other := COMBAT_TARGET.free_opponent(actor, enemy, visible_enemies, local_allies)
	if (other == null or not _can_pursue(other) or not actor._uses_local_melee_route(other)
			or not actor.melee_route.try_target(actor, other, actor.melee_reach(),
				pursuit_origin, actor.guard_pursuit_limit(pursuit_distance), true)):
		return enemy
	# Ответный удар по союзнику не должен тут же развернуть второго бойца.
	pursuit_target = other.get_instance_id()
	next_help_switch = now() + HELP_SWITCH_SECONDS
	return other


func _try_other_combat_target(enemy: Node2D, delta: float) -> bool:
	var alternatives := visible_enemies.filter(func(candidate: Node2D) -> bool:
		return candidate != enemy and actor.threat_detection._is_visible_target(candidate)
	)
	var local := COMBAT_TARGET.enabled(actor)
	if not local:
		alternatives.sort_custom(func(a: Node2D, b: Node2D) -> bool:
			return _combat_target_score(a) < _combat_target_score(b)
		)
	for attempt in mini(3, alternatives.size()):
		var candidate: Node2D = COMBAT_TARGET.choose(actor, alternatives) if local else alternatives[attempt]
		if local:
			alternatives.erase(candidate)
		if not _can_switch_to(candidate):
			continue
		var limit: float = actor.guard_pursuit_limit(pursuit_distance)
		if engage_target(candidate, delta, pursuit_origin, limit):
			pursuit_target = candidate.get_instance_id()
			next_help_switch = now() + HELP_SWITCH_SECONDS
			return true
	return false


func _can_hold_fire(enemy: Node2D) -> bool:
	return crossbow != null and actor.global_position.distance_to(enemy.global_position) <= actor.defense_weapon_range


func _wait_at_firing_position(enemy: Node2D) -> bool:
	if (crossbow == null or actor.has_destination or not actor.velocity.is_zero_approx()
			or not COMBAT_TARGET.enabled(actor)):
		return false
	# Дальность выстрела остаётся строгой. До следующего решения можно
	# дождаться возврата цели на границе или проверить других противников.
	var excess: float = actor.global_position.distance_to(enemy.global_position) - actor.defense_weapon_range
	return excess > 0.0 and (visible_enemies.size() > 1 or (state == State.COMBAT and excess <= actor.arrival_tolerance))


func engage_target(enemy: Node2D, delta: float, origin: Vector2, limit: float) -> bool:
	set_state(State.COMBAT)
	var distance: float = actor.global_position.distance_to(enemy.global_position)
	if actor.defense_ranged_weapon:
		if distance <= actor.defense_weapon_range:
			return hold_for_bolt(enemy)
		if crossbow != null:
			var id := enemy.get_instance_id()
			if id == blocked_ranged_approach and now() < ranged_approach_retry:
				return false
			# Stop at the first firing opportunity instead of closing to melee.
			var point: Vector2 = enemy.global_position.move_toward(actor.global_position, actor.defense_weapon_range - actor.arrival_tolerance)
			var result := move_to(point, delta)
			if result != actor.NavigationResult.FAILED:
				return true
			# An obstacle can make the direct firing point unreachable. Follow
			# the existing approach route and check firing range on each step.
			if origin.distance_to(enemy.global_position) <= limit:
				if move_to(actor.defense.combat_approach(actor, enemy, movement_goal), delta) != actor.NavigationResult.FAILED:
					return true
			halt()
			blocked_ranged_approach = id
			ranged_approach_retry = now() + decision_interval
			return false
	if distance <= actor.melee_reach():
		return actor.try_melee_contact(enemy)
	if actor._uses_local_melee_route(enemy):
		if not actor._advance_melee_route(enemy, movement_speed(), delta, origin, limit):
			halt()
			return false
	else:
		var result := move_to(actor.defense.combat_approach(actor, enemy, movement_goal), delta)
		if result != actor.NavigationResult.MOVING:
			halt()
			return false
	return true


func hold_for_bolt(enemy: Node2D) -> bool:
	if actor.has_destination or not actor.velocity.is_zero_approx():
		halt()
		return true
	return actor.try_fire_defense_bolt(enemy)


func crossbow_disengage(delta: float, enemies: Array[Node2D], allies: Array[Node2D],
		assignment: Array, allowed: Callable) -> bool:
	if crossbow == null:
		return false
	if crossbow.step(now(), delta, enemies, allies, assignment, allowed, move_to, halt, decision_interval):
		set_state(State.COMBAT)
		if not crossbow.goal.is_finite(): next_decision = now()
		return true
	return false


func can_step_back(point: Vector2) -> bool:
	# Use the same territory rule as pursuit, without adopting a new anchor
	# when a different target appears during this combat episode.
	return (actor.guard_patrol == null or territory_distance(point) <= territory_margin
		or (crossbow.episode_origin.is_finite()
			and territory_distance(point) <= territory_distance(crossbow.episode_origin)))

func finish(status: String, reason: String) -> void:
	memory.finish(active, status, reason)
	active = {}
	halt()
	bell_elapsed = 0.0

func offer_alarm(report: Dictionary) -> void:
	if actor.defense.alert.level >= actor.defense.alert.Level.ALARM or not is_instance_valid(actor.defense.bell): return
	var task = memory.offer(State.RAISE_ALARM, report, now())
	if not task.is_empty(): task.point = actor.defense.alarm_point(actor)

func has_confirmed_death_alarm() -> bool:
	return memory.tasks.any(func(pending):
		return pending.kind == State.RAISE_ALARM and pending.report.get("confirmed_death", false))

func raise_alarm_for_confirmed_death(report: Dictionary) -> bool:
	if not actor.autonomous_movement_enabled: return false
	if has_confirmed_death_alarm(): return true
	var point: Vector2 = actor.defense.alarm_point(actor)
	if not point.is_finite(): return false
	var alarm_report := report.duplicate(true)
	alarm_report.incident = -int(report.incident)
	alarm_report.observed_at = now()
	alarm_report.confirmed_death = true
	var task = memory.offer(State.RAISE_ALARM, alarm_report, now())
	if task.is_empty(): return false
	task.point = point
	investigation.end("interrupted", "personally confirmed death requires the bell")
	end_cooperation("interrupted")
	suspend()
	active = task
	active.status = "active"
	selected_at = now()
	bell_elapsed = 0.0
	return true

func call_help() -> void:
	if visible_enemies.is_empty(): return
	var report = _report(last_seen_id, last_seen_point, visible_enemies.size(), true)
	report.retreating = danger_sample if actor.defense.uses_local_assessment() else dangerous()
	report.caller_point = actor.global_position
	# Only materially changed observations go onto the wire.
	if memory.remember(report, now()): _queue_report(report)

func _queue_report(report: Dictionary) -> void:
	var key := _report_key(report)
	var pending: Dictionary = pending_reports.get(key, {})
	if pending.is_empty():
		pending_reports[key] = report
		if report.get("help", false):
			var first_warning := outbox.find_custom(func(message: Dictionary) -> bool:
				return not message.get("help", false)
			)
			if first_warning >= 0:
				outbox.insert(first_warning, report)
				return
		outbox.append(report)
	elif float(report.observed_at) >= float(pending.observed_at):
		# Keep the dictionary in its queue position, including for reports
		# with optional fields that disappeared in the newer observation.
		pending.clear()
		pending.merge(report)

func _report_key(report: Dictionary) -> String:
	return "%s:%s:%s" % [report.incident, report.get("help", false), report.get("relay", 0)]

func _send_reports() -> void:
	if outbox.is_empty():
		return
	var reports: Array[Dictionary] = []
	var sent := 0
	while sent < REPORTS_PER_DECISION and not outbox.is_empty():
		var message: Dictionary = outbox.pop_front()
		pending_reports.erase(_report_key(message))
		if memory.valid_report(message, now()):
			reports.append(message)
			sent += 1
	if not reports.is_empty():
		actor.defense.broadcast_reports(actor, reports, communication_radius)

func score(task: Dictionary) -> float:
	var distance: float = actor.global_position.distance_to(task.point)
	if not actor.defense.reachable(actor, task.point): return -INF
	if task.kind == State.RAISE_ALARM and task.report.get("confirmed_death", false): return INF
	var urgency = float(task.report.get("count", 1)) * float(task.report.get("credibility", 0.5))
	var value = urgency * 3.0 - distance / maxf(tactical_speed, 1.0)
	if task.kind == State.RAISE_ALARM: value += urgency * 2.0 + memory.incidents.size()
	elif task.kind == State.ASSIST:
		value += 5.0
		if acknowledgements.has(task.incident) and now() - float(acknowledgements[task.incident]) < memory_seconds: value -= 5.0
		if urgency > known_support(): value -= 10.0
	elif task.kind == State.SEARCH: value += 1.0
	return value

func choose_task() -> void:
	if not active.is_empty() and not memory.tasks.has(active): active = {}
	var best = active if active.is_empty() or active.kind != State.GROUP_PATROL else {}
	var best_score = score(best) if not best.is_empty() else -INF
	for task in memory.tasks.duplicate():
		if task.get("inspection", false): continue
		if task.kind == State.GROUP_PATROL: continue # executed via locally agreed objective
		if actor.defense.alert.level >= actor.defense.alert.Level.ALARM and ready_followers() == 0 and task.kind in [State.SEARCH, State.INVESTIGATE] and task.report.get("kind", "") != &"break_in":
			if not active.is_empty() and active.id == task.id:
				task.status = "interrupted"
				active = {}
				best = {}
				best_score = -INF
			continue # no voluntary lone search after the village has been alerted
		if task.kind == State.ASSIST and acknowledgements.has(task.incident) and int(task.report.get("count", 1)) <= known_support():
			memory.finish(task, "canceled", "locally acknowledged support is sufficient")
			continue
		var safe_cover = task.get("support_mode", "") == "cover_withdrawal" and task.point.distance_to(task.report.point) > search_radius
		if task.kind == State.ASSIST and float(task.report.get("count", 1)) > known_support() and not safe_cover:
			memory.finish(task, "canceled", "intervention too dangerous with known support")
			continue
		if task.kind == State.RAISE_ALARM and actor.defense.alert.level >= actor.defense.alert.Level.ALARM:
			memory.finish(task, "canceled", "bell already sounded")
			continue
		var value = score(task)
		if value == -INF:
			memory.finish(task, "infeasible", "no accessible route")
			continue
		if value > best_score + (1.0 if not best.is_empty() else 0.0):
			best = task
			best_score = value
	if best.is_empty():
		active = {}
		return
	if not active.is_empty() and best.id != active.id and best_score != INF and now() - selected_at < commitment_seconds: return
	if active.is_empty() or best.id != active.id:
		suspend()
		active = best
		active.status = "active"
		selected_at = now()
		movement_goal = Vector2.INF
		if active.kind == State.ASSIST:
			actor.defense.broadcast(actor, {"ack": true, "incident": active.incident}, communication_radius)

func _lost_contact() -> void:
	if actor.is_in_collision():
		return
	if last_seen_id != 0:
		# У погибшего зомби уже снят слой коллизий. В выборке sense его может не быть.
		var last := instance_from_id(last_seen_id) as Node2D
		if is_instance_valid(last) and not last.is_alive() and actor.threat_detection.can_see(last):
			for task in memory.tasks.duplicate():
				if task.incident == last_seen_id and not task.get("inspection", false):
					memory.finish(task, "completed", "personally observed death")
			last_seen_id = 0
		elif pursuit_target != 0 and (not _pursuit_time_left() or not _within_pursuit_area(last_seen_point)):
			# Поиск не должен продолжать погоню за её пределами.
			last_seen_id = 0
		elif investigation.phase == investigation.Phase.NONE:
			start_search()
	if pursuit_target == 0 or now() - last_seen_time < commitment_seconds:
		return
	if active.get("kind") == State.SEARCH and memory.tasks.has(active):
		return
	pursuit_target = 0
	pursuit_started = -INF
	pursuit_contact_seconds = 0.0
	_watch_until = -INF


func start_search() -> void:
	if last_seen_id == 0 or now() - last_seen_time > memory_seconds: return
	for task in memory.tasks:
		if task.kind == State.SEARCH: return # one temporary area only
	var report: Dictionary = memory.incidents.get(last_seen_id, {})
	if report.is_empty(): return
	var bounded := COMBAT_TARGET.enabled(actor)
	if bounded:
		report = report.duplicate()
		report.point = last_seen_point
		report.observed_at = last_seen_time
	var task = memory.offer(State.SEARCH, report, now())
	if task.is_empty(): return
	task.points = actor.defense.sample_points(actor, last_seen_point, search_radius)
	if bounded and pursuit_target != 0:
		for i in range(task.points.size() - 1, -1, -1):
			if not _within_pursuit_area(task.points[i]):
				task.points.remove_at(i)
	task.look = 0.0
	last_seen_id = 0

func territory_distance(point: Vector2) -> float:
	var route = actor.guard_patrol._route() if actor.guard_patrol != null else null
	if route == null: return 0.0
	var distance = INF
	var points: PackedVector2Array = route.world_points()
	for index in range(points.size()):
		var closest = Geometry2D.get_closest_point_to_segment(point, points[index], points[(index + 1) % points.size()])
		distance = minf(distance, point.distance_to(closest))
	return distance

func retreat_destination() -> Vector2:
	if COMBAT_TARGET.enabled(actor):
		var remaining := maxf(retreat_until - now(), 0.0)
		return withdrawal.choose(self, minf(retreat_distance, movement_speed() * remaining))
	var choices = actor.defense.sample_points(actor, actor.global_position, retreat_distance, 8)
	var allies := available_local_allies()
	for ally in allies:
		if ally.guard_ai != null and actor.defense.reachable(actor, ally.global_position): choices.append(ally.global_position)
	var post = actor.guard_patrol.get_node_or_null(actor.guard_patrol.post_center_path) if actor.guard_patrol != null else null
	if post != null and actor.defense.reachable(actor, post.global_position): choices.append(post.global_position)
	var best = Vector2.INF
	var best_value = -INF
	for point in choices:
		var value = -actor.global_position.distance_to(point) * 0.2
		for enemy in visible_enemies:
			value += point.distance_to(enemy.global_position)
			var ray = PhysicsRayQueryParameters2D.create(point, enemy.global_position, 1, [actor.get_rid()])
			if not actor.get_world_2d().direct_space_state.intersect_ray(ray).is_empty(): value += retreat_distance
		for ally in allies:
			if ally.guard_ai != null: value -= point.distance_to(ally.global_position) * 0.2
		if value > best_value:
			best = point
			best_value = value
	return best

func _check_withdrawal() -> void:
	withdrawal.observe(self)
	if state != State.RETREAT or not retreat_point.is_finite():
		return
	if now() >= retreat_until or actor.global_position.distance_to(retreat_point) <= actor.arrival_tolerance:
		retreat_point = Vector2.INF
		return
	if withdrawal.route_clear(actor, retreat_point):
		return
	# Обход перекрыт. Единственная поправка не продлевает отход.
	halt()
	retreat_point = Vector2.INF if withdrawal.redirected else retreat_destination()
	withdrawal.redirected = true


func _hold_after_retreat() -> void:
	set_state(State.RETREAT)
	halt()
	if crossbow != null and not actor.is_in_collision():
		for enemy in visible_enemies:
			if _can_hold_fire(enemy) and actor.try_fire_defense_bolt(enemy):
				break


func maintain_followers() -> bool:
	var missing = false
	# Never pass freed objects to has/erase on a typed Array.
	for index in range(followers.size() - 1, -1, -1):
		if not is_instance_valid(followers[index]): followers.remove_at(index)
	for follower in followers.duplicate():
		# No remote death knowledge: only inspect a follower while actually visible.
		if actor.defense.visible(actor, follower.actor, communication_radius):
			if not follower.actor.is_alive():
				follower.release("observed death")
				continue
		if follower.mode == follower.Mode.FLEEING:
			if not active.is_empty() and active.kind == State.ASSIST: missing = true
			continue
		if not actor.defense.visible(actor, follower.actor, follower_distance): missing = true
	if not missing:
		cohesion_started = -1.0
		return false
	if cohesion_started < 0: cohesion_started = now()
	if now() - cohesion_started < follower_wait_seconds:
		halt(true) # waiting must not discard the territorial destination every frame
		return true
	if not active.is_empty() and active.kind == State.ASSIST:
		finish("canceled", "whole group cannot reunite for assistance")
	# Still-current membership stays reserved until its own separation rule ends.
	return false

func recruit(allow_detour := true) -> void:
	if now() < next_recruitment or actor.defense.alert.level < actor.defense.alert.Level.ALARM: return
	next_recruitment = now() + recruitment_interval
	recruitment_point = Vector2.INF
	if followers.size() >= 2: return
	if dangerous() or not visible_enemies.is_empty(): return
	var closest = INF
	for other in actor.defense.nearby(actor, communication_radius):
		if followers.size() >= 2: break
		if other.escort == null or not other.escort.can_recruit() or is_instance_valid(other.escort.leader) or now() < other.escort.next_invitation: continue
		if not actor.defense.visible(actor, other, communication_radius): continue
		var distance = actor.global_position.distance_to(other.global_position)
		if distance <= recruitment_radius:
			other.escort.invite(self)
		elif allow_detour and distance < closest and territory_distance(other.global_position) <= territory_margin and recruitment_site_safe(other.global_position) and actor.defense.reachable(actor, other.global_position):
			closest = distance
			recruitment_point = other.global_position # local snapshot, not a remote civilian tracker
			recruitment_until = now() + recruitment_interval
	if followers.size() >= 2: recruitment_point = Vector2.INF

func propose_cooperation(peer: Node, report: Dictionary) -> bool:
	if peer == self or not alliance.is_empty() or not peer.alliance.is_empty() or now() < next_cooperation or peer.now() < peer.next_cooperation: return false
	if actor.defense.alert.level < actor.defense.alert.Level.ALARM or not actor.defense.visible(actor, peer.actor, communication_radius): return false
	if not actor.is_available_for_infection() or not peer.actor.is_available_for_infection(): return false
	if cooperation_history.has(report.incident) and float(cooperation_history[report.incident]) >= float(report.observed_at): return false
	if peer.cooperation_history.has(report.incident) and float(peer.cooperation_history[report.incident]) >= float(report.observed_at): return false
	# A waypoint proposal cannot smuggle a second inherited relay.
	if not peer.memory.incidents.has(report.incident):
		var outgoing = report.duplicate(true)
		if outgoing.source != actor.get_instance_id():
			if int(outgoing.get("relay", 0)) >= 1: return false
			outgoing.relay = 1
		if not peer.receive_message(outgoing, actor): return false
	var points = actor.defense.sample_points(actor, report.point, search_radius, 8)
	var selected = Vector2.INF
	for point in points:
		if territory_distance(point) > territory_margin or peer.territory_distance(point) > peer.territory_margin: continue
		if not actor.defense.reachable(peer.actor, point): continue
		var followers_can_reach = true
		for escort in followers + peer.followers:
			if is_instance_valid(escort) and not actor.defense.reachable(escort.actor, point): followers_can_reach = false
		if followers_can_reach:
			selected = point
			break
	if not selected.is_finite(): return false
	if not peer.accept_cooperation(self, report, selected): return false
	var task = memory.offer(State.GROUP_PATROL, report, now())
	if task.is_empty():
		peer.end_cooperation("canceled", false)
		return false
	task.point = selected
	alliance = {"peer": weakref(peer), "point": selected, "incident": report.incident, "observed_at": report.observed_at, "arrived_at": -1.0, "agreed_at": now(), "task": task}
	return true

func accept_cooperation(peer: Node, report: Dictionary, point: Vector2) -> bool:
	if not alliance.is_empty() or now() < next_cooperation or not actor.defense.visible(actor, peer.actor, communication_radius) or not actor.defense.reachable(actor, point): return false
	if not visible_enemies.is_empty() or (not active.is_empty() and active.kind in [State.ASSIST, State.RAISE_ALARM]): return false
	var task = memory.offer(State.GROUP_PATROL, report, now())
	if task.is_empty(): return false
	task.point = point
	alliance = {"peer": weakref(peer), "point": point, "incident": report.incident, "observed_at": report.observed_at, "arrived_at": -1.0, "agreed_at": now(), "task": task}
	return true

func end_cooperation(status: String, notify: bool = true) -> void:
	if alliance.is_empty(): return
	var peer = alliance.peer.get_ref()
	cooperation_history[alliance.incident] = alliance.observed_at
	if not active.is_empty() and active.id == alliance.task.id: active = {}
	memory.finish(alliance.task, status, "joint objective; threat unresolved")
	memory.outcomes.append({"status": status, "incident": alliance.incident, "reason": "cooperation ended", "kind": State.GROUP_PATROL})
	if memory.outcomes.size() > 16: memory.outcomes.pop_front()
	alliance = {}
	next_cooperation = now() + alliance_cooldown
	if notify and is_instance_valid(peer) and actor.defense.visible(actor, peer.actor, communication_radius): peer.end_cooperation(status, false)

func execute_alliance(delta: float) -> bool:
	if alliance.is_empty(): return false
	if now() - float(alliance.agreed_at) > memory_seconds:
		end_cooperation("expired")
		return false
	set_state(State.GROUP_PATROL)
	alliance.status = "active"
	active = alliance.task
	active.status = "active"
	var result = actor.NavigationResult.ARRIVED if actor.global_position.distance_to(alliance.point) <= rendezvous_radius else move_to(alliance.point, delta)
	if result == actor.NavigationResult.FAILED:
		end_cooperation("infeasible")
	elif result == actor.NavigationResult.ARRIVED:
		halt()
		if float(alliance.arrived_at) < 0: alliance.arrived_at = now()
		var peer = alliance.peer.get_ref()
		# Completion acknowledgement is exchanged only when physically together.
		if is_instance_valid(peer) and actor.defense.visible(actor, peer.actor, communication_radius) and not peer.actor.is_alive():
			end_cooperation("infeasible")
		elif is_instance_valid(peer) and actor.defense.visible(actor, peer.actor, communication_radius) and peer.actor.global_position.distance_to(alliance.point) <= peer.rendezvous_radius:
			end_cooperation("completed")
		elif now() - float(alliance.arrived_at) >= alliance_wait_seconds: end_cooperation("interrupted")
	return true

func _watch_finished() -> bool:
	return _watch_until != -INF and now() >= _watch_until


func _watch_boundary() -> bool:
	if _watch_until == -INF:
		_watch_until = now() + BOUNDARY_WATCH_SECONDS
		actor.melee_route.cancel()
		actor._stop_movement()
		halt()
		set_state(State.ALERT_PATROL)
	# Видимая дальняя цель остаётся в оценке угроз. После короткой остановки
	# она больше не прерывает поручения и патруль на каждом шаге.
	return not _watch_finished() and not has_confirmed_death_alarm()


func _fight_visible(delta: float, decision: bool, local: bool) -> bool:
	if local and _watch_until != -INF and not decision:
		return _watch_boundary()
	while not visible_enemies.is_empty() and not actor.threat_detection._is_visible_target(visible_enemies[0]):
		visible_enemies.pop_front()
	if visible_enemies.is_empty():
		return false
	var enemy := _select_combat_target(decision)
	if (pursuit_target == 0 or (not local and pursuit_target != enemy.get_instance_id())
			or (local and pursuit_started == -INF and _watch_finished())):
		pursuit_started = -INF if local else now()
		pursuit_contact_seconds = 0.0
		pursuit_origin = actor.global_position
		pursuit_started_outside_territory = (
			actor.defense.guard_group_combat and territory_distance(pursuit_origin) > territory_margin
		)
	pursuit_target = enemy.get_instance_id()
	var can_switch: bool = decision and actor.defense.guard_group_combat
	var engaged := false
	var reachable := _can_switch_to(enemy) if _watch_until != -INF else _can_hold_fire(enemy) or _can_pursue(enemy)
	if reachable:
		if can_switch:
			enemy = _distribute_melee_target(enemy)
		elif not decision and _wait_at_firing_position(enemy):
			return true
		engaged = engage_target(enemy, delta, pursuit_origin, actor.guard_pursuit_limit(pursuit_distance))
		if not engaged and not local:
			if can_switch: _try_other_combat_target(enemy, delta)
			return true
	if not engaged and can_switch:
		engaged = _try_other_combat_target(enemy, delta)
	if not engaged:
		if local:
			return _watch_boundary()
		set_state(State.ALERT_PATROL)
		actor._stop_movement()
		halt()
		return true
	_watch_until = -INF
	if local:
		# Ожидание на границе и стрельба с исходной позиции не расходуют погоню.
		if pursuit_started == -INF and (actor.has_destination or not actor.velocity.is_zero_approx()):
			pursuit_started = now()
		# Сохраняем именно противника, к которому сближаемся, независимо от порядка выборки.
		var selected := enemy if enemy.get_instance_id() == pursuit_target else instance_from_id(pursuit_target) as Node2D
		last_seen_id = pursuit_target
		last_seen_point = selected.global_position
		last_seen_time = now()
	return true


func update_ai(delta: float) -> bool:
	if not enabled or not actor.autonomous_movement_enabled: return false
	if not actor.is_alive() or actor.infection_state == actor.InfectionState.TRANSFORMING: return false
	if NavigationServer2D.map_get_iteration_id(actor.navigation_agent.get_navigation_map()) == 0: return true
	if is_instance_valid(actor.reinforcement_squad):
		return actor.reinforcement_squad.update_soldier(self, delta)
	if actor.defense.organized != null and actor.defense.organized.active():
		if now() >= next_decision:
			next_decision = now() + _decision_delay()
			memory.expire(now())
			if not is_instance_valid(actor.defense.last_stand):
				sense()
			_send_reports()
		# The same local B2 evidence is used by travel decisions. No old ALARM
		# task may override church defense or repeatedly cancel physical combat.
		return actor.defense.organized.update_actor(actor, delta)
	memory.capacity = task_capacity
	memory.lifetime = memory_seconds
	var decision = now() >= next_decision
	var local_combat := COMBAT_TARGET.enabled(actor)
	if decision:
		next_decision = now() + _decision_delay()
		memory.expire(now())
		if investigation.phase != investigation.Phase.NONE and now() - investigation.started > investigation_seconds:
			investigation.end("expired", "bounded local response expired during interruption")
		if not alliance.is_empty() and now() - float(alliance.agreed_at) > memory_seconds:
			end_cooperation("expired") # even an ongoing emergency cannot preserve obsolete work forever
		for id in cooperation_history.keys():
			if now() - float(cooperation_history[id]) > memory_seconds: cooperation_history.erase(id)
		for id in acknowledgements.keys():
			if now() - float(acknowledgements[id]) > memory_seconds: acknowledgements.erase(id)
		sense()
		if actor.defense.guard_group_combat:
			update_confirmed_danger()
		if local_combat and (withdrawal.spent or confirmed_danger or not withdrawal.dangers.is_empty()):
			_check_withdrawal()
		investigation.sense()
		investigation.start_pending_corpse()
		if investigation.phase == investigation.Phase.APPROACH: investigation.recruit_locally()
		_send_reports()
		if visible_enemies.is_empty():
			if local_combat:
				_lost_contact()
			elif last_seen_id != 0 and investigation.phase == investigation.Phase.NONE:
				start_search()
		if not visible_enemies.is_empty() and danger_response_active():
			var first_escalation: bool = investigation.escalate()
			call_help()
			offer_alarm(_report(last_seen_id, last_seen_point, visible_enemies.size()))
			# Changing the guard's route never cancels the attacker's swing.
			if (now() >= retreat_until and state not in [State.RETREAT, State.RAISE_ALARM]
					and (not local_combat or not withdrawal.spent)
					and (investigation.phase != investigation.Phase.ESCALATING or first_escalation)):
				retreat_until = now() + commitment_seconds
				suspend()
				set_state(State.RETREAT)
				if local_combat:
					withdrawal.spent = true
					withdrawal.redirected = false
				retreat_point = retreat_destination()
	# Refresh the whole group across different physics steps. The opponent
	# actually pursued or engaged still needs current line of sight.
	if Engine.get_physics_frames() % VISIBILITY_REFRESH_STEPS == visibility_phase:
		visible_enemies = visible_enemies.filter(actor.threat_detection._is_visible_target)
	else:
		visible_enemies = visible_enemies.filter(func(enemy):
			return actor.threat_detection._is_valid_threat(enemy) and (
				actor.unit_vision == null or actor.unit_vision.contains(enemy.global_position)))
	_close_enemies.clear()
	for enemy in visible_enemies:
		if actor.global_position.distance_to(enemy.global_position) <= actor.melee_reach():
			# Ranged guards only switch to melee against a monster that can attack back.
			if not actor.defense_ranged_weapon or actor.threat_detection._is_valid_zombie(enemy):
				_close_enemies.append(enemy)
	if _close_enemies.size() > 1 and not actor.is_in_collision() and COMBAT_TARGET.enabled(actor):
		var first := COMBAT_TARGET.choose(actor, _close_enemies)
		_close_enemies.erase(first)
		actor.try_melee_contact(first)
	for enemy in _close_enemies:
		actor.try_melee_contact(enemy)
	if actor.is_in_collision():
		if crossbow != null:
			crossbow.note_contact(now())
		suspend()
		if not alliance.is_empty(): alliance.status = "interrupted"
		# Contact ends when the opponent physically leaves melee, including a
		# player-ordered zombie; no frozen, remote encounter damage.
		for enemy in actor.encounter_participants.duplicate():
			if not actor.threat_detection.has_melee_contact(enemy):
				actor.leave_encounter(enemy)
			elif not local_combat and actor.defense.guard_group_combat and enemy.get_instance_id() == pursuit_target:
				# Melee with the pursued enemy pauses the clock without renewing the chase.
				pursuit_contact_seconds += delta
		if local_combat and actor.is_in_collision() and pursuit_started != -INF:
			# Один шаг боя, даже если одновременно окружили несколько противников.
			pursuit_contact_seconds += delta
	if state == State.RETREAT and now() < retreat_until:
		if crossbow != null: crossbow.interrupt()
		if not retreat_point.is_finite() or move_to(retreat_point, delta) != actor.NavigationResult.MOVING:
			if local_combat:
				retreat_point = Vector2.INF
				_hold_after_retreat()
			else:
				halt()
		return true
	if local_combat and state == State.RETREAT and retreat_point.is_finite():
		retreat_point = Vector2.INF
		halt()
	if actor.is_in_collision():
		_watch_until = -INF
		set_state(State.COMBAT)
		if crossbow != null:
			if crossbow_disengage(delta, visible_enemies, local_allies, [&"guard"], can_step_back):
				return true
		halt()
		var opponent: Node2D = actor.encounter_attack_timer.target
		if (crossbow == null and is_instance_valid(opponent) and opponent.get_instance_id() == pursuit_target
			and opponent.velocity.length_squared() >= 1.0 and actor.threat_detection._is_visible_target(opponent)
			and _can_pursue(opponent)):
			var margin: float = actor.arrival_tolerance
			# При движении поперёк линии удара достаточно запаса самого места.
			var direction: Vector2 = actor.global_position.direction_to(opponent.global_position)
			if COMBAT_TARGET.enabled(actor) and direction.dot(opponent.velocity.normalized()) < 0.5:
				margin = minf(margin, actor.LOCAL_MELEE_ROUTE.SLOT_MARGIN)
			actor.COMBAT_MOVEMENT.follow(actor, opponent, actor.melee_reach(), margin,
				movement_speed() * actor.barricade_speed_factor(), delta)
		return true
	if investigation.phase == investigation.Phase.ESCALATING:
		if local_combat and not withdrawal.allows_bell(actor, actor.defense.alarm_point(actor)):
			_hold_after_retreat()
			return true
		return investigation.update(delta)
	# При повороте к верёвке противники могут выйти из поля зрения. Завершить
	# начатое действие можно только на месте, пока не возник ближний контакт.
	var before_alarm: bool = actor.defense.alert.level < actor.defense.alert.Level.ALARM
	var pulling: bool = (local_combat and before_alarm and state == State.RAISE_ALARM
		and active.is_empty() and bell_elapsed > 0.0 and actor.defense.at_bell(actor))
	if pulling or (not visible_enemies.is_empty() and danger_response_active()
			and (actor.defense.guard_group_combat or before_alarm)):
		var alarm_point := Vector2.INF
		if pulling:
			alarm_point = actor.global_position
		elif before_alarm:
			alarm_point = actor.defense.alarm_point(actor)
		if local_combat and (not alarm_point.is_finite() or not withdrawal.allows_bell(actor, alarm_point)):
			_hold_after_retreat()
			return true
		if alarm_point.is_finite():
			set_state(State.RAISE_ALARM)
			if actor.defense.at_bell(actor):
				halt()
				bell_elapsed = actor.defense.advance_bell_pull(actor, delta, bell_elapsed)
				if bell_elapsed >= actor.defense.bell_interaction_seconds: actor.defense.ring(actor)
			else:
				bell_elapsed = 0.0
				actor.defense.move_to_bell(actor, alarm_point, delta, move_to)
		else:
			set_state(State.RETREAT)
			if retreat_point.is_finite():
				var result := move_to(retreat_point, delta)
				if actor.defense.guard_group_combat and result != actor.NavigationResult.MOVING:
					retreat_point = Vector2.INF
					halt()
			else: halt()
		return true
	var imminent = false
	for enemy in visible_enemies:
		if actor.global_position.distance_to(enemy.global_position) <= search_radius: imminent = true
	if not imminent and (inspect_church(delta) or mobilize(delta)): return true
	if crossbow != null and (not visible_enemies.is_empty() or crossbow.goal.is_finite()):
		if crossbow_disengage(delta, visible_enemies, local_allies, [&"guard"], can_step_back):
			return true
	elif crossbow != null and decision:
		crossbow.end_if_quiet(now(), crossbow.episode_origin)
	if not visible_enemies.is_empty() and _fight_visible(delta, decision, local_combat):
		if not alliance.is_empty(): alliance.status = "interrupted"
		suspend()
		return true
	if local_combat and state == State.COMBAT and visible_enemies.is_empty():
		actor.melee_route.cancel()
		halt()
		if not decision and last_seen_id != 0:
			return true
	if investigation.update(delta): return true
	if decision: choose_task()
	if not active.is_empty() and not memory.tasks.has(active): active = {}
	if (active.is_empty() or not active.report.get("confirmed_death", false)) and maintain_followers(): return true
	if not active.is_empty():
		if active.kind == State.GROUP_PATROL: return execute_alliance(delta)
		set_state(active.kind as State)
		active.elapsed += delta
		if active.kind == State.SEARCH:
			if active.points.is_empty(): finish("infeasible", "no accessible search points")
			elif active.elapsed >= search_seconds: finish("completed", "search time elapsed; threat unresolved")
			else:
				var result = move_to(active.points[active.progress], delta)
				if result == actor.NavigationResult.FAILED: finish("infeasible", "search path blocked")
				elif result == actor.NavigationResult.ARRIVED:
					active.look += delta
					if active.look >= observation_seconds:
						active.progress += 1
						active.look = 0.0
						if active.progress >= active.points.size(): finish("completed", "accessible search checked; threat unresolved")
		elif active.kind == State.RAISE_ALARM:
			if actor.defense.alert.level >= actor.defense.alert.Level.ALARM: finish("canceled", "bell already sounded")
			elif local_combat and not withdrawal.allows_bell(actor, active.point):
				halt()
			elif actor.defense.at_bell(actor):
				halt()
				bell_elapsed = actor.defense.advance_bell_pull(actor, delta, bell_elapsed)
				if bell_elapsed >= actor.defense.bell_interaction_seconds:
					if actor.defense.ring(actor): finish("completed", "physical bell interaction")
					else: finish("infeasible", "bell interaction blocked")
			else:
				bell_elapsed = 0.0
				var result: int = actor.defense.move_to_bell(actor, active.point, delta, move_to)
				if result == actor.NavigationResult.FAILED:
					finish("infeasible", "bell unreachable")
				elif result == actor.NavigationResult.ARRIVED and not actor.defense.bell_path.is_empty():
					var approach: Vector2 = actor.defense.alarm_point(actor)
					if approach.is_finite() and approach.distance_to(active.point) > actor.arrival_tolerance:
						active.point = approach
					else: finish("infeasible", "no clear bell approach")
		else:
			var result = move_to(active.point, delta)
			if result == actor.NavigationResult.FAILED: finish("infeasible", "incident unreachable")
			elif result == actor.NavigationResult.ARRIVED:
				active.progress += delta
				if active.progress >= observation_seconds: finish("completed", "reported area inspected; threat unresolved")
		return true
	if not alliance.is_empty(): return execute_alliance(delta)
	if decision:
		recruit()
		if actor.defense.alert.level >= actor.defense.alert.Level.ALARM and now() >= next_cooperation:
			for ally in available_local_allies():
				if ally.guard_ai == null: continue
				for report in memory.incidents.values():
					if propose_cooperation(ally.guard_ai, report): return true
	# At ALARM stay on assigned territory, dynamically inspect accessible local points.
	if actor.defense.alert.level >= actor.defense.alert.Level.ALARM:
		set_state(State.ALERT_PATROL)
		if recruitment_point.is_finite() and now() < recruitment_until and followers.size() < 2:
			if actor.global_position.distance_to(recruitment_point) > recruitment_radius * 0.8:
				move_to(recruitment_point, delta)
			else:
				halt()
				next_recruitment = now() # invite at the next local decision tick
			return true
		if not movement_goal.is_finite():
			var route = actor.guard_patrol._route() if actor.guard_patrol != null else null
			if route != null:
				var points = route.world_points()
				var center: Vector2 = points[rng.randi_range(0, points.size() - 1)]
				var options = actor.defense.sample_points(actor, center, search_radius)
				if not options.is_empty(): movement_goal = options[0]
		if movement_goal.is_finite():
			if move_to(movement_goal, delta) != actor.NavigationResult.MOVING: movement_goal = Vector2.INF
		return true
	set_state(State.ALERT_PATROL if actor.defense.alert.level == actor.defense.alert.Level.SUSPICION else State.PATROL)
	return false # established road patrol and physical post relief remain authoritative

func receive_corpse(message: Dictionary, sender: Node2D) -> bool:
	if is_instance_valid(actor.reinforcement_squad): return false
	if not enabled or not actor.is_available_for_infection() or not is_instance_valid(sender) or sender == actor:
		return false
	if not investigation.can_receive(sender):
		return false
	if not actor.local_warning.communication_enabled or not sender.local_warning.communication_enabled:
		return false
	if not actor.defense.visible(actor, sender, witness_contact_radius):
		return false
	if not actor.defense.alert.valid_corpse_report(sender, message):
		return false
	if actor.guard_patrol != null:
		actor.guard_patrol.release_for_incident()
	actor.defense.alert.confirm_corpse(actor, message, sender)
	return true
