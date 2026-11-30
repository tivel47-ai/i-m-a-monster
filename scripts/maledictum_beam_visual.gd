extends Node2D
## Exterior-only visual started after Maledictum has already taken effect.

const FLOW := preload("res://scripts/maledictum_flow.gdshader")
const BODY_LIGHT := preload("res://scripts/maledictum_body_light.gdshader")
const HUMAN_VISUAL := preload("res://scripts/peasant_visual.gd")
const DESCENT_SECONDS := 1.38
const TOTAL_SECONDS := 2.45
const FEET_Y := HUMAN_VISUAL.FEET_Y
const SPARK_COUNT := 26
const SPARK_GOLD := Color("ffe4a8")

var _elapsed := 0.0
var _head_y: float
var _top_y: float
var _front_y: float
var _flow_opacity: float
var _body_light := Sprite2D.new()
var _flow := Polygon2D.new()
var _near_flow := Polygon2D.new()
var _back_sparks := Node2D.new()
var _light_material := ShaderMaterial.new()
var _flow_materials: Array[ShaderMaterial] = []
var _sparks: Array[Vector4] = []


func _ready() -> void:
	var target := get_parent()
	# The seal sits 19 units above the bar. Start the near curtain below the 2.6-unit bar.
	_head_y = target.exposure_mark_position().y + 22.0
	_top_y = _head_y - 61.0
	var flow_bounds := PackedVector2Array([
		Vector2(-23.0, _top_y), Vector2(23.0, _top_y),
		Vector2(23.0, FEET_Y + 5.0), Vector2(-23.0, FEET_Y + 5.0),
	])
	for layer in [_flow, _near_flow]:
		var material := ShaderMaterial.new()
		material.shader = FLOW
		material.set_shader_parameter("top_y", _top_y)
		material.set_shader_parameter("head_y", _head_y)
		material.set_shader_parameter("feet_y", FEET_Y)
		material.set_shader_parameter("near_side", layer == _near_flow)
		layer.material = material
		layer.polygon = flow_bounds
		_flow_materials.append(material)
	_flow.show_behind_parent = true
	_back_sparks.show_behind_parent = true
	_back_sparks.draw.connect(_draw_sparks.bind(_back_sparks, false))
	# The main curtain sits behind the actor and indicators. The near curtain begins at the shoulders.
	target.add_child(_flow)
	target.add_child(_back_sparks)
	add_child(_near_flow)
	_light_material.shader = BODY_LIGHT
	_body_light.material = _light_material
	add_child(_body_light)
	visibility_changed.connect(_refresh_back_layers)
	var random := RandomNumberGenerator.new()
	random.seed = 42004
	for index in SPARK_COUNT:
		var side := -1.0 if index % 2 == 0 else 1.0
		_sparks.append(Vector4(
			random.randf_range(0.10, 1.62), random.randf_range(0.48, 0.94),
			side * random.randf_range(2.0, 15.0), random.randf_range(0.29, 0.69)
		))
	target.interior_changed.connect(_check_exterior)
	target.died.connect(_on_target_lost)
	target.converted.connect(_on_target_lost)
	_update_flow()


func _exit_tree() -> void:
	for effect in [_flow, _back_sparks]:
		if is_instance_valid(effect) and not effect.is_queued_for_deletion():
			effect.queue_free()


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= TOTAL_SECONDS:
		_finish()
		return
	_update_flow()


func _update_flow() -> void:
	var descent := ease(clampf(_elapsed / DESCENT_SECONDS, 0.0, 1.0), -1.45)
	_front_y = lerpf(_top_y + 12.0, FEET_Y + 2.0, descent)
	_flow_opacity = smoothstep(0.12, 0.94, _elapsed) * (1.0 - smoothstep(1.19, 2.28, _elapsed))
	for material in _flow_materials:
		material.set_shader_parameter("front_y", _front_y)
		material.set_shader_parameter("elapsed", _elapsed)
		material.set_shader_parameter("strength", _flow_opacity)
	_update_body_light()
	_back_sparks.queue_redraw()
	queue_redraw()


func _update_body_light() -> void:
	var body: Sprite2D = get_parent().body_visual_sprite()
	_body_light.visible = is_instance_valid(body) and body.is_visible_in_tree()
	if not _body_light.visible:
		return
	_body_light.texture = body.texture
	_body_light.hframes = body.hframes
	_body_light.vframes = body.vframes
	_body_light.frame = body.frame
	_body_light.region_enabled = body.region_enabled
	_body_light.region_rect = body.region_rect
	_body_light.region_filter_clip_enabled = body.region_filter_clip_enabled
	_body_light.centered = body.centered
	_body_light.offset = body.offset
	_body_light.flip_h = body.flip_h
	_body_light.flip_v = body.flip_v
	_body_light.texture_filter = body.texture_filter
	_body_light.transform = body.transform
	_light_material.set_shader_parameter("body_to_effect", Transform3D(
		Vector3(body.transform.x.x, body.transform.x.y, 0.0),
		Vector3(body.transform.y.x, body.transform.y.y, 0.0),
		Vector3(0, 0, 1), Vector3(body.position.x, body.position.y, 0.0)
	))
	_light_material.set_shader_parameter("sprite_up_uv", 1.0 if body.flip_v else -1.0)
	_light_material.set_shader_parameter("head_y", _head_y)
	_light_material.set_shader_parameter("front_y", _front_y)
	_light_material.set_shader_parameter("strength", _flow_opacity)


func _draw() -> void:
	_draw_sparks(self, true)


func _draw_sparks(canvas: Node2D, foreground: bool) -> void:
	for index in _sparks.size():
		var spark := _sparks[index]
		# The first motes precede the light. The rest peel off and fall around the body.
		var age := (_elapsed - spark.x) / spark.y
		if age <= 0.0 or age >= 1.0:
			continue
		var start_y := lerpf(_top_y + 12.0, _head_y + 6.0, clampf(spark.x / 1.5, 0.0, 1.0))
		var end_y := minf(start_y + 19.0 + 29.0 * spark.w, FEET_Y + 1.0)
		var y := lerpf(start_y, end_y, age)
		var x := spark.z * lerpf(0.7, 1.12, age) + sin(age * PI + float(index)) * 1.8
		var front := y >= _head_y + 2.0 and index % 3 != 0
		if front != foreground:
			continue
		var alpha := sin(age * PI) * (1.0 - smoothstep(1.84, TOTAL_SECONDS, _elapsed))
		var at := Vector2(x, y)
		var size := spark.w * 1.65
		canvas.draw_rect(Rect2(at - Vector2.ONE * (size * 1.1), Vector2.ONE * (size * 2.2)),
			Color(SPARK_GOLD, alpha * 0.10))
		canvas.draw_rect(Rect2(at - Vector2.ONE * (size * 0.5), Vector2.ONE * size),
			Color(SPARK_GOLD, alpha * 0.86))
		if index % 5 == 0:
			var arm := size * 1.3
			canvas.draw_line(at - Vector2(arm, 0), at + Vector2(arm, 0), Color(SPARK_GOLD, alpha * 0.43), 0.42, true)
			canvas.draw_line(at - Vector2(0, arm), at + Vector2(0, arm), Color(SPARK_GOLD, alpha * 0.52), 0.42, true)


func _check_exterior() -> void:
	if is_instance_valid(get_parent().interior_building):
		_finish()


func _refresh_back_layers() -> void:
	_flow.visible = visible
	_back_sparks.visible = visible


func _on_target_lost(_target: Node) -> void:
	_finish()


func _finish() -> void:
	hide()
	set_physics_process(false)
	queue_free()
