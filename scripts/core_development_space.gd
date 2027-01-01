extends "res://scripts/development_space.gd"

const HOLD_RATES := [[0.3, 10.0], [2.0, 25.0], [4.0, 50.0], [6.0, 100.0]]

signal absorption_changed(active: bool, rate: float)

var absorption_rate := 0.0
var _elapsed := -1.0
var _repeated := 0
var _held_core: Control


func _bind_core(core: Control) -> void:
	core.mouse_filter = Control.MOUSE_FILTER_PASS
	core.gui_input.connect(_core_input.bind(core))
	core.mouse_exited.connect(cancel_hold)
	if not visibility_changed.is_connected(_cancel_if_hidden):
		visibility_changed.connect(_cancel_if_hidden)
		set_process_input(false)


func _core_input(event: InputEvent, core: Control) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	core.accept_event()
	if not event.pressed or event.canceled:
		cancel_hold()
	elif navigation_enabled and is_visible_in_tree() and _can_invest(core):
		if _held_core == core:
			return
		cancel_hold()
		_held_core = core
		_elapsed = 0.0
		set_process_input(true)
		absorption_changed.emit(true, 0.0)
		_request_investment(1)


func _can_invest(_core: Control) -> bool:
	return false


func _request_investment(_amount: int) -> void:
	pass


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and (not event.pressed or event.canceled):
		cancel_hold()


func is_holding() -> bool:
	return _elapsed >= 0.0


func _cancel_if_hidden() -> void:
	if not is_visible_in_tree():
		cancel_hold()


func cancel_hold() -> void:
	if _elapsed < 0.0:
		return
	_held_core = null
	_elapsed = -1.0
	_repeated = 0
	absorption_rate = 0.0
	set_process_input(false)
	absorption_changed.emit(false, 0.0)


func _process(delta: float) -> void:
	super._process(delta)
	if _elapsed < 0.0:
		return
	if not navigation_enabled or not is_visible_in_tree() or not _can_invest(_held_core):
		cancel_hold()
		return
	_elapsed += delta
	# Integrate the whole hold so a frame crossing several rates counts each interval.
	var total := 0.0
	var rate := 0.0
	for index in HOLD_RATES.size():
		var start: float = HOLD_RATES[index][0]
		if _elapsed < start:
			break
		rate = HOLD_RATES[index][1]
		var end := _elapsed
		if index + 1 < HOLD_RATES.size():
			end = minf(end, HOLD_RATES[index + 1][0])
		total += (end - start) * rate
	if rate != absorption_rate:
		absorption_rate = rate
		absorption_changed.emit(true, rate)
	var due := floori(total + 0.00000001)
	if due > _repeated:
		var amount := due - _repeated
		_repeated = due
		_request_investment(amount)
