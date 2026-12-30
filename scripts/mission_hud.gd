extends Control

enum InfectionFillStage { TRACKING, TOPPING_OFF, DRAINING }

const INFECTION_ORB = preload("res://scripts/infection_orb.gdshader")
const INFECTION_ORB_ART = preload("res://assets/ui/zombie_style/infection_orb.png")
const INFECTION_ORB_SLUDGE = preload("res://assets/ui/zombie_style/infection_orb_sludge.png")
const DARK_THEME = preload("res://scripts/dark_fantasy_theme.gd")
const ZOMBIE_THEME = preload("res://scripts/zombie_mission_hud_theme.gd")
const CATALOG = preload("res://scripts/mission_catalog.gd")
const AUDIO_DEBUG = preload("res://scripts/audio/audio_debug_panel.gd")
const SETTINGS = preload("res://scripts/game_settings.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const HINTS = preload("res://scripts/zombie_perk_hints.gd")
const PERK_TOOLTIP = preload("res://scripts/perk_tooltip.gd")
const ZOMBIE = preload("res://scripts/zombie.gd")
const INFECTION_ORB_SIZE := 92.0
const ZOMBIE_HUD_BOTTOM_MARGIN := 14.0
const HOTBAR_ORB_GAP := 138.0

var mission: Node2D
var _zombie_skin := false
var objective_label: Label
var victory_notice: CenterContainer
var alert_label: Label
var monster_button: Button
var monster_count: Label
var _monster_roster: VBoxContainer
var _monster_rows: Dictionary[String, Label] = {}
var building_button: Button
var global_cancel_button: Button
var _command_buttons: Dictionary[String, Button] = {}
var assault_status: Label
var infection_button: Button
var infection_orb_material: ShaderMaterial
var infection_charges: Label
var _infection_key: Label
var _infection_recovery_progress := 0
var _infection_fill := 0.0
var _infection_fill_velocity := 0.0
var _infection_fill_stage := InfectionFillStage.TRACKING
var _infection_full_hold := 0.0
var virus_label: Label
var hotbar: PanelContainer
var abilities_placeholder: PanelContainer
var ability_slots: Array[Button] = []
var perk_tooltip: PERK_TOOLTIP
var _ability_hints: Dictionary[Button, Dictionary] = {}
var hunger_slot_key: Label
var hunger_slot_uses: Label
var ability_keys: Dictionary[int, Label] = {}
var ability_uses: Dictionary[int, Label] = {}
var _refresh_elapsed := 0.0
var _blocks: Array[Control] = []
var developer_button: Button
var developer_panel: PanelContainer
var developer_tool_label: Label
var developer_ability_popup: PopupMenu
var developer_vision_toggle: CheckButton
var developer_process_bars_toggle: CheckButton
var developer_audio_panel: AUDIO_DEBUG
var _armament_panel: PanelContainer
var _armament_summary: Label
var _armament_detail: Label
var _armament_inspected: WeakRef


func _ready() -> void:
	mission = get_parent().get_parent() as Node2D
	_zombie_skin = mission.dark_fantasy_hud and mission.get_meta("race_id", "") == "zombie"
	if _zombie_skin:
		theme = ZOMBIE_THEME.build()
	elif mission.dark_fantasy_hud:
		theme = DARK_THEME.build(DARK_THEME.COMPACT_SIZE, 4)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	refresh_command_hotkeys()
	_build_developer_tools()
	if mission.mission_build != null:
		perk_tooltip = PERK_TOOLTIP.new()
		perk_tooltip.z_index = 2
		add_child(perk_tooltip)
	mission.get_node("VillageAlert").level_changed.connect(func(_previous: int, _current: int): _refresh_alert())
	refresh_metaprogression()
	_refresh()
	if mission.can_finish_mission():
		show_victory_notice()


func _panel(left: float, top: float, right: float, bottom: float, panel: PanelContainer = null) -> PanelContainer:
	if panel == null:
		panel = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.anchor_left = left
	panel.anchor_top = top
	panel.anchor_right = right
	panel.anchor_bottom = bottom
	panel.offset_left = 8
	panel.offset_top = 8
	panel.offset_right = -8
	panel.offset_bottom = -8
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	if not _zombie_skin:
		var style: StyleBoxFlat
		if mission.dark_fantasy_hud:
			style = DARK_THEME.surface(Color("100c10e6"), DARK_THEME.EDGE, 8)
		else:
			style = StyleBoxFlat.new()
			style.bg_color = Color(0.07, 0.11, 0.10, 0.85)
			style.set_corner_radius_all(7)
			style.set_content_margin_all(8)
		panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	_blocks.append(panel)
	return panel


func _fit_top_panel(panel: PanelContainer, height: float) -> void:
	panel.anchor_bottom = 0.0
	panel.offset_top = 16
	panel.offset_bottom = panel.offset_top + height


func _fit_bottom_panel(panel: PanelContainer) -> void:
	if _zombie_skin:
		panel.offset_bottom = -ZOMBIE_HUD_BOTTOM_MARGIN
	panel.anchor_top = 1.0
	panel.offset_top = panel.offset_bottom
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _label(parent: Node, value: String, size := DARK_THEME.COMPACT_SIZE) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _build() -> void:
	var objective := _panel(0.0, 0.0, 0.20, 0.13)
	objective_label = _label(objective, "")

	var alert := _panel(0.32, 0.0, 0.68 if _zombie_skin else 0.73, 0.065)
	alert_label = _label(alert, "")
	alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _zombie_skin:
		alert_label.add_theme_color_override("font_color", DARK_THEME.HEADING)
		objective.offset_left = 14
		ZOMBIE_THEME.apply_frame(objective, ZOMBIE_THEME.Frame.GOAL)
		ZOMBIE_THEME.apply_frame(alert, ZOMBIE_THEME.Frame.VILLAGE)
		_fit_top_panel(objective, 0)
		_fit_top_panel(alert, 32)
	if mission.manual_victory_finish:
		_build_victory_notice()

	var pause_edge := 0.895 if _zombie_skin else 0.91
	var gear := _panel(pause_edge, 0.0, 1.0, 0.075)
	var pause_button := Button.new()
	pause_button.text = "⚙ Пауза"
	pause_button.tooltip_text = "Открыть меню паузы"
	pause_button.pressed.connect(func(): mission.pause_requested.emit())
	gear.add_child(pause_button)
	if _zombie_skin:
		gear.offset_right = -14
		ZOMBIE_THEME.apply_frame(gear, ZOMBIE_THEME.Frame.PAUSE)
		ZOMBIE_THEME.style_pause_button(pause_button)
		_fit_top_panel(gear, 35)
	if mission.mission_build != null:
		var virus := _panel(0.74, 0.0, pause_edge, 0.075)
		virus_label = _label(virus, "")
		virus_label.mouse_filter = Control.MOUSE_FILTER_PASS
		if _zombie_skin:
			ZOMBIE_THEME.apply_frame(virus, ZOMBIE_THEME.Frame.VIRUS)
			_fit_top_panel(virus, 35)

	var army := _panel(0.0, 0.86, 0.18, 1.0)
	var army_box := VBoxContainer.new()
	army.add_child(army_box)
	if mission.horde_commands != null and mission.monster_roster_enabled:
		_fit_bottom_panel(army)
		_monster_roster = army_box
		monster_count = _label(army_box, "Монстры: 0", DARK_THEME.BODY_SIZE)
		if _zombie_skin:
			army.offset_left = 14
			army_box.add_theme_constant_override("separation", 4)
			monster_count.autowrap_mode = TextServer.AUTOWRAP_OFF
			monster_count.add_theme_color_override("font_color", DARK_THEME.HEADING)
			ZOMBIE_THEME.apply_roster_frame(army, monster_count)
	else:
		_label(army_box, "Монстры", DARK_THEME.BODY_SIZE)
		if mission.horde_commands != null:
			monster_count = _label(army_box, "Зомби × 0")
		else:
			monster_button = Button.new()
			monster_button.text = "Зомби × 0"
			monster_button.tooltip_text = "Выбрать всех доступных зомби"
			monster_button.pressed.connect(_select_all_zombies)
			army_box.add_child(monster_button)

	if mission.zombie_infection != null:
		_build_infection()
	if mission.mission_build == null:
		abilities_placeholder = _panel(0.32, 0.90, 0.73, 1.0)
		_label(abilities_placeholder, "Способности")
		if _zombie_skin:
			_fit_bottom_panel(abilities_placeholder)
	_build_hotbar()
	var command_top := 0.77 if mission.horde_commands != null else 0.88
	var commands := _panel(0.80, command_top, 1.0, 1.0)
	if _zombie_skin:
		_fit_bottom_panel(commands)
		commands.offset_right = -14
		ZOMBIE_THEME.apply_frame(commands, ZOMBIE_THEME.Frame.COMMANDS)
	var orders := VBoxContainer.new()
	commands.add_child(orders)
	var command_title := _label(orders, "Команды монстрам", DARK_THEME.BODY_SIZE)
	if _zombie_skin:
		command_title.add_theme_color_override("font_color", DARK_THEME.HEADING)
	building_button = _add_command_button(orders, SETTINGS.BUILDING_ASSAULT, mission.toggle_building_order)
	building_button.tooltip_text = "Выберите зомби, затем укажите здание на карте"
	if mission.horde_commands != null:
		building_button.toggle_mode = true
		building_button.tooltip_text = "Удерживайте ПКМ на здании и отпустите для штурма.\nЛКМ при удержании отменяет подготовку, в остальное время — режим."
		global_cancel_button = _add_command_button(orders, SETTINGS.CANCEL_HORDE_ORDER, mission.cancel_global_order)
		global_cancel_button.tooltip_text = "Отменить подготовку. Если подготовка не идёт, отменить общий приказ орде."
	assault_status = _label(orders, "", DARK_THEME.HINT_SIZE)
	if _zombie_skin:
		assault_status.add_theme_color_override("font_color", DARK_THEME.MUTED)


func _add_command_button(orders: VBoxContainer, action: String, callback: Callable) -> Button:
	var definition: Dictionary = SETTINGS.MONSTER_COMMANDS[action]
	var button := Button.new()
	button.text = definition.title
	button.pressed.connect(callback)
	orders.add_child(button)
	if mission.monster_command_hotkeys and mission.horde_commands != null:
		if not InputMap.has_action(action):
			SETTINGS.apply_key(action, definition.key)
		_command_buttons[action] = button
	return button


func refresh_command_hotkeys() -> void:
	for action in _command_buttons:
		_command_buttons[action].text = _command_caption(action)


func _command_caption(action: String) -> String:
	var title: String = SETTINGS.MONSTER_COMMANDS[action].title
	if action == SETTINGS.CANCEL_HORDE_ORDER and mission.preparing_order():
		title = "Отменить подготовку"
	var key := _binding_label(action, "") if _command_buttons.has(action) else ""
	return title if key.is_empty() else "%s  [%s]" % [title, key]


func handle_command_hotkey(event: InputEventKey) -> bool:
	for action in _command_buttons:
		var button := _command_buttons[action]
		var allow_shift := action == SETTINGS.CANCEL_HORDE_ORDER and event.shift_pressed \
			and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed)
		if not button.disabled and event.is_action_pressed(action, false, not allow_shift):
			button.pressed.emit()
			return true
	return false


func _build_victory_notice() -> void:
	victory_notice = CenterContainer.new()
	victory_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(victory_notice)
	victory_notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	victory_notice.offset_top = 64
	victory_notice.offset_bottom = 64
	victory_notice.hide()
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _zombie_skin:
		panel.add_theme_stylebox_override("panel", DARK_THEME.surface(Color("100c10ed"), DARK_THEME.ACCENT, 14, 8))
	victory_notice.add_child(panel)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(text)
	var title := _label(text, "Победа! Цель миссии выполнена", DARK_THEME.SECTION_SIZE)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not _zombie_skin:
		title.add_theme_color_override("font_color", DARK_THEME.HEADING)
	var hint := _label(text, "Завершить миссию можно в меню паузы", DARK_THEME.HINT_SIZE)
	if _zombie_skin:
		hint.add_theme_color_override("font_color", DARK_THEME.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func show_victory_notice() -> void:
	_refresh_objective()
	victory_notice.show()
	var fade := create_tween()
	fade.tween_interval(4.0)
	fade.tween_property(victory_notice, "modulate:a", 0.0, 0.4)
	fade.tween_callback(victory_notice.hide)


func _build_hotbar() -> void:
	hotbar = _panel(0.245 if _zombie_skin else 0.32, 0.90, 0.755 if _zombie_skin else 0.79, 1.0)
	var bar := HBoxContainer.new()
	var right_bar: HBoxContainer
	if _zombie_skin:
		_fit_bottom_panel(hotbar)
		ZOMBIE_THEME.apply_hotbar_frame(hotbar)
		# Only the slot banks and the separate orb button capture map input.
		_blocks.erase(hotbar)
		hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var layout := HBoxContainer.new()
		layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_theme_constant_override("separation", 0)
		hotbar.add_child(layout)
		right_bar = HBoxContainer.new()
		var gap := Control.new()
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gap.custom_minimum_size.x = HOTBAR_ORB_GAP
		for child: Control in [bar, gap, right_bar]:
			layout.add_child(child)
		for bank: HBoxContainer in [bar, right_bar]:
			bank.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bank.mouse_filter = Control.MOUSE_FILTER_STOP
			_blocks.append(bank)
	else:
		hotbar.add_child(bar)
	for index in PROGRESSION.SLOT_COUNT:
		var slot := Button.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.custom_minimum_size.y = 32 if _zombie_skin else 36
		slot.add_theme_font_size_override("font_size", DARK_THEME.KEY_SIZE)
		slot.focus_mode = Control.FOCUS_NONE
		slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.expand_icon = true
		slot.add_theme_constant_override("icon_max_width", 28)
		slot.toggle_mode = true
		slot.pressed.connect(func():
			mission.toggle_racial_targeting(mission.ability_runtime().build.slots[index]))
		ability_slots.append(slot)
		var key_parent: Control = slot
		if _zombie_skin:
			var column := VBoxContainer.new()
			column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			column.add_theme_constant_override("separation", 1)
			var bank := bar if index < PROGRESSION.SLOT_COUNT / 2.0 else right_bar
			bank.add_child(column)
			column.add_child(slot)
			key_parent = column
		else:
			bar.add_child(slot)
		var key_label := _label(key_parent, "", DARK_THEME.KEY_SIZE)
		if _zombie_skin:
			key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		else:
			key_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			key_label.offset_left = 4
			key_label.offset_right = -4
		key_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		key_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var uses_label := _label(slot, "", DARK_THEME.KEY_SIZE)
		uses_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		uses_label.offset_right = -4
		uses_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		uses_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		ability_keys[index] = key_label
		ability_uses[index] = uses_label


func refresh_metaprogression() -> void:
	var infection_key := _binding_label("race_ability", "F")
	if perk_tooltip and infection_button:
		if _ability_hints.get(infection_button, {}).get("key") != infection_key:
			var ability = mission.zombie_infection
			_ability_hints[infection_button] = HINTS.core(infection_key, ability.initial_charges, ability.incubation_seconds)
		infection_button.tooltip_text = ""
	if _infection_key != null:
		_infection_key.text = infection_key
		var keycap := _infection_key.get_parent() as PanelContainer
		keycap.custom_minimum_size.x = clampf(18.0 + 6.0 * infection_key.length(), 24.0, 44.0)
		if not perk_tooltip:
			infection_button.tooltip_text = "Инфицирование · %s\nЛКМ по жителю или зданию · ПКМ отменяет наведение" % infection_key
	if virus_label != null:
		virus_label.text = "Вирус: %d" % mission.progression.state.virus
		virus_label.tooltip_text = "Ошибка сохранения профиля" if mission.progression.save_error != OK else ""
	var runtime = mission.ability_runtime()
	hotbar.visible = runtime != null
	if abilities_placeholder != null:
		abilities_placeholder.visible = runtime == null
	hunger_slot_key = null
	hunger_slot_uses = null
	if runtime == null:
		return
	for index in ability_slots.size():
		var slot := ability_slots[index]
		var key := _binding_label("ability_slot_%d" % (index + 1), str((index + 1) % 10))
		var ability: String = runtime.build.slots[index]
		if ability.is_empty():
			_ability_hints.erase(slot)
			slot.text = "" if _zombie_skin else key
			slot.icon = null
			slot.disabled = true
			slot.tooltip_text = ""
			slot.set_pressed_no_signal(false)
			ability_keys[index].text = key if _zombie_skin else ""
			ability_uses[index].text = ""
			continue
		slot.text = ""
		var definition: Dictionary = PROGRESSION.NODES[ability]
		slot.icon = definition.icon
		ability_keys[index].text = key
		var uses: int = runtime.uses_for(ability)
		ability_uses[index].text = str(uses)
		slot.disabled = uses == 0
		var rank: int = runtime.abilities[ability].rank
		if perk_tooltip:
			var cached: Dictionary = _ability_hints.get(slot, {})
			if cached.get("icon") != definition.icon or cached.get("level") != rank or cached.get("key") != key:
				_ability_hints[slot] = HINTS.ability(ability, rank, key)
		else:
			slot.tooltip_text = "%s · ур. %d · %s\n%s" % [definition.title, rank, key, PROGRESSION.effect_text(ability, rank)]
		slot.set_pressed_no_signal(runtime.targeting and runtime.active_ability == ability)
		if ability == PROGRESSION.HUNGER:
			hunger_slot_key = ability_keys[index]
			hunger_slot_uses = ability_uses[index]


func _binding_label(action: String, fallback: String) -> String:
	if InputMap.has_action(action):
		var events := InputMap.action_get_events(action)
		if not events.is_empty() and events[0] is InputEventKey:
			return OS.get_keycode_string(events[0].physical_keycode)
	return fallback


func _build_infection() -> void:
	infection_button = Button.new()
	infection_button.focus_mode = Control.FOCUS_NONE
	infection_button.name = "InfectionButton"
	infection_button.toggle_mode = true
	var center := 0.5 if _zombie_skin else 0.25
	infection_button.anchor_left = center
	infection_button.anchor_right = center
	infection_button.anchor_top = 1.0
	infection_button.anchor_bottom = 1.0
	infection_button.offset_left = -INFECTION_ORB_SIZE * 0.5
	infection_button.offset_right = INFECTION_ORB_SIZE * 0.5
	infection_button.offset_top = -122
	infection_button.offset_bottom = -8
	if _zombie_skin:
		infection_button.offset_top = -(ZOMBIE_HUD_BOTTOM_MARGIN
			+ ZOMBIE_THEME.ORB_CENTER_FROM_HOTBAR_BOTTOM + INFECTION_ORB_SIZE * 0.5)
		infection_button.offset_bottom = -ZOMBIE_HUD_BOTTOM_MARGIN + 4.0
	infection_button.tooltip_text = "Инфицирование\nЛКМ по жителю или зданию · ПКМ отменяет наведение"
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		infection_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	add_child(infection_button)
	_blocks.append(infection_button)

	var orb := TextureRect.new()
	orb.texture = INFECTION_ORB_ART
	orb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	orb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	orb.size = Vector2.ONE * INFECTION_ORB_SIZE
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	infection_orb_material = ShaderMaterial.new()
	infection_orb_material.shader = INFECTION_ORB
	infection_orb_material.set_shader_parameter("sludge_texture", INFECTION_ORB_SLUDGE)
	infection_orb_material.set_shader_parameter("fill_level", _infection_fill)
	infection_orb_material.set_shader_parameter("rooted_frame", _zombie_skin)
	orb.material = infection_orb_material
	infection_button.add_child(orb)
	infection_charges = _label(infection_button, "")
	infection_charges.position.y = INFECTION_ORB_SIZE - 1
	infection_charges.size.x = INFECTION_ORB_SIZE
	infection_charges.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	infection_charges.add_theme_color_override("font_color", Color("e3efcd"))
	infection_charges.add_theme_color_override("font_outline_color", Color("142417"))
	infection_charges.add_theme_constant_override("outline_size", 6)
	if _zombie_skin:
		# The hotbar artwork covers the orb's outer glass edge but sits below both labels.
		infection_charges.position.x = -3
		infection_charges.z_index = 1
		var keycap := PanelContainer.new()
		keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		keycap.position = Vector2(57, INFECTION_ORB_SIZE)
		keycap.z_index = 1
		keycap.add_theme_stylebox_override("panel", ZOMBIE_THEME.keycap())
		infection_button.add_child(keycap)
		_infection_key = _label(keycap, "", DARK_THEME.KEY_SIZE)
		_infection_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_infection_key.autowrap_mode = TextServer.AUTOWRAP_OFF
		_infection_key.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	infection_button.pressed.connect(mission.toggle_infection_targeting)
	infection_button.mouse_entered.connect(_refresh_infection_highlight)
	infection_button.mouse_exited.connect(_refresh_infection_highlight)
	infection_button.focus_entered.connect(_refresh_infection_highlight)
	infection_button.focus_exited.connect(_refresh_infection_highlight)
	refresh_infection()


func _refresh_infection_highlight() -> void:
	infection_orb_material.set_shader_parameter("highlighted",
		infection_button.has_focus() or infection_button.is_hovered())


func refresh_infection() -> void:
	if infection_button == null:
		return
	var ability = mission.zombie_infection
	var progress: int = ability.recovery_progress
	if progress < _infection_recovery_progress:
		_infection_fill_stage = InfectionFillStage.TOPPING_OFF
		_infection_full_hold = 0.42
	_infection_recovery_progress = progress
	infection_charges.text = str(ability.charges)
	infection_button.disabled = ability.charges == 0
	infection_button.set_pressed_no_signal(ability.targeting)
	infection_orb_material.set_shader_parameter("available", not infection_button.disabled)
	infection_orb_material.set_shader_parameter("targeting", ability.targeting)


func _animate_infection_fill(delta: float) -> void:
	var target: float = float(_infection_recovery_progress) / mission.ZOMBIE_INFECTION.KILLS_PER_CHARGE
	if _infection_fill_stage == InfectionFillStage.TOPPING_OFF:
		target = 1.0
		if _infection_fill == 1.0:
			_infection_full_hold -= delta
			if _infection_full_hold <= 0.0:
				_infection_fill_stage = InfectionFillStage.DRAINING
			return
	elif _infection_fill_stage == InfectionFillStage.DRAINING:
		target = 0.0

	if _infection_fill == target and _infection_fill_velocity == 0.0:
		return
	# Critical damping keeps the surface moving smoothly when kills change its destination.
	var response := 5.7 if _infection_fill_stage == InfectionFillStage.DRAINING else 4.6
	var displacement := _infection_fill - target
	var tangent := _infection_fill_velocity + response * displacement
	var decay := exp(-response * delta)
	_infection_fill = target + (displacement + tangent * delta) * decay
	_infection_fill_velocity = (_infection_fill_velocity - response * tangent * delta) * decay
	if absf(_infection_fill - target) <= 0.003 and absf(_infection_fill_velocity) <= 0.018:
		_infection_fill = target
		_infection_fill_velocity = 0.0
		if _infection_fill_stage == InfectionFillStage.DRAINING:
			_infection_fill_stage = InfectionFillStage.TRACKING
	infection_orb_material.set_shader_parameter("fill_level", clampf(_infection_fill, 0.0, 1.0))


func _build_developer_tools() -> void:
	developer_button = Button.new()
	developer_button.text = "Инструменты"
	developer_button.anchor_left = 1.0
	developer_button.anchor_right = 1.0
	developer_button.offset_left = -160
	developer_button.offset_right = -8
	developer_button.offset_top = 70
	developer_button.offset_bottom = 105
	developer_button.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(developer_button)
	_blocks.append(developer_button)
	developer_panel = _panel(0.76, 0.0, 1.0, 0.0)
	developer_panel.offset_top = 115
	developer_panel.offset_bottom = 115
	developer_panel.visible = false
	var box := VBoxContainer.new()
	developer_panel.add_child(box)
	_label(box, "Режим разработки", 17)
	for race_id in CATALOG.RACES:
		var race: Dictionary = CATALOG.RACES[race_id]
		_add_spawn_menu(box, race.name, race.unit_types)
	developer_tool_label = _label(box, "Выберите инструмент", 13)
	var stop := Button.new()
	stop.text = "Отменить создание"
	stop.pressed.connect(func(): _choose_developer_tool(""))
	box.add_child(stop)
	_add_ability_menu(box)
	var refill := Button.new()
	refill.text = "Восстановить заряды"
	refill.pressed.connect(mission.developer_restore_charges)
	box.add_child(refill)
	developer_vision_toggle = CheckButton.new()
	developer_vision_toggle.text = "Показать обзор юнитов"
	developer_vision_toggle.visible = mission.get_meta("directional_unit_vision", false)
	developer_vision_toggle.toggled.connect(mission.set_developer_vision)
	box.add_child(developer_vision_toggle)
	developer_process_bars_toggle = CheckButton.new()
	developer_process_bars_toggle.text = "Полосы процессов"
	developer_process_bars_toggle.visible = mission.get_meta(&"developer_process_bars", false)
	developer_process_bars_toggle.toggled.connect(mission.set_developer_process_bars)
	box.add_child(developer_process_bars_toggle)
	_label(box, "Этап оповещения", 14)
	var alert: Node = mission.get_node("VillageAlert")
	var stages := OptionButton.new()
	for index in alert.LEVEL_LABELS.size():
		if index < alert.Level.LAST_STAND or mission.has_node("LastStand"):
			stages.add_item(alert.LEVEL_LABELS[index])
	if mission.has_node("LastStand"):
		stages.set_item_disabled(alert.Level.LAST_STAND, alert.level != alert.Level.LAST_STAND)
	stages.select(alert.level)
	stages.item_selected.connect(func(index: int):
		if mission.developer_mode:
			alert.set_debug_level(index))
	alert.level_changed.connect(func(_previous: int, current: int):
		stages.select(current)
		if current == alert.Level.LAST_STAND: stages.set_item_disabled(current, false))
	box.add_child(stages)
	if mission.civilian_weapons_valid:
		_build_armament_diagnostics(box)
	if mission.mission_audio != null:
		var audio_button := Button.new()
		audio_button.text = "Диагностика звука"
		box.add_child(audio_button)
		developer_audio_panel = AUDIO_DEBUG.new()
		_panel(0.35, 0.0, 0.75, 0.0, developer_audio_panel)
		developer_audio_panel.offset_top = 115
		developer_audio_panel.offset_bottom = 115
		developer_audio_panel.hide()
		developer_audio_panel.configure(mission.mission_audio, alert)
		audio_button.pressed.connect(func():
			developer_audio_panel.visible = not developer_audio_panel.visible
			if developer_audio_panel.visible and is_instance_valid(_armament_panel): _armament_panel.hide())
	developer_button.pressed.connect(func():
		developer_panel.visible = not developer_panel.visible
		if not developer_panel.visible:
			developer_ability_popup.hide()
			close_audio_debug()
			if is_instance_valid(_armament_panel): _armament_panel.hide()
			_choose_developer_tool(""))


func _build_armament_diagnostics(tools: VBoxContainer) -> void:
	var button := Button.new()
	button.text = "Вооружение гражданских"
	tools.add_child(button)
	_armament_panel = _panel(0.41, 0.0, 0.75, 0.0)
	_armament_panel.offset_top = 115
	_armament_panel.offset_bottom = 115
	_armament_panel.hide()
	var content := VBoxContainer.new()
	_armament_panel.add_child(content)
	_label(content, "Вооружение гражданских", 17)
	_armament_summary = _label(content, "", 13)
	_label(content, "Наведите курсор на жителя для осмотра.", 13)
	_armament_detail = _label(content, "", 13)
	for child in content.get_children():
		if child is Label:
			child.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.pressed.connect(func():
		_armament_panel.visible = not _armament_panel.visible
		if _armament_panel.visible:
			close_audio_debug()
			_refresh_armament_diagnostics())


func civilian_armament_snapshot() -> Dictionary:
	var snapshot := {"living": 0, "armed": 0, "melee": 0, "ranged": 0, "weapons": {}}
	if not mission.civilian_weapons_valid:
		return snapshot
	for id in mission.civilian_weapon_catalog.weapons:
		snapshot.weapons[id] = 0
	for resident in mission.villagers:
		if not _living_civilian(resident):
			continue
		snapshot.living += 1
		if resident.escort.armed:
			snapshot.armed += 1
			snapshot.weapons[resident.escort.weapon] += 1
			if resident.has_civilian_ranged_weapon():
				snapshot.ranged += 1
			else:
				snapshot.melee += 1
	return snapshot


func _living_civilian(resident: Variant) -> bool:
	return (is_instance_valid(resident) and not resident.is_queued_for_deletion()
		and resident.is_alive() and resident.escort != null
		and resident.escort.role() in ["peasant", "artisan"])


func _refresh_armament_diagnostics() -> void:
	var snapshot := civilian_armament_snapshot()
	var unarmed: int = snapshot.living - snapshot.armed
	var percent := 100.0 / float(snapshot.living) if snapshot.living > 0 else 0.0
	var lines := PackedStringArray([
		"Живые %d · вооружены %d (%.1f%%) · без оружия %d (%.1f%%)" %
			[snapshot.living, snapshot.armed, snapshot.armed * percent, unarmed, unarmed * percent],
		"Ближний бой %d · дальний бой %d" % [snapshot.melee, snapshot.ranged],
	])
	for id in snapshot.weapons:
		lines.append("%s — %d" % [mission.civilian_weapon_catalog.weapons[id].label, snapshot.weapons[id]])
	_armament_summary.text = "\n".join(lines)
	if not is_pointer_over_ui(get_viewport().get_mouse_position()):
		var point: Vector2 = mission.get_global_mouse_position()
		for resident in mission.villagers:
			if (_living_civilian(resident) and resident.contains_visual_point(point)
				and (not is_instance_valid(resident.interior_building) or resident.interior_building._roof_target == 0.0)):
				_armament_inspected = weakref(resident)
				break
	var selected: Variant = _armament_inspected.get_ref() if _armament_inspected != null else null
	_armament_detail.text = _civilian_armament_details(selected) if _living_civilian(selected) else "Житель не выбран"


func _civilian_armament_details(resident: Node2D) -> String:
	var profile: Dictionary = resident.escort.weapon_profile
	var category := "Дальний бой" if resident.has_civilian_ranged_weapon() else "Ближний бой"
	var state: String = "%s · %s" % [profile.label, category] if resident.escort.armed else "Без оружия"
	var source: String = mission.civilian_weapon_catalog.SOURCES[resident.escort.weapon_source]
	var lines := PackedStringArray([
		"№%d · Люди · %s" % [resident.get_instance_id(), CATALOG.HUMAN_TYPES[resident.escort.role()]],
		"%s · %s" % [state, source],
		"Здоровье %.1f / %.1f" % [resident.current_health, resident.max_health],
		"Ближний бой · %.2f урона · %.3f с · %.2f ед." % [resident.attack_damage, resident.attack_interval, resident.melee_reach()],
	])
	if resident.has_civilian_ranged_weapon():
		lines.append("Дальний бой · %.1f урона · %.2f с · %.1f ед." %
			[resident.defense_ranged_damage, resident.defense_ranged_interval, resident.defense_weapon_range])
		lines.append("Точность прицеливания %.0f%%" % ((1.0 - profile.error) * 100.0))
	return "\n".join(lines)


func _developer_menu(parent: VBoxContainer, title: String) -> PopupMenu:
	var button := MenuButton.new()
	button.text = title
	button.flat = false
	parent.add_child(button)
	return button.get_popup()


func _add_spawn_menu(parent: VBoxContainer, title: String, types: Dictionary) -> void:
	var popup := _developer_menu(parent, title)
	var ids := types.keys()
	for id in ids:
		popup.add_item(types[id])
	popup.id_pressed.connect(func(index: int): _choose_developer_tool(ids[index]))


func _add_ability_menu(parent: VBoxContainer) -> void:
	var races := _developer_menu(parent, "Добавить способность")
	var race_ids: Array[String] = []
	for race in CATALOG.RACES:
		if not CATALOG.RACES[race].active_perks.is_empty():
			races.add_item(CATALOG.RACES[race].name)
			race_ids.append(race)
	developer_ability_popup = PopupMenu.new()
	races.get_parent().add_child(developer_ability_popup)
	races.id_pressed.connect(func(index: int):
		_show_developer_abilities.call_deferred(race_ids[index], races.position))
	developer_ability_popup.id_pressed.connect(_select_developer_ability)


func _show_developer_abilities(race: String, popup_position: Vector2i) -> void:
	if not developer_panel.visible:
		return
	var popup := developer_ability_popup
	popup.clear()
	for id: String in mission.developer_abilities(race):
		var definition: Dictionary = PROGRESSION.NODES[id]
		popup.add_icon_item(definition.icon, definition.title)
		var index := popup.item_count - 1
		popup.set_item_icon_max_width(index, 24)
		popup.set_item_metadata(index, [race, id])
	popup.popup(Rect2i(popup_position, popup.get_contents_minimum_size()))


func _select_developer_ability(index: int) -> void:
	var item: Array = developer_ability_popup.get_item_metadata(index)
	var id: String = item[1]
	if mission.developer_add_ability(item[0], id):
		_choose_developer_tool("")
		developer_tool_label.text = "Добавлено: %s" % PROGRESSION.NODES[id].title
	elif mission.ability_runtime() != null and id in mission.ability_runtime().build.slots:
		developer_tool_label.text = "Способность уже на панели"
	else:
		developer_tool_label.text = "Нет свободных слотов"


func set_developer_mode(enabled: bool) -> void:
	developer_button.visible = enabled
	developer_panel.visible = false
	developer_ability_popup.hide()
	close_audio_debug()
	if is_instance_valid(_armament_panel): _armament_panel.hide()
	developer_vision_toggle.set_pressed_no_signal(mission.developer_vision)
	developer_process_bars_toggle.set_pressed_no_signal(mission.developer_process_bars)
	if not enabled: _choose_developer_tool("")
	if _zombie_skin:
		mission.get_node("VillageAlert").set_debug_overlay_suppressed(not enabled)
	refresh_metaprogression()


func close_audio_debug() -> void:
	if is_instance_valid(developer_audio_panel):
		developer_audio_panel.hide()

func _choose_developer_tool(kind: String) -> void:
	if not kind.is_empty():
		if not mission.developer_mode:
			return
		mission.cancel_selection()
		mission.cancel_order_preview()
		mission.cancel_infection_targeting()
		mission.cancel_hunger_targeting()
	mission.developer_spawn = kind
	refresh_developer_tool()

func refresh_developer_tool(placement_failed := false) -> void:
	if placement_failed:
		developer_tool_label.text = "Выберите доступное место на карте"
		return
	var kind: String = mission.developer_spawn
	var unit_name: String = CATALOG.HUMAN_TYPES.get(kind,
		CATALOG.ZOMBIE_TYPES.get(kind, ""))
	developer_tool_label.text = "%s · ЛКМ на карте, ПКМ — отмена" % unit_name if not unit_name.is_empty() else "Выберите инструмент"


func _process(delta: float) -> void:
	if perk_tooltip:
		var hovered := get_viewport().gui_get_hovered_control() as Button
		perk_tooltip.present(hovered, _ability_hints.get(hovered, {}), true)
	if infection_orb_material != null:
		_animate_infection_fill(delta)
	_refresh_elapsed += delta
	if _refresh_elapsed >= 0.2:
		_refresh_elapsed = 0.0
		_refresh()


func _refresh() -> void:
	if not is_instance_valid(mission): return
	_refresh_objective()
	_refresh_alert()
	refresh_units()
	if mission.developer_mode and is_instance_valid(_armament_panel) and _armament_panel.visible:
		_refresh_armament_diagnostics()


func _refresh_alert() -> void:
	var alert: Node = mission.get_node("VillageAlert")
	alert_label.text = "Деревня: %s" % alert.LEVEL_LABELS[alert.level]
	if alert.level == alert.Level.ALARM:
		alert_label.text += "  •  Опасность %.0f / %.0f" % [alert.danger, alert.danger_threshold]


func _refresh_objective() -> void:
	if mission.can_finish_mission():
		objective_label.text = "Победа\nВсего жителей: %d\nЗаражено: %d  Убито: %d" % [
			mission.total_residents, mission.infected_residents, mission.killed_residents]
		return
	var counted: int = mission.infected_residents + mission.killed_residents
	var required: int = ceili(float(mission.total_residents * mission.TARGET_PERCENT) / 100.0)
	objective_label.text = "Цель: %d из %d жителей\nЗаражено: %d  Убито: %d\nПрогресс: %d / %d" % [
		required, mission.total_residents, mission.infected_residents,
		mission.killed_residents, counted, required]


func refresh_units() -> void:
	if not is_instance_valid(mission):
		return
	if mission.horde_commands != null:
		if _monster_roster != null:
			_refresh_monster_roster(mission._owned_zombies())
		elif mission.horde_commands.assault_quantity == 0:
			monster_count.text = "Зомби × %d" % mission._owned_zombies().size()
		refresh_commands()
		return
	var units := _available_zombies()
	monster_button.text = "Зомби × %d" % units.size()
	monster_button.disabled = units.is_empty()
	monster_button.set_pressed_no_signal(not units.is_empty() and units.all(func(unit): return unit.is_selected))
	building_button.text = "Укажите здание" if mission.choosing_building else SETTINGS.MONSTER_COMMANDS[SETTINGS.BUILDING_ASSAULT].title
	building_button.disabled = mission.buildings.is_empty() or mission._command_units().is_empty()


func _refresh_monster_roster(units: Array[Node]) -> void:
	var counts: Dictionary[String, int] = {}
	for unit in units:
		var form: String = unit.zombie_form
		counts[form] = counts.get(form, 0) + 1
		if not _monster_rows.has(form):
			_add_monster_row(form, unit)
	monster_count.text = "Монстры: %d" % units.size()
	for form in _monster_rows:
		_monster_rows[form].text = "× %d" % counts.get(form, 0)


func _add_monster_row(form: String, unit: ZOMBIE) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_monster_roster.add_child(row)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(27, 27)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.texture = unit.get_roster_portrait()
	row.add_child(icon)
	if icon.texture == null:
		var polygon := unit.zombie_visual.polygon
		var color := unit.zombie_visual.color
		icon.draw.connect(func():
			icon.draw_set_transform(icon.size * 0.5, 0.0, Vector2.ONE * 1.15)
			ZOMBIE.draw_form_marker(icon, form)
			icon.draw_colored_polygon(polygon, color))
	var title: String = "Зомби" if form.is_empty() else PROGRESSION.NODES[form].title
	var name_label := _label(row, title)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var count := _label(row, "× 0")
	count.autowrap_mode = TextServer.AUTOWRAP_OFF
	_monster_rows[form] = count


func refresh_commands() -> void:
	if mission.horde_commands == null:
		return
	var horde = mission.horde_commands
	var active: bool = mission.is_gameplay_active()
	building_button.disabled = not active or mission.buildings.is_empty()
	building_button.set_pressed_no_signal(mission.choosing_building)
	global_cancel_button.text = _command_caption(SETTINGS.CANCEL_HORDE_ORDER)
	global_cancel_button.disabled = not active or (
		not mission.preparing_order() and horde.order == horde.Order.NONE and horde.assault_feedback.is_empty())
	if horde.assault_quantity > 0:
		assault_status.text = "Подготовка: %d зомби" % horde.assault_quantity
	elif not horde.assault_feedback.is_empty():
		assault_status.text = horde.assault_feedback
	elif mission.choosing_building:
		assault_status.text = "Удерживайте ПКМ на здании"
	else:
		assault_status.text = ""
	if _zombie_skin:
		assault_status.visible = not assault_status.text.is_empty()


func _available_zombies() -> Array[Node]:
	return mission._available_command_units()


func _select_all_zombies() -> void:
	mission._apply_selection(_available_zombies())


func is_pointer_over_ui(point: Vector2) -> bool:
	for block in _blocks:
		if block.is_visible_in_tree() and block.get_global_rect().has_point(point): return true
	return false
