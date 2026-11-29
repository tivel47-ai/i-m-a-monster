extends Node
## Presentation hooks for Mission 1. The audio manager owns all actual players.

const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const REGISTRY = AUDIO.REGISTRY
const CIVILIAN = preload("res://scripts/villager.gd")
const PROJECTILE = preload("res://scripts/defender_projectile.gd")
const TORCH_KEY := &"civilian_torch"
const TORCH_KEEP_MARGIN := 28.0

var _audio: AUDIO
var _visible_torches: Dictionary[int, WeakRef] = {}
var _torch_source := 0


func initialize(audio: AUDIO, residents: Array) -> void:
	_audio = audio
	for resident in residents:
		if resident is CIVILIAN:
			_observe(resident)
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is CIVILIAN and _audio.owns(node):
		_observe(node)


func _observe(actor: CIVILIAN) -> void:
	var role: String = actor.get_meta("village_role", "")
	if role not in ["peasant", "artisan"]:
		return
	actor.civilian_weapon_pose_started.connect(_on_pose_started.bind(actor))
	actor.civilian_weapon_pose_ended.connect(_on_pose_ended.bind(actor.get_instance_id()))
	actor.civilian_projectile_released.connect(_on_release.bind(actor))
	actor.civilian_torch_visibility_changed.connect(_on_torch_visibility.bind(actor))
	actor.tree_exiting.connect(_remove_torch.bind(actor.get_instance_id()), CONNECT_ONE_SHOT)
	if actor._civilian_visual != null and actor._civilian_visual._torch_visible:
		_on_torch_visibility(true, actor)


func _on_pose_started(weapon: StringName, phase: StringName, actor: CIVILIAN) -> void:
	var profile: Dictionary = REGISTRY.CIVILIAN_WEAPONS.get(weapon, {})
	var action := &"swing" if phase in [&"melee_prepare", &"melee_swing"] else phase
	if action not in [&"swing", &"wind_sling", &"draw_bow"]:
		return
	var event: StringName = profile.get(String(action), &"")
	if not event.is_empty() and not get_tree().paused:
		_audio.play_attached(event, actor, actor.interior_building)


func _on_pose_ended(weapon: StringName, phase: StringName, source: int) -> void:
	if phase not in [&"wind_sling", &"draw_bow"]:
		return
	var profile: Dictionary = REGISTRY.CIVILIAN_WEAPONS.get(weapon, {})
	var event: StringName = profile.get(String(phase), &"")
	if not event.is_empty():
		_audio.stop_source_event(event, source)


func _on_release(shot: PROJECTILE, actor: CIVILIAN) -> void:
	var profile: Dictionary = REGISTRY.CIVILIAN_WEAPONS.get(shot.weapon, {})
	if profile.is_empty():
		return
	# Subscribe before attempting playback. A distant shot can still hit near the listener.
	var id := shot.get_instance_id()
	var room: WeakRef = weakref(shot.interior_building) if is_instance_valid(shot.interior_building) else null
	shot.impacted.connect(_on_monster_impact.bind(profile.impact, id, room), CONNECT_ONE_SHOT)
	shot.obstacle_impacted.connect(_on_obstacle_impact.bind(profile.obstacle, id, room), CONNECT_ONE_SHOT)
	if not get_tree().paused:
		_audio.play_at(profile.release, shot.global_position + shot.display_origin_offset,
			actor.get_instance_id(), actor.interior_building)


func _on_monster_impact(_weapon: StringName, point: Vector2, monster: Node2D,
		event: StringName, source: int, room: WeakRef) -> void:
	if is_instance_valid(monster) and not get_tree().paused:
		_audio.play_at(event, point, source, room.get_ref() if room != null else null)


func _on_obstacle_impact(point: Vector2, event: StringName, source: int, room: WeakRef) -> void:
	if not get_tree().paused:
		_audio.play_at(event, point, source, room.get_ref() if room != null else null)


func _on_torch_visibility(active: bool, actor: CIVILIAN) -> void:
	var id := actor.get_instance_id()
	if active:
		_visible_torches[id] = weakref(actor)
	else:
		_remove_torch(id)


func _remove_torch(id: int) -> void:
	_visible_torches.erase(id)
	if _torch_source == id:
		_stop_torch()


func _stop_torch() -> void:
	_audio.stop_loop(TORCH_KEY, 0.0)
	_torch_source = 0


func _torch_point(actor: CIVILIAN, listener: Vector2) -> Vector2:
	if not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_alive():
		return Vector2.INF
	var room := actor.interior_building
	if is_instance_valid(room) and not room.audio_is_exposed(listener):
		return Vector2.INF
	return actor.civilian_torch_world_point()


func sample_torches(listener: Vector2) -> void:
	if _visible_torches.is_empty() or not _audio.has_recordings(REGISTRY.TORCH_LOOP):
		return
	var range_limit := float(REGISTRY.EVENTS[REGISTRY.TORCH_LOOP].distance)
	var best_rank := range_limit
	var best := 0
	var point := Vector2.INF
	for id in _visible_torches:
		var candidate := _torch_point(_visible_torches[id].get_ref(), listener)
		var distance := listener.distance_to(candidate) if candidate.is_finite() else INF
		var rank := distance - TORCH_KEEP_MARGIN if id == _torch_source else distance
		if distance < range_limit and rank < best_rank:
			best = id
			best_rank = rank
			point = candidate
	if best == 0:
		_stop_torch()
	elif _torch_source != 0 or _audio.start_loop(REGISTRY.TORCH_LOOP, TORCH_KEY, point):
		# The same quiet loop keeps its playback position when the nearest carrier changes.
		_torch_source = best
		_audio.set_loop_target(TORCH_KEY, 1.0, point)


func follow_torch(listener: Vector2) -> void:
	if _torch_source == 0:
		return
	var point := _torch_point(_visible_torches[_torch_source].get_ref(), listener)
	if point.is_finite():
		_audio.set_loop_target(TORCH_KEY, 1.0, point)
	else:
		_stop_torch()
