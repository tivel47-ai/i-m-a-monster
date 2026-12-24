extends RefCounted

## Контроллер передаёт уже видимых противников или участников ближнего контакта.
enum Priority { ORDINARY, ALLY, UNARMED, SELF }
const HELP_RADIUS := 75.0
const ASSESSMENT = preload("res://scripts/local_combat_assessment.gd")
const BALANCE = preload("res://scripts/mission_one_unit_balance.gd")


static func enabled(actor: Node2D) -> bool:
	return ((actor.guard_ai != null or (actor.escort != null and actor.escort.armed and actor.escort.catalog != null))
		and is_instance_valid(actor.defense) and actor.defense.uses_local_assessment()
		and not is_instance_valid(actor.interior_building) and not is_instance_valid(actor.building_task)
		and not is_instance_valid(actor.reinforcement_squad))


static func priority(actor: Node2D, enemy: Node2D) -> Priority:
	if not enemy.is_in_group("player_units") or not is_instance_valid(enemy.aggro_target):
		return Priority.ORDINARY
	if actor.guard_ai == null and not actor.is_in_collision() and not actor.escort.allows_intercept(enemy):
		return Priority.ORDINARY
	var victim: Node2D = enemy.aggro_target
	var offset := actor.global_position - enemy.global_position
	if victim == actor:
		# Сам приказ игрока ещё не виден защитнику. Нужен контакт или явное сближение.
		if actor.is_encounter_owner(enemy) or (offset.length_squared() <= HELP_RADIUS ** 2
				and enemy.velocity.dot(offset.normalized()) > 1.0):
			return Priority.SELF
		return Priority.ORDINARY
	var radius: float = HELP_RADIUS if actor.guard_ai != null else actor.escort.catalog.initiative_radius
	if (offset.length_squared() > radius * radius or not victim.is_encounter_owner(enemy)
			or not victim.is_alive() or victim.is_queued_for_deletion()
			or victim.global_position.distance_squared_to(actor.global_position) > radius * radius
			or actor.threat_detection.knows_exposure(victim) or not actor.threat_detection.can_see(victim)):
		return Priority.ORDINARY
	if victim.guard_ai == null and victim.priest_guard == null and (victim.escort == null or not victim.escort.armed):
		return Priority.UNARMED
	return Priority.ALLY


static func choose(actor: Node2D, enemies: Array[Node2D], current: Node2D = null) -> Node2D:
	var best := current
	var rank := priority(actor, current) if current != null else Priority.ORDINARY
	if rank == Priority.SELF:
		return current
	var distance := INF
	for enemy in enemies:
		if enemy == current:
			continue
		var candidate := priority(actor, enemy)
		# При равном приоритете держим текущую цель, иначе помогаем ближайшему.
		if candidate < rank or (candidate == rank and current != null and best == current):
			continue
		var gap: float
		if candidate in [Priority.ALLY, Priority.UNARMED]:
			gap = actor.global_position.distance_to(enemy.aggro_target.global_position)
		elif candidate == Priority.ORDINARY and actor.guard_ai != null:
			gap = actor.guard_ai._combat_target_score(enemy)
		else:
			gap = actor.global_position.distance_to(enemy.global_position)
		if candidate > rank or gap < distance:
			best = enemy
			rank = candidate
			distance = gap
	return best


## Уточняем только обычное сближение. Срочность, контакт и решение о бое
## остаются у прежних контроллеров. Список соседей уже собран для оценки сил.
static func free_opponent(actor: Node2D, current: Node2D, enemies: Array[Node2D], allies: Array[Node2D]) -> Node2D:
	var shield: bool = actor.guard_ai != null and actor.guard_variant == BALANCE.SHIELD
	if ((allies.is_empty() and not shield) or not enabled(actor) or actor.is_in_collision()
			or actor.defense_ranged_weapon
			or not current.is_in_group("player_units") or priority(actor, current) != Priority.ORDINARY):
		return null
	var origin := actor.global_position
	var reach: float = actor.melee_reach()
	var distance := origin.distance_to(current.global_position)
	var route = actor.melee_route
	if distance <= reach or (distance > route.LOCAL_DISTANCE and not shield):
		return null
	if route.target == current and route.last_update >= Engine.get_physics_frames() - 1:
		if route.pending or (route.path.size() == 1 and distance <= 2.0 * reach):
			return null

	var covered := {}
	for ally in allies:
		if not is_instance_valid(ally) or ally == actor or not ASSESSMENT.can_help(ally):
			continue
		var target: Node2D = ally.encounter_attack_timer.target
		if not is_instance_valid(target):
			var approach = ally.melee_route
			if approach.path.is_empty() or approach.last_update < Engine.get_physics_frames() - 1:
				continue
			target = approach.target
			if not is_instance_valid(target):
				continue
			# Из двух сближающихся уступает задний. При равенстве порядок устойчив.
			if target == current:
				var gap := target.global_position.distance_to(ally.global_position)
				if gap > distance or (gap == distance and ally.get_instance_id() > actor.get_instance_id()):
					continue
		if (not covered.has(target) and not actor.threat_detection.knows_exposure(ally)
				and actor.threat_detection.can_see(ally)):
			covered[target] = true
	if not covered.has(current) and not shield:
		return null

	var limit := distance + reach
	if shield:
		# В одиночку меняем погоню на встречу заметно более близкого врага.
		limit = minf(HELP_RADIUS, distance if covered.has(current) else distance - reach)
	elif actor.guard_ai != null and actor.guard_variant == BALANCE.SWORD:
		limit = distance + 2.0 * reach
	elif actor.guard_ai != null and actor.guard_variant == BALANCE.SPEAR:
		# Распределение не должно тут же отменять выбор в пользу поддержки.
		var score: float = actor.guard_ai._combat_target_score(current)
		if score < distance:
			limit = score
	limit = minf(route.LOCAL_DISTANCE, limit)
	var best: Node2D
	for enemy in enemies:
		if covered.has(enemy) or not enemy.is_in_group("player_units"):
			continue
		var gap := origin.distance_to(enemy.global_position)
		if gap > limit or (best != null and gap == limit) or priority(actor, enemy) != Priority.ORDINARY:
			continue
		if actor.guard_ai == null and not actor.escort.allows_intercept(enemy):
			continue
		best = enemy
		limit = gap
	return best
