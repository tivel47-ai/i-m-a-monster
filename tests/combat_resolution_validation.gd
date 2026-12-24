# Godot --headless --path . --fixed-fps 60 --script tests/combat_resolution_validation.gd
extends "res://tests/local_combat_target_validation.gd"


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	await _boundary()
	await _replacement()
	await _contacts()
	await _lost()
	await _death()
	await _fire()
	await _civilian()
	await _follower()
	mission.queue_free()
	await frames(3)
	print("Combat resolution: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _start(actor: Node2D, enemy: Node2D) -> void:
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true
	actor.guard_ai.observe(enemy)
	actor.guard_ai.next_decision = actor.defense.elapsed


func _boundary() -> void:
	var actor := _defender(&"shield")
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(225, 0))
	await frames(3)
	_start(actor, enemy)
	await frames(6)
	check(guard.visible_enemies.has(enemy) and actor.position == ARENA and guard.pursuit_started == -INF,
		"Щитоносец видит зомби за своей границей 208, время погони ещё не идёт")
	# Прошло больше восьми секунд. Стражник ещё смотрит в ту же сторону.
	actor.defense.elapsed += 9.0
	guard.next_decision = guard.now()
	actor.wait_remaining = 1.0
	check(not guard.update_ai(1.0 / 60.0) and guard.peaceful_duty(),
		"Дальнее наблюдение больше не удерживает патруль")
	enemy.position = ARENA + Vector2(180, 0)
	guard.next_decision = guard.now()
	await frames(18)
	check(guard.state == guard.State.COMBAT and actor.position.x > ARENA.x + 2.0
			and guard.pursuit_started >= guard.now() - 0.4,
		"После долгого ожидания щитоносец начинает сближение с вошедшей в границы целью")
	await _clear_units([actor, enemy])


func _replacement() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var first := monster(ARENA + Vector2(96, 0))
	var other := monster(ARENA + Vector2(114, 22))
	await frames(3)
	_start(actor, first)
	guard.observe(other)
	guard.pursuit_seconds = 0.65
	await frames(18)
	var started: float = guard.pursuit_started
	check(is_finite(started) and guard.pursuit_target == first.get_instance_id(),
		"Мечник начал погоню за ближайшим зомби")
	first.position = ARENA - Vector2(450, 0)
	await frames(6)
	check(guard.pursuit_target == other.get_instance_id() and guard.pursuit_started == started
			and guard.pursuit_origin == ARENA, "Исчезновение первой цели не обновляет пределы погони")
	await frames(26)
	var stopped: Vector2 = actor.position
	check(guard.state == guard.State.ALERT_PATROL and not actor.has_destination,
		"На второй цели сработал исходный срок")
	var report: Dictionary = guard._report(first.get_instance_id(), stopped + Vector2(0, -50), 1, true)
	var task: Dictionary = guard.memory.offer(guard.State.ASSIST, report, guard.now())
	await frames(195)
	check(guard.memory.tasks.has(task) and task.status == "active" and actor.position.y < stopped.y - 1.0,
		"После короткого наблюдения стражник выполняет местную просьбу о помощи")
	check(not guard.memory.tasks.any(func(t): return t.kind == guard.State.SEARCH),
		"Потеря противника за пределами времени не запускает обходную погоню")
	other.position = actor.position + Vector2(14, 0)
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	guard.observe(other)
	guard.next_decision = guard.now()
	await frames(3)
	check(actor.is_in_collision() and guard.state == guard.State.COMBAT,
		"Исчерпанное время погони не запрещает обороняться в контакте")
	await _clear_units([actor, first, other])


func _contacts() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var target := monster(ARENA + Vector2(102, 0))
	await frames(3)
	_start(actor, target)
	await frames(10)
	var first := monster(actor.position + Vector2(15, -9))
	var second := monster(actor.position + Vector2(15, 9))
	await frames(2)
	check(first.engage_defender(actor) and second.engage_defender(actor),
		"Два других противника перехватили стражника во время погони")
	var before: float = guard.pursuit_contact_seconds
	await frames(6)
	check(guard.pursuit_target == target.get_instance_id()
			and is_equal_approx(guard.pursuit_contact_seconds - before, 6.0 / 60.0),
		"Оба контакта вместе приостанавливают часы ровно на время боя")
	await _clear_units([actor, first, second, target])


func _lost() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(85, 0))
	guard.pursuit_distance = 100.0
	await frames(3)
	_start(actor, enemy)
	await frames(12)
	var started: float = guard.pursuit_started
	var point: Vector2 = enemy.position
	enemy.position = ARENA + Vector2(480, 0)
	guard.next_decision = guard.now()
	await frames(4)
	var search: Dictionary = guard.active
	check(search.get("kind") == guard.State.SEARCH and search.point == point and search.points.size() in [1, 2, 3],
		"Поиск использует последнее видимое место, без координат скрывшегося зомби")
	for sample in search.get("points", []):
		check(sample.distance_to(ARENA) <= guard.pursuit_distance, "Точка поиска внутри исходной границы")
	enemy.position = point
	await frames(2)
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	check(actor.threat_detection._is_visible_target(enemy), "Зомби снова в поле зрения")
	guard.observe(enemy)
	guard.next_decision = guard.now()
	await frames(3)
	check(search.get("status") == "completed" and guard.state == guard.State.COMBAT
			and guard.pursuit_started == started, "Повторное обнаружение завершило поиск без новой погони")
	guard.search_seconds = 0.6
	enemy.position = ARENA + Vector2(500, 0)
	enemy._die()
	guard.next_decision = guard.now()
	await frames(4)
	check(guard.state == guard.State.SEARCH, "Скрытая гибель зомби не отменяет проверку последней позиции")
	await frames(160)
	check(guard.active.is_empty() and guard.pursuit_target == 0 and guard.peaceful_duty(),
		"После проверки района стражник свободен для патруля")
	check(guard.memory.incidents.has(enemy.get_instance_id()) and not guard.cleared_incidents.has(enemy.get_instance_id()),
		"Неудачный поиск не объявляет угрозу устранённой")
	await _clear_units([actor, enemy])


func _death() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(72, 0))
	await frames(3)
	_start(actor, enemy)
	await frames(10)
	enemy._die()
	guard.next_decision = guard.now()
	await frames(3)
	check(guard.last_seen_id == 0 and guard.peaceful_duty() and actor.melee_route.target == null
			and guard.memory.tasks.is_empty(), "Стражник не разыскивает зомби, погибшего у него на глазах")
	await _clear_units([actor, enemy])


func _fire() -> void:
	var actor := _defender(&"crossbow")
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(160, 0))
	await frames(3)
	_start(actor, enemy)
	await frames(12)
	check(actor.ranged_ready_at > guard.now() and guard.pursuit_started == -INF,
		"Стрельба с исходной позиции не расходует погоню")
	enemy.position = ARENA + Vector2(220, 0)
	guard.next_decision = guard.now()
	await frames(12)
	check(is_finite(guard.pursuit_started) and actor.position.x > ARENA.x, "Арбалетчик начинает погоню при сближении")
	await _clear_units([actor, enemy])


func _civilian() -> void:
	var actor := resident("artisan")
	choose_weapon(actor, &"hammer")
	var escort = actor.escort
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	var enemy := monster(ARENA + Vector2(56, 0))
	await frames(3)
	actor.threat_detection.recognized_target = enemy
	check(escort.update_local_defense(1.0 / 60.0), "Вооружённый ремесленник начал местную защиту")
	var deadline: float = escort._initiative_until
	actor.threat_detection.reset_awareness()
	check(not escort.update_local_defense(1.0 / 60.0) and actor.melee_route.target == null,
		"Житель отпускает маршрут сразу после потери врага")
	actor.position = ARENA + Vector2(30, 0)
	enemy.position = ARENA + Vector2(90, 0)
	actor.threat_detection.recognized_target = enemy
	check(not escort.update_local_defense(1.0 / 60.0), "Короткая потеря врага не сдвигает радиус защиты за жителем")
	enemy.position = ARENA + Vector2(64, 0)
	check(escort.update_local_defense(1.0 / 60.0) and escort._initiative_until == deadline
			and escort._initiative_origin == ARENA, "Вернувшаяся угроза не продлевает самостоятельный бой")
	actor.threat_detection.reset_awareness()
	escort.update_local_defense(1.0 / 60.0)
	actor.defense.elapsed += actor.threat_reaction.safety_timeout + 0.1
	check(not escort.update_local_defense(1.0 / 60.0) and not escort._initiative_origin.is_finite(),
		"После спокойного промежутка прежние ограничения сняты")
	await _clear_units([actor, enemy])


func _follower() -> void:
	var actor := resident("artisan")
	var leader := _defender(&"sword")
	leader.position = ARENA + Vector2(16, 20)
	var escort = actor.escort
	choose_weapon(actor, &"hammer")
	escort.arm_from(WEAPONS.Source.RECRUITMENT)
	escort.leader = leader.guard_ai
	leader.guard_ai.followers.append(escort)
	escort.mode = escort.Mode.FOLLOWING
	leader.guard_ai.state = leader.guard_ai.State.COMBAT
	var enemy := monster(ARENA + Vector2(58, 0))
	await frames(3)
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	actor.threat_detection.recognized_target = enemy
	check(escort.update_escort(1.0 / 60.0) and actor.melee_route.target == enemy, "Спутник присоединился к бою")
	actor.threat_detection.reset_awareness()
	leader.guard_ai.state = leader.guard_ai.State.PATROL
	check(escort.update_escort(1.0 / 60.0) and actor.melee_route.target == null
			and escort.leader == leader.guard_ai and escort.mode == escort.Mode.FOLLOWING,
		"Спутник возобновляет сопровождение без самостоятельного поиска")
	await _clear_units([actor, leader, enemy])
