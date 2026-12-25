# Godot --headless --path . --fixed-fps 60 --script tests/civilian_shelter_validation.gd
extends "res://tests/surprise_attack_validation.gd"

const STREET := Vector2(640, 950)
const FAR := Vector2(1600, 1700)


func run() -> void:
	await start_mission()
	var nav := mission.get_world_2d().navigation_map
	for tick in 120:
		if NavigationServer2D.map_get_iteration_id(nav) > 0 and _house("Home3").shelter_approach().is_finite():
			break
		await frames(1)
	check(mission.get_node("VillageDefense").local_shelter_choice, "Миссия включает выбор убежища")
	await _home_and_detour()
	await _alternating_reports()
	await _door()
	await _artisan()
	await _no_route()
	await _refusal()
	await _queue_danger()
	await _visible()
	await _from_flight()
	await _broken_door()
	await _neighbors()
	await _group()
	mission.queue_free()
	await frames(3)
	print("Civilian shelter: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _marker(site: String) -> Node2D:
	return mission.get_node("VillagePointsOfInterest/" + site)


func _house(site: String) -> InteractiveBuilding:
	return mission.shelter_buildings[_marker(site)]


func _person(site := "Home3", position := STREET, role := "peasant") -> Node2D:
	var person := _free_resident(role, position)
	person.home_point_path = person.get_path_to(_marker(site))
	return person


func _target(person: Node2D) -> InteractiveBuilding:
	var plan = person.threat_reaction._shelter
	return plan.building if plan != null and person.threat_reaction.has_route else null


func _reserved(person: Node2D) -> bool:
	return person.defense.safety_reservations.has(person.get_instance_id())


func _home_and_detour() -> void:
	var person := _person()
	var home := _house("Home3")
	var reaction = person.threat_reaction
	person.local_warning._accept_report(FAR)
	await frames(3)
	check(_target(person) == home and reaction.home_destination == home.shelter_approach(),
			"Безопасный личный дом выбран по реальному входу")
	check(_reserved(person) and home._rest.is_empty(), "На расстоянии занято только место на улице")
	var danger := person.global_position.lerp(home.shelter_approach(), 0.5)
	check(danger.distance_to(home.shelter_approach()) > reaction.threat_clearance,
			"Опасность посередине пути, сама дверь свободна")
	person.local_warning._accept_report(danger)
	await frames(2)
	var other := _target(person)
	check(other != null and other != home and other.get_parent().is_in_group("simulation_houses"),
			"Уточнение угрозы на пути переводит жителя к соседнему дому")
	var destination: Vector2 = reaction.home_destination
	check(person.defense.safety_reservations[person.get_instance_id()].point == destination,
			"Новая цель заменила прежнюю наружную резервацию")
	person.local_warning.clear_report()
	await frames(55)
	check(_target(person) == other and reaction.home_destination == destination,
			"Истечение сведений не разворачивает бегущего обратно")
	person.take_damage(9999.0)
	check(not _reserved(person) and not reaction.seeking_home, "Гибель снимает план и резервацию")
	await frames(3)


func _alternating_reports() -> void:
	var person := _person()
	var home := _house("Home3")
	person.local_warning._accept_report(FAR)
	await frames(3)
	person.local_warning._accept_report(home.shelter_approach())
	await frames(3)
	var other := _target(person)
	check(other != null and other != home, "Первая опасность заставила сменить дом")
	person.local_warning._accept_report(other.shelter_approach())
	await frames(3)
	check(_target(person) != home and _target(person) != other,
			"Второе сообщение не разворачивает жителя к первой опасной двери")
	person.queue_free()
	await frames(2)


func _door() -> void:
	var person := _person()
	var home := _house("Home3")
	var danger := home.layout.exterior(1.0, 32.0)
	check(danger.distance_to(home.shelter_approach()) > 40.0 and danger.distance_to(_marker("Home3").global_position) > 40.0,
			"Угроза у косяка не попадает в радиус проверки двора")
	person.local_warning._accept_report(danger)
	await frames(3)
	check(_target(person) != null and _target(person) != home, "Проверка порога отвергает опасный вход")
	person.threat_reaction.cancel_response()
	person.queue_free()
	await frames(2)


func _artisan() -> void:
	var person := _person("Home9", Vector2(2120, 900), "artisan")
	var work := _house("SmithYard")
	person.local_warning._accept_report(FAR)
	await frames(3)
	check(_target(person) == work, "Ремесленник предпочитает свою закрытую мастерскую")
	person.local_warning._accept_report(work.shelter_approach())
	await frames(3)
	check(_target(person) == _house("Home9"), "При опасности во дворе кузницы ремесленник может уйти домой")
	person.threat_reaction.exposure_retreat = true
	check(not person.threat_reaction._local_shelter_choice(), "Отход после разоблачения сохраняет отдельное правило")
	person.threat_reaction.cancel_response()
	person.queue_free()
	await frames(2)


func _no_route() -> void:
	var person := _person()
	var reaction = person.threat_reaction
	var saved: Dictionary = mission.shelter_buildings
	mission.shelter_buildings = {_marker("Home3"): _house("Home3"), _marker("Church"): _house("Church"),
			_marker("Tavern"): _house("Tavern"), _marker("Home7"): _house("Home7")}
	person.local_warning._accept_report(_marker("Home3").global_position)
	await frames(60)
	check(reaction.seeking_home and not reaction.has_route and not _reserved(person)
			and person.global_position.distance_to(STREET) < 1 and person.current_activity == person.Activity.NONE,
			"Без запасного дома житель ждёт в S, не уходит на работу или через всю карту")
	var timer: float = reaction.home_retry_remaining
	paused = true
	await frames(15)
	paused = false
	check(timer > 0 and reaction.home_retry_remaining == timer, "Пауза останавливает повторный поиск")
	person.local_warning.remaining = 0.01
	await frames(4)
	check(_target(person) == _house("Home3"), "После устаревания угрозы доступный дом снова подходит")
	mission.shelter_buildings = saved
	person.queue_free()
	await frames(2)


func _refusal() -> void:
	var home := _house("Home3")
	var places := home.layout.rest_points
	home.layout.rest_points = PackedVector2Array()
	var person := _person()
	person.local_warning._accept_report(FAR)
	await frames(5)
	check(_target(person) == home and not home.shelter_queue.has(person),
			"Занятость неизвестна до прибытия")
	for tick in 200:
		await frames(1)
		if _target(person) != home:
			break
	check(person.global_position.distance_to(home.shelter_approach()) <= person.arrival_tolerance
			and not _reserved(person) and not home._rest.has(person) and person.building_task == null,
			"Отказ у двери освобождает подход и не создаёт места внутри")
	home.layout.rest_points = places
	await frames(3)
	var alternate := _target(person)
	check(alternate != null and alternate != home, "Сразу после отказа выбрано другое здание")
	await frames(54)
	check(_target(person) == alternate, "Освободившийся дом не заставляет метаться")
	person.queue_free()
	await frames(2)


func _queue_danger() -> void:
	var home := _house("Home3")
	var person := _person("Home3", home.shelter_approach())
	person.local_warning._accept_report(FAR)
	person.threat_reaction.update_response(0.0)
	check(home.shelter_queue.has(person) and home._rest.has(person), "В очереди выделено физическое место")
	person.local_warning._accept_report(home.shelter_approach())
	await frames(4)
	check(not home.shelter_queue.has(person) and not home._rest.has(person) and person.building_task == null,
			"Предупреждение до прохода через дверь освобождает очередь и место")
	check(_target(person) != null and _target(person) != home, "Житель уходит от опасной двери")
	person.queue_free()
	await frames(2)


func _visible() -> void:
	var person := _person()
	var enemy := monster(Vector2(577, 912))
	person.unit_vision.face_for_pose(Vector2.LEFT)
	await frames(2)
	person.threat_reaction.seeking_home = true
	person.threat_reaction._update_home(0.0)
	check(person.threat_detection.can_see(enemy) and _target(person) != null and _target(person) != _house("Home3"),
			"Видимый противник закрывает путь и без сообщения")
	person.threat_reaction.hesitation_probability = 0.0
	person.threat_reaction.recognize_threat(enemy)
	check(person.threat_reaction.is_escaping() and not _reserved(person), "Распознавание прерывает S и освобождает подход")
	await _clear_pair(person, enemy)


func _from_flight() -> void:
	var home := _house("Home3")
	var person := _person("Home3", home.shelter_approach() + Vector2(26, 0))
	var enemy := monster(home.shelter_approach())
	var reaction = person.threat_reaction
	person.unit_vision.face_for_pose(Vector2.RIGHT)
	reaction.on_monster_hit(enemy)
	await frames(12)
	check(reaction.is_escaping() and person.local_warning.firsthand_report.is_empty(),
			"Удар со спины у дома не создаёт рассказ очевидца")
	enemy.global_position = FAR
	await frames(182)
	check(_target(person) != null and _target(person) != home,
			"После отрыва житель избегает места удара, не отслеживая скрытого противника")
	await _clear_pair(person, enemy)


func _broken_door() -> void:
	var home := _house("Home3")
	var hp := home.door_hp
	home.door_hp = 0.0
	var person := _person("Home3", home.shelter_approach())
	person.local_warning._accept_report(FAR)
	await frames(4)
	check(_target(person) != null and _target(person) != home and person.building_task == null,
			"У разрушенной двери житель выбирает другой дом")
	home.door_hp = hp
	person.queue_free()
	await frames(2)


func _neighbors() -> void:
	var person := _person()
	var home := _house("Home3")
	person.local_warning._accept_report(home.shelter_approach())
	await frames(2)
	var chosen := _target(person)
	check(chosen == _house("Home2"), "При угрозе у дома №3 выбрано ближайшее соседнее укрытие")
	var own: Array[Node2D] = [_marker("Home3")]
	check(person.threat_reaction._shelter._neighbors(person, own).size() == 3,
			"Поиск ограничен тремя соседними домами")
	for tick in 500:
		if person.interior_building != null:
			break
		await frames(1)
	check(person.interior_building == chosen and chosen != null and chosen.residents.has(person),
			"Житель физически входит в запасной дом")
	check(not _reserved(person) and person.escort.armed, "После входа освобождён подход и сработала обычная выдача оружия")


func _group() -> void:
	var house := _house("Home6")
	var group: Array[Node2D] = []
	for side in [0.0, -48.0, 48.0]:
		var person := _person("Home6", house.layout.exterior(120.0, side))
		group.append(person)
		person.local_warning._accept_report(FAR)
	await frames(3)
	var places: Array[Vector2] = []
	for person in group:
		var point: Vector2 = person.threat_reaction.home_destination
		check(_target(person) == house and not places.has(point), "Отдельный подход к общему дому")
		places.append(point)
	for tick in 550:
		if house.residents.size() == group.size():
			break
		await frames(1)
	check(house.residents.size() == 3 and house.shelter_queue.is_empty(), "Три жителя поочерёдно вошли в один дом")
	check(group.all(func(actor): return not _reserved(actor)), "Наружные места группы свободны")
