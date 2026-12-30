extends Node

const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const MENU_AUDIO = preload("res://scripts/audio/menu_audio.gd")

const CATALOG = preload("res://scripts/mission_catalog.gd")
const SETTINGS = preload("res://scripts/game_settings.gd")
const MISSION_PREVIEW = preload("res://scripts/mission_preview.gd")
const MISSION_WORLD_MAP = preload("res://scripts/mission_world_map.gd")
const DARK_THEME = preload("res://scripts/dark_fantasy_theme.gd")
const UNIT_ARCHIVE = preload("res://scripts/unit_archive.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const DEVELOPMENT = preload("res://scripts/zombie_development.gd")
const MENU_BACKGROUND = preload("res://assets/ui/undead_menu_background.png")
const WORDMARK = preload("res://assets/ui/monster_wordmark.png")
const SETTINGS_MOUSE_LABELS := {
	MOUSE_BUTTON_LEFT: "ЛКМ", MOUSE_BUTTON_RIGHT: "ПКМ", MOUSE_BUTTON_MIDDLE: "Средняя кнопка",
	MOUSE_BUTTON_WHEEL_UP: "Колесо вверх", MOUSE_BUTTON_WHEEL_DOWN: "Колесо вниз",
	MOUSE_BUTTON_WHEEL_LEFT: "Колесо влево", MOUSE_BUTTON_WHEEL_RIGHT: "Колесо вправо",
	MOUSE_BUTTON_XBUTTON1: "Кнопка мыши 4", MOUSE_BUTTON_XBUTTON2: "Кнопка мыши 5",
}
const RESET_HOLD_SECONDS := 2.0
const RESET_MESSAGE_WIDTH := 580
const RESET_BUTTON_HEIGHT := 44
const RESET_WARNING := "Будут сброшены результаты миссий, статистика, развитие, открытия в архиве, назначения способностей и ресурсы. Это действие необратимо.\n\nУдерживайте «Подтвердить» левой кнопкой мыши 2 секунды."
enum Screen { MAIN, SETTINGS, MISSIONS, RACES, GAMEPLAY, PAUSE, CONFIRM_LEAVE, RESULTS, DEVELOPMENT, ATTEMPT_SUMMARY, ARCHIVE }
enum MissionView { WORLD, APPROACH, REVEAL, DETAILS, RETURN }
var screen: Screen = Screen.MAIN
var selected_mission := ""
var selected_race := "":
	set(value):
		if selected_race != value and screen == Screen.DEVELOPMENT:
			development.cancel_interaction()
		selected_race = value
var mission: Node2D
var settings = SETTINGS.new()
@onready var _audio := AUDIO.service() as AUDIO
@onready var _menu_audio: MENU_AUDIO = $MenuAudio
var pages: Dictionary = {}
var ui: Control
var menu_background: TextureRect
var race_list: VBoxContainer
var race_preview: Panel
var _race_preview_appearances: Array[int] = []
var race_details: VBoxContainer
var race_buttons: Dictionary = {}
var race_back_button: Button
var race_start_button: Button
var development_button: Button
var progression: PROGRESSION
var development: DEVELOPMENT
var finish_mission_button: Button
var result_text: Label
var attempt_text: Label
var leave_text: Label
var settings_status: Label
var settings_binding_warning: Label
var settings_apply_button: Button
var settings_draft: SETTINGS
var settings_panels: Array[Control] = []
var settings_sections: Array[Button] = []
var settings_key_buttons: Dictionary[String, Button] = {}
var settings_capture := ""
var settings_display_mode: OptionButton
var settings_speed: HSlider
var settings_speed_label: Label
var settings_audio_sliders: Dictionary[StringName, HSlider] = {}
var settings_audio_values: Dictionary[StringName, Label] = {}
var settings_return_screen: Screen = Screen.MAIN
var archive: UNIT_ARCHIVE
var archive_return_screen: Screen = Screen.MAIN
var archive_entry_buttons: Dictionary[Screen, Button] = {}
var mission_world_map: MISSION_WORLD_MAP
var mission_back_button: Button
var test_map_button: Button
var _mission_view := MissionView.WORLD
var _mission_transition: Tween
var mission_details: VBoxContainer
var mission_title: Label
var mission_description: Label
var mission_objectives: Label
var mission_preview: MISSION_PREVIEW
var mission_start_button: Button
var developer_mode := false
var quit_button: Button
var developer_button: Button
var progress_reset_dialog: AcceptDialog
var progress_reset_message: Label
var progress_reset_confirm: Button
var progress_reset_fill: ProgressBar
var progress_reset_elapsed := -1.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings.load_settings()
	progression = PROGRESSION.new(get_meta("progression_path", PROGRESSION.SAVE_PATH))
	_build_ui()
	_show(Screen.MAIN)

func _input(event: InputEvent) -> void:
	if screen == Screen.SETTINGS and not settings_capture.is_empty() and (
		event is InputEventKey or (event is InputEventMouseButton and SETTINGS.CAMERA_ZOOM.has(settings_capture))
	):
		get_viewport().set_input_as_handled()
		if event.is_pressed() and not event.is_echo():
			_capture_settings_binding(event)
		return
	if screen == Screen.GAMEPLAY and is_instance_valid(mission) and event is InputEventKey:
		if event.physical_keycode == KEY_SPACE or event.keycode == KEY_SPACE:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				mission.toggle_tactical_pause()
			return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if event.is_echo():
			return
		if progress_reset_dialog.visible:
			progress_reset_dialog.hide()
			return
		if screen == Screen.GAMEPLAY and is_instance_valid(mission):
			if mission.cancel_hunger_targeting() or mission.cancel_order_preview():
				return
		match screen:
			Screen.SETTINGS: _show(settings_return_screen)
			Screen.ARCHIVE: _close_archive()
			Screen.MISSIONS: _mission_back()
			Screen.RACES: _show(Screen.MAIN)
			Screen.DEVELOPMENT: development.request_exit()
			Screen.GAMEPLAY: _pause()
			Screen.PAUSE: _resume()
			Screen.CONFIRM_LEAVE: _show(Screen.PAUSE)
			Screen.ATTEMPT_SUMMARY: _show(Screen.MAIN)
		return
	if screen == Screen.GAMEPLAY and is_instance_valid(mission) and mission.tactical_pause:
		mission._input(event)

func _process(delta: float) -> void:
	if screen == Screen.GAMEPLAY and is_instance_valid(mission) and mission.tactical_pause:
		mission._process(delta)
	if progress_reset_elapsed < 0.0:
		return
	progress_reset_elapsed += delta
	progress_reset_fill.value = progress_reset_elapsed
	if progress_reset_elapsed >= RESET_HOLD_SECONDS:
		_cancel_progress_reset_hold()
		_confirm_progress_reset()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_instance_valid(progress_reset_fill):
		_cancel_progress_reset_hold()

func _show(next: Screen) -> void:
	if screen == Screen.SETTINGS and next != Screen.SETTINGS:
		_end_settings_capture()
		settings.apply_audio()
		settings_draft = null
	if next == Screen.MISSIONS and screen != Screen.MISSIONS and _mission_view != MissionView.WORLD:
		_show_mission_world()
	var returning_from_development := screen == Screen.DEVELOPMENT and next == Screen.RACES
	var returning_from_archive := screen == Screen.ARCHIVE and next == archive_return_screen
	if screen != Screen.RACES and next == Screen.RACES:
		mission_world_map.prepare_regions()
		if selected_race == "zombie" and (returning_from_development or _race_preview_appearances.is_empty()):
			_roll_race_preview_appearances()
		_update_preview()
	screen = next
	_sync_menu_music.call_deferred()
	finish_mission_button.visible = screen == Screen.PAUSE and is_instance_valid(mission) and mission.can_finish_mission()
	for key in pages:
		pages[key].visible = key == screen
	ui.visible = screen != Screen.GAMEPLAY
	menu_background.modulate = Color.WHITE if screen == Screen.MAIN else Color(0.42, 0.42, 0.42)
	quit_button.visible = screen == Screen.MAIN
	developer_button.visible = screen == Screen.MAIN or screen == Screen.PAUSE
	if ui.visible:
		var preferred_button: Button
		if screen == Screen.DEVELOPMENT:
			preferred_button = development.back_button
		elif screen == Screen.MISSIONS:
			mission_world_map.camera_speed = settings.camera_speed
			preferred_button = _mission_focus_button()
		elif returning_from_development:
			preferred_button = development_button
		elif screen == Screen.RACES:
			preferred_button = race_back_button
		elif screen == Screen.ARCHIVE:
			preferred_button = archive.back_button
		elif returning_from_archive:
			preferred_button = archive_entry_buttons[screen]
		_focus_page(screen, preferred_button)

func _sync_menu_music() -> void:
	_menu_audio.set_music_active(screen != Screen.GAMEPLAY and not is_instance_valid(mission))

func _focus_page(page: Screen, preferred_button: Button) -> void:
	# Wait for container layout before focus tries to reveal the first button.
	await get_tree().process_frame
	if screen == page:
		if is_instance_valid(preferred_button) and preferred_button.is_visible_in_tree() and not preferred_button.disabled:
			preferred_button.grab_focus()
		else:
			var buttons: Array[Node] = pages[page].find_children("*", "Button", true, false)
			for button in buttons:
				if button.is_visible_in_tree() and not button.disabled:
					button.grab_focus()
					break
		await get_tree().process_frame
	if screen == page and pages[page] is ScrollContainer:
		pages[page].scroll_vertical = 0

func _button(parent: Node, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = DARK_THEME.ACTION_BUTTON_SIZE
	button.pressed.connect(_menu_audio.play_click)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _text(parent: Node, value: String, font_size := DARK_THEME.BODY_SIZE, color := DARK_THEME.TEXT) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _page(id: Screen, title: String, centered := false) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	ui.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if id != Screen.SETTINGS:
		scroll.offset_left = 40
		scroll.offset_top = 24
		scroll.offset_right = -40
		scroll.offset_bottom = -170 if id == Screen.MAIN else -24
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var content: Control = scroll
	if centered:
		var center := CenterContainer.new()
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.add_child(center)
		content = center
	if id != Screen.MAIN:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var style := DARK_THEME.background(Color("100c10ed"), 24, 3)
		if id == Screen.SETTINGS:
			style.bg_color.a = 1.0
			style.set_corner_radius_all(0)
		panel.add_theme_stylebox_override("panel", style)
		content.add_child(panel)
		content = panel
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 16)
	content.add_child(box)
	if id != Screen.MAIN:
		var heading := _text(box, title, DARK_THEME.TITLE_SIZE, DARK_THEME.HEADING)
		if centered:
			box.custom_minimum_size.x = 460
			heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var rule := ColorRect.new()
		rule.color = Color("52252e")
		rule.custom_minimum_size.y = 1
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(rule)
	pages[id] = scroll
	return box

func _style_main_button(button: Button) -> void:
	button.custom_minimum_size = DARK_THEME.ACTION_BUTTON_SIZE
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", DARK_THEME.SECTION_SIZE)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	ui = Panel.new()
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.theme = DARK_THEME.build(DARK_THEME.BODY_SIZE, 8)
	ui.add_theme_stylebox_override("panel", DARK_THEME.background(DARK_THEME.INK, 0))
	menu_background = TextureRect.new()
	menu_background.texture = MENU_BACKGROUND
	menu_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	menu_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	menu_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(menu_background)
	menu_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var main := _page(Screen.MAIN, "", true)
	var logo := TextureRect.new()
	logo.texture = WORDMARK
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(740, 245)
	logo.accessibility_name = "I’m a Monster"
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.add_child(logo)
	_style_main_button(_button(main, "Начать игру", _open_race_selection))
	_style_main_button(_button(main, "Настройки", func():
		if screen == Screen.MAIN: _open_settings(Screen.MAIN)))
	archive_entry_buttons[Screen.MAIN] = _button(main, "Архив", _open_archive.bind(Screen.MAIN))
	_style_main_button(archive_entry_buttons[Screen.MAIN])
	var reset_button := _button(main, "Сбросить прогресс", _open_progress_reset)
	_style_main_button(reset_button)
	quit_button = _button(ui, "Выход", func(): get_tree().quit())
	_style_main_button(quit_button)
	quit_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	quit_button.offset_left = -DARK_THEME.ACTION_BUTTON_SIZE.x / 2.0
	quit_button.offset_right = DARK_THEME.ACTION_BUTTON_SIZE.x / 2.0
	quit_button.offset_top = -DARK_THEME.ACTION_BUTTON_SIZE.y - 16.0
	quit_button.offset_bottom = -16.0
	reset_button.focus_neighbor_bottom = reset_button.get_path_to(quit_button)
	quit_button.focus_neighbor_top = quit_button.get_path_to(reset_button)
	_build_progress_reset_dialog()
	_build_settings_page()
	_build_mission_page()
	_build_race_page()
	_build_development_page()
	archive = UNIT_ARCHIVE.new()
	archive.name = "UnitArchive"
	archive.back_requested.connect(_close_archive)
	archive.interaction.connect(_menu_audio.play_click)
	ui.add_child(archive)
	archive.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	pages[Screen.ARCHIVE] = archive
	var pause := _page(Screen.PAUSE, "Пауза", true)
	_button(pause, "Продолжить", func():
		if screen == Screen.PAUSE: _resume())
	finish_mission_button = _button(pause, "Завершить миссию", _finish_mission)
	_button(pause, "Перезапустить миссию", _restart_mission)
	archive_entry_buttons[Screen.PAUSE] = _button(pause, "Архив", _open_archive.bind(Screen.PAUSE))
	_button(pause, "Настройки", func():
		if screen == Screen.PAUSE: _open_settings(Screen.PAUSE))
	_button(pause, "В главное меню", func():
		if screen == Screen.PAUSE: _show(Screen.CONFIRM_LEAVE))
	var confirm := _page(Screen.CONFIRM_LEAVE, "Покинуть миссию?", true)
	leave_text = _text(confirm, "")
	_button(confirm, "Остаться", func():
		if screen == Screen.CONFIRM_LEAVE: _show(Screen.PAUSE))
	_button(confirm, "Выйти", _leave_mission)
	var results := _page(Screen.RESULTS, "Итог миссии", true)
	result_text = _text(results, "")
	_button(results, "К выбору миссии", func():
		if screen == Screen.RESULTS:
			_dispose_mission()
			_show(Screen.MISSIONS))
	var attempt := _page(Screen.ATTEMPT_SUMMARY, "Попытка завершена", true)
	attempt_text = _text(attempt, "")
	_button(attempt, "В главное меню", func(): _show(Screen.MAIN))
	developer_button = Button.new()
	developer_button.text = "🔧"
	developer_button.custom_minimum_size = Vector2(48, 48)
	developer_button.add_theme_font_size_override("font_size", 28)
	developer_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	developer_button.offset_left = -64
	developer_button.offset_top = -64
	developer_button.offset_right = -16
	developer_button.offset_bottom = -16
	ui.add_child(developer_button)
	developer_button.pressed.connect(_menu_audio.play_click)
	developer_button.pressed.connect(_toggle_developer_mode)
	_update_developer_button()

func _build_mission_page() -> void:
	var page := Control.new()
	ui.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pages[Screen.MISSIONS] = page
	mission_world_map = MISSION_WORLD_MAP.new()
	page.add_child(mission_world_map)
	mission_world_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mission_world_map.mission_requested.connect(_travel_to_world_mission)

	mission_preview = MISSION_PREVIEW.new()
	mission_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(mission_preview)
	mission_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mission_preview.reveal_finished.connect(_finish_world_mission_reveal)
	mission_preview.hide()

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(layout)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(header)
	mission_title = _text(header, "", DARK_THEME.TITLE_SIZE, DARK_THEME.TEXT)
	mission_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mission_title.add_theme_constant_override("outline_size", 5)
	mission_title.add_theme_color_override("font_outline_color", DARK_THEME.INK)
	mission_title.mouse_filter = Control.MOUSE_FILTER_IGNORE

	test_map_button = _button(header, CATALOG.MISSIONS.village.name, _select_mission.bind("village"))
	test_map_button.custom_minimum_size = Vector2(178, 44)
	_style_mission_button(test_map_button, false)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(spacer)
	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 24)
	layout.add_child(footer)
	mission_back_button = _button(footer, "Назад", _mission_back)
	mission_back_button.custom_minimum_size = Vector2(138, 48)
	mission_back_button.size_flags_vertical = Control.SIZE_SHRINK_END
	_style_mission_button(mission_back_button, false)

	var details_slot := VBoxContainer.new()
	details_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(details_slot)
	mission_details = VBoxContainer.new()
	mission_details.add_theme_constant_override("separation", 3)
	details_slot.add_child(mission_details)
	mission_description = _text(mission_details, "")
	_text(mission_details, "Цель миссии", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	mission_objectives = _text(mission_details, "")
	mission_details.hide()

	mission_start_button = _button(footer, "Начать миссию", _start_selected_mission)
	mission_start_button.custom_minimum_size = Vector2(210, 48)
	mission_start_button.size_flags_vertical = Control.SIZE_SHRINK_END
	_style_mission_button(mission_start_button, true)
	_update_mission_page()

func _style_mission_button(button: Button, emphasized: bool) -> void:
	var fill := Color("252919") if emphasized else Color("191819")
	var edge := Color("87924d") if emphasized else Color("524c40")
	button.add_theme_font_size_override("font_size", DARK_THEME.SECTION_SIZE)
	button.add_theme_stylebox_override("normal", DARK_THEME.surface(fill, edge, 10))
	button.add_theme_stylebox_override("hover", DARK_THEME.surface(fill.lightened(0.13), edge.lightened(0.2), 10))
	button.add_theme_stylebox_override("pressed", DARK_THEME.surface(fill.lightened(0.19), edge, 10))
	button.add_theme_stylebox_override("hover_pressed", DARK_THEME.surface(fill.lightened(0.19), edge, 10))
	var focus := DARK_THEME.surface(Color.TRANSPARENT, Color("a7aa71"), 10)
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)

func _build_race_page() -> void:
	var page := PanelContainer.new()
	page.add_theme_stylebox_override("panel", DARK_THEME.background(Color("100c10"), 1))
	ui.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	pages[Screen.RACES] = page
	var races := VBoxContainer.new()
	races.add_theme_constant_override("separation", 4)
	page.add_child(races)
	var race_heading := _text(races, "Выбор расы", DARK_THEME.TITLE_SIZE, DARK_THEME.HEADING)
	race_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	race_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	race_heading.custom_minimum_size.y = 44
	var divider := ColorRect.new()
	divider.color = Color("52252e")
	divider.custom_minimum_size.y = 1
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	races.add_child(divider)
	var race_columns := HBoxContainer.new()
	race_columns.add_theme_constant_override("separation", 0)
	race_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	races.add_child(race_columns)
	var list_panel := PanelContainer.new()
	var list_style := DARK_THEME.surface(Color("100d10"), DARK_THEME.EDGE, 12, 0)
	list_style.border_width_left = 0
	list_panel.add_theme_stylebox_override("panel", list_style)
	list_panel.custom_minimum_size.x = 208
	list_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_panel.size_flags_stretch_ratio = 2.0
	race_columns.add_child(list_panel)
	var race_scroll := ScrollContainer.new()
	race_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	race_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_panel.add_child(race_scroll)
	race_list = VBoxContainer.new()
	race_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race_list.add_theme_constant_override("separation", 8)
	race_scroll.add_child(race_list)
	for definition in CATALOG.MISSIONS.values():
		for race_id in definition.races:
			if race_buttons.has(race_id):
				continue
			var item := _button(race_list, CATALOG.RACES[race_id].name, _select_race.bind(race_id))
			item.custom_minimum_size = Vector2(0, 54)
			item.add_theme_font_size_override("font_size", DARK_THEME.SECTION_SIZE)
			item.toggle_mode = true
			race_buttons[race_id] = item
	race_preview = Panel.new()
	race_preview.add_theme_stylebox_override("panel", DARK_THEME.surface(Color("140f13"), DARK_THEME.EDGE, 0, 0))
	race_preview.custom_minimum_size.x = 240
	race_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race_preview.size_flags_stretch_ratio = 4.8
	race_preview.clip_contents = true
	race_columns.add_child(race_preview)
	var details_panel := PanelContainer.new()
	var details_style := DARK_THEME.surface(Color("100d10"), DARK_THEME.EDGE, 18, 0)
	details_style.border_width_right = 0
	details_style.content_margin_right = 8
	details_panel.add_theme_stylebox_override("panel", details_style)
	details_panel.custom_minimum_size.x = 266
	details_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_panel.size_flags_stretch_ratio = 3.2
	race_columns.add_child(details_panel)
	var details_scroll := ScrollContainer.new()
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	details_panel.add_child(details_scroll)
	var details_inset := MarginContainer.new()
	details_inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details_inset.add_theme_constant_override("margin_right", 10)
	details_scroll.add_child(details_inset)
	race_details = VBoxContainer.new()
	race_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race_details.add_theme_constant_override("separation", 12)
	details_inset.add_child(race_details)
	var footer_panel := PanelContainer.new()
	var footer_style := DARK_THEME.background(Color("100d10"), 10)
	footer_style.border_color = DARK_THEME.EDGE
	footer_style.border_width_top = 1
	footer_panel.add_theme_stylebox_override("panel", footer_style)
	races.add_child(footer_panel)
	var race_footer := HBoxContainer.new()
	race_footer.add_theme_constant_override("separation", 24)
	footer_panel.add_child(race_footer)
	race_back_button = _button(race_footer, "Назад", func(): _show(Screen.MAIN))
	development_button = _button(race_footer, "Развитие", _open_development)
	development_button.disabled = true
	race_start_button = _button(race_footer, "Начать", _open_mission_selection)
	race_start_button.disabled = true
	race_start_button.add_theme_stylebox_override("normal", DARK_THEME.surface(Color("391820"), DARK_THEME.ACCENT, 8))
	race_start_button.add_theme_stylebox_override("hover", DARK_THEME.surface(Color("47202a"), Color("c75a6a"), 8))
	for button in [race_back_button, development_button, race_start_button]:
		button.custom_minimum_size = Vector2(0, 48)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", DARK_THEME.SECTION_SIZE)

func _build_settings_page() -> void:
	var options := _page(Screen.SETTINGS, "Настройки")
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 24)
	options.add_child(columns)
	var sections := VBoxContainer.new()
	sections.custom_minimum_size.x = 200
	sections.add_theme_constant_override("separation", 8)
	columns.add_child(sections)
	var content := PanelContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_stylebox_override("panel", DARK_THEME.surface(Color("100c10ed"), DARK_THEME.EDGE, 16))
	columns.add_child(content)
	for title in ["Общее", "Графика", "Звук", "Управление"]:
		var index := settings_panels.size()
		var button := _button(sections, title, _select_settings_section.bind(index))
		button.toggle_mode = true
		settings_sections.append(button)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size.y = 220
		content.add_child(scroll)
		settings_panels.append(scroll)
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 8)
		scroll.add_child(box)
		match title:
			"Графика":
				_build_display_settings(box)
			"Управление":
				_build_control_settings(box)
			"Звук":
				_build_audio_settings(box)
			"Общее":
				_build_audio_credits(box)

	var feedback := HBoxContainer.new()
	feedback.add_theme_constant_override("separation", 12)
	options.add_child(feedback)
	settings_status = _text(feedback, "", DARK_THEME.HINT_SIZE, DARK_THEME.MUTED)
	settings_status.custom_minimum_size.y = 26
	settings_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_binding_warning = _text(feedback, "", DARK_THEME.HINT_SIZE, DARK_THEME.HEADING)
	settings_binding_warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_binding_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	options.add_child(footer)
	_button(footer, "Назад", func(): _show(settings_return_screen)).custom_minimum_size = DARK_THEME.ACTION_BUTTON_SIZE
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	settings_apply_button = _button(footer, "Применить", _apply_settings)


func _build_display_settings(box: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var label := _text(row, "Режим экрана")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	settings_display_mode = OptionButton.new()
	settings_display_mode.accessibility_name = label.text
	settings_display_mode.custom_minimum_size = Vector2(220, 40)
	settings_display_mode.add_item("Оконный", SETTINGS.DisplayMode.WINDOWED)
	settings_display_mode.add_item("Окно без рамки", SETTINGS.DisplayMode.BORDERLESS)
	settings_display_mode.add_item("Полноэкранный", SETTINGS.DisplayMode.FULLSCREEN)
	settings_display_mode.pressed.connect(_menu_audio.play_click)
	settings_display_mode.item_selected.connect(func(index: int):
		settings_draft.display_mode = settings_display_mode.get_item_id(index) as SETTINGS.DisplayMode
		settings_status.text = "Есть несохранённые изменения.")
	row.add_child(settings_display_mode)


func _build_audio_credits(box: VBoxContainer) -> void:
	_text(box, "Лицензии аудио", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	var credit := _text(box, "Темы «The Sleeping Evil» и «The Last Prayer» содержат записи VocalSet (2018). "
		+ "Авторы — Julia Wilkins, Prem Seetharaman, Alison Wahl и Bryan Pardo. "
		+ "Вокальные фрагменты обрезаны, изменены по высоте, сведены и отфильтрованы.")
	credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for data in [
		["Источник VocalSet", "https://doi.org/10.5281/zenodo.1442513"],
		["Лицензия CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/"],
	]:
		var link := LinkButton.new()
		link.text = data[0]
		link.uri = data[1]
		link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		link.add_theme_color_override("font_color", DARK_THEME.HEADING)
		box.add_child(link)


func _build_audio_settings(box: VBoxContainer) -> void:
	for bus: StringName in SETTINGS.AUDIO_LABELS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		box.add_child(row)
		var label := _text(row, SETTINGS.AUDIO_LABELS[bus], DARK_THEME.BODY_SIZE)
		label.custom_minimum_size.x = 152.0
		var slider := HSlider.new()
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size.y = 34.0
		slider.max_value = 1.0
		slider.step = 0.01
		slider.tooltip_text = SETTINGS.AUDIO_LABELS[bus]
		row.add_child(slider)
		var value := _text(row, "", DARK_THEME.BODY_SIZE)
		value.custom_minimum_size.x = 45.0
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		settings_audio_sliders[bus] = slider
		settings_audio_values[bus] = value
		slider.value_changed.connect(_preview_audio_volume.bind(bus))
	_button(box, "Громкость по умолчанию", _reset_audio_settings)


func _preview_audio_volume(level: float, bus: StringName) -> void:
	settings_draft.audio_levels[bus] = level
	settings_audio_values[bus].text = "%d%%" % roundi(level * 100.0)
	_audio.set_bus_volume(bus, level)
	settings_status.text = "Есть несохранённые изменения."


func _refresh_audio_controls() -> void:
	for bus in settings_audio_sliders:
		var level: float = settings_draft.audio_levels[bus]
		settings_audio_sliders[bus].set_value_no_signal(level)
		settings_audio_values[bus].text = "%d%%" % roundi(level * 100.0)


func _reset_audio_settings() -> void:
	settings_draft.audio_levels = SETTINGS.default_audio_levels()
	settings_draft.apply_audio()
	_refresh_audio_controls()
	settings_status.text = "Есть несохранённые изменения."


func _build_control_settings(box: VBoxContainer) -> void:
	settings_speed_label = _text(box, "")
	settings_speed = HSlider.new()
	settings_speed.min_value = 200
	settings_speed.max_value = 900
	settings_speed.step = 1
	settings_speed.custom_minimum_size.y = 36
	box.add_child(settings_speed)
	settings_speed.value_changed.connect(func(value: float):
		settings_draft.camera_speed = value
		settings_speed_label.text = "Скорость камеры: %d ед./с" % int(value)
		settings_status.text = "Есть несохранённые изменения.")
	var labels := ["Камера вверх", "Камера влево", "Камера вниз", "Камера вправо"]
	_text(box, "Нажмите кнопку справа и выберите новую клавишу. Для зума также доступны кнопки мыши и колёсико. Esc отменяет назначение.",
		DARK_THEME.HINT_SIZE, DARK_THEME.MUTED)
	var actions := SETTINGS.DEFAULT_KEYS.keys()
	for index in labels.size():
		_add_settings_key_row(box, actions[index], labels[index])
	for action: String in SETTINGS.CAMERA_ZOOM:
		_add_settings_key_row(box, action, SETTINGS.CAMERA_ZOOM[action].title)
	_add_settings_key_row(box, "race_ability", "Основная способность расы")
	_text(box, "Команды монстрам", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	for action: String in SETTINGS.MONSTER_COMMANDS:
		_add_settings_key_row(box, action, SETTINGS.MONSTER_COMMANDS[action].title)
	_text(box, "Слоты дополнительных способностей (пока пусты)", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	for slot in range(1, 11):
		_add_settings_key_row(box, "ability_slot_%d" % slot, "Слот %d" % slot)


func _add_settings_key_row(box: VBoxContainer, action: String, title: String) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	_text(row, title).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var button := _button(row, "", _begin_settings_capture.bind(action))
	button.custom_minimum_size = Vector2(200, 40)
	settings_key_buttons[action] = button


func _select_settings_section(index: int) -> void:
	_end_settings_capture()
	for i in settings_panels.size():
		settings_panels[i].visible = i == index
		settings_sections[i].set_pressed_no_signal(i == index)


func _begin_settings_capture(action: String) -> void:
	_end_settings_capture()
	settings_capture = action
	settings_key_buttons[action].text = "Ожидание ввода…" if SETTINGS.CAMERA_ZOOM.has(action) else "Нажмите клавишу…"


func _end_settings_capture() -> void:
	if not settings_capture.is_empty():
		var action := settings_capture
		settings_capture = ""
		_refresh_settings_key(action)


func _refresh_settings_key(action: String) -> void:
	if SETTINGS.CAMERA_ZOOM.has(action):
		var labels := PackedStringArray()
		for binding: int in settings_draft.keys[action]:
			match binding:
				KEY_EQUAL: labels.append("+")
				KEY_MINUS: labels.append("−")
				KEY_KP_ADD: labels.append("Num +")
				KEY_KP_SUBTRACT: labels.append("Num −")
				_: labels.append(SETTINGS_MOUSE_LABELS[-binding] if binding < 0 else _settings_key_name(action, binding))
		settings_key_buttons[action].text = "Не назначена" if labels.is_empty() else " / ".join(labels)
		return
	var key: int = settings_draft.keys[action]
	settings_key_buttons[action].text = "Не назначена" if key == KEY_NONE else _settings_key_name(action, key)


func _settings_key_name(action: String, key: int) -> String:
	var display_key := key
	if not SETTINGS.MONSTER_COMMANDS.has(action) and DisplayServer.get_name() != "headless":
		display_key = DisplayServer.keyboard_get_keycode_from_physical(key)
	return OS.get_keycode_string(display_key if display_key != KEY_NONE else key)


func _capture_settings_binding(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_end_settings_capture()
		return
	var is_zoom := SETTINGS.CAMERA_ZOOM.has(settings_capture)
	var binding: int
	if event is InputEventMouseButton:
		if not SETTINGS.can_bind_mouse(event.button_index):
			return
		binding = -event.button_index
	else:
		binding = event.physical_keycode
		if binding == KEY_SPACE:
			settings_status.text = "Пробел зарезервирован для тактической паузы."
			return
		var shifted_plus: bool = is_zoom and binding == KEY_EQUAL
		if not SETTINGS.can_bind(binding) or event.alt_pressed or event.ctrl_pressed or event.meta_pressed or (
			event.shift_pressed and not shifted_plus
		):
			settings_status.text = "Выберите одиночную клавишу. Esc отменяет назначение."
			return
	for action in settings_draft.keys:
		if action == settings_capture:
			continue
		var assigned: Variant = settings_draft.keys[action]
		if not (binding in assigned if assigned is Array else binding == assigned):
			continue
		settings_draft.keys[action] = (
			assigned.filter(func(other: int) -> bool: return other != binding) if assigned is Array else KEY_NONE
		)
		_refresh_settings_key(action)
	settings_draft.keys[settings_capture] = [binding] if is_zoom else binding
	_end_settings_capture()
	_refresh_settings_apply_state()
	settings_status.text = "Есть несохранённые изменения."


func _refresh_settings_apply_state() -> void:
	var complete := settings_draft.keys.values().all(func(binding: Variant) -> bool:
		return not binding.is_empty() if binding is Array else binding != KEY_NONE)
	settings_apply_button.disabled = not complete
	settings_binding_warning.text = "" if complete else "Не все клавиши назначены."


func _apply_settings() -> void:
	if settings_apply_button.disabled:
		return
	_end_settings_capture()
	if settings_draft.save_settings() != OK:
		settings_status.text = "Не удалось сохранить настройки. Попробуйте снова."
		return
	settings.display_mode = settings_draft.display_mode
	settings.camera_speed = settings_draft.camera_speed
	settings.keys = settings_draft.keys.duplicate()
	settings.audio_levels = settings_draft.audio_levels.duplicate()
	settings.apply()
	settings_status.text = "Настройки сохранены."


func _open_settings(origin: Screen) -> void:
	settings_return_screen = origin
	settings_capture = ""
	settings_draft = SETTINGS.new()
	settings_draft.display_mode = settings.display_mode
	settings_draft.camera_speed = settings.camera_speed
	settings_draft.keys = settings.keys.duplicate()
	settings_draft.audio_levels = settings.audio_levels.duplicate()
	_refresh_audio_controls()
	settings_display_mode.select(settings_display_mode.get_item_index(settings_draft.display_mode))
	settings_speed.set_value_no_signal(settings_draft.camera_speed)
	settings_speed_label.text = "Скорость камеры: %d ед./с" % int(settings_speed.value)
	for action in settings_key_buttons:
		_refresh_settings_key(action)
	settings_status.text = ""
	_refresh_settings_apply_state()
	_select_settings_section(0)
	_show(Screen.SETTINGS)


func _build_progress_reset_dialog() -> void:
	progress_reset_dialog = AcceptDialog.new()
	progress_reset_dialog.title = "Сбросить прогресс?"
	progress_reset_dialog.theme = ui.theme
	progress_reset_dialog.ok_button_text = "Отмена"
	progress_reset_dialog.get_ok_button().pressed.connect(_menu_audio.play_click)
	progress_reset_dialog.add_theme_constant_override("buttons_min_height", RESET_BUTTON_HEIGHT)
	progress_reset_message = DARK_THEME.build_fixed_dialog(progress_reset_dialog, progress_reset_dialog.get_ok_button())
	progress_reset_message.custom_minimum_size.x = RESET_MESSAGE_WIDTH
	progress_reset_message.custom_maximum_size.x = RESET_MESSAGE_WIDTH
	progress_reset_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	progress_reset_dialog.visibility_changed.connect(_cancel_progress_reset_hold)
	progress_reset_dialog.focus_exited.connect(_cancel_progress_reset_hold)
	ui.add_child(progress_reset_dialog)
	progress_reset_confirm = progress_reset_dialog.add_button("Подтвердить", false, "hold")
	progress_reset_confirm.focus_mode = Control.FOCUS_NONE
	# AcceptDialog applies its button height after calculating the initial popup position.
	progress_reset_confirm.custom_minimum_size.y = RESET_BUTTON_HEIGHT
	progress_reset_confirm.gui_input.connect(_progress_reset_input)
	progress_reset_confirm.mouse_exited.connect(_cancel_progress_reset_hold)
	progress_reset_confirm.button_up.connect(_cancel_progress_reset_hold)
	progress_reset_fill = ProgressBar.new()
	progress_reset_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_reset_fill.show_percentage = false
	progress_reset_fill.max_value = RESET_HOLD_SECONDS
	progress_reset_fill.step = 0.0
	progress_reset_fill.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	progress_reset_fill.add_theme_stylebox_override("fill", DARK_THEME.surface(Color("a53c4a80"), Color.TRANSPARENT, 0))
	progress_reset_confirm.add_child(progress_reset_fill)
	progress_reset_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _open_progress_reset() -> void:
	if screen != Screen.MAIN:
		return
	progress_reset_message.text = RESET_WARNING
	progress_reset_dialog.popup_centered()

func _progress_reset_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and progress_reset_dialog.visible:
			_menu_audio.play_click()
			progress_reset_elapsed = 0.0
		else:
			_cancel_progress_reset_hold()

func _cancel_progress_reset_hold() -> void:
	progress_reset_elapsed = -1.0
	if is_instance_valid(progress_reset_fill):
		progress_reset_fill.value = 0.0

func _confirm_progress_reset() -> void:
	if screen != Screen.MAIN or not progress_reset_dialog.visible:
		return
	if progression.reset_progress() != OK:
		progress_reset_message.text = "Не удалось сбросить прогресс. Попробуйте ещё раз.\n\n" + RESET_WARNING
		return
	progress_reset_dialog.hide()
	developer_mode = false
	_update_developer_button()
	selected_race = ""
	_show_mission_world()
	mission_world_map.reset_camera()
	result_text.text = ""
	attempt_text.text = ""
	development.draft = null
	development_button.disabled = true
	development_button.tooltip_text = ""
	race_start_button.disabled = true
	_focus_page(Screen.MAIN, null)

func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _open_archive(origin: Screen) -> void:
	if screen != origin:
		return
	archive_return_screen = origin
	var build: Dictionary = progression.state
	if origin == Screen.PAUSE and is_instance_valid(mission) and mission.mission_build != null:
		build = mission.mission_build.build
	archive.show_profile(progression.state, build)
	_show(Screen.ARCHIVE)


func _close_archive() -> void:
	if screen == Screen.ARCHIVE:
		_show(archive_return_screen)


func _select_mission(id: String) -> void:
	if screen != Screen.MISSIONS or not CATALOG.MISSIONS.has(id):
		return
	if selected_mission == id:
		return
	selected_mission = id
	var definition: Dictionary = CATALOG.MISSIONS[id]
	mission_description.text = definition.description
	mission_objectives.text = definition.objectives
	mission_preview.show()
	mission_preview.show_mission(definition.scene, definition.get("preview", ""))
	if _mission_view != MissionView.REVEAL:
		_mission_view = MissionView.DETAILS
	_update_mission_page()

func _travel_to_world_mission(id: String) -> void:
	if screen != Screen.MISSIONS or _mission_view != MissionView.WORLD:
		return
	var site: Dictionary = CATALOG.MISSIONS.get(id, {}).get("world_site", {})
	if site.is_empty():
		return
	_menu_audio.play_click()
	_mission_view = MissionView.APPROACH
	_update_mission_page()
	_mission_transition = create_tween()
	mission_world_map.enqueue_approach(_mission_transition, site)
	_mission_transition.tween_callback(func():
		mission_preview.modulate.a = 0.0
		mission_preview.show())
	_mission_transition.tween_property(mission_preview, "modulate:a", 1.0, 0.17)
	_mission_transition.tween_callback(func():
		_mission_view = MissionView.REVEAL
		_select_mission(id))

func _finish_world_mission_reveal() -> void:
	if _mission_view == MissionView.REVEAL:
		_mission_view = MissionView.DETAILS
		_update_mission_page()
		_focus_page(Screen.MISSIONS, mission_start_button)

func _mission_back() -> void:
	if _mission_view == MissionView.WORLD:
		_show(Screen.RACES)
		return
	if _mission_view != MissionView.DETAILS or not mission_world_map.is_approached():
		_show_mission_world()
		return
	_mission_view = MissionView.RETURN
	_update_mission_page()
	_mission_transition = create_tween()
	mission_preview.enqueue_cover(_mission_transition, 0.27)
	_mission_transition.tween_callback(mission_preview.clear_mission)
	_mission_transition.tween_property(mission_preview, "modulate:a", 0.0, 0.16)
	_mission_transition.tween_callback(mission_preview.hide)
	mission_world_map.enqueue_return(_mission_transition)
	_mission_transition.tween_callback(func():
		_mission_transition = null
		_show_mission_world())

func _show_mission_world() -> void:
	if _mission_transition != null and _mission_transition.is_running():
		_mission_transition.kill()
	_mission_transition = null
	selected_mission = ""
	mission_preview.hide()
	mission_preview.modulate.a = 1.0
	mission_preview.clear_mission()
	mission_world_map.cancel_approach()
	_mission_view = MissionView.WORLD
	_update_mission_page()
	if screen == Screen.MISSIONS:
		_focus_page(Screen.MISSIONS, _mission_focus_button())

func _mission_focus_button() -> Button:
	if _mission_view == MissionView.DETAILS:
		return mission_start_button
	var marker := mission_world_map.marker_button("mission_1")
	return marker if marker != null and marker.visible else mission_back_button

func _update_mission_page() -> void:
	var showing_world := _mission_view == MissionView.WORLD
	var showing_details := _mission_view == MissionView.DETAILS
	mission_world_map.set_browsing(showing_world)
	mission_title.visible = showing_world or showing_details
	mission_title.text = CATALOG.MISSIONS[selected_mission].name if showing_details else "Выбор миссии"
	test_map_button.visible = showing_world
	mission_back_button.visible = showing_world or showing_details
	mission_back_button.text = "К карте" if showing_details else "Назад"
	mission_details.visible = showing_details
	mission_start_button.visible = showing_details
	mission_start_button.disabled = not showing_details or not CATALOG.MISSIONS[selected_mission].races.has(selected_race)

func _open_race_selection() -> void:
	if screen != Screen.MAIN: return
	selected_race = ""
	if _mission_view != MissionView.WORLD:
		_show_mission_world()
	_show(Screen.RACES)

func _open_mission_selection() -> void:
	if screen == Screen.RACES and race_buttons.has(selected_race):
		_show(Screen.MISSIONS)

func _select_race(id: String) -> void:
	if screen != Screen.RACES or not race_buttons.has(id): return
	if id == "zombie" and selected_race != id:
		_roll_race_preview_appearances()
	selected_race = id
	get_node("/root/RaceCursor").select_race(id)
	_update_preview()

func _roll_race_preview_appearances() -> void:
	var count := CATALOG.ORDINARY_ART.TURN.size()
	var front := CATALOG.ORDINARY_ART.random_appearance()
	if not _race_preview_appearances.is_empty() and front == _race_preview_appearances[0]:
		front = (front + randi_range(1, count - 1)) % count
	var background: Array[int] = []
	for appearance in range(count):
		if appearance != front:
			background.append(appearance)
	background.shuffle()
	_race_preview_appearances = [front, background[0], background[1]]

func _update_preview() -> void:
	_clear_children(race_preview)
	_clear_children(race_details)
	for race_id in race_buttons:
		race_buttons[race_id].set_pressed_no_signal(race_id == selected_race)
	race_start_button.disabled = not race_buttons.has(selected_race)
	var unlocked: bool = selected_race == "zombie" and (developer_mode or progression.state.initial_unlocked)
	development_button.disabled = race_start_button.disabled or not unlocked
	development_button.tooltip_text = 'Чтобы разблокировать развитие, необходим ресурс "Заражение"' if selected_race == "zombie" and not unlocked else ""
	if race_start_button.disabled:
		return
	var race: Dictionary = CATALOG.RACES[selected_race]
	if race.has("preview"):
		var stage: Control = race.preview.new()
		stage.appearances = _race_preview_appearances
		race_preview.add_child(stage)
		stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var appearance_title := _text(race_preview, "Внешний вид", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	appearance_title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	appearance_title.position.y = 16
	appearance_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var race_title := _text(race_details, race.name, DARK_THEME.TITLE_SIZE, DARK_THEME.HEADING)
	race_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text(race_details, race.description)
	_text(race_details, "Сильные стороны", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	_text(race_details, race.strengths)
	_text(race_details, "Слабые стороны", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	_text(race_details, race.weaknesses)
	_text(race_details, "Как играется", DARK_THEME.SECTION_SIZE, DARK_THEME.HEADING)
	_text(race_details, race.gameplay)

func _build_development_page() -> void:
	development = DEVELOPMENT.new()
	development.race_active = func(): return screen == Screen.DEVELOPMENT and selected_race == "zombie"
	development.exit_requested.connect(func(): _show(Screen.RACES))
	ui.add_child(development)
	development.back_button.pressed.connect(_menu_audio.play_click)
	development.apply_button.pressed.connect(_menu_audio.play_click)
	development.leave_dialog.get_ok_button().pressed.connect(_menu_audio.play_click)
	development.leave_dialog.get_cancel_button().pressed.connect(_menu_audio.play_click)
	development.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pages[Screen.DEVELOPMENT] = development


func _open_development() -> void:
	if screen != Screen.RACES or selected_race != "zombie" or development_button.disabled:
		return
	_show(Screen.DEVELOPMENT)
	development.open(progression, settings.keys, developer_mode, settings.camera_speed)


func _toggle_developer_mode() -> void:
	developer_mode = not developer_mode
	_update_developer_button()
	if is_instance_valid(mission):
		mission.set_developer_mode(developer_mode)

func _update_developer_button() -> void:
	developer_button.tooltip_text = "Выключить режим разработчика" if developer_mode else "Включить режим разработчика"
	developer_button.add_theme_color_override("font_color",
		DARK_THEME.HEADING if developer_mode else DARK_THEME.MUTED)
	if developer_mode:
		developer_button.add_theme_stylebox_override("normal",
			developer_button.get_theme_stylebox("pressed"))
	else:
		developer_button.remove_theme_stylebox_override("normal")

func _start_selected_mission() -> void:
	if screen == Screen.MISSIONS and _mission_view == MissionView.DETAILS:
		_start_mission()

func _start_mission() -> void:
	if is_instance_valid(mission) or not CATALOG.MISSIONS.has(selected_mission): return
	if not CATALOG.MISSIONS[selected_mission].races.has(selected_race): return
	# Single loading point for all mission scenes. Current content supports Zombie.
	var packed := load(CATALOG.MISSIONS[selected_mission].scene) as PackedScene
	if packed == null: return
	mission = packed.instantiate()
	mission.set_meta("developer_mode", developer_mode)
	mission.process_mode = Node.PROCESS_MODE_PAUSABLE
	mission.set_meta("race_id", selected_race)
	if CATALOG.MISSIONS[selected_mission].get("zombie_progression", false):
		mission.configure_progression(progression)
	if CATALOG.MISSIONS[selected_mission].get("unit_archive", false):
		mission.resident_discovered.connect(progression.discover_human)
	mission.mission_finished.connect(_on_mission_finished)
	mission.pause_requested.connect(_pause)
	add_child(mission)
	mission.get_node("Camera2D").move_speed = settings.camera_speed
	get_tree().paused = false
	_show(Screen.GAMEPLAY)

func _pause() -> void:
	if screen != Screen.GAMEPLAY or not is_instance_valid(mission):
		return
	mission.cancel_selection()
	mission.cancel_order_preview()
	mission.set_menu_paused(true)
	leave_text.text = "Текущая попытка будет потеряна. Результат миссии не будет записан."
	if mission.mission_build != null:
		leave_text.text = "Текущая попытка завершится. Заработанный Вирус сохранится."
	_show(Screen.PAUSE)

func _resume() -> void:
	if is_instance_valid(mission):
		mission.get_node("Camera2D").move_speed = settings.camera_speed
		mission.mission_hud.refresh_metaprogression()
		mission.mission_hud.refresh_command_hotkeys()
		mission.set_menu_paused(false)
	_show(Screen.GAMEPLAY)

func _restart_mission() -> void:
	if screen != Screen.PAUSE: return
	_dispose_mission()
	_start_mission()

func _finish_mission() -> void:
	if screen == Screen.PAUSE and is_instance_valid(mission) and mission.can_finish_mission():
		mission.finish_mission()

func _leave_mission() -> void:
	if screen != Screen.CONFIRM_LEAVE: return
	var show_summary: bool = mission.mission_build != null
	if show_summary:
		attempt_text.text = _virus_summary()
	_dispose_mission()
	_show(Screen.ATTEMPT_SUMMARY if show_summary else Screen.MAIN)


func _virus_summary() -> String:
	progression.flush()
	var summary := "Вирус за попытку: %d\nВсего Вируса: %d" % [
		mission.mission_build.virus_earned, progression.state.virus]
	if progression.save_error != OK:
		summary += "\nНе удалось записать профиль развития"
	if mission.mission_build.revealed_development:
		summary += "\nОткрыты улучшения зомби на экране «Развитие»"
	return summary

func _dispose_mission() -> void:
	progression.flush()
	if is_instance_valid(mission):
		mission.process_mode = Node.PROCESS_MODE_DISABLED
		remove_child(mission)
		mission.queue_free()
	mission = null
	get_tree().paused = false

func _on_mission_finished(outcome: String, summary: Dictionary) -> void:
	if outcome != "victory" or screen not in [Screen.GAMEPLAY, Screen.PAUSE, Screen.CONFIRM_LEAVE]: return
	mission.cancel_selection()
	mission.cancel_order_preview()
	mission.cancel_hunger_targeting()
	mission.set_menu_paused(true)
	mission.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().paused = false
	result_text.text = "Победа — %s\nЖителей: %d\nЗаражено: %d\nУбито: %d" % [
		CATALOG.MISSIONS[selected_mission].name, summary.total, summary.infected, summary.killed]
	if mission.mission_build != null:
		result_text.text += "\n" + _virus_summary()
	_show(Screen.RESULTS)

func _exit_tree() -> void:
	if progression != null:
		progression.flush()
	get_tree().paused = false
