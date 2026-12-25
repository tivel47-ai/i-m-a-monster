# Godot --headless --path . --fixed-fps 60 --script tests/surprise_attack_validation.gd
extends "res://tests/combat_movement_validation.gd"


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	await _ambush("peasant")
	await _ambush("artisan")
	await _ambush("priest")
	await _blocked()
	await _splash()
	await _repeated()
	await _interrupted()
	await _well()
	await _guard()
	await _exceptions()
	await _indoors()
	mission.queue_free()
	await frames(3)
	print("Surprise attack: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _free_resident(role: String, point := ARENA) -> Node2D:
	var person := resident(role, point)
	person.autonomous_movement_enabled = true
	person.wait_remaining = 20.0
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	return person


func _ambush(role: String) -> void:
	var person := _free_resident(role)
	var enemy := _pursuer("", ARENA - Vector2(18, 0))
	var response = person.threat_reaction
	person.threat_detection.detection_enabled = true
	person.current_activity = person.Activity.WORK
	person.is_performing_activity = true
	check(person.threat_detection.can_see(enemy) == (role == "priest"), role + " сохраняет штатный обзор со спины")
	_attack(enemy, [person])
	await frames(12)
	check(person.is_in_collision() and not person.is_performing_activity and not response.is_escaping()
			and person.current_health == person.max_health, role + " прерывает работу, засаду не предугадывает")
	await frames(10)
	check(person.current_health == person.max_health - enemy.attack_damage and response.is_escaping()
			and not response.has_route and response.seeking_home, role + " реагирует на реальное попадание")
	var remaining: float = response.action_remaining
	paused = true
	await frames(12)
	paused = false
	check(remaining > 0.0 and remaining == response.action_remaining, role + " пауза сохраняет задержку")
	person.unit_vision.face_for_pose(Vector2.ZERO)
	await frames(32)
	check(response.has_route and person.position.x > ARENA.x + 12.0 and not person.is_in_collision(),
			role + " разрывает контакт по свободному пути")
	var expected: float = 0.0 if role == "priest" else person.attack_damage
	check(enemy.max_health - enemy.current_health == expected, role + " сохраняет штатное право на ответ")
	check(person.local_warning.firsthand_report.is_empty() == (role != "priest"),
			role + " запоминает для предупреждения только видимую цель")
	await _clear_pair(person, enemy)


func _blocked() -> void:
	var person := _free_resident("artisan")
	var enemy := monster(ARENA - Vector2(10, 0))
	enemy.attack_damage = 1.0
	var blockers := [monster(ARENA + Vector2(9, 0)), monster(ARENA + Vector2(0, -17)),
			monster(ARENA + Vector2(0, 17))]
	_attack(enemy, [person])
	await frames(ceili(person.attack_interval * 60) + 35)
	check(person.is_in_collision() and person.position.distance_to(ARENA) < 3.0
			and enemy.max_health - enemy.current_health >= person.attack_damage * 2,
			"Зажатый ремесленник продолжает защищаться")
	for other in blockers:
		other.queue_free()
	await frames(ceili(person.threat_reaction.reassess_interval * 60) + 25)
	check(person.position.distance_to(ARENA) > 10.0 and not person.is_in_collision(),
			"После освобождения прохода ремесленник уходит")
	await _clear_pair(person, enemy)


func _splash() -> void:
	var primary := resident("guard")
	var side := _free_resident("artisan", ARENA + Vector2(0, 10))
	var brute := _pursuer("brute", ARENA - Vector2(12, 0))
	var response = side.threat_reaction
	side.local_warning.communication_enabled = false
	side.has_destination = true
	side.destination = ARENA + Vector2(0, 120)
	brute._brute_hit(primary)
	check(side.current_health < side.max_health and not side.is_in_collision() and not side.has_destination
			and response.is_escaping(), "Побочный урон Громилы прерывает прогулку без шума и ближнего контакта")
	var origin: Vector2 = brute.position
	brute.queue_free()
	await frames(27)
	check(response.threat_position == origin and response.has_route and side.position.distance_to(origin) > 25,
			"После исчезновения Громилы остаётся место удара")
	await _clear_pair(side, primary)


func _repeated() -> void:
	var person := _free_resident("peasant")
	var first := monster(ARENA - Vector2(28, 0))
	var second := monster(ARENA + Vector2(0, -30))
	var response = person.threat_reaction
	person.take_damage(1.0, first)
	await frames(5)
	var remaining: float = response.action_remaining
	person.take_damage(1.0, second)
	check(response.action_remaining == remaining and response.threat_target == first,
			"Повторный удар с другой стороны не перезапускает реакцию")
	await frames(9)
	var goal: Vector2 = response.route_destination
	var retry: float = response.refresh_remaining
	second.position = person.position - Vector2(0, 16)
	_attack(second, [person])
	person.receive_zombie_attack(1.0, 0.0, second)
	check(person.is_encounter_owner(second) and response.has_route and response.route_destination == goal
			and response.refresh_remaining == retry and response.threat_target == first,
			"Второй монстр в контакте не сбрасывает действующий маршрут")
	first.queue_free()
	await _clear_pair(person, second)


func _interrupted() -> void:
	var person := _free_resident("artisan")
	var enemy := monster(ARENA - Vector2(30, 0))
	var response = person.threat_reaction
	response.respond_to_report(ARENA + Vector2(70, 0))
	check(response.report_based, "До нападения ремесленник полагается на чужое предупреждение")
	person.receive_zombie_attack(1.0, 0.0, enemy, true)
	check(response.is_escaping() and not response.report_based and response.threat_position == enemy.position,
			"Личное попадание важнее прежнего сообщения")
	response.cancel_response()
	response._begin_threat_episode(enemy)
	response._enter_reaction(response.Reaction.FROZEN)
	person.receive_zombie_attack(1.0, 0.0, enemy, true)
	await frames(14)
	check(response.is_escaping() and response.has_route and response.action_remaining == 0.0,
			"Первый удар выводит из обычного оцепенения")
	person.receive_zombie_attack(1.0, 1.0, enemy, true)
	check(not response.has_route and not response.seeking_home and not response.is_escaping(),
			"Заражение при следующем ударе прерывает бегство")
	await _clear_pair(person, enemy)


func _well() -> void:
	var well = mission.get_node("SquareWell")
	var person := _free_resident("peasant", well.approach_position())
	person.current_zone = mission.get_node("ActivityZones/WorkWell")
	person.current_activity = person.Activity.WORK
	person.is_performing_activity = true
	check(well.join_queue(person), "Крестьянин занял место у колодца")
	var enemy := monster(person.position - Vector2(25, 0))
	person.take_damage(1.0, enemy)
	check(well._next_worker != person and not well._queue.has(person) and not person.is_performing_activity
			and person.threat_reaction.is_escaping(), "Попадание освобождает очередь у колодца")
	await _clear_pair(person, enemy)


func _exceptions() -> void:
	var enemy := monster(ARENA - Vector2(18, 0))
	var person := _free_resident("peasant")
	person.take_damage(0.0, enemy)
	person.take_damage(1.0)
	check(not person.threat_reaction.episode_active, "Нулевой и безымянный урон не запускают бегство")
	person.receive_zombie_attack(2.0, 1.0, enemy, true)
	check(not person.transformation_timer.is_stopped() and not person.threat_reaction.is_escaping(),
			"Превращение важнее бегства")
	person.queue_free()
	person = _free_resident("artisan")
	person.take_damage(person.max_health, enemy)
	check(person.is_dead() and not person.threat_reaction.episode_active, "Смертельный удар не запускает движение")
	person.queue_free()
	person = _free_resident("peasant")
	choose_weapon(person, &"sling")
	person.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	_attack(enemy, [person])
	person.receive_zombie_attack(1.0, 0.0, enemy)
	check(person.is_in_collision() and person.escort.armed and not person.threat_reaction.is_escaping(),
			"Вооружённый крестьянин сохраняет боевую тактику")
	await _clear_pair(person, enemy)


func _guard() -> void:
	var guard := _free_resident("guard")
	var enemy := monster(ARENA - Vector2(38, 0))
	guard.threat_detection.detection_enabled = true
	guard.guard_patrol.pause_remaining = 20.0
	guard.local_warning.hear_noise(ARENA + Vector2(0, 80), guard.defense.observation_rng)
	guard.local_warning.communication_enabled = false
	guard.receive_zombie_attack(2.0, 0.0, enemy, true)
	check(guard.local_warning.attention_point == enemy.position and not guard.threat_reaction.is_escaping()
			and guard.guard_ai.memory.incidents.is_empty(), "Стражник обращает внимание на удар вместо шума без донесения")
	guard.unit_vision.face_for_pose(Vector2.ZERO)
	await frames(43)
	check(guard.threat_detection.can_see(enemy) and not guard.threat_reaction.is_escaping(),
			"Стражник поворачивается в сторону нападения")
	enemy.position = guard.position - Vector2(15, 0)
	_attack(enemy, [guard])
	guard.receive_zombie_attack(2.0, 0.0, enemy)
	check(not guard.threat_reaction.is_escaping() and not guard.encounter_attack_timer.is_stopped(),
			"Стражник сохраняет ответный удар в контакте")
	await _clear_pair(guard, enemy)


func _indoors() -> void:
	var room = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home1")]
	var person := _free_resident("peasant", room.shelter_approach())
	check(room.request_shelter(person), "Дом принимает жителя")
	for tick in 180:
		if person.interior_building == room:
			break
		await frames(1)
	var enemy := monster(room.layout.interior())
	room._enter_monster(enemy)
	person.receive_zombie_attack(1.0, 0.0, enemy, true)
	check(person.current_health < person.max_health and person.interior_building == room
			and person.building_task == room and not person.threat_reaction.episode_active,
			"В помещении бой остаётся у контроллера здания")
