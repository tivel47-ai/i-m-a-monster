extends Control

const TERRITORY := preload("res://scripts/infection_territory.gdshader")
const NUCLEUS := preload("res://scripts/infection_nucleus.gdshader")
const CELL := preload("res://scripts/infection_cell.gdshader")
# Distances are fractions of the unscaled canvas height.
const SPAN := 2.4
const INITIAL_RADIUS := 0.255
const MATURE_RADIUS := 0.91
const GROWTH_CURVE := 0.41
const EMERGENCE := 0.68
const EVOLUTION := 0.38
const WITHER := 1.5
const ABSORPTION := 1.0
const SPORES := 44
const BUBBLES := 12
const PARTICLE_COLOR := Color("bdc66c")
const CELL_SIZES := [0.09, 0.105, 0.12, 0.136, 0.152]

class Cell:
	extends ColorRect

	var rank := 0
	var maturity := 0.0
	var target := 0.0
	var extent := 0.0
	var remaining := 0.0
	var emerging := false
	var anchor: Vector2
	var shader: ShaderMaterial

	func _init(position_on_canvas: Vector2, tint: Color, shape: float, grain: Texture2D) -> void:
		anchor = position_on_canvas
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		shader = ShaderMaterial.new()
		shader.shader = CELL
		shader.set_shader_parameter("tint", tint)
		shader.set_shader_parameter("shape", shape)
		shader.set_shader_parameter("grain", grain)
		material = shader

	func settle() -> void:
		maturity = target
		extent = CELL_SIZES[rank - 1]
		remaining = 0.0
		emerging = false

	func develop(first: bool) -> void:
		emerging = first
		remaining = EMERGENCE if first else EVOLUTION
		if first:
			maturity = 0.0
			extent = CELL_SIZES[0]

	func render(height: float, clock: float, delta: float, fade: float) -> void:
		var duration := EMERGENCE if emerging else EVOLUTION
		remaining = maxf(0.0, remaining - delta)
		var stage := 1.0 - remaining / duration
		var flare := sin(PI * stage)
		var scale_factor := 1.0 + 0.1 * flare
		if emerging:
			scale_factor *= smoothstep(0.0, 0.84, stage)
		maturity = move_toward(maturity, target, delta * 3.0)
		extent = move_toward(extent, CELL_SIZES[rank - 1], delta * 0.2)
		size = Vector2.ONE * (height * extent * 2.0 * scale_factor * fade)
		position = anchor * height - size * 0.5
		shader.set_shader_parameter("fade", fade)
		shader.set_shader_parameter("clock", clock)
		shader.set_shader_parameter("maturity", maturity)
		shader.set_shader_parameter("flare", flare * fade)
		if remaining == 0.0:
			emerging = false


var cells: Dictionary[String, Cell] = {}
var remnants: Array[Cell] = []
var growth := 0.0
var target_growth := 0.0
var reset_left := 0.0
var clock := 0.0
var activity := 0.0
var rate := 0.0
var _peak_rate := 0.0
var pulse := 0.0
var _reset_from := 0.0
var _height := 0.0
var _radius := INITIAL_RADIUS
var _field := ShaderMaterial.new()
var _nucleus := ShaderMaterial.new()
var _grain := NoiseTexture2D.new()


func setup(core: TextureRect, peak_rate: float) -> void:
	_peak_rate = peak_rate
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var noise := FastNoiseLite.new()
	noise.seed = 3187
	noise.frequency = 0.024
	noise.fractal_octaves = 5
	_grain.width = 256
	_grain.height = 256
	_grain.seamless = true
	_grain.noise = noise
	_field.shader = TERRITORY
	_field.set_shader_parameter("grain", _grain)
	_field.set_shader_parameter("span", SPAN)
	var tissue := ColorRect.new()
	tissue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tissue.show_behind_parent = true
	tissue.material = _field
	add_child(tissue)
	tissue.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_nucleus.shader = NUCLEUS
	core.material = _nucleus
	visibility_changed.connect(_visibility_changed)


func layout(canvas: Vector2) -> void:
	_height = canvas.y
	size = Vector2.ONE * SPAN * _height
	position = (canvas - size) * 0.5
	_render(0.0)


func set_level(id: String, rank: int, maximum: int, offset: Vector2, tint: Color, shape: float) -> void:
	if rank == 0:
		if cells.has(id):
			remnants.append(cells[id])
			cells.erase(id)
		return
	if not cells.has(id):
		var cell := Cell.new(Vector2.ONE * SPAN * 0.5 + offset, tint, shape, _grain)
		cells[id] = cell
		add_child(cell)
	var node := cells[id]
	if node.rank != rank:
		node.rank = rank
		node.target = float(rank - 1) / maxi(1, maximum - 1)
		if not is_visible_in_tree():
			node.settle()


func set_investment(invested: int, maximum: int) -> void:
	target_growth = clampf(float(invested) / maxi(1, maximum), 0.0, 1.0)


func absorption_changed(active: bool, speed: float) -> void:
	rate = speed if active else 0.0


func progression_changed(change: Dictionary) -> void:
	match change.kind:
		"restore":
			_restore()
		"reset":
			if reset_left == 0.0 and (growth > 0.0 or not remnants.is_empty()):
				reset_left = WITHER
				_reset_from = growth
			pulse = 0.0
			rate = 0.0
		"investment":
			if reset_left > 0.0:
				_clear_remnants()
				growth = 0.0
			if change.accepted > 0:
				pulse = 1.0
				# A final accepted packet may have exhausted the balance and ended the hold.
				if rate > 0.0:
					activity = maxf(activity, sqrt(rate / _peak_rate))
			for crossing in change.crossings:
				var cell := cells[crossing.id]
				if crossing.level == cell.rank:
					cell.develop(crossing.level == 1)
	_render(0.0)


func _clear_remnants() -> void:
	for cell in remnants:
		cell.hide()
		cell.queue_free()
	remnants.clear()
	reset_left = 0.0


func _restore() -> void:
	_clear_remnants()
	growth = target_growth
	activity = 0.0
	pulse = 0.0
	rate = 0.0
	for cell in cells.values():
		cell.settle()
	_render(0.0)


func _visibility_changed() -> void:
	if not is_visible_in_tree():
		_restore()


func tick(delta: float) -> void:
	if not is_visible_in_tree():
		return
	clock += delta
	pulse = maxf(0.0, pulse - delta * 3.2)
	activity = move_toward(activity, 0.0, delta * 1.8)
	if reset_left > 0.0:
		reset_left = maxf(0.0, reset_left - delta)
		growth = _reset_from * smoothstep(0.0, WITHER, reset_left)
		if reset_left == 0.0:
			_clear_remnants()
	else:
		growth = lerpf(growth, target_growth, 1.0 - exp(-delta * 12.0))
		if absf(growth - target_growth) < 0.00001:
			growth = target_growth
	_render(delta)


func _render(delta: float) -> void:
	var response := ABSORPTION * (0.32 * pulse + 0.68 * activity)
	_radius = lerpf(INITIAL_RADIUS, MATURE_RADIUS, pow(growth, GROWTH_CURVE))
	_field.set_shader_parameter("radius", _radius)
	_field.set_shader_parameter("growth", growth)
	for surface in [_field, _nucleus]:
		surface.set_shader_parameter("clock", clock)
		surface.set_shader_parameter("activity", response)
	for cell in cells.values():
		cell.render(_height, clock, delta, 1.0)
	for cell in remnants:
		cell.render(_height, clock, delta, reset_left / WITHER)
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var density := 0.32 + 0.5 * growth + 0.18 * activity
	for index in roundi(SPORES * density):
		var seed := index * 0.618034
		var phase := fposmod(seed + clock * (0.09 + 0.09 * activity), 1.0)
		var direction := Vector2.from_angle(seed * TAU + 0.26 * sin(clock + index))
		var distance := _radius * (0.46 + 0.76 * phase)
		var point := center + direction * Vector2(1.12, 0.81) * distance * _height
		var alpha := sin(phase * PI) * (0.36 + activity * 0.24)
		draw_rect(Rect2(point.round(), Vector2.ONE * (2 + index % 3)), Color(PARTICLE_COLOR, alpha))
	for index in roundi(BUBBLES * (0.25 + 0.75 * activity)):
		var phase := fposmod(index * 0.618034 + clock * (0.38 + activity * 0.34), 1.0)
		var point := center + Vector2(0.22 * sin(index * 7.0), 0.19 - phase * 0.36) * _height
		var radius := (0.005 + 0.013 * phase) * _height
		var alpha := sin(phase * PI) * (0.42 + 0.4 * activity)
		draw_arc(point, radius, 0, TAU, 12, Color(PARTICLE_COLOR, alpha), 1.6)
	for cell in cells.values() + remnants:
		var density_factor := reset_left / WITHER if reset_left > 0.0 else 1.0
		for index in roundi((2.0 + 5.0 * cell.maturity) * density_factor):
			var phase := fposmod(index * 0.618034 + clock * 0.25, 1.0)
			var direction := Vector2.from_angle(index * 2.4 + clock * 0.16)
			var point: Vector2 = cell.position + cell.size * (Vector2.ONE * 0.5 + direction * (0.32 + phase * 0.28))
			draw_rect(Rect2(point.round(), Vector2.ONE * 3.0), Color(PARTICLE_COLOR, sin(phase * PI) * 0.6 * density_factor))
