extends PanelContainer

const DARK = preload("res://scripts/dark_fantasy_theme.gd")
const GOOD := Color("a6c58e")
const WARNING := Color("e49b90")
const GOLD := Color("dbb67d")
const MARGIN := 8.0
const WIDTH := 400.0

var accent := DARK.HEADING
var _content: VBoxContainer
var _anchor: Control
var _hint: Dictionary


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	add_theme_stylebox_override("panel", DARK.surface(Color("100d12f5"), Color("99715b"), 12))
	hide()


func present(anchor: Control, hint: Dictionary, above := false, prefer_left := false) -> void:
	if not is_instance_valid(anchor) or not anchor.is_visible_in_tree() or hint.is_empty():
		_anchor = null
		_hint = {}
		if _content:
			_content.free()
			_content = null
		hide()
		return
	var bounds := get_viewport_rect().size
	var width := minf(WIDTH, bounds.x - MARGIN * 2)
	if _anchor != anchor or not is_same(_hint, hint) or custom_minimum_size.x != width:
		_anchor = anchor
		_hint = hint
		custom_minimum_size.x = width
		_rebuild()
		show()
	size = get_combined_minimum_size()
	var available := bounds - Vector2.ONE * (2 * MARGIN)
	scale = Vector2.ONE * minf(1.0, minf(available.x / size.x, available.y / size.y))
	var displayed := size * scale
	var rect := anchor.get_global_rect()
	var center := rect.get_center()
	var right := rect.end.x + MARGIN
	var left := rect.position.x - displayed.x - MARGIN
	var right_fits := right + displayed.x <= bounds.x - MARGIN
	var x := right if (right_fits and not prefer_left) or left < MARGIN else left
	if left < MARGIN and not right_fits:
		x = center.x + 24 if center.x < bounds.x * 0.5 else center.x - displayed.x - 24
	var y := center.y - displayed.y * 0.32
	if above:
		x = center.x - displayed.x * 0.5
		y = rect.position.y - displayed.y - MARGIN
	global_position = Vector2(x, y).clamp(Vector2.ONE * MARGIN, bounds - displayed - Vector2.ONE * MARGIN).round()


func _rebuild() -> void:
	if _content:
		_content.free()
	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 3)
	add_child(_content)
	_header()
	_section("Описание")
	_label(_content, _hint.description)
	_section("Применение")
	_label(_content, _hint.usage)
	if not _hint.stats.is_empty():
		_section("Характеристики")
		for stat in _hint.stats:
			_stat(stat)
	if _hint.has("note"):
		_label(_content, _hint.note, DARK.MUTED)
	for warning in _hint.warnings:
		_label(_content, "!  " + warning, WARNING)
	if _hint.has("progress"):
		_progress(_hint.progress)


func _header() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_content.add_child(row)
	if _hint.get("icon") != null:
		var icon := TextureRect.new()
		icon.texture = _hint.icon
		icon.material = _hint.get("icon_material")
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		icon.custom_minimum_size = Vector2.ONE * 56
		row.add_child(icon)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	_label(info, _hint.title, accent, DARK.BODY_SIZE)
	_label(info, _hint.category, DARK.MUTED)
	if _hint.has("level"):
		_label(info, "Уровень %d" % _hint.level, GOLD)
	if _hint.has("progress"):
		var progress: Dictionary = _hint.progress
		var ranks := HBoxContainer.new()
		info.add_child(ranks)
		_label(ranks, "Уровень %d из %d" % [progress.level, progress.maximum], GOLD)
		for index in progress.maximum:
			var segment := ColorRect.new()
			segment.custom_minimum_size = Vector2(14, 5)
			segment.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			segment.color = accent if index < progress.level else Color("52434a")
			ranks.add_child(segment)


func _label(parent: Control, value: String, color := DARK.TEXT, font_size := DARK.HINT_SIZE) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("line_spacing", 1)
	if parent is VBoxContainer:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _section(title: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_content.add_child(row)
	_label(row, "◆  " + title, GOLD, DARK.COMPACT_SIZE)
	var line := ColorRect.new()
	line.color = Color("705342")
	line.custom_minimum_size.y = 1
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)


func _stat(stat: Dictionary) -> void:
	var row := HBoxContainer.new()
	_content.add_child(row)
	var label := _label(row, stat.label)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(row, stat.value, GOLD)
	if not stat.next.is_empty():
		_label(row, "→", DARK.MUTED)
		_label(row, stat.next, GOOD)


func _progress(progress: Dictionary) -> void:
	_section("Развитие")
	if progress.has("upcoming"):
		if progress.upcoming.is_empty():
			_label(_content, "Максимальный уровень", GOOD)
		else:
			_label(_content, "Уровни открываются автоматически по общему вкладу в очаг.", DARK.MUTED)
			for step in progress.upcoming:
				_stat({"label": "Уровень %d · %d Вируса" % [step.level, step.threshold],
					"value": step.value, "next": ""})
		return
	var controls := PackedStringArray()
	if progress.level == progress.maximum:
		_label(_content, "Максимальный уровень", GOOD)
	else:
		_stat({"label": "Уровень", "value": str(progress.level), "next": str(progress.level + 1)})
		var missing := false
		for requirement in progress.requirements:
			var met: bool = requirement.level >= requirement.required
			missing = missing or not met
			var state := "Выполнено" if met else "Требуется"
			_label(_content, "%s  «%s»  %d из %d" % [
				state, requirement.title, requirement.level, requirement.required], GOOD if met else WARNING)
		var enough: bool = progress.balance >= progress.cost
		_label(_content, "%s    ·    Цена  %d    ·    В запасе  %d" % [
			progress.currency, progress.cost, progress.balance], GOLD if enough else WARNING)
		if progress.block.is_empty():
			_label(_content, "Покупка доступна", GOOD)
			controls.append("ЛКМ — изучить" if progress.level == 0 else "ЛКМ — улучшить")
		elif not enough:
			_label(_content, "Покупка недоступна · Не хватает %d" % (progress.cost - progress.balance), WARNING)
		elif missing:
			_label(_content, "Покупка недоступна", WARNING)
		else:
			_label(_content, "Покупка недоступна · " + progress.block, WARNING)
	if progress.level > 0:
		controls.append("ПКМ — вернуть последний уровень")
	if not controls.is_empty():
		_label(_content, "    ·    ".join(controls), DARK.MUTED)
