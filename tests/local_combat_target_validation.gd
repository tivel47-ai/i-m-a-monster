# Godot --headless --path . --fixed-fps 60 --script tests/local_combat_target_validation.gd
extends "res://tests/local_combat_assessment_validation.gd"

const TARGET = preload("res://scripts/local_combat_target.gd")


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	await _priorities()
	await _guard_intercept()
	await _melee_switch()
	await _armed_help()
	await _ranged_help()
	await _boundaries()
	mission.queue_free()
	await frames(3)
	print("Local targets: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _defender(variant: StringName) -> Node2D:
	mission._guard_variants.assign([variant])
	var actor := resident("guard")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	return actor


func _priorities() -> void:
	var actor := _defender(&"sword")
	var ally := resident("guard", ARENA + Vector2(48, -22))
	var neighbor := resident("peasant", ARENA + Vector2(64, 34))
	var ordinary := monster(ARENA + Vector2(26, 0))
	var first := monster(ally.position - Vector2(18, 0))
	var second := monster(neighbor.position - Vector2(18, 0))
	var choices: Array[Node2D] = [ordinary, first, second]
	await frames(2)
	check(TARGET.choose(actor, choices) == ordinary, "Без срочной причины выбирается ближайший противник")
	check(TARGET.choose(actor, choices, second) == second, "Более близкая цель не сбивает погоню")
	_attack(first, [ally])
	check(TARGET.choose(actor, choices, ordinary) == first, "Можно перехватить атакующего союзника")
	_attack(second, [neighbor])
	check(TARGET.choose(actor, choices, first) == second, "Безоружному соседу помощь нужнее")
	choose_weapon(neighbor, &"axe")
	neighbor.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	check(TARGET.choose(actor, choices) == first and TARGET.choose(actor, choices, second) == second,
		"При равной срочности выбирается ближайший союзник, начатая помощь сохраняется")
	_attack(ordinary, [actor])
	check(TARGET.choose(actor, choices, first) == first, "Неподвижный зомби не выдаёт приказ игрока")
	ordinary.velocity = Vector2.LEFT * 40.0
	check(TARGET.choose(actor, choices, first) == ordinary, "Явное нападение на себя важнее помощи")
	ordinary.velocity = Vector2.RIGHT * 40.0
	check(TARGET.choose(actor, choices, first) == first, "Уходящий противник не считается прямой атакой")
	actor.unit_vision.face_for_pose(Vector2.LEFT)
	check(TARGET.priority(actor, first) == TARGET.Priority.ORDINARY, "Атака за пределами обзора не даёт приоритета")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	first.issue_player_move_order(ARENA + Vector2(150, -30))
	check(TARGET.priority(actor, first) == TARGET.Priority.ORDINARY, "Одностороннего контакта недостаточно для помощи")
	await _clear_units([actor, ally, neighbor, ordinary, first, second])


func _guard_intercept() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var neighbor := resident("peasant", ARENA + Vector2(67, 25))
	var attacker := monster(ARENA + Vector2(49, 25))
	var other := monster(ARENA + Vector2(80, -34))
	await frames(2)
	guard.pursuit_target = other.get_instance_id()
	guard.pursuit_origin = ARENA - Vector2(24, 0)
	guard.pursuit_started = guard.now() - 0.6
	guard.pursuit_started_outside_territory = true
	var start: float = guard.pursuit_started
	guard.visible_enemies.assign([other, attacker])
	_attack(attacker, [neighbor])
	check(guard._select_combat_target(false) == other, "Между тактическими проверками сохраняется цель")
	guard.pursuit_seconds = 0.3
	check(guard._select_combat_target() == other, "Помощь не возобновляет просроченную погоню")
	guard.pursuit_seconds = 8.0
	guard.pursuit_distance = 55.0
	check(guard._select_combat_target() == other, "Помощь не расширяет границы погони")
	guard.pursuit_distance = 260.0
	for enemy in [other, attacker]:
		guard.seen_since[enemy.get_instance_id()] = guard.now()
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true
	guard.next_decision = guard.now()
	await frames(3)
	check(guard.pursuit_target == attacker.get_instance_id() and guard.pursuit_started == start
			and guard.pursuit_origin == ARENA - Vector2(24, 0),
		"Стражник меняет цель с сохранением времени и точки погони")
	await frames(55)
	check(actor.is_in_collision() and actor.encounter_attack_timer.target == attacker,
		"Стражник физически приходит на помощь")
	check(attacker.current_health <= attacker.max_health - actor.attack_damage and attacker.aggro_target == neighbor,
		"Защитник бьёт нападающего, не отменяя приказ игрока")
	await _clear_units([actor, neighbor, attacker, other])


func _melee_switch() -> void:
	var actor := _defender(&"shield")
	var neighbor := resident("peasant", ARENA + Vector2(36, 0))
	var first := monster(ARENA + Vector2(18, 0))
	var second := monster(ARENA + Vector2(0, 18))
	_attack(first, [neighbor])
	check(actor.try_melee_contact(first), "Стражник начинает удар в защиту крестьянина")
	await frames(10)
	_attack(second, [actor])
	check(actor.encounter_attack_timer.target == first, "Новая атака не сбивает начатый замах")
	await frames(12)
	check(first.current_health <= first.max_health - actor.attack_damage and second.current_health == second.max_health,
		"Первый удар попадает по исходной цели")
	check(actor.encounter_attack_timer.target == second, "Второй удар направлен на собственного нападающего")
	await frames(floori(actor.attack_interval * 60) - 8)
	check(second.current_health == second.max_health, "Смена цели сохраняет перезарядку")
	await frames(10)
	check(second.current_health == second.max_health - actor.attack_damage, "Следующий удар проходит один раз")
	await _clear_units([actor, neighbor, first, second])


func _armed_help() -> void:
	var actor := resident("artisan")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	var escort = actor.escort
	var ally := resident("guard", ARENA + Vector2(25, -24))
	var victim := resident("peasant", ARENA + Vector2(64, 23))
	var first := monster(ARENA + Vector2(33, 0))
	var attacker := monster(ARENA + Vector2(46, 23))
	var sensor = actor.threat_detection
	await frames(2)
	_attack(attacker, [victim])
	check(sensor._nearest_visible_threat() == first, "Безоружный житель замечает ближайшую угрозу")
	choose_weapon(actor, &"hammer")
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	check(sensor._nearest_visible_threat() == attacker, "Вооружённый житель замечает нападение на соседа")
	escort._initiative_origin = ARENA - Vector2(50, 0)
	check(sensor._nearest_visible_threat() == first, "Инициатива не уводит за границу местного боя")
	escort._initiative_origin = Vector2.INF
	escort.mode = escort.Mode.FOLLOWING
	escort.leader = ally.guard_ai
	escort.last_leader_point = ARENA - Vector2(50, 0)
	check(sensor._nearest_visible_threat() == first, "Спутник учитывает зону помощи лидеру")
	escort.release("test")
	sensor.recognition_delay_min = 0.5
	sensor.recognition_delay_max = 0.5
	sensor.detection_enabled = true
	sensor.awareness = sensor.Awareness.AWARE
	sensor.recognized_target = first
	check(escort.can_resist(first) and sensor.pending_target == attacker, "Соседняя стража позволяет начать помощь")
	await frames(14)
	check(actor.get_recognized_threat() == first, "Текущая цель сохраняется до распознавания новой")
	paused = true
	await frames(40)
	paused = false
	check(actor.get_recognized_threat() == first, "Пауза останавливает распознавание")
	await frames(20)
	check(actor.get_recognized_threat() == attacker and not actor.threat_reaction.episode_active,
		"Распознанный нападающий становится целью без нового испуга")
	sensor.recognized_target = first
	escort._assessment_until = 0.0
	escort.can_resist(first)
	attacker.issue_player_move_order(ARENA + Vector2(90, 0))
	await frames(32)
	check(actor.get_recognized_threat() == first and not is_instance_valid(sensor.pending_target),
		"Если нападение прекратилось до распознавания, житель сохраняет прежнюю цель")
	await _clear_units([actor, ally, victim, first, attacker])


func _ranged_help() -> void:
	var actor := _defender(&"crossbow")
	var guard = actor.guard_ai
	var other := monster(ARENA + Vector2(95, -25))
	var neighbor := resident("peasant", ARENA + Vector2(51, 24))
	var attacker := monster(ARENA + Vector2(69, 24))
	await frames(2)
	check(actor.try_fire_defense_bolt(other), "Арбалетчик выпускает первый болт")
	var hits: Array[Node2D] = []
	for child in mission.get_children():
		if child.has_signal("impacted"):
			child.impacted.connect(func(_weapon, _point, target): hits.append(target))
	var ready: float = actor.ranged_ready_at
	guard.pursuit_target = other.get_instance_id()
	guard.pursuit_origin = ARENA
	guard.pursuit_started = guard.now()
	guard.visible_enemies.assign([other, attacker])
	_attack(attacker, [neighbor])
	var selected: Node2D = guard._select_combat_target()
	check(selected == attacker and guard.hold_for_bolt(selected) and actor.ranged_ready_at == ready,
		"Смена цели для помощи не ускоряет перезарядку арбалета")
	await frames(25)
	check(hits == [other] and other.current_health == other.max_health - actor.defense_ranged_damage,
		"Выпущенный болт продолжает лететь к исходной цели")
	attacker.issue_player_move_order(ARENA + Vector2(130, 24))
	other.position = ARENA + Vector2(49, 6)
	_attack(other, [neighbor])
	check(TARGET.priority(actor, other) == TARGET.Priority.UNARMED and guard._select_combat_target() == attacker,
		"Смена нападающего не вызывает немедленного второго переключения")
	_attack(other, [actor])
	other.velocity = Vector2.LEFT * 40.0
	check(guard._select_combat_target() == other, "Прямая угроза себе имеет приоритет и в течение защитной паузы")
	await _clear_units([actor, other, neighbor, attacker])


func _boundaries() -> void:
	var actor := _defender(&"spear")
	var victim := resident("artisan", ARENA + Vector2(95, 0))
	var attacker := monster(ARENA + Vector2(77, 0))
	var other := monster(ARENA + Vector2(60, -12))
	await frames(2)
	_attack(attacker, [victim])
	var choices: Array[Node2D] = [other, attacker]
	actor.guard_ai.local_allies.assign([victim])
	check(TARGET.choose(actor, choices) == attacker and TARGET.choose(actor, choices, other) == other,
		"Бонус копейщика в 25 единиц помогает выбрать первую цель без расширения радиуса перехвата")
	var wall := StaticBody2D.new()
	wall.position = ARENA + Vector2(86, 0)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(3, 30)
	var collision := CollisionShape2D.new()
	collision.shape = shape
	wall.add_child(collision)
	mission.add_child(wall)
	await frames(2)
	check(actor.threat_detection.can_see(attacker) and not actor.threat_detection.can_see(victim)
			and TARGET.choose(actor, choices) == other,
		"Видимый противник не выдаёт скрытого стеной жителя")
	wall.position.x -= 24.0
	attacker.position.x -= 24.0
	victim.position.x -= 24.0
	await frames(2)
	check(actor.threat_detection.can_see(attacker) and not actor.threat_detection.can_see(victim)
			and TARGET.priority(actor, attacker) == TARGET.Priority.ORDINARY,
		"Стена препятствует перехвату и внутри радиуса помощи")
	wall.queue_free()
	victim.position = ARENA + Vector2(126, 0)
	attacker.position = ARENA + Vector2(108, 0)
	await frames(2)
	_attack(attacker, [victim])
	check(TARGET.priority(actor, attacker) == TARGET.Priority.ORDINARY, "Дальняя схватка не уводит стражника")
	var alert = actor.defense.alert
	alert.set_debug_level(alert.Level.ORGANIZED_DEFENSE)
	check(not TARGET.enabled(actor), "Организованная оборона сохраняет свой выбор цели")
	await _clear_units([actor, victim, attacker, other])
