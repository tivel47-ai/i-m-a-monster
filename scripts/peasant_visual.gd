extends Sprite2D

signal death_finished
signal equipment_phase_started(weapon: StringName, phase: StringName)
signal equipment_phase_ended(weapon: StringName, phase: StringName)
signal torch_visibility_changed(active: bool)

const ATTACK_CYCLE = preload("res://scripts/attack_cycle.gd")
const ATLAS = preload("res://assets/sprites/characters/peasant/frames.png")
const SKINS = preload("res://scripts/peasant_skins.gd")
const EQUIPMENT = preload("res://scripts/civilian_equipment_visual.gd")
const PEASANT_BOW = preload("res://assets/sprites/characters/civilian_equipment/peasant_bow_poses.png")
const ARTISAN_BOW = preload("res://assets/sprites/characters/civilian_equipment/artisan_bow_poses.png")
const CELL := Vector2(160, 128)
const ANCHOR := Vector2(80, 116)
const FRAME_HEIGHT := 100.0
const WORLD_HEIGHT := 25.2
const FEET_Y := 5.5
const HEALTH_BAR_Y := FEET_Y - WORLD_HEIGHT - 5.0
const COMBAT_HEALTH_BAR_Y := HEALTH_BAR_Y - 2.0
const TURN_STEP := TAU / 16.0
const TURN_HYSTERESIS := deg_to_rad(2.0)
const TURN_STEP_TIME := 0.035
const MOVE_THRESHOLD := 4.0
const ARMED_MOVEMENT_RESPONSE := 0.12
const WALK_CYCLE_DISTANCE := 36.0
const RUN_CYCLE_DISTANCE := 34.0
const WALK_FRAMES := 12
const RUN_FRAMES := 10
const IDLE_FRAMES := 8
const IDLE_FRAME_TIME := 0.20
# Two turn rows, two idle rows, five pairs of walk/run rows, then the combat views.
const IDLE_ROW := 2
const MOVEMENT_ROW := 4
const ACTION_ROW := 14
const ACTION_ROWS_PER_VIEW := 6
const ATTACK_COUNT := 3
const CONTACT_FRAME := 4
const ACTION_FRAMES := 8
const HURT_FRAMES := 6
const HURT_ROW := 3
const DEATH_ROW := 4
const WINDUP_TIMES := [0.34, 0.46, 0.40]
const STRIKE_ROWS := {
	&"pitchfork": [2, 0, 2], &"axe": [1, 1, 0], &"torch": [0, 1, 0],
	&"hammer": [1, 1, 2], &"club": [0, 0, 1],
}
const STRIKE_WINDUP = preload("res://scripts/civilian_weapon_catalog.gd").STRIKE_WINDUP

enum Motion { IDLE, WALK, RUN }
enum Clip { NONE, ATTACK, HURT, DEATH, SHOT }

var _actor: CharacterBody2D
var peasant_skin: int = SKINS.Variant.BROWN
var _reaction: Node
var _timer: ATTACK_CYCLE
var _body_atlas: Texture2D
var _bow_atlas: Texture2D
var _last_position: Vector2
var _direction := 2 # S, SSE, SE, ... around the turntable
var _desired_direction := 2
var _turn_time := 0.0
var _glancing := false
var _motion := Motion.IDLE
var _stride := 0.0
var _idle_time := 0.0
var _next_attack := 0
var _death_variant := 0
var _clip := Clip.NONE
var _clip_row := 0
var _clip_mirrored := false
var _clip_first := 0
var _clip_frames := 0
var _clip_time := 0.0
var _clip_duration := 0.0
var _equipment: EQUIPMENT
var _equipment_room: Node
var _equipment_phase: StringName
var _equipment_suppressed := false
var _torch_visible := false
var _work_tick := -2
var _ranged_aim_tick := -2
var _ranged_heading := Vector2.ZERO
var _last_pose := Vector3i.ZERO
var _equipment_pose := EQUIPMENT.Pose.CARRY
var _equipment_variant := 0
var _carried_motion := Vector2.ZERO
var _strike_projection := 1.0


func _ready() -> void:
	_actor = get_parent() as CharacterBody2D
	_reaction = _actor.get_node("ThreatReaction")
	_timer = _actor.get_node("EncounterAttackTimer") as ATTACK_CYCLE
	_last_position = _actor.global_position
	var variation := RandomNumberGenerator.new()
	variation.seed = _actor.get_instance_id()
	_next_attack = variation.randi_range(0, ATTACK_COUNT - 1)
	_death_variant = variation.randi_range(0, 1)
	if texture == null:
		texture = SKINS.atlas(peasant_skin, &"body", ATLAS)
	_body_atlas = texture
	_bow_atlas = ARTISAN_BOW if texture == EQUIPMENT.ARTISAN_ATLAS else SKINS.atlas(peasant_skin, &"bow", PEASANT_BOW)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	centered = false
	region_enabled = true
	region_filter_clip_enabled = true
	position.y = FEET_Y
	offset = -ANCHOR
	_show_turn()


func _physics_process(delta: float) -> void:
	var displacement := _actor.global_position - _last_position
	_last_position = _actor.global_position
	if _equipment != null:
		_equipment.tick(delta)
	if _clip == Clip.DEATH:
		_advance_clip(delta)
		return

	var opponent := _actor.call("_encounter_attack_target") as Node2D if not _timer.is_stopped() else null
	var windup := _windup_progress(opponent)
	if _clip == Clip.HURT and windup >= 0.0:
		_clip = Clip.NONE
	if _clip == Clip.SHOT and (windup >= 0.0 or displacement.length() >= MOVE_THRESHOLD * delta or _is_working()):
		_clip = Clip.NONE
	if _clip != Clip.NONE and _advance_clip(delta):
		return

	var distance := displacement.length()
	var travel := displacement / delta if distance < WORLD_HEIGHT else Vector2.ZERO
	var armed := _has_equipment()
	if armed:
		if distance >= WORLD_HEIGHT:
			_carried_motion = Vector2.ZERO
		else:
			_carried_motion = _carried_motion.lerp(travel, 1.0 - exp(-delta / ARMED_MOVEMENT_RESPONSE))
		travel = _carried_motion
	var motion := Motion.IDLE
	if travel.length_squared() >= MOVE_THRESHOLD * MOVE_THRESHOLD:
		motion = Motion.RUN if _is_running(travel.length()) else Motion.WALK
	if motion != _motion:
		_idle_time = 0.0
		if _motion == Motion.IDLE:
			_stride = 0.0
		_motion = motion

	if motion != Motion.IDLE:
		var cycle_distance := RUN_CYCLE_DISTANCE if motion == Motion.RUN else WALK_CYCLE_DISTANCE
		_stride = fposmod(_stride + minf(distance, WORLD_HEIGHT) / cycle_distance, 1.0)
	if _glancing and (not _actor._peaceful_step or _actor.local_warning.attention_point.is_finite()
			or _actor.threat_detection.awareness != _actor.threat_detection.Awareness.UNAWARE):
		_desired_direction = _direction
		_glancing = false
	if opponent != null:
		_aim(opponent.global_position - _actor.global_position)
	elif not _actor.local_warning.look_direction.is_zero_approx():
		_aim(_actor.local_warning.look_direction, false)
	elif not _reaction.look_back_direction.is_zero_approx():
		_aim(_reaction.look_back_direction, false)
	elif motion != Motion.IDLE:
		_aim(travel)
	elif _ranged_aim_is_current():
		_aim(_ranged_heading)
	var ranged_windup := _ranged_windup_progress() if opponent == null and motion == Motion.IDLE else -1.0
	if _advance_turn(delta) and (not armed or motion == Motion.IDLE or opponent != null):
		_show_turn()
	elif windup >= 0.0:
		var frame := clampi(int(windup * CONTACT_FRAME), 0, CONTACT_FRAME - 1)
		_show_strike(frame)
	elif ranged_windup >= 0.0:
		var frame := clampi(int(ranged_windup * CONTACT_FRAME), 0, CONTACT_FRAME - 1)
		_show_pose(frame, _action_view_row() + _shot_row(), _direction > 8, 1.0, EQUIPMENT.Pose.SHOT)
		_set_equipment_phase(&"wind_sling" if _equipment.weapon == &"sling" else &"draw_bow")
	elif motion != Motion.IDLE:
		_show_locomotion()
	else:
		_idle_time += delta
		_show_idle()


func vision_direction() -> int:
	return posmod(_direction + 1, 16) >> 1


func set_equipment(weapon: StringName) -> void:
	if _equipment == null and not weapon.is_empty():
		_equipment = EQUIPMENT.new()
		_equipment.name = "Equipment"
		_equipment.peasant_skin = peasant_skin
		add_child(_equipment)
		_equipment.visibility_changed.connect(_publish_torch_visibility)
	if _equipment == null:
		return
	if _equipment.weapon != weapon:
		_set_equipment_phase(&"")
		_equipment.equip(weapon)
		_update_equipment_room()
		# A newly armed resident shows the weapon on its current body cel.
		_show_equipment(_last_pose.x, _last_pose.y, bool(_last_pose.z), _equipment_pose)
		_publish_torch_visibility()


func set_equipment_room(room: Node) -> void:
	if _equipment_room == room:
		return
	if is_instance_valid(_equipment_room) and _equipment_room.roof_alpha_changed.is_connected(_on_equipment_roof_alpha):
		_equipment_room.roof_alpha_changed.disconnect(_on_equipment_roof_alpha)
	_equipment_room = room
	if _equipment != null:
		_update_equipment_room()


func _update_equipment_room() -> void:
	if is_instance_valid(_equipment_room):
		var observing: bool = _equipment_room.roof_alpha_changed.is_connected(_on_equipment_roof_alpha)
		if _has_equipment() and not observing:
			_equipment_room.roof_alpha_changed.connect(_on_equipment_roof_alpha)
		elif not _has_equipment() and observing:
			_equipment_room.roof_alpha_changed.disconnect(_on_equipment_roof_alpha)
	_on_equipment_roof_alpha(_equipment_room.roof_alpha() if is_instance_valid(_equipment_room) else 0.0)


func _on_equipment_roof_alpha(alpha: float) -> void:
	_equipment.self_modulate.a = 1.0 - alpha
	_publish_torch_visibility()


func suppress_equipment() -> void:
	_set_equipment_phase(&"")
	_equipment_suppressed = true
	if _equipment != null:
		_equipment.hide()
		_update_equipment_room()


func note_barricade_work() -> void:
	_work_tick = Engine.get_physics_frames()
	_set_equipment_phase(&"")
	if _equipment != null:
		_equipment.hide()


func hold_civilian_aim(heading: Vector2) -> void:
	_ranged_aim_tick = Engine.get_physics_frames()
	_ranged_heading = heading


func play_civilian_shot(heading: Vector2, interval: float) -> Transform2D:
	if not _has_equipment():
		return Transform2D(0.0, _actor.global_position)
	_work_tick = -2
	_set_action_heading(heading)
	_start_clip(Clip.SHOT, _shot_row(), CONTACT_FRAME, ACTION_FRAMES, minf(0.36, interval * 0.23))
	if _equipment.weapon == &"hunting_bow":
		return _equipment.bow_arrow_world_transform()
	return Transform2D(0.0, _equipment.to_global(_equipment.release_point))


func torch_world_point() -> Vector2:
	return _equipment.to_global(_equipment.torch_tip) if _torch_visible else _actor.global_position


func grasp_pose(direction: Vector2, rear: bool, reaction: StringName, struggle: float, release := -1.0) -> void:
	if _clip == Clip.DEATH:
		return
	_clip = Clip.NONE
	var saved := _direction
	if release >= 0.0:
		# The two-handed shove is the third unarmed strike. Only the artwork turns.
		_set_action_heading(direction)
		var frame := mini(7, 1 + int(release * 7.0))
		_show_pose(frame, _action_view_row() + 2, _direction > 8)
	elif reaction == &"bitten" or rear:
		var frame := 1 if reaction == &"bitten" else 2 if struggle > 0 else 3
		_show_pose(frame, _action_view_row() + HURT_ROW, _direction > 8)
	else:
		_set_action_heading(direction)
		var frame := 2 if struggle > 0 else 1
		_show_pose(frame, _action_view_row() + 2, _direction > 8)
	_direction = saved
	_desired_direction = saved


func play_impact(direction: Vector2, interval: float) -> void:
	if _clip == Clip.DEATH:
		return
	_set_action_heading(direction)
	var armed_strike := _has_equipment() and STRIKE_ROWS.has(_equipment.weapon)
	var recovery := minf(0.36, interval * 0.44)
	_strike_projection = 1.0
	if armed_strike:
		recovery = minf(float(STRIKE_WINDUP[_equipment.weapon]), interval * 0.36)
		if _equipment.weapon == &"pitchfork":
			_strike_projection = clampf((direction.length() - 5.0) / _actor.melee_reach(), 0.55, 1.0)
	_equipment_variant = _next_attack
	_start_clip(Clip.ATTACK, _strike_row(), CONTACT_FRAME, ACTION_FRAMES, recovery)
	_next_attack = (_next_attack + 1) % ATTACK_COUNT


func _set_action_heading(heading: Vector2) -> void:
	_aim(heading, false)
	_direction = _desired_direction
	_turn_time = 0.0


func play_hurt() -> void:
	if _clip == Clip.SHOT:
		_clip = Clip.NONE
	if _clip != Clip.NONE:
		return
	var opponent := _actor.call("_encounter_attack_target") as Node2D if not _timer.is_stopped() else null
	if _windup_progress(opponent) < 0.0:
		_start_clip(Clip.HURT, HURT_ROW, 0, HURT_FRAMES, 0.30)


func play_death() -> void:
	suppress_equipment()
	_start_clip(Clip.DEATH, DEATH_ROW + _death_variant, 0, ACTION_FRAMES, 0.84)


func _start_clip(clip: Clip, row: int, first: int, frames: int, duration: float) -> void:
	_clip = clip
	_clip_row = _action_view_row() + row
	_clip_mirrored = _direction > 8
	_clip_first = first
	_clip_frames = frames
	_clip_time = 0.0
	_clip_duration = duration
	_idle_time = 0.0
	_show_pose(first, _clip_row, _clip_mirrored, 1.0, _clip_equipment_pose())
	if clip == Clip.ATTACK and _has_equipment():
		# A contact can begin before a visible preparation frame has appeared.
		if _equipment_phase != &"melee_prepare":
			_set_equipment_phase(&"melee_swing")
		_set_equipment_phase(&"melee_contact")
	elif clip == Clip.SHOT:
		_set_equipment_phase(&"release")


func _advance_clip(delta: float) -> bool:
	_clip_time += delta
	if _clip_time < _clip_duration:
		var frame := _clip_first + int(_clip_time / _clip_duration * (_clip_frames - _clip_first))
		_show_pose(frame, _clip_row, _clip_mirrored, 1.0, _clip_equipment_pose())
		if frame > CONTACT_FRAME and _clip in [Clip.ATTACK, Clip.SHOT]:
			_set_equipment_phase(&"recovery")
		return true
	if _clip == Clip.DEATH:
		_show_pose(_clip_frames - 1, _clip_row, _clip_mirrored)
		set_physics_process(false)
		death_finished.emit()
		return true
	_clip = Clip.NONE
	return false


func _windup_progress(opponent: Node2D) -> float:
	if opponent == null:
		return -1.0
	if _timer.windup > 0.0:
		return _timer.windup_progress()
	var windup: float = WINDUP_TIMES[_next_attack]
	var remaining := _timer.time_left
	if _has_equipment():
		windup = STRIKE_WINDUP.get(_equipment.weapon, windup)
		if _actor.has_civilian_ranged_weapon() and is_instance_valid(_actor.defense):
			remaining = maxf(remaining, _actor.ranged_ready_at - _actor.defense.elapsed)
	var duration := minf(windup, _timer.wait_time * 0.46)
	return 1.0 - remaining / duration


func _strike_row() -> int:
	if _has_equipment() and STRIKE_ROWS.has(_equipment.weapon):
		return STRIKE_ROWS[_equipment.weapon][_next_attack]
	return _next_attack


func _shot_row() -> int:
	return 1 if _equipment.weapon == &"sling" else 2


func _show_strike(frame: int) -> void:
	_equipment_variant = _next_attack
	_show_pose(frame, _action_view_row() + _strike_row(), _direction > 8, 1.0, _strike_equipment_pose())
	if _has_equipment() and not _is_working():
		_set_equipment_phase(&"melee_prepare")


func _strike_equipment_pose() -> EQUIPMENT.Pose:
	if not _has_equipment():
		return EQUIPMENT.Pose.CARRY
	return EQUIPMENT.Pose.MELEE if STRIKE_ROWS.has(_equipment.weapon) else EQUIPMENT.Pose.BARE_HANDS


func _clip_equipment_pose() -> EQUIPMENT.Pose:
	if _clip == Clip.SHOT:
		return EQUIPMENT.Pose.SHOT
	if _clip == Clip.ATTACK:
		return _strike_equipment_pose()
	return EQUIPMENT.Pose.CARRY


func _has_equipment() -> bool:
	return _equipment != null and not _equipment.weapon.is_empty() and not _equipment_suppressed


func _is_working() -> bool:
	return Engine.get_physics_frames() - _work_tick <= 1


func _ranged_aim_is_current() -> bool:
	return _has_equipment() and not _is_working() and Engine.get_physics_frames() - _ranged_aim_tick <= 1


func _ranged_windup_progress() -> float:
	if not _ranged_aim_is_current():
		return -1.0
	var remaining: float = _actor.ranged_ready_at - _actor.defense.elapsed
	var duration := 0.55 if _equipment.weapon == &"sling" else 0.72
	return 1.0 - remaining / minf(duration, _actor.defense_ranged_interval * 0.43) if remaining > 0.0 else -1.0


func _set_equipment_phase(phase: StringName) -> void:
	if _equipment_phase == phase:
		return
	var previous := _equipment_phase
	_equipment_phase = phase
	if _has_equipment():
		if not previous.is_empty():
			equipment_phase_ended.emit(_equipment.weapon, previous)
		if not phase.is_empty():
			equipment_phase_started.emit(_equipment.weapon, phase)


func _publish_torch_visibility() -> void:
	var active := _equipment.weapon == &"torch" and _equipment.is_visible_in_tree() and _equipment.self_modulate.a > 0.0
	if active != _torch_visible:
		_torch_visible = active
		torch_visibility_changed.emit(active)


func glance(direction: Vector2) -> void:
	_aim(direction, false)
	_glancing = true


func _aim(direction: Vector2, use_hysteresis := true) -> void:
	_glancing = false
	if direction.is_zero_approx():
		return
	var angle := PI / 2.0 - direction.angle()
	if not use_hysteresis or absf(angle_difference(_desired_direction * TURN_STEP, angle)) > TURN_STEP * 0.5 + TURN_HYSTERESIS:
		_desired_direction = posmod(roundi(angle / TURN_STEP), 16)


func _advance_turn(delta: float) -> bool:
	if _direction == _desired_direction:
		_glancing = false
		_turn_time = 0.0
		return false
	_turn_time += delta
	if _turn_time >= TURN_STEP_TIME:
		_turn_time -= TURN_STEP_TIME
		var difference := posmod(_desired_direction - _direction, 16)
		_direction = posmod(_direction + (1 if difference <= 8 else -1), 16)
	return true


func _is_running(speed: float) -> bool:
	if _reaction.reaction_state in [_reaction.Reaction.FLEEING, _reaction.Reaction.SEEKING_SHELTER]:
		return true
	# Building traversal and escorts can move the actor without a personal flee route.
	return speed >= _reaction.fleeing_speed * 0.8


func _action_view_row() -> int:
	var rear := mini(_direction, 16 - _direction) > 4
	return ACTION_ROW + (ACTION_ROWS_PER_VIEW if rear else 0)


func _show_locomotion() -> void:
	var direction := posmod(_direction + 1, 16) >> 1
	var mirrored := direction > 4
	var view := 8 - direction if mirrored else direction
	var running := _motion == Motion.RUN
	var frame := int(_stride * (RUN_FRAMES if running else WALK_FRAMES))
	_show_pose(frame, MOVEMENT_ROW + view * 2 + int(running), mirrored)


func _show_idle() -> void:
	if _direction != 2 and _direction != 14:
		_show_turn(1.0 + sin(_idle_time * TAU / 1.8) * 0.012)
		return
	var step := int(_idle_time / IDLE_FRAME_TIME) % (IDLE_FRAMES * 4)
	var row := IDLE_ROW + int(step >= IDLE_FRAMES * 3)
	_show_pose(step % IDLE_FRAMES, row, _direction == 14)


func _show_turn(breath := 1.0) -> void:
	var peasant_body := _body_atlas == ATLAS or SKINS.ATLASES.has(peasant_skin)
	if _direction == 6 and peasant_body and _has_equipment() and _equipment.weapon == &"hunting_bow":
		# The peasant's northeast combat cel faces the bow's actual firing direction.
		_show_pose(0, ACTION_ROW + ACTION_ROWS_PER_VIEW, false, breath)
		return
	_show_pose(_direction % 8, _direction >> 3, false, breath)


func _show_pose(column: int, row: int, mirrored: bool, breath := 1.0, pose := EQUIPMENT.Pose.CARRY) -> void:
	var bow_shot := pose == EQUIPMENT.Pose.SHOT and _has_equipment() and _equipment.weapon == &"hunting_bow"
	var atlas := _bow_atlas if bow_shot else _body_atlas
	if texture != atlas:
		texture = atlas
	if bow_shot:
		row = posmod(_direction + 1, 16) >> 1
		mirrored = false
	var frame := Rect2(Vector2(column, row) * CELL, CELL)
	if region_rect != frame:
		region_rect = frame
	if flip_h != mirrored:
		flip_h = mirrored
	scale = Vector2(1.0 / sqrt(breath), breath) * (WORLD_HEIGHT / FRAME_HEIGHT)
	_last_pose = Vector3i(column, row, int(mirrored))
	_equipment_pose = pose
	_show_equipment(column, row, mirrored, pose)


func _show_equipment(column: int, row: int, mirrored: bool, pose: EQUIPMENT.Pose) -> void:
	if not _has_equipment():
		return
	if pose == EQUIPMENT.Pose.BARE_HANDS or _is_working() or _clip == Clip.DEATH:
		_equipment.hide()
	else:
		var variant := _equipment_variant if pose == EQUIPMENT.Pose.MELEE else 0
		var projection := _strike_projection if _clip == Clip.ATTACK and pose == EQUIPMENT.Pose.MELEE else 1.0
		_equipment.present(column, row, mirrored, _direction, pose, variant, projection)
	if pose == EQUIPMENT.Pose.CARRY:
		_set_equipment_phase(&"")
