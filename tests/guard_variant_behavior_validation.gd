# Godot --headless --path . --fixed-fps 60 --script tests/guard_variant_behavior_validation.gd
extends "res://tests/local_combat_target_validation.gd"


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if NavigationServer2D.map_get_iteration_id(nav) > 0:
			break
		await frames(1)
	for variant in [&"sword", &"shield", &"spear"]:
		await _two_enemies(variant)
	await _shield_interception()
	await _spear_support()
	await _keep_firing()
	mission.queue_free()
	await frames(3)
	print("Guard variants: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _pursue(actor: Node2D, current: Node2D, alternative: Node2D) -> void:
	var guard = actor.guard_ai
	guard.visible_enemies.assign([current, alternative])
	guard.pursuit_target = current.get_instance_id()
	guard.pursuit_origin = actor.position
	guard.pursuit_started = guard.now()
	guard.pursuit_started_outside_territory = true
	for enemy in guard.visible_enemies:
		guard.seen_since[enemy.get_instance_id()] = guard.now()


func _resume(actor: Node2D) -> void:
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true
	actor.guard_ai.next_decision = actor.guard_ai.now()


func _two_enemies(variant: StringName) -> void:
	var actor := _defender(variant)
	var ally := resident("guard", ARENA + Vector2(60, -18))
	var first := monster(ARENA + Vector2(60, 0))
	var free := monster(ARENA + Vector2(72, 54))
	first.issue_player_move_order(ARENA + Vector2(150, 0))
	await frames(2)
	check(ally.try_melee_contact(first) and TARGET.priority(actor, first) == TARGET.Priority.ORDINARY,
		"%s — союзник уже бьёт первого зомби, срочной угрозы нет" % variant)
	_pursue(actor, first, free)
	var guard = actor.guard_ai
	guard.local_allies.assign([ally])
	free.position = ARENA + Vector2(56, 42)
	check((TARGET.free_opponent(actor, first, guard.visible_enemies, guard.local_allies) == free) == (variant == &"sword"),
		"%s — выбор свободного зомби в десяти единицах за дистанцией до занятой цели" % variant)
	free.position = ARENA + Vector2(72, 54)
	var started: float = guard.pursuit_started
	_resume(actor)
	await frames(3)
	var expected := free if variant == &"sword" else first
	check(actor.melee_route.target == expected, "%s — выбор цели при разнице расстояний в 30 единиц" % variant)
	check(guard.pursuit_started == started and guard.pursuit_origin == ARENA, "%s — пределы погони сохранены" % variant)
	await frames(100)
	check(actor.encounter_attack_timer.target == expected and expected.current_health < expected.max_health,
		"%s — стражник дошёл до выбранного противника и вступил в бой" % variant)
	check(first.has_player_order, "%s — приказ игрока сохранился" % variant)
	await _clear_units([actor, ally, first, free])


func _shield_interception() -> void:
	var actor := _defender(&"shield")
	var guard = actor.guard_ai
	var far := monster(ARENA + Vector2(135, 0))
	var near := monster(ARENA + Vector2(48, 36))
	await frames(2)
	_pursue(actor, far, near)
	actor.defense.local_combat_assessment = false
	check(guard._distribute_melee_target(far) == far, "Без местной оценки выбор не меняется")
	actor.defense.local_combat_assessment = true
	guard.pursuit_distance = 70.0
	check(guard._distribute_melee_target(far) == far, "Учитывается сокращённый радиус погони со щитом")
	guard.pursuit_distance = 260.0
	far.position = ARENA + Vector2(70, 0)
	check(guard._distribute_melee_target(far) == far, "Разница в десять единиц не сбивает погоню")
	far.position = ARENA + Vector2(135, 0)
	near.position = ARENA + Vector2(72, 54)
	check(guard._distribute_melee_target(far) == far, "Дальний противник не даёт повода для смены цели")
	near.position = ARENA + Vector2(48, 36)
	guard.next_help_switch = guard.now() + 1.0
	check(guard._distribute_melee_target(far) == far, "Смена обычной цели учитывает общую паузу")
	guard.next_help_switch = 0.0
	_resume(actor)
	await frames(3)
	check(guard.pursuit_target == near.get_instance_id() and actor.melee_route.target == near,
		"Одинокий мечник со щитом встречает ближайшего зомби вместо продолжения дальней погони")
	await frames(65)
	check(actor.encounter_attack_timer.target == near and near.current_health < near.max_health,
		"Мечник со щитом наносит удар по перехваченному противнику")
	await _clear_units([actor, far, near])


func _spear_support() -> void:
	var actor := _defender(&"spear")
	var guard = actor.guard_ai
	var ally := resident("guard", ARENA + Vector2(60, -18))
	var first := monster(ARENA + Vector2(60, 0))
	var free := monster(ARENA + Vector2(40, 30))
	first.issue_player_move_order(ARENA + Vector2(150, 0))
	await frames(2)
	ally.try_melee_contact(first)
	guard.visible_enemies.assign([free, first])
	guard.local_allies.assign([ally])
	check(guard._select_combat_target() == first, "Копейщик поддерживает союзника при разнице в десять единиц")
	_pursue(actor, first, free)
	check(guard._distribute_melee_target(first) == first, "Распределение сохраняет выбранную поддержку")
	free.position = ARENA + Vector2(24, 18)
	check(TARGET.free_opponent(actor, first, guard.visible_enemies, guard.local_allies) == free,
		"Явно более близкая свободная цель остаётся доступной")
	free.position = ARENA + Vector2(40, 30)
	_attack(free, [actor])
	free.velocity = Vector2.LEFT * 40
	check(guard._select_combat_target() == free, "Угроза самому копейщику важнее поддержки")
	await _clear_units([actor, ally, first, free])


func _keep_firing() -> void:
	var actor := _defender(&"crossbow")
	var guard = actor.guard_ai
	var first := monster(ARENA + Vector2(180, 0))
	var second := monster(ARENA + Vector2(112, 84))
	await frames(2)
	_pursue(actor, first, second)
	check(guard._select_combat_target() == first and guard.hold_for_bolt(first),
		"Арбалетчик сохраняет цель в дальности выстрела")
	var ready: float = actor.ranged_ready_at
	var started: float = guard.pursuit_started
	first.position = ARENA + Vector2(220, 0)
	second.position = ARENA + Vector2(192, 84)
	check(guard._select_combat_target() == first, "Вне дальности обеих целей сохраняется прежняя погоня")
	second.position = ARENA + Vector2(112, 84)
	check(guard._select_combat_target(false) == first, "Смена происходит на тактическом обновлении")
	_resume(actor)
	guard.next_decision = guard.now() + 0.2
	await frames(10)
	check(actor.position == ARENA and not actor.has_destination and guard.pursuit_target == first.get_instance_id(),
		"Между решениями стрелок не делает лишнего шага за вышедшей из дальности целью")
	await frames(6)
	check(guard.pursuit_target == second.get_instance_id() and guard.pursuit_started == started,
		"Арбалетчик переводит прицел на доступную цель без продления погони")
	check(actor.ranged_ready_at == ready and not actor.has_destination and actor.position == ARENA,
		"Позиция и срок перезарядки сохраняются")
	await frames(260)
	check(second.current_health == second.max_health - actor.defense_ranged_damage and actor.position == ARENA,
		"Арбалетчик попадает по второй цели с исходного места")
	second.position = ARENA + Vector2(192, 84)
	guard.next_decision = guard.now()
	await frames(8)
	check(actor.has_destination and actor.position.distance_to(ARENA) > 1.0,
		"Без доступной цели для стрельбы арбалетчик продолжает сближение")
	await _clear_units([actor, first, second])
