class_name InteractiveBuilding
extends Node2D

const WEAPONS = preload("res://scripts/civilian_weapon_catalog.gd")
const ARMAMENT_SHELTERS := ["small", "large", "square", "L", "farmhouse", "blacksmith", "workshop"]

const ARRIVAL := 1.5
const REPATH_SECONDS := 0.35
const ATTACK_FLANK := 19.0
const ENTRY_SPACING_SECONDS := 0.35
const EXIT_WITHOUT_PROGRESS_SECONDS := 3.0
const SIGNAL_DOOR_HP := 500.0
const SHELTER_PLACE_SPACING := 24.0
const SHELTER_DOOR_CLEARANCE := 36.0

signal signal_operator_entered(actor: Node2D)
signal resident_sheltered(actor: Node2D, after_sighting: bool)

var rules: BuildingRules
var layout: BuildingInterior
var mission: Node2D
var reserve_shelter_places := false
var door_hp: float
var door_closed := false
var signal_operator: CharacterBody2D
var signal_sealed := false
var recovery_remaining := 0.0
var battle_active := false
var residents: Array[Node2D] = []
var _shelter_was_blocked := false
var monsters: Array[Node2D] = []
var attackers: Dictionary = {}
var shelter_queue: Array[Node2D] = []
var departing: Array[Node2D] = []
var workers: Array[Node2D] = [null, null]
var _converting_residents: Array[Node2D] = []

var _crossing: CharacterBody2D
var _crossing_out := false
var _crossing_started := false
var _crossing_lane := 0.0
var _crossing_approach := Vector2.INF
var _crossing_stalled := 0.0
var _cottage_exit_goal := Vector2.INF
var _opening_for_crossing := false
var _cottage_entrance := false
var _wait_for_door_swing := false
var _doorway_actor: CharacterBody2D
var _doorway_actor_z := 0
var _next_exit_hit := 0.0
var _next_entry_at := 0.0
var _paths: Dictionary = {}
var _rest: Dictionary = {}
var _worker_retry: Dictionary = {}
var _vacating: Dictionary = {}
var _attack_stations: Dictionary = {}
var _melee_positions: Dictionary = {}
var _search_positions: Dictionary = {}
var _foyer_positions: Dictionary = {}
var _blocked_lane: Dictionary = {}
var _exit_retry_after: Dictionary = {}
var _exit_wait_since := INF
var _elapsed := 0.0
var _next_noise := 0.0
var _roof_alpha := 1.0
var _roof_target := 1.0
var _work_actor: Node2D
var _work_point := Vector2.ZERO
var _shelter_door_clearance := SHELTER_DOOR_CLEARANCE
var _shelter_repair_clearance := BuildingInterior.PORTAL_OFFSET


func configure(owner_map: Node2D, config: BuildingRules, body: StaticBody2D, hint: Vector2) -> bool:
	mission = owner_map
	reserve_shelter_places = body.is_in_group("simulation_solids")
	_shelter_door_clearance = body.get_meta(&"shelter_door_clearance", SHELTER_DOOR_CLEARANCE)
	_shelter_repair_clearance = body.get_meta(&"shelter_repair_clearance", BuildingInterior.PORTAL_OFFSET)
	rules = config
	door_hp = rules.initial_door_hp
	layout = BuildingInterior.new()
	add_child(layout)
	if not layout.configure(body, hint):
		return false
	_cottage_entrance = layout.exterior_door != null and (
		body.is_in_group("simulation_houses") or body.get_meta(&"cottage_door_crossing", false))
	_wait_for_door_swing = _cottage_entrance or (
		layout.exterior_door != null and body.get_meta(&"wait_for_door_swing", false))
	if layout.exterior_door != null and not layout.exterior_door.initially_open:
		door_closed = true
		_refresh_entrance()
	process_physics_priority = -10
	set_physics_process(false)
	set_process(false)
	return true


func contains(point: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(layout.to_local(point), layout.outline)


func show_interior(reveal: bool) -> void:
	_roof_target = 0.0 if reveal else 1.0
	set_process(_roof_alpha != _roof_target)


func audio_is_exposed(listener: Vector2) -> bool:
	return _roof_target == 0.0 or contains(listener)


func _process(delta: float) -> void:
	_roof_alpha = move_toward(_roof_alpha, _roof_target, delta * rules.roof_fade_speed)
	layout.set_roof_alpha(_roof_alpha)
	if _roof_alpha == _roof_target:
		set_process(false)


func shelter_approach(side: float = 0.0) -> Vector2:
	var exterior_map := get_world_2d().navigation_map
	if NavigationServer2D.map_get_iteration_id(exterior_map) == 0:
		return Vector2.INF
	var point := layout.exterior(BuildingInterior.EXTERIOR_OFFSET, side)
	var projected := NavigationServer2D.map_get_closest_point(exterior_map, point)
	return projected if projected.distance_to(point) <= 9.0 else Vector2.INF


func shelter_entry_clear() -> bool:
	return not (signal_sealed and door_hp > 0.0) and monsters.is_empty() and not _entrance_threatened()


func request_shelter(resident: CharacterBody2D) -> bool:
	if not resident.is_available_for_infection() or resident.building_task != null:
		return false
	if not shelter_approach().is_finite() or not shelter_entry_clear():
		return false
	if reserve_shelter_places and not _reserve_shelter_place(resident):
		return false
	resident.building_task = self
	resident._stop_movement()
	shelter_queue.append(resident)
	set_physics_process(true)
	return true


func request_signal_entry(actor: CharacterBody2D) -> bool:
	if actor.interior_building == self and residents.has(actor) and not is_instance_valid(_crossing):
		seal_entrance()
		signal_operator_entered.emit(actor)
		return true
	if not actor.is_available_for_infection() or (signal_sealed and door_hp > 0.0):
		return false
	if is_instance_valid(actor.building_task) or not shelter_approach().is_finite():
		return false
	signal_operator = actor
	actor.building_task = self
	actor._stop_movement()
	shelter_queue.push_front(actor)
	set_physics_process(true)
	return true


func seal_entrance() -> bool:
	if signal_sealed:
		return false
	signal_sealed = true
	door_hp = SIGNAL_DOOR_HP
	door_closed = true
	for waiting in shelter_queue:
		if is_instance_valid(waiting):
			waiting.building_task = null
			_clear_actor(waiting)
	shelter_queue.clear()
	departing.clear()
	_refresh_entrance()
	return true


func request_resident_exit(resident: Node2D) -> void:
	if signal_sealed and door_hp > 0.0:
		return
	var last_stand: Node = resident.defense.last_stand if is_instance_valid(resident.defense) else null
	if is_instance_valid(last_stand) and last_stand.keeps_sheltered_priest_inside(resident):
		return
	if not battle_active and recovery_remaining <= 0.0 and residents.has(resident) and not departing.has(resident):
		departing.append(resident)

func resident_at_rest(resident: Node2D) -> bool:
	return residents.has(resident) and _crossing != resident and not departing.has(resident) \
		and not workers.has(resident) and _work_actor != resident and not battle_active and monsters.is_empty()


func assign_resident_work(resident: Node2D, local_point: Vector2) -> void:
	_work_actor = resident
	_work_point = layout.to_global(local_point)
	_paths.erase(resident)
	set_physics_process(true)


func release_resident_work(resident: Node2D) -> void:
	if _work_actor == resident:
		_work_actor = null
		_paths.erase(resident)


func _resident_work_available(resident: Node2D) -> bool:
	return is_instance_valid(resident) and residents.has(resident) and resident == _work_actor \
		and resident != _crossing and not departing.has(resident) and not battle_active and monsters.is_empty() \
		and resident.is_available_for_infection() and not resident.threat_reaction.is_exposure_frozen()


func resident_at_work(resident: Node2D) -> bool:
	return _resident_work_available(resident) and resident.global_position.distance_to(_work_point) <= ARRIVAL


func blocks_regeneration(zombie: CharacterBody2D) -> bool:
	return attackers.has(zombie) or _crossing == zombie or (battle_active and zombie.interior_building == self)


func controls_crossing(zombie: CharacterBody2D) -> bool:
	return _crossing == zombie or _vacating.has(zombie)


func order_assault(zombie: CharacterBody2D) -> void:
	if not zombie.is_alive():
		return
	zombie.building_task = self
	attackers[zombie] = {"next_hit": _elapsed}
	set_physics_process(true)


func remove_dead_monster(zombie: CharacterBody2D) -> void:
	cancel_assault(zombie)
	monsters.erase(zombie)
	departing.erase(zombie)
	_clear_actor(zombie)
	if _vacating.erase(zombie):
		zombie.remove_collision_exception_with(layout.threshold)
	if _crossing == zombie:
		_end_crossing()
	elif _doorway_actor == zombie:
		_set_doorway_actor(null)
	zombie.building_task = null
	_refresh_entrance()


func restore_monster(zombie: CharacterBody2D) -> void:
	if not monsters.has(zombie):
		_enter_monster(zombie)


func cancel_assault(zombie: CharacterBody2D) -> void:
	if not attackers.has(zombie):
		return
	attackers.erase(zombie)
	_attack_stations.erase(zombie)
	_blocked_lane.erase(zombie)
	_paths.erase(zombie)
	if _crossing == zombie:
		if zombie.is_alive() and _crossing_started and (get_tree().paused or not _displace_outside(zombie)):
			_vacating[zombie] = true
		_end_crossing()
	elif _doorway_actor == zombie:
		_set_doorway_actor(null)
	if zombie.building_task == self:
		zombie.building_task = null


func prepare_resident_conversion(resident: Node2D, plays_animation := false) -> Vector2:
	var spawn_position := resident.global_position
	if _crossing == resident:
		# A new body cannot inherit the outgoing resident's threshold exception.
		# Use the approach on its current side if it was partway through.
		if _crossing_started:
			spawn_position = _crossing_approach
		_end_crossing()
	if shelter_queue.has(resident):
		shelter_queue.erase(resident)
		_clear_actor(resident)
	if plays_animation and residents.has(resident):
		_converting_residents.append(resident)
		departing.erase(resident)
		_clear_actor(resident)
		_clear_conversion_pursuit(resident)
	return spawn_position


func adopt_conversion(resident: Node2D, zombie: CharacterBody2D) -> void:
	if not _converting_residents.has(resident):
		_clear_conversion_pursuit(resident)
	_converting_residents.erase(resident)
	residents.erase(resident)
	departing.erase(resident)
	_clear_actor(resident)
	_enter_monster(zombie)


func _clear_conversion_pursuit(resident: Node2D) -> void:
	# Pursuers outside melee contact were not notified when the encounter ended.
	for interior_zombie in monsters:
		if is_instance_valid(interior_zombie):
			interior_zombie.on_encounter_ended(resident)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	recovery_remaining = maxf(recovery_remaining - delta, 0.0)
	_remove_unavailable(delta)
	_prune_encounters()
	_resolve_battle()
	if battle_active or departing.is_empty():
		_exit_wait_since = INF
	_choose_crossing()
	if is_instance_valid(_crossing):
		_advance_crossing(delta)
	_update_attackers(delta)
	if battle_active:
		_update_battle(delta)
	else:
		_update_residents(delta)
	if residents.is_empty() and monsters.is_empty() and attackers.is_empty() and shelter_queue.is_empty() and _vacating.is_empty():
		set_physics_process(false)


func _remove_unavailable(delta: float) -> void:
	for actor in _vacating.keys():
		if is_instance_valid(actor) and actor.is_in_group("player_units") and actor.blocks_unit_motion():
			continue
		if not is_instance_valid(actor) or not actor.is_alive() or _displace_outside(actor):
			if is_instance_valid(actor):
				actor.remove_collision_exception_with(layout.threshold)
			_vacating.erase(actor)
			_refresh_entrance()
	for actor in attackers.keys():
		if not is_instance_valid(actor):
			attackers.erase(actor)
			_clear_actor(actor)
		elif not actor.is_alive():
			cancel_assault(actor)
	for actors in [residents, monsters, departing]:
		for i in range(actors.size() - 1, -1, -1):
			var actor: Variant = actors[i]
			if not is_instance_valid(actor) or not actor.is_alive():
				actors.remove_at(i)
				_clear_actor(actor)
	for i in range(shelter_queue.size() - 1, -1, -1):
		var resident: Variant = shelter_queue[i]
		if is_instance_valid(resident) and resident.is_available_for_infection():
			if resident == signal_operator or (resident == _crossing and _crossing_started) \
					or not resident.threat_reaction.leave_shelter_queue(self, delta):
				continue
		shelter_queue.remove_at(i)
		_clear_actor(resident)
		if is_instance_valid(resident):
			resident.building_task = null
			if _crossing == resident and resident.is_alive() and not _displace_outside(resident):
				_vacating[resident] = true
		if _crossing == resident:
			_end_crossing()
	if _crossing != null and (not is_instance_valid(_crossing) or not _crossing.is_alive()):
		_end_crossing()


func _clear_actor(actor: Variant) -> void:
	if actor == _work_actor:
		_work_actor = null
	_paths.erase(actor)
	_rest.erase(actor)
	_worker_retry.erase(actor)
	_attack_stations.erase(actor)
	_melee_positions.erase(actor)
	_search_positions.erase(actor)
	_foyer_positions.erase(actor)
	_blocked_lane.erase(actor)
	_exit_retry_after.erase(actor)
	for i in workers.size():
		if workers[i] == actor:
			workers[i] = null


func _prune_encounters() -> void:
	for resident in residents:
		for zombie in resident.encounter_participants.duplicate():
			if not is_instance_valid(zombie) or not zombie.is_alive() or zombie.interior_building != self or (
				resident.global_position.distance_to(zombie.global_position) > maxf(resident.MONSTER_CONTACT_DISTANCE, resident.melee_reach())
				or not _line_clear(resident, zombie)):
				resident.leave_encounter(zombie)


func _resolve_battle() -> void:
	if not battle_active:
		return
	if residents.is_empty():
		if not _converting_residents.is_empty():
			return
		battle_active = false
		for attacker in attackers.keys():
			var vacate := layout.depth(attacker) < BuildingInterior.EXTERIOR_OFFSET
			cancel_assault(attacker)
			if vacate:
				attacker.issue_player_area_move_order(_queue_point(attacker, 1, 25.0))
		for zombie in monsters:
			if not departing.has(zombie):
				departing.append(zombie)
	elif monsters.is_empty():
		battle_active = false
		recovery_remaining = rules.recovery_seconds


func _choose_crossing() -> void:
	if is_instance_valid(_crossing) or not _vacating.is_empty():
		return
	if not battle_active:
		var nearest: Node2D
		var distance := INF
		for actor in departing:
			if (actor.is_in_group("player_units") and actor.blocks_unit_motion()
					or actor.has_method("is_restrained") and actor.is_restrained()):
				continue
			if _elapsed < float(_exit_retry_after.get(actor, 0.0)):
				continue
			if actor.is_in_group("player_units") or not _entrance_threatened():
				var distance_to_door: float = actor.global_position.distance_squared_to(layout.interior())
				if distance_to_door < distance:
					nearest = actor
					distance = distance_to_door
		if nearest != null:
			_begin_crossing(nearest, true)
			return
	if not _blocked() and not attackers.is_empty():
		if _elapsed < _next_entry_at:
			return
		var nearest: CharacterBody2D
		var distance := INF
		for zombie in attackers:
			if zombie.blocks_unit_motion() or _exterior_combat(zombie):
				continue
			var distance_to_door: float = zombie.global_position.distance_squared_to(layout.exterior(0.0))
			if distance_to_door < distance:
				nearest = zombie
				distance = distance_to_door
		if nearest != null:
			_begin_crossing(nearest, false)
	elif monsters.is_empty() and not shelter_queue.is_empty():
		var next_resident := shelter_queue[0]
		if next_resident.is_restrained():
			return
		var obstructed := signal_sealed and _blocked()
		if next_resident == signal_operator:
			if not next_resident.is_in_collision() and not obstructed:
				_begin_crossing(next_resident, false)
			return
		if not obstructed and not _entrance_threatened():
			_begin_crossing(next_resident, false)


func _begin_crossing(actor: CharacterBody2D, exits: bool) -> void:
	if exits and reserve_shelter_places and _exit_wait_since == INF:
		_exit_wait_since = _elapsed
	_crossing = actor
	_crossing_out = exits
	_crossing_started = false
	_crossing_stalled = 0.0
	_crossing_approach = Vector2.INF
	_choose_lane(actor)


func _choose_lane(actor: CharacterBody2D) -> void:
	_crossing_approach = Vector2.INF
	if NavigationServer2D.map_get_iteration_id(layout.map) == 0:
		return
	# Fit the body between both the physical walls and the painted jambs.
	var opening := minf(layout.half_width, layout.painted_half_width)
	var flank := minf(16.0, opening - layout.side_clearance(actor) - 2.0)
	var clearance := layout.clearance(actor) + rules.crossing_clearance
	var inside_depth := maxf(BuildingInterior.PORTAL_OFFSET, layout.entry_clearance(actor) + 1.0)
	var best := INF
	var body := actor.get_node("CollisionShape2D") as CollisionShape2D
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = body.shape
	query.collision_mask = 2 | 8
	query.exclude = [actor.get_rid()]
	var lanes := [0.0] if _single_file_entrance() or flank <= 0.0 else [0.0, -flank, flank]
	for side: float in lanes:
		var inside := layout.interior(side, inside_depth)
		var outside := shelter_approach(side)
		if not outside.is_finite() or NavigationServer2D.map_get_closest_point(layout.map, inside).distance_to(inside) > 2.0:
			continue
		var approach := inside if _crossing_out else outside
		var score := actor.global_position.distance_to(approach) + absf(side) * 0.25
		var previous: Dictionary = _blocked_lane.get(actor, {})
		if not previous.is_empty() and _elapsed < float(previous.until) and side == float(previous.side):
			score += 250.0
		for point: Vector2 in [inside, layout.interior(side, layout.entry_clearance(actor)),
			layout.exterior(0.0, side), layout.exterior(clearance + 1.0, side)]:
			query.transform = Transform2D(0.0, point)
			if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
				score += 150.0
		if score < best:
			best = score
			_crossing_lane = side
			_crossing_approach = approach


func _end_crossing() -> void:
	if is_instance_valid(_crossing):
		if not _vacating.has(_crossing):
			_crossing.remove_collision_exception_with(layout.threshold)
		_paths.erase(_crossing)
	_crossing = null
	_crossing_started = false
	_cottage_exit_goal = Vector2.INF
	_opening_for_crossing = false
	_set_doorway_actor(null)
	_refresh_entrance()


func _advance_crossing(delta: float) -> void:
	var actor := _crossing
	var pass_allies := _crossing_out and not battle_active and _elapsed - _exit_wait_since >= EXIT_WITHOUT_PROGRESS_SECONDS
	if not pass_allies:
		_move_crossing(actor, delta, false)
		return
	# Like the approach to a defensive post, only this movement skips friendly bodies.
	var mask := actor.collision_mask
	actor.collision_mask &= ~actor.collision_layer
	_move_crossing(actor, delta, true)
	if is_instance_valid(actor) and actor.is_alive():
		actor.collision_mask = mask


func _move_crossing(actor: CharacterBody2D, delta: float, pass_allies: bool) -> void:
	var zombie := actor.is_in_group("player_units")
	if not zombie and actor.threat_reaction.is_exposure_frozen():
		return
	if zombie and not _crossing_out and _blocked():
		_end_crossing()
		return
	if zombie and not _crossing_out and _exterior_combat(actor):
		return
	var speed: float = actor.combat_movement_speed() if zombie else actor.threat_reaction.fleeing_speed
	if not _crossing_started:
		if not zombie and (battle_active or (actor.is_in_collision() if actor == signal_operator else _entrance_threatened())):
			_end_crossing()
			return
		var at_exit_approach := _crossing_out and reserve_shelter_places \
			and actor.global_position.distance_to(_crossing_approach) <= ARRIVAL
		if _stalled(actor) and not at_exit_approach:
			_blocked_lane[actor] = {"side": _crossing_lane, "until": _elapsed + 2.0}
			if zombie and _crossing_out and layout.depth(actor) <= -layout.entry_clearance(actor):
				# Another departing zombie may be the one blocking the approach.
				_exit_retry_after[actor] = _elapsed + REPATH_SECONDS * 3.0
				_end_crossing()
				return
			_paths.erase(actor)
			_crossing_approach = Vector2.INF
		if not _crossing_approach.is_finite():
			_choose_lane(actor)
		if not _crossing_approach.is_finite():
			return
		var lined_up := (zombie and not _crossing_out and layout.depth(actor) > 0.0
			and layout.depth(actor) < BuildingInterior.EXTERIOR_OFFSET
			and absf(_lateral(actor.global_position) - _crossing_lane) < 3.0)
		if not _opening_for_crossing and not lined_up and not _walk(actor, _crossing_approach, speed, delta, _crossing_out):
			return
		if zombie and _crossing_out and _blocked():
			if _elapsed >= _next_exit_hit:
				_next_exit_hit = _elapsed + actor.effective_attack_interval()
				actor.present_melee_execution(layout.to_global(layout.entrance))
				_damage_entrance(actor.entrance_damage())
			if _blocked():
				return
		if _wait_for_door_swing and not zombie and door_closed and door_hp > 0.0:
			if not _opening_for_crossing:
				_opening_for_crossing = true
				_refresh_entrance()
			if not layout.exterior_door.is_fully_open():
				if _cottage_entrance and not _crossing_out:
					_step(actor, layout.exterior(layout.clearance(actor) + 1.0), speed, delta)
					_sort_doorway_actor(actor)
				return
		_crossing_started = true
		actor.add_collision_exception_with(layout.threshold)
		_refresh_entrance()
	var clearance := layout.clearance(actor) + rules.crossing_clearance
	var inside_depth := maxf(BuildingInterior.PORTAL_OFFSET, layout.entry_clearance(actor) + 1.0)
	var destination := layout.exterior(clearance + 1.0, _crossing_lane) if _crossing_out else layout.interior(_crossing_lane, inside_depth)
	if _cottage_exit_goal.is_finite():
		destination = _cottage_exit_goal
	if pass_allies and layout.depth(actor) >= clearance and not _can_stand(actor, destination, actor.collision_layer):
		# Leave room for both bodies before handing control back on the street.
		destination = _queue_point(actor, 1, _crossing_lane)
	var before := actor.global_position
	_step(actor, destination, speed, delta, zombie and not _crossing_out and not monsters.is_empty())
	_sort_doorway_actor(actor)
	if actor.global_position.distance_squared_to(before) < 0.0025:
		_crossing_stalled += delta
	else:
		_crossing_stalled = 0.0
	var depth := layout.depth(actor)
	if _crossing_out and depth >= clearance:
		if _cottage_entrance and not zombie:
			if not _cottage_exit_goal.is_finite():
				# Clear the center of the approach for the next resident.
				_cottage_exit_goal = shelter_approach(21.0)
				if not _cottage_exit_goal.is_finite():
					_cottage_exit_goal = shelter_approach(-21.0)
				_refresh_entrance()
			if _cottage_exit_goal.is_finite() and actor.global_position.distance_to(_cottage_exit_goal) > ARRIVAL \
				and _crossing_stalled < 0.6:
				return
		if pass_allies and not _can_stand(actor, actor.global_position, actor.collision_layer):
			return
		_exit_wait_since = INF
		residents.erase(actor)
		monsters.erase(actor)
		departing.erase(actor)
		_clear_actor(actor)
		actor.interior_building = null
		actor.building_task = null
		if zombie:
			actor.issue_player_area_move_order(_queue_point(actor, 1, -25.0 if departing.size() % 2 == 0 else 25.0))
			mission.track_building_exit_clearance(actor)
		elif residents.is_empty() and not _cottage_entrance:
			door_closed = false
		_end_crossing()
	elif not _crossing_out and depth <= -layout.entry_clearance(actor) and contains(actor.global_position):
		if zombie:
			attackers.erase(actor)
			_attack_stations.erase(actor)
			_blocked_lane.erase(actor)
			_enter_monster(actor)
			if _single_file_entrance():
				_next_entry_at = _elapsed + ENTRY_SPACING_SECONDS
			_end_crossing()
		else:
			shelter_queue.erase(actor)
			residents.append(actor)
			actor.interior_building = self
			var after_sighting: bool = actor.threat_reaction.shelter_after_sighting
			actor.threat_reaction.shelter_after_sighting = false
			actor.threat_reaction.cancel_response()
			actor.threat_detection.reset_awareness()
			door_closed = door_hp > 0.0
			if reserve_shelter_places:
				if not _rest.has(actor):
					_reserve_shelter_place(actor)
			else:
				_assign_rest(actor)
			_end_crossing()
			if actor == signal_operator:
				signal_operator = null
				seal_entrance()
				signal_operator_entered.emit(actor)
			else:
				_arm_sheltered_resident(actor)
				resident_sheltered.emit(actor, after_sighting)
	elif _crossing_stalled >= 0.6 and zombie:
		_blocked_lane[actor] = {"side": _crossing_lane, "until": _elapsed + 2.0}
		if not _crossing_out and _displace_outside(actor):
			_end_crossing()
		else:
			if _crossing_out:
				# Keep threshold access while lining up for a different lane.
				_crossing_started = false
				_paths.erase(actor)
			_choose_lane(actor)
			_crossing_stalled = 0.0
	elif _crossing_stalled >= 0.6 and actor == signal_operator:
		_blocked_lane[actor] = {"side": _crossing_lane, "until": _elapsed + 2.0}
		_choose_lane(actor)
		_crossing_stalled = 0.0


func _enter_monster(zombie: CharacterBody2D) -> void:
	zombie.building_task = self
	zombie.interior_building = self
	zombie.set_selected(false)
	monsters.append(zombie)
	_assign_rest(zombie)
	if not residents.is_empty() or not _converting_residents.is_empty():
		battle_active = true
		recovery_remaining = 0.0
		workers = [null, null]
	else:
		departing.append(zombie)
	set_physics_process(true)


func _blocked() -> bool:
	if door_hp <= 0.0:
		return false
	if signal_sealed:
		return true
	var civilian_crossing := not _cottage_exit_goal.is_finite() and (_crossing_started or _opening_for_crossing) \
		and is_instance_valid(_crossing) and not _crossing.is_in_group("player_units")
	return door_closed and not civilian_crossing and _vacating.is_empty()


func _sort_doorway_actor(actor: CharacterBody2D) -> void:
	if not _cottage_entrance:
		return
	var feet := actor.global_position + Vector2.DOWN * BuildingInterior.ACTOR_FEET_Y
	# Keep the approach visible even when the other wing of an L-shaped house
	# extends south of the sill and sets the facade's normal sort position.
	var depth := layout.depth_at(feet)
	var in_front := depth >= 0.0 and depth <= BuildingInterior.EXTERIOR_OFFSET \
		and absf(_lateral(actor.global_position)) < 3.0
	_set_doorway_actor(actor if in_front else null)


func _set_doorway_actor(actor: CharacterBody2D) -> void:
	if _doorway_actor == actor:
		return
	if is_instance_valid(_doorway_actor):
		_doorway_actor.z_index = _doorway_actor_z
	_doorway_actor = actor
	if is_instance_valid(actor):
		_doorway_actor_z = actor.z_index
		actor.z_index = _doorway_actor_z + 1


func max_door_hp() -> float:
	return SIGNAL_DOOR_HP if signal_sealed else rules.initial_door_hp * 2.0


func _refresh_entrance() -> void:
	var blocked := _blocked()
	layout.set_blocked(blocked, door_hp > 0.0)
	if blocked and not _shelter_was_blocked:
		for resident in residents:
			_arm_sheltered_resident(resident)
	_shelter_was_blocked = blocked
	layout.set_door_health(door_hp if blocked else 0.0, max_door_hp())


func _arm_sheltered_resident(resident: Node2D) -> void:
	if (mission.get("civilian_weapon_catalog") == null or not _blocked()
		or get_parent().get_meta("building_type", "") not in ARMAMENT_SHELTERS):
		return
	# This list receives human occupants only through completed shelter crossings.
	if is_instance_valid(resident) and resident.interior_building == self and residents.has(resident) and resident.escort != null:
		resident.escort.arm_from(WEAPONS.Source.SHELTER)


func _update_attackers(delta: float) -> void:
	if attackers.is_empty():
		return
	var blocked := _blocked()
	var available: Array[Node2D] = []
	for zombie in attackers.keys():
		if zombie != _crossing and not zombie.blocks_unit_motion() and not _exterior_combat(zombie):
			available.append(zombie)
	_assign_attack_stations(available, blocked)
	if _doorway_actor != _crossing and (not blocked or not _attack_stations.has(_doorway_actor)):
		_set_doorway_actor(null)
	var waiting: Array[Vector2] = []
	for zombie in available:
		if blocked and _attack_stations.has(zombie):
			var order: Dictionary = attackers[zombie]
			var station: Vector2 = _attack_stations[zombie]
			var side := station.x
			var clearance := layout.clearance(zombie) + 1.0
			var point := layout.exterior(clearance + station.y, side)
			var depth := layout.depth(zombie)
			var alignment := ARRIVAL if _cottage_entrance and side == 0.0 else 5.0
			var staged: bool = absf(_lateral(zombie.global_position) - side) < alignment \
				and depth <= BuildingInterior.EXTERIOR_OFFSET + 2.0 and (not _cottage_entrance or depth >= 0.0)
			var speed: float = zombie.combat_movement_speed()
			if staged or _walk(zombie, shelter_approach(side), speed, delta, false, 2.0):
				_step(zombie, point, speed, delta, true)
			if side == 0.0 and _cottage_entrance and not is_instance_valid(_crossing):
				_sort_doorway_actor(zombie)
			if not zombie.blocks_unit_attacks() and _elapsed >= float(order.next_hit) and zombie.global_position.distance_to(point) <= 6.0:
				order.next_hit = _elapsed + zombie.effective_attack_interval()
				var door_edge := maxf(layout.half_width - 2.0, 0.0)
				zombie.present_melee_execution(layout.exterior(0.0, clampf(side, -door_edge, door_edge)))
				_damage_entrance(zombie.entrance_damage())
				if not _blocked():
					return
		else:
			var station: Vector2 = _attack_stations.get(zombie, Vector2.ZERO)
			var clearance := layout.clearance(zombie) + 1.0
			if not blocked and station.x != 0.0 \
				and zombie.global_position.distance_to(layout.exterior(clearance + station.y, station.x)) <= 6.0:
				zombie.velocity = Vector2.ZERO
				continue
			var point := _waiting_point(zombie, waiting)
			if point.is_finite():
				waiting.append(point)
				_walk(zombie, point, zombie.combat_movement_speed(), delta, false)
			else:
				zombie.velocity = Vector2.ZERO


func _assign_attack_stations(available: Array[Node2D], blocked: bool) -> void:
	if not blocked:
		return
	for zombie in _attack_stations.keys():
		if not available.has(zombie):
			_attack_stations.erase(zombie)
	if _attack_stations.size() == 3:
		return
	var candidates := available.filter(func(zombie): return not _attack_stations.has(zombie))
	if candidates.is_empty():
		return
	var sides := _attack_sides(candidates[0])
	for side in _attack_stations.values():
		sides.erase(side)
	var count := mini(sides.size(), candidates.size())
	if count == 0:
		return
	var center := layout.exterior()
	candidates.sort_custom(func(a, b):
		return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	candidates.resize(count)
	if count < sides.size():
		# Fill the center first, then use the flank nearest the approaching group.
		var reference := _lateral(candidates.back().global_position)
		sides.sort_custom(func(a: Vector2, b: Vector2):
			if a.x == 0.0 or b.x == 0.0:
				return a.x == 0.0 and b.x != 0.0
			return absf(a.x - reference) < absf(b.x - reference))
		sides.resize(count)
	# Match left to right so attackers arriving together don't cross each other's approach.
	sides.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
	candidates.sort_custom(func(a, b): return _lateral(a.global_position) < _lateral(b.global_position))
	for i in count:
		_attack_stations[candidates[i]] = sides[i]


func _attack_sides(zombie: CharacterBody2D) -> Array[Vector2]:
	var sides: Array[Vector2] = []
	if shelter_approach().is_finite():
		sides.append(Vector2.ZERO)
	var clearance := layout.clearance(zombie) + 1.0
	var minimum_spacing := 2.0 * layout.side_clearance(zombie) + 2.0
	var fallback := sides.duplicate()
	for setback in [0.0, 6.0, 10.0]:
		for spacing: float in [ATTACK_FLANK, 15.0, minimum_spacing]:
			if spacing < minimum_spacing:
				continue
			var open := sides.duplicate()
			for side: float in [-spacing, spacing]:
				if shelter_approach(side).is_finite() and _can_stand(zombie, layout.exterior(clearance + setback, side), 1):
					open.append(Vector2(side, setback))
			if open.size() == sides.size() + 2:
				return open
			if open.size() > fallback.size():
				fallback = open
	return fallback


func _waiting_point(actor: Node2D, occupied: Array[Vector2]) -> Vector2:
	var best := Vector2.INF
	var distance := INF
	for row in range(1, 3 + occupied.size() / 4):
		for side in [-31.0, 31.0, -58.0, 58.0]:
			var point := _queue_point(actor, row, side)
			if absf(_lateral(point)) < 25.0 or layout.depth_at(point) < 42.0:
				continue
			if occupied.any(func(other): return point.distance_squared_to(other) < 24.0 * 24.0):
				continue
			var cost := actor.global_position.distance_squared_to(point)
			if cost < distance:
				distance = cost
				best = point
		if best.is_finite():
			break
	return best


func _lateral(point: Vector2) -> float:
	return (layout.to_local(point) - layout.entrance).dot(layout.across)


func _queue_point(actor: Node2D, row: int, side: float) -> Vector2:
	var raw := layout.exterior(32.0 + row * 27.0, side)
	var nav := get_world_2d().navigation_map
	if NavigationServer2D.map_get_iteration_id(nav) == 0:
		return actor.global_position
	return NavigationServer2D.map_get_closest_point(nav, raw)


func _exterior_combat(zombie: CharacterBody2D) -> bool:
	var defender: Node2D = zombie.aggro_target
	if not is_instance_valid(defender) or not defender.is_encounter_owner(zombie):
		return (_attack_stations.has(zombie) and layout.depth(zombie) <= 26.0
			and zombie.engage_close_exterior_resident())
	if zombie.global_position.distance_to(defender.global_position) > zombie.INFECTION_DISTANCE or not zombie._has_line_of_sight(defender):
		defender.leave_encounter(zombie)
		return false
	zombie.velocity = Vector2.ZERO
	return true


func _damage_entrance(amount: float) -> void:
	if amount <= 0.0 or not _blocked():
		return
	door_hp = maxf(door_hp - amount, 0.0)
	if door_hp == 0.0:
		door_closed = false
	_refresh_entrance()
	if _elapsed >= _next_noise:
		_next_noise = _elapsed + 0.8
		mission.emit_break_in_noise(self, layout.exterior(0.0), shelter_approach())


func _entrance_threatened() -> bool:
	var entrance := layout.exterior(BuildingInterior.WALL_WIDTH + 1.0)
	for zombie in get_tree().get_nodes_in_group("player_units"):
		if not mission.is_ancestor_of(zombie) or is_instance_valid(zombie.interior_building) or layout.depth(zombie) <= 0.0:
			continue
		if zombie.global_position.distance_to(entrance) > zombie.INFECTION_DISTANCE + 4.0:
			continue
		var ray := PhysicsRayQueryParameters2D.create(entrance, zombie.global_position, 1)
		if get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			return true
	return false


func _update_residents(delta: float) -> void:
	var working := recovery_remaining <= 0.0 and not signal_sealed and _blocked() and door_hp < max_door_hp()
	_assign_workers(working)
	var at_work := 0
	for i in workers.size():
		var actor := workers[i]
		if not is_instance_valid(actor) or actor == _crossing:
			continue
		var goal := layout.to_global(layout.repair_points[i])
		if _walk(actor, goal, actor.move_speed, delta, true):
			at_work += 1
			actor.note_barricade_work_visual()
		elif _stalled(actor):
			workers[i] = null
			_worker_retry[actor] = _elapsed + 2.0
	for resident in residents:
		if resident == _crossing or not resident.is_available_for_infection() or resident.threat_reaction.is_exposure_frozen():
			continue
		if not workers.has(resident):
			if recovery_remaining <= 0.0 and resident.current_health < resident.max_health:
				resident.current_health = minf(resident.current_health + rules.healing_per_second * delta, resident.max_health)
				resident.queue_redraw()
			if is_instance_valid(resident.priest_ai) and resident.priest_ai.is_casting_maledictum():
				continue
			if not departing.has(resident) and _engage_visible_carrier(resident, delta):
				continue
			if _resident_work_available(resident):
				_walk(resident, _work_point, resident.move_speed, delta, true)
				continue
			if not resident.local_warning.look_direction.is_zero_approx() and resident_at_rest(resident):
				resident.velocity = Vector2.ZERO
				continue
			_idle_inside(resident, delta)
	if at_work == 0:
		return
	var efficiency := 1.0 + (rules.second_worker_efficiency if at_work == 2 else 0.0)
	door_hp = minf(door_hp + delta * rules.build_per_second * efficiency, max_door_hp())
	_refresh_entrance()


func _assign_workers(working: bool) -> void:
	for i in workers.size():
		var current := workers[i]
		if not working or not is_instance_valid(current) or current == _work_actor or not current.is_available_for_infection() or departing.has(current) or current.threat_reaction.is_exposure_frozen():
			workers[i] = null
		if not working or workers[i] != null:
			continue
		var best := INF
		var goal := layout.to_global(layout.repair_points[i])
		for resident in residents:
			if workers.has(resident) or departing.has(resident) or resident == _work_actor or not resident.is_available_for_infection() or resident.threat_reaction.is_exposure_frozen() or _elapsed < float(_worker_retry.get(resident, 0.0)):
				continue
			var distance: float = resident.global_position.distance_squared_to(goal)
			if distance < best and not _path(resident.global_position, goal, layout.map, 4.0).is_empty():
				best = distance
				workers[i] = resident


func _displace_outside(actor: CharacterBody2D) -> bool:
	if not _crossing_started and not _vacating.has(actor):
		return true
	var missing := layout.clearance(actor) + rules.crossing_clearance - layout.depth(actor)
	if missing <= 0.0:
		return true
	var direction := layout.to_global(layout.outward) - layout.global_position
	actor.move_and_collide(direction * missing)
	return layout.depth(actor) >= layout.clearance(actor) + rules.crossing_clearance - 0.05


func _update_battle(delta: float) -> void:
	var single_file := _single_file_entrance()
	for zombie in monsters:
		if zombie == _crossing or zombie.blocks_unit_motion():
			continue
		var target: Node2D = _nearest_reachable(zombie, residents, true)
		if target != zombie.aggro_target:
			_search_positions.erase(zombie)
			if is_instance_valid(zombie.aggro_target):
				zombie.aggro_target.leave_encounter(zombie)
			zombie.aggro_target = target
		if target == null:
			_melee_positions.erase(zombie)
			if zombie.unit_vision != null and residents.size() > _converting_residents.size():
				_search_room(zombie, delta)
			else:
				_idle_inside(zombie, delta)
		elif single_file and _make_room_for_entry(zombie, delta):
			target.leave_encounter(zombie)
			_melee_positions.erase(zombie)
		elif zombie.unit_abilities != null and zombie.unit_abilities.try_combat_action(target):
			_melee_positions.erase(zombie)
		elif zombie.engage_defender(target):
			_melee_positions.erase(zombie)
			_foyer_positions.erase(zombie)
			if attackers.is_empty():
				_shift_melee_contact(zombie, target, delta)
		elif not single_file and _make_room_for_entry(zombie, delta):
			_melee_positions.erase(zombie)
		elif not _advance_to_melee(zombie, target, delta) and layout.depth(zombie) > -34.0:
			_idle_inside(zombie, delta)
	for resident in residents:
		if resident.is_restrained():
			continue
		if resident.threat_reaction.is_exposure_frozen():
			continue
		if not resident.is_available_for_infection() or resident.priest_routine != null:
			_melee_positions.erase(resident)
			resident.close_civilian_melee_gap(delta)
			continue
		var target: Node2D = _nearest_reachable(resident, monsters)
		if target == null:
			_melee_positions.erase(resident)
			continue
		_engage_resident_target(resident, target, delta)


func _search_room(zombie: CharacterBody2D, delta: float) -> void:
	# Check the room from another angle without targeting a hidden resident.
	var entrance := layout.interior()
	var goal: Vector2 = _search_positions.get(zombie, entrance)
	var stalled := _stalled(zombie)
	if zombie.global_position.distance_to(goal) <= ARRIVAL or stalled:
		_paths.erase(zombie)
		if goal == entrance or stalled:
			for local in layout.rest_points:
				var point := layout.to_global(local)
				if zombie.global_position.distance_to(point) < SHELTER_PLACE_SPACING or point.distance_to(goal) < ARRIVAL:
					continue
				if _can_stand(zombie, point) and not _path(zombie.global_position, point, layout.map, 1.0).is_empty():
					goal = point
					break
		else:
			goal = entrance
	_search_positions[zombie] = goal
	_walk(zombie, goal, zombie.combat_movement_speed(), delta, true)


func _engage_visible_carrier(resident: Node2D, delta: float) -> bool:
	if not resident.threat_detection.detection_enabled or not (resident.guard_ai != null or resident.priest_guard != null \
		or resident.has_civilian_melee_weapon() or resident.has_civilian_ranged_weapon()): return false
	var visible: Array[Node2D] = resident.threat_detection.known_exposed_threats().filter(resident.threat_detection._is_visible_target)
	var target := _nearest_reachable(resident, visible)
	if target == null: return false
	_engage_resident_target(resident, target, delta)
	return true


func _engage_resident_target(resident: Node2D, target: Node2D, delta: float) -> void:
	var distance := resident.global_position.distance_to(target.global_position)
	if resident.defense_ranged_weapon and (resident.guard_ai != null or resident.priest_guard != null or resident.has_civilian_ranged_weapon()) \
		and distance <= resident.defense_weapon_range and _line_clear(resident, target) \
		and (not resident.has_civilian_ranged_weapon() or distance > resident.MONSTER_CONTACT_DISTANCE):
		_melee_positions.erase(resident)
		if resident.has_destination or not resident.velocity.is_zero_approx():
			resident._stop_movement()
		else:
			resident.try_fire_defense_bolt(target)
	elif not resident.try_melee_contact(target):
		_advance_to_melee(resident, target, delta)
	else:
		_melee_positions.erase(resident)


func _single_file_entrance() -> bool:
	return _cottage_entrance or layout.half_width < 25.0


func _make_room_for_entry(zombie: CharacterBody2D, delta: float) -> bool:
	if attackers.is_empty() or _crossing_out:
		_foyer_positions.erase(zombie)
		return false
	var previous: Vector2 = _foyer_positions.get(zombie, Vector2.INF)
	if previous.is_finite() and not _stalled(zombie):
		_walk(zombie, previous, zombie.combat_movement_speed(), delta, true)
		return true
	_foyer_positions.erase(zombie)
	var single_file := _single_file_entrance()
	var clear_depth := 48.0 if single_file else 32.0
	var clear_side := 2.0 * layout.side_clearance(zombie) + 4.0 if single_file else 20.0
	if single_file:
		if layout.depth(zombie) < -clear_depth or absf(_lateral(zombie.global_position) - _crossing_lane) >= clear_side:
			return false
	elif not _crossing_started or not is_instance_valid(_crossing) or layout.depth(zombie) < -27.0 or layout.depth(_crossing) > 8.0:
		return false
	var best := Vector2.INF
	var distance := INF
	for depth in [20.0, 26.0, 34.0, 42.0, 56.0, 68.0]:
		for side in [-42.0, 42.0, -32.0, 32.0, -16.0, 16.0, 0.0]:
			var raw := layout.interior(side, depth)
			var point := NavigationServer2D.map_get_closest_point(layout.map, raw)
			var cost := zombie.global_position.distance_squared_to(point)
			if cost >= distance or layout.depth_at(point) > -18.0:
				continue
			if layout.depth_at(point) > -clear_depth and absf(_lateral(point) - _crossing_lane) < clear_side:
				continue
			if point.distance_to(previous) < 4.0:
				continue
			if _foyer_positions.values().any(func(other): return point.distance_to(other) < 18.0):
				continue
			var route := _path(zombie.global_position, point, layout.map, 1.0)
			if _can_stand(zombie, point) and not route.is_empty() and (single_file or _can_start_route(zombie, route)):
				best = point
				distance = cost
	if not best.is_finite():
		return false
	_foyer_positions[zombie] = best
	_walk(zombie, best, zombie.combat_movement_speed(), delta, true)
	return true


func _shift_melee_contact(zombie: CharacterBody2D, target: Node2D, delta: float) -> void:
	var blocked: Array[Node2D] = []
	for ally in monsters:
		if ally != zombie and ally.aggro_target == target and not target.is_encounter_owner(ally) and _stalled(ally):
			if zombie.global_position.distance_to(ally.global_position) < 28.0:
				blocked.append(ally)
	if blocked.is_empty():
		return
	var direction := target.global_position.direction_to(zombie.global_position)
	var best := zombie.global_position
	var clearance := _distance_from_blocked_allies(best, blocked)
	for angle in [-PI / 18, PI / 18, -PI / 9, PI / 9, -PI / 6, PI / 6, -PI / 4, PI / 4, -PI / 3, PI / 3]:
		var point: Vector2 = target.global_position + direction.rotated(angle) * (zombie.INFECTION_DISTANCE - 0.4)
		var candidate := _distance_from_blocked_allies(point, blocked)
		if candidate <= clearance + 2.0 or not contains(point):
			continue
		if not zombie.test_move(zombie.global_transform, point - zombie.global_position) and _melee_position_clear(zombie, target, point, zombie.INFECTION_DISTANCE):
			best = point
			clearance = candidate
	if best != zombie.global_position:
		_step(zombie, best, zombie.combat_movement_speed(), delta)


func _distance_from_blocked_allies(point: Vector2, allies: Array[Node2D]) -> float:
	var distance := INF
	for ally in allies:
		distance = minf(distance, point.distance_to(ally.global_position))
	return distance


func _advance_to_melee(actor: CharacterBody2D, target: Node2D, delta: float) -> bool:
	var zombie := actor.is_in_group("player_units")
	var reach: float = actor.INFECTION_DISTANCE if zombie else actor.melee_reach()
	var speed: float = actor.combat_movement_speed() if zombie else actor.tactical_move_speed(actor.move_speed)
	var previous: Vector2 = _melee_positions.get(actor, Vector2.INF)
	var stalled := _stalled(actor)
	if previous.is_finite() and _melee_position_clear(actor, target, previous, reach - 0.5) and not stalled:
		_walk(actor, previous, speed, delta, true, 1.0)
		return true
	_melee_positions.erase(actor)
	if stalled:
		_paths.erase(actor)
	var direction := target.global_position.direction_to(actor.global_position)
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	var best := Vector2.INF
	var distance := INF
	for i in 16:
		var raw := target.global_position + direction.rotated(float(i) * TAU / 16.0) * (reach - 1.0)
		var point := NavigationServer2D.map_get_closest_point(layout.map, raw)
		var cost := actor.global_position.distance_squared_to(point)
		if cost >= distance or (stalled and point.distance_to(previous) < 3.0) or not _melee_position_clear(actor, target, point, reach - 0.5):
			continue
		var route := _path(actor.global_position, point, layout.map, 1.0)
		if route.is_empty():
			continue
		if not _can_start_route(actor, route):
			cost += 1600.0
		if cost < distance:
			best = point
			distance = cost
	if not best.is_finite():
		actor.velocity = Vector2.ZERO
		return false
	_melee_positions[actor] = best
	_walk(actor, best, speed, delta, true, 1.0)
	return true


func _melee_position_clear(actor: CharacterBody2D, target: Node2D, point: Vector2, reach: float) -> bool:
	if point.distance_to(target.global_position) > reach:
		return false
	var ray := PhysicsRayQueryParameters2D.create(point, target.global_position, 1)
	if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
		return false
	var shape: RectangleShape2D = actor.get_node("CollisionShape2D").shape
	for other in _melee_positions:
		if other == actor:
			continue
		var difference: Vector2 = point - _melee_positions[other]
		if absf(difference.x) < shape.size.x + 0.5 and absf(difference.y) < shape.size.y + 0.5:
			return false
	return _can_stand(actor, point)


func _can_stand(actor: CharacterBody2D, point: Vector2, collision_mask := 1 | 2 | 8) -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = actor.get_node("CollisionShape2D").shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = collision_mask
	query.exclude = [actor.get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _can_start_route(actor: CharacterBody2D, route: PackedVector2Array) -> bool:
	for point in route:
		var motion := (point - actor.global_position).limit_length(8.0)
		if motion.length_squared() > 4.0:
			return not actor.test_move(actor.global_transform, motion)
	return true


func _nearest_reachable(actor: Node2D, candidates: Array[Node2D], living_residents := false) -> Node2D:
	var target: Node2D = null
	var best := INF
	for candidate in candidates:
		if not is_instance_valid(candidate) or not candidate.is_alive():
			continue
		if living_residents and (candidate.current_health <= 0.0 or not (candidate.is_available_for_infection() or candidate.can_join_encounter())):
			continue
		var distance := actor.global_position.distance_squared_to(candidate.global_position)
		if distance >= best:
			continue
		if actor.unit_vision != null:
			var in_contact: bool = living_residents and candidate.is_encounter_owner(actor) and distance <= actor.INFECTION_DISTANCE * actor.INFECTION_DISTANCE
			if (not in_contact and not actor.unit_vision.contains(candidate.global_position)) or not _line_clear(actor, candidate):
				continue
		elif not _line_clear(actor, candidate) and _path(actor.global_position, candidate.global_position, layout.map, BuildingInterior.NAV_CLEARANCE).is_empty():
			continue
		best = distance
		target = candidate
	return target


func _line_clear(actor: Node2D, target: Node2D) -> bool:
	var ray := PhysicsRayQueryParameters2D.create(actor.global_position, target.global_position, 1)
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func _assign_rest(actor: Node2D) -> void:
	for local in layout.rest_points:
		var point := layout.to_global(local)
		if not _rest.values().has(point):
			_rest[actor] = point
			return
	_rest[actor] = actor.global_position


func _reserve_shelter_place(actor: CharacterBody2D, relocating := false) -> bool:
	var start := actor.global_position if relocating else layout.interior()
	var previous: Vector2 = _rest.get(actor, Vector2.INF)
	var best := Vector2.INF
	var best_score := -INF
	for local in layout.rest_points:
		var point := layout.to_global(local)
		var depth := layout.depth_at(point)
		if depth > -_shelter_door_clearance and absf(_lateral(point)) < layout.half_width:
			continue
		if (local.distance_to(layout.repair_points[0]) < _shelter_repair_clearance
			or local.distance_to(layout.repair_points[1]) < _shelter_repair_clearance):
			continue
		var separation := INF
		for other in _rest:
			if other != actor:
				separation = minf(separation, point.distance_squared_to(_rest[other]))
		if separation < SHELTER_PLACE_SPACING * SHELTER_PLACE_SPACING:
			continue
		# Spread the initial places out. A stalled resident needs a nearby place
		# it can reach without walking past the same obstruction again.
		var score := -start.distance_squared_to(point) if relocating else separation
		if score <= best_score or point == previous or not _can_stand(actor, point):
			continue
		if relocating:
			if actor.test_move(actor.global_transform, point - start):
				continue
		elif _path(start, point, layout.map, 1.0).is_empty():
			continue
		best = point
		best_score = score
	if not best.is_finite():
		return false
	_rest[actor] = best
	_paths.erase(actor)
	return true


func _idle_inside(actor: CharacterBody2D, delta: float) -> void:
	if actor == _crossing or not _rest.has(actor):
		return
	if _walk(actor, _rest[actor], actor.move_speed, delta, true, 2.0):
		return
	if reserve_shelter_places and not actor.is_in_group("player_units") and _stalled(actor):
		if not _reserve_shelter_place(actor, true):
			_paths.erase(actor)


func _walk(actor: CharacterBody2D, goal: Vector2, speed: float, delta: float, inside: bool, tolerance := ARRIVAL) -> bool:
	if actor.global_position.distance_to(goal) <= tolerance:
		actor.velocity = Vector2.ZERO
		return true
	var nav := layout.map if inside else get_world_2d().navigation_map
	var route: Dictionary = _paths.get(actor, {})
	if route.is_empty() or route.nav != nav or route.goal.distance_to(goal) > 5.0 or _elapsed >= float(route.retry):
		var points := _path(actor.global_position, goal, nav, 5.0)
		var stall_since: float = _elapsed
		var progress := actor.global_position.distance_to(goal)
		if not route.is_empty() and route.nav == nav and route.goal.distance_to(goal) <= 5.0:
			stall_since = route.stall_since
			if progress < float(route.progress) - 2.0:
				stall_since = _elapsed
			else:
				progress = route.progress
		route = {"nav": nav, "goal": goal, "points": points, "index": 0,
			"retry": _elapsed + REPATH_SECONDS, "progress": progress, "stall_since": stall_since}
		_paths[actor] = route
	var points: PackedVector2Array = route.points
	var i: int = route.index
	if i == 0 and points.size() > 1 and actor.global_position.distance_to(points[0]) < BuildingInterior.NAV_CLEARANCE:
		var rejoin := (points[1] - actor.global_position).limit_length(8.0)
		if not actor.test_move(actor.global_transform, rejoin):
			i = 1
	while i < points.size() and actor.global_position.distance_to(points[i]) <= tolerance:
		i += 1
	route.index = i
	if i < points.size():
		_step(actor, points[i], speed, delta, true)
	else:
		actor.velocity = Vector2.ZERO
	return false


func _stalled(actor: Node2D) -> bool:
	return _paths.has(actor) and _elapsed - float(_paths[actor].stall_since) >= 2.0


func _path(from: Vector2, to: Vector2, nav: RID, tolerance: float) -> PackedVector2Array:
	if NavigationServer2D.map_get_iteration_id(nav) == 0:
		return PackedVector2Array()
	var path := NavigationServer2D.map_get_path(nav, from, to, true)
	if path.is_empty() or path[-1].distance_to(to) > tolerance:
		return PackedVector2Array()
	return path


func _step(actor: CharacterBody2D, goal: Vector2, speed: float, delta: float, bypass_units := false) -> void:
	if actor.has_method("is_restrained") and actor.is_restrained():
		return
	if actor.has_method("barricade_speed_factor"):
		speed *= actor.barricade_speed_factor()
	var motion := (goal - actor.global_position).limit_length(speed * delta)
	if bypass_units and not motion.is_zero_approx():
		var collision := KinematicCollision2D.new()
		if actor.test_move(actor.global_transform, motion, collision) and collision.get_collider() is CharacterBody2D:
			var blocker := collision.get_collider() as CharacterBody2D
			var side := signf(motion.cross(actor.global_position - blocker.global_position))
			if side == 0.0:
				side = 1.0 if actor.get_instance_id() % 2 == 0 else -1.0
			for angle: float in [side * PI / 3.0, -side * PI / 3.0, side * PI / 2.0, -side * PI / 2.0]:
				var detour := motion.rotated(angle)
				if not actor.test_move(actor.global_transform, detour):
					motion = detour
					break
	actor.velocity = motion / delta
	actor.move_and_slide()
	if actor.has_method("hit_blocking_barricade"):
		actor.hit_blocking_barricade()
