extends PanelContainer

signal category_changed(id: String)

const DARK := preload("res://scripts/dark_fantasy_theme.gd")
const SPACE := preload("res://scripts/development_space.gd")

var active_id := ""
var spaces: Dictionary[String, SPACE] = {}
var buttons: Dictionary[String, Button] = {}
var _row := HBoxContainer.new()
var input_enabled := true:
	set(value):
		input_enabled = value
		for button in buttons.values():
			button.disabled = not value
		if not active_id.is_empty():
			active_space().navigation_enabled = value


func _ready() -> void:
	get_parent_control().resized.connect(_fit_width)
	_row.minimum_size_changed.connect(_fit_width)
	_fit_width()


func setup(host: Control, definitions: Array, content: Dictionary) -> void:
	add_theme_stylebox_override("panel", DARK.surface(Color("130f1380"), Color("80757792"), 3))
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	add_child(scroll)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_row)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	custom_minimum_size.y = 42
	for definition in definitions:
		var id: String = definition.id
		if id.is_empty() or spaces.has(id) or not content.has(id):
			continue
		var space: SPACE = content[id]
		space.hide()
		space.navigation_enabled = false
		host.add_child(space)
		space.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		spaces[id] = space
		var button := Button.new()
		button.text = definition.title
		button.toggle_mode = true
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.add_theme_stylebox_override("normal", DARK.surface(Color("141114"), DARK.EDGE, 8))
		button.add_theme_stylebox_override("hover", DARK.surface(Color("27191e"), Color("89616a"), 8))
		button.add_theme_font_size_override("font_size", DARK.COMPACT_SIZE)
		button.add_theme_stylebox_override("pressed", DARK.surface(Color("391820"), DARK.ACCENT, 8))
		button.add_theme_color_override("font_pressed_color", DARK.HEADING)
		button.pressed.connect(select.bind(id))
		_row.add_child(button)
		buttons[id] = button
	if not spaces.is_empty():
		select(spaces.keys()[0])


func _fit_width() -> void:
	var padding := get_theme_stylebox("panel").get_minimum_size().x
	custom_minimum_size.x = minf(get_parent_control().size.x, _row.get_combined_minimum_size().x + padding)


func active_space() -> SPACE:
	return spaces.get(active_id)


func select(id: String) -> void:
	if not input_enabled or not spaces.has(id):
		return
	buttons[id].set_pressed_no_signal(true)
	if id == active_id:
		return
	if not active_id.is_empty():
		spaces[active_id].navigation_enabled = false
		spaces[active_id].hide()
		buttons[active_id].set_pressed_no_signal(false)
	active_id = id
	spaces[id].navigation_enabled = true
	spaces[id].show()
	if spaces[id].is_inside_tree():
		spaces[id].get_viewport().update_mouse_cursor_state.call_deferred()
	category_changed.emit(id)
