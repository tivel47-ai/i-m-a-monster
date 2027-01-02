extends Timer

## One weapon per cycle. The owner chooses targets and resolves effects.
## time_left is the deadline for the next contact frame, including windup.
const BARRICADE = preload("res://scripts/last_stand_barricade.gd")
const BLOCKERS := 1 | BARRICADE.MONSTER_OBSTACLE | BuildingInterior.ACCESS_LAYER

enum Phase { READY, WINDUP, IMPACT, RECOVERY, COOLDOWN }

signal impact_due(opponent: Node)

## Instant weapons can use this clock directly with the world's simulation time.
## The clock is independent of targeting, animation and the lifetime of a projectile.
class WeaponClock:
	var ready_at := 0.0
	var recovered_at := 0.0

	func spend(now: float, interval: float, follow_through: float) -> void:
		ready_at = now + maxf(interval, 0.01)
		recovered_at = clampf(now + follow_through, now, ready_at)

	func try_release(now: float, interval: float, follow_through: float) -> bool:
		if now < ready_at:
			return false
		spend(now, interval, follow_through)
		return true


var target: Node
var windup := 0.0
var recovery := 0.0
var cooldown_left: float:
	get: return maxf(0.0, _clock.ready_at - _elapsed)
var recovery_left: float:
	get: return maxf(0.0, _clock.recovered_at - _elapsed)

var _clock := WeaponClock.new()
var _elapsed := 0.0
var _resolving := false
var _spent_frame := -1


static func in_reach(attacker: Node2D, opponent: Node2D, reach: float, blockers := BLOCKERS) -> bool:
	if not is_instance_valid(attacker) or not is_instance_valid(opponent) or attacker == opponent:
		return false
	if attacker.is_queued_for_deletion() or opponent.is_queued_for_deletion():
		return false
	if not attacker.is_alive() or not opponent.is_alive() or minf(attacker.current_health, opponent.current_health) <= 0.0:
		return false
	if reach < 0.0 or attacker.interior_building != opponent.interior_building:
		return false
	if attacker.global_position.distance_squared_to(opponent.global_position) > reach * reach:
		return false
	var ray := PhysicsRayQueryParameters2D.create(attacker.global_position, opponent.global_position, blockers)
	return attacker.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func _ready() -> void:
	process_callback = Timer.TIMER_PROCESS_PHYSICS
	timeout.connect(_on_deadline)
	set_physics_process(false)


func windup_progress() -> float:
	if is_stopped() or windup <= 0.0:
		return -1.0
	return 1.0 - time_left / windup


func phase() -> Phase:
	if _resolving:
		return Phase.IMPACT
	if recovery_left > 0.0:
		return Phase.RECOVERY
	if not is_stopped() and time_left <= windup:
		return Phase.WINDUP
	if not is_stopped() or cooldown_left > 0.0:
		return Phase.COOLDOWN
	return Phase.READY


func track(opponent: Node, interval: float, preparation: float, follow_through: float, earliest := 0.0) -> void:
	if not is_instance_valid(opponent):
		interrupt()
		return
	var period := maxf(interval, 0.01)
	windup = clampf(preparation, 0.005, period * 0.5)
	recovery = clampf(follow_through, 0.0, period - windup)
	if target == opponent and not is_stopped():
		wait_time = period
		return
	target = opponent
	# A new swing needs its full preparation, even on a last-frame target change.
	start(maxf(maxf(cooldown_left, earliest), recovery_left + windup))
	# Native repeating timers carry fractional ticks over to the next impact.
	wait_time = period


func interrupt() -> void:
	target = null
	stop()


## Also used by immediate attacks, e.g. landing after an ability's own windup.
func reset_for_life() -> void:
	interrupt()
	_clock = WeaponClock.new()
	_elapsed = 0.0
	_spent_frame = -1
	windup = 0.0
	recovery = 0.0
	set_physics_process(false)


func spend(interval: float, follow_through: float) -> void:
	_clock.spend(_elapsed, interval, follow_through)
	_spent_frame = Engine.get_physics_frames()
	set_physics_process(true)


func _on_deadline() -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		interrupt()
		return
	# Commit before callbacks. Damage may synchronously kill or displace the target.
	spend(wait_time, recovery)
	_resolving = true
	impact_due.emit(target)
	_resolving = false


func _physics_process(delta: float) -> void:
	if paused or Engine.get_physics_frames() == _spent_frame:
		return
	_elapsed += delta
	if cooldown_left == 0.0:
		set_physics_process(false)
