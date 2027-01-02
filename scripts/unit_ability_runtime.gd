extends RefCounted

## A unit owns this object only if its mission supplied executable abilities.
## Handlers receive the runtime as an argument and keep their own per-unit state.
const CATALOG = preload("res://scripts/zombie_unit_abilities.gd")

signal action_started(id: String, token: int)
signal phase_changed(token: int, phase: StringName)
signal outcome_resolved(token: int, outcome: StringName)
signal action_finished(token: int, reason: StringName)

var actor: Node2D
var active_id := ""
var phase: StringName
var elapsed := 0.0
var phase_elapsed := 0.0
var target: Node2D
var owns_motion := false
var owns_attacks := false
var _token := 0
var _definitions := {}
var _handlers := {}
var _passives: Array[RefCounted] = []
var _updates: Array[RefCounted] = []
var _combat_actions: Array[RefCounted] = []
var _last_event := {}
var _random := RandomNumberGenerator.new()
var _sample: Callable
var _death_notified := false
var _notifying_death := false
var _living_notified := false
var _closing := false
var _paused_finish: StringName
var _last_motion_frame := -1
var _target_ended: Callable
var _target_removed: Callable


func _init(unit: Node2D, available: Dictionary, sample := Callable()) -> void:
	actor = unit
	_sample = sample
	_random.randomize()
	for id in available:
		var entry: Dictionary = available[id]
		var handler: RefCounted = entry.handler.new()
		_definitions[id] = entry.definition
		_handlers[id] = handler
		if entry.definition.kind == CATALOG.Kind.PASSIVE:
			_passives.append(handler)
		if handler.has_method("update"):
			_updates.append(handler)
		if handler.has_method("try_combat_action"):
			_combat_actions.append(handler)


func definition(id: String) -> Dictionary:
	return _definitions.get(id, {})


func _running() -> bool:
	return (is_instance_valid(actor) and actor.is_inside_tree() and actor.can_process()
		and not actor.is_queued_for_deletion() and not actor.get_parent().is_queued_for_deletion())


func _living() -> bool:
	return _running() and actor.is_alive() and not _death_notified


func _valid_target(candidate: Node2D) -> bool:
	return (is_instance_valid(candidate) and candidate != actor and candidate.is_inside_tree()
		and candidate.get_tree() == actor.get_tree() and not candidate.is_queued_for_deletion()
		and candidate.has_method("is_alive") and candidate.is_alive()
		and "interior_building" in candidate
		and candidate.interior_building == actor.interior_building)


## Event numbers increase independently for each ability. A failed roll consumes the event.
func roll(id: String, event: int, probability: float) -> bool:
	if not _running() or not _handlers.has(id) or event <= _last_event.get(id, -1):
		return false
	if not actor.is_alive() and not _notifying_death:
		return false
	_last_event[id] = event
	if probability <= 0.0:
		return false
	if probability >= 1.0:
		return true
	var value: float = _sample.call() if _sample.is_valid() else _random.randi() / 4294967296.0
	return value >= 0.0 and value < probability


func living() -> void:
	if _living_notified or not _running() or not actor.is_alive():
		return
	_death_notified = false
	_living_notified = true
	_last_motion_frame = -1
	elapsed = 0.0
	phase_elapsed = 0.0
	for passive in _passives:
		if not _living():
			return
		if passive.has_method("on_living"):
			passive.on_living(self)


func death() -> void:
	if _death_notified:
		return
	_death_notified = true
	_living_notified = false
	finish(_token, &"death")
	if not _running():
		return
	_notifying_death = true
	for action in _combat_actions:
		if action.has_method("on_death"):
			action.on_death(self)
	for passive in _passives:
		if passive.has_method("on_death"):
			passive.on_death(self)
	_notifying_death = false


func observe_player_target(opponent: Node2D) -> void:
	if _handlers.has(CATALOG.DEATH_IS_NOT_THE_END):
		_handlers[CATALOG.DEATH_IS_NOT_THE_END].observe_order(actor, opponent)


func outgoing_damage(amount: float) -> float:
	for passive in _passives:
		if passive.has_method("outgoing_damage"):
			amount = passive.outgoing_damage(self, amount)
	return amount


func incoming_reduction(reduction: float, ranged: bool) -> float:
	for passive in _passives:
		if passive.has_method("incoming_reduction"):
			reduction = passive.incoming_reduction(self, reduction, ranged)
	return reduction


func update(delta: float) -> void:
	if delta <= 0.0 or not _living():
		return
	if not _living_notified:
		living()
	if _paused_finish != &"":
		finish(_token, _paused_finish)
	elif not active_id.is_empty() and target != null and not _valid_target(target):
		finish(_token, &"invalid_target")
	var previous := _token
	for handler in _updates:
		if not _living():
			return
		handler.update(self, delta)
	if not _living() or active_id.is_empty() or previous != _token:
		return
	if target != null and not _valid_target(target):
		finish(_token, &"invalid_target")
		return
	elapsed += delta
	phase_elapsed += delta
	var handler: RefCounted = _handlers[active_id]
	if handler.has_method("advance"):
		handler.advance(self, _token, delta)


func try_combat_action(opponent: Node2D) -> bool:
	if not _living() or _closing or not active_id.is_empty() or not actor.can_start_unit_action():
		return false
	if not _valid_target(opponent):
		return false
	for handler in _combat_actions:
		if handler.try_combat_action(self, opponent):
			return true
	return false


func start(id: String, opponent: Node2D, initial_phase: StringName,
		reserve_motion := true, reserve_attacks := true) -> int:
	if (not _living() or _closing or not active_id.is_empty()
			or definition(id).get("kind") != CATALOG.Kind.AUTONOMOUS_ACTIVE
			or not actor.can_start_unit_action() or (opponent != null and not _valid_target(opponent))):
		return 0
	_token += 1
	var token := _token
	active_id = id
	target = opponent
	phase = initial_phase
	elapsed = 0.0
	phase_elapsed = 0.0
	owns_motion = reserve_motion
	owns_attacks = reserve_attacks
	if target != null:
		_target_ended = _on_target_ended.bind(token)
		_target_removed = finish.bind(token, &"invalid_target")
		target.tree_exiting.connect(_target_removed)
		for event in [&"died", &"converted"]:
			if target.has_signal(event):
				target.connect(event, _target_ended)
	actor.begin_unit_action()
	action_started.emit(id, token)
	return token


func _on_target_ended(_participant: Node, token: int) -> void:
	finish(token, &"invalid_target")


func _current(token: int) -> bool:
	return token == _token and not active_id.is_empty()


func change_phase(token: int, next: StringName) -> void:
	if not _current(token) or not _living() or _paused_finish != &"" or next == phase:
		return
	phase = next
	phase_elapsed = 0.0
	phase_changed.emit(token, next)


func resolve(token: int, outcome: StringName) -> void:
	if _current(token) and _living() and _paused_finish == &"":
		outcome_resolved.emit(token, outcome)


func blocks_motion() -> bool:
	return owns_motion or _last_motion_frame == Engine.get_physics_frames()


func interrupt(reason: StringName) -> void:
	finish(_token, reason)


func verify_contact() -> void:
	if not active_id.is_empty() and _handlers[active_id].has_method("verify_contact"):
		_handlers[active_id].verify_contact(self)


## All terminal paths consume the token before notifying listeners or resuming orders.
func finish(token: int, reason: StringName = &"completed") -> void:
	if not _current(token):
		return
	# A target can leave the scene during pause. Detach it immediately, but
	# resume gameplay and notify observers only on the next simulation step.
	if reason != &"death" and reason != &"teardown" and is_instance_valid(actor) and actor.is_inside_tree() and not actor.can_process():
		if _paused_finish == &"":
			_paused_finish = reason
		if reason == &"invalid_target":
			_detach_target()
		return
	_closing = true
	_paused_finish = &""
	var handler: RefCounted = _handlers[active_id]
	active_id = ""
	_detach_target()
	if owns_motion:
		_last_motion_frame = Engine.get_physics_frames()
	owns_motion = false
	owns_attacks = false
	phase = &""
	if handler.has_method("on_finish"):
		handler.on_finish(self, reason)
	if _living() and reason != &"teardown":
		actor.end_unit_action()
	_closing = false
	action_finished.emit(token, reason)


func _detach_target() -> void:
	if is_instance_valid(target):
		if target.tree_exiting.is_connected(_target_removed):
			target.tree_exiting.disconnect(_target_removed)
		for event in [&"died", &"converted"]:
			if target.has_signal(event) and target.is_connected(event, _target_ended):
				target.disconnect(event, _target_ended)
	target = null
	_target_ended = Callable()
	_target_removed = Callable()


func shutdown() -> void:
	if actor == null:
		return
	finish(_token, &"teardown")
	for passive in _passives:
		if passive.has_method("on_shutdown"):
			passive.on_shutdown(self)
	actor = null
