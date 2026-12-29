# Godot --headless --path . --fixed-fps 60 --script tests/zombie_regeneration_validation.gd
extends "res://tests/zombie_expansion_validation.gd"

const MISSION = preload("res://scenes/village_simulation_map.tscn")
const REGEN := P.REGENERATION


func run() -> void:
	var profile := P.new(save_path)
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.build.virus = 1500
	buy(draft, P.FLESH, 4)
	var before: int = draft.build.virus
	draft.purchase(REGEN)
	check(draft.build.virus == before and not P.is_revealed(draft.build, REGEN), "Flesh IV blocks regeneration")
	buy(draft, P.FLESH, 5)
	buy(draft, P.MUSCLES, 5)
	buy(draft, P.TISSUES, 5)
	var old := draft.build.duplicate(true)
	old.revealed.remove_at(old.revealed.find(REGEN))
	var config := ConfigFile.new()
	config.set_value("zombies", "version", 3)
	config.set_value("zombies", "profile", old)
	config.save(save_path)
	profile = P.new(save_path)
	check(profile.state.virus == 638 and profile.state.paid == old.paid and P.is_revealed(profile.state, REGEN)
		and P.level(profile.state, REGEN) == 0, "Stage 1 profile retains wallet and purchases, revealing regeneration at zero")
	draft = profile.begin_edit()
	var costs := [30, 60, 100, 150, 210]
	for rank in range(6):
		if rank > 0:
			var cost: int = costs[rank - 1]
			before = draft.build.virus
			draft.build.virus = cost - 1
			draft.purchase(REGEN)
			check(draft.build.virus == cost - 1 and P.level(draft.build, REGEN) == rank - 1, "Insufficient Virus at rank %d" % rank)
			draft.build.virus = before
			draft.purchase(REGEN)
			check(draft.build.virus == before - cost and P.level(draft.build, REGEN) == rank, "Exact cost at rank %d" % rank)
		var runtime := BUILD.new(draft.build, 7.8, true)
		var unit := spawn_unit(runtime, "", root)
		unit.max_health = 200.0
		unit.current_health = 40.0
		step(unit, 300)
		check(unit.current_health == 40.0, "Five seconds without healing at rank %d" % rank)
		step(unit, 600)
		check(is_equal_approx(unit.current_health, 40.0 + rank * 2.0), "Ten seconds of fractional healing at rank %d" % rank)
		unit.free()
	draft.purchase(REGEN)
	draft.assign(REGEN, 0)
	check(draft.build.virus == 88 and P.level(draft.build, REGEN) == 5 and draft.build.slots == P.empty_slots(),
		"550 Virus, maximum rank and no active slot")
	check(profile.apply(draft) == OK and P.new(save_path).state == draft.build, "Regeneration and Stage 1 persist")
	draft = profile.begin_edit()
	draft.refund(P.FLESH)
	check(draft.build.virus == 703 and P.level(draft.build, REGEN) == 0 and P.level(draft.build, P.MUSCLES) == 5
		and P.level(draft.build, P.TISSUES) == 5, "Flesh IV refunds 550 plus 65 and preserves Stage 1")
	await check_mission(profile)
	draft = profile.begin_edit()
	draft.reset()
	check(profile.apply(draft) == OK and P.new(save_path).state.virus == 1500
		and BUILD.passive_bonuses(P.new(save_path).state, "").regeneration == 0.0, "Full reset refunds every rank and removes healing")
	DirAccess.remove_absolute(save_path)
	print("Zombie regeneration: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func spawn_unit(runtime: BUILD, form: String, parent: Node) -> Node2D:
	var unit := ZOMBIE.instantiate()
	runtime.prepare_zombie(unit, true, form)
	parent.add_child(unit)
	unit.set_physics_process(false)
	return unit


func step(unit: Node2D, frames: int) -> void:
	for index in frames:
		unit._physics_process(1.0 / 60.0)


func check_mission(profile: P) -> void:
	var mission := MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	mission.configure_progression(profile)
	root.add_child(mission)
	var runtime: BUILD = mission.mission_build
	for resident in mission.villagers:
		resident.set_physics_process(false)
	for index in 6:
		await physics_frame
	check(mission.developer_place(P.HOUND, Vector2(350, 1000)), "Developer placement in Mission 1")
	var placed: Node2D = mission._owned_zombies().back()
	placed.set_physics_process(false)
	check(is_equal_approx(placed.regeneration_rate, 0.005) and is_equal_approx(placed.attack_damage, 16.5)
		and is_equal_approx(placed.ranged_damage_reduction, 0.1), "Developer placement uses all three passives")
	placed.free()
	for form in ["", P.BRUTE, P.HOUND, P.CARRIER]:
		var unit := spawn_unit(runtime, form, mission)
		var maximum: float = P.BALANCE.ZOMBIES[form].health * 1.25
		unit.current_health = maximum * 0.1
		step(unit, 360)
		check(is_equal_approx(unit.current_health, maximum * 0.105), "Effective HP after Flesh V: " + form)
		step(unit, 4740)
		check(is_equal_approx(unit.current_health, maximum * 0.5), "80 seconds to cap from 10%: " + form)
		unit.free()
	var unit := spawn_unit(runtime, "", mission)
	unit.max_health = 200.0
	for hp in [40.0, 99.0, 100.0, 150.0, 200.0]:
		unit.current_health = hp
		step(unit, 3900)
		check(is_equal_approx(unit.current_health, maxf(100.0, hp)), "Threshold from %s HP" % hp)
	unit.current_health = 40.0
	step(unit, 390)
	unit.take_damage(5.0)
	step(unit, 330)
	check(unit.current_health == 36.0, "Damage discards partial healing and restarts the delay")
	step(unit, 30)
	check(unit.current_health == 37.0, "Healing resumes after a new delay")
	unit.current_health -= 1.0
	step(unit, 300)
	check(unit.current_health == 36.0, "Direct HP loss interrupts healing")
	unit.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[4])
	step(unit, 60)
	check(unit.current_health == 37.0, "Fortitude leaves healing unchanged")
	unit.issue_player_move_order(Vector2(350, 900))
	var destination: Vector2 = unit.target_position
	for index in 360:
		unit.global_position.x += 0.1
		unit._update_regeneration(1.0 / 60.0)
	check(unit.current_health == 37.0 and unit.has_player_order and unit.target_position == destination,
		"Movement interrupts healing without changing the order")
	unit.issue_player_area_hold_order()
	step(unit, 300)
	check(unit.current_health == 37.0, "Stopping starts a new five-second delay")
	step(unit, 60)
	check(unit.current_health == 38.0, "Stationary unit heals again")
	var enemy: Node2D = mission.villagers[0]
	enemy.global_position = unit.global_position + Vector2(12, 0)
	check(unit.engage_defender(enemy), "Mutual melee contact starts")
	enemy.encounter_attack_timer.stop()
	step(unit, 420)
	check(unit.current_health == 38.0 and unit.aggro_target == enemy, "Melee prevents healing while the attack cycle waits")
	enemy.leave_encounter(unit)
	enemy.begin_encounter(Color.GREEN, unit, true)
	enemy.encounter_attack_timer.stop()
	step(unit, 420)
	check(unit.current_health == 38.0, "One-way contact blocks healing between attacks")
	enemy.leave_encounter(unit)
	step(unit, 360)
	check(unit.current_health == 39.0, "Contact ends and healing resumes")
	unit.present_melee_execution(enemy.global_position)
	step(unit, 300)
	check(unit.current_health == 39.0, "An attack interrupts healing")
	var building: InteractiveBuilding = mission.buildings[0]
	building.set_physics_process(false)
	building.order_assault(unit)
	step(unit, 420)
	check(unit.current_health == 39.0, "Blocked assault prevents healing")
	building.cancel_assault(unit)
	unit.interior_building = building
	unit.building_task = building
	building.battle_active = true
	step(unit, 420)
	check(unit.current_health == 39.0, "Interior combat blocks healing without a visible target")
	building.battle_active = false
	step(unit, 360)
	check(unit.current_health == 40.0, "A stationary unit inside an inactive building heals")
	unit.take_damage(1000.0)
	step(unit, 420)
	check(unit.is_dead and unit.current_health == 0.0 and unit._regeneration_time == 0.0, "Dead units cannot heal")
	unit.free()
	await check_pause(mission, runtime)
	mission.queue_free()
	await process_frame


func check_pause(mission: Node2D, runtime: BUILD) -> void:
	var units: Array[Node2D] = []
	for index in 32:
		var unit := spawn_unit(runtime, "", mission)
		unit.global_position = Vector2(4100 + index * 30, 2100)
		unit.get_node("AggroArea").monitoring = false
		unit.current_health = 40.0
		unit.set_physics_process(true)
		units.append(unit)
	for index in 180:
		await physics_frame
	mission.toggle_tactical_pause()
	var rest: float = units[0]._regeneration_time
	for index in 60:
		await physics_frame
	check(paused and rest > 2.0 and rest < 4.0 and units.all(func(u): return u._regeneration_time == rest and u.current_health == 40.0),
		"Pause freezes 32 simultaneous delays")
	mission.toggle_tactical_pause()
	for index in 210:
		await physics_frame
	mission.toggle_tactical_pause()
	rest = units[0]._regeneration_time
	for index in 60:
		await physics_frame
	check(paused and units.all(func(u): return u._regeneration_time == rest and is_equal_approx(u.current_health, 41.125)),
		"Pause freezes fractional progress during healing")
	mission.toggle_tactical_pause()
	for index in 16:
		units[index].take_damage(1.0)
	units.pop_back().queue_free()
	var original_scale := Engine.time_scale
	Engine.time_scale = 0.5
	for index in 120:
		await physics_frame
	Engine.time_scale = original_scale
	check(units.slice(0, 16).all(func(u): return is_equal_approx(u.current_health, 40.125))
		and units.slice(16).all(func(u): return is_equal_approx(u.current_health, 42.25)),
		"16 interruptions, 15 continuing units and one removal at half simulation speed")
