extends SceneTree

const MISSION = preload("res://tests/fixtures/mission_one_with_zombies.tscn")
const LEGACY_ZOMBIE = preload("res://scenes/zombie.tscn")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const WEAPONS = preload("res://scripts/civilian_weapon_catalog.gd")
const ARENA := Vector2(350, 1000)
const STEP := 1.0 / 60.0
# Здоровье, ходьба, урон, интервал, заражение, боевое движение, погоня.
const ZOMBIES := {
	"zombie": [180.0, 52.2, 21.0, 1.4 * 1.15 / 0.9, 0.08, 44.37, 41.905],
	"brute": [360.0, 34.2, 42.0, 2.4 * 1.15 / 0.9, 0.02, 29.07, 27.455],
	"hound": [115.0, 97.2, 15.0, 1.15, 0.06, 82.62, 78.03],
	"carrier": [230.0, 43.2, 13.0, 1.5 * 1.15 / 0.9, 0.16, 36.72, 34.68],
}
const HUMANS := {
	"peasant": [75.0, 8.0, 1.4 * 1.15 / 0.9, 21.6, 45.9, 68.6375],
	"artisan": [90.0, 10.0, 1.4 * 1.15 / 0.9, 22.5, 45.9, 62.8575],
	"priest_guard": [180.0, 30.0, 1.0 * 1.15 / 0.9, 27.0, 57.375, 61.4125],
	"priest": [80.0, 0.0, 0.0, 19.8, 49.725, 61.4125],
}
const GUARD_VARIANTS := {
	&"shield": [140.0, 26.0, 1.1 * 1.15 / 0.9, 31.5, 61.2, 61.4125],
	&"sword": [155.0, 28.0, 1.1 * 1.15 / 0.9, 31.5, 61.2, 61.4125],
	&"spear": [130.0, 32.0, 1.4 * 1.15 / 0.9, 31.5, 57.375, 61.4125],
	&"crossbow": [100.0, 8.0, 1.6 * 1.15 / 0.9, 31.5, 65.025, 61.4125],
}

var mission: Node2D
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", label)
	else:
		failures += 1
		push_error(label)


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func run() -> void:
	mission = MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	root.add_child(mission)
	var map_variants := {}
	for resident in mission.villagers:
		resident.autonomous_movement_enabled = false
		human_profile(resident, resident.get_meta("village_role"))
		if resident.get_meta("village_role") == "guard":
			map_variants[resident.guard_variant] = true
	check(map_variants.size() == GUARD_VARIANTS.size(), "The starting guards cover all four variants")
	for unit in mission._owned_zombies():
		zombie_profile(unit, "zombie")
		unit.set_physics_process(false)
		unit.position = Vector2(235, 900)
	await frames(6)
	check(mission.total_residents == 44 and mission.zombie_infection.charges == 3, "Mission starts with 44 residents and three Infection charges")
	var legacy := LEGACY_ZOMBIE.instantiate()
	check(legacy.max_health == 120.0 and legacy.combat_movement_speed() == 100.0
		and legacy.running_speed() == 100.0 and legacy.attack_interval == 1.0,
		"The shared zombie scene retains legacy fixture defaults")
	legacy.free()

	for form in ZOMBIES:
		var unit := place_zombie(form)
		zombie_profile(unit, form)
		unit.queue_free()
		await frames(1)
	for role in ["peasant", "artisan", "guard", "priest_guard", "priest"]:
		var human := place_human(role, ARENA)
		human_profile(human, role)
		human.queue_free()
		await frames(1)
	mission._guard_variants.assign([&"crossbow"])
	var developer_crossbow := place_human("guard", ARENA)
	human_profile(developer_crossbow, "guard")
	developer_crossbow.queue_free()
	await frames(1)

	var squad := mission.get_node("LastStand/Reinforcements")
	var variants: Array[StringName] = [&"sword", &"spear", &"crossbow", &"shield"]
	var troops: Array[Node2D] = mission.spawn_reinforcement_wave(variants,
		[Vector2(235, 810), Vector2(235, 840), Vector2(235, 870), Vector2(235, 780)], squad)
	for i in troops.size():
		troops[i].set_physics_process(false)
		check(troops[i].get_meta("village_role") == "guard" and troops[i].guard_variant == variants[i],
			"Reinforcement is a guard of variant " + str(variants[i]))
		human_profile(troops[i], "guard")
	check(is_equal_approx(troops[3].guard_pursuit_limit(100.0), 80.0)
		and troops[0].guard_pursuit_limit(100.0) == 100.0 and troops[1].guard_support_priority() > 0.0,
		"Shield guards hold closer and spear guards prioritize supporting allies")
	var march_start := Vector2(235, 810)
	squad.waypoint = march_start
	squad.path = PackedVector2Array([march_start + Vector2(100, 0)])
	squad._advance_waypoint(0.5)
	check(is_equal_approx(squad.march_speed, 38.7) and squad.waypoint.is_equal_approx(march_start + Vector2(19.35, 0)),
		"Reinforcement formation waypoint advances at 38.7 world units per second")
	squad.path.clear()
	check(is_equal_approx(troops[0].guard_ai.movement_speed(), 72.0), "Reinforcement march uses the adjusted march catch-up speed")
	squad.mode = squad.Mode.COMBAT
	check(is_equal_approx(troops[0].guard_ai.movement_speed(), 61.2), "Reinforcement switches to the lower speed in combat")
	troops[0].guard_ai.set_state(troops[0].guard_ai.State.RETREAT)
	check(is_equal_approx(troops[0].guard_ai.movement_speed(), 57.8), "Running guard retreat uses 85% of its v0.3 speed")
	troops[0].guard_ai.set_state(troops[0].guard_ai.State.COMBAT)
	squad.mode = squad.Mode.MARCH

	await arming_and_priest()
	await movement()
	await zombie_movement_orders()
	for role in ["peasant", "artisan", "guard", "priest_guard"]:
		await duel("zombie", place_human(role, ARENA), role)
	for role in ["peasant", "artisan"]:
		var fighter := place_human(role, ARENA)
		choose_torch(fighter)
		fighter.escort.arm_from(WEAPONS.Source.RECRUITMENT)
		await duel("zombie", fighter, "armed " + role)
	await duel("zombie", place_human("guard", ARENA), "guard versus two zombies", 2)
	await duel("carrier", place_human("peasant", ARENA), "peasant")
	await brute_splash()
	for i in 2:
		await duel("zombie", troops[i], str(variants[i]))
	await crossbow_shot(troops[2])
	mission.queue_free()
	await frames(2)
	print("Unit balance v0.4: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func place_human(role: String, point: Vector2) -> Node2D:
	check(mission.developer_place(role, point), "Developer places " + role)
	var human: Node2D = mission.villagers.back()
	human.set_physics_process(false)
	human.threat_detection.detection_enabled = false
	return human


func place_zombie(role: String, point := ARENA + Vector2(-16, 0)) -> Node2D:
	check(mission.developer_place(role, point), "Developer places " + role)
	var zombie: Node2D = mission._owned_zombies().back()
	zombie.set_physics_process(false)
	return zombie


func _matches(stats: Array, expected: Array) -> bool:
	if stats.size() != expected.size():
		return false
	for i in stats.size():
		if not is_equal_approx(stats[i], expected[i]):
			return false
	return true


func zombie_profile(zombie: Node2D, role: String) -> void:
	var stats := [zombie.max_health, zombie.move_speed, zombie.attack_damage, zombie.attack_interval, zombie.infection_chance,
		zombie.combat_movement_speed(), zombie.running_speed()]
	check(_matches(stats, ZOMBIES[role]) and zombie.current_health == zombie.max_health and zombie.movement_speed() == zombie.move_speed
		and is_equal_approx(zombie.get_node("EncounterAttackTimer").wait_time, zombie.attack_interval), "Zombie profile and initialization: " + role)


func human_profile(actor: Node2D, role: String) -> void:
	var controller = actor.guard_ai if actor.guard_ai != null else actor.priest_guard
	var tactical: float = controller.tactical_speed if controller != null else actor.escort.movement_speed
	var stats := [actor.max_health, actor.attack_damage, actor.attack_interval, actor.move_speed]
	var expected: Array = GUARD_VARIANTS[actor.guard_variant] if role == "guard" else HUMANS[role]
	check(_matches(stats, expected.slice(0, 4)) and actor.current_health == actor.max_health
		and is_equal_approx(tactical, expected[4]) and is_equal_approx(actor.threat_reaction.fleeing_speed, expected[5])
		and is_equal_approx(actor.navigation_agent.max_speed, actor.move_speed)
		and (role == "priest" or is_equal_approx(actor.encounter_attack_timer.wait_time, actor.attack_interval)),
		"Human profile and initialization: " + str(actor.name))
	if role == "priest_guard":
		check(is_equal_approx(actor.priest_guard.exposure_pursuit_speed, 75.8625), "Personal guard exposure pursuit uses 75.8625")
	if role == "guard":
		var crossbow: bool = actor.guard_variant == &"crossbow"
		var visual := actor.get_node_or_null("CrossbowVisual" if crossbow else "GuardVisual")
		check(actor.defense_ranged_weapon == crossbow
			and visual != null and (crossbow or visual.appearance == actor.guard_variant),
			"Equipment drives both attacks and visuals: " + str(actor.guard_variant))
		if crossbow:
			check(actor.defense_ranged_damage == 40.0 and is_equal_approx(actor.defense_ranged_interval, 2.8 * 1.15 / 0.9)
				and actor.defense_weapon_range == 200.0 and actor.defense_projectile_speed == 280.0
				and actor.unit_vision.radius == 250.0 and not actor.unit_vision.panoramic
				and actor.guard_ai.crossbow != null, "Crossbow has separate ranged profile and directional vision")


func choose_torch(actor: Node2D) -> void:
	var random := RandomNumberGenerator.new()
	for value in range(1000):
		random.seed = value
		if actor.escort.catalog.choose(actor.escort.role(), random) == &"torch":
			actor.escort.weapon_rng.seed = value
			return


func arming_and_priest() -> void:
	var formation = mission.get_node("VillageDefense").organized
	var alert = formation.service.alert
	alert.set_debug_level(alert.Level.ALARM)
	var peasant := place_human("peasant", ARENA)
	var guard := place_human("guard", ARENA + Vector2(20, 0))
	peasant.current_health = 29.0
	choose_torch(peasant)
	check(peasant.escort.invite(guard.guard_ai, false, true), "Eyewitness recruitment succeeds")
	check(peasant.escort.armed and peasant.attack_damage == 15.0 and is_equal_approx(peasant.attack_interval, 1.2 * 1.15 / 0.9)
		and is_equal_approx(peasant.encounter_attack_timer.wait_time, 1.2 * 1.15 / 0.9) and peasant.current_health == 29.0
		and peasant.max_health == 75.0 and peasant.escort.leader == guard.guard_ai, "Recruitment arms without healing")
	check(is_equal_approx(guard.guard_ai.movement_speed(), 41.31), "Guard escort still limits movement to the follower's pace")
	var weapon: StringName = peasant.escort.weapon
	peasant.escort.arm_from(WEAPONS.Source.CHURCH)
	check(peasant.escort.weapon == weapon and peasant.attack_damage == 15.0, "Arming twice keeps the weapon and fixed combat profile")
	peasant.queue_free()
	guard.queue_free()

	alert.set_debug_level(alert.Level.ORGANIZED_DEFENSE)
	var craftsman := place_human("artisan", ARENA)
	var zombie := place_zombie("zombie")
	craftsman.global_position = formation.center
	craftsman.current_health = 43.0
	choose_torch(craftsman)
	craftsman.infection_source = craftsman.InfectionSource.ZOMBIE_COMBAT
	check(craftsman.begin_encounter(Color.GREEN, zombie), "Craftsman is already in an encounter on arrival")
	craftsman.encounter_attack_timer.start(0.8)
	craftsman.encounter_attack_timer.wait_time = 1.4 * 1.15 / 0.9
	formation.check_arrival(craftsman)
	check(formation.arrived(craftsman) and craftsman.escort.armed and craftsman.attack_damage == 18.0
		and is_equal_approx(craftsman.attack_interval, 1.3 * 1.15 / 0.9)
		and is_equal_approx(craftsman.encounter_attack_timer.wait_time, 1.3 * 1.15 / 0.9)
		and is_equal_approx(craftsman.encounter_attack_timer.time_left, 0.8)
		and craftsman.current_health == 43.0 and craftsman.max_health == 90.0 and craftsman.is_in_collision()
		and craftsman.infection_source == craftsman.InfectionSource.ZOMBIE_COMBAT,
		"Church arrival arms in combat and preserves the active attack deadline and resident state")
	craftsman.queue_free()
	alert.set_debug_level(alert.Level.NORMAL)
	var priest: Node2D = mission.get_node("Villagers/Priest30")
	check(priest.begin_encounter(Color.GREEN, zombie) and priest.encounter_attack_timer.is_stopped()
		and priest._encounter_attack_target() == null, "Priest never starts a counterattack")
	priest.leave_encounter(zombie)
	zombie.queue_free()
	await frames(2)


func movement() -> void:
	for role in ["peasant", "artisan"]:
		var human := place_human(role, ARENA)
		var goal := ARENA + Vector2(240, 0)
		human._set_peaceful_destination(goal)
		human.autonomous_movement_enabled = true
		human.set_physics_process(true)
		await frames(22)
		check(human.global_position.x > ARENA.x + 4.0 and is_equal_approx(human.navigation_agent.max_speed, HUMANS[role][3]),
			"Peaceful route uses approved speed: " + role)
		check(human.escort.move_to(goal, STEP) == human.NavigationResult.MOVING
			and is_equal_approx(human.navigation_agent.max_speed, 45.9), "Alarm escort route uses 45.9: " + role)
		human.set_physics_process(false)
		var targets: Array[Node2D] = [human]
		for form in ZOMBIES:
			# Leave enough room to measure ground speed before the Runner can pounce.
			var zombie := place_zombie(form, ARENA + Vector2(-84, 0))
			human.global_position = ARENA
			human._set_peaceful_destination(goal)
			zombie.get_node("AggroArea").monitoring = false
			zombie.issue_player_attack_order(targets)
			zombie.set_physics_process(true)
			var start := zombie.global_position
			var starting_gap := human.global_position.distance_to(zombie.global_position)
			for i in 32:
				human._advance_navigation(goal, human.threat_reaction.fleeing_speed, STEP)
				await physics_frame
			var gap := human.global_position.distance_to(zombie.global_position)
			check(gap < starting_gap - 3.0 if form == "hound" else gap > starting_gap + 3.0,
				"Clear straight routes at fleeing and chase speeds: %s / %s (gap %.1f → %.1f)" % [role, form, starting_gap, gap])
			var expected_travel: float = ZOMBIES[form][6] * 32 * STEP
			var travel := zombie.global_position.x - start.x
			check(absf(travel - expected_travel) < 0.2,
				"Pursuit uses running speed: %s (%.2f / %.2f)" % [form, travel, expected_travel])
			zombie.queue_free()
			await frames(2)
		human.queue_free()
		await frames(2)
	check(is_equal_approx(ZOMBIES["hound"][6] / HUMANS["peasant"][5] - 1.0, 0.136842105), "Runner pursuit speed exceeds the peasant's by about 13.7%")


func _attack(zombie: Node2D, human: Node2D) -> void:
	# Override the move/hold order inherited on placement before testing reciprocal hits.
	var targets: Array[Node2D] = [human]
	zombie.issue_player_attack_order(targets)


func zombie_movement_orders() -> void:
	var human := place_human("peasant", ARENA - Vector2(16, 0))
	var zombie := place_zombie("zombie", ARENA)
	zombie.get_node("AggroArea").monitoring = false
	var goal := ARENA + Vector2(200, 0)
	zombie.issue_player_area_move_order(goal)
	zombie.set_physics_process(true)
	await frames(8)
	check(is_equal_approx(zombie.velocity.length(), 52.2), "Zombie's out-of-combat move order uses its ordinary speed")
	human.global_position = zombie.global_position - Vector2(16, 0)
	_attack(zombie, human)
	check(human.is_encounter_owner(zombie) and not zombie.attack_cycle.is_stopped(), "Zombie enters melee before retreating")
	zombie.issue_player_area_move_order(goal)
	await frames(8)
	check(is_equal_approx(zombie.velocity.length(), 41.905), "Zombie retreats at running speed")
	zombie.issue_player_area_move_order(zombie.global_position + Vector2(20, 0))
	await frames(8)
	check(is_equal_approx(zombie.velocity.length(), 41.905), "Changing destination during retreat keeps running speed")
	await frames(30)
	check(zombie.last_move_reached, "Zombie reaches its retreat destination")
	zombie.issue_player_area_move_order(goal)
	await frames(8)
	check(is_equal_approx(zombie.velocity.length(), 52.2), "Next move outside combat restores ordinary speed")
	var building: Node = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home1")]
	zombie.global_position = building.shelter_approach()
	zombie.issue_player_building_order(building)
	check(zombie.is_assaulting_building(), "Zombie is assigned to an exterior assault")
	var units: Array[Node] = [zombie]
	mission.horde_commands.issue_move(goal, 48.0, units)
	check(zombie.building_task == null and zombie.follows_horde_order and zombie._uses_combat_navigation_speed(),
		"Global move away from an exterior assault uses combat speed")
	human.queue_free()
	zombie.queue_free()
	await frames(2)


func duel(form: String, human: Node2D, label: String, count := 1) -> void:
	human.global_position = ARENA
	var attackers: Array[Node2D] = []
	for i in count:
		var offset := Vector2(-16, 0) if i == 0 else Vector2(16, 0)
		var zombie := place_zombie(form, ARENA + offset)
		# Isolate melee damage and timing from the independent infection roll.
		zombie.infection_chance = 0.0
		attackers.append(zombie)
	await frames(2)
	for zombie in attackers:
		_attack(zombie, human)
		check(human.is_encounter_owner(zombie) and not zombie.attack_cycle.is_stopped(), "Standard melee contact: " + label)
	var zombie_hp: float = attackers[0].current_health
	var human_hp: float = human.current_health
	# Sample the first exchange after both preparations and before either second hit.
	await frames(40)
	check(is_equal_approx(human_hp - human.current_health, attackers[0].attack_damage * count)
		and is_equal_approx(zombie_hp - attackers[0].current_health, human.attack_damage),
		"First reciprocal cycle %s versus %s: resident −%.1f HP, zombie −%.1f HP" % [
			form, label, human_hp - human.current_health, zombie_hp - attackers[0].current_health])
	for zombie in attackers:
		human.leave_encounter(zombie)
		zombie.queue_free()
	human.queue_free()
	await frames(2)


func brute_splash() -> void:
	var primary := place_human("guard", Vector2(422, 900))
	var secondary := place_human("artisan", Vector2(422, 910))
	primary.global_position = Vector2(422, 900)
	secondary.global_position = Vector2(422, 910)
	secondary.autonomous_movement_enabled = false
	choose_torch(secondary)
	secondary.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	var brute := place_zombie("brute", Vector2(410, 900))
	brute.global_position = Vector2(410, 900)
	brute.infection_chance = 0.0
	await frames(2)
	_attack(brute, primary)
	check(primary.is_encounter_owner(brute), "Brute engages grouped armed defenders")
	await frames(40)
	var primary_damage: float = primary.max_health - primary.current_health
	var splash_damage: float = secondary.max_health - secondary.current_health
	check(is_equal_approx(primary_damage, 42.0) and is_equal_approx(splash_damage, 16.8),
		"Brute first attack cycle: primary −%.1f HP, secondary −%.1f HP" % [primary_damage, splash_damage])
	primary.leave_encounter(brute)
	primary.queue_free()
	secondary.queue_free()
	brute.queue_free()
	await frames(2)


func crossbow_shot(guard: Node2D) -> void:
	guard.global_position = ARENA
	var zombie := place_zombie("zombie", ARENA + Vector2(-62, 0))
	guard.unit_vision.face(Vector2.LEFT)
	guard.guard_ai.engage_target(zombie, STEP, ARENA, INF)
	check(is_equal_approx(guard.ranged_ready_at - guard.defense.elapsed, 2.8 * 1.15 / 0.9),
		"Crossbow guard schedules the next bolt after about 3.58 s")
	await frames(25)
	check(zombie.current_health == 140.0, "Crossbow bolt deals 40 damage on contact")
	zombie.queue_free()
