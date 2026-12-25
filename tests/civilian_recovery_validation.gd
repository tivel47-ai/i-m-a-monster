# Godot --headless --path . --fixed-fps 60 --script tests/civilian_recovery_validation.gd
extends "res://tests/civilian_shelter_validation.gd"

const START := Vector2(350, 1000)
const SOURCE := START - Vector2(48, 0)


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if NavigationServer2D.map_get_iteration_id(nav) > 0 and _house("Home2").shelter_approach().is_finite():
			break
		await frames(1)
	check(mission.get_node("VillageDefense").stable_civilian_flight, "В миссии включена стабилизация бегства")
	await _lost()
	await _turn()
	await _wall()
	await _short_legs()
	await _freeze()
	await _reappear(false)
	await _reappear(true)
	await _new_monster()
	await _late_return()
	await _interrupt()
	await _report()
	await _all_clear()
	mission.queue_free()
	await frames(3)
	print("Civilian recovery: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _runner(enemy: Node2D, role := "peasant", freeze := false) -> Node2D:
	var person := _person("Home2", START, role)
	person.escort.report_to_guard_enabled = false
	person.local_warning.escape_warning_interval = 0.0
	person.unit_vision.face_for_pose(Vector2.LEFT)
	var reaction = person.threat_reaction
	reaction.hesitation_probability = 1.0 if freeze else 0.0
	reaction.frozen_duration = Vector2(2.5, 2.5)
	reaction.recognize_threat(enemy)
	person.escort.cancel_rare_bell()
	person.unit_vision.face_for_pose(Vector2.ZERO)
	return person


func _lost() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	var goal: Vector2 = r.route_destination
	person.unit_vision.face_for_pose(Vector2.LEFT)
	enemy.position = SOURCE + Vector2(5, 18)
	await frames(5)
	var last: Vector2 = enemy.position
	var deadline: float = r._shelter.danger_until
	enemy.position = FAR
	person.unit_vision.face_for_pose(Vector2.ZERO)
	await frames(70)
	check(r.is_escaping() and r.has_route and r.route_destination == goal and person.position.x > START.x + 55,
			"Потеря видимости не останавливает шаг и не меняет цель")
	check(r._shelter.last_danger == last and r._shelter.danger_until == deadline,
			"Позиция запомнена между проверками пути и не обновляется за пределами обзора")
	for tick in 110:
		if not r.look_back_direction.is_zero_approx(): break
		await frames(1)
	check(r.look_back_direction.dot(person.position.direction_to(last)) > 0.99 and not r.has_route
			and person.position.distance_to(goal) <= person.arrival_tolerance, "Житель оглядывается у достигнутой точки")
	var quiet: float = r.safe_elapsed
	paused = true
	await frames(12)
	paused = false
	check(r.safe_elapsed == quiet and not r.look_back_direction.is_zero_approx(), "Пауза сохраняет осмотр")
	var turned := false
	for tick in 50:
		if not r.episode_active: break
		turned = turned or person.unit_vision.contains(last)
		await frames(1)
	check(turned, "Вместе с поворотом меняется фактическое поле зрения")
	check(r.reaction_state == r.Reaction.SEEKING_SHELTER and r.has_route and r.look_back_direction.is_zero_approx()
			and r.safe_elapsed >= 3.0 and r.safe_elapsed < 3.05, "Осмотр укладывается в обычные три секунды")
	check(_target(person) == _house("Home2") and r._shelter.last_danger == last
			and r._shelter.danger_until == deadline, "Переход к укрытию сохраняет исходный срок сведений")
	check(person.local_warning.firsthand_report.is_empty(), "Поворот не создаёт рассказа очевидца")
	await _clear_pair(person, enemy)


func _turn() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy, "artisan")
	var r = person.threat_reaction
	var goal: Vector2 = r.route_destination
	r.hesitation_probability = 1.0
	for tick in 190:
		if not r.look_back_direction.is_zero_approx(): break
		await frames(1)
	check(not r.look_back_direction.is_zero_approx(), "Ремесленник проверяет направление за спиной")
	enemy.position = person.position - Vector2(110, 0)
	for tick in 30:
		if r.has_route: break
		await frames(1)
	check(r.is_escaping() and r.has_route and r.route_destination != goal and r.safe_elapsed < 0.05,
			"Замеченный при повороте преследователь немедленно продлевает бегство")
	check(not r.freeze_used and r.look_back_direction.is_zero_approx() and r._shelter.last_danger == enemy.position,
			"Нет второго броска на страх, актуальная угроза запомнена")
	enemy.position = FAR
	var looked_twice := false
	for tick in 190:
		await frames(1)
		looked_twice = looked_twice or not r.look_back_direction.is_zero_approx()
	check(not looked_twice and r.reaction_state == r.Reaction.SEEKING_SHELTER, "В одном бегстве только один осмотр")
	await _clear_pair(person, enemy)


func _wall() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	enemy.position = FAR
	await frames(120)
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(6, 90)
	wall.add_child(shape)
	wall.position = START + Vector2(90, 0)
	mission.add_child(wall)
	enemy.position = START + Vector2(55, 0)
	var checked_wall := false
	for tick in 68:
		await frames(1)
		if not r.look_back_direction.is_zero_approx() and person.unit_vision.contains(enemy.position):
			checked_wall = not person.threat_detection.can_see(enemy)
	check(checked_wall and r.reaction_state == r.Reaction.SEEKING_SHELTER,
			"При осмотре стена скрывает монстра и бегство заканчивается")
	check(r._shelter.last_danger == SOURCE, "Скрытый противник не меняет запомненную точку")
	wall.queue_free()
	await _clear_pair(person, enemy)


func _short_legs() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	r.escape_distance = 60.0
	r._enter_reaction(r.Reaction.FLEEING)
	var goal: Vector2 = r.route_destination
	enemy.position = FAR
	await frames(56)
	check(r.has_route and r.route_destination != goal and person.position.x > goal.x,
			"На коротком участке нет остановки до следующего планового пересчёта")
	person.unit_vision.face_for_pose(Vector2.LEFT)
	enemy.position = person.position - Vector2(90, 0)
	await frames(3)
	check(r.safe_elapsed == 0.0 and r.has_route, "Повторная видимость сбрасывает только срок тишины")
	enemy.position = FAR
	await frames(130)
	check(r.is_escaping() and not r.report_based, "Без трёх непрерывных секунд перехода к укрытию нет")
	await _clear_pair(person, enemy)


func _freeze() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy, "peasant", true)
	var r = person.threat_reaction
	enemy.position = FAR
	await frames(140)
	check(r.reaction_state == r.Reaction.FROZEN and r.safe_elapsed == 0, "Оцепенение не засчитывается в отрыв")
	await frames(63)
	check(r.is_escaping() and r.safe_elapsed < 1 and person.position.x > START.x + 40,
			"После долгого оцепенения остаётся время отбежать")
	await frames(136)
	check(r.reaction_state == r.Reaction.SEEKING_SHELTER and r._shelter.danger_until - person.defense.elapsed < 4.5,
			"Страх не продлевает память о месте исчезновения")
	await _clear_pair(person, enemy)


func _reappear(close: bool) -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	enemy.position = FAR
	await frames(185)
	var site := _target(person)
	var point: Vector2 = r.home_destination
	check(site != null and _reserved(person), "До повторного контакта есть выбранное укрытие")
	r.hesitation_probability = 1.0
	enemy.position = person.position + Vector2.DOWN * (32.0 if close else 110.0)
	person.unit_vision.face_for_pose(Vector2.DOWN)
	r.recognize_threat(enemy)
	check(not r.freeze_used and not person.escort.rare_bell_pending, "Тот же преследователь не вызывает нового оцепенения")
	if close:
		check(r.is_escaping() and not _reserved(person) and r.after_flight == r.Reaction.SEEKING_SHELTER,
				"Близкий противник заставляет отбежать и освобождает подход")
	else:
		check(_target(person) == site and r.home_destination == point and r.calm_home,
				"Преследователь в стороне не отменяет безопасный маршрут")
	enemy.position = FAR
	await frames(186)
	check(r.reaction_state == r.Reaction.SEEKING_SHELTER and not r.episode_active and r.has_route,
			"После повторной потери сохраняется решение укрыться")
	if not close:
		check(r.home_destination == point and _target(person) == site, "Не было нового выбора здания")
	await _clear_pair(person, enemy)


func _new_monster() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	enemy.position = FAR
	await frames(185)
	var r = person.threat_reaction
	r.hesitation_probability = 1.0
	var stranger := monster(person.position + Vector2(60, 0))
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	r.recognize_threat(stranger)
	check(r.reaction_state == r.Reaction.FROZEN and r.threat_target == stranger and not _reserved(person),
			"Новый монстр вызывает самостоятельную реакцию даже сразу после отрыва")
	enemy.queue_free()
	await _clear_pair(person, stranger)


func _late_return() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	enemy.position = FAR
	await frames(432)
	check(r.cooldown_remaining == 0 and r.has_route and r._shelter.danger_until > person.defense.elapsed,
			"Стабилизация заканчивается отдельно от срока памяти")
	r.hesitation_probability = 1.0
	enemy.position = person.position + Vector2(0, 60)
	person.unit_vision.face_for_pose(Vector2.DOWN)
	r.recognize_threat(enemy)
	check(r.reaction_state == r.Reaction.FROZEN, "Поздняя встреча с тем же монстром начинает новый эпизод")
	await _clear_pair(person, enemy)


func _interrupt() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	enemy.position = FAR
	for tick in 180:
		if not r.look_back_direction.is_zero_approx(): break
		await frames(1)
	enemy.position = person.position - Vector2(25, 0)
	person.take_damage(1.0, enemy)
	await frames(2)
	check(r.look_back_direction.is_zero_approx() and r.has_route and r.safe_elapsed < 0.05,
			"Попадание прерывает осмотр без второго ожидания реакции")
	person.take_damage(9999.0)
	check(not r.episode_active and r._shelter == null and not r.seeking_home, "Гибель очищает память и план")
	enemy.queue_free()
	await frames(3)


func _report() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	person.escort.report_to_guard_enabled = true
	person.unit_vision.face_for_pose(Vector2.LEFT)
	person.local_warning._remember_observation(enemy)
	person.unit_vision.face_for_pose(Vector2.ZERO)
	r.after_flight = r.Reaction.REPORTING
	enemy.position = FAR
	for tick in 190:
		await frames(1)
		if r.reaction_state == r.Reaction.REPORTING: break
	check(r.reaction_state == r.Reaction.REPORTING and person.escort.reporter.has_live_report(),
			"Отрыв сохраняет возможность личного доклада")
	check(not _reserved(person) and r.look_back_direction.is_zero_approx(), "Путь гонца не занят поиском дома")
	await _clear_pair(person, enemy)


func _all_clear() -> void:
	var enemy := monster(SOURCE)
	var person := _runner(enemy)
	var r = person.threat_reaction
	enemy.position = FAR
	await frames(185)
	var incident := enemy.get_instance_id()
	check(r.seeking_home and not r.episode_active and person.current_activity == person.Activity.NONE,
			"Само исчезновение врага не возобновляет мирное занятие")
	check(r.complete_investigation(incident) and not r.seeking_home and not _reserved(person)
			and r._shelter == null and person.local_warning.cleared_incidents.has(incident),
			"Итог местной проверки снимает план и память о преследовании")
	await _clear_pair(person, enemy)
