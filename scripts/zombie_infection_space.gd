extends "res://scripts/development_space.gd"

const HINTS := preload("res://scripts/zombie_perk_hints.gd")
const DARK := preload("res://scripts/dark_fantasy_theme.gd")
const P := preload("res://scripts/zombie_progression.gd")
const VISUAL := preload("res://scripts/infection_visual.gd")
const CELLS := {
	P.ACCELERATED_INCUBATION: { "offset": Vector2(-0.385, -0.07), "tint": Color("73954b"), "shape": 1.0 },
	P.PRIMARY_FOCUS: { "offset": Vector2(0.385, -0.07), "tint": Color("aa7d3b"), "shape": 0.0 },
}
const HOLD_RATES := [[0.3, 10.0], [2.0, 25.0], [4.0, 50.0], [6.0, 100.0]]

signal investment_requested(amount: int)
signal absorption_changed(active: bool, rate: float)
signal progression_changed(change: Dictionary)

class MutationArea:
	extends Control
	var hint: Dictionary


var core: TextureRect
var visual := VISUAL.new()
var title: Label
var counter: Label
var mutations: Dictionary[String, Label] = {}
var mutation_areas: Dictionary[String, MutationArea] = {}
var absorption_rate := 0.0
var _elapsed := -1.0
var _repeated := 0
var _available := false


func _build_content() -> void:
	_overlay.add_child(visual)
	var bounds := Vector2(VISUAL.SPAN / ASPECT, 1.7)
	content_bounds = Rect2((Vector2.ONE - bounds) * 0.5, bounds)
	core = TextureRect.new()
	core.texture = HINTS.CORE_ICON
	core.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	core.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	core.mouse_filter = Control.MOUSE_FILTER_PASS
	_overlay.add_child(core)
	visual.setup(core, HOLD_RATES.back()[1])
	absorption_changed.connect(visual.absorption_changed)
	progression_changed.connect(visual.progression_changed)
	visibility_changed.connect(_cancel_if_hidden)
	core.gui_input.connect(_core_input)
	core.mouse_exited.connect(cancel_hold)
	set_process_input(false)
	title = _label()
	title.text = HINTS.core().title
	counter = _label()
	counter.add_theme_font_size_override("font_size", DARK.BODY_SIZE)


func _label(parent: Control = _overlay) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", DARK.TEXT)
	label.add_theme_color_override("font_outline_color", DARK.INK)
	label.add_theme_constant_override("outline_size", 6)
	parent.add_child(label)
	return label


func _layout_content(height: float) -> void:
	visual.layout(_overlay.size)
	core.size = Vector2(0.468, 0.356) * height
	core.position = (_overlay.size - core.size) * 0.5
	title.add_theme_font_size_override("font_size", clampi(roundi(height * 0.05), 19, 30))
	title.size = Vector2(_overlay.size.x, 0.0)
	title.position = Vector2(0.0, core.position.y + core.size.y)
	counter.size = Vector2(_overlay.size.x, 0.0)
	counter.position = title.position + Vector2(0, title.size.y + 6)
	for id in mutations:
		_position_mutation(id)


func _position_mutation(id: String) -> void:
	var label := mutations[id]
	var area := mutation_areas[id]
	var offset: Vector2 = CELLS[id].offset
	var height := _overlay.size.y
	var half_width := height * 0.14
	var top: float = offset.y - VISUAL.CELL_SIZES.back() * 1.1
	area.position = _overlay.size * 0.5 + Vector2(offset.x * height - half_width, top * height)
	label.size = Vector2(half_width * 2.0, 0.0)
	label.position = Vector2(0.0, (0.12 - top) * height)
	_fit_mutation_area(id)


func _fit_mutation_area(id: String) -> void:
	var label := mutations[id]
	mutation_areas[id].size = Vector2(label.size.x, label.position.y + label.size.y)


func refresh(invested: int, maximum: int, virus: int) -> void:
	visual.set_investment(invested, maximum)
	_available = virus > 0 and invested < maximum
	if not _available:
		cancel_hold()
	core.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _available else Control.CURSOR_ARROW
	var message := "ЛКМ — 1 Вирус · Удерживайте для ускорения"
	if invested >= maximum:
		message = "Максимальное развитие"
	elif virus == 0:
		message = "Недостаточно Вируса"
	counter.text = "Вложено %d / %d Вируса\n%s" % [invested, maximum, message]
	for mutation in P.INFECTION_MUTATIONS:
		var id: String = mutation.id
		var rank := P.Infection.mutation_level(mutation, invested)
		var style: Dictionary = CELLS[id]
		visual.set_level(id, rank, mutation.thresholds.size(), style.offset, style.tint, style.shape)
		if rank == 0:
			if mutations.has(id):
				mutation_areas[id].hide()
				mutation_areas[id].hint = {}
				mutations[id].hide()
				mutations[id].text = ""
			continue
		if not mutations.has(id):
			var area := MutationArea.new()
			area.mouse_filter = Control.MOUSE_FILTER_PASS
			_overlay.add_child(area)
			mutation_areas[id] = area
			var label := _label(area)
			label.add_theme_font_size_override("font_size", DARK.COMPACT_SIZE)
			label.add_theme_color_override("font_color", DARK.HEADING)
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			mutations[id] = label
			_position_mutation(id)
			label.resized.connect(_fit_mutation_area.bind(id))
		var node := mutations[id]
		var text := "%s\nУровень %d / %d" % [mutation.title, rank, mutation.thresholds.size()]
		if node.text != text or not node.visible:
			var area := mutation_areas[id]
			area.hint = HINTS.mutation(mutation, rank, visual.cells[id].shader)
			area.show()
			node.text = text
			node.show()
			_position_mutation(id)


func _core_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	core.accept_event()
	if not event.pressed or event.canceled:
		cancel_hold()
	elif _elapsed < 0.0 and _available and navigation_enabled and is_visible_in_tree():
		_elapsed = 0.0
		set_process_input(true)
		absorption_changed.emit(true, 0.0)
		investment_requested.emit(1)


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
	_elapsed = -1.0
	_repeated = 0
	absorption_rate = 0.0
	set_process_input(false)
	absorption_changed.emit(false, 0.0)


func _process(delta: float) -> void:
	super._process(delta)
	visual.tick(delta)
	if _elapsed < 0.0:
		return
	if not navigation_enabled or not is_visible_in_tree():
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
		investment_requested.emit(amount)
