extends Control

signal exit_requested

const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const CATEGORIES = preload("res://scripts/development_categories.gd")
const CATALOG = preload("res://scripts/mission_catalog.gd")
const DARK_THEME = preload("res://scripts/dark_fantasy_theme.gd")
const TREE = preload("res://scripts/zombie_development_tree.gd")
const INFECTION_SPACE = preload("res://scripts/zombie_infection_space.gd")
const UNIT_SPACE = preload("res://scripts/zombie_unit_space.gd")
const HINTS = preload("res://scripts/zombie_perk_hints.gd")
const PERK_TOOLTIP = preload("res://scripts/perk_tooltip.gd")
const RESET_HOLD_SECONDS := 2.0
const OVERLAY_MARGIN := 16
const SIDEBAR_WIDTH := 240
const PANEL_IDLE := Color("130f1380")
const PANEL_HOVER := Color("3a2932eb")
const EDGE_IDLE := Color("80757792")
const EDGE_HOVER := Color("af8289")

var profile: PROGRESSION
var race_active: Callable
var developer_preview := false
var draft: PROGRESSION.Draft
var keys: Dictionary
var tree: TREE
var infection_space := INFECTION_SPACE.new()
var unit_space := UNIT_SPACE.new()
var categories := CATEGORIES.new()
var _tree_needs_refresh := false
var nodes: Dictionary[String, PerkButton] = {}
var perk_tooltip := PERK_TOOLTIP.new()
var core_hint := HINTS.core()
var balance: Label
var developer_controls: HBoxContainer
var subtract_virus_button: Button
var status: Label
var back_button: Button
var apply_button: Button
var reset_button: Button
var reset_fill: ProgressBar
var reset_elapsed := -1.0
var leave_dialog: ConfirmationDialog
var upgrades: VBoxContainer
var learned: GridContainer
var slots: Array[AbilityButton] = []


func _ready() -> void:
	theme = Theme.new()
	theme.default_font_size = DARK_THEME.BODY_SIZE
	DARK_THEME.style_tooltip(theme)
	theme.set_stylebox("panel", "TooltipPanel", DARK_THEME.surface(Color("100d10d9"), DARK_THEME.EDGE, 8))

	tree = TREE.new()
	tree.initial_reveal_finished.connect(_refresh_nodes)
	categories.access = _category_available
	categories.setup(self, CATALOG.RACES.zombie.development_categories, {
		PROGRESSION.MAIN_CATEGORY: tree,
		PROGRESSION.RACIAL_ABILITIES: infection_space,
		PROGRESSION.UNIT_DEVELOPMENT: unit_space,
	})
	categories.buttons[PROGRESSION.UNIT_DEVELOPMENT].tooltip_text = "Откройте Громилу, Носителя или Бегуна в основном древе"
	unit_space.can_spend = _can_invest_unit
	unit_space.investment_requested.connect(_invest_unit)
	categories.category_changed.connect(_category_changed)
	infection_space.investment_requested.connect(_invest_infection)
	for id in PROGRESSION.NODES:
		var button := PerkButton.new()
		button.pressed.connect(_purchase.bind(id))
		button.gui_input.connect(_refund_input.bind(id))
		tree.add_upgrade(id, button)
		nodes[id] = button

	var sidebars := HBoxContainer.new()
	sidebars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sidebars)
	sidebars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sidebars.offset_left = OVERLAY_MARGIN
	sidebars.offset_right = -OVERLAY_MARGIN
	sidebars.offset_top = 72
	sidebars.offset_bottom = -88
	upgrades = _sidebar(sidebars, "Действующие улучшения", SIDEBAR_WIDTH) as VBoxContainer
	sidebars.add_spacer(false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	learned = _sidebar(sidebars, "Активные способности", SIDEBAR_WIDTH, 2) as GridContainer

	var layout := VBoxContainer.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_theme_constant_override("separation", 10)
	add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, OVERLAY_MARGIN)
	_build_header(layout)
	var navigation := MarginContainer.new()
	navigation.mouse_filter = Control.MOUSE_FILTER_IGNORE
	navigation.add_theme_constant_override("margin_left", SIDEBAR_WIDTH + 12)
	navigation.add_theme_constant_override("margin_right", SIDEBAR_WIDTH + 12)
	layout.add_child(navigation)
	navigation.add_child(categories)
	layout.add_spacer(false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_footer(layout)

	leave_dialog = ConfirmationDialog.new()
	leave_dialog.title = "Неприменённые изменения"
	leave_dialog.ok_button_text = "Выйти"
	leave_dialog.cancel_button_text = "Остаться"
	var leave_message := DARK_THEME.build_fixed_dialog(leave_dialog, leave_dialog.get_cancel_button())
	leave_message.text = "При выходе неприменённые изменения будут потеряны."
	leave_dialog.confirmed.connect(func():
		draft = profile.begin_edit()
		_refresh()
		exit_requested.emit())
	leave_dialog.visibility_changed.connect(func():
		categories.input_enabled = is_visible_in_tree() and not leave_dialog.visible
		if leave_dialog.visible:
			cancel_interaction()
			leave_dialog.get_cancel_button().grab_focus())
	add_child(leave_dialog)
	add_child(perk_tooltip)
	visibility_changed.connect(_visibility_changed)
	_visibility_changed()


func _process(delta: float) -> void:
	if categories.active_space() == unit_space and not _category_available(PROGRESSION.UNIT_DEVELOPMENT):
		_refresh()
	_update_perk_tooltip()
	if reset_elapsed < 0.0:
		return
	reset_elapsed += delta
	reset_fill.value = reset_elapsed
	if reset_elapsed >= RESET_HOLD_SECONDS:
		_cancel_reset_hold()
		_reset()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		cancel_interaction()


func _build_header(layout: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 16)
	layout.add_child(header)
	var heading := HBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_constant_override("separation", 16)
	header.add_child(heading)
	var title := _label(heading, "Развитие", DARK_THEME.TITLE_SIZE, DARK_THEME.HEADING)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	status = _label(heading, "", DARK_THEME.HINT_SIZE, DARK_THEME.MUTED)
	status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_button = Button.new()
	reset_button.text = "Сбросить развитие"
	reset_button.add_theme_font_size_override("font_size", DARK_THEME.COMPACT_SIZE)
	header.add_child(reset_button)
	reset_button.custom_minimum_size.y = 44
	reset_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset_button.gui_input.connect(_reset_input)
	reset_button.mouse_exited.connect(_cancel_reset_hold)
	reset_button.button_up.connect(_cancel_reset_hold)
	reset_fill = ProgressBar.new()
	reset_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reset_fill.show_percentage = false
	reset_fill.max_value = RESET_HOLD_SECONDS
	reset_fill.step = 0.0
	reset_fill.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	reset_fill.add_theme_stylebox_override("fill", DARK_THEME.surface(Color("a53c4a80"), Color.TRANSPARENT, 0))
	reset_button.add_child(reset_fill)
	reset_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var resources := HBoxContainer.new()
	resources.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resources.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resources.add_theme_constant_override("separation", 16)
	header.add_child(resources)
	resources.add_spacer(false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	balance = _label(resources, "", DARK_THEME.BODY_SIZE, DARK_THEME.TEXT)
	balance.autowrap_mode = TextServer.AUTOWRAP_OFF
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for label in [title, status, balance]:
		label.add_theme_color_override("font_outline_color", DARK_THEME.INK)
		label.add_theme_constant_override("outline_size", 6)
	developer_controls = HBoxContainer.new()
	resources.add_child(developer_controls)
	subtract_virus_button = _button(developer_controls, "−10", _adjust_virus.bind(-10))
	subtract_virus_button.tooltip_text = "Убавить Вирус на 10"
	_button(developer_controls, "+10", _adjust_virus.bind(10)).tooltip_text = "Начислить 10 Вируса"


func _build_footer(layout: VBoxContainer) -> void:
	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(footer)
	back_button = _button(footer, "Назад", request_exit)
	back_button.custom_minimum_size = DARK_THEME.ACTION_BUTTON_SIZE
	back_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_spacer(false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hotbar := OverlayPanel.new(5)
	footer.add_child(hotbar)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 5)
	hotbar.add_child(bar)
	for index in PROGRESSION.SLOT_COUNT:
		var slot := AbilityButton.new()
		slot.editor = self
		slot.index = index
		slot.custom_minimum_size = Vector2(46, 52)
		slot.expand_icon = true
		_style_ability_button(slot, 24)
		slot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		slots.append(slot)
		bar.add_child(slot)
	footer.add_spacer(false).mouse_filter = Control.MOUSE_FILTER_IGNORE
	apply_button = _button(footer, "Применить", _apply)
	apply_button.custom_minimum_size = back_button.custom_minimum_size
	apply_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _label(parent: Node, value: String, font_size: int, color := DARK_THEME.TEXT) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _sidebar(parent: Control, title: String, width: float, columns := 1) -> Container:
	var panel := OverlayPanel.new(12)
	panel.custom_minimum_size.x = width
	panel.size_flags_vertical = Control.SIZE_FILL
	parent.add_child(panel)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 12)
	panel.add_child(contents)
	_label(contents, title, DARK_THEME.BODY_SIZE, DARK_THEME.HEADING)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	contents.add_child(scroll)
	var list: Container
	if columns > 1:
		var grid := GridContainer.new()
		grid.columns = columns
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		list = grid
	else:
		list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	list.add_theme_constant_override("separation", 7)
	scroll.add_child(list)
	return list


func _style_ability_button(button: Button, icon_size: int) -> void:
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", icon_size)
	button.add_theme_font_size_override("font_size", DARK_THEME.KEY_SIZE)
	button.add_theme_stylebox_override("normal", DARK_THEME.surface(Color("14111480"), EDGE_IDLE, 8))


func open(saved: PROGRESSION, bindings: Dictionary, developer_mode: bool, camera_speed: float) -> void:
	cancel_interaction()
	profile = saved
	keys = bindings
	developer_preview = developer_mode
	draft = profile.begin_edit()
	var animate_reveal: bool = draft.build.initial_unlocked and not draft.build.reveal_seen
	if animate_reveal:
		profile.mark_reveal_seen()
		draft = profile.begin_edit()
	for space in categories.spaces.values():
		space.camera_speed = camera_speed
		if space != tree:
			space.reset_view()
	_tree_needs_refresh = false
	categories.select(PROGRESSION.MAIN_CATEGORY)
	tree.begin(draft.build, developer_preview, animate_reveal)
	_refresh()


func _category_available(id: String) -> bool:
	return id != PROGRESSION.UNIT_DEVELOPMENT or (draft != null and profile.can_edit(draft)
		and PROGRESSION.Draft.unit_access(draft.build))


func _category_changed(id: String) -> void:
	cancel_interaction()
	if draft != null:
		_refresh_reset()
		if id == PROGRESSION.RACIAL_ABILITIES:
			_refresh_infection("restore")
		if id == PROGRESSION.UNIT_DEVELOPMENT:
			unit_space.refresh(draft.build)
		if id == PROGRESSION.MAIN_CATEGORY and _tree_needs_refresh:
			_refresh_tree()


func _visibility_changed() -> void:
	set_process(is_visible_in_tree())
	categories.input_enabled = is_visible_in_tree() and not leave_dialog.visible
	cancel_interaction()


func cancel_interaction() -> void:
	_cancel_reset_hold()
	infection_space.cancel_hold()
	unit_space.cancel_hold()
	perk_tooltip.present(null, {})


func request_exit() -> void:
	cancel_interaction()
	if leave_dialog.visible:
		leave_dialog.hide()
	elif draft.changed():
		leave_dialog.popup_centered()
	else:
		exit_requested.emit()


func _button(parent: Node, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _purchase(id: String) -> void:
	if categories.active_space() != tree or not _can_edit():
		return
	draft.purchase(id)
	_refresh()


func _refund_input(event: InputEvent, id: String) -> void:
	if categories.active_space() != tree or not _can_edit():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		draft.refund(id)
		_refresh()
		nodes[id].accept_event()


func _reset() -> void:
	cancel_interaction()
	if not _can_edit() or not draft.can_reset_category(categories.active_id):
		return
	draft.reset_category(categories.active_id)
	if categories.active_id == PROGRESSION.RACIAL_ABILITIES:
		_refresh_infection("reset")
		return
	_refresh()


func _can_edit() -> bool:
	return (categories.input_enabled and is_visible_in_tree() and profile != null and profile.can_edit(draft)
		and (not race_active.is_valid() or race_active.call()))


func _can_invest_unit(form: String) -> bool:
	var key := PROGRESSION.UNITS.form_key(form)
	return (_can_edit() and categories.active_space() == unit_space and reset_elapsed < 0.0
		and not get_viewport().gui_is_dragging() and _category_available(PROGRESSION.UNIT_DEVELOPMENT)
		and PROGRESSION.Draft.unit_owned(draft.build, key))


func _invest_unit(form: String, amount: int) -> void:
	if not _can_invest_unit(form):
		unit_space.cancel_hold()
		return
	var change := draft.invest_unit(form, amount)
	if change.is_empty():
		unit_space.cancel_hold()
		return
	unit_space.refresh(draft.build)
	_refresh_balance()
	_tree_needs_refresh = true
	unit_space.progression_changed.emit(change)
	_update_perk_tooltip()


func _invest_infection(amount: int) -> void:
	if (not _can_edit() or categories.active_space() != infection_space or reset_elapsed >= 0.0
			or not draft.build.initial_unlocked or get_viewport().gui_is_dragging()):
		infection_space.cancel_hold()
		return
	var change := draft.invest_infection(amount)
	if change.is_empty():
		infection_space.cancel_hold()
		return
	_refresh_infection("investment", change)


func _refresh_infection(kind: String, change: Dictionary = {}) -> void:
	var invested: int = draft.build.categories.racial_abilities.infection_invested
	var maximum: int = change.maximum if change.has("maximum") else PROGRESSION.Infection.maximum()
	if kind != "investment" or not change.crossings.is_empty():
		_refresh_core_hint()
	infection_space.refresh(invested, maximum, draft.build.virus)
	_refresh_balance()
	_tree_needs_refresh = true
	change["kind"] = kind
	change["invested"] = invested
	change["maximum"] = maximum
	infection_space.progression_changed.emit(change)
	_update_perk_tooltip()


func _reset_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and is_visible_in_tree() and not reset_button.disabled and not leave_dialog.visible:
			infection_space.cancel_hold()
			unit_space.cancel_hold()
			reset_elapsed = 0.0
		else:
			_cancel_reset_hold()


func _cancel_reset_hold() -> void:
	reset_elapsed = -1.0
	if is_instance_valid(reset_fill):
		reset_fill.value = 0.0


func _adjust_virus(delta: int) -> void:
	if not developer_preview or not _can_edit():
		return
	draft.adjust_virus(delta)
	if delta > 0:
		if not draft.build.initial_unlocked:
			# The initial wave is now started by sync_ranks(), exactly as after
			# earning the first resource. Applying must not replay it on reentry.
			draft.build.reveal_seen = true
		draft.build.initial_unlocked = true
	_refresh()


func _apply() -> void:
	cancel_interaction()
	if profile.apply(draft) != OK:
		status.text = "Не удалось сохранить развитие"
		return
	draft = profile.begin_edit()
	_refresh()


func _refresh() -> void:
	categories.refresh_access()
	var access := _category_available(PROGRESSION.UNIT_DEVELOPMENT)
	unit_space.refresh(draft.build, access)
	categories.buttons[PROGRESSION.UNIT_DEVELOPMENT].tooltip_text = "" if access else "Откройте Громилу, Носителя или Бегуна в основном древе"
	_refresh_core_hint()
	_refresh_balance()
	if categories.active_space() == tree:
		_refresh_tree()
	else:
		_tree_needs_refresh = true
		if categories.active_space() == infection_space:
			infection_space.refresh(draft.build.categories.racial_abilities.infection_invested,
				PROGRESSION.Infection.maximum(), draft.build.virus)
	_refresh_upgrades()
	_refresh_abilities()
	_update_perk_tooltip()


func _refresh_core_hint() -> void:
	var effects := PROGRESSION.Infection.effects_for(draft.build)
	core_hint = HINTS.core("", effects.initial_charges, effects.incubation_seconds)


func _refresh_balance() -> void:
	balance.text = "Вирус: %d" % draft.build.virus
	developer_controls.visible = developer_preview
	subtract_virus_button.disabled = draft.build.virus == 0
	status.text = ""
	if profile.save_error != OK:
		status.text = "Хранилище развития недоступно"
	elif draft.changed():
		status.text = "Есть неприменённые изменения"
	elif not draft.build.initial_unlocked:
		status.text = "Первое начисление Вируса откроет улучшения"
	apply_button.disabled = not draft.changed()
	_refresh_reset()


func _refresh_reset() -> void:
	reset_button.disabled = not draft.can_reset_category(categories.active_id)
	if not reset_button.disabled or categories.active_id == PROGRESSION.MAIN_CATEGORY:
		reset_button.tooltip_text = "Удерживайте ЛКМ 2 секунды, чтобы сбросить развитие"
	else:
		reset_button.tooltip_text = "В этой категории пока нечего сбрасывать"
	if reset_button.disabled:
		_cancel_reset_hold()


func _refresh_tree() -> void:
	_tree_needs_refresh = false
	tree.sync_ranks(draft.build)
	_refresh_nodes()


func _refresh_nodes() -> void:
	for id in nodes:
		var unlocked: bool = tree.node_visible(id)
		var button := nodes[id]
		button.visible = unlocked
		button.hint = HINTS.perk(id, draft) if unlocked else {}
	_update_perk_tooltip()


func _update_perk_tooltip() -> void:
	var hovered := get_viewport().gui_get_hovered_control()
	var hint := {}
	if (categories.input_enabled and (not race_active.is_valid() or race_active.call())
			and is_instance_valid(hovered) and hovered.is_visible_in_tree()
			and not get_viewport().gui_is_dragging()):
		if hovered == tree._core_hover or (hovered == infection_space.core and not infection_space.is_holding()):
			hint = core_hint
		elif hovered is PerkButton or hovered is AbilityButton:
			hint = hovered.hint
		elif hovered is INFECTION_SPACE.MutationArea and not infection_space.is_holding():
			hint = hovered.hint
		elif hovered is UNIT_SPACE.AbilityNode and not unit_space.is_holding():
			hint = hovered.hint
		elif hovered.get_parent() is UNIT_SPACE.FormTree and hovered == hovered.get_parent().core and not unit_space.is_holding():
			hint = hovered.get_parent().core_hint
	var above: bool = hovered is AbilityButton and hovered.index >= 0
	var prefer_left: bool = hovered is INFECTION_SPACE.MutationArea and hovered.position.x < infection_space.core.position.x
	perk_tooltip.present(hovered, hint, above, prefer_left)


func _refresh_upgrades() -> void:
	_clear(upgrades)
	for id in PROGRESSION.NODES:
		var rank := PROGRESSION.level(draft.build, id)
		if rank == 0:
			continue
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_PASS
		panel.add_theme_stylebox_override("panel", DARK_THEME.surface(Color("1c151b85"), Color("80757763"), 8))
		upgrades.add_child(panel)
		var row := VBoxContainer.new()
		panel.add_child(row)
		_label(row, "%s · %d/%d" % [PROGRESSION.NODES[id].title, rank, PROGRESSION.NODES[id].costs.size()],
			DARK_THEME.COMPACT_SIZE)
		_label(row, PROGRESSION.effect_text(id, rank), DARK_THEME.HINT_SIZE, DARK_THEME.MUTED)
	if upgrades.get_child_count() == 0:
		_label(upgrades, "Улучшений пока нет", DARK_THEME.HINT_SIZE, DARK_THEME.MUTED)


func _refresh_abilities() -> void:
	_clear(learned)
	for id in PROGRESSION.NODES:
		if not PROGRESSION.NODES[id].get("optional", false) or PROGRESSION.level(draft.build, id) == 0:
			continue
		var button := AbilityButton.new()
		_style_ability_button(button, 56)
		button.expand_icon = true
		button.custom_minimum_size = Vector2(0, 104)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.editor = self
		button.ability = id
		button.icon = PROGRESSION.NODES[id].get("icon")
		var assigned: int = draft.build.slots.find(id)
		button.text = PROGRESSION.NODES[id].title
		if assigned >= 0:
			button.text += " · " + _key(assigned)
			button.modulate.a = 0.65
		var rank := PROGRESSION.level(draft.build, id)
		button.hint = HINTS.ability(id, rank)
		learned.add_child(button)
	if learned.get_child_count() == 0:
		_label(learned, "Изучите способность в древе", DARK_THEME.HINT_SIZE, DARK_THEME.MUTED).custom_minimum_size.x = 196
	for slot in slots:
		slot.ability = draft.build.slots[slot.index]
		slot.icon = null
		slot.text = _key(slot.index)
		slot.hint = {}
		slot.tooltip_text = "Пустой слот · %s" % slot.text if slot.ability.is_empty() else ""
		if not slot.ability.is_empty():
			slot.icon = PROGRESSION.NODES[slot.ability].get("icon")
			slot.hint = HINTS.ability(slot.ability, PROGRESSION.level(draft.build, slot.ability))
		slot.modulate = Color("f4c889") if slot.ability != draft.original.slots[slot.index] else Color.WHITE
	_update_perk_tooltip()


func _clear(list: Control) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()


func _key(index: int) -> String:
	return OS.get_keycode_string(keys["ability_slot_%d" % (index + 1)])


func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return data is Dictionary and data.get("editor") == self and data.get("index", -1) >= 0 and not hovered is BaseButton


func _drop_data(_position: Vector2, data: Variant) -> void:
	draft.unassign(data.index)
	_refresh()


class PerkButton extends Button:
	var hint: Dictionary = {}


class OverlayPanel extends PanelContainer:
	var idle: StyleBoxFlat
	var hover: StyleBoxFlat

	func _init(padding: int) -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		idle = DARK_THEME.surface(PANEL_IDLE, EDGE_IDLE, padding)
		hover = DARK_THEME.surface(PANEL_HOVER, EDGE_HOVER, padding)
		add_theme_stylebox_override("panel", idle)

	func _process(_delta: float) -> void:
		if not is_visible_in_tree():
			return
		var hovered := get_viewport().gui_get_hovered_control()
		var highlighted := hovered != null and (hovered == self or is_ancestor_of(hovered))
		var style := hover if highlighted else idle
		if get_theme_stylebox("panel") != style:
			add_theme_stylebox_override("panel", style)


class AbilityButton extends Button:
	var hint: Dictionary = {}
	var editor
	var index := -1
	var ability := ""

	func _get_drag_data(_position: Vector2) -> Variant:
		if ability.is_empty():
			return null
		var preview := Button.new()
		preview.text = PROGRESSION.NODES[ability].title
		preview.icon = icon
		preview.add_theme_constant_override("icon_max_width", 26)
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_drag_preview(preview)
		return {"editor": editor, "index": index, "id": ability}

	func _can_drop_data(_position: Vector2, data: Variant) -> bool:
		return index >= 0 and data is Dictionary and data.get("editor") == editor

	func _drop_data(_position: Vector2, data: Variant) -> void:
		editor.draft.assign(data.id, index, data.index)
		editor._refresh()

	func _gui_input(event: InputEvent) -> void:
		if index >= 0 and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			editor.draft.unassign(index)
			editor._refresh()
			accept_event()
