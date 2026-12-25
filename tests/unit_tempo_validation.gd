extends "res://tests/civilian_armament_validation.gd"

const BUILD = preload("res://scripts/zombie_mission_build.gd")
const STEP := 1.0 / 60.0
const GUARDS := [&"shield", &"sword", &"spear", &"crossbow"]


func run() -> void:
	await start_mission()
	for role in ["peasant", "artisan", "priest", "priest_guard", "shield", "sword", "spear", "crossbow"]:
		var person := _human(role)
		_human_gaits(person, role)
		if role != "priest":
			await _exchange(person, _form(""), role)
		else:
			check(person.encounter_attack_timer.is_stopped(), "Священник без атаки")
			person.queue_free()
	for form in ["", "brute", "hound", "carrier"]:
		var zombie := _form(form)
		var person := _human("priest_guard")
		_zombie_gaits(zombie, person)
		await _exchange(person, zombie, form if form else "zombie")
	for role in ["peasant", "artisan"]:
		for weapon in WEAPONS.STRIKE_WINDUP:
			if weapon == &"hammer" and role == "peasant":
				continue
			var person := _human(role)
			choose_weapon(person, weapon)
			check(person.escort.arm_from(WEAPONS.Source.CHURCH), "Выдано оружие " + weapon)
			_human_gaits(person, role)
			await _exchange(person, _form(""), role + " " + str(weapon))
		for weapon in [&"sling", &"hunting_bow"]:
			await _shoot(role, weapon)
	await _shoot("crossbow", &"crossbow")
	mission.queue_free()
	await frames(3)
	print("Unit tempo: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _human(role: String) -> Node2D:
	if StringName(role) in GUARDS:
		mission._guard_variants.assign([StringName(role)])
		role = "guard"
	var actor := resident(role)
	actor.set_physics_process(false)
	return actor


func _form(form: String) -> Node2D:
	var unit := ZOMBIE.instantiate()
	BUILD.apply_form(unit, form, true)
	unit.infection_chance = 0.0
	unit.position = ARENA - Vector2(16, 0)
	mission.add_child(unit)
	unit.set_physics_process(false)
	unit.get_node("AggroArea").monitoring = false
	return unit


func _human_gaits(actor: Node2D, role: String) -> void:
	var sprite: Sprite2D = actor.body_visual_sprite()
	var speeds := [actor.move_speed, actor.tactical_move_speed(0.0), actor.threat_reaction.fleeing_speed]
	var lengths := [36.0, 36.0, 34.0]
	var phase := "_stride"
	if role in ["priest", "priest_guard"]:
		lengths = [28.0, 37.0, 37.0]
	elif role == "crossbow":
		lengths = [25.0, 34.0, 34.0]
	elif actor.guard_ai != null:
		phase = "_phase"
		lengths = [28.0, 28.0, 28.0]
	if actor.guard_ai != null:
		speeds[2] = actor.running_move_speed(actor.base_tactical_move_speed(0.0))
	for i in speeds.size():
		_stride(actor, sprite, phase, speeds[i], lengths[i], role)


func _zombie_gaits(unit: Node2D, target: Node2D) -> void:
	var form: String = unit.zombie_form
	var label := form if form else "zombie"
	var sprite := _sprite(unit)
	var phase := "_walk_phase" if unit.is_brute else "_stride"
	var distances := {"": [59, 49], "brute": [60, 60], "hound": [76, 76], "carrier": [52, 60]}
	_stride(unit, sprite, phase, unit.movement_speed(), distances[form][0], label)
	unit.aggro_target = target
	_stride(unit, sprite, phase, unit.combat_movement_speed(), distances[form][1], label)
	_stride(unit, sprite, phase, unit.running_speed(), distances[form][1], label)
	unit.aggro_target = null
	if form == "hound":
		_stride(unit, sprite, phase, unit.running_speed(), 76.0, "hound retreat")


func _sprite(unit: Node2D) -> Sprite2D:
	if unit.is_brute:
		return unit._brute_visual
	return unit._ordinary_visual if unit.zombie_form == "" else unit._infected_form_visual


# Ровный участок после разворота и сглаживания скорости оружия. Сверяем
# фактически пройденное расстояние с фазой шага и сменой ячеек атласа.
func _stride(actor: Node2D, sprite: Sprite2D, phase: String, speed: float, length: float, role: String) -> void:
	var origin := actor.global_position
	for tick in 32:
		actor.global_position.x += speed * STEP
		sprite._physics_process(STEP)
	var start := actor.global_position
	var first: float = sprite.get(phase)
	var seen := {}
	for tick in 60:
		actor.global_position.x += speed * STEP
		sprite._physics_process(STEP)
		seen[sprite.region_rect] = true
	var expected := first + start.distance_to(actor.global_position) / length
	var error := absf(wrapf(float(sprite.get(phase)) - expected, -0.5, 0.5))
	check(error < 0.001 and seen.size() >= 3, "%s при %.3f ед./с, фаз %d, ошибка %.5f" % [role, speed, seen.size(), error])
	actor.global_position = origin
	sprite._physics_process(STEP)


func _exchange(person: Node2D, unit: Node2D, label: String) -> void:
	await frames(3)
	var human_hits: Array[int] = []
	var zombie_hits: Array[int] = []
	var body: Sprite2D = person.body_visual_sprite()
	var sprite := _sprite(unit)
	var start := Engine.get_physics_frames()
	person.encounter_attack_timer.impact_due.connect(func(_target):
		human_hits.append(Engine.get_physics_frames() - start)
		var column := 4 if person._civilian_visual != null else 3
		check(_cell(body).x == column and is_equal_approx(unit.max_health - unit.current_health,
			person.attack_damage * human_hits.size()), label + " — кадр ответного удара и урон"))
	unit.attack_cycle.impact_due.connect(func(_target):
		zombie_hits.append(Engine.get_physics_frames() - start)
		check(_contact(unit, sprite) and is_equal_approx(person.max_health - person.current_health,
			unit.attack_damage * zombie_hits.size()), label + " — кадр удара зомби и урон")
		# Восстанавливаем дистанцию после отбрасывания для второго удара.
		if unit.is_brute:
			person.global_position = ARENA)
	check(unit.engage_defender(person), label + " — начало боя")
	var duration: float = maxf(person.attack_interval + person.encounter_attack_timer.windup,
		unit.attack_interval + unit.attack_cycle.windup)
	await frames(ceili(duration / STEP) + 2)
	_spacing(label, person.encounter_attack_timer, human_hits)
	_spacing(label, unit.attack_cycle, zombie_hits)
	person.queue_free()
	unit.queue_free()
	await frames(2)


func _cell(sprite: Sprite2D) -> Vector2i:
	return Vector2i(sprite.region_rect.position / sprite.region_rect.size)


func _contact(unit: Node2D, sprite: Sprite2D) -> bool:
	var cell := _cell(sprite)
	if unit.is_brute:
		return cell.y * sprite.ART.COLUMNS + cell.x == sprite._clip[sprite._clip_frame_start]
	if unit.zombie_form == "":
		return cell.x == sprite.ART.CONTACT_FRAME and cell.y == sprite._clip_row
	return cell.y * sprite.COLUMNS + cell.x == sprite.CLIPS[sprite._clip].x + sprite.CONTACT_FRAME


func _spacing(label: String, timer: Timer, hits: Array[int]) -> void:
	check(hits.size() >= 2 and absf(hits[0] * STEP - timer.windup) <= STEP * 1.01
		and absf((hits[1] - hits[0]) * STEP - timer.wait_time) <= STEP * 1.01,
		"%s — замах %.3f, интервал %.3f, тики %s" % [label, timer.windup, timer.wait_time, hits])


func _shoot(role: String, weapon: StringName) -> void:
	var shooter := _human(role)
	var civilian := role != "crossbow"
	if civilian:
		choose_weapon(shooter, weapon)
		shooter.escort.arm_from(WEAPONS.Source.CHURCH)
	_human_gaits(shooter, role)
	shooter.unit_vision.face_at_rest(Vector2.RIGHT)
	var body: Sprite2D = shooter.body_visual_sprite()
	var target := _form("")
	target.global_position = shooter.global_position + Vector2(90, 0)
	await frames(3)
	var interval: float = shooter.defense_ranged_interval
	var releases: Array[int] = []
	var label := role + " " + str(weapon) if civilian else role
	if civilian:
		aim(shooter, false)
	for tick in ceili(interval / STEP) + 3:
		var before: float = shooter.ranged_ready_at
		shooter.try_fire_defense_bolt(target)
		if shooter.ranged_ready_at > before:
			releases.append(tick)
			if civilian:
				aim(shooter, false)
			check(_cell(body).x == (4 if civilian else 3) and is_equal_approx(
				target.max_health - target.current_health, (releases.size() - 1) * shooter.defense_ranged_damage),
				label + " — кадр выпуска до попадания")
		await physics_frame
	await frames(30)
	check(releases.size() == 2 and releases[0] == 0 and absf(releases[1] * STEP - interval) <= STEP * 1.01
		and is_equal_approx(target.max_health - target.current_health, shooter.defense_ranged_damage * 2.0),
		"%s — два попадания, интервал %.3f, тики %s" % [label, interval, releases])
	shooter.queue_free()
	target.queue_free()
	await frames(2)
