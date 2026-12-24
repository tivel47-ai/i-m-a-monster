# Godot --headless --path . --fixed-fps 60 --script tests/civilian_group_combat_validation.gd
extends "res://tests/local_combat_assessment_validation.gd"

const STEP := 1.0 / 60.0


func run() -> void:
	await start_mission()
	await _stand_by_guard()
	await _boundaries()
	await _cover_fire(&"sling")
	await _cover_fire(&"hunting_bow")
	await _escort_fire()
	await _help_neighbor()
	await _escort_limits()
	mission.queue_free()
	await frames(3)
	print("Civilian group combat: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _armed(weapon: StringName) -> Node2D:
	var actor := resident("artisan" if weapon in [&"hammer", &"hunting_bow"] else "peasant")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	choose_weapon(actor, weapon)
	check(actor.escort.arm_from(WEAPONS.Source.RECRUITMENT) and actor.escort.weapon == weapon,
		"Выдано оружие %s" % weapon)
	return actor


func _follow(actor: Node2D, guard: Node2D) -> void:
	var escort = actor.escort
	escort.leader = guard.guard_ai
	guard.guard_ai.followers.append(escort)
	escort.mode = escort.Mode.FOLLOWING
	escort.last_leader_point = guard.position
	escort.last_contact = actor.defense.elapsed


func _observe(actor: Node2D) -> void:
	var sensor = actor.threat_detection
	actor.wait_remaining = 1.0
	sensor.recognition_delay_min = 0.5
	sensor.recognition_delay_max = 0.5
	sensor.detection_enabled = true
	actor.autonomous_movement_enabled = true


func _stand_by_guard() -> void:
	var actor := _armed(&"pitchfork")
	var escort = actor.escort
	var guard := resident("guard", ARENA + Vector2(25, -25))
	var enemy := monster(ARENA + Vector2(105, 0))
	await frames(3)
	check(escort.can_start_local_defense(enemy), "Со стражей можно встретить дальнюю угрозу на месте")
	actor.threat_detection.recognized_target = enemy
	check(escort.update_local_defense(STEP) and actor.position == ARENA and actor.melee_route.target == null,
		"Крестьянин не идёт за границу инициативы")
	var deadline: float = escort._initiative_until
	enemy.position = ARENA + Vector2(65, 0)
	check(escort.update_local_defense(STEP) and actor.melee_route.target == enemy,
		"Когда зомби подходит, крестьянин сближается")
	enemy.position = ARENA + Vector2(75.5, 0)
	check(escort.update_local_defense(STEP) and actor.velocity.is_zero_approx()
		and escort._initiative_origin == ARENA and escort._initiative_until == deadline,
		"Отход зомби за исходную границу останавливает погоню без продления боя")
	guard.guard_ai.state = guard.guard_ai.State.RETREAT
	check(escort.update_local_defense(STEP), "Решение сохраняется до очередной оценки")
	await frames(47)
	actor.threat_detection.recognized_target = enemy
	check(not escort.update_local_defense(STEP), "После отхода стражи прекращается ожидание")
	enemy.position = ARENA + Vector2(55, 0)
	check(escort.update_local_defense(STEP), "Против одного близкого зомби можно устоять и без стражи")
	escort._initiative_until = actor.defense.elapsed
	check(not escort.update_local_defense(STEP), "Срок самостоятельной защиты остаётся ограниченным")
	await _clear_units([actor, guard, enemy])


func _boundaries() -> void:
	var actor := _armed(&"sling")
	var ally := _armed(&"hammer")
	ally.position = ARENA + Vector2(30, 20)
	var enemy := monster(ARENA + Vector2(110, 0))
	await frames(3)
	var escort = actor.escort
	check(escort.can_resist(enemy) and not escort.can_start_local_defense(enemy),
		"Вооружённый сосед помогает вблизи, но не заменяет прикрытие стражника вдали")
	var guard := resident("guard", ARENA + Vector2(40, -20))
	await frames(3)
	escort._assessment_until = 0.0
	check(escort.can_start_local_defense(enemy), "Появление стражника позволяет поддержать группу издали")
	actor.threat_reaction.seeking_home = true
	check(not escort.can_start_local_defense(enemy), "Сбор у стражника не отменяет уход в укрытие")
	actor.threat_reaction.seeking_home = false
	actor.defense.local_combat_assessment = false
	check(not escort.can_start_local_defense(enemy), "При выключенной местной оценке остаётся прежняя дистанция")
	actor.defense.local_combat_assessment = true
	_follow(actor, guard)
	escort.mode = escort.Mode.FLEEING
	check(not escort.handles_sighting(enemy), "Паника спутника сохраняет приоритет")
	await _clear_units([actor, ally, guard, enemy])


func _cover_fire(weapon: StringName) -> void:
	var actor := _armed(weapon)
	var guard := resident("guard", ARENA + Vector2(46, -15))
	var enemy := monster(ARENA + Vector2(110, 0))
	actor.civilian_projectile_released.connect(func(shot): projectile = shot)
	projectile = null
	aim(actor, false)
	await frames(3)
	_observe(actor)
	await frames(20)
	check(projectile == null, "Стрелок ждёт распознавания")
	await frames(17)
	check(is_instance_valid(projectile) and actor.get_recognized_threat() == enemy
		and not actor.threat_reaction.episode_active, "Стрелок открывает огонь под защитой стражи")
	var ready: float = actor.ranged_ready_at
	var station := actor.position
	await frames(35)
	check(enemy.current_health < enemy.max_health and actor.ranged_ready_at == ready,
		"Снаряд попадает, срок следующего выстрела сохранён")
	check(actor.position == station and station == actor.escort._initiative_origin and not actor.has_destination,
		"Стрелок не подбегает к стражнику ради выстрела")
	guard.guard_ai.state = guard.guard_ai.State.RETREAT
	await frames(55)
	check(actor.threat_reaction.episode_active or actor.threat_reaction.seeking_home,
		"Без прикрытия стрелок возвращается к самосохранению")
	await _clear_units([actor, guard, enemy])


func _escort_fire() -> void:
	var actor := _armed(&"hunting_bow")
	var guard := resident("guard", ARENA + Vector2(56, -10))
	_follow(actor, guard)
	var enemy := monster(ARENA + Vector2(115, 0))
	await frames(3)
	actor.threat_detection.recognized_target = enemy
	guard.guard_ai.state = guard.guard_ai.State.COMBAT
	actor.escort.update_escort(STEP)
	check(actor.ranged_ready_at > actor.defense.elapsed and not actor.has_destination and actor.position == ARENA,
		"Спутник с луком сразу стреляет с удобной дистанции")
	enemy.position = ARENA + Vector2(32, 0)
	actor.escort.update_escort(STEP)
	check(actor.escort.has_ranged_retreat(), "Близкая угроза по-прежнему позволяет стрелку отойти")
	await _clear_units([actor, guard, enemy])


func _help_neighbor() -> void:
	var actor := _armed(&"hammer")
	var guard := resident("guard", ARENA + Vector2(0, -22))
	_follow(actor, guard)
	var victim := resident("peasant", ARENA + Vector2(65, 0))
	var enemy := monster(ARENA + Vector2(47, 0))
	await frames(3)
	check(enemy.engage_defender(victim), "Зомби атакует соседа")
	_observe(actor)
	await frames(40)
	check(guard.guard_ai.state == guard.guard_ai.State.PATROL and actor.melee_route.target == enemy,
		"Спутник помогает до вступления лидера в бой")
	check(not actor.threat_reaction.episode_active and not actor.threat_reaction.seeking_home,
		"Помощь не запускает параллельный испуг")
	await frames(85)
	check(actor.encounter_attack_timer.target == enemy and enemy.current_health < enemy.max_health,
		"Ремесленник доходит до нападающего и наносит удар")
	await _clear_units([actor, guard, victim, enemy])


func _escort_limits() -> void:
	var actor := _armed(&"pitchfork")
	var escort = actor.escort
	var guard := resident("guard", ARENA + Vector2(-20, 0))
	_follow(actor, guard)
	var enemy := monster(ARENA + Vector2(45, 0))
	var victim := resident("peasant", ARENA + Vector2(63, 0))
	await frames(3)
	actor.threat_detection.recognized_target = enemy
	escort.update_escort(STEP)
	check(actor.melee_route.target == null, "Спутник не покидает патруль ради обычной цели")
	enemy.engage_defender(victim)
	guard.position = ARENA - Vector2(40, 0)
	escort._assessment_until = 0.0
	escort.update_escort(STEP)
	check(actor.melee_route.target == null, "Нападение за зоной помощи не уводит от лидера")
	guard.position = ARENA - Vector2(20, 0)
	guard.guard_ai.state = guard.guard_ai.State.RETREAT
	escort._assessment_until = 0.0
	escort.update_escort(STEP)
	check(actor.melee_route.target == null, "Спутник не начинает сближение при отходе лидера")
	guard.guard_ai.state = guard.guard_ai.State.COMBAT
	var second := monster(ARENA + Vector2(52, 22))
	var third := monster(ARENA + Vector2(52, -22))
	await frames(2)
	actor.threat_detection.recognized_target = enemy
	escort._assessment_until = 0.0
	escort.next_decision = actor.defense.elapsed + 0.25
	escort.update_escort(STEP)
	check(actor.melee_route.target == null and escort.mode == escort.Mode.FOLLOWING,
		"При критической угрозе отсутствие паники не вынуждает атаковать")
	await _clear_units([actor, guard, victim, enemy, second, third])
