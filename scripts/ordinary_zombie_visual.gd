extends Sprite2D

signal death_finished

const ATTACK_CYCLE = preload("res://scripts/attack_cycle.gd")
const ART = preload("res://assets/sprites/characters/ordinary_zombie/frames.gd")
const EYES = preload("res://scripts/horde_fury_eyes.gd")
# Match the peasant's pixels-to-world ratio. The slouched stance is 4 px shorter.
const PIXEL_SCALE := 25.2 / 100.0
const FEET_Y := 5.5
const HEALTH_BAR_Y := FEET_Y - ART.STANDING_HEIGHT * PIXEL_SCALE - 7.0
const DIRECTION_STEP := TAU / 8.0
const TURN_HYSTERESIS := deg_to_rad(3.0)
const TURN_STEP_TIME := 0.045
const MOVE_THRESHOLD := 4.0
const HURT_TIME := 0.30
const DEATH_TIME := 0.80
# The two falls have different weight-bearing poses. Each pair is the
# normalized start time and the atlas column for that part of the rise.
const RISE_FORWARD := [[0.0, 5], [0.12, 4], [0.34, 3], [0.63, 2], [0.83, 1], [0.96, 0]]
const RISE_BACK := [[0.0, 5], [0.1, 4], [0.28, 3], [0.52, 2], [0.72, 1], [0.94, 0]]

var appearance := 0
var starting_idle_direction := -1

var _actor: CharacterBody2D
var _timer: ATTACK_CYCLE
var _last_position: Vector2
var _direction := 1 # S, SE, E, NE, N, NW, W, SW
var _desired_direction := 1
var _turn_time := 0.0
var _moving := false
var _stride := 0.0
var _idle_time := 0.0
var _next_attack := 0
var _death_row: int = ART.Clip.DEATH_FORWARD
var _clip_row := -1
var _clip_first := 0
var _clip_time := 0.0
var _clip_duration := 0.0
var grasp_phase := &""
var grasp_reaction := &""
var _eye_material: ShaderMaterial
var horde_fury_glow := 0.0


func _ready() -> void:
	_actor = get_parent() as CharacterBody2D
	_timer = _actor.get_node("EncounterAttackTimer") as ATTACK_CYCLE
	_last_position = _actor.global_position
	var variation := RandomNumberGenerator.new()
	variation.seed = _actor.get_instance_id()
	_next_attack = variation.randi_range(0, ART.WINDUP_TIMES.size() - 1)
	_death_row = ART.Clip.DEATH_FORWARD + variation.randi_range(0, 1)
	_setup_sprite()
	if starting_idle_direction >= 0:
		_direction = starting_idle_direction
		_desired_direction = _direction
		_show_idle()
	else:
		_show_turn()


func _setup_sprite() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	centered = false
	region_enabled = true
	region_filter_clip_enabled = true
	position.y = FEET_Y
	offset = -ART.ANCHOR
	scale = Vector2.ONE * PIXEL_SCALE


func _physics_process(delta: float) -> void:
	var displacement := _actor.global_position - _last_position
	_last_position = _actor.global_position
	if grasp_phase != &"":
		return
	var opponent: Variant = _actor.get("aggro_target")
	var windup := _windup_progress(opponent)
	if _clip_row == ART.Clip.HURT and windup >= 0.0:
		_clip_row = -1
	if _clip_row >= 0 and _advance_clip(delta):
		return

	var distance := displacement.length()
	var speed := distance / delta
	var moving := speed >= MOVE_THRESHOLD and distance < ART.STANDING_HEIGHT * PIXEL_SCALE
	var base_speed := float(_actor.get("move_speed"))
	var rushing: bool = moving and speed >= base_speed * _actor.run_speed_factor * 0.94 and (
		is_instance_valid(opponent) or speed > base_speed * 1.08)
	if moving != _moving:
		_moving = moving
		_idle_time = 0.0
		if moving:
			_stride = 0.0
	if moving:
		var cycle_distance := ART.RUSH_DISTANCE if rushing else ART.WALK_DISTANCE
		_stride = fposmod(_stride + distance / cycle_distance, 1.0)

	if is_instance_valid(opponent) and (windup >= 0.0 or not moving):
		_aim(opponent.global_position - _actor.global_position)
	elif moving:
		_aim(displacement)
	if _advance_turn(delta):
		_show_turn()
	elif windup >= 0.0:
		_show_cycle(ART.Clip.SWIPE + _next_attack, mini(int(windup * ART.CONTACT_FRAME), ART.CONTACT_FRAME - 1))
	elif moving:
		var frame := int(_stride * ART.FRAME_COUNT) if rushing else ART.walk_frame(_stride)
		_show_cycle(ART.Clip.RUSH if rushing else ART.Clip.WALK, frame)
	else:
		_idle_time += delta
		_show_idle()


func vision_direction() -> int:
	return _direction


func set_horde_fury_glow(intensity: float) -> void:
	horde_fury_glow = intensity
	if intensity == 0.0:
		material = null
		return
	if _eye_material == null:
		_eye_material = ShaderMaterial.new()
		_eye_material.shader = EYES.SHADER
	_eye_material.set_shader_parameter("intensity", intensity)
	EYES.place(self, _eye_material)


func show_grasp(phase: StringName, direction: Vector2, elapsed: float, reaction: StringName, reach := 0.0) -> void:
	grasp_phase = phase
	grasp_reaction = reaction
	_clip_row = -1
	_aim(direction, false)
	_direction = _desired_direction
	_turn_time = 0.0
	var frame := ART.CONTACT_FRAME
	var lean := 0.0
	var shift := 0.0
	if phase == &"lunge":
		frame = mini(ART.CONTACT_FRAME, int(elapsed * 19.0))
		lean = 0.16
		shift = 1.5
	elif phase == &"release":
		var recoil := sin(PI * elapsed)
		frame = 3 + mini(2, int(elapsed * 3.0))
		lean = -0.29 * recoil
		shift = -4.5 * recoil
	else:
		lean = 0.08 + 0.18 * reach + sin(elapsed * TAU * 3.0) * 0.04
		shift = -2.0 + reach * 2.0
		if reaction == &"bitten":
			lean = 0.22
			shift = -1.0
		elif reaction != &"":
			frame = 2
			lean = -0.08
			shift = -2.8
	_show_cycle(ART.Clip.REACH, frame)
	rotation = direction.x * lean
	position = Vector2(0, FEET_Y) + direction * shift
	scale.y = PIXEL_SCALE * (1.0 - 0.18 * maxf(0.0, lean))


func end_grasp(reason: StringName) -> void:
	grasp_phase = &""
	grasp_reaction = &""
	position = Vector2(0, FEET_Y)
	rotation = 0.0
	_last_position = _actor.global_position
	if reason in [&"missed", &"obstructed", &"block", &"evade"]:
		_start_clip(ART.Clip.REACH, ART.CONTACT_FRAME, 0.14)
	else:
		_show_turn()


func play_attack(direction: Vector2, interval: float) -> void:
	if _clip_row >= ART.Clip.DEATH_FORWARD:
		return
	_aim(direction, false)
	_direction = _desired_direction
	_turn_time = 0.0
	_start_clip(ART.Clip.SWIPE + _next_attack, ART.CONTACT_FRAME, minf(0.33, interval * 0.44))
	_next_attack = (_next_attack + 1) % ART.WINDUP_TIMES.size()


func play_hurt() -> void:
	if _clip_row < 0 and _windup_progress(_actor.get("aggro_target")) < 0.0:
		_start_clip(ART.Clip.HURT, 0, HURT_TIME)


func play_death() -> void:
	_start_clip(_death_row, 0, DEATH_TIME)


func show_resurrection(progress: float) -> void:
	# A large simulation step can cross the fall and the wait in one update.
	if is_physics_processing():
		_clip_time = _clip_duration
		_advance_clip(0.0)
	var forward := _death_row == ART.Clip.DEATH_FORWARD
	var poses := RISE_FORWARD if forward else RISE_BACK
	var index := 0
	while index + 1 < poses.size() and progress >= poses[index + 1][0]:
		index += 1
	_show_cycle(_death_row, poses[index][1])
	# Shift weight over the planted hands, then straighten over the feet.
	var facing := 1.0 if _direction < 4 else -1.0
	var effort := sin(PI * progress)
	var brace := smoothstep(0.0, 0.32, progress) * (1.0 - smoothstep(0.52, 0.9, progress))
	var lean := -0.07 if forward else 0.15
	rotation = facing * (lean * brace + 0.08 * sin(progress * TAU) * effort)
	scale.y = PIXEL_SCALE * (1.0 - 0.07 * effort)
	position = Vector2(facing * (1.1 if forward else -1.4) * brace, FEET_Y)


func resume_living() -> void:
	position = Vector2(0, FEET_Y)
	rotation = 0.0
	scale = Vector2.ONE * PIXEL_SCALE
	_clip_row = -1
	_idle_time = 0.0
	_moving = false
	_last_position = _actor.global_position
	_show_idle()
	set_physics_process(true)


func _windup_progress(opponent: Variant) -> float:
	if not is_instance_valid(opponent) or _timer.is_stopped():
		return -1.0
	if _timer.windup > 0.0:
		return _timer.windup_progress()
	var windup := minf(float(ART.WINDUP_TIMES[_next_attack]), _timer.wait_time * 0.46)
	return 1.0 - _timer.time_left / windup


func _start_clip(row: int, first: int, duration: float) -> void:
	_clip_row = row
	_clip_first = first
	_clip_time = 0.0
	_clip_duration = duration
	_idle_time = 0.0
	_show_cycle(row, first)


func _advance_clip(delta: float) -> bool:
	_clip_time += delta
	if _clip_time < _clip_duration:
		var frame := _clip_first + int(_clip_time / _clip_duration * (ART.FRAME_COUNT - _clip_first))
		_show_cycle(_clip_row, frame)
		return true
	if _clip_row >= ART.Clip.DEATH_FORWARD:
		_show_cycle(_clip_row, ART.FRAME_COUNT - 1)
		set_physics_process(false)
		death_finished.emit()
		return true
	_clip_row = -1
	return false


func _aim(direction: Vector2, use_hysteresis := true) -> void:
	if direction.is_zero_approx():
		return
	var angle := PI / 2.0 - direction.angle()
	if not use_hysteresis or absf(angle_difference(_desired_direction * DIRECTION_STEP, angle)) > DIRECTION_STEP * 0.5 + TURN_HYSTERESIS:
		_desired_direction = posmod(roundi(angle / DIRECTION_STEP), 8)


func _advance_turn(delta: float) -> bool:
	if _direction == _desired_direction:
		_turn_time = 0.0
		return false
	_turn_time += delta
	if _turn_time >= TURN_STEP_TIME:
		_turn_time -= TURN_STEP_TIME
		var distance := posmod(_desired_direction - _direction, 8)
		_direction = posmod(_direction + (1 if distance <= 4 else -1), 8)
	return true


func _show_idle() -> void:
	if _direction % 2 == 0:
		_show_turn()
		scale.y = PIXEL_SCALE * (1.0 + sin(_idle_time * TAU / ART.IDLE_TIME) * 0.015)
	else:
		var phase := fposmod(_idle_time / ART.IDLE_TIME, 1.0)
		_show_cycle(ART.Clip.IDLE, int(phase * ART.FRAME_COUNT))


func _show_turn() -> void:
	_display(ART.TURN[appearance], _direction, 0, false)


func _show_cycle(row: int, frame: int) -> void:
	var sector := _direction >> 1
	var views: Array = ART.VIEWS[appearance]
	var mirror := views.size() == 2 and sector >= 2
	var view := 3 - sector if mirror else sector
	_display(views[view], frame, row, mirror)


func _display(sheet: Texture2D, column: int, row: int, mirror: bool) -> void:
	var region := Rect2(Vector2(column, row) * ART.CELL, ART.CELL)
	if scale.y != PIXEL_SCALE:
		scale.y = PIXEL_SCALE
	if texture == sheet and region_rect == region and flip_h == mirror:
		return
	texture = sheet
	region_rect = region
	flip_h = mirror
	if horde_fury_glow > 0.0:
		EYES.place(self, _eye_material)
