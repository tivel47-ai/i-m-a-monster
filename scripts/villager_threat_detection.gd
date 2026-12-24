extends Node2D

const COMBAT_TARGET = preload("res://scripts/local_combat_target.gd")

signal threat_recognized(zombie: Node2D)

enum Awareness { UNAWARE, RECOGNIZING, AWARE }

@export var detection_enabled: bool = true
@export var detection_radius: float = 150.0:
	get:
		if is_instance_valid(villager) and villager.unit_vision != null:
			return villager.unit_vision.radius
		return detection_radius * radius_multiplier
@export var recognition_delay_min: float = 0.5
@export var recognition_delay_max: float = 1.0
@export var debug_enabled: bool = true:
	set(value):
		debug_enabled = value
		queue_redraw()

var awareness: Awareness = Awareness.UNAWARE
var radius_multiplier := 1.0
var pending_target: Node2D
var recognized_target: Node2D
var recognition_elapsed: float = 0.0
var recognition_required: float = 0.0
var recognition_random := RandomNumberGenerator.new()
var fortified_elapsed := 0.0
var _known_exposures: Dictionary[int, bool] = {}
const FORTIFIED_SAMPLE_STEPS := 6

@onready var villager = get_parent()


func _ready() -> void:
	recognition_random.randomize()


func _physics_process(delta: float) -> void:
	if not detection_enabled or not villager.is_available_for_infection() or is_instance_valid(villager.interior_building):
		fortified_elapsed = 0.0
		reset_awareness()
		if not villager.is_alive():
			_known_exposures.clear()
			set_physics_process(false)
		return
	var fortified: Node
	if is_instance_valid(villager.defense) and is_instance_valid(villager.defense.last_stand) and villager.defense.organized.active():
		fortified = villager.defense.organized
		fortified_elapsed += delta
		if (Engine.get_physics_frames() + get_instance_id()) % FORTIFIED_SAMPLE_STEPS != 0: return
		delta = fortified_elapsed
		fortified_elapsed = 0.0
	else:
		fortified_elapsed = 0.0
	if awareness == Awareness.AWARE:
		if _is_visible_target(recognized_target):
			if is_instance_valid(pending_target):
				_update_intercept(delta)
			_record_alarm_sighting()
			return
		reset_awareness()
	if awareness == Awareness.RECOGNIZING and not _is_visible_target(pending_target):
		reset_awareness()
	if awareness == Awareness.UNAWARE:
		pending_target = _nearest_visible_threat(fortified)
		if pending_target == null:
			return
		recognition_required = _recognition_delay()
		awareness = Awareness.RECOGNIZING
		queue_redraw()
		# Start timing at this observation, without crediting the preceding frame.
		if recognition_required > 0.0 and not knows_exposure(pending_target):
			return
		if knows_exposure(pending_target): recognition_required = 0.0
	else:
		recognition_elapsed += maxf(delta, 0.0)
	if recognition_elapsed + 0.000001 >= recognition_required:
		recognized_target = pending_target
		pending_target = null
		awareness = Awareness.AWARE
		queue_redraw()
		threat_recognized.emit(recognized_target)
		_record_alarm_sighting()


func _recognition_delay() -> float:
	var minimum := maxf(recognition_delay_min, 0.0)
	return recognition_random.randf_range(minimum, maxf(recognition_delay_max, minimum))


func consider_intercept(enemy: Node2D) -> void:
	# Пока житель распознаёт нового нападающего, он продолжает текущий бой.
	if awareness != Awareness.AWARE or pending_target == enemy:
		return
	# Неспешный выбор свободной цели не задерживает распознавание нападения.
	if is_instance_valid(pending_target) and (COMBAT_TARGET.priority(villager, pending_target) != COMBAT_TARGET.Priority.ORDINARY
			or COMBAT_TARGET.priority(villager, enemy) == COMBAT_TARGET.Priority.ORDINARY):
		return
	pending_target = enemy
	recognition_required = _recognition_delay()
	recognition_elapsed = 0.0


func _update_intercept(delta: float) -> void:
	if not COMBAT_TARGET.enabled(villager) or not _is_visible_target(pending_target):
		pending_target = null
		return
	recognition_elapsed += delta
	if recognition_elapsed < recognition_required:
		return
	var candidate := pending_target
	pending_target = null
	if (COMBAT_TARGET.priority(villager, candidate) > COMBAT_TARGET.priority(villager, recognized_target)
			or villager.escort.confirm_free_opponent(recognized_target, candidate)):
		recognized_target = candidate
		# Это продолжение боя. Повторный запуск испуга или доклада не нужен.
		villager.threat_recognized.emit(candidate)


func _record_alarm_sighting() -> void:
	if villager.defense != null:
		var alert = villager.defense.alert
		if alert.level == alert.Level.ALARM:
			alert.observe_monster(villager, recognized_target)


func _is_valid_zombie(target: Variant) -> bool:
	return (
		is_instance_valid(target)
		and not target.is_queued_for_deletion()
		and target is PhysicsBody2D
		and (target.collision_layer & 2) != 0
		and target.is_in_group("player_units")
		and target.interior_building == villager.interior_building
		and target.has_method("is_alive")
		and target.is_alive()
	)


func _is_visible_target(target: Variant) -> bool:
	return _is_valid_threat(target) and can_see(target)


func learn_exposure(target: Node2D) -> bool:
	if not is_instance_valid(target) or target == villager or not target.has_exposed_infection():
		return false
	var id := target.get_instance_id()
	if _known_exposures.has(id): return false
	_known_exposures[id] = true
	return true


func knows_exposure(target: Variant) -> bool:
	return is_instance_valid(target) and _known_exposures.has(target.get_instance_id()) and target.has_exposed_infection()


func known_exposed_threats() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for id in _known_exposures.keys():
		var target := instance_from_id(id) as Node2D
		if knows_exposure(target): result.append(target)
		else: _known_exposures.erase(id)
	return result


func _is_valid_threat(target: Variant) -> bool:
	return _is_valid_zombie(target) or (knows_exposure(target) and villager.priest_routine == null \
		and target.interior_building == villager.interior_building)


func can_see(target: Node2D) -> bool:
	if not is_instance_valid(target):
		return false
	if villager.unit_vision != null:
		if villager.interior_building != target.get("interior_building") or not villager.unit_vision.contains(target.global_position):
			return false
	elif detection_radius <= 0.0 or global_position.distance_squared_to(target.global_position) > detection_radius * detection_radius:
		return false
	return _line_clear(target)


func _line_clear(target: Node2D) -> bool:
	# Same vision blockers as zombie LOS: solid bodies on layer 1.
	var ray := PhysicsRayQueryParameters2D.create(global_position, target.global_position)
	ray.collision_mask = 1
	ray.exclude = [villager.get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func has_melee_contact(target: Variant) -> bool:
	return (_is_valid_threat(target)
		and global_position.distance_to(target.global_position) <= (target.INFECTION_DISTANCE if _is_valid_zombie(target) else villager.melee_reach()) + villager.arrival_tolerance
		and (can_see(target) if villager.unit_vision == null else _line_clear(target)))


func _nearest_visible_threat(formation: Node = null) -> Node2D:
	var nearest: Node2D
	var nearest_distance := INF
	var candidates: Array[Node2D] = formation.exterior_monsters() + known_exposed_threats() if is_instance_valid(formation) else nearby_threats()
	if candidates.size() > 1 and villager.guard_ai == null and COMBAT_TARGET.enabled(villager):
		return COMBAT_TARGET.choose(villager, candidates.filter(_is_visible_target))
	for candidate in candidates:
		if candidate is Node2D and _is_visible_target(candidate):
			var distance := global_position.distance_squared_to(candidate.global_position)
			if distance < nearest_distance:
				nearest = candidate
				nearest_distance = distance
	return nearest


func nearby_threats() -> Array[Node2D]:
	var result: Array[Node2D] = []
	if detection_radius <= 0: return result
	var shape := CircleShape2D.new()
	shape.radius = detection_radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = global_transform
	query.collision_mask = 2
	for hit in get_world_2d().direct_space_state.intersect_shape(query, 64):
		if hit.collider is Node2D and _is_valid_zombie(hit.collider): result.append(hit.collider)
	if villager.priest_routine == null:
		for carrier in known_exposed_threats():
			if _is_valid_threat(carrier) and global_position.distance_squared_to(carrier.global_position) <= detection_radius * detection_radius:
				result.append(carrier)
	return result


func get_recognized_target() -> Node2D:
	if not _is_valid_threat(recognized_target):
		return null
	if knows_exposure(recognized_target) and not can_see(recognized_target): return null
	if villager.unit_vision != null and not villager.unit_vision.contains(recognized_target.global_position):
		return null
	return recognized_target


func reset_awareness() -> void:
	if awareness == Awareness.UNAWARE and pending_target == null and recognized_target == null:
		return
	awareness = Awareness.UNAWARE
	pending_target = null
	recognized_target = null
	recognition_elapsed = 0.0
	recognition_required = 0.0
	queue_redraw()


func _draw() -> void:
	if is_instance_valid(villager.interior_building): return
	if not debug_enabled or awareness == Awareness.UNAWARE:
		return
	var color := Color.YELLOW if awareness == Awareness.RECOGNIZING else Color.RED
	draw_circle(Vector2(0, -22 + villager.visual_ui_offset_y), 2.0, color)
