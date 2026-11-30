extends Sprite2D
## Reads detection progress and success events from PriestAI.

const EYE := preload("res://assets/sprites/effects/priest/detection_of_corruption_eye.png")
const MALEDICTUM_BEAM := preload("res://scripts/maledictum_beam_visual.gd")
const DETECTION_HOLD := 0.22
const COMPLETED_FRAME := 11
var _progress := 0.0
var _detecting := false
var _completion := 0.0


func _ready() -> void:
	texture = EYE
	hframes = 4
	vframes = 3
	scale = Vector2.ONE * 0.25
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	z_index = 1
	get_parent().interior_changed.connect(_refresh_eye)
	_refresh_eye()
	set_physics_process(false)


func set_detection_progress(progress: float, detecting: bool) -> void:
	if _progress == progress and _detecting == detecting: return
	_progress = progress
	_detecting = detecting
	_refresh_eye()


func detection_completed(_target: Node2D) -> void:
	_completion = DETECTION_HOLD
	set_physics_process(true)
	_refresh_eye()


func clear() -> void:
	_completion = 0.0
	_progress = 0.0
	_detecting = false
	set_physics_process(false)
	_refresh_eye()


func flash_target(target: Node2D) -> void:
	if is_instance_valid(target.interior_building): return
	var beam := MALEDICTUM_BEAM.new()
	beam.name = "MaledictumBeam"
	target.add_child(beam)


func _physics_process(delta: float) -> void:
	_completion = maxf(_completion - delta, 0.0)
	if _completion == 0.0:
		set_physics_process(false)
		_refresh_eye()


func _refresh_eye() -> void:
	visible = (_detecting or _completion > 0.0) and not is_instance_valid(get_parent().interior_building)
	if _completion > 0.0:
		frame = COMPLETED_FRAME
	else:
		frame = mini(COMPLETED_FRAME - 1, floori(clampf(_progress, 0.0, 1.0) * COMPLETED_FRAME))
