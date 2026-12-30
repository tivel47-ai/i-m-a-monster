extends Control

const ASPECT := 1672.0 / 941.0
const VIEW_PADDING := Vector2(112.0, 112.0)
const ZOOM_DEFAULT := 1.0
const ZOOM_MIN := 0.55
const ZOOM_MAX := 2.5
const ZOOM_STEP := 0.15

var camera_speed := 500.0
var navigation_enabled := true
var zoom := ZOOM_DEFAULT
var _view_center := Vector2(0.5, 0.5)
var _overlay: Control
# Bounds in normalized canvas coordinates, independent of resolution and zoom.
var content_bounds := Rect2(Vector2.ZERO, Vector2.ONE):
	set(value):
		content_bounds = value
		if is_instance_valid(_overlay):
			_update_view()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	_overlay = _layer(self)
	_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_build_content()
	resized.connect(_layout)
	visibility_changed.connect(_update_processing)
	_layout()
	_update_processing()


func _layer(parent: Node) -> Control:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(layer)
	return layer


func _build_content() -> void:
	pass


func reset_view() -> void:
	zoom = ZOOM_DEFAULT
	_view_center = Vector2(0.5, 0.5)
	_update_view()


func _layout() -> void:
	if not is_instance_valid(_overlay) or size.x <= 0.0 or size.y <= 0.0:
		return
	var height := minf(maxf(180.0, size.y - 176.0), maxf(320.0, size.x - 544.0) / ASPECT)
	_overlay.size = Vector2(height * ASPECT, height)
	_layout_content(height)
	_update_view()


func _layout_content(_height: float) -> void:
	pass


func _update_view() -> void:
	if size.x <= 0.0 or size.y <= 0.0 or _overlay.size.x <= 0.0 or _overlay.size.y <= 0.0:
		return
	var region := (content_bounds.size * _overlay.size).max(size) + VIEW_PADDING * 2.0
	var travel := (region - size / zoom).max(Vector2.ZERO) * 0.5 / _overlay.size
	var middle := content_bounds.get_center()
	_view_center = _view_center.clamp(middle - travel, middle + travel)
	var scaled_size := _overlay.size * zoom
	_overlay.scale = Vector2.ONE * zoom
	_overlay.position = (size * 0.5 - _view_center * scaled_size).round()
	_view_changed()
	# A stationary cursor may now be over different content.
	get_viewport().update_mouse_cursor_state.call_deferred()


func _view_changed() -> void:
	pass


func _gui_input(event: InputEvent) -> void:
	if not navigation_enabled or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom = minf(ZOOM_MAX, zoom + ZOOM_STEP)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom = maxf(ZOOM_MIN, zoom - ZOOM_STEP)
	else:
		return
	_update_view()
	accept_event()


func _update_processing() -> void:
	set_process(is_visible_in_tree())


func _process(delta: float) -> void:
	if navigation_enabled and _overlay.size.x > 0.0 and _overlay.size.y > 0.0:
		var direction := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
		if direction != Vector2.ZERO:
			_view_center += direction * camera_speed * delta / _overlay.size
			_update_view()
