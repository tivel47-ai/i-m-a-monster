extends "res://scripts/core_development_space.gd"

const P := preload("res://scripts/zombie_progression.gd")
const U := P.UNITS
const HINTS := preload("res://scripts/zombie_perk_hints.gd")
const DARK := preload("res://scripts/dark_fantasy_theme.gd")
const ART := preload("res://scripts/zombie_development_tree.gd")
const TREE := preload("res://assets/ui/zombie_style/unit_tree.png")
const ZOMBIE_CORE := preload("res://assets/ui/zombie_style/unit_core_zombie.png")
const WOOD_SOUND := preload("res://assets/audio/local/ui/ui_unit_tree_wood.wav")
const BARK := preload("res://scripts/unit_tree.gdshader")
const NUCLEUS := preload("res://scripts/infection_nucleus.gdshader")
const CELL := preload("res://scripts/infection_cell.gdshader")
const PROFILES := {
	U.BASIC: {"title": "Зомби", "core": ZOMBIE_CORE, "width": 1.0, "height": 1.0, "infection": 0.25},
	U.BRUTE: {"title": "Громила", "width": 1.08, "height": 0.9, "infection": 0.1},
	U.CARRIER: {"title": "Носитель", "width": 1.0, "height": 0.95, "infection": 1.0},
	U.HOUND: {"title": "Бегун", "width": 0.76, "height": 1.1, "infection": 0.2},
}
const BASE := Vector2(100, 274)
const CANVAS := Vector2(200, 490)
const POINTS := [Vector2(45, 193), Vector2(153, 125), Vector2(69, 53)]
const WITHER := 1.5
const EMERGENCE := 0.48

signal investment_requested(form: String, amount: int)
signal progression_changed(change: Dictionary)

var trees: Dictionary[String, FormTree] = {}
var can_spend: Callable
var _wood := AudioStreamPlayer.new()
var _starting_press := false


class AbilityNode extends TextureRect:
	var hint: Dictionary
	var emblem := TextureRect.new()
	var tissue := ShaderMaterial.new()
	var anchor: Vector2
	var age := 0.0

	func _init(id: String, title: String, point: Vector2, grain: Texture2D, shape: float) -> void:
		hint = HINTS.unit_ability(id, title)
		anchor = point
		texture = ART.FRAME
		tissue.shader = CELL
		tissue.set_shader_parameter("grain", grain)
		tissue.set_shader_parameter("shape", shape)
		tissue.set_shader_parameter("tint", Color("65732e"))
		material = tissue
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		size = Vector2(83, 75)
		position = point - size * 0.5
		pivot_offset = size * 0.5
		mouse_filter = Control.MOUSE_FILTER_PASS
		emblem.texture = hint.icon
		emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
		emblem.size = Vector2.ONE * 55
		emblem.position = (size - emblem.size) * 0.5
		add_child(emblem)

	func tick(delta: float, clock: float) -> void:
		age = minf(EMERGENCE, age + delta)
		var stage := age / EMERGENCE
		var pulse := sin(PI * stage)
		tissue.set_shader_parameter("clock", clock)
		tissue.set_shader_parameter("maturity", stage)
		tissue.set_shader_parameter("fade", stage)
		tissue.set_shader_parameter("flare", pulse)
		scale = Vector2.ONE * (0.32 + 0.68 * smoothstep(0.0, 0.8, stage) + 0.16 * pulse + 0.02 * sin(clock * 1.8))
		modulate = Color(1.0 + pulse * 0.4, 1.0 + pulse * 0.5, 1.0, stage)
		emblem.modulate = Color(1.2, 1.2, 1.2, smoothstep(0.3, 0.95, stage))


class FormTree extends Control:
	var form: String
	var profile: Dictionary
	var core := TextureRect.new()
	var core_hint := {}
	var title := Label.new()
	var nodes: Dictionary[String, AbilityNode] = {}
	var ids: Array[String]
	var maximum: int
	var invested := 0
	var growth := 0.0
	var owned := false
	var available := false
	var mature := false
	var activity := 0.0
	var displayed := 0.0
	var reset_left := 0.0
	var _reset_from := 0.0
	var _remnants: Array[AbilityNode] = []
	var _clock := 0.0
	var _bark := ShaderMaterial.new()
	var _nucleus := ShaderMaterial.new()
	var _grain: Texture2D

	func _init(key: String, grain: Texture2D) -> void:
		_grain = grain
		form = key
		profile = PROFILES[form]
		ids = U.unlocked(form, P.MAX_VIRUS)
		maximum = U.capacity(form)
		size = CANVAS
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var wood := TextureRect.new()
		wood.texture = TREE
		wood.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wood.size = Vector2(200 * profile.width, 366 * profile.height)
		wood.position = BASE - wood.size * Vector2(0.5, 0.75)
		wood.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bark.shader = BARK
		_bark.set_shader_parameter("infection", profile.infection)
		wood.material = _bark
		add_child(wood)
		core.texture = profile.get("core", ART.CORE_ART)
		core.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		core.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		core.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		core.size = Vector2(122, 91)
		core.position = BASE - core.size * 0.5
		core.pivot_offset = core.size * 0.5
		_nucleus.shader = NUCLEUS
		core.material = _nucleus
		add_child(core)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.position = Vector2(0, 370)
		title.size.x = CANVAS.x
		title.add_theme_font_size_override("font_size", DARK.BODY_SIZE)
		title.add_theme_color_override("font_color", DARK.TEXT)
		title.add_theme_color_override("font_outline_color", DARK.INK)
		title.add_theme_constant_override("outline_size", 5)
		title.text = profile.title
		add_child(title)

	func refresh(is_owned: bool, amount: int, virus: int) -> void:
		var enabled := is_owned and maximum > 0
		available = enabled and amount < maximum and virus > 0
		core.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
		if owned == is_owned and invested == amount and not core_hint.is_empty():
			return
		var animate := is_visible_in_tree() and is_owned and owned
		if amount > 0 or not animate:
			_clear_remnants()
		elif invested > 0:
			reset_left = WITHER
			_reset_from = displayed
		var next_mature := enabled and amount == maximum
		if core_hint.is_empty() or owned != is_owned or mature != next_mature:
			core_hint = HINTS.unit_core(profile.title, enabled, next_mature, is_owned)
			core.modulate = Color.WHITE if enabled else Color("403d3a") if is_owned else Color("302e2a")
			_nucleus.set_shader_parameter("shadowed", not enabled)
			_nucleus.set_shader_parameter("glow", Color("bdc66c") if next_mature else Color("828d3b") if enabled else Color("242023"))
		owned = is_owned
		invested = amount
		mature = next_mature
		growth = float(amount) / maximum if enabled else 0.0
		var revealed: Array[String] = []
		if enabled:
			revealed = U.unlocked(form, amount)
		for id in nodes.keys():
			if id not in revealed:
				var node := nodes[id]
				nodes.erase(id)
				if reset_left > 0:
					node.mouse_filter = Control.MOUSE_FILTER_IGNORE
					node.hint = {}
					_remnants.append(node)
				else:
					node.free()
		for id in revealed:
			if not nodes.has(id):
				var point: Vector2 = POINTS[ids.find(id)]
				point = BASE + (point - BASE) * Vector2(profile.width, profile.height)
				var node := AbilityNode.new(id, profile.title, point, _grain, ids.find(id) * 0.35)
				if not animate:
					node.age = EMERGENCE
				nodes[id] = node
				add_child(node)
		if not animate:
			settle()
		tick(0.0)

	func _clear_remnants() -> void:
		for node in _remnants:
			node.free()
		_remnants.clear()
		reset_left = 0.0

	func settle() -> void:
		_clear_remnants()
		displayed = growth
		activity = 0.0
		for node in nodes.values():
			node.age = EMERGENCE
		tick(0.0)

	func tick(delta: float, feeding := 0.0) -> void:
		_clock += delta
		activity = maxf(feeding, move_toward(activity, 0.0, delta * 1.8))
		if reset_left > 0.0:
			reset_left = maxf(0.0, reset_left - delta)
			displayed = _reset_from * smoothstep(0.0, WITHER, reset_left)
			for node in _remnants:
				var fade := reset_left / WITHER
				node.modulate = Color(0.6, 0.48, 0.32, fade)
				node.scale = Vector2.ONE * fade
				node.position = BASE.lerp(node.anchor, fade) - node.size * 0.5
			if reset_left == 0.0:
				_clear_remnants()
		else:
			displayed = move_toward(displayed, growth, delta * 1.6)
		_bark.set_shader_parameter("growth", displayed)
		_bark.set_shader_parameter("clock", _clock)
		_bark.set_shader_parameter("activity", activity)
		_bark.set_shader_parameter("wither", float(reset_left > 0.0))
		_nucleus.set_shader_parameter("clock", _clock)
		_nucleus.set_shader_parameter("activity", activity)
		core.scale = Vector2.ONE * (1.0 + 0.06 * float(mature) + 0.035 * activity)
		for node in nodes.values():
			node.tick(delta, _clock)
		queue_redraw()

	func _draw() -> void:
		if maximum == 0 or not owned:
			return
		for i in 5 + roundi(activity * 9.0):
			var phase := fposmod(_clock * (0.21 + activity * 0.3) + i * 0.618, 1.0)
			var point := BASE + Vector2(sin(i * 5.0 + phase) * 63, 23 - phase * (46 + growth * 150))
			draw_rect(Rect2(point, Vector2.ONE * 2), Color(0.75, 0.8, 0.4, sin(phase * PI) * (0.32 + activity * 0.4)))


func _build_content() -> void:
	_wood.stream = WOOD_SOUND
	_wood.bus = &"UI"
	add_child(_wood)
	visibility_changed.connect(_settle_hidden)
	progression_changed.connect(_feed)
	var background := ColorRect.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = ART.FOG
	material.set_shader_parameter("aspect", ASPECT)
	background.material = material
	add_child(background)
	move_child(background, 0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var noise := FastNoiseLite.new()
	noise.seed = 3187
	noise.frequency = 0.024
	var grain := NoiseTexture2D.new()
	grain.width = 256
	grain.height = 256
	grain.seamless = true
	grain.noise = noise
	for form in U.ALL_FORMS:
		var tree := FormTree.new(form, grain)
		trees[form] = tree
		_overlay.add_child(tree)
		_bind_core(tree.core)


func _feed(change: Dictionary) -> void:
	if _starting_press:
		_wood.play()
	var tree := trees[change.form]
	tree.activity = 0.32 + 0.68 * absorption_rate / HOLD_RATES.back()[1]
	for crossing in change.crossings:
		tree.nodes[crossing.id].age = 0.0
	tree.tick(0.0)


func _settle_hidden() -> void:
	if not is_visible_in_tree():
		_wood.stop()
		for tree in trees.values():
			tree.settle()


func _process(delta: float) -> void:
	super._process(delta)
	if not is_visible_in_tree():
		return
	for tree in trees.values():
		var intensity := 0.0
		if is_holding() and tree.core == _held_core and absorption_rate > 0.0:
			intensity = 0.32 + 0.68 * absorption_rate / HOLD_RATES.back()[1]
		tree.tick(delta, intensity)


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
	# Refresh can end the hold before the accepted investment reaches _feed.
	_starting_press = _elapsed == 0.0
	investment_requested.emit(_held_core.get_parent().form, amount)
	_starting_press = false


func _view_changed() -> void:
	cancel_hold()
