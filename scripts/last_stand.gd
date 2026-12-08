extends Node2D
## Mission-owned lifecycle. Timers run with the pausable physics simulation.

signal beacon_ignited(source: Node2D)

const SECTION = preload("res://scripts/last_stand_barricade.gd")
const SQUAD = preload("res://scripts/reinforcement_squad.gd")
const CHURCH_BELL_SECONDS := 10.0
const BELL_PULL_SECONDS := 0.9
const BELL_RELEASE_SECONDS := 0.24
const BELL_SWING_PERIOD := 1.25
const BELL_SWING_ANGLE := 0.30
const PRIEST_SIGNAL_SECONDS := 10.0
const RESIDENT_SIGNAL_SECONDS := 20.0
const HEARTH_RELEASE_SECONDS := 0.42
const TRAVEL_SECONDS := 90.0
const ASSEMBLY_PERCENT := 30
const ASSEMBLY_IDLE_SECONDS := 10.0

enum Wave { UNSENT, TRAVELING, ARRIVED }

@export var worker_hp_per_second := 6.0
@export var work_spacing := 24.0
@export var work_reach := 4.0
@export var retry_seconds := 0.75
@export var defense_spacing := 22.0
@export var village_territory: Rect2
@export var church_inspection_points: PackedVector2Array

var mission: Node2D
var defense: Node
var formation: Node
var church: InteractiveBuilding
var squad: Node
var residents: Array[Node] = []
var sections: Array[StaticBody2D] = []
var assignments: Dictionary = {}
var worker_retry: Dictionary = {}
var total_max_hp := 0.0
var construction_enabled := false
var signal_ready := false
var operator: CharacterBody2D
var beacon_lit := false
var church_posts_active := false
var sheltered_priest: CharacterBody2D
var church_bell_ends_at := INF
var wave := Wave.UNSENT
var signal_remaining := 0.0
var travel_remaining := 0.0
var next_update := 0.0
var signal_started_frame := -1
var defense_bounds: Rect2
var defense_edges: Array[Vector3] = []
var door_posts := PackedVector2Array()
var church_bell: Sprite2D
var beacon_fire: AnimatedSprite2D
var _ringing_audio: AudioStreamPlayer
var _cutaway: ChurchCutaway
var _bell_at_rope := false
var _hearth_release_left := 0.0
var _last_assembly_arrival := INF
var _construction_by_timeout := false
var _worker_sectors: Dictionary = {}
var _posts_redistributed := false
var _process_bars_visible := false


func initialize(owner_map: Node2D, service: Node) -> void:
	mission = owner_map
	defense = service
	formation = defense.organized
	residents = mission.villagers.duplicate()
	for actor in residents:
		actor.died.connect(remove_worker)
		actor.converted.connect(remove_worker)
	for building in mission.buildings:
		if building.get_parent().get_meta("building_type", "") == "church":
			church = building
			break
	for child in $Barricades.get_children():
		if child.get_script() == SECTION:
			sections.append(child)
			total_max_hp += child.max_hp
			child.health_changed.connect(_section_changed.bind(child))
	squad = $Reinforcements
	squad.initialize(self)
	if church == null or not formation.configured or total_max_hp <= 0.0:
		push_error("Last Stand requires a church, organized defense, and positive barricade capacity.")
		set_physics_process(false)
		return
	if church.layout.exterior_art != null:
		church_bell = church.layout.exterior_art.get_node_or_null("ChurchBell") as Sprite2D
		beacon_fire = church.layout.exterior_art.get_node_or_null("BeaconTower/BeaconFire") as AnimatedSprite2D
	_cutaway = church.layout.church_cutaway
	church.signal_operator_entered.connect(_on_operator_entered)
	church.resident_sheltered.connect(_on_church_sheltered)
	defense.alert.level_changed.connect(_on_alert_changed)
	formation.resident_arrived.connect(_on_resident_arrived)
	_configure_defense_bounds()
	defense.last_stand = self
	process_physics_priority = -5


func living_resident(actor: Variant) -> bool:
	return is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.is_alive()


func set_process_bars_visible(enabled: bool) -> void:
	_process_bars_visible = enabled
	for section in sections:
		section.set_health_bar_visible(enabled)
	queue_redraw()


func supports(actor: Node2D) -> bool:
	return (beacon_lit and living_resident(actor) and actor.defense == defense
		and village_territory.has_point(to_local(actor.global_position))
		and (residents.has(actor) or actor.reinforcement_squad == squad))


func _configure_defense_bounds() -> void:
	defense_bounds = Rect2(church.layout.exterior(), Vector2.ZERO)
	for section in sections:
		for end: float in [-0.5, 0.5]:
			defense_bounds = defense_bounds.expand(section.to_global(Vector2(section.length * end, 0)))
		var direction: Vector2 = section.global_transform.y.normalized()
		if section.defender_side != 0:
			direction = -direction
		var edge: float = direction.dot(section.global_position) + section.thickness * 0.5 + 9.0
		defense_edges.append(Vector3(direction.x, direction.y, edge))


func inside_defenses(point: Vector2, margin := 0.0) -> bool:
	if not defense_bounds.grow(margin).has_point(point):
		return false
	for edge in defense_edges:
		if point.x * edge.x + point.y * edge.y < edge.z - margin:
			return false
	return true


func cover_for_shot(origin: Vector2, target: Vector2) -> Array[RID]:
	var cover: Array[RID] = []
	if not inside_defenses(origin):
		return cover
	for section in sections:
		if section.state != SECTION.State.EXISTING:
			continue
		var from: Vector2 = section.to_local(origin)
		var to: Vector2 = section.to_local(target)
		var inward := 1.0 if section.defender_side == 0 else -1.0
		var half_depth: float = section.thickness * 0.5
		if from.y * inward <= half_depth or to.y * inward >= -half_depth:
			continue
		var edge: Vector2 = Vector2.RIGHT * section.footprint.size.x * 0.5
		if Geometry2D.segment_intersects_segment(from, to, -edge, edge) != null:
			cover.append(section.get_rid())
	return cover


func defense_side(point: Vector2) -> int:
	var index := defense_section(point)
	return sections[index].side if index >= 0 else SECTION.Side.LOWER


func defense_section(point: Vector2) -> int:
	var closest := INF
	var index := -1
	for i in sections.size():
		var section := sections[i]
		var local: Vector2 = section.to_local(point)
		var distance := local.distance_squared_to(Vector2(clampf(local.x, -section.length * 0.5, section.length * 0.5), 0))
		if distance < closest:
			closest = distance
			index = i
	return index


func defense_ranks(step: float) -> Array[PackedVector2Array]:
	var ranks: Array[PackedVector2Array] = []
	var upper_edge := Vector2(defense_bounds.position.x, defense_bounds.position.y + step * 0.5)
	for rank in range(3):
		# The deeper gap leaves room for a defender to pass lengthwise
		# between ranks already in position.
		var inset := step * (rank * 1.5 + 0.5)
		var anchors := PackedVector2Array()
		var directions := PackedVector2Array()
		for edge in defense_edges:
			var inward := Vector2(edge.x, edge.y)
			anchors.append(inward * (edge.z + inset))
			directions.append(inward.orthogonal())
		var corners := PackedVector2Array()
		corners.append(Geometry2D.line_intersects_line(upper_edge, Vector2.RIGHT, anchors[0], directions[0]))
		for i in range(1, anchors.size()):
			corners.append(Geometry2D.line_intersects_line(anchors[i - 1], directions[i - 1], anchors[i], directions[i]))
		corners.append(Geometry2D.line_intersects_line(anchors[-1], directions[-1], upper_edge, Vector2.RIGHT))
		var points := PackedVector2Array()
		for i in anchors.size():
			var start := corners[i]
			var end := corners[i + 1]
			if (end - start).dot(directions[i]) >= 0.0:
				continue
			var columns := maxi(1, floori(start.distance_to(end) / step))
			for column in columns:
				points.append(start.lerp(end, (column + 0.5) / columns))
		ranks.append(points)
	return ranks


func door_post(slot: int) -> Vector2:
	if door_posts.is_empty():
		var nav := get_world_2d().navigation_map
		if NavigationServer2D.map_get_iteration_id(nav) == 0:
			return Vector2.INF
		for side: float in [-1.0, 1.0]:
			var post := church.layout.exterior(BuildingInterior.EXTERIOR_OFFSET, side * (church.layout.half_width + 10.0))
			door_posts.append(NavigationServer2D.map_get_closest_point(nav, post))
	return door_posts[0 if slot == 0 else 1]


func keeps_door_clear(point: Vector2, clearance: float) -> bool:
	var offset := point - church.layout.exterior()
	if absf(offset.dot(church.layout.across)) < church.layout.half_width and offset.dot(church.layout.outward) < BuildingInterior.EXTERIOR_OFFSET + 10.0:
		return false
	return point.distance_to(door_post(0)) >= clearance and point.distance_to(door_post(1)) >= clearance


func church_search_route(actor: Node2D) -> PackedVector2Array:
	var points: Array[Vector2] = []
	for local_point in church_inspection_points:
		var point := to_global(local_point)
		if keeps_door_clear(point, defense_spacing) and defense.reachable(actor, point):
			points.append(point)
	points.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return actor.global_position.distance_squared_to(a) < actor.global_position.distance_squared_to(b))
	return PackedVector2Array(points.slice(0, 3))


func has_sheltered_priest() -> bool:
	return living_resident(sheltered_priest) and sheltered_priest.interior_building == church


func keeps_sheltered_priest_inside(actor: Node2D) -> bool:
	return actor == sheltered_priest and has_sheltered_priest() and formation.active()


func _on_church_sheltered(actor: Node2D, after_sighting: bool) -> void:
	if actor.priest_routine == null or formation.active() or not church.seal_entrance():
		return
	sheltered_priest = actor
	church_posts_active = true
	if after_sighting and defense.alert.level < defense.alert.Level.ALARM:
		church_bell_ends_at = defense.elapsed + CHURCH_BELL_SECONDS
		if _cutaway != null:
			church.assign_resident_work(actor, ChurchCutaway.BELL_POINT)
		if _process_bars_visible:
			queue_redraw()


func _on_alert_changed(previous: int, current: int) -> void:
	if previous < defense.alert.Level.ORGANIZED_DEFENSE and current >= defense.alert.Level.ORGANIZED_DEFENSE:
		_last_assembly_arrival = defense.elapsed
	if previous < defense.alert.Level.ORGANIZED_DEFENSE and current == defense.alert.Level.ORGANIZED_DEFENSE \
		and has_sheltered_priest() and not beacon_lit:
		signal_ready = true
		operator = sheltered_priest
		_on_operator_entered(operator)


func _on_resident_arrived(actor: Node2D) -> void:
	if not construction_enabled and residents.has(actor):
		_last_assembly_arrival = defense.elapsed


func _can_prepare_church_bell() -> bool:
	return has_sheltered_priest() and sheltered_priest.is_available_for_infection() \
		and church.door_closed and church.door_hp > 0.0 and defense.alert.level < defense.alert.Level.ALARM


func church_bell_ready(actor: Node2D) -> bool:
	return actor == sheltered_priest and defense.elapsed >= church_bell_ends_at and _can_prepare_church_bell() \
		and (_cutaway == null or (_bell_at_rope and church.resident_at_work(actor)))

func priest_has_church_duty(actor: Node2D) -> bool:
	if actor == operator and not beacon_lit: return true
	if actor != sheltered_priest: return false
	return is_finite(church_bell_ends_at) or (is_instance_valid(_ringing_audio) and _ringing_audio.playing)


func _update_church_bell() -> void:
	if not is_finite(church_bell_ends_at):
		return
	if not _can_prepare_church_bell():
		church_bell_ends_at = INF
		_release_bell_pull()
		return
	if _cutaway != null:
		if not church.resident_at_work(sheltered_priest):
			if _bell_at_rope:
				church_bell_ends_at = INF
				_release_bell_pull()
			return
		if not _bell_at_rope:
			_bell_at_rope = true
			church_bell_ends_at = maxf(church_bell_ends_at, defense.elapsed + BELL_PULL_SECONDS)
		var progress: float = 1.0 - (church_bell_ends_at - defense.elapsed) / BELL_PULL_SECONDS
		if progress >= 0.0:
			_cutaway.bell_pose(sheltered_priest, mini(3, int(progress * 4.0)))
			if church_bell != null:
				church_bell.rotation = -BELL_SWING_ANGLE * smoothstep(0.22, 1.0, progress)
	if defense.elapsed >= church_bell_ends_at:
		if defense.alert.activate_church_bell(sheltered_priest) and church_bell != null:
			_ringing_audio = defense.alert.bell_audio
		else:
			_release_bell_pull()
		church_bell_ends_at = INF


func _release_bell_pull() -> void:
	if _cutaway != null:
		_cutaway.release_bell()
		if sheltered_priest != operator or signal_remaining <= 0.0:
			church.release_resident_work(sheltered_priest)
	if church_bell != null and _ringing_audio == null:
		church_bell.rotation = 0.0
	_bell_at_rope = false


func _update_bell_swing() -> void:
	if _ringing_audio == null:
		return
	if not _ringing_audio.playing or _ringing_audio.stream == null:
		_ringing_audio = null
		_release_bell_pull()
		return
	var position_in_clip := _ringing_audio.get_playback_position()
	var time_left := _ringing_audio.stream.get_length() - position_in_clip
	var strength := smoothstep(0.0, 1.5, time_left)
	var phase := cos(TAU * position_in_clip / BELL_SWING_PERIOD)
	church_bell.rotation = -phase * BELL_SWING_ANGLE * strength
	if _cutaway != null and _bell_at_rope:
		if not church.resident_at_work(sheltered_priest):
			_release_bell_pull()
		elif time_left <= BELL_RELEASE_SECONDS:
			_cutaway.bell_pose(sheltered_priest, 4)
		else:
			_cutaway.bell_pose(sheltered_priest, 2 + roundi(phase * strength))


func _physics_process(delta: float) -> void:
	if church == null:
		return
	if _process_bars_visible and (is_finite(church_bell_ends_at) or (not beacon_lit and signal_remaining > 0.0)):
		queue_redraw()
	_update_church_bell()
	_update_bell_swing()
	_update_signal(delta)
	var arrival_due := false
	if wave == Wave.TRAVELING and signal_started_frame != Engine.get_physics_frames():
		var was_traveling := travel_remaining > 0.000001
		travel_remaining = maxf(travel_remaining - delta, 0.0)
		arrival_due = travel_remaining <= 0.000001 and (was_traveling or defense.elapsed >= next_update)
	if arrival_due and squad.try_arrive():
		wave = Wave.ARRIVED
	if defense.elapsed < next_update:
		return
	next_update = defense.elapsed + retry_seconds
	for actor in assignments.keys():
		if not living_resident(actor) or not actor.is_available_for_infection() or is_instance_valid(actor.building_task):
			stop_work(actor)
	if formation.active():
		if not construction_enabled:
			_check_assembly()
		elif _construction_by_timeout and not _posts_redistributed and sections.all(func(section): return not section.needs_work()):
			_posts_redistributed = formation.redistribute_rank_posts()
	if signal_ready and not beacon_lit:
		_assign_operator()


func _check_assembly() -> void:
	if construction_enabled or not formation.active():
		return
	var nav := get_world_2d().navigation_map
	if NavigationServer2D.map_get_iteration_id(nav) == 0:
		return
	var population := 0
	var assembled := 0
	var clearance := 0.0
	for actor in residents:
		if living_resident(actor):
			population += 1
			clearance = maxf(clearance, actor.navigation_agent.radius)
			if formation.arrived(actor):
				assembled += 1
	if population == 0:
		return
	if assembled * 100 < population * ASSEMBLY_PERCENT:
		if defense.elapsed - _last_assembly_arrival < ASSEMBLY_IDLE_SECONDS or not residents.any(_worker_at_post):
			return
		_construction_by_timeout = true
	construction_enabled = true
	for actor in residents:
		if living_resident(actor):
			worker_retry[actor] = defense.elapsed + retry_seconds * float(actor.get_instance_id() % 23) / 23.0
	for section in sections:
		section.prepare_work_points(nav, formation.center, work_spacing, clearance)
		var valid := PackedVector2Array()
		for point: Vector2 in section.work_points:
			if inside_defenses(point):
				valid.append(point)
		section.work_points = valid


func _worker_at_post(actor: Variant) -> bool:
	if not living_resident(actor) or actor == operator or formation.central_role(actor) or not formation.arrived(actor):
		return false
	if not actor.is_available_for_infection() or is_instance_valid(actor.building_task) or is_instance_valid(actor.interior_building):
		return false
	var post: Vector2 = formation.places.get(actor.get_instance_id(), Vector2.INF)
	return inside_defenses(actor.global_position) and actor.global_position.distance_to(post) <= actor.arrival_tolerance


func _section_changed(section: StaticBody2D) -> void:
	if not section.needs_work():
		for actor in assignments.keys():
			if assignments[actor].section == section:
				stop_work(actor)
	_check_readiness()


func _check_readiness() -> void:
	if signal_ready or not construction_enabled or total_max_hp <= 0.0:
		return
	var total_hp := 0.0
	for section in sections:
		total_hp += section.hp
	if total_hp >= total_max_hp * 0.3:
		signal_ready = true
		_assign_operator()


func update_work(behavior: RefCounted, delta: float) -> bool:
	var actor: CharacterBody2D = behavior.actor
	if not construction_enabled or actor == operator or formation.central_role(actor) or not formation.arrived(actor):
		return false
	if not residents.has(actor) or not actor.is_available_for_infection() or is_instance_valid(actor.building_task) or is_instance_valid(actor.interior_building):
		return false
	if not assignments.has(actor):
		var side: int = formation.sector(behavior.home())
		if _construction_by_timeout:
			if not inside_defenses(actor.global_position):
				return false
			var id := actor.get_instance_id()
			if not _worker_sectors.has(id):
				if not _worker_at_post(actor):
					return false
				_worker_sectors[id] = side
			side = _worker_sectors[id]
		if defense.elapsed < float(worker_retry.get(actor, 0.0)):
			return false
		worker_retry[actor] = defense.elapsed + retry_seconds
		var job := _find_work(behavior, side)
		if job.is_empty():
			return false
		assignments[actor] = job
		if _construction_by_timeout:
			_worker_sectors[actor.get_instance_id()] = job.section.side
	var assignment: Dictionary = assignments[actor]
	var section: StaticBody2D = assignment.section
	var index: int = assignment.index
	var point: Vector2 = section.work_points[index]
	# The AI just checked its individual combat priorities. A worker can leave
	# a section it sees is unsafe without changing anyone else's assignment.
	if not section.needs_work() or section.occupants.get(index, actor) != actor or not _work_approach_safe(behavior, section, point):
		stop_work(actor)
		return false
	var at_work := actor.global_position.distance_to(point) <= work_reach
	var result: int = behavior.move_in_formation(point, delta, work_reach)
	if result == actor.NavigationResult.FAILED:
		stop_work(actor)
		return false
	behavior.mode = "barricade"
	if not at_work:
		section.occupants.erase(index)
		return true
	section.occupants[index] = actor
	actor.note_barricade_work_visual()
	section.build(worker_hp_per_second * delta)
	return true


func _work_approach_safe(behavior: RefCounted, section: StaticBody2D, point: Vector2) -> bool:
	var actor: CharacterBody2D = behavior.actor
	for enemy in behavior.enemies:
		if not is_instance_valid(enemy) or not enemy.is_alive() or actor.threat_detection.knows_exposure(enemy): continue
		if not _construction_by_timeout and formation.sector(enemy.global_position) != section.side: continue
		var approach := Geometry2D.get_closest_point_to_segment(enemy.global_position, actor.global_position, point)
		if approach.distance_to(enemy.global_position) <= enemy.INFECTION_DISTANCE + actor.navigation_agent.radius:
			return false
	return true


func _find_work(behavior: RefCounted, side: int) -> Dictionary:
	var actor: CharacterBody2D = behavior.actor
	var best := {}
	var best_distance := INF
	var best_local := false
	var reserved: Dictionary = {}
	var local_work_reserved := false
	for job in assignments.values():
		if not reserved.has(job.section): reserved[job.section] = []
		reserved[job.section].append(job.index)
		local_work_reserved = local_work_reserved or job.section.side == side
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = actor.get_node("CollisionShape2D").shape
	query.collision_mask = 8
	query.exclude = [actor.get_rid()]
	var space := actor.get_world_2d().direct_space_state
	for section in sections:
		var local: bool = section.side == side
		if not section.needs_work() or (not local and (not _construction_by_timeout or local_work_reserved or best_local)): continue
		var booked: Array = reserved.get(section, [])
		for i in section.work_points.size():
			if section.occupants.has(i) or booked.has(i): continue
			var point: Vector2 = section.work_points[i]
			var distance := actor.global_position.distance_squared_to(point)
			if local == best_local and distance >= best_distance: continue
			query.transform = Transform2D(actor.global_rotation, point)
			if not space.intersect_shape(query, 1).is_empty() or not defense.reachable(actor, point): continue
			if _construction_by_timeout and (behavior.failed_point(point) or not _work_approach_safe(behavior, section, point)): continue
			best = {"section": section, "index": i}
			best_distance = distance
			best_local = local
	return best


func stop_work(actor: Variant) -> void:
	if not assignments.has(actor):
		return
	var job: Dictionary = assignments[actor]
	if job.section.occupants.get(job.index) == actor:
		job.section.occupants.erase(job.index)
	assignments.erase(actor)
	worker_retry[actor] = defense.elapsed + retry_seconds


func remove_worker(actor: Node) -> void:
	stop_work(actor)
	worker_retry.erase(actor)
	_worker_sectors.erase(actor.get_instance_id())


func crossing_speed(actor: Node2D) -> float:
	for section in sections:
		if section.state == SECTION.State.EXISTING and section.overlaps(actor.global_position, 4.0):
			return 0.5
	return 1.0


func _assign_operator() -> void:
	if beacon_lit:
		return
	if not living_resident(operator) or (not operator.is_available_for_infection() and not operator.is_in_collision()):
		if _cutaway != null:
			church.release_resident_work(operator)
			_cutaway.release_hearth()
		operator = null
		signal_remaining = 0.0
		var nearest := INF
		for actor in residents:
			if not living_resident(actor) or not actor.is_available_for_infection():
				continue
			if actor.priest_routine != null:
				operator = actor
				break
			if actor.priest_guard != null or not actor.is_available_for_infection() or is_instance_valid(actor.building_task):
				continue
			var distance: float = actor.global_position.distance_squared_to(church.layout.exterior())
			if distance < nearest:
				nearest = distance
				operator = actor
	if not is_instance_valid(operator):
		return
	if signal_remaining > 0.0:
		return
	stop_work(operator)
	if is_instance_valid(operator.interior_building) and operator.interior_building != church:
		operator.interior_building.request_resident_exit(operator)
	if operator.interior_building == church or not is_instance_valid(operator.building_task):
		church.request_signal_entry(operator)


func _on_operator_entered(actor: Node2D) -> void:
	if actor != operator or beacon_lit:
		return
	if church.signal_sealed and church.door_closed and church.door_hp > 0.0:
		church_posts_active = true
	signal_remaining = _signal_duration()
	signal_started_frame = Engine.get_physics_frames()
	if _cutaway != null:
		_release_bell_pull()
		church.assign_resident_work(actor, ChurchCutaway.HEARTH_POINT)
	if _process_bars_visible:
		queue_redraw()


func _signal_duration() -> float:
	return PRIEST_SIGNAL_SECONDS if operator.priest_routine != null else RESIDENT_SIGNAL_SECONDS


func _update_signal(delta: float) -> void:
	if beacon_lit:
		_update_hearth_release(delta)
		return
	if not living_resident(operator) or operator.interior_building != church:
		if _cutaway != null:
			_cutaway.release_hearth()
			_cutaway.set_embers(0.0)
			church.release_resident_work(operator)
		signal_remaining = 0.0
		return
	if signal_remaining <= 0.0 or signal_started_frame == Engine.get_physics_frames():
		return
	if _cutaway != null:
		var duration := _signal_duration()
		if not church.resident_at_work(operator):
			_cutaway.release_hearth()
			_cutaway.set_embers(0.0)
			signal_remaining = duration
			return
		var spent := duration - signal_remaining
		var pose := 1 + roundi((1.0 - cos(spent * TAU / 2.4)) * 0.5)
		if spent < 0.35:
			pose = 0
		elif signal_remaining <= 0.45:
			pose = 3
		_cutaway.hearth_pose(operator, pose)
		_cutaway.set_embers(clampf(1.0 - signal_remaining / 0.45, 0.0, 0.6))
	signal_remaining = maxf(signal_remaining - delta, 0.0)
	if signal_remaining > 0.000001:
		return
	beacon_lit = true
	if _cutaway != null:
		_cutaway.set_embers(1.0)
		_cutaway.hearth_pose(operator, 3)
		_hearth_release_left = HEARTH_RELEASE_SECONDS
	if beacon_fire != null:
		beacon_fire.show()
		beacon_fire.play(&"burn")
		beacon_ignited.emit(beacon_fire)
	wave = Wave.TRAVELING
	travel_remaining = TRAVEL_SECONDS
	signal_started_frame = Engine.get_physics_frames()
	defense.alert.advance_level(defense.alert.Level.LAST_STAND)


func _update_hearth_release(delta: float) -> void:
	if _hearth_release_left <= 0.0:
		return
	_hearth_release_left = maxf(_hearth_release_left - delta, 0.0)
	if _hearth_release_left == 0.0 or not church.resident_at_work(operator):
		_hearth_release_left = 0.0
		_cutaway.release_hearth()
		church.release_resident_work(operator)
	else:
		_cutaway.hearth_pose(operator, 4 if _hearth_release_left > 0.18 else 5)


func _draw() -> void:
	if not _process_bars_visible or church == null:
		return
	var interior_visible := _cutaway != null and church.layout.roof_alpha() < 0.5
	if church_bell != null and is_finite(church_bell_ends_at):
		var position := _cutaway.to_global(ChurchCutaway.ROPE_GUIDE) if interior_visible else church_bell.global_position
		_draw_process_bar(position, 1.0 - (church_bell_ends_at - defense.elapsed) / CHURCH_BELL_SECONDS)
	if beacon_fire != null and not beacon_lit and signal_remaining > 0.0 and living_resident(operator) and operator.interior_building == church:
		if _cutaway == null or church.resident_at_work(operator):
			var position := _cutaway.to_global(ChurchCutaway.FIRE) if interior_visible else beacon_fire.global_position
			_draw_process_bar(position, 1.0 - signal_remaining / _signal_duration())


func _draw_process_bar(world_position: Vector2, progress: float) -> void:
	var bar := Rect2(to_local(world_position) + Vector2(-25, -26), Vector2(50, 6))
	draw_rect(bar.grow(1.0), Color("#211b16"))
	bar.size.x *= clampf(progress, 0.0, 1.0)
	draw_rect(bar, Color("#e6d38e"))
