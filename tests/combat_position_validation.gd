# Godot --headless --path . --fixed-fps 60 --script tests/combat_position_validation.gd
extends "res://tests/civilian_group_combat_validation.gd"


func run() -> void:
	await start_mission()
	for tick in 120:
		if NavigationServer2D.map_get_iteration_id(mission.get_world_2d().navigation_map) > 0:
			break
		await frames(1)
	await _slot(false)
	await _slot(true)
	await _contact_step()
	await _range_edge()
	await _shooting_station(&"sling")
	await _shooting_station(&"hunting_bow")
	await _blocked_shot()
	mission.queue_free()
	await frames(3)
	print("Combat position: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _guard(variant: StringName) -> Node2D:
	mission._guard_variants.assign([variant])
	var actor := resident("guard")
	actor.unit_vision.face_for_pose(Vector2.RIGHT)
	return actor


func _fight(actor: Node2D, enemy: Node2D) -> void:
	var guard = actor.guard_ai
	guard.visible_enemies.assign([enemy])
	guard.seen_since[enemy.get_instance_id()] = guard.now()
	guard.pursuit_target = enemy.get_instance_id()
	guard.pursuit_origin = actor.position
	guard.pursuit_started = guard.now()
	guard.pursuit_started_outside_territory = true
	guard.next_decision = guard.now() + 0.25
	actor.threat_detection.detection_enabled = true
	actor.autonomous_movement_enabled = true


func _slot(civilian: bool) -> void:
	var actor := _armed(&"hammer") if civilian else _guard(&"sword")
	var enemy := monster(ARENA + Vector2(62, 0))
	var ally := resident("guard", ARENA + Vector2(22, -32))
	await frames(3)
	var route = actor.melee_route
	check(actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 75.0) and route.path.size() == 1,
		"Есть свободная позиция рядом с союзником")
	if not route.path.is_empty():
		var slot: Vector2 = route.path[-1]
		enemy.position.y += 2.0
		enemy.velocity = Vector2(0, 20)
		actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 75.0)
		check(route.path.size() == 1 and route.path[0] == slot, "Небольшой шаг цели не сбрасывает подход")
		enemy.position.x += 8.0
		enemy.velocity = Vector2(35, 0)
		actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 75.0)
		check(not route.path.is_empty() and route.path[-1] != slot
			and route.path[-1].distance_to(enemy.position) <= actor.melee_reach(),
			"При потере досягаемости боец сразу продолжает сближение")
		actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 15.0)
		check(route.path.is_empty(), "Сужение зоны задачи отменяет недопустимый подход")
		actor.defense.local_combat_assessment = false
		route.cancel()
		enemy.velocity = Vector2.ZERO
		actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 75.0)
		var before: PackedVector2Array = route.path
		enemy.position.y += 1.0
		enemy.velocity = Vector2(0, 20)
		actor._advance_melee_route(enemy, 40.0, STEP, ARENA, 75.0)
		check(not before.is_empty() and not route.path.is_empty() and route.path != before,
			"Без местной оценки сохраняется прежнее слежение за движением")
		actor.defense.local_combat_assessment = true
	await _clear_units([actor, ally, enemy])


func _contact_step() -> void:
	var actor := _guard(&"sword")
	var enemy := monster(ARENA + Vector2(19, 0))
	await frames(3)
	_fight(actor, enemy)
	check(actor.try_melee_contact(enemy), "Мечник начал атаку")
	enemy.issue_player_move_order(ARENA + Vector2(19, 80))
	enemy.velocity = Vector2(0, 30)
	enemy.position.y += 0.5
	await frames(2)
	check(actor.position == ARENA and actor.encounter_attack_timer.target == enemy,
		"При поперечном движении в досягаемости мечник сохраняет место и замах")
	enemy.velocity = Vector2(30, 0)
	enemy.position.x += 0.5
	var origin := actor.position
	await frames(2)
	check(actor.position.x > origin.x and actor.encounter_attack_timer.target == enemy,
		"За уходящим противником можно шагнуть во время замаха")
	check(enemy.has_player_order, "Сопровождение замаха сохраняет приказ игрока")
	enemy.velocity = Vector2.ZERO
	await frames(55)
	check(enemy.current_health < enemy.max_health, "Удар завершён с реальной дистанции")
	await _clear_units([actor, enemy])


func _range_edge() -> void:
	var actor := _guard(&"crossbow")
	var enemy := monster(ARENA + Vector2(198, 0))
	await frames(3)
	_fight(actor, enemy)
	await frames(2)
	var ready: float = actor.ranged_ready_at
	check(ready > actor.defense.elapsed, "Арбалетчик открыл огонь")
	enemy.position.x = ARENA.x + actor.defense_weapon_range + 2.0
	check(not actor.try_fire_defense_bolt(enemy), "Допуска для дальности попадания нет")
	await frames(5)
	check(actor.position == ARENA and not actor.has_destination, "Короткий выход за границу не вызывает погони")
	enemy.position.x = ARENA.x + actor.defense_weapon_range - 1.0
	await frames(3)
	check(actor.position == ARENA and actor.ranged_ready_at == ready, "Возврат цели сохраняет позицию и перезарядку")
	enemy.position.x = ARENA.x + actor.defense_weapon_range + 12.0
	check(not actor.guard_ai._wait_at_firing_position(enemy), "При явном отходе одиночной цели ожидания нет")
	enemy.position.x = ARENA.x + actor.defense_weapon_range + 2.0
	await frames(25)
	check(actor.position.x > ARENA.x, "При устойчивом выходе цели арбалетчик сближается")
	await _clear_units([actor, enemy])


func _shooting_station(weapon: StringName) -> void:
	var actor := _armed(weapon)
	var guard := resident("guard", ARENA + Vector2(52, -10))
	_follow(actor, guard)
	var enemy := monster(ARENA + Vector2(110, 0))
	guard.guard_ai.state = guard.guard_ai.State.COMBAT
	await frames(3)
	actor.threat_detection.detection_enabled = true
	actor.threat_detection.awareness = actor.threat_detection.Awareness.AWARE
	actor.threat_detection.recognized_target = enemy
	actor.autonomous_movement_enabled = true
	await frames(2)
	var ready: float = actor.ranged_ready_at
	check(ready > actor.defense.elapsed, "Первый выстрел с места")
	enemy.position = ARENA + Vector2(72, 0)
	guard.position += Vector2(-6, -6)
	await frames(55)
	check(actor.position == ARENA and not actor.escort._ranged_goal.is_finite()
		and actor.ranged_ready_at == ready, "При смещении прикрытия стрелок сохраняет огневую позицию")
	await frames(ceili((ready - actor.defense.elapsed) / STEP) + 4)
	check(actor.ranged_ready_at > ready and actor.position == ARENA, "Следующий выстрел с той же позиции")
	enemy.position = ARENA + Vector2(32, 0)
	await frames(2)
	check(actor.escort.has_ranged_retreat(), "Близкая угроза важнее удержания места")
	await _clear_units([actor, guard, enemy])


func _blocked_shot() -> void:
	var actor := _armed(&"sling")
	var ally := resident("guard", ARENA + Vector2(25, -18))
	var enemy := monster(ARENA + Vector2(70, 0))
	await frames(3)
	var stay := func(point: Vector2): return point.distance_to(ARENA) < 1.0
	check(actor.escort.support_ranged(enemy, STEP, stay) and actor.ranged_ready_at > actor.defense.elapsed,
		"С открытой линии огня выпущен камень")
	var wall := StaticBody2D.new()
	wall.collision_layer = 32
	wall.position = ARENA + Vector2(42, 0)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(6, 32)
	collision.shape = shape
	wall.add_child(collision)
	mission.add_child(wall)
	await frames(2)
	actor.ranged_ready_at = 0.0
	check(actor.threat_detection._is_visible_target(enemy) and not actor.escort.support_ranged(enemy, STEP, stay)
		and actor.ranged_ready_at == 0.0, "После перекрытия линии огня готовый стрелок не стреляет через преграду")
	await _clear_units([actor, ally, enemy, wall])
