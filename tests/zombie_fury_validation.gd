# Godot --headless --path . --fixed-fps 60 --script tests/zombie_fury_validation.gd
extends "res://tests/zombie_decay_validation.gd"

const FURY := P.FURY
const FULL := P.NODES[FURY].effects[4]


func run() -> void:
	root.size = Vector2i(1280, 720)
	var profile := P.new(save_path)
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.adjust_virus(3791 - draft.build.virus)
	buy(draft, P.HUNGER, 5)
	buy(draft, P.SPASM, 4)
	draft.purchase(FURY)
	draft.assign(FURY, 9)
	check(not P.is_revealed(draft.build, FURY) and P.level(draft.build, FURY) == 0
		and draft.build.virus == 3471 and draft.build.slots == P.empty_slots(), "Spasm IV blocks purchase and assignment")
	for id in P.NODES:
		if id != FURY:
			buy(draft, id, P.NODES[id].costs.size())
	draft.assign(P.HUNGER, 0)
	draft.assign(P.DECAY, 1)
	draft.assign(P.SPASM, 2)
	draft.build.revealed.remove_at(draft.build.revealed.find(FURY))
	check(profile.apply(draft) == OK, "Save v3 before Fury")
	profile = P.new(save_path)
	check(P.is_revealed(profile.state, FURY) and P.level(profile.state, FURY) == 0
		and profile.state.virus == 610 and profile.state.slots == draft.build.slots, "v3 opens Fury at zero and keeps wallet and slots")
	draft = profile.begin_edit()
	var unit := ZOMBIE.instantiate()
	root.add_child(unit)
	unit.set_physics_process(false)
	unit.attack_damage = 100.0
	unit.attack_interval = 1.0
	unit.max_health = 200.0
	for rank in range(1, 6):
		var before: int = draft.build.virus
		var cost: int = COSTS[rank - 1]
		draft.build.virus = cost - 1
		draft.purchase(FURY)
		check(P.level(draft.build, FURY) == rank - 1 and draft.build.virus == cost - 1, "Insufficient Virus at rank %d" % rank)
		draft.build.virus = before
		draft.purchase(FURY)
		check(draft.build.virus == before - cost and P.level(draft.build, FURY) == rank
			and draft.build.slots[0] == P.HUNGER and draft.build.slots[1] == P.DECAY, "Purchase at rank %d" % rank)
		draft.assign(FURY, rank + 3)
		check(draft.build.slots.count(FURY) == 1, "Unique assignment at rank %d" % rank)
		var runtime := BUILD.new(draft.build, 7.8, true)
		var effect: Dictionary = runtime.abilities[FURY].effect
		check(runtime.uses_for(FURY) == rank and is_equal_approx(runtime.radius_for(FURY), (3.5 + rank * 0.5) * 7.8)
			and effect.duration == 3 + rank, "Rank %d charges, radius and duration" % rank)
		unit.current_health = 200.0
		unit.apply_racial_effect(FURY, effect)
		var factor := 1.08 + 0.02 * rank
		check(is_equal_approx(unit.effective_attack_damage(), 100.0 * factor)
			and is_equal_approx(unit.effective_attack_interval(), 1.0 / factor)
			and unit.attack_damage == 100.0 and unit.movement_speed() == unit.move_speed, "Damage and frequency at rank %d" % rank)
		unit._physics_process(0.25)
		check(is_equal_approx(unit.current_health, 199.0), "Fractional expenditure at rank %d" % rank)
		unit._physics_process(effect.duration - 0.25 + 0.5)
		check(unit.fury_remaining == 0.0 and is_equal_approx(unit.current_health, 200.0 - 4.0 * effect.duration)
			and unit.effective_attack_damage() == 100.0 and unit.effective_attack_interval() == 1.0, "Capped final step and expiry at rank %d" % rank)
		check(profile.apply(draft) == OK and P.new(save_path).state == draft.build, "Reload rank %d and slot" % rank)
		draft = profile.begin_edit()
	draft.purchase(FURY)
	check(draft.build.virus == 60 and P.level(draft.build, FURY) == 5, "Max rank and exact 550 cost")
	draft.assign(FURY, 9)
	check(profile.apply(draft) == OK, "Save final loadout")
	var refund := profile.begin_edit()
	refund.refund(P.SPASM)
	check(refund.build.virus == 690 and P.level(refund.build, FURY) == 0 and refund.build.slots[9].is_empty()
		and refund.build.slots[1] == P.DECAY, "Cascade refunds 550 and Spasm V only")
	refund.reset()
	check(refund.build.virus == 3791 and refund.build.slots == P.empty_slots(), "Full refund and slot cleanup")
	check_interactions(unit, profile)
	unit.free()
	await check_fury_mission(profile)
	DirAccess.remove_absolute(save_path)
	print("Corpse Fury: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func check_interactions(unit: Node2D, profile: P) -> void:
	BUILD.apply_combat_passives(unit, BUILD.passive_bonuses(profile.state, ""))
	unit.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[4])
	unit.apply_racial_effect(P.SPASM, P.NODES[P.SPASM].effects[4])
	var speed: float = unit.movement_speed()
	unit.attack_cycle.track(unit, 1.0 / 1.23, 0.3, 0.2)
	var deadline: float = unit.attack_cycle.time_left
	unit.apply_racial_effect(FURY, FULL)
	check(is_equal_approx(unit.effective_attack_damage(), 128.0) and is_equal_approx(unit.effective_attack_interval(), 1.0 / 1.41)
		and unit.movement_speed() == speed and unit.attack_cycle.time_left == deadline
		and is_equal_approx(unit.attack_cycle.wait_time, 1.0 / 1.41), "Additive stacking preserves current swing")
	unit._expire_racial_effect(P.SPASM)
	check(is_equal_approx(unit.effective_attack_interval(), 1.0 / 1.18) and unit.attack_cycle.time_left == deadline,
		"Spasm expires first")
	unit.apply_racial_effect(P.SPASM, P.NODES[P.SPASM].effects[4])
	unit._expire_racial_effect(FURY)
	check(is_equal_approx(unit.effective_attack_interval(), 1.0 / 1.23) and unit.attack_cycle.time_left == deadline
		and is_equal_approx(unit.effective_attack_damage(), 110.0), "Fury expires first")
	unit.attack_cycle.interrupt()
	unit._expire_racial_effect(P.SPASM)
	unit.current_health = 80.0
	unit._physics_process(6.0)
	check(is_equal_approx(unit.current_health, 81.0), "Regeneration is active before Fury")
	unit.apply_racial_effect(FURY, FULL)
	unit.apply_racial_effect(P.DECAY, P.NODES[P.DECAY].effects[0])
	for frame in 180:
		unit._physics_process(1.0 / 60.0)
	check(is_equal_approx(unit.current_health, 69.0) and unit._regeneration_time == 0.0
		and unit.damage_reduction == 0.23 and unit.ranged_damage_reduction == 0.1, "Direct expenditure ignores both defenses and resets healing")
	unit.apply_racial_effect(FURY, FULL)
	check(unit.fury_remaining == 8.0 and is_equal_approx(unit.current_health, 69.0)
		and is_equal_approx(unit.effective_attack_damage(), 128.0) and not unit.racial_timers.has(FURY), "Refresh preserves spent HP without another timer")
	unit._physics_process(2.0)
	check(unit.decay_remaining == 0.0 and unit.fury_remaining == 6.0 and is_equal_approx(unit.current_health, 61.0), "Decay expires independently")
	unit.apply_racial_effect(P.DECAY, P.NODES[P.DECAY].effects[4])
	for frame in 360:
		unit._physics_process(1.0 / 60.0)
	check(unit.fury_remaining == 0.0 and is_equal_approx(unit.decay_remaining, 3.0) and is_equal_approx(unit.current_health, 37.0)
		and unit._regeneration_time < 0.00001, "Fury expires independently after eleven total seconds")
	unit._physics_process(5.0)
	check(is_equal_approx(unit.current_health, 37.0), "No healing during five seconds of rest")
	unit._physics_process(1.0)
	check(is_equal_approx(unit.current_health, 38.0), "First full healing second after final expenditure")


func check_fury_mission(profile: P) -> void:
	var mission := MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	mission.configure_progression(profile)
	root.add_child(mission)
	var runtime: BUILD = mission.mission_build
	var hud = mission.mission_hud
	for resident in mission.villagers:
		resident.set_physics_process(false)
	await process_frame
	var center: Vector2 = mission._screen_to_world(root.size * 0.5)
	var units: Array[Node2D] = []
	for form in ["", P.BRUTE, P.HOUND, P.CARRIER]:
		units.append(spawn_unit(mission, form, center + Vector2(0, units.size() * 10)))
	var ordinary := units[0]
	ordinary.issue_player_move_order(center + Vector2(400, 0))
	var destination: Vector2 = ordinary.target_position
	var edge := spawn_unit(mission, "", center + Vector2(46.8, 0))
	var outside := spawn_unit(mission, "", center + Vector2(46.9, 0))
	var dead := spawn_unit(mission, "", center)
	dead.take_damage(10000.0)
	var foreign := spawn_unit(mission, "", center)
	foreign.remove_from_group("player_units")
	var human: Node2D = mission.villagers[0]
	human.global_position = center
	var human_hp: float = human.current_health
	preload("res://scripts/game_settings.gd").apply_key("ability_slot_10", KEY_0)
	var hotkey := InputEventKey.new()
	hotkey.physical_keycode = KEY_0
	hotkey.keycode = KEY_0
	hotkey.pressed = true
	mission._handle_hunger_input(hotkey)
	check(runtime.targeting and runtime.active_ability == FURY and is_equal_approx(runtime.radius_for(FURY), 46.8)
		and "Возможна гибель" in hud._ability_hints[hud.ability_slots[9]].warnings[0], "Hotkey, radius and lethal warning")
	var mouse := InputEventMouseButton.new()
	mouse.pressed = true
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = hud.ability_slots[9].get_global_rect().get_center()
	mission._handle_hunger_input(mouse)
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mission._handle_hunger_input(mouse)
	runtime.confirm(center, false, mission)
	check(not runtime.targeting and runtime.uses_for(FURY) == 5, "Rejected and cancelled casts spend nothing")
	hud.ability_slots[9].pressed.emit()
	mission.toggle_tactical_pause()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = root.size * 0.5
	mission._handle_hunger_input(mouse)
	check(runtime.targeting and runtime.queued_abilities == [FURY] and hud.ability_uses[9].text == "4"
		and ordinary.fury_remaining == 0.0, "One reservation before resume")
	var late := spawn_unit(mission, "", center)
	if "--capture-fury" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_fury_target.png")
	mission.toggle_tactical_pause()
	check(edge.fury_remaining == 8.0 and late.fury_remaining == 8.0 and outside.fury_remaining == 0.0
		and dead.fury_remaining == 0.0 and foreign.fury_remaining == 0.0 and human.current_health == human_hp,
		"Execution snapshot and exclusions")
	foreign.free()
	for unit in units:
		var stats: Dictionary = P.BALANCE.ZOMBIES[unit.zombie_form]
		check(is_equal_approx(unit.effective_attack_damage(), stats.damage * 1.28)
			and is_equal_approx(unit.effective_attack_interval(), stats.interval / 1.18)
			and unit.effective_infection_chance() == unit.infection_chance, "All form modifiers: " + unit.zombie_form)
		unit._physics_process(0.5)
		check(is_equal_approx(unit.current_health, stats.health * 1.25 * 0.99), "Flesh V and fractional cost: " + unit.zombie_form)
	ordinary.global_position = center + Vector2(100, 0)
	outside.global_position = center
	check(ordinary.fury_remaining == 7.5 and outside.fury_remaining == 0.0 and ordinary.has_player_order
		and ordinary.target_position == destination, "Leaving, entering and orders")
	ordinary.global_position = center
	runtime.confirm(center, false, mission)
	check(ordinary.fury_remaining == 8.0 and outside.fury_remaining == 8.0 and runtime.uses_for(FURY) == 3
		and is_equal_approx(ordinary.current_health, 222.75), "Refresh and new recipient")
	mission.toggle_racial_targeting(P.DECAY)
	runtime.confirm(center, false, mission)
	mission.cancel_hunger_targeting()
	if "--capture-fury" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_fury_active.png")
	edge.current_health = 0.5
	edge._physics_process(0.25)
	check(edge.is_dead and edge.current_health == 0.0 and not edge.is_in_group("player_units")
		and edge.fury_remaining == 0.0 and edge.decay_remaining == 0.0 and edge.attack_cycle.is_stopped(),
		"Self-inflicted death clears effects and combat")
	mission.remove_child(late)
	var hp: float = late.current_health
	late._physics_process(1.0)
	check(late.current_health == hp and late.fury_remaining == 0.0, "Removal stops expenditure")
	late.free()
	var building: InteractiveBuilding = mission.buildings[0]
	var indoor := spawn_unit(mission, P.CARRIER, building.global_position)
	building._enter_monster(indoor)
	building.set_physics_process(false)
	mission.toggle_racial_targeting(FURY)
	runtime.confirm(indoor.global_position, false, mission)
	indoor.set_physics_process(true)
	await physics_frame
	mission.toggle_tactical_pause()
	hp = indoor.current_health
	var remaining: float = indoor.fury_remaining
	for frame in 30:
		await physics_frame
	check(remaining > 0.0 and indoor.fury_remaining == remaining and indoor.current_health == hp,
		"Pause freezes indoor health and time")
	mission.toggle_tactical_pause()
	Engine.time_scale = 0.5
	await physics_frame
	hp = indoor.current_health
	remaining = indoor.fury_remaining
	for frame in 60:
		await physics_frame
	Engine.time_scale = 1.0
	check(is_equal_approx(indoor.fury_remaining, remaining - 0.5) and is_equal_approx(indoor.current_health, hp - indoor.max_health * 0.01),
		"Indoor expenditure resumes at half speed")
	indoor.set_physics_process(false)
	indoor.current_health = 0.1
	indoor._physics_process(0.1)
	building._remove_unavailable(0.0)
	check(indoor.is_dead and indoor not in building.monsters and indoor not in building.departing,
		"Building releases a dead zombie")
	for index in 2:
		runtime.confirm(Vector2(-1000, -1000), false, mission)
	hud.refresh_metaprogression()
	mission.toggle_racial_targeting(FURY)
	check(not runtime.targeting and runtime.uses_for(FURY) == 0 and hud.ability_slots[9].disabled
		and hud.ability_uses[9].text == "0" and runtime.uses_for(P.DECAY) == 4, "Empty circle exhausts Fury only")
	check(runtime.virus_earned == 0 and profile.state.virus == 60 and mission.zombie_infection.charges == 3
		and mission.zombie_infection.recovery_progress == 0, "No rewards for expenditure or death")
	for index in 5:
		mission.zombie_infection.record_non_converting_kill()
	check(mission.zombie_infection.charges == 4 and runtime.uses_for(FURY) == 0
		and mission._make_ability_runtime(profile.state).uses_for(FURY) == 5, "Only a new attempt refills Fury")
	var audio = mission._audio
	if audio.has_recordings(audio.REGISTRY.FURY_CALL):
		check(audio.diagnostics().started.get(audio.REGISTRY.FURY_CALL, 0) > 0, "Spatial cast sound starts")
	var victim: Node2D = mission.villagers[2]
	var attacker := spawn_unit(mission, "", Vector2(410, 900))
	victim.global_position = Vector2(422, 900)
	attacker.infection_chance = 1.0
	attacker.apply_racial_effect(FURY, FULL)
	check(attacker.engage_defender(victim), "Fury user enters combat normally")
	attacker._on_encounter_attack_timer_timeout()
	check(victim.infection_source == victim.InfectionSource.ZOMBIE_COMBAT, "Fury preserves combat infection")
	mission.set_meta("resident_conversion_sprites", false)
	victim._complete_conversion()
	check(runtime.virus_earned == 1 and profile.state.virus == 61 and runtime.uses_for(FURY) == 0,
		"One Virus for conversion, no Fury recharge")
	attacker.queue_free()
	await process_frame
	await check_mass_fury(mission, runtime)
	mission.queue_free()
	await process_frame


func check_mass_fury(mission: Node2D, runtime: BUILD) -> void:
	var center := Vector2(4100, 2100)
	var units: Array[Node2D] = []
	for index in 256:
		var unit := spawn_unit(mission, "", center + Vector2(index % 16, index / 16))
		unit.building_task = mission.buildings[0]
		units.append(unit)
	runtime.active_ability = FURY
	runtime.restore_charges()
	runtime.targeting = true
	var started := Time.get_ticks_usec()
	runtime.confirm(center, false, mission)
	runtime.confirm(center, false, mission)
	var cast_us := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	for unit in units:
		unit._physics_process(1.0)
	var cost_us := Time.get_ticks_usec() - started
	check(units.all(func(u): return u.fury_remaining == 7.0 and is_equal_approx(u.current_health, 220.5)),
		"256 simultaneous recipients pay once after overlapping casts")
	for index in 32:
		units[index].current_health = 0.1
	started = Time.get_ticks_usec()
	for unit in units:
		unit._physics_process(7.0)
	var expiry_us := Time.get_ticks_usec() - started
	check(units.all(func(u): return u.fury_remaining == 0.0 and is_equal_approx(u.effective_attack_damage(), 23.1))
		and units.slice(0, 32).all(func(u): return u.is_dead and u.current_health == 0.0)
		and units.slice(32).all(func(u): return is_equal_approx(u.current_health, 189.0)), "Mass expiry and 32 deaths")
	print("Fury 256 units: two casts %d us, expenditure %d us, expiry with deaths %d us" % [cast_us, cost_us, expiry_us])
