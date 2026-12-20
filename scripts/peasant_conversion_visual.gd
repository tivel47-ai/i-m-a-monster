extends Sprite2D

signal finished
signal mutation_started

const PEASANT = preload("res://scripts/peasant_visual.gd")
const GUARD = preload("res://scripts/guard_visual.gd")
const CROSSBOW = preload("res://scripts/crossbow_guard_visual.gd")
const CHURCH_CHARACTER = preload("res://scripts/church_character_visual.gd")
const BRUTE = preload("res://scripts/brute_visual.gd")
const BRUTE_TRANSITION = preload("res://assets/sprites/characters/brute/conversion.png")
const ZOMBIE_ART = preload("res://assets/sprites/characters/ordinary_zombie/frames.gd")
const TRANSITION_ATLAS = preload("res://assets/sprites/characters/peasant/conversion.png")
const ARTISAN_ATLAS = preload("res://assets/sprites/characters/artisan/frames.png")
const ARTISAN_TRANSITION_ATLAS = preload("res://assets/sprites/characters/artisan/conversion.png")
const GUARD_TRANSITIONS := {
	GUARD.SPEAR: preload("res://assets/sprites/characters/guards/spear_conversion.png"),
	GUARD.SWORD: preload("res://assets/sprites/characters/guards/sword_conversion.png"),
	GUARD.SHIELD: preload("res://assets/sprites/characters/guards/shield_conversion.png"),
}
const CROSSBOW_TRANSITION = preload("res://assets/sprites/characters/guards/crossbow_conversion.png")
const PRIEST_TRANSITION = preload("res://assets/sprites/characters/priest/conversion.png")
const ESCORT_TRANSITION = preload("res://assets/sprites/characters/priest_escort/conversion.png")
const FRAME_COUNT := 24
const FRAMES_PER_SECOND := 11.0
const DURATION := FRAME_COUNT / FRAMES_PER_SECOND
const ATLAS_COLUMNS := 8
const INTRO_FRAME_COUNT := 11 # The final frame is the shared kneeling pose.
const VARIANT_START := 16
const VARIANT_FRAMES := 7
const NON_BASE_APPEARANCES := 3
const FIRST_VARIANT_CELL := FRAME_COUNT - 2
const SOUTHEAST := 1
const SOUTHWEST := 7
const BRUTE_CELL := Vector2(192, 176)
const BRUTE_ANCHOR := Vector2(96, 153)
const HUMAN_PIXEL_SCALE := PEASANT.WORLD_HEIGHT / PEASANT.FRAME_HEIGHT
const BRUTE_INTRO_FRAME_SECONDS := 0.09
const BRUTE_MUTATION_FRAMES := 16
const BRUTE_IDLE_FRAME := INTRO_FRAME_COUNT + BRUTE_MUTATION_FRAMES
# Hold the planted fist and the roar for longer, as in the approved preview.
const BRUTE_FRAME_SECONDS := [
	0.10, 0.085, 0.08, 0.09, 0.09, 0.095, 0.10, 0.105,
	0.09, 0.08, 0.075, 0.08, 0.155, 0.11, 0.11, 0.115, 0.125,
]
const KNEEL_GROWTH := [Vector2.ONE, Vector2(1.035, 1.025), Vector2(1.065, 1.065)]

var appearance: int = ZOMBIE_ART.Appearance.PLAIN
var is_brute := false
var faces_west := false
var is_artisan := false
var human_transition: Texture2D
var peasant_skin: int = PEASANT.SKINS.Variant.BROWN
var _elapsed := 0.0
var _frame := -1
var _brute_frame_end := BRUTE_INTRO_FRAME_SECONDS


func idle_direction() -> int:
	return SOUTHWEST if faces_west else SOUTHEAST


func use_resident_visual(body: Sprite2D, skin: int = PEASANT.SKINS.Variant.BROWN) -> void:
	if body is GUARD:
		human_transition = GUARD_TRANSITIONS[body.appearance]
	elif body is CROSSBOW:
		human_transition = CROSSBOW_TRANSITION
	elif body is CHURCH_CHARACTER:
		human_transition = ESCORT_TRANSITION if body.is_escort else PRIEST_TRANSITION
	else:
		is_artisan = body.name == &"ArtisanVisual"
		peasant_skin = skin


func _ready() -> void:
	centered = false
	region_enabled = true
	region_filter_clip_enabled = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	position.y += PEASANT.FEET_Y
	_show_frame(0)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if is_brute:
		_advance_brute()
		return
	var frame := mini(int(_elapsed * FRAMES_PER_SECOND), FRAME_COUNT - 1)
	if frame != _frame:
		_show_frame(frame)
	if _elapsed >= DURATION:
		set_physics_process(false)
		finished.emit()


func _advance_brute() -> void:
	while _elapsed >= _brute_frame_end:
		if _frame == BRUTE_IDLE_FRAME:
			set_physics_process(false)
			finished.emit()
			return
		var next := _frame + 1
		_show_frame(next)
		_brute_frame_end += (BRUTE_INTRO_FRAME_SECONDS if next < INTRO_FRAME_COUNT
			else BRUTE_FRAME_SECONDS[next - INTRO_FRAME_COUNT])


func _show_frame(frame: int) -> void:
	var begins_mutation := _frame < INTRO_FRAME_COUNT and frame >= INTRO_FRAME_COUNT
	_frame = frame
	offset = -PEASANT.ANCHOR
	scale = Vector2.ONE * HUMAN_PIXEL_SCALE
	if frame < INTRO_FRAME_COUNT:
		_show_human_frame(frame)
	elif is_brute:
		_show_brute_transition(frame - INTRO_FRAME_COUNT)
	else:
		_show_ordinary_transition(frame)
	if begins_mutation:
		mutation_started.emit()


func _show_human_frame(frame: int) -> void:
	if human_transition != null:
		_display_transition(human_transition, frame + (VARIANT_START if faces_west else 0), false)
	elif frame == 0:
		var neutral := ARTISAN_ATLAS if is_artisan else PEASANT.SKINS.atlas(peasant_skin, &"body", PEASANT.ATLAS)
		_display(neutral, Vector2(6, 1) if faces_west else Vector2(2, 0), false)
	else:
		var atlas := ARTISAN_TRANSITION_ATLAS if is_artisan else PEASANT.SKINS.atlas(peasant_skin, &"conversion", TRANSITION_ATLAS)
		_display_transition(atlas, frame - 1, faces_west)


func _show_ordinary_transition(frame: int) -> void:
	if frame < VARIANT_START:
		# The ordinary zombie starts rising from the last pose of the intro.
		_show_human_frame(frame)
	elif frame == FRAME_COUNT - 1:
		var views: Array = ZOMBIE_ART.VIEWS[appearance]
		var mirror := faces_west and views.size() == 2
		_display(views[3 if faces_west and not mirror else 0], Vector2.ZERO, mirror)
	elif appearance != ZOMBIE_ART.Appearance.PLAIN:
		var variant_row := appearance - 1 + (NON_BASE_APPEARANCES if faces_west else 0)
		var cell := FIRST_VARIANT_CELL + variant_row * VARIANT_FRAMES + frame - VARIANT_START
		_display_transition(TRANSITION_ATLAS, cell, false)
	else:
		_display_transition(TRANSITION_ATLAS, frame - 1, faces_west)


func _show_brute_transition(phase: int) -> void:
	if phase == BRUTE_MUTATION_FRAMES:
		var cell := BRUTE.first_idle_frame(idle_direction() * 2)
		@warning_ignore("integer_division")
		var row := cell / BRUTE.ART.COLUMNS
		texture = BRUTE.ART.VIEWS[0].texture
		region_rect = Rect2(Vector2(cell % BRUTE.ART.COLUMNS, row) * Vector2(BRUTE.ART.CELL), Vector2(BRUTE.ART.CELL))
		offset = -Vector2(BRUTE.ART.ANCHOR)
		scale = Vector2.ONE * (BRUTE.WORLD_HEIGHT / BRUTE.ART.STANDING_HEIGHT)
		flip_h = false
	elif (is_artisan or human_transition != null or PEASANT.SKINS.ATLASES.has(peasant_skin)) and phase < KNEEL_GROWTH.size():
		# The first growth beats still show the resident's own outfit.
		_show_human_frame(INTRO_FRAME_COUNT - 1)
		scale *= KNEEL_GROWTH[phase]
	else:
		@warning_ignore("integer_division")
		var row := phase / ATLAS_COLUMNS + (2 if faces_west else 0)
		texture = BRUTE_TRANSITION
		region_rect = Rect2(Vector2(phase % ATLAS_COLUMNS, row) * BRUTE_CELL, BRUTE_CELL)
		offset = -BRUTE_ANCHOR
		flip_h = false


func _display_transition(atlas: Texture2D, cell: int, mirror: bool) -> void:
	@warning_ignore("integer_division")
	var row := cell / ATLAS_COLUMNS
	_display(atlas, Vector2(cell % ATLAS_COLUMNS, row), mirror)


func _display(atlas: Texture2D, cell: Vector2, mirror: bool) -> void:
	texture = atlas
	region_rect = Rect2(cell * PEASANT.CELL, PEASANT.CELL)
	flip_h = mirror
