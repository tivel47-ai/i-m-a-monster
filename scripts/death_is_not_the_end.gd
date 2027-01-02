extends RefCounted

## The mission advances only successful rolls. The original actor remains the corpse.
var _event := 0
var _started_frame := -1
var elapsed := 0.0
var rising := false
var _position: Vector2
var _room: WeakRef
var _order := {}
var _target_id := 0
var _last_known := Vector2.INF
var _was_alive := false


func on_living(_runtime) -> void:
	_was_alive = true
	_target_id = 0
	_last_known = Vector2.INF


func observe_order(actor: Node2D, target: Node2D) -> void:
	if not is_instance_valid(target) or not actor._valid_priority_target(target):
		return
	if target.get_instance_id() != _target_id:
		_target_id = target.get_instance_id()
		_last_known = Vector2.INF
	if actor.can_see_order_target(target):
		_last_known = target.global_position


func on_death(runtime) -> void:
	var actor: Node2D = runtime.actor
	if not _was_alive or actor.is_alive():
		return
	_was_alive = false
	var mission := actor.get_parent()
	var catalog = runtime.CATALOG
	if not mission.has_method("schedule_resurrection") or not mission.is_gameplay_active():
		return
	if catalog.form_key(actor.zombie_form, actor.is_brute) != catalog.BASIC or not actor.is_in_group("player_units"):
		return
	_event += 1
	var data: Dictionary = runtime.definition(catalog.DEATH_IS_NOT_THE_END).parameters
	if not runtime.roll(catalog.DEATH_IS_NOT_THE_END, _event, data.probability):
		_clear()
		return
	_position = actor.global_position
	_room = weakref(actor.interior_building) if is_instance_valid(actor.interior_building) else null
	_order = actor.capture_resurrection_order()
	if _order.get("kind") == &"attack":
		var target = _order.target.get_ref()
		if is_instance_valid(target) and target.get_instance_id() == _target_id:
			_order.last_known = _last_known
	_started_frame = Engine.get_physics_frames() if Engine.is_in_physics_frame() else -1
	mission.schedule_resurrection(actor, self)


func advance(actor: Node2D, delta: float) -> void:
	if not actor.is_dead or actor.get_parent().pending_resurrections.get(actor) != self:
		return
	if Engine.is_in_physics_frame() and Engine.get_physics_frames() == _started_frame:
		return
	var data: Dictionary = actor.unit_abilities.definition(actor.unit_abilities.CATALOG.DEATH_IS_NOT_THE_END).parameters
	elapsed += delta
	if elapsed + 0.0000001 < data.delay_seconds:
		return
	rising = true
	var progress: float = (elapsed - data.delay_seconds) / actor.ORDINARY_VISUAL.DEATH_TIME
	actor.show_resurrection(clampf(progress, 0.0, 1.0))
	if progress + 0.0000001 < 1.0:
		return
	var room: Node = _room.get_ref() if _room != null else null
	var order := _order
	actor.get_parent().cancel_resurrection(actor)
	_clear()
	actor.restore_life(_position, room, order, data.health_fraction)


func on_shutdown(runtime) -> void:
	var mission: Node = runtime.actor.get_parent()
	if is_instance_valid(mission) and mission.has_method("cancel_resurrection"):
		mission.cancel_resurrection(runtime.actor)
	_clear()


func _clear() -> void:
	_order = {}
	_room = null
	_started_frame = -1
	_target_id = 0
	_last_known = Vector2.INF
	elapsed = 0.0
	rising = false
