extends "res://scripts/development_space.gd"

const HINTS := preload("res://scripts/zombie_perk_hints.gd")
const DARK := preload("res://scripts/dark_fantasy_theme.gd")

var core: TextureRect
var title: Label


func _build_content() -> void:
	# Stage 5.1: static preview. Only the existing ability information is interactive.
	core = TextureRect.new()
	core.texture = HINTS.CORE_ICON
	core.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	core.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	core.mouse_filter = Control.MOUSE_FILTER_PASS
	_overlay.add_child(core)
	title = Label.new()
	title.text = HINTS.core().title
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", DARK.TEXT)
	title.add_theme_color_override("font_outline_color", DARK.INK)
	title.add_theme_constant_override("outline_size", 6)
	_overlay.add_child(title)


func _layout_content(height: float) -> void:
	core.size = Vector2(0.468, 0.356) * height
	core.position = (_overlay.size - core.size) * 0.5
	title.add_theme_font_size_override("font_size", clampi(roundi(height * 0.05), 19, 30))
	title.size = Vector2(_overlay.size.x, 0.0)
	title.position = Vector2(0.0, core.position.y + core.size.y)
