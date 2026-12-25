extends RefCounted
## One advancing unit. The order owns the destination, this object only owns
## temporary diversions. Switching opponents never moves the pursuit origin.

enum Support { INDEPENDENT, HELP, COVERED }

const ACQUIRE := 100.0
const SUPPORT := 80.0
const RETRY_DELAY := 2.0
const SCAN_INTERVAL := 0.12
const SUPPORT_INTERVAL := 0.3
const RESUME_INTERVAL := 0.4

var leash := 120.0
var pursuit_seconds := 3.0
var prefer_groups := false
var origin := Vector2.INF
var elapsed := 0.0
var _scan_remaining := 0.0
var _ignored: Dictionary[int, float] = {}
var _opponents: Array[int] = []


func tick(delta: float) -> void:
	_scan_remaining = maxf(0.0, _scan_remaining - delta)
	if not _ignored.is_empty():
		for id in _ignored.keys():
			_ignored[id] -= delta
			if _ignored[id] <= 0.0:
				_ignored.erase(id)


func ready_to_scan() -> bool:
	return _scan_remaining <= 0.0


func engage(position: Vector2, enemy: Node2D) -> void:
	if not origin.is_finite():
		origin = position
	var id := enemy.get_instance_id()
	if not _opponents.has(id):
		_opponents.append(id)


func exhausted(position: Vector2, delta: float, contact: bool) -> bool:
	if not contact:
		elapsed += delta
	return elapsed >= pursuit_seconds or origin.distance_squared_to(position) > leash * leash


func resume() -> void:
	for id in _opponents:
		_ignored[id] = RETRY_DELAY
	_opponents.clear()
	origin = Vector2.INF
	elapsed = 0.0
	_scan_remaining = RESUME_INTERVAL


func eligible(actor: Node2D, enemy: Node2D) -> bool:
	return (
		is_instance_valid(enemy) and not enemy.is_queued_for_deletion()
		and not is_instance_valid(enemy.interior_building)
		and (enemy.is_available_for_infection() or enemy.can_join_encounter())
		and (not origin.is_finite() or origin.distance_squared_to(enemy.global_position) <= leash * leash)
		and actor._in_view(enemy) and actor._has_line_of_sight(enemy)
	)


func _support(actor: Node2D, enemy: Node2D, allies: Array[Node2D]) -> Support:
	var distance_squared := actor.global_position.distance_squared_to(enemy.global_position)
	var closer := 0
	var helping := false
	for ally in allies:
		if ally.aggro_target != enemy and enemy.encounter_attack_timer.target != ally:
			continue
		if ally.global_position.distance_squared_to(actor.global_position) <= SUPPORT * SUPPORT:
			helping = true
		var other_distance := ally.global_position.distance_squared_to(enemy.global_position)
		if other_distance < distance_squared or (other_distance == distance_squared and ally.get_instance_id() < actor.get_instance_id()):
			closer += 1
	# Each closer ally shrinks the radius for further reinforcements.
	if closer > 0 and (not helping or distance_squared * closer > SUPPORT * SUPPORT):
		return Support.COVERED
	return Support.HELP if helping else Support.INDEPENDENT


func _immediate(actor: Node2D, enemy: Node2D) -> bool:
	return (actor.global_position.distance_squared_to(enemy.global_position) <= actor.INFECTION_DISTANCE ** 2
		or enemy.encounter_attack_timer.target == actor)


func already_covered(actor: Node2D, enemy: Node2D) -> bool:
	# A closer ally can have started chasing later in the same physics tick.
	if not ready_to_scan() or _immediate(actor, enemy):
		return false
	_scan_remaining = SUPPORT_INTERVAL
	return _support(actor, enemy, actor._nearby_allies(ACQUIRE * 2.0)) == Support.COVERED


func choose(actor: Node2D) -> Node2D:
	_scan_remaining = SCAN_INTERVAL
	var candidates: Array[Node2D] = []
	for enemy in actor.aggro_candidates:
		if (is_instance_valid(enemy) and enemy != actor.aggro_target and not _ignored.has(enemy.get_instance_id())
				and actor.global_position.distance_squared_to(enemy.global_position) <= ACQUIRE * ACQUIRE
				and eligible(actor, enemy)):
			candidates.append(enemy)
	if candidates.is_empty():
		return null

	var allies: Array[Node2D] = actor._nearby_allies(ACQUIRE * 2.0)
	var forward := actor.global_position.direction_to(actor.target_position)
	var best: Node2D
	var best_score := -INF
	for enemy in candidates:
		var offset := enemy.global_position - actor.global_position
		var distance := offset.length()
		var ahead := forward.dot(offset)
		var immediate := _immediate(actor, enemy)
		var support := _support(actor, enemy, allies)
		if not immediate:
			if support == Support.COVERED or (ahead < -actor.INFECTION_DISTANCE and support != Support.HELP):
				continue
		var score := -distance
		if immediate:
			score += 500.0
		elif ahead > 0.0 and absf(forward.cross(offset)) <= actor.INFECTION_DISTANCE:
			score += 300.0
		elif support == Support.HELP:
			score += 200.0
		elif ahead > 0.0:
			score += 100.0
		if enemy.velocity.dot(forward) < 0.0 and enemy.velocity.dot(offset) > 0.0:
			score -= 35.0
		if prefer_groups:
			for other in candidates:
				if other != enemy and other.global_position.distance_squared_to(enemy.global_position) <= 32.0 * 32.0:
					score += 25.0
					break
		if score > best_score:
			best_score = score
			best = enemy
	return best
