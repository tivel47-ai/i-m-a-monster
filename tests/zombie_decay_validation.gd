# Godot --headless --path . --fixed-fps 60 --script tests/zombie_decay_validation.gd
extends "res://tests/zombie_expansion_validation.gd"

const MISSION = preload("res://scenes/village_simulation_map.tscn")
const DECAY := P.DECAY
const COSTS := [30, 60, 100, 150, 210]


func run() -> void:
	root.size = Vector2i(1280, 720)
	var profile := P.new(save_path)
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.adjust_virus(868 - draft.build.virus)
	buy(draft, P.FLESH, 1)
	buy(draft, P.SALIVA, 4)
	draft.purchase(DECAY)
	draft.assign(DECAY, 9)
	check(not P.is_revealed(draft.build, DECAY) and P.level(draft.build, DECAY) == 0
		and draft.build.virus == 740 and draft.build.slots == P.empty_slots(), "Saliva IV blocks purchase and assignment")
	buy(draft, P.SALIVA, 5)
	buy(draft, P.HUNGER, 1)
	buy(draft, P.CARRIER, 1)
	draft.assign(P.HUNGER, 0)
	draft.build.revealed.remove_at(draft.build.revealed.find(DECAY))
	check(profile.apply(draft) == OK, "Save an old v3 profile without Decay")
	profile = P.new(save_path)
	check(P.is_revealed(profile.state, DECAY) and P.level(profile.state, DECAY) == 0
		and profile.state.virus == 610 and profile.state.slots[0] == P.HUNGER, "Existing v3 reveals Decay without changing wallet or build")
	draft = profile.begin_edit()
	var unit := ZOMBIE.instantiate()
	root.add_child(unit)
	unit.set_physics_process(false)
	for rank in range(1, 6):
		var before: int = draft.build.virus
		var cost: int = COSTS[rank - 1]
		draft.build.virus = cost - 1
		draft.purchase(DECAY)
		check(P.level(draft.build, DECAY) == rank - 1 and draft.build.virus == cost - 1, "Insufficient Virus at rank %d" % rank)
		draft.build.virus = before
		draft.purchase(DECAY)
		check(P.level(draft.build, DECAY) == rank and draft.build.virus == before - cost
			and draft.build.slots[0] == P.HUNGER, "Price and existing assignment at rank %d" % rank)
		draft.assign(DECAY, rank - 1 if rank > 1 else 9)
		check(draft.build.slots.count(DECAY) == 1, "Only one assignment at rank %d" % rank)
		var runtime := BUILD.new(draft.build, 7.8, true)
		var effect: Dictionary = runtime.abilities[DECAY].effect
		check(runtime.uses_for(DECAY) == rank and is_equal_approx(runtime.radius_for(DECAY), (3.5 + rank * 0.5) * 7.8)
			and effect.duration == 4 + rank, "Charges, radius and duration at rank %d" % rank)
		unit.infection_chance = 0.1
		unit.apply_racial_effect(DECAY, effect)
		check(is_equal_approx(unit.effective_infection_chance(), 0.12 + rank * 0.01)
			and unit.infection_chance == 0.1, "Illustrative 10 percent baseline at rank %d" % rank)
		unit._physics_process(effect.duration - 0.01)
		check(unit.decay_remaining > 0.0, "Still active just before expiry at rank %d" % rank)
		unit._physics_process(0.01)
		check(unit.decay_remaining == 0.0 and unit.effective_infection_chance() == 0.1, "Expiry at rank %d" % rank)
		check(profile.apply(draft) == OK and P.new(save_path).state == draft.build, "Reload rank %d and slot" % rank)
		draft = profile.begin_edit()
	draft.purchase(DECAY)
	check(draft.build.virus == 60 and P.level(draft.build, DECAY) == 5, "Max rank blocks purchase after spending exactly 550")
	unit.apply_racial_effect(DECAY, P.NODES[DECAY].effects[4])
	unit.infection_chance = 0.99
	check(unit.effective_infection_chance() == 1.0, "Upper probability limit")
	unit.infection_chance = -1.0
	check(unit.effective_infection_chance() == 0.0, "Lower probability limit")
	unit.free()
	draft.assign(DECAY, 9)
	check(profile.apply(draft) == OK, "Save slot ten")
	var refund := profile.begin_edit()
	refund.refund(P.SALIVA)
	check(refund.build.virus == 690 and P.level(refund.build, DECAY) == 0 and refund.build.slots[9].is_empty()
		and refund.build.slots[0] == P.HUNGER and P.level(refund.build, P.CARRIER) == 1, "Cascade refunds 550 plus 80 and clears only Decay")
	refund.reset()
	check(refund.build.virus == 868 and refund.build.slots == P.empty_slots(), "Full refund and slot cleanup")
	await check_mission(profile)
	DirAccess.remove_absolute(save_path)
	print("Call of Decay: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func spawn_unit(mission: Node2D, form: String, point: Vector2) -> Node2D:
	var unit := ZOMBIE.instantiate()
	mission.mission_build.prepare_zombie(unit, true, form)
	unit.position = point
	mission.add_child(unit)
	unit.set_physics_process(false)
	return unit


func check_mission(profile: P) -> void:
	var mission := MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	mission.configure_progression(profile)
	root.add_child(mission)
	var runtime: BUILD = mission.mission_build
	var hud = mission.mission_hud
	for resident in mission.villagers:
		resident.set_physics_process(false)
	for building in mission.buildings:
		building.set_physics_process(false)
	await process_frame
	var center: Vector2 = mission._screen_to_world(root.size * 0.5)
	var units: Array[Node2D] = []
	for form in ["", P.BRUTE, P.HOUND, P.CARRIER]:
		units.append(spawn_unit(mission, form, center + Vector2(0, units.size() * 10)))
	var ordinary := units[0]
	ordinary.issue_player_move_order(center + Vector2(400, 0))
	var destination: Vector2 = ordinary.target_position
	var edge := spawn_unit(mission, "", center + Vector2(runtime.radius_for(DECAY), 0))
	var outside := spawn_unit(mission, "", center + Vector2(runtime.radius_for(DECAY) + 0.1, 0))
	var dead := spawn_unit(mission, "", center)
	dead.take_damage(10000.0)
	var removed := spawn_unit(mission, "", center)
	var human: Node2D = mission.villagers[0]
	human.global_position = center
	var old_state: int = human.infection_state
	var foreign := spawn_unit(mission, "", center)
	foreign.remove_from_group("player_units")
	var unrelated := Node2D.new()
	mission.add_child(unrelated)
	unrelated.global_position = center
	unrelated.add_to_group("player_units")
	preload("res://scripts/game_settings.gd").apply_key("ability_slot_10", KEY_0)
	var hotkey := InputEventKey.new()
	hotkey.physical_keycode = KEY_0
	hotkey.keycode = KEY_0
	hotkey.pressed = true
	mission._handle_hunger_input(hotkey)
	check(runtime.targeting and runtime.active_ability == DECAY and is_equal_approx(runtime.radius_for(DECAY), 46.8),
		"Slot ten hotkey and actual W")
	var mouse := InputEventMouseButton.new()
	mouse.pressed = true
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = hud.ability_slots[9].get_global_rect().get_center()
	mission._handle_hunger_input(mouse)
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mission._handle_hunger_input(mouse)
	runtime.confirm(center, false, mission)
	check(not runtime.targeting and runtime.uses_for(DECAY) == 5, "UI click, right click and unconfirmed activation spend nothing")
	hud.ability_slots[9].pressed.emit()
	mission.toggle_tactical_pause()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = root.size * 0.5
	mission._handle_hunger_input(mouse)
	check(runtime.targeting and runtime.queued_abilities == [DECAY] and hud.ability_uses[9].text == "4"
		and ordinary.decay_remaining == 0.0, "Paused confirmation reserves one and keeps targeting")
	var late := spawn_unit(mission, "", center)
	if "--capture-decay" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_decay_target.png")
	removed.queue_free()
	mission.toggle_tactical_pause()
	check(late.decay_remaining == 9.0 and edge.decay_remaining == 9.0 and outside.decay_remaining == 0.0
		and dead.decay_remaining == 0.0 and removed.decay_remaining == 0.0 and foreign.decay_remaining == 0.0
		and human.infection_state == old_state, "Execution snapshot includes boundary and excludes invalid targets (%s, %s, %s, %s)" % [
			center, edge.global_position, edge.decay_remaining, late.decay_remaining])
	unrelated.free()
	foreign.free()
	check(runtime.virus_earned == 0 and profile.state.virus == 60 and mission.zombie_infection.charges == 3,
		"Cast gives no Virus or primary charges")
	for index in units.size():
		var chance: float = [0.20, 0.09, 0.18, 0.28][index]
		check(is_equal_approx(units[index].effective_infection_chance(), chance), "All forms with Saliva V and Decay V: %d" % index)
	if "--capture-decay" in OS.get_cmdline_user_args():
		mission.cancel_hunger_targeting()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_decay_active.png")
		mission.toggle_racial_targeting(DECAY)
	ordinary.global_position = center + Vector2(100, 0)
	outside.global_position = center
	ordinary._physics_process(1.0)
	check(ordinary.decay_remaining == 8.0 and outside.decay_remaining == 0.0 and ordinary.has_player_order
		and ordinary.target_position == destination, "Leaving, entering and orders")
	ordinary.global_position = center
	runtime.confirm(center, false, mission)
	check(ordinary.decay_remaining == 9.0 and is_equal_approx(ordinary.effective_infection_chance(), 0.20)
		and outside.decay_remaining == 9.0 and runtime.uses_for(DECAY) == 3, "Refresh without stacking and new target")
	edge.take_damage(10000.0)
	check(edge.decay_remaining == 0.0 and is_equal_approx(edge.effective_infection_chance(), 0.13), "Death clears Decay")
	mission.remove_child(late)
	check(late.decay_remaining == 0.0, "Removal clears Decay")
	late.free()
	var building: InteractiveBuilding = mission.buildings[0]
	var indoor := spawn_unit(mission, P.CARRIER, building.global_position)
	building._enter_monster(indoor)
	building.set_physics_process(false)
	runtime.confirm(indoor.global_position, false, mission)
	check(indoor.decay_remaining == 9.0, "Inside a building")
	indoor.set_physics_process(true)
	await physics_frame
	mission.toggle_tactical_pause()
	var remaining: float = indoor.decay_remaining
	for frame in 30:
		await physics_frame
	check(indoor.decay_remaining == remaining, "Tactical pause freezes active duration")
	mission.toggle_tactical_pause()
	Engine.time_scale = 0.5
	await physics_frame
	remaining = indoor.decay_remaining
	for frame in 60:
		await physics_frame
	Engine.time_scale = 1.0
	check(is_equal_approx(indoor.decay_remaining, remaining - 0.5), "Resumed gameplay respects half speed (%s to %s)" % [remaining, indoor.decay_remaining])
	indoor.set_physics_process(false)
	indoor._physics_process(9.0)
	check(is_equal_approx(indoor.effective_infection_chance(), 0.21), "Indoor expiry preserves Saliva")
	ordinary.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[0])
	ordinary._physics_process(9.0)
	check(is_equal_approx(ordinary.effective_infection_chance(), 0.13) and ordinary.damage_reduction == 0.15
		and ordinary.has_player_order, "Expiry preserves permanent and temporary modifiers and orders")
	for index in 2:
		runtime.confirm(Vector2(-1000, -1000), false, mission)
	hud.refresh_metaprogression()
	mission.toggle_racial_targeting(DECAY)
	for index in 5:
		mission.zombie_infection.record_non_converting_kill()
	check(not runtime.targeting and runtime.uses_for(DECAY) == 0 and hud.ability_slots[9].disabled
		and hud.ability_uses[9].text == "0" and mission.zombie_infection.charges == 4
		and runtime.uses_for(P.HUNGER) == 1, "Empty circles exhaust Decay only, primary recharges independently")
	check(mission._make_ability_runtime(profile.state).uses_for(DECAY) == 5, "New attempt restores stock")
	var audio = mission._audio
	if audio.has_recordings(audio.REGISTRY.DECAY_CALL):
		check(audio.diagnostics().started.get(audio.REGISTRY.DECAY_CALL, 0) > 0, "Cast plays the positional voice")
	for unit in units:
		unit.free()
	outside.free()
	await check_combat(mission, runtime, profile)
	runtime.build.slots[9] = ""
	runtime.abilities.erase(DECAY)
	check(mission.developer_add_ability("zombie", DECAY) and runtime.uses_for(DECAY) == 5
		and not mission.developer_add_ability("zombie", DECAY), "Developer catalog equips the learned rank once")
	await check_horde(mission, runtime)
	mission.queue_free()
	await process_frame


func check_combat(mission: Node2D, runtime: BUILD, profile: P) -> void:
	var actors: Array = mission.villagers.filter(func(actor): return actor.is_alive() and actor.get_meta("village_role", "") == "peasant")
	var primary: Node2D = actors[2]
	var secondary: Node2D = actors[0]
	var third: Node2D = actors[1]
	var origin := Vector2(410, 900)
	var unit := spawn_unit(mission, "", origin)
	var brute := spawn_unit(mission, P.BRUTE, origin)
	for attacker in [unit, brute]:
		attacker.infection_chance = 0.94
		attacker.apply_racial_effect(DECAY, P.NODES[DECAY].effects[4])
	primary.global_position = origin + Vector2(12, 0)
	secondary.global_position = origin + Vector2(12, 0)
	third.global_position = origin + Vector2(12, 10)
	check(unit.engage_defender(primary), "Ordinary zombie enters melee")
	unit._on_encounter_attack_timer_timeout()
	check(primary.infection_source == primary.InfectionSource.ZOMBIE_COMBAT, "Decay raises melee chance to 100 percent")
	primary.leave_encounter(unit)
	unit.free()
	check(secondary.begin_encounter(Color.GREEN, brute), "Brute enters melee")
	brute._brute_hit(secondary)
	check(secondary.infection_source == secondary.InfectionSource.ZOMBIE_COMBAT
		and third.infection_source == third.InfectionSource.ZOMBIE_COMBAT, "Decay applies to both primary and splash hits (%s, %s)" % [
			secondary.infection_source, third.infection_source])
	check(mission.zombie_infection.charges == 4 and runtime.uses_for(DECAY) == 0, "Infection does not recharge either ability")
	mission.set_meta("resident_conversion_sprites", false)
	primary._complete_conversion()
	check(runtime.virus_earned == 1 and profile.state.virus == 61 and runtime.uses_for(DECAY) == 0,
		"One combat conversion grants exactly one Virus and no Decay charge")
	secondary.leave_encounter(brute)
	brute.free()
	await process_frame


func check_horde(mission: Node2D, runtime: BUILD) -> void:
	var center := Vector2(4100, 2100)
	var units: Array[Node2D] = []
	for index in 256:
		var unit := spawn_unit(mission, "", center + Vector2(index % 16, index / 16))
		unit.building_task = mission.buildings[0]
		units.append(unit)
	runtime.active_ability = DECAY
	runtime.restore_charges()
	runtime.targeting = true
	var started := Time.get_ticks_usec()
	runtime.confirm(center, false, mission)
	runtime.confirm(center, false, mission)
	var cast_us := Time.get_ticks_usec() - started
	check(units.all(func(u): return u.decay_remaining == 9.0 and is_equal_approx(u.effective_infection_chance(), 0.20))
		and units.all(func(u): return not u.racial_timers.has(DECAY)), "256 simultaneous targets and overlapping casts without Timer nodes")
	for index in 32:
		units[index].take_damage(10000.0)
	started = Time.get_ticks_usec()
	for unit in units:
		unit._physics_process(9.0)
	var expiry_us := Time.get_ticks_usec() - started
	check(units.all(func(u): return u.decay_remaining == 0.0 and is_equal_approx(u.effective_infection_chance(), 0.13)),
		"Mass expiry and death cleanup")
	print("Decay 256 units: two casts %d us, one simulated expiry step %d us" % [cast_us, expiry_us])
