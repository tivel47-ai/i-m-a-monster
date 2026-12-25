# Godot --headless --path . --fixed-fps 60 --script tests/civilian_escape_validation.gd
extends "res://tests/surprise_attack_validation.gd"

const ROUTE = preload("res://scripts/civilian_escape_route.gd")
const OPEN := Vector2(350, 880)


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if (NavigationServer2D.map_get_iteration_id(nav) > 0
				and not NavigationServer2D.map_get_path(nav, OPEN, OPEN + Vector2(180, 0), true).is_empty()):
			break
		await frames(1)
	_path_geometry()
	await _directions()
	await _escape_near_obstacle()
	await _cut_off()
	await _stable_route()
	await _blind_corner()
	await _trapped()
	await _next_leg()
	mission.queue_free()
	await frames(3)
	print("Civilian escape: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _path_geometry() -> void:
	var path := PackedVector2Array([Vector2.ZERO, Vector2(100, 0), Vector2(100, 110)])
	var around_corner: Array[Vector2] = [Vector2(100, 75)]
	check(ROUTE.clear_path(Vector2.ZERO, path, 0, around_corner, 40, 50),
			"Быстрая проверка ограничена ближайшим участком")
	check(not ROUTE.clear_path(Vector2.ZERO, path, 0, around_corner, 40),
			"Полная проверка замечает опасность на втором отрезке")
	check(ROUTE.clear_path(Vector2(100, 25), path, 2, [Vector2(35, 0)], 40),
			"Пройденная часть пути не мешает уходу")
	check(not ROUTE.clear_path(Vector2.ZERO, path, 1, [Vector2(60, 0)], 40),
			"Учитывается отрезок от текущей позиции до первой точки")
	check(ROUTE.clear_path(Vector2.ZERO, path, 1, [Vector2(-16, 0)], 40),
			"Можно уходить из ближнего контакта")
	check(not ROUTE.clear_path(Vector2.ZERO, path, 1, [Vector2(16, 0)], 40),
			"Нельзя бежать через нападающего")


func _directions() -> void:
	var person := _free_resident("artisan", OPEN)
	var primary := monster(OPEN - Vector2(36, 0))
	var other := monster(OPEN + Vector2(60, -55))
	var response = person.threat_reaction
	person.unit_vision.face_for_pose(Vector2.UP)
	await frames(2)
	check(person.threat_detection.can_see(primary) and person.threat_detection.can_see(other),
			"Ремесленник видит обе угрозы")
	response.hesitation_probability = 0.0
	response.recognize_threat(primary)
	var goal: Vector2 = response.route_destination
	var straight: Vector2 = OPEN + Vector2.RIGHT * response.escape_distance
	check(response.has_route and goal.y > OPEN.y + 35.0
			and goal.distance_to(other.position) > straight.distance_to(other.position) + 25.0,
			"Из двух проходимых путей выбран выход с большим запасом до второго монстра")
	check(goal.distance_to(primary.position) > OPEN.distance_to(primary.position),
			"Выход удаляет и от первой угрозы")
	var min_gap := OPEN.distance_to(other.position)
	for tick in 24:
		await frames(1)
		min_gap = minf(min_gap, person.position.distance_to(other.position))
	check(person.position.y > OPEN.y + 6.0 and person.position.distance_to(other.position) > OPEN.distance_to(other.position)
			and min_gap > 80.0,
			"Фактическое движение сразу увеличивает дистанцию")
	person.position = OPEN
	var dangers: Array[Vector2] = [primary.position]
	for angle in ROUTE.ANGLES:
		dangers.append(OPEN + Vector2.RIGHT.rotated(angle) * 170)
	var short_goal := ROUTE.choose(person, dangers, 180.0, 40.0)
	check(short_goal.is_finite() and is_equal_approx(OPEN.distance_to(short_goal), 90.0),
			"Когда все дальние выходы перекрыты, остаётся короткий участок")
	other.queue_free()
	await _clear_pair(person, primary)


func _escape_near_obstacle() -> void:
	# This part of the village has a building between the actor and the far waypoint.
	var start := Vector2(1450, 960)
	var person := _free_resident("artisan", start)
	var away := Vector2.RIGHT.rotated(PI * 4.0 / 3.0)
	var enemy := monster(start - away * 55.0)
	var nav: RID = person.navigation_agent.get_navigation_map()
	var direct: PackedVector2Array = person._validated_path_to(start + away * 180.0, nav)
	check(direct.size() > 2, "Прямой выход на карте требует обхода препятствия")
	_flee(person, enemy)
	var goal: Vector2 = person.threat_reaction.route_destination
	var selected: PackedVector2Array = person._validated_path_to(goal, nav)
	check(not selected.is_empty() and ROUTE.clear_path(start, selected, 0, [enemy.position], 40.0),
			"У препятствия выбран проходимый маршрут с безопасными отрезками")
	await frames(45)
	check(person.position.distance_to(enemy.position) > 75.0 and person.position.distance_to(start) > 25.0,
			"Житель физически удаляется от монстра рядом с препятствием")
	await _clear_pair(person, enemy)


func _cut_off() -> void:
	var person := _free_resident("peasant", OPEN)
	var first := monster(OPEN - Vector2(35, 0))
	var response = person.threat_reaction
	person.threat_detection.detection_enabled = true
	person.threat_detection.recognition_random.seed = 13
	_flee(person, first)
	var old_goal: Vector2 = response.route_destination
	check(old_goal.is_equal_approx(OPEN + Vector2(180, 0)), "Одна угроза на открытом месте даёт прямой путь")
	await frames(6)
	var front := monster(person.position + Vector2(65, 0))
	var at_risk: Vector2 = person.position
	var elapsed: float = response.episode_elapsed
	paused = true
	await frames(18)
	paused = false
	check(person.position == at_risk and response.route_destination == old_goal
			and response.episode_elapsed == elapsed, "На паузе направление не меняется")
	var ticks := 0
	while response.route_destination == old_goal and ticks < 20:
		await frames(1)
		ticks += 1
	print("Перехват, тиков до коррекции ", ticks, ", цель ", response.route_destination)
	check(ticks <= 14 and response.has_route and response.route_destination != old_goal,
			"Перехват впереди замечен раньше очередной полной проверки")
	var new_goal: Vector2 = response.route_destination
	check(absf(new_goal.y - OPEN.y) > 80 and new_goal.distance_to(first.position) > 80,
			"Житель уходит вбок, не разворачиваясь к преследователю")
	check(response.episode_elapsed > elapsed and not response.freeze_used and response.is_escaping(),
			"Коррекция не перезапускает испуг")
	person.unit_vision.face_for_pose(Vector2.ZERO)
	var min_distance: float = person.position.distance_to(front.position)
	for tick in 55:
		await frames(1)
		min_distance = minf(min_distance, person.position.distance_to(front.position))
	check(min_distance >= 39.0 and absf(person.position.y - OPEN.y) > 36.0,
			"Беглец физически обходит перехватчика")
	check(response.route_destination == new_goal and response.route_attempts == 2,
			"После коррекции путь сохраняется")
	front.queue_free()
	await _clear_pair(person, first)


func _stable_route() -> void:
	var person := _free_resident("peasant", OPEN)
	var first := monster(OPEN - Vector2(45, 0))
	var side := monster(OPEN + Vector2(75, 70))
	var response = person.threat_reaction
	person.unit_vision.face_for_pose(Vector2.LEFT)
	_flee(person, first)
	var goal: Vector2 = response.route_destination
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	var steady := true
	for tick in 96:
		if tick % 8 == 0:
			side.position = person.position + Vector2(48, 65 if tick % 16 else -65)
		await frames(1)
		steady = steady and response.has_route and response.route_destination == goal
	check(steady and response.route_attempts == 1, "Угрозы по бокам не дёргают безопасный маршрут")
	check(person.position.x > OPEN.x + 82, "Проверки не останавливают беглеца")
	side.queue_free()
	await _clear_pair(person, first)


func _blind_corner() -> void:
	var person := _free_resident("artisan", OPEN)
	var first := monster(OPEN - Vector2(28, 0))
	var hidden := monster(OPEN + Vector2(85, 0))
	var response = person.threat_reaction
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(4, 80)
	wall.add_child(shape)
	wall.position = OPEN + Vector2(60, 0)
	mission.add_child(wall)
	await frames(2)
	_flee(person, first)
	var goal: Vector2 = response.route_destination
	var snapshot: Vector2 = response.threat_position
	first.position = OPEN - Vector2(48, 70)
	await frames(17)
	check(not person.threat_detection.can_see(hidden) and response.route_destination == goal
			and goal.is_equal_approx(OPEN + Vector2(180, 0)), "Враг за стеной не меняет путь")
	check(response.threat_position == snapshot, "Беглец не отслеживает движение за спиной")
	wall.queue_free()
	await frames(15)
	check(response.has_route and response.route_destination != goal, "После открытия обзора беглец замечает перехват")
	hidden.queue_free()
	await _clear_pair(person, first)


func _trapped() -> void:
	var person := _free_resident("priest", OPEN)
	var first := monster(OPEN - Vector2(35, 0))
	var around := [monster(OPEN + Vector2(35, 0)), monster(OPEN + Vector2(0, 35)), monster(OPEN - Vector2(0, 35))]
	await frames(2)
	var response = person.threat_reaction
	response._begin_threat_episode(first)
	response._enter_reaction(response.Reaction.FLEEING)
	check(response.is_escaping() and not response.has_route, "В окружении нет пути через монстров")
	await frames(29)
	check(response.route_attempts == 1 and person.position.distance_to(OPEN) < 1.0,
			"Без выхода нет пересчёта каждый кадр")
	for unit in around:
		unit.queue_free()
	await frames(40)
	check(response.has_route and response.route_attempts == 2 and person.position.x > OPEN.x + 8,
			"После освобождения пути священник продолжает бегство")
	await _clear_pair(person, first)


func _next_leg() -> void:
	var person := _free_resident("peasant", OPEN)
	var first := monster(OPEN - Vector2(50, 0))
	person.unit_vision.face_for_pose(Vector2.LEFT)
	var response = person.threat_reaction
	response.escape_distance = 60.0
	_flee(person, first)
	var goal: Vector2 = response.route_destination
	await frames(73)
	check(response.route_destination != goal and response.has_route and person.position.x > goal.x + 8,
			"При видимой угрозе бег продолжается за первой точкой")
	first.queue_free()
	await frames(3)
	check(response.episode_active and not is_instance_valid(response.threat_target),
			"Исчезновение противника не сбрасывает текущий эпизод")
	person.queue_free()
	await frames(3)
