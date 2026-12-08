extends Control

signal mission_requested(id: String)

class SiteButton:
	extends Button

	var outline := PackedVector2Array()

	func _has_point(point: Vector2) -> bool:
		return Geometry2D.is_point_in_polygon(point, outline)

const CATALOG = preload("res://scripts/mission_catalog.gd")
const THEME = preload("res://scripts/dark_fantasy_theme.gd")
const SETTINGS = preload("res://scripts/game_settings.gd")
const REGION_SIZE := Vector2(1672, 941)
const REGION_PIXELS_PER_UNIT := 4096.0 / REGION_SIZE.x
const REGIONS := [
	{
		"frame": Rect2(Vector2.ZERO, REGION_SIZE),
		"path": "res://assets/maps/world/atlas.png",
	},
	{
		"frame": Rect2(Vector2(0, -REGION_SIZE.y), REGION_SIZE),
		"path": "res://assets/maps/world/north-fjords.png",
	},
	{
		"frame": Rect2(Vector2(REGION_SIZE.x, -REGION_SIZE.y), REGION_SIZE),
		"path": "res://assets/maps/world/lake-kingdom.png",
	},
	{
		"frame": Rect2(Vector2(REGION_SIZE.x, 0), REGION_SIZE),
		"path": "res://assets/maps/world/eastern-march.png",
	},
]
const LANDMARKS := {
	"Гавань": Vector2(209, 423),
	"Горный замок": Vector2(567, 165),
	"Лесная слобода": Vector2(507, 344),
	"Поселение на террасах": Vector2(886, 326),
	"Застава у перевала": Vector2(1194, 175),
	"Город у слияния рек": Vector2(1187, 494),
	"Дальняя башня": Vector2(1558, 292),
	"Мельница": Vector2(719, 816),
	"Затопленное аббатство": Vector2(1328, 724),
	"Рыбацкие острова": Vector2(415, -222),
	"Каменные ворота": Vector2(930, -286),
	"Крепость у фьорда": Vector2(1030, -600),
	"Озёрная столица": Vector2(2690, -435),
	"Мельничные поля": Vector2(2090, -380),
	"Башня у ущелья": Vector2(3210, -208),
	"Пограничный форт": Vector2(3100, 179),
	"Мостовой посад": Vector2(2510, 457),
	"Деревня на сваях": Vector2(2585, 830),
}
const INITIAL_ZOOM := 1.0
const MIN_ZOOM := 0.72
const MAX_ZOOM := 6.60
const APPROACH_ZOOM := 5.70
const BROWSE_PIXELS_PER_TEXEL := 1.04
const APPROACH_PIXELS_PER_TEXEL := 1.12
const LANDMARK_LABEL_ZOOM := 2.64

var camera_speed := 500.0
var camera_center := Vector2.ZERO
var camera_zoom := INITIAL_ZOOM
var _bounds := Rect2()
var _browsing := false
var _markers: Dictionary = {}
var _landmark_labels: Dictionary = {}
var _region_textures: Dictionary[String, Texture2D] = {}
var _departure := Vector3.ZERO
var _approached := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for region in REGIONS:
		_bounds = _bounds.merge(region.frame) if _bounds.has_area() else region.frame
	for id: String in CATALOG.MISSIONS:
		if CATALOG.MISSIONS[id].has("world_site"):
			_add_marker(id, CATALOG.MISSIONS[id])
	for location: String in LANDMARKS:
		var label := Label.new()
		label.text = location
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_color", THEME.TEXT)
		label.add_theme_color_override("font_outline_color", THEME.INK)
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_font_size_override("font_size", THEME.COMPACT_SIZE)
		add_child(label)
		_landmark_labels[location] = label
	resized.connect(_on_resize)
	reset_camera()

func _add_marker(id: String, mission: Dictionary) -> void:
	var picture := SiteButton.new()
	picture.flat = true
	picture.focus_mode = Control.FOCUS_NONE
	picture.accessibility_name = mission.name
	picture.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var transparent := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		picture.add_theme_stylebox_override(state, transparent)
	picture.pressed.connect(mission_requested.emit.bind(id))
	add_child(picture)

	var plaque := Button.new()
	plaque.text = mission.name
	plaque.custom_minimum_size = Vector2(0, 34)
	plaque.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	plaque.add_theme_stylebox_override("normal", THEME.surface(Color("191611ed"), Color("746043"), 8))
	plaque.add_theme_stylebox_override("hover", THEME.surface(Color("33291b"), Color("ad9060"), 8))
	var focus := THEME.surface(Color.TRANSPARENT, Color("bda474"), 8)
	focus.set_border_width_all(2)
	plaque.add_theme_stylebox_override("focus", focus)
	for button: Button in [picture, plaque]:
		button.mouse_entered.connect(queue_redraw)
		button.mouse_exited.connect(queue_redraw)
	plaque.pressed.connect(mission_requested.emit.bind(id))
	add_child(plaque)
	_markers[id] = { "picture": picture, "plaque": plaque }

func marker_button(id: String) -> Button:
	return _markers.get(id, {}).get("plaque")

func prepare_regions() -> void:
	for region in REGIONS:
		var path: String = region.path
		if not _region_textures.has(path) and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path, "Texture2D")

func _region_texture(path: String) -> Texture2D:
	if not _region_textures.has(path):
		var status := ResourceLoader.load_threaded_get_status(path)
		var texture: Texture2D
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or status == ResourceLoader.THREAD_LOAD_LOADED:
			texture = ResourceLoader.load_threaded_get(path) as Texture2D
		else:
			texture = load(path) as Texture2D
		if texture != null:
			_region_textures[path] = texture
	return _region_textures.get(path)

func set_browsing(enabled: bool) -> void:
	_browsing = enabled
	_refresh()

func is_approached() -> bool:
	return _approached

func reset_camera() -> void:
	_approached = false
	_set_browse_view(_bounds.get_center(), INITIAL_ZOOM)

func cancel_approach() -> void:
	if not _approached:
		return
	_approached = false
	_set_browse_view(Vector2(_departure.x, _departure.y), _departure.z)

func enqueue_approach(tween: Tween, site: Dictionary) -> void:
	_departure = Vector3(camera_center.x, camera_center.y, camera_zoom)
	_approached = true
	var target: Vector2 = site.target
	var zoom := maxf(APPROACH_ZOOM, camera_zoom * 1.075)
	tween.tween_method(_set_view, _departure, Vector3(target.x, target.y, zoom), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func enqueue_return(tween: Tween) -> void:
	var from := Vector3(camera_center.x, camera_center.y, camera_zoom)
	var zoom := minf(_departure.z, _max_browse_zoom())
	var center := _clamp_center(Vector2(_departure.x, _departure.y), zoom)
	var to := Vector3(center.x, center.y, zoom)
	tween.tween_method(_set_view, from, to, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(cancel_approach)

func _process(delta: float) -> void:
	if not _browsing or not is_visible_in_tree():
		return
	var direction := Input.get_vector(&"camera_left", &"camera_right", &"camera_up", &"camera_down")
	if direction != Vector2.ZERO:
		_set_browse_view(camera_center + direction * camera_speed * delta / _scale(), camera_zoom)

func _gui_input(event: InputEvent) -> void:
	if _browsing and event is InputEventMouseButton and _handle_zoom(event, event.position):
		accept_event()

func _unhandled_key_input(event: InputEvent) -> void:
	if _browsing and is_visible_in_tree() and _handle_zoom(event, size * 0.5):
		get_viewport().set_input_as_handled()

func _handle_zoom(event: InputEvent, anchor: Vector2) -> bool:
	var direction := int(event.is_action_pressed(SETTINGS.CAMERA_ZOOM_IN)) \
		- int(event.is_action_pressed(SETTINGS.CAMERA_ZOOM_OUT))
	if direction == 0:
		return false
	var zoom := clampf(camera_zoom * pow(1.18, direction), MIN_ZOOM, _max_browse_zoom())
	var point := (anchor - size * 0.5) / _base_scale()
	_set_browse_view(camera_center + point * (1.0 / camera_zoom - 1.0 / zoom), zoom)
	return true

func _on_resize() -> void:
	if not _approached:
		_set_browse_view(camera_center, camera_zoom)
	else:
		_set_view(Vector3(camera_center.x, camera_center.y, camera_zoom))

func _set_browse_view(center: Vector2, zoom: float) -> void:
	zoom = clampf(zoom, MIN_ZOOM, _max_browse_zoom())
	var clamped := _clamp_center(center, zoom)
	_set_view(Vector3(clamped.x, clamped.y, zoom))

func _set_view(view: Vector3) -> void:
	camera_center = Vector2(view.x, view.y)
	camera_zoom = minf(view.z, _texel_zoom_limit(APPROACH_PIXELS_PER_TEXEL)) if _approached else view.z
	_refresh()

func _clamp_center(center: Vector2, zoom: float) -> Vector2:
	var half := (size / (_base_scale() * zoom) * 0.5).min(_bounds.size * 0.5)
	return center.clamp(_bounds.position + half, _bounds.end - half)

func _base_scale() -> float:
	return maxf(0.001, minf(size.x / _bounds.size.x, size.y / _bounds.size.y))

func _texel_zoom_limit(pixels_per_texel: float) -> float:
	var stretch := get_window().get_stretch_transform().get_scale()
	var window_scale := maxf(maxf(stretch.x, stretch.y), 0.001)
	return maxf(MIN_ZOOM, REGION_PIXELS_PER_UNIT * pixels_per_texel / (_base_scale() * window_scale))

func _max_browse_zoom() -> float:
	return minf(MAX_ZOOM, _texel_zoom_limit(BROWSE_PIXELS_PER_TEXEL))

func _scale() -> float:
	return _base_scale() * camera_zoom

func _screen_point(point: Vector2) -> Vector2:
	return size * 0.5 + (point - camera_center) * _scale()

func _screen_rect(rect: Rect2) -> Rect2:
	var start := _screen_point(rect.position)
	return Rect2(start, _screen_point(rect.end) - start)

func _refresh() -> void:
	queue_redraw()
	var viewport_rect := Rect2(Vector2.ZERO, size)
	for id: String in _markers:
		var site: Dictionary = CATALOG.MISSIONS[id].world_site
		var marker: Dictionary = _markers[id]
		var picture: SiteButton = marker.picture
		var bounds := Rect2(_screen_point(site.outline[0]), Vector2.ZERO)
		var points := PackedVector2Array()
		for corner: Vector2 in site.outline:
			var screen_corner := _screen_point(corner)
			points.append(screen_corner)
			bounds = bounds.expand(screen_corner)
		for i in points.size():
			points[i] -= bounds.position
		picture.outline = points
		picture.position = bounds.position
		picture.size = bounds.size
		picture.visible = _browsing and viewport_rect.intersects(bounds)
		var plaque: Button = marker.plaque
		var label_point := _screen_point(site.label_position)
		plaque.size = plaque.get_combined_minimum_size()
		plaque.position = label_point - Vector2(plaque.size.x * 0.5, 0.0)
		plaque.visible = _browsing and viewport_rect.encloses(Rect2(plaque.position, plaque.size))
	var landmark_zoom := minf(LANDMARK_LABEL_ZOOM, _max_browse_zoom())
	for location: String in _landmark_labels:
		var label: Label = _landmark_labels[location]
		var position_on_map := _screen_point(LANDMARKS[location])
		label.size = label.get_combined_minimum_size()
		label.position = position_on_map - Vector2(label.size.x * 0.5, 0.0)
		label.visible = _browsing and camera_zoom >= landmark_zoom - 0.0001 \
			and viewport_rect.encloses(Rect2(label.position, label.size))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101412"))
	for region in REGIONS:
		var rect := _screen_rect(region.frame)
		if rect.intersects(Rect2(Vector2.ZERO, size)):
			var texture := _region_texture(region.path)
			if texture != null:
				draw_texture_rect(texture, rect, false)
	if _browsing:
		for marker: Dictionary in _markers.values():
			var picture: SiteButton = marker.picture
			if not picture.visible or not (picture.is_hovered() or marker.plaque.is_hovered()):
				continue
			var contour := PackedVector2Array()
			for point in picture.outline:
				contour.append(point + picture.position)
			contour.append(contour[0])
			draw_polyline(contour, Color(0.95, 0.55, 0.21, 0.13), 8.0, true)
			draw_polyline(contour, Color(1.0, 0.69, 0.32, 0.23), 4.0, true)
			draw_polyline(contour, Color(1.0, 0.82, 0.53, 0.66), 1.3, true)
