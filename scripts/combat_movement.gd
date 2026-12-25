extends RefCounted

## The controller owns the route. An attempted retreat never cancels an
## opponent's attack. Only actual displacement keeps self-defense suspended.
const BLOCKED_AFTER := 0.25
const MIN_PROGRESS := 2.0

var withdrawing := false
var blocked := false
var _origin := Vector2.ZERO
var _elapsed := 0.0


func update_retreat(requested: bool, position: Vector2, delta: float) -> void:
	if not requested or not withdrawing or position.distance_squared_to(_origin) >= MIN_PROGRESS ** 2:
		_origin = position
		_elapsed = 0.0
		blocked = false
	withdrawing = requested
	if withdrawing:
		_elapsed += delta
		blocked = _elapsed >= BLOCKED_AFTER


func can_counterattack() -> bool:
	return not withdrawing or blocked


## The caller checks the line of approach and any pursuit limits.
## Leave space between bodies. The margin never increases weapon reach.
static func follow(actor: CharacterBody2D, target: CharacterBody2D, reach: float,
		margin: float, speed: float, delta: float) -> bool:
	if delta <= 0.0 or speed <= 0.0 or target.velocity.length_squared() < 1.0:
		return false
	var offset := target.global_position - actor.global_position
	if offset.dot(target.velocity) < 0.0:
		return false
	var gap := offset.length() - maxf(reach - margin, 0.0)
	if gap <= 0.0:
		return false
	var motion := offset.limit_length(minf(gap, speed * delta))
	if actor.test_move(actor.global_transform, motion):
		return false
	actor.velocity = motion / delta
	actor.move_and_collide(motion)
	return true
