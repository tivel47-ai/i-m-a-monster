# Godot --headless --path . --fixed-fps 60 --script tests/melee_contact_validation.gd
extends "res://tests/civilian_armament_validation.gd"

const BUILD = preload("res://scripts/zombie_mission_build.gd")
const BARRICADE = preload("res://scripts/last_stand_barricade.gd")


func run() -> void:
	await start_mission()
	await _repeat_order()
	await _separation()
	await _retain_pursuit()
	await _knockback()
	await _obstacle(1)
	await _obstacle(BARRICADE.MONSTER_OBSTACLE)
	await _asymmetric_contact()
	await _extra_defender()
	mission.queue_free()
	await frames(4)
	print("Mission 1 melee: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures or checks != 25 else 0)


func _attack(unit: Node2D, targets: Array[Node2D]) -> void:
	var units: Array[Node] = [unit]
	mission.horde_commands.issue_attack(targets, units)


func _repeat_order() -> void:
	var first := resident("peasant")
	var other := resident("artisan", ARENA + Vector2(90, 0))
	var unit := monster(ARENA - Vector2(20, 0))
	var timer: Timer = unit.get_node("EncounterAttackTimer")
	_attack(unit, [first])
	await frames(8)
	var left := timer.time_left
	var response: float = first.encounter_attack_timer.time_left
	var episode: int = mission.get_node("VillageAlert").combat_episodes[first.get_instance_id()]
	_attack(unit, [first])
	_attack(unit, [other, first])
	check(left > 0.0 and first.is_encounter_owner(unit) and is_equal_approx(left, timer.time_left)
		and is_equal_approx(response, first.encounter_attack_timer.time_left),
		"Repeating an attack with the same valid opponent keeps both clocks")
	check(unit.priority_targets == [other, first] and mission.get_node("VillageAlert").combat_episodes[first.get_instance_id()] == episode,
		"A revised target list is stored without a second combat incident")
	await frames(ceili(maxf(left, response) * 60) + 3)
	check(first.current_health == first.max_health - unit.attack_damage and unit.current_health == unit.max_health - first.attack_damage,
		"Exactly one hit each at the original deadlines")
	_attack(unit, [other])
	check(not first.is_encounter_owner(unit) and first.encounter_attack_timer.target == unit
		and unit.aggro_target == other and timer.is_stopped(),
		"Redirecting pursuit cancels only the attacker's swing")
	_attack(unit, [first])
	unit.issue_player_move_order(ARENA - Vector2(120, 0))
	check(not first.is_encounter_owner(unit) and first.encounter_attack_timer.target == unit
		and timer.is_stopped() and unit.has_player_order,
		"Move immediately ends the outgoing attack but leaves the defender in reach")
	first.queue_free()
	other.queue_free()
	unit.queue_free()
	await frames(3)


func _separation() -> void:
	var person := resident("peasant")
	var unit := monster(ARENA - Vector2(20, 0))
	unit.infection_chance = 1.0
	_attack(unit, [person])
	person.receive_knockback(Vector2(35, 0))
	person._on_encounter_attack_timer_timeout()
	unit._on_encounter_attack_timer_timeout()
	check(unit.current_health == unit.max_health and person.current_health == person.max_health
		and person.transformation_timer.is_stopped(), "Separation just before impact prevents damage and infection in both directions")
	unit.infection_chance = 0.0
	unit.set_physics_process(true)
	await frames(4)
	check(not person.is_in_collision() and unit.aggro_target == person
		and unit.global_position.distance_to(ARENA - Vector2(20, 0)) > 1.0,
		"An ordered zombie immediately resumes pursuit, including a lateral approach")
	await frames(50)
	check(person.is_encounter_owner(unit), "Pursuit restores contact without another order")
	person.queue_free()
	unit.queue_free()
	await frames(3)


func _retain_pursuit() -> void:
	var person := resident("peasant")
	var other := resident("artisan", ARENA + Vector2(90, 0))
	var unit := monster(ARENA - Vector2(20, 0))
	_attack(unit, [person])
	_attack(unit, [other, person])
	person.receive_knockback(Vector2(15, 0))
	await frames(2)
	check(not person.is_in_collision() and unit.get_node("EncounterAttackTimer").is_stopped(),
		"The resident can release a stale mutual contact before the zombie updates")
	unit.set_physics_process(true)
	await frames(3)
	check(unit.aggro_target == person, "A gap does not promote the first reserve target over the pursued opponent")
	await frames(45)
	check(person.is_encounter_owner(unit), "The original opponent is caught again")
	person.queue_free()
	other.queue_free()
	unit.queue_free()
	await frames(3)


func _knockback() -> void:
	var person := resident("peasant")
	var brute := ZOMBIE.instantiate()
	BUILD.apply_form(brute, "brute", true)
	brute.infection_chance = 0.0
	brute.position = ARENA - Vector2(20, 0)
	mission.add_child(brute)
	var ally := monster(ARENA + Vector2(-10, -17.32))
	_attack(ally, [person])
	await frames(5)
	check(person.is_encounter_owner(brute), "Autonomous Brute joins the same fight")
	brute._on_encounter_attack_timer_timeout()
	check(person.current_health == person.max_health - brute.attack_damage
		and person.global_position.distance_to(brute.global_position) > brute.INFECTION_DISTANCE,
		"Knockback does not cancel the original hit")
	person._on_encounter_attack_timer_timeout()
	ally._on_encounter_attack_timer_timeout()
	check(brute.current_health == brute.max_health and ally.current_health == ally.max_health
		and person.current_health == person.max_health - brute.attack_damage,
		"Neither the displaced victim nor the other attacker can hit across the gap")
	await frames(3)
	check(brute.position.x > ARENA.x - 20, "Brute advances before its next attack deadline")
	await frames(10)
	check(person.is_encounter_owner(brute), "Brute automatically renews close contact")
	ally.queue_free()
	brute.queue_free()
	person.queue_free()
	await frames(3)


func _obstacle(layer: int) -> void:
	var person := resident("guard")
	var unit := monster(ARENA - Vector2(20, 0))
	_attack(unit, [person])
	var wall := StaticBody2D.new()
	wall.position = ARENA - Vector2(10, 0)
	wall.collision_layer = layer
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(2, 60)
	collider.shape = shape
	wall.add_child(collider)
	mission.add_child(wall)
	person._on_encounter_attack_timer_timeout()
	unit._on_encounter_attack_timer_timeout()
	check(unit.current_health == unit.max_health and person.current_health == person.max_health,
		"New blocker prevents both hits, layer %d" % layer)
	_attack(unit, [person])
	check(not person.is_in_collision(), "Blocked order cannot re-establish contact, layer %d" % layer)
	wall.queue_free()
	unit.queue_free()
	person.queue_free()
	await frames(3)


func _asymmetric_contact() -> void:
	var person := resident("peasant")
	choose_weapon(person, &"pitchfork")
	person.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	var unit := monster(ARENA - Vector2(20, 0))
	_attack(unit, [person])
	await frames(5)
	var left: float = person.encounter_attack_timer.time_left
	unit.position.x -= 4
	unit._on_encounter_attack_timer_timeout()
	check(not person.is_encounter_owner(unit) and person.is_in_collision() and person.current_health == person.max_health
		and is_equal_approx(person.encounter_attack_timer.time_left, left), "Only the pitchfork retains contact at 24")
	person._on_encounter_attack_timer_timeout()
	check(unit.current_health < unit.max_health, "Longer weapon can still strike")
	unit.position.x += 4
	_attack(unit, [person])
	check(person.is_encounter_owner(unit), "Closing the gap upgrades unilateral contact again")
	unit.queue_free()
	person.queue_free()
	await frames(3)


func _extra_defender() -> void:
	var primary := resident("peasant", ARENA - Vector2(20, 0))
	var extra := resident("guard", ARENA + Vector2(20, 0))
	var unit := monster(ARENA)
	_attack(unit, [primary])
	check(unit.engage_defender(extra) and not extra.is_encounter_owner(unit), "Additional guard joins unilaterally")
	extra.position.x += 6
	await frames(3)
	check(not extra.is_in_collision() and primary.is_encounter_owner(unit), "Only the out-of-range participant leaves")
	unit.queue_free()
	primary.queue_free()
	extra.queue_free()
	await frames(3)
