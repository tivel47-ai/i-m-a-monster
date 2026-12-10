extends PanelContainer

signal back_requested
signal interaction

const DATA = preload("res://scripts/unit_archive_catalog.gd")
const THEME = preload("res://scripts/dark_fantasy_theme.gd")
const ZOMBIE_STAGE = preload("res://scripts/unit_archive_zombie_stage.gd")
const RANKS := ["I", "II", "III", "IV", "V"]

var back_button: Button
var _list: VBoxContainer
var _stage: Panel
var _appearance: Control
var _appearance_title: PanelContainer
var _description: VBoxContainer
var _detail_scroll: ScrollContainer
var _unit_buttons: Dictionary[String, Button] = {}
var _collapsed: Dictionary[String, bool] = {}
var _profile: Dictionary
var _build: Dictionary
var _selected_type := ""
var _selected_skin: Dictionary
var _appearance_rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_theme_stylebox_override("panel", THEME.background(Color("100c10"), 10))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	add_child(layout)
	var heading := _text(layout, "Архив", THEME.TITLE_SIZE, THEME.HEADING)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.custom_minimum_size.y = 44
	_rule(layout, Color("6a333e"))

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 0)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(columns)
	var list_panel := _column(columns, 210, 21, 12)
	_list = _scroll_content(_scroll(list_panel), 4)

	_stage = Panel.new()
	_stage.add_theme_stylebox_override("panel", THEME.surface(Color("140f13"), THEME.EDGE, 0, 0))
	_stage.clip_contents = true
	_stage.custom_minimum_size.x = 140
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_stretch_ratio = 49.0
	columns.add_child(_stage)
	_stage.resized.connect(_fit_appearance)
	_appearance_title = PanelContainer.new()
	_appearance_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_appearance_title.add_theme_stylebox_override("panel", THEME.surface(Color("24191e"), Color("645156"), 6))
	_stage.add_child(_appearance_title)
	var appearance_label := _text(_appearance_title, "Внешний вид", THEME.BODY_SIZE, THEME.HEADING)
	appearance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_appearance_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_appearance_title.offset_left = -78
	_appearance_title.offset_right = 78
	_appearance_title.offset_top = 12
	_appearance_title.offset_bottom = 42

	var detail_panel := _column(columns, 250, 28, 19)
	detail_panel.get_theme_stylebox("panel").content_margin_right = 9
	_detail_scroll = _scroll(detail_panel)
	var detail_inset := MarginContainer.new()
	detail_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_inset.add_theme_constant_override("margin_right", 10)
	_detail_scroll.add_child(detail_inset)
	_description = _scroll_content(detail_inset, 6)

	var footer := PanelContainer.new()
	footer.add_theme_stylebox_override("panel", THEME.surface(Color("151014"), THEME.EDGE, 6, 0))
	layout.add_child(footer)
	back_button = _button(footer, "Назад", func(): back_requested.emit())
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back_button.custom_minimum_size = Vector2(144, 36)
	for state: String in ["normal", "hover", "pressed"]:
		var style := back_button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		style.content_margin_left = 53
		back_button.add_theme_stylebox_override(state, style)
	var shortcut := PanelContainer.new()
	shortcut.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shortcut.add_theme_stylebox_override("panel", THEME.surface(Color("100d10"), Color("69525a"), 3))
	back_button.add_child(shortcut)
	shortcut.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	shortcut.offset_left = 10
	shortcut.offset_right = 40
	shortcut.offset_top = -10
	shortcut.offset_bottom = 10
	var key := _text(shortcut, "Esc", THEME.KEY_SIZE, THEME.MUTED)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func show_profile(profile: Dictionary, build: Dictionary) -> void:
	_profile = profile
	_build = build
	_rebuild_list()
	for race: String in DATA.MISSIONS.RACES:
		if DATA.MISSIONS.RACES[race].unit_types.has(_selected_type) and DATA.unlocked(race, _selected_type, _profile):
			_select_unit(race, _selected_type)
			return
	_select_unit("zombie", "zombie")


func _rebuild_list() -> void:
	_clear(_list)
	_unit_buttons.clear()
	for race: String in DATA.MISSIONS.RACES:
		var definition: Dictionary = DATA.MISSIONS.RACES[race]
		var first: bool = race == DATA.MISSIONS.RACES.keys()[0]
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 4)
		_list.add_child(group)
		if not first:
			var space := Control.new()
			space.custom_minimum_size.y = 10
			group.add_child(space)
		var collapsed: bool = _collapsed.get(race, false)
		var header := _button(group, _group_title(definition.name, collapsed), Callable())
		header.add_theme_font_size_override("font_size", THEME.SECTION_SIZE)
		header.add_theme_color_override("font_color", THEME.HEADING)
		header.add_theme_stylebox_override("normal", THEME.surface(Color("20171c"), Color("655055"), 8))
		header.custom_minimum_size.y = 35
		var types := MarginContainer.new()
		types.add_theme_constant_override("margin_left", 9)
		group.add_child(types)
		var unit_list := VBoxContainer.new()
		unit_list.add_theme_constant_override("separation", 4)
		types.add_child(unit_list)
		types.visible = not collapsed
		header.pressed.connect(_toggle_group.bind(race, definition.name, header, types))
		for type_id: String in definition.unit_types:
			_add_unit(unit_list, race, type_id, definition.unit_types[type_id])


func _toggle_group(race: String, title: String, button: Button, list: Control) -> void:
	list.visible = not list.visible
	_collapsed[race] = not list.visible
	button.text = _group_title(title, not list.visible)


func _group_title(title: String, collapsed: bool) -> String:
	return ("%s    %s" % ["›" if collapsed else "⌄", title])


func _add_unit(parent: VBoxContainer, race: String, type_id: String, title: String) -> void:
	var data: Dictionary = DATA.ENTRIES[type_id]
	var locked := not DATA.unlocked(race, type_id, _profile)
	var row := _button(parent, title, _select_unit.bind(race, type_id))
	row.custom_minimum_size.y = 37
	row.toggle_mode = true
	row.disabled = locked
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var style := row.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		style.content_margin_left = 39
		style.content_margin_right = 23 if locked else 5
		if state == "normal":
			style.bg_color = Color("1c1619")
		if state == "disabled":
			style.bg_color = Color("151115")
		row.add_theme_stylebox_override(state, style)
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", THEME.surface(Color("2a2025"), Color("493b40"), 0, 2))
	row.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	frame.offset_left = 5
	frame.offset_top = -16
	frame.offset_right = 35
	frame.offset_bottom = 16
	var atlas := AtlasTexture.new()
	atlas.atlas = load(DATA.SPRITES + data.atlas)
	atlas.region = data.region
	atlas.filter_clip = true
	var thumbnail := TextureRect.new()
	thumbnail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumbnail.texture = atlas
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	if locked:
		thumbnail.modulate = Color("363035")
	frame.add_child(thumbnail)
	thumbnail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if locked:
		var lock := Control.new()
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(lock)
		lock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		lock.offset_left = -20
		lock.offset_right = -6
		lock.offset_top = -8
		lock.offset_bottom = 8
		lock.draw.connect(_draw_lock.bind(lock))
		row.tooltip_text = ("Заразите или убейте жителя этого типа." if race == "human"
			else "Откройте этот тип в древе развития расы.")
	_unit_buttons[type_id] = row


func _draw_lock(icon: Control) -> void:
	var color := Color("968384")
	icon.draw_arc(Vector2(7, 6), 4.0, PI, TAU, 12, color, 1.0, true)
	icon.draw_rect(Rect2(1, 6, 12, 8), color, false, 1.0)
	icon.draw_line(Vector2(7, 9), Vector2(7, 12), color, 1.0)


func _select_unit(race: String, type_id: String) -> void:
	if not DATA.unlocked(race, type_id, _profile):
		return
	_selected_type = type_id
	var definition: Dictionary = DATA.MISSIONS.RACES[race]
	var data: Dictionary = DATA.ENTRIES[type_id]
	var skins: Array = data.skins
	_selected_skin = skins[_appearance_rng.randi_range(0, skins.size() - 1)]
	for id in _unit_buttons:
		_unit_buttons[id].set_pressed_no_signal(id == type_id)
	_show_appearance(race, type_id, _selected_skin)
	_show_details(race, type_id, definition, data, _selected_skin)


func _show_appearance(race: String, type_id: String, skin: Dictionary) -> void:
	if is_instance_valid(_appearance):
		_stage.remove_child(_appearance)
		_appearance.queue_free()
	if race == "zombie":
		var portrait := ZOMBIE_STAGE.new()
		portrait.setup(type_id, skin)
		_appearance = portrait
	else:
		var portrait := TextureRect.new()
		portrait.texture = load(DATA.ART + skin.art + ".webp")
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_appearance = portrait
	_stage.add_child(_appearance)
	_stage.move_child(_appearance, 0)
	_appearance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_appearance.offset_left = 1
	_appearance.offset_right = -1
	_appearance.offset_top = 1
	_appearance.offset_bottom = -1
	_fit_appearance()


func _fit_appearance() -> void:
	if _appearance is TextureRect:
		var aspect := _stage.size.x / maxf(_stage.size.y, 1.0)
		_appearance.stretch_mode = (TextureRect.STRETCH_KEEP_ASPECT_COVERED if aspect >= 0.6 and aspect <= 1.24
			else TextureRect.STRETCH_KEEP_ASPECT_CENTERED)


func _show_details(race: String, type_id: String, definition: Dictionary, data: Dictionary, skin: Dictionary) -> void:
	_clear(_description)
	_detail_scroll.scroll_vertical = 0
	_text(_description, definition.name, THEME.COMPACT_SIZE, THEME.HEADING)
	_text(_description, definition.unit_types[type_id], 29)
	_text(_description, "Описание", THEME.SECTION_SIZE, THEME.HEADING)
	var about: String = data.about
	if skin.has("title"):
		about = "%s. %s" % [skin.title, about]
	_text(_description, about, THEME.BODY_SIZE, THEME.MUTED)
	_detail_section("Характеристики")
	var caption := _text(_description, "Базовые (текущие)", THEME.COMPACT_SIZE, THEME.MUTED)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 0)
	_description.add_child(stats)
	for values: Array in DATA.stats(race, type_id, skin, _build):
		_rule(stats, Color("362b30"))
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 31
		stats.add_child(row)
		var label := _text(row, values[0], THEME.BODY_SIZE)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var suffix: String = values[3] if values.size() > 3 else ""
		var base := _text(row, _stat_value(values[1], suffix), THEME.BODY_SIZE)
		base.autowrap_mode = TextServer.AUTOWRAP_OFF
		base.custom_minimum_size.x = 42
		base.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var changed := values[1] != null and not is_equal_approx(float(values[1]), float(values[2]))
		var current := _text(row, "(%s)" % _stat_value(values[2], suffix), THEME.BODY_SIZE,
			THEME.HEADING if changed else THEME.MUTED)
		current.autowrap_mode = TextServer.AUTOWRAP_OFF
		current.custom_minimum_size.x = 58
		current.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var abilities: Array = data.get("abilities", [])
	if not abilities.is_empty():
		_detail_section("Способности")
		for ability: Dictionary in abilities:
			var detail := _scroll_content(_description, 2)
			_text(detail, ability.title, THEME.BODY_SIZE)
			_text(detail, ability.description, THEME.COMPACT_SIZE, THEME.MUTED)
	var upgrades := DATA.learned_upgrades(race, type_id, _build)
	if not upgrades.is_empty():
		_detail_section("Улучшения")
		for id in upgrades:
			_add_upgrade(id)


func _detail_section(title: String) -> void:
	_rule(_description, Color("62464a"))
	_text(_description, title, THEME.SECTION_SIZE, THEME.HEADING)


func _add_upgrade(id: String) -> void:
	var rank := DATA.PROGRESSION.level(_build, id)
	var perk: Dictionary = DATA.PROGRESSION.NODES[id]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	_description.add_child(row)
	var icon := TextureRect.new()
	icon.texture = perk.icon
	icon.custom_minimum_size = Vector2(32, 32)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	_text(detail, "%s %s" % [perk.title, RANKS[rank - 1]], THEME.BODY_SIZE)
	_text(detail, DATA.PROGRESSION.effect_text(id, rank), THEME.COMPACT_SIZE, THEME.MUTED)


func _stat_value(value: Variant, suffix: String) -> String:
	if value == null:
		return "—"
	var rounded := roundi(value)
	if is_equal_approx(value, float(rounded)):
		return "%d,0 с" % rounded if suffix == " с" else str(rounded) + suffix
	return String.num(value, 2).replace(".", ",") + suffix


func _column(parent: Container, minimum_width: int, ratio: int, padding: int) -> PanelContainer:
	var column := PanelContainer.new()
	column.add_theme_stylebox_override("panel", THEME.surface(Color("151014"), THEME.EDGE, padding, 0))
	column.custom_minimum_size.x = minimum_width
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = ratio
	parent.add_child(column)
	return column


func _scroll(parent: Container) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	return scroll


func _scroll_content(parent: Container, separation: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", separation)
	parent.add_child(box)
	return box


func _button(parent: Container, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(func(): interaction.emit())
	if callback.is_valid():
		button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _text(parent: Container, value: String, size: int, color := THEME.TEXT) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", size)
	parent.add_child(label)
	return label


func _rule(parent: Container, color: Color) -> void:
	var line := ColorRect.new()
	line.color = color
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)


func _clear(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
