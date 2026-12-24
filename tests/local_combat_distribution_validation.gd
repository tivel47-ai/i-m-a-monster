# Godot --headless --path . --fixed-fps 60 --script tests/local_combat_distribution_validation.gd
extends "res://tests/local_combat_target_validation.gd"


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if NavigationServer2D.map_get_iteration_id(nav) > 0:
			break
		await frames(1)
	await _pair()
	await _approaches()
	await _guard_limits()
	await _occupied()
	await _civilian(false)
	await _civilian(true)
	mission.queue_free()
	await frames(3)
	print("Local distribution: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _pair() -> void:
	var lead := _defender(&"sword")
	lead.position += Vector2(24, -12)
	var rear := _defender(&"sword")
	var first := monster(ARENA + Vector2(66, -8))
	var other := monster(ARENA + Vector2(60, 38))
	await frames(2)
	for actor in [lead, rear]:
		var guard = actor.guard_ai
		for enemy in [first, other]:
			guard.seen_since[enemy.get_instance_id()] = guard.now()
		actor.threat_detection.detection_enabled = true
		actor.autonomous_movement_enabled = true
		guard.next_decision = guard.now()
	await frames(3)
	check(lead.melee_route.target == first and rear.melee_route.target == other,
		"Два мечника выбрали разные подходы, хотя обоим ближе первый зомби")
	var changes := 0
	for tick in 85:
		await frames(1)
		if rear.guard_ai.pursuit_target != other.get_instance_id():
			changes += 1
	check(changes == 0, "Задний мечник не мечется между двумя целями")
	check(lead.encounter_attack_timer.target == first and rear.encounter_attack_timer.target == other,
		"Каждый мечник вступил в контакт со своим противником")
	check(first.current_health < first.max_health and other.current_health < other.max_health,
		"Урон получили оба противника")
	await _clear_units([lead, rear, first, other])


func _approaches() -> void:
	var actor := _defender(&"sword")
	var ally := _defender(&"sword")
	ally.position += Vector2(21, -16)
	var first := monster(ARENA + Vector2(60, 0))
	var other := monster(ARENA + Vector2(59, 35))
	var enemies: Array[Node2D] = [first, other]
	var allies: Array[Node2D] = [ally]
	await frames(2)
	ally.guard_ai.pursuit_target = first.get_instance_id()
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Одного намерения союзника недостаточно")
	ally.melee_route.update(ally, first, ally.melee_reach())
	check(TARGET.free_opponent(actor, first, enemies, allies) == other, "Учтён действующий подход союзника")
	actor.melee_route.update(actor, first, actor.melee_reach())
	check(TARGET.free_opponent(ally, first, enemies, [actor]) == null, "Передний не уступает свою цель заднему")
	actor.melee_route.cancel()
	check(TARGET.free_opponent(actor, first, [first], allies) == null, "Один противник допускает совместную атаку")
	other.position.x += 40
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Дальняя цель не уводит от ближней")
	other.position.x -= 40
	_attack(first, [actor])
	first.velocity = Vector2.LEFT * 40
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Прямая угроза важнее распределения")
	first.velocity = Vector2.ZERO
	await frames(3)
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Просроченный путь больше не учитывается")
	await _clear_units([actor, ally, first, other])


func _occupied() -> void:
	var actor := _defender(&"sword")
	var lead := resident("guard", ARENA + Vector2(62, -24))
	var peer := resident("guard", ARENA + Vector2(60, 49))
	var first := monster(ARENA + Vector2(62, -6))
	var other := monster(ARENA + Vector2(60, 31))
	var enemies: Array[Node2D] = [first, other]
	var allies: Array[Node2D] = [lead, peer]
	for unit in enemies:
		unit.issue_player_move_order(ARENA + Vector2(150, 0))
	await frames(2)
	lead.try_melee_contact(first)
	peer.try_melee_contact(other)
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Если обе цели заняты, можно продолжить совместную атаку")
	peer.queue_free()
	await frames(2)
	check(TARGET.free_opponent(actor, first, enemies, allies) == other, "Выбывший боец не удерживает цель")
	var wall := StaticBody2D.new()
	wall.position = ARENA + Vector2(36, -14)
	var shape := RectangleShape2D.new()
	shape.size = Vector2(3, 10)
	var collision := CollisionShape2D.new()
	collision.shape = shape
	wall.add_child(collision)
	mission.add_child(wall)
	await frames(2)
	check(actor.threat_detection.can_see(first) and not actor.threat_detection.can_see(lead)
			and TARGET.free_opponent(actor, first, enemies, allies) == null,
		"Скрытый союзник не влияет на распределение")
	wall.queue_free()
	await frames(2)
	actor.defense.local_combat_assessment = false
	check(TARGET.free_opponent(actor, first, enemies, allies) == null, "Без местной оценки распределение отключено")
	actor.defense.local_combat_assessment = true
	await _clear_units([actor, lead, first, other])


func _guard_limits() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var ally := resident("guard", ARENA + Vector2(60, -18))
	var first := monster(ARENA + Vector2(60, 0))
	var other := monster(ARENA + Vector2(54, 42))
	first.issue_player_move_order(ARENA + Vector2(140, 0))
	await frames(2)
	check(ally.try_melee_contact(first) and TARGET.priority(actor, first) == TARGET.Priority.ORDINARY,
		"Союзник бьёт уходящего зомби без запроса помощи")
	guard.local_allies.assign([ally])
	guard.visible_enemies.assign([first, other])
	guard.pursuit_target = first.get_instance_id()
	guard.pursuit_origin = ARENA - Vector2(12, 0)
	guard.pursuit_started = guard.now() - 0.4
	var start: float = guard.pursuit_started
	guard.pursuit_started_outside_territory = true
	guard.pursuit_distance = 74.0
	check(guard._distribute_melee_target(first) == first, "Новая цель за границей погони отклонена")
	guard.pursuit_distance = 260.0
	var blocker := resident("peasant", ARENA + Vector2(21, 17))
	await frames(2)
	actor.melee_route.update(actor, first, actor.melee_reach())
	var path: PackedVector2Array = actor.melee_route.path.duplicate()
	check(not path.is_empty() and guard._distribute_melee_target(first) == first
			and actor.melee_route.target == first and actor.melee_route.path == path,
		"Закрытый прямой подход не отнимает прежний путь")
	blocker.queue_free()
	await frames(2)
	var ranged := _defender(&"crossbow")
	ranged.position -= Vector2(22, 0)
	check(TARGET.free_opponent(ranged, first, guard.visible_enemies, guard.local_allies) == null,
		"Арбалетчик сохраняет выбор для стрельбы")
	ranged.queue_free()
	await frames(2)
	check(guard._distribute_melee_target(first) == other and actor.melee_route.target == other
			and actor.melee_route.path.size() == 1, "После открытия прохода выбран прямой путь")
	check(guard.pursuit_started == start and guard.pursuit_origin == ARENA - Vector2(12, 0),
		"Распределение не продлевает погоню")
	_attack(first, [ally])
	await frames(2)
	check(TARGET.priority(actor, first) == TARGET.Priority.ALLY and guard._select_combat_target() == other,
		"Ответный удар по союзнику не разворачивает защитника сразу")
	_attack(first, [actor])
	first.velocity = Vector2.LEFT * 40
	check(guard._select_combat_target() == first, "Нападение на себя не ждёт окончания задержки")
	await _clear_units([actor, ally, first, other])


func _civilian(withdraw: bool) -> void:
	var actor := resident("artisan")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	var escort = actor.escort
	choose_weapon(actor, &"hammer")
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	var ally := resident("guard", ARENA + Vector2(68, -18))
	var first := monster(ARENA + Vector2(68, 0))
	var other := monster(ARENA + Vector2(60, 42))
	first.issue_player_move_order(ARENA + Vector2(140, 0))
	await frames(2)
	ally.try_melee_contact(first)
	var sensor = actor.threat_detection
	sensor.detection_enabled = true
	sensor.recognition_delay_min = 0.5
	sensor.recognition_delay_max = 0.5
	sensor.awareness = sensor.Awareness.AWARE
	sensor.recognized_target = first
	actor.autonomous_movement_enabled = true
	await frames(2)
	check(actor.melee_route.target == first and sensor.pending_target == other,
		"Ремесленник продолжает бой и распознаёт свободную цель")
	await frames(14)
	check(actor.get_recognized_threat() == first, "Новая цель не обходит задержку распознавания")
	if withdraw:
		ally.position -= Vector2(40, 0)
	await frames(20)
	if withdraw:
		check(actor.get_recognized_threat() == first, "После ухода союзника прежняя цель сохранена")
	else:
		check(actor.get_recognized_threat() == other and actor.melee_route.target == other,
			"После распознавания ремесленник получает проверенный подход")
		await frames(90)
		check(actor.encounter_attack_timer.target == other and other.current_health < other.max_health,
			"Ремесленник доходит до свободного зомби и бьёт его")
	await _clear_units([actor, ally, first, other])
