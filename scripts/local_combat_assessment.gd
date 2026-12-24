extends RefCounted

## Одна оценка уже замеченных участников. Не выбирает цель, путь или действие.
enum Level { FAVORABLE, CONTESTED, CRITICAL }

const GUARD_SUPPORT_RADIUS := 150.0
const BRUTE_WEIGHT := 1.5

var level := Level.FAVORABLE
var supported := false
var guard_support := false
var worst_hit := 0.0


static func can_help(ally: Node2D) -> bool:
	if (not is_instance_valid(ally) or ally.is_queued_for_deletion() or not ally.is_alive()
			or is_instance_valid(ally.interior_building)
			or ally.infection_state == ally.InfectionState.TRANSFORMING):
		return false
	var guard = ally.guard_ai
	if guard != null:
		return guard.enabled and guard.state not in [guard.State.RETREAT, guard.State.RAISE_ALARM]
	if ally.priest_guard != null:
		return ally.is_in_collision()
	var escort = ally.escort
	return (escort != null and escort.armed and escort.catalog != null and escort.mode != escort.Mode.FLEEING
		and not ally.threat_reaction.episode_active and not is_instance_valid(ally.building_task)
		and not escort.rare_bell_pending and not escort.reporter.has_live_report())


func evaluate(actor: Node2D, enemies: Array[Node2D], allies: Array[Node2D]) -> void:
	supported = false
	guard_support = false
	worst_hit = 0.0
	level = Level.FAVORABLE
	if enemies.is_empty():
		return
	var pressure := 0.0
	var incoming := 0.0
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.is_alive():
			continue
		if not enemy.is_in_group("player_units"):
			# Разоблачённый человек ещё не наносит удары монстра.
			if actor.threat_detection.knows_exposure(enemy):
				pressure += 1.0
			continue
		pressure += BRUTE_WEIGHT if enemy.is_brute else 1.0
		worst_hit = maxf(worst_hit, enemy.attack_damage)
		var reach: float = enemy.INFECTION_DISTANCE
		if (actor.global_position.distance_squared_to(enemy.global_position) <= reach * reach
				and (not is_instance_valid(enemy.aggro_target) or enemy.aggro_target == actor)):
			incoming += enemy.attack_damage
	if incoming > 0.0 and actor.current_health <= incoming:
		level = Level.CRITICAL
		return

	var guard: bool = actor.guard_ai != null
	var wounded: bool = actor.current_health <= actor.max_health / 3.0
	# Здоровый стражник принимает бой и против двух обычных зомби.
	var strength := 1.0
	var margin := 1.0 if guard and not wounded else 0.5
	if not guard:
		var escort = actor.escort
		var morale: float = 1.0 if escort.steadfast() else maxf(escort.courage, actor.defense.calming(actor))
		strength = minf(1.25, 0.5 + morale)
		if actor.has_civilian_ranged_weapon() or wounded:
			strength *= 0.5
	var radius: float = GUARD_SUPPORT_RADIUS if guard else actor.escort.catalog.initiative_radius
	for ally in allies:
		if (not can_help(ally) or ally.current_health <= worst_hit
				or actor.global_position.distance_squared_to(ally.global_position) > radius * radius):
			continue
		supported = true
		if ally.guard_ai != null:
			guard_support = true
		if ally.guard_ai != null or ally.priest_guard != null:
			strength += 1.0
		else:
			strength += ally.escort.catalog.support_weight
	if pressure > strength + margin:
		level = Level.CRITICAL
	elif pressure > strength:
		level = Level.CONTESTED
