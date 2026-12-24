# Godot --headless --path . --fixed-fps 60 --script tests/guard_retreat_validation.gd
extends "res://tests/local_combat_target_validation.gd"


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, ARENA, ARENA + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	await _directions()
	await _redirection()
	await _trapped()
	await _blocked_bell()
	await _bell_after_retreat()
	await _limited_retreat()
	mission.queue_free()
	await frames(3)
	print("Guard retreat: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures or checks != 32 else 0)


func _start(actor: Node2D, enemies: Array[Node2D]) -> void:
	var guard = actor.guard_ai
	for enemy in enemies:
		guard.seen_since[enemy.get_instance_id()] = guard.now()
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true
	guard.next_decision = guard.now()


func _directions() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var plan = guard.withdrawal
	var enemy := monster(ARENA + Vector2(32, 0))
	var ally := resident("guard", ARENA - Vector2(90, 0))
	await frames(3)
	guard.visible_enemies.assign([enemy])
	guard.local_allies.assign([ally])
	guard.confirmed_danger = true
	plan.spent = true
	plan.observe(guard)
	var point: Vector2 = plan.choose(guard, 95.0)
	check(point.is_finite() and is_equal_approx(point.distance_to(ally.position), guard.rendezvous_radius),
		"Стражник отходит к видимому товарищу, оставляя место для его тела")
	guard.assessment.evaluate(actor, guard.visible_enemies, guard.local_allies)
	ally.current_health = enemy.attack_damage
	check(plan.choose(guard, 95.0) != point, "Товарищ под угрозой добивания не считается прикрытием")
	ally.current_health = ally.max_health
	check(plan.allows_bell(actor, ARENA - Vector2(80, 0)), "Свободный путь к колоколу доступен")
	check(not plan.allows_bell(actor, ARENA + Vector2(120, 0)),
		"Доступная конечная точка за монстром не делает маршрут безопасным")
	var detour := PackedVector2Array([ARENA + Vector2(30, 2), ARENA + Vector2(0, 85)])
	check(not plan._clear(actor, detour[-1], detour), "Проверяется промежуточный отрезок, а не только цель")
	ally.guard_ai.state = guard.State.RETREAT
	var fallback: Vector2 = plan.choose(guard, 95.0)
	check(fallback.is_finite() and fallback.x < point.x and plan.route_clear(actor, fallback),
		"Отступающий союзник не служит опорой, найден свободный выход")
	var post := Marker2D.new()
	mission.add_child(post)
	actor.guard_patrol.post_center_path = actor.guard_patrol.get_path_to(post)
	post.position = ARENA - Vector2(56, 0)
	check(plan.choose(guard, 95.0) == post.position, "Безопасный пост в пределах манёвра подходит для отхода")
	post.position = ARENA - Vector2(155, 0)
	check(plan.choose(guard, 95.0) == fallback, "Дальний пост не уводит стражника от места боя")
	guard.visible_enemies.clear()
	enemy.position = ARENA - Vector2(45, 0)
	plan.observe(guard)
	check(plan.dangers == [ARENA + Vector2(32, 0)], "После потери видимости координаты угрозы не обновляются")
	guard.visible_enemies.assign([enemy])
	plan.observe(guard)
	check(not plan.route_clear(actor, fallback), "Замеченный на маршруте противник перекрывает отход")
	check(not plan.allows_bell(actor, ARENA - Vector2(80, 0)), "После нового наблюдения проверяется путь к колоколу")
	await _clear_units([actor, ally, enemy, post])


func _redirection() -> void:
	var actor := _defender(&"shield")
	var guard = actor.guard_ai
	var enemy := monster(ARENA + Vector2(55, 0))
	await frames(3)
	guard.confirmed_danger = true
	guard.visible_enemies.assign([enemy])
	guard.set_state(guard.State.RETREAT)
	guard.withdrawal.spent = true
	guard.retreat_until = guard.now() + guard.commitment_seconds
	var deadline: float = guard.retreat_until
	guard.retreat_point = ARENA - Vector2(80, 0)
	guard._check_withdrawal()
	check(guard.retreat_point == ARENA - Vector2(80, 0) and not guard.withdrawal.redirected,
		"Безопасное направление сохраняется")
	enemy.position = ARENA - Vector2(33, 0)
	guard._check_withdrawal()
	check(guard.retreat_point.is_finite() and guard.retreat_point.x > ARENA.x and guard.withdrawal.redirected,
		"При перекрытии маршрута разрешена одна поправка")
	check(guard.retreat_until == deadline, "Смена пути не продлевает манёвр")
	enemy.position = ARENA + Vector2(33, 0)
	guard._check_withdrawal()
	check(not guard.retreat_point.is_finite(), "Второе перекрытие останавливает манёвр без метаний")
	await _clear_units([actor, enemy])


func _trapped() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var enemies: Array[Node2D] = []
	for i in 4:
		var enemy := monster(ARENA + Vector2.from_angle(i * PI / 2.0) * 19.0)
		enemies.append(enemy)
	await frames(3)
	for enemy in enemies:
		enemy.engage_defender(actor)
	guard.confirmed_danger = true
	guard.danger_sample = true
	_start(actor, enemies)
	await frames(4)
	check(guard.state == guard.State.RETREAT and not guard.retreat_point.is_finite()
		and not actor.has_destination, "При окружении стражник не пытается пробежать сквозь монстров")
	await frames(45)
	check(enemies.any(func(enemy): return enemy.current_health < enemy.max_health),
		"Без выхода стражник отбивается на месте")
	check(actor.current_health < actor.max_health, "Отступление не отменяет попадания зомби")
	await _clear_units([actor] + enemies)


func _clear_square(entry: Vector2) -> void:
	for other in mission.villagers:
		if is_instance_valid(other) and other.position.distance_to(entry) < 260.0:
			other.position = ARENA + Vector2(500, 300)


func _blocked_bell() -> void:
	var actor := _defender(&"shield")
	var guard = actor.guard_ai
	var entry: Vector2 = actor.defense.square_bell.navigation_entry()
	_clear_square(entry)
	actor.position = entry + Vector2(0, 105)
	actor.unit_vision.face_for_pose(Vector2.UP)
	var enemies: Array[Node2D] = []
	for x in [-22.0, 0.0, 22.0]:
		enemies.append(monster(actor.position + Vector2(x, -50)))
	await frames(3)
	guard.confirmed_danger = true
	guard.danger_sample = true
	_start(actor, enemies)
	await frames(140)
	check(guard.confirmed_danger and guard.state == guard.State.RETREAT and not actor.has_destination
		and not guard.withdrawal.allows_bell(actor, entry), "После отхода стражник не идёт к колоколу сквозь зомби")
	var support := resident("guard", actor.position + Vector2(40, -20))
	await frames(64)
	check(not guard.confirmed_danger and guard.state == guard.State.COMBAT,
		"С приходом помощи защитник возвращается в бой")
	check(not actor.defense.alert.bell_activated, "Заблокированная дорога не поднимает тревогу")
	await _clear_units([actor, support] + enemies)


func _bell_after_retreat() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var defense = actor.defense
	var entry: Vector2 = defense.square_bell.navigation_entry()
	_clear_square(entry)
	actor.position = entry + Vector2(0, 55)
	actor.unit_vision.face_for_pose(Vector2.DOWN)
	var enemies: Array[Node2D] = []
	for x in [-22.0, 0.0, 22.0]:
		enemies.append(monster(actor.position + Vector2(x, 58)))
	await frames(3)
	guard.confirmed_danger = true
	guard.danger_sample = true
	_start(actor, enemies)
	await frames(3)
	check(guard.state == guard.State.RETREAT and guard.retreat_point.is_equal_approx(entry),
		"При безопасном коротком пути стражник отходит к площадному колоколу")
	check(not defense.alert.bell_activated, "Начало отхода не поднимает тревогу дистанционно")
	var turned := false
	for i in 300:
		if defense.alert.bell_activated: break
		if not turned and guard.bell_elapsed > 0.0:
			guard.next_decision = guard.now() + 0.30
			guard.visible_enemies.clear()
			await frames(12)
			check(guard.bell_elapsed > 0.15 and defense.at_bell(actor) and not defense.alert.bell_activated,
				"Поворот к верёвке не обрывает взаимодействие и не сокращает его")
			turned = true
		await frames(1)
	check(defense.alert.bell_activated and defense.at_bell(actor),
		"После манёвра стражник подходит к верёвке и физически звонит")
	if defense.alert.bell_audio != null:
		defense.alert.bell_audio.stop()
	await _clear_units([actor] + enemies)


func _limited_retreat() -> void:
	var actor := _defender(&"sword")
	var guard = actor.guard_ai
	var alert = actor.defense.alert
	alert.set_debug_level(alert.Level.ALARM)
	var enemies: Array[Node2D] = []
	for offset in [-24.0, 0.0, 24.0]:
		enemies.append(monster(ARENA + Vector2(55, offset)))
	await frames(3)
	_start(actor, enemies)
	await frames(6)
	check(not guard.withdrawal.spent, "Первое наблюдение не вызывает бегства")
	for i in 55:
		if guard.withdrawal.spent: break
		await frames(1)
	var deadline: float = guard.retreat_until
	var origin := actor.position
	check(guard.state == guard.State.RETREAT and guard.retreat_point.is_finite(),
		"Подтверждённое превосходство вызывает местный отход")
	var budget: float = guard.movement_speed() * guard.commitment_seconds
	paused = true
	await frames(12)
	paused = false
	check(actor.position == origin and guard.retreat_until == deadline, "Пауза сохраняет окно отхода")
	await frames(135)
	check(actor.position.x < origin.x - 20.0 and actor.position.distance_to(origin) <= budget + 2.0,
		"Стражник отошёл в пределах двух секунд бега")
	var stopped := actor.position
	await frames(50)
	check(guard.confirmed_danger and guard.retreat_until == deadline and actor.position.distance_to(stopped) < 1.0,
		"Сохраняющийся перевес не вызывает цепочку отступлений")
	var caught: Node2D = enemies[0]
	caught.position = actor.position + Vector2(18, 0)
	_attack(caught, [actor])
	await frames(60)
	check(actor.current_health < actor.max_health and caught.current_health < caught.max_health,
		"Догнавший зомби и стражник обмениваются ударами")
	for enemy in enemies:
		enemy.position = ARENA + Vector2(500, 0)
	await frames(185)
	check(not guard.withdrawal.spent, "После устойчивого снижения опасности снова доступен отход")
	await _clear_units([actor] + enemies)
