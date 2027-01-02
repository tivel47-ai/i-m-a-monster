extends RefCounted

## One handler per eligible zombie. The runtime owns the active target and clock.
const LUNGE := &"lunge"
const FRONT := &"front_grip"
const REAR := &"rear_grip"
const RELEASE := &"release"

var destination := Vector2.ZERO
var rear := false
var attempts := 0
var _event := 0
var _encounters := {}
var _victim: WeakRef
var _direction := Vector2.ZERO
var _expected_position := Vector2.ZERO
var _reaction := &""
var _reaction_time := 0.0


func _roll(probability: float, runtime) -> bool:
	_event += 1
	return runtime.roll(runtime.CATALOG.HUNGRY_GRASP, _event, probability)


func _parameters(runtime) -> Dictionary:
	return runtime.definition(runtime.CATALOG.HUNGRY_GRASP).parameters


func on_death(_runtime) -> void:
	_encounters.clear()
	attempts = 0
	_reaction = &""


func update(runtime, _delta: float) -> void:
	if _encounters.is_empty():
		return
	var actor: CharacterBody2D = runtime.actor
	var radius: float = actor.INFECTION_DISTANCE * _parameters(runtime).range_multiplier
	for id in _encounters.keys():
		var human: Node2D = _encounters[id].get_ref()
		if (not is_instance_valid(human) or not human.is_inside_tree() or not human.is_alive()
				or _outside(actor, human, radius)):
			_encounters.erase(id)


static func _outside(actor: Node2D, human: Node2D, radius: float) -> bool:
	var distance := actor.global_position.distance_squared_to(human.global_position)
	return distance > radius * radius and not is_equal_approx(distance, radius * radius)


func try_combat_action(runtime, opponent: Node2D) -> bool:
	var actor: CharacterBody2D = runtime.actor
	if opponent != actor.aggro_target or not opponent.has_method("can_be_grabbed"):
		return false
	var id := opponent.get_instance_id()
	if _encounters.has(id):
		return false
	var data := _parameters(runtime)
	var radius: float = actor.INFECTION_DISTANCE * data.range_multiplier
	if (_outside(actor, opponent, radius)
			or not opponent.can_be_grabbed() or not actor._in_view(opponent)
			or not actor._has_line_of_sight(opponent)):
		return false
	_encounters[id] = weakref(opponent)
	if not _roll(data.activation_probability, runtime):
		return false
	destination = opponent.global_position
	_expected_position = actor.global_position
	_direction = actor.global_position.direction_to(destination)
	attempts = 0
	rear = false
	_reaction = &""
	_reaction_time = 0.0
	var token: int = runtime.start(runtime.CATALOG.HUNGRY_GRASP, opponent, LUNGE)
	if token == 0:
		return false
	if runtime._current(token):
		actor.present_grasp(LUNGE, _direction, 0.0, &"")
		actor.play_grasp_sound()
	return true


func advance(runtime, token: int, delta: float) -> void:
	if runtime.phase == LUNGE:
		_advance_lunge(runtime, token, delta)
	else:
		_advance_grip(runtime, token)


## Sweep the actual body, omitting only the allied monster layer for this move.
func _advance_lunge(runtime, token: int, delta: float) -> void:
	var actor: CharacterBody2D = runtime.actor
	var human: CharacterBody2D = runtime.target
	if not actor.global_position.is_equal_approx(_expected_position):
		runtime.finish(token, &"displaced")
		return
	if not human.can_be_grabbed():
		runtime.finish(token, &"unavailable")
		return
	var speed: float = actor.movement_speed() * _parameters(runtime).speed_multiplier
	var remaining := destination - actor.global_position
	var motion := remaining.limit_length(speed * delta)
	var travel := 0.0
	if not _touching(actor, human) and not motion.is_zero_approx():
		var mask := actor.collision_mask
		actor.set_collision_mask_value(2, false)
		var collision := actor.move_and_collide(motion)
		actor.collision_mask = mask
		_expected_position = actor.global_position
		if collision != null:
			if collision.get_collider() != human:
				runtime.finish(token, &"obstructed")
				return
			travel = collision.get_travel().length()
		else:
			travel = motion.length()
	if _touching(actor, human):
		_grab(runtime, token)
		if runtime._current(token) and runtime.phase != LUNGE:
			runtime.phase_elapsed = maxf(0.0, delta - travel / speed) if speed > 0.0 else delta
			_advance_grip(runtime, token)
	elif speed <= 0.0 or actor.global_position.is_equal_approx(destination):
		runtime.finish(token, &"missed")
	else:
		actor.present_grasp(LUNGE, _direction, runtime.phase_elapsed, &"")


## Account for the conservative sweep's separation at impact, not melee reach.
static func _touching(actor: CharacterBody2D, human: CharacterBody2D) -> bool:
	var body: CollisionShape2D = actor.get_node("CollisionShape2D")
	var other: CollisionShape2D = human.get_node("CollisionShape2D")
	var margin := actor.global_position.direction_to(human.global_position) * (actor.safe_margin * 4.0)
	return (not body.disabled and not other.disabled and body.shape.collide_with_motion(
		body.global_transform, margin, other.shape, other.global_transform, Vector2.ZERO))


static func from_behind(forward: Vector2, to_holder: Vector2, degrees: float) -> bool:
	if forward.is_zero_approx() or to_holder.is_zero_approx():
		return false
	var dot := -forward.normalized().dot(to_holder.normalized())
	var boundary := cos(deg_to_rad(degrees * 0.5))
	return dot >= boundary or is_equal_approx(dot, boundary)


func _grab(runtime, token: int) -> void:
	var actor: CharacterBody2D = runtime.actor
	var human: CharacterBody2D = runtime.target
	if not actor._can_reach_melee(human):
		runtime.finish(token, &"obstructed")
		return
	var defense: StringName = human.resolve_grasp_defense(actor, &"grab")
	if not runtime._current(token):
		return
	if not runtime._valid_target(human):
		runtime.finish(token, &"invalid_target")
		return
	if defense != &"":
		human.present_grasp_defense(actor, defense)
		runtime.resolve(token, defense)
		runtime.finish(token, defense)
		return
	if not human.can_be_grabbed() or not _touching(actor, human):
		runtime.finish(token, &"unavailable")
		return
	var forward: Vector2 = human.grasp_facing()
	rear = from_behind(forward, actor.global_position - human.global_position, _parameters(runtime).rear_degrees)
	_victim = weakref(human)
	if not human.acquire_grasp(actor, rear):
		runtime.finish(token, &"unavailable")
		return
	if not runtime._current(token):
		return
	actor.has_target = false
	runtime.change_phase(token, REAR if rear else FRONT)


func verify_contact(runtime) -> void:
	if runtime.phase != LUNGE and (not is_instance_valid(runtime.target) or not _touching(runtime.actor, runtime.target)):
		runtime.finish(runtime._token, &"separated")


func _advance_grip(runtime, token: int) -> void:
	var actor: CharacterBody2D = runtime.actor
	var human: CharacterBody2D = runtime.target
	if human.grasp_holder != actor or not _touching(actor, human) or not actor._can_reach_melee(human):
		runtime.finish(token, &"separated")
		return
	var data := _parameters(runtime)
	if runtime.phase == RELEASE:
		_advance_release(runtime, token, data)
		return
	while attempts < data.bite_attempts and runtime.phase_elapsed + 0.0000001 >= data.bite_offsets[attempts]:
		_reaction_time = data.bite_offsets[attempts]
		attempts += 1
		_bite(runtime, token, data)
		if not runtime._current(token):
			return
		if not runtime._valid_target(human) or human.grasp_holder != actor:
			runtime.finish(token, &"invalid_target")
			return
		if not _touching(actor, human):
			runtime.finish(token, &"separated")
			return
	if runtime.phase_elapsed + 0.0000001 >= data.grab_seconds:
		var excess := maxf(0.0, runtime.phase_elapsed - data.grab_seconds)
		runtime.change_phase(token, RELEASE)
		if runtime._current(token):
			runtime.phase_elapsed = excess
			_advance_release(runtime, token, data)
		return
	var elapsed: float = runtime.phase_elapsed
	var reaction := _reaction if elapsed - _reaction_time < 0.14 else &""
	var reach := 0.0
	if attempts < data.bite_attempts:
		var until_bite: float = data.bite_offsets[attempts] - elapsed
		reach = 1.0 - smoothstep(0.0, 0.13, until_bite)
	actor.present_grasp(runtime.phase, _direction, elapsed, reaction, reach)
	human.present_grasp(elapsed, reaction)


func _advance_release(runtime, token: int, data: Dictionary) -> void:
	if runtime.phase_elapsed + 0.0000001 >= data.release_seconds:
		runtime.finish(token)
		return
	var progress: float = runtime.phase_elapsed / data.release_seconds
	runtime.actor.present_grasp(RELEASE, _direction, progress, &"")
	runtime.target.present_grasp_release(progress)


func _bite(runtime, token: int, data: Dictionary) -> void:
	var actor: CharacterBody2D = runtime.actor
	var human: CharacterBody2D = runtime.target
	var ratio := clampf(human.current_health / maxf(human.max_health, 0.000001), 0.0, 1.0)
	var probability: float = data.rear_probability if rear else 1.0 - data.front_health_factor * ratio
	_reaction = &"resisted"
	if _roll(probability, runtime):
		_reaction = human.resolve_grasp_defense(actor, &"bite")
		if not runtime._current(token):
			return
		if not runtime._valid_target(human) or human.grasp_holder != actor:
			runtime.finish(token, &"invalid_target")
			return
		if not _touching(actor, human):
			runtime.finish(token, &"separated")
			return
		if _reaction == &"":
			_reaction = &"bitten"
			var damage: float = actor.effective_attack_damage() * data.bite_damage_fraction
			var infection := clampf(actor.effective_infection_chance() * data.infection_multiplier, 0.0, 1.0)
			actor.play_grasp_sound()
			human.receive_zombie_attack(damage, infection, actor, false, _roll.bind(runtime))
	if runtime._current(token):
		runtime.resolve(token, _reaction)


func on_finish(runtime, reason: StringName) -> void:
	var actor: CharacterBody2D = runtime.actor
	if _victim != null:
		var human: Node2D = _victim.get_ref()
		if is_instance_valid(human):
			if reason == &"teardown" and human.is_inside_tree() and is_instance_valid(actor):
				human.leave_encounter(actor)
			human.release_grasp(actor)
		_victim = null
	if is_instance_valid(actor):
		actor.end_grasp_presentation(reason)
		if actor.is_alive() and reason != &"teardown":
			actor.attack_cycle.interrupt()
			actor.attack_cycle.spend(actor.effective_attack_interval(), 0.0)
			actor.barricade_attack_remaining = actor.effective_attack_interval()
