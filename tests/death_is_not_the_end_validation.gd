# Godot --headless --path . --script res://tests/death_is_not_the_end_validation.gd --fixed-fps 60
extends "res://tests/horde_fury_validation.gd"

const DEATH := U.DEATH_IS_NOT_THE_END
const RISE := U.DEFINITIONS[DEATH].parameters.rise_seconds
const WAIT := U.DEFINITIONS[DEATH].parameters.delay_seconds
var full_build: BUILD


func passive(actor: Node2D):
	return actor.unit_abilities._handlers[DEATH]


func advance_pending(delta: float) -> void:
	mission._physics_process(delta)


func kill(actor: Node2D, roll := 0.0) -> void:
	samples.assign([roll])
	actor.take_damage(10000.0)


func check_access() -> void:
	await check_unlock()
	var draft := profile.begin_edit()
	draft.invest_unit("", 49)
	check(profile.apply(draft) == OK, "Apply 149")
	var before := BUILD.new(profile.state, 7.8, true)
	draft = profile.begin_edit()
	draft.invest_unit("", 1)
	check(BUILD.new(profile.state, 7.8, true).unlocked_unit_abilities("") == [ID, FURY_ID], "Unapplied 150")
	check(profile.apply(draft) == OK, "Apply 150")
	full_build = BUILD.new(profile.state, 7.8, true)
	mission.mission_build = before
	var unit := spawn()
	draws = 0
	kill(unit)
	check(draws == 0 and not mission.pending_resurrections.has(unit), "149 cannot schedule")
	unit.free()
	mission.mission_build = full_build
	mission.mission_hud.refresh_metaprogression()
	for form in P.FORMS:
		unit = spawn(ARENA, form)
		kill(unit)
		check(unit.unit_abilities == null and mission.pending_resurrections.is_empty(), "Special form " + form)
		unit.free()
	var hint := HINTS.unit_ability(DEATH, "Обычный зомби")
	check(hint.stats.size() == 7 and "150" not in hint.note and hint.icon != null, "Russian passive card")
	check(full_build.abilities.is_empty() and full_build.unlocked_unit_abilities("") == [ID, FURY_ID, DEATH],
		"Three learned abilities and no racial slot")


func check_rolls() -> void:
	for value in [0.05, 0.9, 0.049999, 0.0]:
		var unit := spawn()
		var runtime = unit.unit_abilities
		draws = 0
		kill(unit, value)
		unit.take_damage(1000.0)
		unit._die()
		runtime.death()
		check(draws == 1 and passive(unit)._event == 1 and unit.is_dead and unit.current_health == 0.0
			and mission.pending_resurrections.has(unit) == (value < 0.05), "One death roll at %.6f" % value)
		check(not unit.is_in_group("player_units") and not unit.can_receive_player_orders()
			and unit.collision_layer == 0 and unit.collision_mask == 0 and unit.navigation_agent.navigation_layers == 0,
			"Dead body is inert")
		unit.free()
		check(mission.pending_resurrections.is_empty(), "Removal cancels pending record")
	var unit := spawn()
	draws = 0
	unit.free()
	check(draws == 0 and mission.pending_resurrections.is_empty(), "Administrative removal is not a death")
	unit = spawn()
	samples.assign([0.01])
	unit.take_projectile_damage(500.0, Vector2.RIGHT)
	check(unit.is_dead and draws == 1 and mission.pending_resurrections.has(unit), "Projectile death schedules once")
	advance_pending(WAIT + RISE)
	check(unit.is_alive() and is_equal_approx(unit.current_health, unit.max_health * 0.3), "Projectile death restored")
	unit.free()


func check_timeline() -> void:
	var unit := spawn()
	var point: Vector2 = unit.global_position
	var runtime = unit.unit_abilities
	var visual = unit._ordinary_visual
	var vision = unit.unit_vision
	var state = passive(unit)
	var body_id: int = unit.get_instance_id()
	var health: float = unit.max_health
	var stats := [profile.state.virus, mission.infected_residents, mission.killed_residents, mission.mission_build.virus_earned]
	var layers := [unit.collision_layer, unit.collision_mask, unit.navigation_agent.navigation_layers]
	var cycles: int = unit.attack_cycle.impact_due.get_connections().size()
	unit.set_selected(true)
	draws = 0
	kill(unit)
	check(mission._owned_zombies().is_empty() and mission.is_gameplay_active() and not unit.is_selected
		and not unit.has_unit_action() and not unit.can_receive_player_orders() and not vision.contains(point),
		"Last living unit dies normally")
	unit.issue_player_move_order(point + Vector2(90, 0))
	unit.issue_attack_move_order(point + Vector2(100, 0))
	unit.apply_hunger(0.5, 20.0)
	unit.apply_racial_effect(P.FURY, FULL)
	unit.take_projectile_damage(500.0, Vector2.LEFT)
	check(not unit.has_player_order and unit.attack_move == null and unit.current_health == 0.0
		and unit.fury_remaining == 0.0 and unit.hunger_timer == null, "Dead actor ignores combat, effects and orders")
	await frames(61)
	check(unit.is_dead and visual.region_rect.position.x == 800 and not visual.is_physics_processing()
		and not state.rising and not unit.get_node("AggroArea").monitoring and unit.get_node("CollisionShape2D").disabled,
		"Ordinary fall ends and corpse stays in place")
	await shot("death_corpse")
	await frames(180)
	var before_pause: float = state.elapsed
	mission.toggle_tactical_pause()
	await frames(30)
	advance_pending(30.0)
	check(state.elapsed == before_pause and not state.rising, "Pause freezes waiting")
	mission.toggle_tactical_pause()
	await shot("death_wait")
	for step in 600:
		if state.elapsed >= WAIT - 0.02:
			break
		await physics_frame
	check(not state.rising and unit.is_dead and state.elapsed < WAIT, "Still dead before second ten")
	for step in 3:
		if state.rising:
			break
		await physics_frame
	check(is_equal_approx(state.elapsed, WAIT) and unit.is_dead and unit.current_health == 0.0
		and not unit.is_in_group("player_units") and visual.region_rect.position.x == 800, "Rise starts at ten seconds")
	await shot("death_start")
	await frames(21)
	var current: float = state.elapsed
	var region: Rect2 = visual.region_rect
	mission.toggle_tactical_pause()
	await frames(24)
	advance_pending(30.0)
	check(state.elapsed == current and visual.region_rect == region and unit.is_dead and unit.current_health == 0.0,
		"Pause freezes rising pose and simulation")
	mission.toggle_tactical_pause()
	await shot("death_middle")
	check(region.position.x > 0 and region.position.x < 800 and visual.material == null, "Intermediate pose, no eyes")
	for step in 120:
		if not unit.is_dead or state.elapsed >= WAIT + RISE - 0.02:
			break
		await physics_frame
	check(unit.is_dead and not unit.can_receive_player_orders() and not unit.is_in_group("player_units")
		and unit.global_position == point and unit.current_health == 0.0 and state.elapsed < 12.0
		and state.elapsed > 11.96 and not vision.contains(point) and visual.material == null,
		"Inert through the last rising frame")
	for step in 3:
		if not unit.is_dead:
			break
		await physics_frame
	check(unit.global_position == point and unit.get_instance_id() == body_id and unit._ordinary_visual == visual
		and unit.unit_vision == vision and vision.contains(point) and unit.unit_abilities == runtime and unit.max_health == health
		and is_equal_approx(unit.current_health, health * 0.3) and WAIT + RISE == 12.0,
		"Original body and 30% authoritative HP at twelve seconds")
	check(mission._owned_zombies() == [unit] and mission.pending_resurrections.is_empty()
		and not mission.is_physics_processing() and unit.can_receive_player_orders() and not unit.is_selected
		and not unit.get_node("CollisionShape2D").disabled and unit.get_node("AggroArea").monitoring
		and [unit.collision_layer, unit.collision_mask, unit.navigation_agent.navigation_layers] == layers,
		"Registration and live collisions restored once")
	check(stats == [profile.state.virus, mission.infected_residents, mission.killed_residents, mission.mission_build.virus_earned]
		and unit.attack_cycle.impact_due.get_connections().size() == cycles and draws == 1
		and unit.get_node("UnitVision") == vision and not unit.has_player_order, "No extra roll, stats, hooks or order")
	print("Timeline: body ", body_id, " HP ", unit.current_health, " / ", health, " draws ", draws)
	mission.mission_hud.refresh_units()
	await shot("death_living")
	unit.navigation_agent.avoidance_enabled = true
	unit.issue_player_move_order(point + Vector2(120, 0))
	await frames(25)
	check(unit.global_position.x > point.x and unit.has_player_order, "New movement after return")
	await shot("death_move")
	unit.take_damage(1.0)
	check(is_equal_approx(unit.current_health, health * 0.3 - 1.0), "No invulnerability")
	unit.free()


func check_repeats() -> void:
	for skin in 4:
		var actor := spawn(ARENA, "", skin)
		var runtime = actor.unit_abilities
		var visual = actor._ordinary_visual
		var state = passive(actor)
		var body_id: int = actor.get_instance_id()
		var health: float = actor.max_health
		actor.hide()
		draws = 0
		for i in 8:
			kill(actor)
			advance_pending(WAIT + RISE)
			check(actor.is_alive() and actor.get_instance_id() == body_id and actor.ordinary_appearance == skin
				and actor._ordinary_visual == visual and actor.unit_abilities == runtime and draws == i + 1
				and state._event == i + 1 and visual.death_finished.get_connections().size() == 1
				and is_equal_approx(actor.current_health, health * 0.3)
				and mission._owned_zombies() == [actor] and mission.pending_resurrections.is_empty(),
				"Hidden repeated rise %d / %d" % [skin, i])
		kill(actor, 0.05)
		advance_pending(16.0)
		check(actor.is_dead and draws == 9 and mission.pending_resurrections.is_empty(), "Final death after eight returns")
		actor.free()


func check_effects() -> void:
	var unit := spawn()
	var ally := spawn(ARENA + Vector2(-30, 0))
	var permanent := BUILD.passive_bonuses(profile.state, "")
	permanent.damage = 0.1
	permanent.ranged_reduction = 0.1
	permanent.regeneration = 0.01
	BUILD.apply_combat_passives(unit, permanent)
	unit.speed_modifiers[P.TENDONS] = 0.15
	unit.entrance_damage_bonus = 0.2
	var base_speed: float = unit.movement_speed()
	var base_damage: float = unit.effective_attack_damage()
	var base_interval: float = unit.effective_attack_interval()
	var max_hp: float = unit.max_health
	unit.unit_abilities.update(1.0)
	ally.unit_abilities.update(1.0)
	check(fury(unit).allies == 1 and fury(ally).allies == 1, "Both empowered before death")
	unit.apply_hunger(0.3, 30.0)
	for id in [P.FURY, P.DECAY, P.SPASM, P.FORTITUDE]:
		unit.apply_racial_effect(id, P.NODES[id].effects[0])
	unit.attack_cycle.spend(2.0, 0.5)
	unit.current_health = unit.max_health * 0.02
	draws = 0
	samples.assign([0.0])
	unit._advance_fury(1.0)
	check(unit.is_dead and draws == 1 and unit.fury_remaining == 0.0 and unit.decay_remaining == 0.0
		and unit.damage_reduction == 0.0 and unit.attack_frequency_bonus == 0.0 and unit.hunger_timer.is_stopped()
		and unit.racial_timers.values().all(func(timer): return timer.is_stopped()) and unit.attack_cycle.cooldown_left == 0.0,
		"Lethal direct cost clears temporary effects and cycle")
	check(fury(unit).allies == 0 and fury(unit).outgoing == 0.0 and fury(unit).reduction == 0.0
		and unit._ordinary_visual.material == null and fury(ally).allies == 1, "Fury ends only on owner")
	ally.unit_abilities.update(1.0)
	check(fury(ally).allies == 0, "Neighbor excludes corpse at next calculation")
	advance_pending(WAIT)
	unit.unit_abilities.update(5.0)
	check(fury(unit)._elapsed == 0.0 and unit.is_dead, "No recurring passive during rise")
	advance_pending(RISE)
	check(unit.is_alive() and is_equal_approx(unit.current_health, max_hp * 0.3)
		and unit.movement_speed() == base_speed and unit.effective_attack_damage() == base_damage
		and unit.effective_attack_interval() == base_interval and unit.ranged_damage_reduction == 0.1
		and unit.regeneration_rate == 0.01 and unit.entrance_damage_bonus == 0.2, "Permanent stats preserved once")
	unit.set_physics_process(false)
	var extra := group_at(ARENA + Vector2(24, 0), 9)
	unit.unit_abilities.update(0.999)
	check(fury(unit).allies == 0 and unit._ordinary_visual.material == null, "First Fury sample still pending")
	unit.unit_abilities.update(0.001)
	ally.unit_abilities.update(1.0)
	check(fury(unit).allies == 10 and fury(ally).allies == 10 and unit._ordinary_visual.material != null
		and is_equal_approx(unit._ordinary_visual.horde_fury_glow, 0.5),
		"Both count living allies after one second")
	mission.mission_hud.refresh_units()
	await shot("death_fury")
	unit.apply_hunger(0.4, 2.0)
	check(unit.movement_speed() > base_speed, "New buff accepted")
	dispose([unit, ally] + extra)


func check_orders() -> void:
	var destination := ARENA + Vector2(120, 0)
	for march in [false, true]:
		var unit := spawn()
		if march:
			unit.issue_attack_move_order(destination)
		else:
			unit.issue_player_move_order(destination)
		kill(unit)
		advance_pending(WAIT)
		check(not unit.has_player_order and unit.attack_move == null, "Orders stay suspended")
		advance_pending(RISE)
		check(unit.has_player_order and unit.target_position == destination and (unit.attack_move != null) == march
			and unit.navigation_agent.target_position == destination, "Restored march %s" % march)
		unit.free()
	for case in ["visible", "hidden", "distant", "unknown", "dead", "removed", "converted"]:
		var actors := pair(32.0, Vector2.LEFT)
		var unit: Node2D = actors[0]
		var target: Node2D = actors[1]
		var known: Vector2 = target.global_position
		if case == "unknown":
			target.hide()
		var opponents: Array[Node2D] = [target]
		unit.issue_player_attack_order(opponents)
		if case == "distant":
			target.position += Vector2(16, 0)
			unit._physics_process(0.01)
			known = target.global_position
			target.position += Vector2(300, 0)
		kill(unit)
		match case:
			"hidden", "unknown":
				target.position += Vector2(300, 0)
				target.hide()
			"dead": target._die()
			"removed": target.free()
			"converted":
				target._complete_conversion()
				var clip := target.get_node_or_null("ResidentConversionVisual")
				if clip != null:
					clip._physics_process(clip.DURATION)
		advance_pending(WAIT + RISE)
		match case:
			"visible":
				check(unit.aggro_target == target and unit.priority_targets == [target], "Visible target restored")
			"hidden", "distant":
				check(unit.has_player_order and unit.target_position == known and unit.aggro_target == null
					and unit.priority_targets.is_empty(), "Hidden target becomes movement to known position")
				target.position += Vector2(22, 0)
				check(unit.target_position == known, "Hidden movement never updates destination")
			_:
				check(not unit.has_player_order and unit.aggro_target == null and unit.priority_targets.is_empty(),
					"Autonomous fallback " + case)
		dispose(actors)
		for other in mission._owned_zombies():
			other.free()
	var unit := spawn()
	unit.issue_player_move_order(ARENA + Vector2(100000, 0))
	kill(unit)
	advance_pending(WAIT + RISE)
	check(not unit.has_player_order and unit.aggro_reacquire_delay == 0.0, "Invalid destination returns to autonomy")
	unit.free()
	unit = spawn()
	var selection: Array[Node] = [unit]
	mission.horde_commands.issue_move(destination, 25.0, selection)
	mission.horde_commands.cancel()
	kill(unit)
	advance_pending(WAIT + RISE)
	check(not unit.has_player_order and unit.aggro_target == null, "Cancelled group intent stays cancelled")
	unit.free()


func check_grasp_death() -> void:
	for time in [0.0, 0.3, 0.55]:
		var actors := pair()
		var unit: Node2D = actors[0]
		var target: Node2D = actors[1]
		var runtime = unit.unit_abilities
		var targets: Array[Node2D] = [target]
		unit.issue_player_attack_order(targets)
		unit.infection_chance = 1.0
		start_grasp(unit, target)
		runtime.update(time)
		var hp: float = target.current_health
		var infection: int = target.infection_source
		var hits := outcomes.size()
		var token: int = runtime._token
		var destination := ARENA + Vector2(125, 0)
		unit.issue_player_move_order(ARENA + Vector2(80, 0))
		unit.issue_attack_move_order(destination)
		kill(unit)
		check(not target.is_restrained() and not unit.has_unit_action() and not runtime.owns_attacks
			and not runtime.owns_motion and runtime.target == null and endings == [&"death"],
			"Grasp cleanup at %.2f" % time)
		advance_pending(WAIT + RISE)
		runtime.finish(token)
		check(unit.is_alive() and unit.attack_move != null and unit.target_position == destination
			and not unit.has_unit_action() and outcomes.size() == hits and target.current_health == hp
			and target.infection_source == infection and runtime._handlers[ID]._encounters.is_empty(),
			"Latest deferred order and completed hits at %.2f" % time)
		if time == 0.0:
			unit.issue_player_attack_order(targets)
			start_grasp(unit, target)
			check(unit.has_unit_action() and runtime._token != token, "Fresh Grasp remains available")
		dispose(actors)
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	target.grasp_defense = func(attacker, _stage):
		kill(attacker)
		return &""
	start_grasp(unit, target)
	unit.unit_abilities.update(0.4)
	check(unit.is_dead and not target.is_restrained() and outcomes.is_empty() and endings == [&"death"],
		"Death inside grab resolution leaves no restraint")
	advance_pending(WAIT + RISE)
	check(unit.is_alive() and not unit.has_unit_action() and not target.is_restrained(), "Interrupted grab stays ended")
	dispose(actors)


func check_overlapping_waits() -> void:
	var first := spawn()
	var second := spawn(ARENA + Vector2(0, -30))
	kill(first)
	advance_pending(4.0)
	kill(second)
	advance_pending(6.0)
	check(passive(first).rising and not passive(second).rising and passive(second).elapsed == 6.0,
		"Staggered deaths have independent deadlines")
	advance_pending(RISE)
	check(first.is_alive() and second.is_dead and mission.pending_resurrections.size() == 1,
		"First return does not release the second")
	advance_pending(4.0)
	check(second.is_alive() and mission.pending_resurrections.is_empty(), "Second actor completes independently")
	dispose([first, second])
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var other := spawn(ARENA + Vector2(-40, 0))
	kill(other)
	advance_pending(WAIT)
	start_grasp(unit, target)
	unit.unit_abilities.update(0.3)
	advance_pending(RISE)
	check(other.is_alive() and target.is_restrained() and unit.has_unit_action(), "Return during another actor's grasp")
	unit.unit_abilities.interrupt(&"test_end")
	dispose(actors + [other])


func check_building_return() -> void:
	var building: InteractiveBuilding = mission.buildings[0]
	building.door_closed = false
	building._refresh_entrance()
	await frames(2)
	await process_frame
	var point: Vector2 = building.layout.interior()
	var unit := spawn(point)
	var direction: Vector2 = building.layout.to_global(building.layout.across) - building.layout.global_position
	var target := human(point + direction * 15.0, direction)
	target.interior_building = building
	target.building_task = building
	building.residents.append(target)
	building._enter_monster(unit)
	building.set_physics_process(false)
	kill(unit)
	check(not building.monsters.has(unit) and not building.departing.has(unit)
		and not building.attackers.has(unit) and unit.interior_building == building, "Dead actor leaves room occupancy")
	advance_pending(WAIT)
	check(not building.monsters.has(unit) and unit.global_position == point, "Interior corpse remains")
	advance_pending(RISE)
	check(unit.interior_building == building and unit.building_task == building and unit.global_position == point
		and building.monsters.count(unit) == 1 and not unit.can_receive_player_orders(), "Correct room and occupancy")
	building.set_physics_process(false)
	unit.set_physics_process(false)
	await frames(2)
	samples.assign([0.0])
	building._update_battle(0.01)
	unit.unit_abilities.update(0.3)
	check(target.grasp_holder == unit and unit.interior_building == building
		and not unit.get_node("CollisionShape2D").disabled and unit.get_node("AggroArea").monitoring,
		"Restored interior unit can engage through the room battle loop")
	unit._die()
	building.residents.erase(target)
	target.free()
	await process_frame
	unit.free()
	unit = spawn(building.layout.exterior())
	unit.issue_player_building_order(building)
	kill(unit)
	check(not building.attackers.has(unit), "Assault removed on death")
	advance_pending(WAIT + RISE)
	check(building.attackers.has(unit) and unit.building_task == building, "Assault restored through owner")
	building.cancel_assault(unit)
	unit.free()
	await frames(2)
	await process_frame
	var barrier := BARRICADE.new()
	barrier.length = 38.0
	barrier.position = ARENA + Vector2(120, 0)
	mission.add_child(barrier)
	unit = spawn(barrier.position)
	kill(unit)
	await frames(2)
	await process_frame
	check(barrier.build(barrier.max_hp), "Static obstacle can be built over a corpse")
	advance_pending(WAIT + RISE)
	check(unit.is_alive() and unit.global_position == barrier.global_position and barrier.hp == barrier.max_hp,
		"Solid obstruction does not move or cancel the return")
	dispose([unit, barrier])


func check_overlap() -> void:
	for hostile in [false, true]:
		await process_frame
		var unit := spawn()
		var point: Vector2 = unit.global_position
		kill(unit)
		var occupant: Node2D = human(point) if hostile else spawn(point)
		var hp: float = occupant.current_health
		advance_pending(WAIT + RISE)
		check(unit.is_alive() and unit.global_position == point and occupant.global_position == point
			and occupant.current_health == hp and occupant.velocity == Vector2.ZERO, "Occupied position hostile %s" % hostile)
		if hostile:
			mission.mission_hud.refresh_units()
			await shot("death_occupied")
		unit.navigation_agent.avoidance_enabled = true
		unit.issue_player_move_order(point + Vector2(120, 0))
		await frames(24)
		check(unit.global_position.distance_to(occupant.global_position) > 7.8,
			"Ordinary movement separates overlapping bodies, hostile %s" % hostile)
		dispose([unit, occupant])


func check_mass_deaths(size: int) -> void:
	var actors := []
	var memory := OS.get_static_memory_usage()
	for i in size:
		var actor := spawn(ARENA + Vector2((i % 15) * 18, (i / 15) * 23), "", i % 4)
		actors.append(actor)
	var started := Time.get_ticks_usec()
	for i in size:
		kill(actors[i], 0.01 if i % 4 == 0 else 0.6)
	var death_us := Time.get_ticks_usec() - started
	var pending: int = mission.pending_resurrections.size()
	var bytes := OS.get_static_memory_usage() - memory
	check(pending == (size + 3) / 4 and mission._owned_zombies().is_empty(), "Pending and zero living %d" % size)
	started = Time.get_ticks_usec()
	for i in 60:
		advance_pending(1.0 / 60.0)
	var wait_us := Time.get_ticks_usec() - started
	advance_pending(9.0)
	check(mission._owned_zombies().is_empty() and passive(actors[0]).rising, "Mass rise starts dead %d" % size)
	started = Time.get_ticks_usec()
	advance_pending(RISE)
	var restore_us := Time.get_ticks_usec() - started
	check(mission._owned_zombies().size() == pending and mission.pending_resurrections.is_empty()
		and not mission.is_physics_processing(), "Mass cleanup %d" % size)
	print("Mass %d: %d pending, %d us death, %d us / 60 wait steps, %d us restore, %d bytes" %
		[size, pending, death_us, wait_us, restore_us, bytes])
	dispose(actors)


func run() -> void:
	seed(423)
	capture = "--capture-death" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	await check_access()
	await process_frame
	check_rolls()
	await check_timeline()
	await process_frame
	check_repeats()
	await check_effects()
	await process_frame
	check_orders()
	check_grasp_death()
	check_overlapping_waits()
	check_building_return()
	await check_overlap()
	await process_frame
	for size in [25, 50, 100, 200]:
		check_mass_deaths(size)
	var unit := spawn()
	kill(unit)
	var runtime = unit.unit_abilities
	var state = passive(unit)
	var other := spawn(ARENA + Vector2(40, 0))
	kill(other)
	advance_pending(10.4)
	check(mission.pending_resurrections.size() == 2 and state.rising, "Teardown with pending rises")
	mission.queue_free()
	await frames(3)
	check(runtime.actor == null and not state.rising and state.elapsed == 0.0 and not is_instance_valid(other),
		"Scene teardown clears pending state")
	DirAccess.remove_absolute(profile.path)
	print("Death Is Not the End: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
