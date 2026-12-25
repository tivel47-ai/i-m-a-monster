# Godot --headless --path . --fixed-fps 60 --script tests/local_combat_assessment_validation.gd
extends "res://tests/combat_movement_validation.gd"

const ASSESSMENT = preload("res://scripts/local_combat_assessment.gd")


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	check(mission.get_node("VillageDefense").uses_local_assessment(), "Миссия включает местную оценку")
	await _guard_balance()
	await _armed_neighbors()
	await _escort_cover()
	await _player_attack()
	var defense := mission.get_node("VillageDefense")
	defense.alert.set_debug_level(defense.alert.Level.ORGANIZED_DEFENSE)
	check(not defense.uses_local_assessment(), "Организованная оборона сохраняет собственную оценку")
	mission.queue_free()
	await frames(3)
	print("Local assessment: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _clear_units(units: Array) -> void:
	for unit in units:
		unit.queue_free()
	await frames(3)


func _guard_balance() -> void:
	var actor := resident("guard")
	var guard = actor.guard_ai
	var ally := resident("guard", ARENA + Vector2(5, 28))
	var peer := resident("guard", ARENA + Vector2(5, -28))
	var enemies: Array[Node2D] = []
	for i in 5:
		enemies.append(monster(ARENA + Vector2(60, i * 18)))
	var brute := _pursuer("brute", ARENA + Vector2(55, -25))
	brute.set_physics_process(false)
	guard.visible_enemies.assign([enemies[0]])
	check(not guard.dangerous() and guard.assessment.level == ASSESSMENT.Level.FAVORABLE,
		"Один обычный зомби посилен")
	guard.visible_enemies.assign([brute])
	check(not guard.dangerous() and guard.assessment.level == ASSESSMENT.Level.CONTESTED,
		"Громила опаснее, но стражник принимает бой")
	guard.visible_enemies.append(enemies[0])
	check(guard.dangerous(), "Громила и обычный зомби вместе превосходят одиночку")
	guard.visible_enemies.assign(enemies.slice(0, 2))
	check(not guard.dangerous() and guard.assessment.level == ASSESSMENT.Level.CONTESTED,
		"Здоровый стражник сражается с двумя обычными зомби")
	actor.defense.local_combat_assessment = false
	check(guard.dangerous(), "Без подключения сохраняется прежний порог")
	actor.defense.local_combat_assessment = true
	actor.current_health = actor.max_health / 3.0
	check(guard.dangerous(), "Тяжело раненый стражник учитывает численное превосходство")
	guard.visible_enemies.pop_back()
	check(not guard.dangerous(), "Одно ранение само по себе не обращает защитника в бегство")
	actor.current_health = enemies[0].attack_damage
	check(not guard.dangerous(), "Удар далёкого врага не считается немедленным добиванием")
	enemies[0].position = ARENA + Vector2(18, 0)
	enemies[0].aggro_target = ally
	check(not guard.dangerous(), "Противник занят другим бойцом")
	enemies[0].aggro_target = actor
	guard.local_allies.assign([ally, peer])
	check(guard.dangerous(), "Поддержка не исключает непосредственную смертельную опасность")
	actor.current_health = enemies[0].attack_damage + 1.0
	enemies[1].position = ARENA + Vector2(17, 10)
	guard.visible_enemies.append(enemies[1])
	check(guard.dangerous(), "Урон двух противников в дистанции удара суммируется")
	enemies[1].position = ARENA + Vector2(60, 18)
	enemies[0].position = ARENA + Vector2(60, 0)
	actor.current_health = actor.max_health
	guard.visible_enemies.assign(enemies.slice(0, 4))
	check(not guard.dangerous(), "Три стражника против четырёх держатся")
	peer.guard_ai.state = guard.State.RETREAT
	check(guard.dangerous(), "Отступающий союзник не усиливает группу")
	peer.guard_ai.state = guard.State.PATROL
	peer.current_health = enemies[0].attack_damage
	check(guard.dangerous(), "Союзник на один удар не считается свежим бойцом")
	peer.current_health = peer.max_health
	peer.position = ARENA + Vector2(185, 0)
	check(guard.dangerous(), "Дальний наблюдатель не обеспечивает поддержку")
	peer.position = ARENA + Vector2(5, -28)
	guard.visible_enemies.assign(enemies)
	guard.update_confirmed_danger()
	check(guard.dangerous() and not guard.danger_response_active(), "Перевес не меняет решение мгновенно")
	await frames(24)
	guard.visible_enemies.pop_back()
	guard.update_confirmed_danger()
	check(not guard.danger_response_active(), "Краткий перевес не вызывает отход")
	guard.visible_enemies.append(enemies[4])
	guard.update_confirmed_danger()
	await frames(24)
	guard.update_confirmed_danger()
	check(guard.danger_response_active(), "Устойчивые три против пяти требуют отхода")
	await _clear_units(enemies + [actor, ally, peer, brute])


func _armed_neighbors() -> void:
	var person := resident("peasant")
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	var escort = person.escort
	var enemy := monster(ARENA + Vector2(50, 0))
	await frames(3)
	check(not escort.can_start_local_defense(enemy), "Без оружия сохраняется самосохранение")
	choose_weapon(person, &"pitchfork")
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	check(escort.can_start_local_defense(enemy), "Крестьянин с вилами может сам принять бой один на один")
	var second := monster(ARENA + Vector2(50, 23))
	var neighbor := resident("artisan", ARENA + Vector2(18, -28))
	await frames(3)
	check(escort.can_resist(enemy), "До следующей оценки сохраняется начатое решение")
	await frames(48)
	check(not escort.can_resist(enemy) and escort._local_assessment.level == ASSESSMENT.Level.CRITICAL,
		"Безоружный сосед не помогает против двоих")
	choose_weapon(neighbor, &"hammer")
	neighbor.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	await frames(48)
	check(escort.can_resist(enemy) and escort._local_assessment.level == ASSESSMENT.Level.CONTESTED,
		"Поддержка вооружённого ремесленника позволяет устоять вдвоём")
	neighbor.escort.mode = neighbor.escort.Mode.FLEEING
	await frames(48)
	check(not escort.can_resist(enemy), "Убегающий сосед больше не считается поддержкой")
	var guard := resident("guard", ARENA + Vector2(20, -45))
	await frames(48)
	check(escort.can_resist(enemy), "Поддержку даёт и стражник вне своей группы")
	enemy.position = ARENA + Vector2(18, 0)
	escort.panic_courage_factor = 0.0
	_attack(enemy, [person])
	await frames(48)
	escort.update_combat()
	check(person.is_in_collision() and not person.threat_reaction.is_escaping(),
		"В контакте помощь соседа не забывается даже при нулевом сопротивлении панике")
	guard.guard_ai.state = guard.guard_ai.State.RETREAT
	await frames(48)
	escort.update_combat()
	check(person.threat_reaction.is_escaping(), "После потери поддержки при критической угрозе возможна паника")
	await _clear_units([person, enemy, second, neighbor, guard])


func _escort_cover() -> void:
	var person := resident("artisan")
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	choose_weapon(person, &"hunting_bow")
	var escort = person.escort
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	var guard := resident("guard", ARENA + Vector2(32, -40))
	escort.leader = guard.guard_ai
	escort.mode = escort.Mode.FOLLOWING
	guard.guard_ai.followers.append(escort)
	var enemy := monster(ARENA + Vector2(55, 0))
	var wall := StaticBody2D.new()
	wall.position = ARENA + Vector2(16, -20)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(20, 6)
	collision.shape = shape
	wall.add_child(collision)
	mission.add_child(wall)
	await frames(3)
	check(not escort.can_resist(enemy) and not escort._local_assessment.supported,
		"Лучник не полагается на лидера за стеной")
	wall.queue_free()
	await frames(48)
	check(escort.can_resist(enemy), "Видимый лидер позволяет лучнику помочь")
	var brute := _pursuer("brute", ARENA + Vector2(48, 23))
	brute.set_physics_process(false)
	await frames(48)
	check(escort._overwhelmed(enemy, true) and not escort.can_resist(enemy),
		"Спутник оценивает Громилу и обычного зомби одинаково для паники и инициативы")
	guard.guard_ai.visible_enemies.assign([enemy, brute])
	guard.guard_ai.update_confirmed_danger()
	check(not guard.guard_ai.avoids_engagement(), "Спутник ждёт подтверждения решения стражника")
	await frames(24)
	guard.guard_ai.update_confirmed_danger()
	check(guard.guard_ai.avoids_engagement(), "Спутник учитывает подтверждённую опасность лидера")
	await _clear_units([person, guard, enemy, brute])


func _player_attack() -> void:
	mission._guard_variants.assign([&"sword"])
	var actor := resident("guard")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true
	var first := _pursuer("", ARENA + Vector2(65, -12))
	var second := _pursuer("", ARENA + Vector2(65, 12))
	var guard = actor.guard_ai
	guard.seen_since[first.get_instance_id()] = guard.now()
	guard.seen_since[second.get_instance_id()] = guard.now()
	guard.next_decision = guard.now()
	_attack(first, [actor])
	_attack(second, [actor])
	var backed_off := false
	var saw_both := false
	for tick in 105:
		await frames(1)
		saw_both = saw_both or guard.visible_enemies.size() == 2
		backed_off = backed_off or guard.state in [guard.State.RETREAT, guard.State.RAISE_ALARM]
	print("RESULT 3.1 HP ", actor.current_health, " / ", first.current_health, " / ", second.current_health)
	check(saw_both and not backed_off and actor.position.x > ARENA.x + 5.0,
		"Мечник видит обоих и идёт навстречу")
	check(actor.current_health == actor.max_health - first.attack_damage - second.attack_damage,
		"Оба зомби по приказу игрока успевают ударить")
	check(first.current_health < first.max_health or second.current_health < second.max_health,
		"Стражник наносит ответный удар")
	await _clear_units([actor, first, second])
