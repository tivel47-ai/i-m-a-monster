extends "res://scripts/core_development_space.gd"

const P := preload("res://scripts/zombie_progression.gd")
const U := P.UNITS
const HINTS := preload("res://scripts/zombie_perk_hints.gd")
const DARK := preload("res://scripts/dark_fantasy_theme.gd")
const ART := preload("res://scripts/zombie_development_tree.gd")
const PROFILES := {
	U.BASIC: {"title": "Обычный зомби", "count": 3, "width": 1.0, "height": 1.0, "root": ART.BRANCH_ART},
	U.BRUTE: {"title": "Громила", "count": 4, "width": 1.35, "height": 0.9, "root": ART.BRANCH_ART_LONG},
	U.CARRIER: {"title": "Носитель", "count": 2, "width": 1.1, "height": 0.95, "root": ART.BRANCH_ART_B},
	U.HOUND: {"title": "Бегун", "count": 4, "width": 0.75, "height": 1.1, "root": ART.BRANCH_ART},
}
const BASE := Vector2(100, 306)
const CANVAS := Vector2(200, 490)
const POINTS := [Vector2(42, 198), Vector2(158, 134), Vector2(92, 48), Vector2(36, 90)]

signal investment_requested(form: String, amount: int)
signal progression_changed(change: Dictionary)

var trees: Dictionary[String, FormTree] = {}
var can_spend: Callable


class AbilityNode extends TextureRect:
	var hint: Dictionary


class FormTree extends Control:
	var form: String
	var profile: Dictionary
	var core := TextureRect.new()
	var title := Label.new()
	var counter := Label.new()
	var thresholds := Label.new()
	var progress := Label.new()
	var nodes: Dictionary[String, AbilityNode] = {}
	var ids: Array[String]
	var maximum: int
	var invested := 0
	var growth := 0.0
	var owned := false
	var available := false
	var _revealed: Array[String] = []

	func _init(key: String) -> void:
		form = key
		profile = PROFILES[form]
		ids = U.unlocked(form, P.MAX_VIRUS)
		maximum = U.capacity(form)
		size = CANVAS
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		core.texture = ART.CORE_ART
		core.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		core.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		core.size = Vector2(136, 106)
		core.position = BASE - core.size * 0.5
		add_child(core)
		_label(title, 365, DARK.BODY_SIZE)
		title.text = profile.title
		_label(counter, 393, DARK.COMPACT_SIZE)
		_label(thresholds, 420, DARK.HINT_SIZE)
		_label(progress, 445, DARK.HINT_SIZE)
		if maximum > 0:
			var marks := PackedStringArray()
			for id in ids:
				marks.append(str(U.definition(id).threshold))
			thresholds.text = " · ".join(marks)

	func _label(label: Label, y: float, font_size: int) -> void:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.position = Vector2(0, y)
		label.size.x = CANVAS.x
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", DARK.TEXT)
		label.add_theme_color_override("font_outline_color", DARK.INK)
		label.add_theme_constant_override("outline_size", 5)
		add_child(label)

	func refresh(is_owned: bool, amount: int, virus: int) -> void:
		var enabled := is_owned and maximum > 0
		available = enabled and amount < maximum and virus > 0
		core.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
		core.modulate = Color.WHITE if enabled else Color("575158") if is_owned else Color("353237")
		thresholds.visible = enabled
		progress.visible = enabled
		if not is_owned:
			counter.text = "Закрыто"
		elif not enabled:
			counter.text = "В разработке"
		else:
			counter.text = "%d / %d Вируса" % [amount, maximum]
			progress.text = "Изучено %d из %d" % [U.unlocked(form, amount).size(), ids.size()]
		if owned == is_owned and invested == amount:
			return
		owned = is_owned
		invested = amount
		growth = float(amount) / maximum if enabled else 0.0
		var revealed: Array[String] = []
		if enabled:
			revealed = U.unlocked(form, amount)
		if _revealed != revealed:
			for id in nodes.keys():
				if id not in revealed:
					nodes[id].free()
					nodes.erase(id)
			for id in revealed:
				if not nodes.has(id):
					_add_node(id)
			_revealed.assign(revealed)
		queue_redraw()

	func _add_node(id: String) -> void:
		var node := AbilityNode.new()
		node.texture = ART.FRAME
		node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		node.size = Vector2.ONE * 76
		node.position = _point(ids.find(id)) - node.size * 0.5
		node.mouse_filter = Control.MOUSE_FILTER_PASS
		node.hint = HINTS.unit_ability(id, profile.title)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.text = str(U.definition(id).threshold)
		label.add_theme_font_size_override("font_size", DARK.SECTION_SIZE)
		node.add_child(label)
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(node)
		nodes[id] = node

	func _point(index: int) -> Vector2:
		var tip: Vector2 = POINTS[index]
		tip.y = lerpf(BASE.y, tip.y, profile.height)
		return tip

	func _draw() -> void:
		var tint := Color("d5c7b2") if owned else Color("928a83")
		_root(BASE, Vector2(8, 332), 65, 1.0, tint)
		_root(BASE, Vector2(190, 342), 62, 1.0, tint)
		_root(BASE, Vector2(46, 360), 48, 1.0, tint)
		_root(BASE, Vector2(148, 359), 45, 1.0, tint)
		if growth <= 0.0:
			return
		var top := BASE
		var previous := 0.0
		for i in ids.size():
			var threshold: float = float(U.definition(ids[i]).threshold) / maximum
			var fraction := clampf((growth - previous) / (threshold - previous), 0.0, 1.0)
			if fraction <= 0.0:
				break
			var tip := _point(i)
			var fork := Vector2(103 + (i % 2) * 9, tip.y + 24)
			var thickness: float = profile.width * (98 - 15 * i)
			_root(top, fork, thickness, minf(1.0, fraction * 1.6), tint)
			var branch := clampf((fraction - 0.5) * 2.0, 0.0, 1.0)
			_root(fork, tip, thickness * 0.78, branch, tint)
			var side := 1.0 if tip.x < BASE.x else -1.0
			_root(fork, fork + Vector2(65 * side, -37), thickness * 0.5, branch, tint)
			_root(fork + Vector2(38 * side, -21), fork + Vector2(63 * side, -76),
				thickness * 0.31, clampf((branch - 0.6) * 2.5, 0.0, 1.0), tint)
			if i == ids.size() - 1:
				_root(fork, Vector2(162, 34), 25, fraction, tint)
				_root(fork, Vector2(39, 67), 24, fraction, tint)
			top = fork
			previous = threshold

	func _root(start: Vector2, end: Vector2, width: float, fraction: float, tint: Color) -> void:
		if fraction <= 0.0:
			return
		var art: Texture2D = profile.root
		var length := start.distance_to(end) * fraction
		draw_set_transform(start, start.angle_to_point(end))
		draw_texture_rect_region(art, Rect2(0, -width * 0.5, length, width),
			Rect2(0, 0, art.get_width() * fraction, art.get_height()), tint)
		draw_set_transform(Vector2.ZERO)


func _build_content() -> void:
	var background := ColorRect.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = ART.FOG
	material.set_shader_parameter("aspect", ASPECT)
	background.material = material
	add_child(background)
	move_child(background, 0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for form in U.ALL_FORMS:
		var tree := FormTree.new(form)
		trees[form] = tree
		_overlay.add_child(tree)
		_bind_core(tree.core)


func _layout_content(height: float) -> void:
	var factor := height / CANVAS.y
	for i in U.ALL_FORMS.size():
		var tree := trees[U.ALL_FORMS[i]]
		tree.scale = Vector2.ONE * factor
		tree.position = Vector2((i + 0.5) * _overlay.size.x / U.ALL_FORMS.size() - CANVAS.x * factor * 0.5, 0)


func refresh(build: Dictionary, accessible := true) -> void:
	var totals: Dictionary = build.categories.unit_development.invested_by_form
	for form in trees:
		var owned := accessible and P.Draft.unit_owned(build, form)
		trees[form].refresh(owned, totals[form] if owned else 0, build.virus)
	if is_holding() and not _can_invest(_held_core):
		cancel_hold()


func _can_invest(core: Control) -> bool:
	return (is_instance_valid(core) and core.get_parent().available and can_spend.is_valid()
		and can_spend.call(core.get_parent().form))


func _request_investment(amount: int) -> void:
	investment_requested.emit(_held_core.get_parent().form, amount)


func _view_changed() -> void:
	cancel_hold()
