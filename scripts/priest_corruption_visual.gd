extends Node2D
## Temporary stage 1 feedback. Nothing in the simulation reads these values.

const DETECTION_HOLD := 0.22
var _progress := 0.0
var _detecting := false
var _completion := 0.0

func _ready() -> void:
	z_index = 1
	set_physics_process(false)

func set_detection_progress(progress: float, detecting: bool) -> void:
	if _progress == progress and _detecting == detecting: return
	_progress = progress
	_detecting = detecting
	queue_redraw()

func detection_completed(_target: Node2D) -> void:
	_completion = DETECTION_HOLD
	set_physics_process(true)
	queue_redraw()

func clear() -> void:
	_completion = 0.0
	set_detection_progress(0.0, false)
	set_physics_process(false)
	queue_redraw()

func flash_target(target: Node2D) -> void:
	if is_instance_valid(target.interior_building): return
	var flash := Line2D.new()
	flash.width = 5.0
	flash.default_color = Color(1.0, 0.76, 0.28, 0.85)
	# Keep the flash above the status icon and outside the character sprite.
	flash.position = target.exposure_mark_position()
	flash.points = PackedVector2Array([Vector2(0, -18), Vector2(0, -6)])
	flash.z_index = 1
	target.add_child(flash)
	var fade := flash.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	fade.tween_property(flash, "modulate:a", 0.0, 0.32)
	fade.tween_callback(flash.queue_free)

func _physics_process(delta: float) -> void:
	_completion = maxf(_completion - delta, 0.0)
	if _completion == 0.0:
		set_physics_process(false)
		queue_redraw()

func _draw() -> void:
	if (not _detecting and _completion <= 0.0) or is_instance_valid(get_parent().interior_building): return
	var opening := 1.0 if _completion > 0.0 else _progress
	var height := lerpf(0.7, 4.5, opening)
	var outline := PackedVector2Array([Vector2(-8, 0), Vector2(0, -height), Vector2(8, 0), Vector2(0, height)])
	draw_colored_polygon(outline, Color(0.28, 0.13, 0.07, 0.95))
	outline.append(outline[0])
	draw_polyline(outline, Color(1.0, 0.78, 0.48), 1.0, true)
	draw_circle(Vector2.ZERO, minf(2.0, height), Color(1.0, 0.88, 0.62))
