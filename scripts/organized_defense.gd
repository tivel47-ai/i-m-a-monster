extends Node2D

signal resident_arrived(actor: Node2D)
## Shared geometry and capacity. This component never distributes enemy coordinates.
const DEFENDER = preload("res://scripts/organized_defender.gd")
@export var arrival_radius: float = 65.0
@export var spacing: float = 30.0
@export var minimum_radius: float = 65.0
@export var contraction_delay: float = 8.0
@export var intercept_distance: float = 55.0
@export var assistance_distance: float = 100.0
@export var decision_interval: float = 0.35
@export var failed_route_memory: float = 6.0
@export var assistance_switch_margin: int = 2
@export var flank_reinforcement_trigger: float = 0.3
@export var flank_reinforcement_goal: float = 0.6
@export var flank_donor_floor: float = 0.5
@export var church_marker_path: NodePath
@export var church_building_path: NodePath
@export var outward_direction: Vector2 = Vector2.DOWN
@export var debug_enabled: bool = false:
	set(value):
		debug_enabled = value
		queue_redraw()
var residents: Array[Node] = []
var members: Dictionary = {}
var places: Dictionary = {}
var controllers: Dictionary = {}
var outside_since: Dictionary = {}
var settling: Dictionary = {}
var center: Vector2
var forward: Vector2 = Vector2.DOWN
var radius: float = 65.0
var low_density: float = 0.0
var physical_population: int = 0
var capacity_population: int = 0
var configured: bool = false
var arrival_marker: Node2D
var slots: Array[Vector2] = []
var _next_refresh: float = 0.0
var _last_refresh: float = 0.0
var _started: bool = false
var _next_transfer: float = 0.0
var _flank_peak: Array[int] = [0, 0, 0]
var _reinforcement_flank: int = -1
var _slot_radius: float = -1.0
var _capacity_cache: Dictionary = {}
var _protected_iteration := -1
var _slot_sides: Dictionary = {}
var _slot_ranks: Dictionary = {}
var _slot_sections: Dictionary = {}
var _monsters: Array[Node2D] = []
var _monster_frame := -1
var _flank_losses: Array[bool] = [false, false, false]
@onready var service = get_parent()

func initialize(actors: Array[Node]) -> void:
	residents = actors.duplicate()
	var map = service.get_parent()
	if not church_marker_path.is_empty(): arrival_marker = map.get_node_or_null(church_marker_path)
	if arrival_marker == null: arrival_marker = map.get_node_or_null("VillagePointsOfInterest/Church")
	if arrival_marker == null: arrival_marker = map.get_node_or_null("PointsOfInterest/Church")
	if arrival_marker == null: return # No church in the small test map; keep its previous AI.
	center = arrival_marker.global_position
	var building = map.get_node_or_null(church_building_path) if not church_building_path.is_empty() else map.get_node_or_null("NavigationRegion2D/Buildings/Public/Church")
	forward = outward_direction.normalized()
	if building != null: forward = building.global_position.direction_to(center)
	if forward.is_zero_approx(): forward = Vector2.DOWN
	configured = true
	radius = maxf(minimum_radius, spacing * 2.0)
	for actor in residents:
		controllers[actor.get_instance_id()] = DEFENDER.new(self, actor)

func active() -> bool:
	return configured and is_instance_valid(service.alert) and service.alert.level >= service.alert.Level.ORGANIZED_DEFENSE

func register_resident(actor: Node) -> void:
	if residents.has(actor): return
	residents.append(actor)
	if configured:
		controllers[actor.get_instance_id()] = DEFENDER.new(self, actor)

func eligible(actor: Variant) -> bool:
	# Mixed physical queries also return zombies and scenery. Only registered
	# mission residents have the infection-state contract used below.
	if not is_instance_valid(actor) or not (actor is Node): return false
	if not controllers.has(actor.get_instance_id()): return false
	return not actor.is_queued_for_deletion() and actor.is_alive() and actor.infection_state != actor.InfectionState.TRANSFORMING

func sector_rects(extent: float) -> Array[Rect2]:
	var side := extent * 0.65
	var front := extent * 0.55
	var width := spacing * 2.0
	var back := -spacing * 1.5
	return [
		Rect2(-side - width, back, width, front - back),
		Rect2(-side, front, side * 2.0, width),
		Rect2(side, back, width, front - back),
	]

func formation_local(point: Vector2) -> Vector2:
	var offset := point - center
	return Vector2(offset.dot(forward.orthogonal()), offset.dot(forward))

func formation_world(point: Vector2) -> Vector2:
	return center + forward.orthogonal() * point.x + forward * point.y

func inside(point: Vector2, margin: float = 0.0) -> bool:
	if is_instance_valid(service.last_stand):
		return service.last_stand.inside_defenses(point, margin)
	var local := formation_local(point)
	for rect in sector_rects(radius):
		if rect.grow(margin).has_point(local): return true
	# The priest and his two protectors stand between the three lines.
	return Rect2(-spacing * 1.5, -spacing * 0.5, spacing * 3.0, spacing).grow(margin).has_point(local)

func sector(point: Vector2) -> int:
	if is_instance_valid(service.last_stand):
		if _slot_sides.has(point): return _slot_sides[point]
		return service.last_stand.defense_side(point)
	var local := formation_local(point)
	var rects := sector_rects(radius)
	var best := 0
	var distance := INF
	for i in rects.size():
		var rect := rects[i]
		var gap := local.distance_squared_to(local.clamp(rect.position, rect.end))
		if gap < distance:
			best = i
			distance = gap
	return best

func central_role(actor: Node2D) -> bool:
	return actor.priest_routine != null or actor.priest_guard != null

func controller(actor: Node) -> RefCounted:
	return controllers.get(actor.get_instance_id()) if is_instance_valid(actor) else null

func arrived(actor: Node) -> bool:
	return is_instance_valid(actor) and members.has(actor.get_instance_id())

func exterior_monsters() -> Array[Node2D]:
	var frame := Engine.get_physics_frames()
	if _monster_frame != frame:
		_monster_frame = frame
		_monsters.clear()
		for monster in get_tree().get_nodes_in_group("player_units"):
			if service.get_parent().is_ancestor_of(monster) and monster.is_alive() and not is_instance_valid(monster.interior_building):
				_monsters.append(monster)
	return _monsters

func melee_support_available(actor: Node2D, enemy: Node2D) -> bool:
	var committed := 0
	for behavior in controllers.values():
		var resident: Variant = behavior.actor
		if not eligible(resident) or resident == actor: continue
		if resident.encounter_participants.has(enemy) or (behavior.target == enemy and not behavior.ranged()):
			committed += 1
			if committed >= 3: return false
	return true

func check_arrival(actor: Node2D) -> void:
	if not active() or not eligible(actor) or arrived(actor): return
	var fortified := is_instance_valid(service.last_stand)
	if fortified:
		if is_instance_valid(actor.interior_building) or not inside(actor.global_position): return
	elif not service.visible(actor, arrival_marker, arrival_radius): return
	var id = actor.get_instance_id()
	members[id] = weakref(actor)
	settling[id] = true
	resident_arrived.emit(actor)
	if fortified:
		controller(actor).next_position_retry = service.elapsed + decision_interval * float(id % 23) / 23.0
	if actor.escort != null:
		actor.escort.arm_on_arrival()
		if is_instance_valid(actor.escort.leader): actor.escort.release("physical church arrival")
	_next_refresh = 0.0

func _physics_process(_delta: float) -> void:
	if not active(): return
	if not _started:
		_started = true
		_last_refresh = service.elapsed
		for behavior in controllers.values(): behavior.activate()
	for actor in residents:
		if eligible(actor): check_arrival(actor)
	if service.elapsed < _next_refresh: return
	var elapsed = maxf(service.elapsed - _last_refresh, 0.0)
	_last_refresh = service.elapsed
	_next_refresh = service.elapsed + maxf(decision_interval, 0.05)
	refresh(elapsed)
	if debug_enabled: queue_redraw()

func _draw() -> void:
	if not debug_enabled or not active(): return
	if is_instance_valid(service.last_stand):
		for point in slots:
			draw_circle(to_local(point), 3.0, Color(0.2, 0.6, 1.0, 0.5))
		for point in places.values():
			draw_circle(to_local(point), 3.0, Color(0.2, 1.0, 0.4, 0.8))
		return
	for rect in sector_rects(radius):
		var polygon := PackedVector2Array()
		for point: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
			polygon.append(to_local(formation_world(point)))
		draw_colored_polygon(polygon, Color(0.2, 0.6, 1.0, 0.08))
		polygon.append(polygon[0])
		draw_polyline(polygon, Color(0.2, 0.6, 1.0, 0.65), 1.5)
	draw_arc(to_local(center), arrival_radius, 0, TAU, 48, Color(0.2, 1.0, 0.4, 0.5))
	for point in places.values(): draw_circle(to_local(point), 3.0, Color(0.2, 0.6, 1.0, 0.8))

func refresh(delta: float) -> void:
	var protected := is_instance_valid(service.last_stand)
	var representative: Node2D
	for actor in residents:
		if eligible(actor):
			representative = actor
			break
	for id in controllers.keys():
		if not eligible(controllers[id].actor):
			if protected and places.has(id) and _slot_ranks.has(places[id]):
				_flank_losses[sector(places[id])] = true
			controllers.erase(id)
			members.erase(id)
			places.erase(id)
			outside_since.erase(id)
			settling.erase(id)
	residents = residents.filter(func(actor): return eligible(actor))
	update_flank_strength()
	if representative == null: return
	var iteration := NavigationServer2D.map_get_iteration_id(representative.navigation_agent.get_navigation_map())
	if iteration == 0: return
	if protected and iteration != _protected_iteration:
		slots = build_slots(representative, radius)
		_protected_iteration = iteration
		for id in places.keys():
			if not slots.has(places[id]): places.erase(id)
	if slots.is_empty():
		slots = build_slots(representative, radius)
		_slot_radius = radius
	physical_population = 0
	capacity_population = 0
	var immediate = false
	for actor in residents:
		var id = actor.get_instance_id()
		var within = inside(actor.global_position)
		if within: physical_population += 1 # All living residents, including priest and personal guards.
		if arrived(actor):
			if within:
				outside_since.erase(id)
				settling.erase(id)
			elif not outside_since.has(id): outside_since[id] = service.elapsed
			var returning_nearby = inside(actor.global_position, spacing) and controller(actor).mode in ["return", "travel", "position"]
			if within or settling.has(id) or returning_nearby or service.elapsed - float(outside_since.get(id, service.elapsed)) < contraction_delay:
				capacity_population += 1
		var behavior = controller(actor)
		if (within or inside(actor.global_position, intercept_distance)) and (actor.is_in_collision() or behavior.immediate_until > service.elapsed): immediate = true
	capacity_population = maxi(capacity_population, physical_population)
	if protected:
		assign_rank_posts()
		return
	if immediate: return # Only danger at the church, never a remote battle elsewhere.
	var wanted = maxf(minimum_radius, sqrt(float(capacity_population)) * spacing)
	var candidate_slots = build_slots(representative, wanted)
	# Bounded work per refresh, not a maximum resident capacity. Obstructed maps grow progressively.
	for attempt in range(6):
		if candidate_slots.size() >= capacity_population: break
		wanted += spacing
		candidate_slots = build_slots(representative, wanted)
	if candidate_slots.size() < capacity_population:
		wanted = maxf(wanted, radius + spacing)
		candidate_slots = build_slots(representative, wanted)
	if wanted < radius - spacing * 0.5:
		low_density += delta
		if low_density < contraction_delay: return
	elif wanted <= radius:
		low_density = 0.0
		if _slot_radius == radius: return
	else: low_density = 0.0
	radius = wanted
	slots = candidate_slots
	_slot_radius = radius
	# Keep every still-valid reservation. Invalid outer places are reacquired locally.
	for id in places.keys():
		if not inside(places[id]): places.erase(id)
	# Reserve the support group's physical space before ordinary arrivals fill
	# the rear. Its movement and combat still belong to PriestGuard.
	for resident in residents:
		if resident.priest_routine == null or not arrived(resident): continue
		var priest_place = position_for(resident)
		if not priest_place.is_finite(): continue
		for protector in residents:
			if protector.priest_guard != null and arrived(protector):
				position_for(protector, priest_place, protector.priest_guard.protection_radius * 0.8)

func build_slots(actor: Node2D, extent: float) -> Array[Vector2]:
	var step := maxf(post_spacing(), actor.navigation_agent.radius * 2.0 + 2.0)
	var nav: RID = actor.navigation_agent.get_navigation_map()
	var last_stand: Node = service.last_stand
	var protected := is_instance_valid(last_stand)
	var key := Vector3(0.0 if protected else extent, step, NavigationServer2D.map_get_iteration_id(nav))
	if _capacity_cache.has(key): return _capacity_cache[key]
	var candidates: Array[Vector2] = [center, formation_world(Vector2(-step, 0)), formation_world(Vector2(step, 0))]
	if protected:
		_slot_sides.clear()
		_slot_ranks.clear()
		_slot_sections.clear()
		var ranks: Array[PackedVector2Array] = last_stand.defense_ranks(step)
		for rank in ranks.size():
			for point in ranks[rank]:
				if central_slot(point): continue
				_slot_ranks[point] = rank
				candidates.append(point)
	else:
		for rect in sector_rects(extent):
			var columns := maxi(1, int(floor(rect.size.x / step)))
			var rows := maxi(1, int(floor(rect.size.y / step)))
			var size := Vector2(columns - 1, rows - 1) * step
			for row in rows:
				for column in columns:
					var point := rect.get_center() - size * 0.5 + Vector2(column, row) * step
					candidates.append(formation_world(point))
	var result: Array[Vector2] = []
	var origin := NavigationServer2D.map_get_closest_point(nav, center)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = actor.get_node("CollisionShape2D").shape
	query.collision_mask = 1
	for point in candidates:
		if protected and (not inside(point) or not last_stand.keeps_door_clear(point, step * 0.9)): continue
		if protected and result.any(func(other): return other.distance_to(point) < step * 0.9): continue
		if NavigationServer2D.map_get_closest_point(nav, point).distance_to(point) > 1.0: continue
		query.transform = Transform2D(0, point)
		if not actor.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty(): continue
		var path := NavigationServer2D.map_get_path(nav, origin, point, true, actor.navigation_agent.navigation_layers)
		if path.is_empty() or path[-1].distance_to(point) > 1.0: continue
		result.append(point)
		if protected:
			var section: int = last_stand.defense_section(point)
			_slot_sections[point] = section
			_slot_sides[point] = last_stand.sections[section].side
	_capacity_cache[key] = result
	return result

func central_slot(point: Vector2) -> bool:
	var width := post_spacing()
	return Rect2(-width * 1.5, -width * 0.5, width * 3.0, width).has_point(formation_local(point))

func redistribute_rank_posts() -> bool:
	var released := false
	for actor in residents:
		if not ready_for_rank_post(actor) or not inside(actor.global_position): continue
		var behavior := controller(actor)
		if behavior.transfer_sector >= 0 or behavior.mode in ["combat", "assist", "hold_contact", "local_rescue"]: continue
		released = places.erase(actor.get_instance_id()) or released
	if released:
		assign_rank_posts(true)
	return released


func ready_for_rank_post(actor: Variant) -> bool:
	return (eligible(actor) and arrived(actor) and not central_role(actor) and actor.is_available_for_infection()
		and not is_instance_valid(actor.building_task) and not is_instance_valid(actor.interior_building)
		and controller(actor).next_position_retry <= service.elapsed)


func assign_rank_posts(spread := false) -> void:
	var waiting: Array[Node2D] = []
	for actor in residents:
		if ready_for_rank_post(actor) and not places.has(actor.get_instance_id()):
			waiting.append(actor)
	if waiting.is_empty(): return
	var occupied: Array = places.values()
	var section_demand := {}
	var spread_weight := 0.0
	if spread:
		# Distribute the available defenders along the ordered sections, accounting for occupied posts.
		var section_count: int = service.last_stand.sections.size()
		var population := waiting.size() + occupied.filter(func(point): return _slot_sections.has(point)).size()
		for i in population:
			var section := floori((i + 0.5) * section_count / population)
			section_demand[section] = int(section_demand.get(section, 0)) + 1
		for point in occupied:
			var section: int = _slot_sections.get(point, -1)
			section_demand[section] = maxi(int(section_demand.get(section, 0)) - 1, 0)
		spread_weight = service.last_stand.defense_bounds.size.length()
	var assigned: Array[Node2D] = []
	# Reserve existing rear positions for arriving ranged specialists.
	var ranged_waiting := waiting.filter(func(actor): return ranged_post_priority(actor) == 2)
	ranged_waiting.append_array(waiting.filter(func(actor): return ranged_post_priority(actor) == 1))
	for actor: Node2D in ranged_waiting:
		var nearest := INF
		var selected := Vector2.INF
		var behavior := controller(actor)
		for point in slots:
			var rank: int = _slot_ranks.get(point, -1)
			if rank < 1 or occupied.has(point) or behavior.failed_point(point): continue
			var score := actor.global_position.distance_to(point) + (2 - rank) * post_spacing()
			if spread: score -= int(section_demand.get(_slot_sections[point], 0)) * spread_weight
			if score < nearest:
				nearest = score
				selected = point
		if not selected.is_finite(): continue
		places[actor.get_instance_id()] = selected
		assigned.append(actor)
		occupied.append(selected)
		waiting.erase(actor)
		if spread:
			var section: int = _slot_sections[selected]
			section_demand[section] = maxi(int(section_demand.get(section, 0)) - 1, 0)
	for rank in range(3):
		var options: Array[Vector2] = []
		var capacity: Dictionary = {}
		var filled: Dictionary = {}
		for point in slots:
			if _slot_ranks.get(point, -1) != rank: continue
			var section: int = _slot_sections[point]
			capacity[section] = int(capacity.get(section, 0)) + 1
			if occupied.has(point):
				filled[section] = int(filled.get(section, 0)) + 1
			else:
				options.append(point)
		while not options.is_empty() and not waiting.is_empty():
			var lowest_fill := INF
			var nearest := INF
			var selected_actor := -1
			var selected_post := -1
			for j in options.size():
				var section: int = _slot_sections[options[j]]
				var fill := float(filled.get(section, 0)) / int(capacity[section])
				if spread: fill -= int(section_demand.get(section, 0))
				if fill > lowest_fill: continue
				for i in waiting.size():
					var actor := waiting[i]
					var distance := actor.global_position.distance_squared_to(options[j])
					if (fill < lowest_fill or distance < nearest) and not controller(actor).failed_point(options[j]):
						lowest_fill = fill
						nearest = distance
						selected_actor = i
						selected_post = j
			if selected_actor < 0: break
			var actor := waiting.pop_at(selected_actor) as Node2D
			var point := options.pop_at(selected_post) as Vector2
			var section: int = _slot_sections[point]
			filled[section] = int(filled.get(section, 0)) + 1
			places[actor.get_instance_id()] = point
			assigned.append(actor)
			if spread:
				section_demand[section] = maxi(int(section_demand.get(section, 0)) - 1, 0)
		if waiting.is_empty(): break
	# Uncross routes within the new batch before anyone starts moving.
	# Keep ranged specialists behind the front rank where possible.
	for i in assigned.size():
		var first := assigned[i]
		var first_id := first.get_instance_id()
		for j in range(i + 1, assigned.size()):
			var second := assigned[j]
			var second_id := second.get_instance_id()
			var a: Vector2 = places[first_id]
			var b: Vector2 = places[second_id]
			if ranged_post_priority(first) != ranged_post_priority(second) and _slot_ranks[a] != _slot_ranks[b]:
				continue
			var current := first.global_position.distance_squared_to(a) + second.global_position.distance_squared_to(b)
			var swapped := first.global_position.distance_squared_to(b) + second.global_position.distance_squared_to(a)
			if swapped < current and not controller(first).failed_point(b) and not controller(second).failed_point(a):
				places[first_id] = b
				places[second_id] = a

func post_spacing() -> float:
	return service.last_stand.defense_spacing if is_instance_valid(service.last_stand) else spacing

func front_rank(point: Vector2, side: int) -> float:
	var local := formation_local(point)
	if side == 1: return local.y
	return absf(local.x)

func flank_counts(include_in_transit: bool = false) -> Array[int]:
	var counts: Array[int] = [0, 0, 0]
	for id in places:
		var behavior = controllers.get(id)
		if behavior == null or not eligible(behavior.actor) or not arrived(behavior.actor) or central_role(behavior.actor): continue
		if not include_in_transit and behavior.transfer_sector >= 0:
			var position: Vector2 = behavior.actor.global_position
			if sector(position) != behavior.transfer_sector or position.distance_to(places[id]) > spacing:
				continue
		counts[sector(places[id])] += 1
	return counts

func update_flank_strength() -> void:
	var protected := is_instance_valid(service.last_stand)
	var counts := flank_counts(protected)
	for side in range(3): _flank_peak[side] = maxi(_flank_peak[side], counts[side])
	if _reinforcement_flank >= 0 and counts[_reinforcement_flank] >= ceili(_flank_peak[_reinforcement_flank] * flank_reinforcement_goal):
		_flank_losses[_reinforcement_flank] = false
		_reinforcement_flank = -1
	if _reinforcement_flank >= 0: return
	var weakest_ratio := INF
	for side in range(3):
		if _flank_peak[side] < 4: continue # Do not treat an unfinished small line as a routed flank.
		if protected and not _flank_losses[side]: continue
		var ratio := float(counts[side]) / _flank_peak[side]
		if ratio < flank_reinforcement_trigger and ratio < weakest_ratio:
			weakest_ratio = ratio
			_reinforcement_flank = side

func reinforcement_target(actor: Node2D) -> int:
	if not arrived(actor) or central_role(actor) or not places.has(actor.get_instance_id()): return -1
	var behavior = controller(actor)
	if actor.is_in_collision() or behavior == null or behavior.transfer_sector >= 0 or behavior.mode in ["combat", "assist", "hold_contact"]: return -1
	var protected := is_instance_valid(service.last_stand)
	if protected:
		if service.elapsed < _next_transfer: return -1
	else:
		update_flank_strength()
	var own := sector(places[actor.get_instance_id()])
	var target := _reinforcement_flank
	if target < 0 or target == own: return -1
	if flank_counts(true)[target] >= ceili(_flank_peak[target] * flank_reinforcement_goal): return -1
	var counts := flank_counts(protected)
	if counts[own] <= maxi(1, ceili(_flank_peak[own] * flank_donor_floor)): return -1
	var intact := float(counts[own]) / maxi(_flank_peak[own], 1) >= 0.8
	var idle := true
	for id in places:
		var peer = controllers.get(id)
		if peer == null or not eligible(peer.actor) or central_role(peer.actor) or sector(places[id]) != own: continue
		if peer.actor.is_in_collision() or peer.mode in ["combat", "assist", "hold_contact"]:
			idle = false
			break
	return target if intact or idle else -1

func ranged_post_priority(actor: Node2D) -> int:
	if actor.has_mission_crossbow(): return 2
	return 1 if actor.has_civilian_ranged_weapon() else 0


func position_for(actor: Node2D, anchor: Vector2 = Vector2.INF, limit: float = INF, rebalance: bool = false, allow_transfer: bool = false, reinforce: int = -1) -> Vector2:
	var id := actor.get_instance_id()
	var previous: Vector2 = places.get(id, Vector2.INF)
	if not rebalance and previous.is_finite() and (not anchor.is_finite() or previous.distance_to(anchor) <= limit): return previous
	var central := central_role(actor)
	var protected := is_instance_valid(service.last_stand)
	if protected and not central and reinforce < 0: return previous
	var own := sector(previous) if previous.is_finite() else -1
	var counts := [0, 0, 0]
	for other in places:
		if other != id and not central_slot(places[other]): counts[sector(places[other])] += 1
	var best := previous if rebalance else Vector2.INF
	var best_score := INF
	var behavior = controller(actor)
	if protected and not rebalance and behavior != null and service.elapsed < behavior.next_position_retry: return Vector2.INF
	var step := post_spacing()
	var nearby_residents = [] if protected else service.nearby(actor, assistance_distance + spacing)
	for point in slots:
		if central != central_slot(point): continue
		if anchor.is_finite() and point.distance_to(anchor) > limit: continue
		if behavior != null and behavior.failed_point(point): continue
		var side := sector(point)
		if rebalance and own >= 0:
			if side != own:
				if not allow_transfer or service.elapsed < _next_transfer: continue
				if reinforce >= 0:
					if side != reinforce: continue
				elif absi(side - own) != 1 or counts[own] <= counts[side]: continue
			elif reinforce >= 0: continue
			elif ranged_post_priority(actor) > 0 or front_rank(point, side) <= front_rank(previous, own) + 1.0: continue
		var free := true
		for other in places:
			if other != id and places[other].distance_to(point) < step * 0.9:
				free = false
				break
		if not free: continue
		for other in nearby_residents:
			if eligible(other) and other.global_position.distance_to(point) < step * 0.65 and other.global_position.distance_to(point) < actor.global_position.distance_to(point):
				free = false
				break
		if not free: continue
		var value := actor.global_position.distance_to(point)
		if central:
			var preferred := center
			if actor.priest_guard != null:
				var offset := -spacing if actor.priest_guard.slot == 0 else spacing
				preferred = formation_world(Vector2(offset, 0))
			value += point.distance_to(preferred) * 4.0
		elif protected:
			var rank: int = _slot_ranks[point]
			var preference: int = 2 - rank if ranged_post_priority(actor) > 0 else rank
			value += preference * service.last_stand.defense_bounds.size.length() * 2.0
		else:
			var depth := front_rank(point, side)
			value += counts[side] * spacing * 4.0 + (depth if ranged_post_priority(actor) > 0 else -depth)
			if reinforce >= 0 and side == reinforce: value -= spacing * 100.0
		if value < best_score:
			if not service.reachable(actor, point): continue
			if rebalance and reinforce < 0 and behavior != null and not behavior.enemies.is_empty() and not behavior.safe_path(point): continue
			best = point
			best_score = value
	if best.is_finite():
		places[id] = best
		if rebalance and own >= 0 and sector(best) != own:
			_next_transfer = service.elapsed + 1.0
			if behavior != null: behavior.transfer_sector = sector(best)
	elif protected and behavior != null:
		behavior.next_position_retry = service.elapsed + decision_interval
	return best

func release_place(actor: Node) -> void:
	places.erase(actor.get_instance_id())

func update_actor(actor: Node2D, delta: float) -> bool:
	if not active() or not eligible(actor): return false
	check_arrival(actor)
	var behavior = controller(actor)
	if behavior == null:
		return false
	var updated: bool = behavior.update(delta)
	if is_instance_valid(service.last_stand) and behavior.mode != "barricade":
		service.last_stand.stop_work(actor)
	return updated
