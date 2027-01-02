# Godot --headless --path . --script res://tests/hungry_grasp_validation.gd --fixed-fps 60
extends "res://tests/civilian_armament_validation.gd"

const P := preload("res://scripts/zombie_progression.gd")
const U := P.UNITS
const G := preload("res://scripts/hungry_grasp.gd")
const BUILD := preload("res://scripts/zombie_mission_build.gd")
const BARRICADE := preload("res://scripts/last_stand_barricade.gd")
const ID := U.HUNGRY_GRASP
const PROFILE := "res://.godot/hungry_grasp_%d.cfg"
var profile: P
var samples: Array[float] = []
var draws := 0
var outcomes: Array[StringName] = []
var endings: Array[StringName] = []
var capture := false


func sample() -> float:
	draws += 1
	return samples.pop_front() if not samples.is_empty() else 0.99


func spawn(point := ARENA, form := "", appearance := 0) -> Node2D:
	var unit := ZOMBIE.instantiate()
	mission.mission_build.prepare_zombie(unit, false, form)
	unit.ordinary_appearance = appearance
	unit.position = point
	mission.add_child(unit)
	unit.set_physics_process(false)
	unit.navigation_agent.avoidance_enabled = false
	unit.get_node("AggroArea").monitoring = false
	unit.infection_chance = 0.0
	if unit.unit_abilities != null:
		unit.unit_abilities._sample = sample
		unit.unit_abilities.outcome_resolved.connect(func(_token, result): outcomes.append(result))
		unit.unit_abilities.action_finished.connect(func(_token, reason): endings.append(reason))
	return unit


func human(point: Vector2, facing := Vector2.RIGHT, role := "peasant") -> Node2D:
	var target := resident(role, point)
	target.set_physics_process(false)
	target.navigation_agent.avoidance_enabled = false
	if target._civilian_visual != null:
		target._civilian_visual._set_action_heading(facing)
		target._civilian_visual._show_turn()
	target.unit_vision.face_for_pose(facing)
	return target


func pair(distance := 32.0, facing := Vector2.RIGHT, role := "peasant") -> Array:
	draws = 0
	outcomes.clear()
	endings.clear()
	samples.clear()
	var unit := spawn()
	var target := human(ARENA + Vector2(distance, 0), facing, role)
	unit.aggro_target = target
	return [unit, target]


func start_grasp(unit: Node2D, target: Node2D, rolls := [0.0]) -> void:
	samples.assign(rolls)
	unit.aggro_target = target
	unit._pursue_aggro_target(0.01)


func dispose(actors: Array) -> void:
	for actor in actors:
		if is_instance_valid(actor):
			actor.free()


func shot(label: String) -> void:
	if not capture:
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/grasp_%s.png" % label)


func check_availability() -> void:
	profile = P.new(PROFILE % OS.get_process_id())
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.adjust_virus(300)
	draft.purchase(P.FLESH)
	draft.purchase(P.FLESH)
	draft.purchase(P.BRUTE)
	draft.invest_unit("", 49)
	check(profile.apply(draft) == OK, "Apply 49 Virus")
	var before := BUILD.new(profile.state, 7.8, true)
	draft = profile.begin_edit()
	draft.invest_unit("", 1)
	check(before.unlocked_unit_abilities("").is_empty() and BUILD.new(profile.state, 7.8).unlocked_unit_abilities("").is_empty(),
		"49 and unapplied 50 remain inactive")
	check(profile.apply(draft) == OK, "Apply 50 Virus")
	mission = MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	mission.configure_progression(profile)
	root.add_child(mission)
	for person in mission.villagers:
		person.autonomous_movement_enabled = false
		person.threat_detection.detection_enabled = false
	await frames(5)
	var map := mission.get_world_2d().navigation_map
	for tick in 160:
		if NavigationServer2D.map_get_closest_point(map, ARENA) != Vector2.ZERO:
			break
		await physics_frame
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.global_position = ARENA + Vector2(16, 0)
	camera.max_zoom = 6.0
	camera.zoom = Vector2.ONE * 6.0
	camera.force_update_scroll()
	for i in 4:
		var actor := spawn(ARENA, "", i)
		check(actor.unit_abilities != null and actor.unit_abilities._handlers.keys() == [ID]
			and actor.ordinary_appearance == i, "Basic appearance %d" % i)
		actor.free()
	for form in P.FORMS:
		var actor := spawn(ARENA, form)
		check(actor.unit_abilities == null, "No grasp for " + form)
		actor.free()
	var original: BUILD = mission.mission_build
	mission.mission_build = before
	var inactive := spawn()
	check(inactive.unit_abilities == null, "Inactive build creates no handler")
	inactive.free()
	mission.mission_build = original
	var actor := spawn()
	var target := human(ARENA + Vector2(28, 0))
	var runtime = actor.unit_abilities
	actor._die()
	check(not runtime.try_combat_action(target) and draws == 0, "Dead actor cannot roll")
	dispose([actor, target])


func check_activation() -> void:
	var actors := pair(42.0)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var runtime = unit.unit_abilities
	var handler = runtime._handlers[ID]
	var orders: Array[Node2D] = [target]
	samples.assign([0.15, 0.16, 0.149])
	unit.issue_player_attack_order(orders)
	unit._physics_process(0.01)
	check(draws == 0 and not unit.has_unit_action(), "No roll outside twice reach or on zero delta")
	target.position.x = unit.position.x + 41.6
	unit._physics_process(0.01)
	check(draws == 1 and not unit.has_unit_action(), "Boundary is eligible, equal sample fails")
	for i in 5:
		unit.issue_player_attack_order(orders)
		unit._physics_process(0.01)
	check(draws == 1 and unit.aggro_target == target, "Repeated orders and AI updates do not reroll")
	var other := human(ARENA + Vector2(0, 27))
	unit.aggro_target = other
	unit._pursue_aggro_target(0.01)
	unit.aggro_target = target
	unit._pursue_aggro_target(0.01)
	check(draws == 2 and not unit.has_unit_action(), "Switching targets preserves consumed encounters")
	target.position.x = unit.position.x + 42.6
	runtime.update(0.01)
	unit.position.x += 2.0
	unit._pursue_aggro_target(0.01)
	check(draws == 3 and runtime.phase == G.LUNGE and handler.destination == target.global_position,
		"Exit and reentry rearm the roll without cooldown")
	runtime.finish(runtime._token, &"interrupted")
	unit._pursue_aggro_target(0.01)
	check(draws == 3, "Interruption does not rearm")
	dispose([unit, target, other])
	actors = pair(15.0)
	unit = actors[0]
	target = actors[1]
	unit._pursue_aggro_target(0.0)
	var time: float = unit.attack_cycle.time_left
	start_grasp(unit, target, [0.15])
	check(not unit.attack_cycle.is_stopped() and unit.attack_cycle.time_left == time
		and unit.aggro_target == target and draws == 1, "Failed roll preserves the existing attack")
	dispose(actors)


func check_lunge() -> void:
	var actors := pair(40.0)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var runtime = unit.unit_abilities
	var handler = runtime._handlers[ID]
	var mask: int = unit.collision_mask
	unit.speed_modifiers["bonus"] = 0.2
	start_grasp(unit, target)
	target.move_and_collide(Vector2(20, 10))
	await frames(1)
	runtime.update(0.1)
	check(is_equal_approx(unit.position.x - ARENA.x, 2.0 * 52.2 * 1.2 * 0.1)
		and unit.position.y == ARENA.y and handler.destination == ARENA + Vector2(40, 0),
		"Committed trajectory uses twice modified speed")
	await shot("lunge")
	unit.speed_modifiers["bonus"] = -0.3
	var previous: Vector2 = unit.position
	runtime.update(0.1)
	check(is_equal_approx(unit.position.x - previous.x, 2.0 * 52.2 * 0.7 * 0.1),
		"Current slow changes subsequent speed once")
	runtime.update(1.0)
	check(endings == [&"missed"] and unit.position.is_equal_approx(handler.destination)
		and not target.is_restrained() and unit.collision_mask == mask and target.current_health == target.max_health,
		"Miss stops at the captured position with no grab or damage")
	await shot("miss")
	dispose(actors)
	actors = pair(38.0)
	unit = actors[0]
	target = actors[1]
	var ally := spawn(ARENA + Vector2(16, 0), U.BRUTE)
	start_grasp(unit, target)
	unit.unit_abilities.update(0.5)
	check(target.grasp_holder == unit and ally.position == ARENA + Vector2(16, 0)
		and unit.collision_mask == mask, "Allies do not obstruct or get displaced")
	dispose([unit, target, ally])
	actors = pair(38.0)
	unit = actors[0]
	target = actors[1]
	var blocker := human(ARENA + Vector2(18, 0))
	start_grasp(unit, target)
	unit.unit_abilities.update(1.0)
	check(endings == [&"obstructed"] and not blocker.is_restrained() and not target.is_restrained()
		and blocker.current_health == blocker.max_health and blocker.position == ARENA + Vector2(18, 0),
		"Unrelated human stops the sweep without damage or retargeting")
	dispose([unit, target, blocker])
	for layer in [1, BARRICADE.MONSTER_OBSTACLE, BuildingInterior.ACCESS_LAYER]:
		actors = pair(40.0)
		unit = actors[0]
		target = actors[1]
		start_grasp(unit, target)
		var obstacle := StaticBody2D.new()
		obstacle.collision_layer = layer
		obstacle.position = ARENA + Vector2(20, 0)
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		shape.shape.size = Vector2(2, 40)
		obstacle.add_child(shape)
		mission.add_child(obstacle)
		unit.unit_abilities.update(2.0)
		check(endings == [&"obstructed"] and unit.position.x < obstacle.position.x and unit.collision_mask == mask
			and target.current_health == target.max_health, "Swept solid obstacle layer %d" % layer)
		dispose([unit, target, obstacle])


func check_bites() -> void:
	var actors := pair(32.0, Vector2.LEFT)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var runtime = unit.unit_abilities
	start_grasp(unit, target, [0.0, 0.25, 0.24, 0.27])
	runtime.update(0.3)
	check(runtime.phase == G.FRONT and target.grasp_holder == unit and not target.encounter_attack_timer.is_stopped()
		and unit.attack_cycle.is_stopped(), "Front grip admits ordinary counterattack")
	await shot("front")
	var hp: float = target.current_health
	var position: Vector2 = target.global_position
	target.velocity = Vector2.RIGHT * 80
	target._on_navigation_velocity_computed(target.velocity)
	target._physics_process(0.1)
	check(target.global_position == position and not unit.has_player_order, "Victim cannot walk during a grip")
	target._on_encounter_attack_timer_timeout(unit)
	check(unit.current_health < unit.max_health and unit.has_unit_action(), "Human counterattack does not cancel the grip")
	runtime.update(0.2)
	check(outcomes == [&"resisted"] and target.current_health == hp, "Equal bite sample fails without damage")
	runtime.update(0.3)
	check(outcomes == [&"resisted", &"bitten"] and is_equal_approx(target.current_health, hp - 4.2),
		"Second attempt uses current damage")
	await shot("bite")
	runtime.update(0.3)
	check(outcomes == [&"resisted", &"bitten", &"bitten"] and is_equal_approx(target.current_health, hp - 8.4)
		and draws == 4, "Third attempt uses reduced current HP")
	runtime.update(0.5)
	check(endings == [&"completed"] and not target.is_restrained() and not unit.has_unit_action()
		and is_equal_approx(unit.attack_cycle.cooldown_left, unit.effective_attack_interval()),
		"Completion resets the full ordinary cycle")
	unit._pursue_aggro_target(0.01)
	check(is_equal_approx(unit.attack_cycle.time_left, unit.effective_attack_interval()), "No delayed ordinary hit")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	runtime = unit.unit_abilities
	start_grasp(unit, target)
	runtime.update(0.3)
	check(runtime.phase == G.REAR and target.grasp_rear and target.encounter_attack_timer.is_stopped()
		and not target._valid_melee_target(unit), "Rear grip suppresses counterattack against holder")
	await shot("rear")
	target.unit_vision.face_for_pose(Vector2.LEFT)
	unit.attack_damage = 100
	target.max_health = 200
	target.current_health = 200
	runtime.update(0.3)
	unit.attack_damage = 50
	runtime.update(0.95)
	check(outcomes == [&"bitten", &"bitten", &"bitten"] and draws == 1 and target.current_health == 160
		and not target.is_restrained(), "Rear classification is frozen, damage is sampled per bite")
	dispose(actors)


func check_orientation() -> void:
	for angle in [-60.0, 60.0, 0.0, -60.1, 60.1, 90.0, 180.0]:
		var direction := Vector2.LEFT.rotated(deg_to_rad(angle))
		check(G.from_behind(Vector2.RIGHT, direction, 120.0) == (absf(angle) <= 60.0),
			"Rear sector at %.1f degrees" % angle)
	check(not G.from_behind(Vector2.RIGHT, Vector2.ZERO, 120.0), "Overlap defaults to front")
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	start_grasp(unit, target)
	target.unit_vision.face_for_pose(Vector2.LEFT)
	unit.unit_abilities.update(0.3)
	check(not target.grasp_rear and unit.unit_abilities.phase == G.FRONT, "Facing sampled at contact")
	dispose(actors)
	for ratio in [1.0, 0.75, 0.5, 0.25, 0.1, 0.01]:
		actors = pair(32.0, Vector2.LEFT)
		unit = actors[0]
		target = actors[1]
		target.max_health = 100.0
		target.current_health = ratio * 100.0
		unit.attack_damage = 1.0
		var probability: float = 1.0 - 0.75 * ratio
		start_grasp(unit, target, [0.0, probability, probability - 0.00001, 0.99999])
		unit.unit_abilities.update(1.5)
		check(outcomes == [&"resisted", &"bitten", &"resisted"] and draws == 4
			and is_equal_approx(target.current_health, ratio * 100.0 - 0.2),
			"Independent HP checks at %.2f" % ratio)
		dispose(actors)


func check_infections() -> void:
	for index in 3:
		var actors := pair()
		var unit: Node2D = actors[0]
		var target: Node2D = actors[1]
		unit.infection_chance = 0.20
		var rolls := [0.0, 0.25, 0.25, 0.25]
		rolls[index + 1] = 0.249
		start_grasp(unit, target, rolls)
		unit.unit_abilities.update(1.5)
		check(target.infection_source == target.InfectionSource.ZOMBIE_COMBAT and draws == index + 2
			and outcomes == [&"bitten", &"bitten", &"bitten"] and is_equal_approx(target.current_health, target.max_health - 12.6)
			and not target.is_restrained(), "Infection on bite %d does not prevent remaining bites" % (index + 1))
		dispose(actors)
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	unit.infection_chance = 0.9
	start_grasp(unit, target)
	unit.unit_abilities.update(0.5)
	var timer: Timer = target.transformation_timer
	var remaining := timer.time_left
	check(draws == 1 and target.infection_source == target.InfectionSource.ZOMBIE_COMBAT
		and unit.has_unit_action(), "Infection clamped to certainty without consuming an extra sample")
	unit.unit_abilities.update(0.6)
	check(timer.time_left == remaining and outcomes.size() == 3, "Bites do not restart transformation")
	var before: int = profile.state.virus
	var hp: float = target.current_health
	var runtime = unit.unit_abilities
	var token: int = runtime._token
	timer.timeout.emit()
	var clip := target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	var born: Node2D = mission._owned_zombies().back()
	runtime.finish(token)
	runtime.update(2.0)
	check(target.is_converted() and target.current_health == hp and not target.is_restrained()
		and not unit.has_unit_action() and profile.state.virus == before + 1 and born != unit,
		"Conversion interrupts, clears ownership and credits one Virus")
	dispose([unit, born])
	for mode in ["before", "during", "other"]:
		actors = pair()
		unit = actors[0]
		target = actors[1]
		unit.infection_chance = 0.4
		var helper := spawn(ARENA + Vector2(30, 15), U.BRUTE)
		if mode == "before":
			target.apply_player_infection(10.0)
		start_grasp(unit, target)
		unit.unit_abilities.update(0.3)
		if mode == "during":
			mission.zombie_infection.infect(target)
		elif mode == "other":
			target.begin_encounter(Color.GREEN, helper)
			target.receive_zombie_attack(1.0, 1.0, helper)
		timer = target.transformation_timer if mode == "other" else target.player_infection_timer
		remaining = timer.time_left
		unit.unit_abilities.update(1.0)
		check(draws == 1 and outcomes.size() == 3 and timer.time_left == remaining
			and profile.state.virus == before + 1 and target.current_health < target.max_health,
			"Existing infection preserved " + mode)
		dispose([unit, target, helper])


func check_defense() -> void:
	for defense in [&"block", &"evade"]:
		var actors := pair(32.0, Vector2.LEFT, "guard")
		var unit: Node2D = actors[0]
		var target: Node2D = actors[1]
		var calls := []
		target.grasp_defense = func(_actor, stage):
			calls.append(stage)
			return defense
		unit.infection_chance = 1.0
		start_grasp(unit, target)
		unit.unit_abilities.update(0.5)
		check(calls == [&"grab"] and endings == [defense] and outcomes == [defense]
			and not target.is_restrained() and target.current_health == target.max_health
			and target.can_receive_player_infection() and draws == 1
			and is_equal_approx(unit.attack_cycle.cooldown_left, unit.effective_attack_interval()),
			"Synthetic defense cancels the grab " + str(defense))
		await shot(str(defense))
		dispose(actors)
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var calls := []
	target.grasp_defense = func(_actor, stage):
		calls.append(stage)
		return &"block" if calls.size() == 2 else &""
	start_grasp(unit, target)
	unit.unit_abilities.update(1.5)
	check(calls == [&"grab", &"bite", &"bite", &"bite"] and outcomes == [&"block", &"bitten", &"bitten"]
		and is_equal_approx(target.current_health, target.max_health - 8.4), "Rear bites still respect individual defenses")
	dispose(actors)


func check_interruptions() -> void:
	for cause in [&"death", &"victim_death", &"stun", &"knockdown", &"separated", &"removed", &"conversion"]:
		for time in [0.0, 0.55, 1.35]:
			var in_grip: bool = time > 0.0
			var actors := pair()
			var unit: Node2D = actors[0]
			var target: Node2D = actors[1]
			var runtime = unit.unit_abilities
			start_grasp(unit, target)
			if in_grip:
				runtime.update(time)
				if time > 1.0:
					check(runtime.phase == G.RELEASE, "Interruption during release " + cause)
			var token: int = runtime._token
			var hits := outcomes.size()
			match cause:
				&"death": unit.take_damage(1000)
				&"victim_death": target.take_damage(1000)
				&"separated":
					if in_grip:
						target.receive_knockback(Vector2(15, 0))
					else:
						unit.position += Vector2(0, 10)
						runtime.interrupt(&"separated")
				&"removed": target.free()
				&"conversion": target._complete_conversion()
				_: runtime.interrupt(cause)
			runtime.finish(token)
			runtime.update(2.0)
			check(not unit.has_unit_action() and not runtime.owns_motion and not runtime.owns_attacks
				and outcomes.size() == hits and endings.size() == 1 and (not is_instance_valid(target) or not target.is_restrained())
				and unit._ordinary_visual.grasp_phase == &"", "Idempotent interruption %s at %s" % [cause, time])
			if cause == &"stun" and in_grip:
				await shot("interrupted")
			dispose(actors)
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	start_grasp(unit, target)
	unit.unit_abilities.update(0.3)
	unit.take_damage(5.0)
	target.take_damage(5.0)
	target.threat_reaction.exposure_retreat = true
	target.threat_reaction.reaction_state = target.threat_reaction.Reaction.FROZEN
	check(unit.has_unit_action() and target.is_restrained(), "Damage and victim freeze preserve grip")
	unit.unit_abilities.interrupt(&"stun")
	check(target.threat_reaction.is_exposure_frozen() and not target.is_restrained(), "Independent control survives cleanup")
	dispose(actors)


func check_orders_and_pause() -> void:
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var other := human(ARENA + Vector2(70, 0))
	var runtime = unit.unit_abilities
	var targets: Array[Node2D] = [other]
	start_grasp(unit, target)
	unit.issue_player_attack_order(targets)
	unit.issue_player_move_order(ARENA + Vector2(120, 0))
	mission.toggle_tactical_pause()
	var pos: Vector2 = unit.position
	runtime.update(0.5)
	check(runtime.elapsed == 0.0 and unit.position == pos and draws == 1 and runtime.target == target,
		"Pause preserves the committed target and lunge")
	mission.toggle_tactical_pause()
	runtime.update(0.3)
	unit.issue_player_attack_order(targets)
	mission.toggle_tactical_pause()
	var elapsed: float = runtime.phase_elapsed
	runtime.update(2.0)
	check(runtime.phase_elapsed == elapsed and outcomes.is_empty() and target.is_restrained(),
		"Pause freezes restraint and bites")
	mission.toggle_tactical_pause()
	runtime.update(1.0)
	check(runtime.phase == G.RELEASE and target.is_restrained(), "Release retains restraint and the pending order")
	unit.take_damage(1.0)
	target.take_damage(1.0)
	unit.issue_player_attack_order(targets)
	mission.toggle_tactical_pause()
	elapsed = runtime.phase_elapsed
	runtime.update(0.5)
	check(runtime.phase_elapsed == elapsed and target.is_restrained() and outcomes.size() == 3,
		"Pause, ordinary damage and new orders preserve release")
	mission.toggle_tactical_pause()
	runtime.update(0.25)
	var revision: int = unit.order_revision
	runtime.finish(runtime._token)
	check(outcomes.size() == 3 and unit.aggro_target == other and unit.priority_targets == targets
		and unit.order_revision == revision, "Latest attack executes once after release")
	dispose([unit, target, other])
	actors = pair()
	unit = actors[0]
	target = actors[1]
	var ally := spawn(ARENA + Vector2(0, 50))
	var group: Array[Node] = [unit, ally]
	start_grasp(unit, target)
	mission.horde_commands.issue_move(ARENA + Vector2(160, 0), 24.0, group)
	check(ally.has_player_order and not unit.has_player_order and unit.has_unit_action(), "Other units march immediately")
	unit.unit_abilities.interrupt(&"knockdown")
	check(unit.has_player_order and unit.target_position == mission.horde_commands.move_slots[unit],
		"Interruption executes deferred move")
	dispose([unit, target, ally])
	mission.horde_commands.cancel()
	actors = pair()
	unit = actors[0]
	target = actors[1]
	start_grasp(unit, target)
	group.assign([unit])
	mission.horde_commands.issue_attack_move(ARENA + Vector2(130, 0), 24.0, group)
	mission.horde_commands.cancel()
	unit.unit_abilities.update(1.5)
	check(not unit.has_player_order and unit.attack_move == null, "Cancellation invalidates pending attack move")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	mission.toggle_tactical_pause()
	start_grasp(unit, target)
	check(draws == 0 and not unit.has_unit_action(), "No activation on pause")
	mission.toggle_tactical_pause()
	dispose(actors)


func check_competition() -> void:
	var actors := pair()
	var first: Node2D = actors[0]
	var target: Node2D = actors[1]
	var second := spawn(ARENA + Vector2(32, 30))
	start_grasp(first, target)
	start_grasp(second, target)
	first.unit_abilities.update(0.3)
	second.unit_abilities.update(0.3)
	check(target.grasp_holder == first and not second.has_unit_action() and draws == 2,
		"First contact wins while both lunges were committed")
	var third := spawn(ARENA + Vector2(40, 0))
	start_grasp(third, target)
	check(draws == 2 and not third.has_unit_action(), "A held target is ineligible for another activation")
	third._pursue_aggro_target(0.01)
	var hp: float = target.current_health
	third._on_encounter_attack_timer_timeout(target)
	check(target.current_health < hp and target.grasp_holder == first, "A second zombie can deal ordinary damage")
	first.unit_abilities.update(1.25)
	check(not target.is_restrained(), "Target is immediately free after release")
	third._pursue_aggro_target(0.01)
	third.unit_abilities.update(0.1)
	check(target.grasp_holder == third, "An independent zombie can grab immediately after release")
	first.unit_abilities.finish(first.unit_abilities._token)
	check(target.grasp_holder == third, "Old cleanup cannot release a new holder")
	dispose([first, second, third, target])


func check_combat() -> void:
	for role in ["peasant", "artisan", "guard", "priest", "priest_guard"]:
		var actors := pair(32.0, Vector2.LEFT, role)
		var unit: Node2D = actors[0]
		var target: Node2D = actors[1]
		start_grasp(unit, target)
		unit.unit_abilities.update(0.3)
		check(target.grasp_holder == unit and (role != "priest" or target.encounter_attack_timer.is_stopped()),
			"Human class " + role)
		unit.unit_abilities.update(0.94)
		check(unit.unit_abilities.phase == G.RELEASE and target.is_restrained()
			and (target._body_sprite == null or target._body_sprite.transform != target._grasp_pose),
			"Paired release for " + role)
		unit.unit_abilities.update(0.25)
		check(not target.is_restrained() and not unit.has_unit_action()
			and (target._body_sprite == null or target._body_sprite.is_physics_processing()),
			"Restored presentation for " + role)
		dispose(actors)
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	unit.apply_racial_effect(P.FURY, P.NODES[P.FURY].effects[0])
	unit.apply_racial_effect(P.DECAY, P.NODES[P.DECAY].effects[0])
	unit.infection_chance = 0.1
	var damage: float = unit.effective_attack_damage()
	var chance: float = unit.effective_infection_chance() * 1.25
	start_grasp(unit, target, [0.0, chance, chance - 0.0001])
	unit.unit_abilities.update(1.5)
	check(is_equal_approx(target.current_health, target.max_health - damage * 0.6)
		and target.infection_source == target.InfectionSource.ZOMBIE_COMBAT and draws == 3,
		"Racial damage and infection modifiers are applied once")
	check(is_equal_approx(unit.attack_cycle.cooldown_left, unit.effective_attack_interval()),
		"Full reset keeps attack frequency modifiers")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	target.current_health = 1.0
	var before: int = profile.state.virus
	start_grasp(unit, target)
	unit.unit_abilities.update(1.5)
	check(target.is_dead() and target.killed_by_player_monster and draws == 1
		and unit.unit_abilities._handlers[ID].attempts == 1 and profile.state.virus == before,
		"Lethal damage ends bites and preserves kill attribution without a reward")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	unit.infection_chance = 1.0
	target.current_health = 1.0
	start_grasp(unit, target)
	unit.unit_abilities.update(1.5)
	var clip := target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	var born: Node2D = mission._owned_zombies().back()
	check(target.is_converted() and profile.state.virus == before + 1 and unit.unit_abilities._handlers[ID].attempts == 1,
		"Infection precedes lethal damage and the conversion is credited once")
	dispose([unit, born])
	actors = pair(32.0, Vector2.LEFT)
	unit = actors[0]
	target = actors[1]
	unit.infection_chance = 0.4
	start_grasp(unit, target, [0.0, 0.99, 0.99, 0.99])
	unit.unit_abilities.update(1.5)
	check(draws == 4 and target.current_health == target.max_health and target.can_receive_player_infection(),
		"Failed bites do not draw infection samples")
	dispose(actors)


func check_building() -> void:
	var building: InteractiveBuilding = mission.buildings[0]
	building.set_physics_process(false)
	var unit := spawn(building.layout.exterior(25.0))
	var target := human(building.layout.interior(0, 12.0))
	target.interior_building = building
	target.building_task = building
	building.residents.append(target)
	unit.aggro_target = target
	draws = 0
	check(not unit.unit_abilities.try_combat_action(target) and draws == 0, "Room boundary rejects a grab")
	building.residents.erase(target)
	target.interior_building = null
	target.building_task = null
	building.door_closed = true
	building.door_hp = building.max_door_hp()
	building._refresh_entrance()
	await frames(2)
	check(not unit.unit_abilities.try_combat_action(target) and draws == 0, "Closed entrance blocks activation")
	building.door_closed = false
	building._refresh_entrance()
	await frames(2)
	start_grasp(unit, target)
	unit.unit_abilities.update(1.0)
	check(not target.is_restrained() and not unit.has_unit_action() and building.layout.depth(unit) > 0.0,
		"Open doorway does not bypass the building crossing reservation")
	dispose([unit, target])
	var point: Vector2 = building.layout.interior()
	var direction: Vector2 = building.layout.to_global(building.layout.across) - building.layout.global_position
	unit = spawn(point)
	target = human(point + direction * 24.0, direction)
	target.interior_building = building
	target.building_task = building
	building.residents.append(target)
	building._enter_monster(unit)
	building.set_physics_process(false)
	building._crossing = unit
	draws = 0
	samples.assign([0.0])
	building._update_battle(0.01)
	check(draws == 0 and not unit.has_unit_action(), "Reserved crossing has priority")
	building._crossing = null
	building._update_battle(0.01)
	unit.unit_abilities.update(0.25)
	var position: Vector2 = target.global_position
	building._update_battle(0.1)
	check(target.grasp_holder == unit and target.global_position == position and unit.interior_building == building
		and building.monsters.has(unit) and building.residents.has(target), "Room battle respects physical restraint")
	target._complete_conversion()
	var clip := target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	var born: Node2D = mission._owned_zombies().back()
	check(not unit.has_unit_action() and not target.is_restrained() and born.interior_building == building
		and building.monsters.has(born) and not building.residents.has(target), "Indoor conversion keeps room ownership")
	building.monsters.erase(unit)
	building.monsters.erase(born)
	dispose([unit, born])


func check_mass() -> void:
	var units: Array[Node2D] = []
	var humans: Array[Node2D] = []
	var allies: Array[Node2D] = []
	var active := 0
	var grips := 0
	var captured := 0
	var conflicts := 0
	var started := 0
	var samples_used := 0
	var spent := 0
	var peak := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 423
	var random := func(): return rng.randf()
	for i in 12:
		var point := ARENA + Vector2((i % 4) * 55 - 75, (i / 4) * 38 - 38)
		var target := human(point, Vector2.RIGHT, "guard" if i % 2 == 0 else "artisan")
		humans.append(target)
		for offset in [Vector2(-20, 0), Vector2(20, 0), Vector2(0, 20)]:
			var unit := spawn(point + offset)
			unit.aggro_target = target
			units.append(unit)
		allies.append(spawn(point + Vector2(-11, 0), P.FORMS[i % P.FORMS.size()]))
	await frames(2)
	for unit in units:
		unit.unit_abilities._sample = random
		unit._pursue_aggro_target(0.01)
		active += int(unit.has_unit_action())
		samples_used += unit.unit_abilities._handlers[ID]._event
	check(samples_used == 36 and active > 0 and active < 36, "Mixed crowd samples one roll per encounter")
	for unit in units:
		unit.unit_abilities.interrupt(&"test_end")
	dispose(units)
	units.clear()
	await frames(2)
	for target in humans:
		for offset in [Vector2(-20, 0), Vector2(20, 0)]:
			var unit := spawn(target.position + offset)
			unit.aggro_target = target
			units.append(unit)
			unit.unit_abilities._sample = func(): return 0.0
			unit._pursue_aggro_target(0.01)
			started += int(unit.has_unit_action())
	await frames(2)
	for tick in 90:
		var begin := Time.get_ticks_usec()
		var holding := 0
		for unit in units:
			unit.unit_abilities.update(1.0 / 60.0)
			holding += int(unit.unit_abilities.phase in [G.FRONT, G.REAR])
		var duration := Time.get_ticks_usec() - begin
		spent += duration
		peak = maxi(peak, duration)
		grips = maxi(grips, holding)
		if tick == 16:
			captured = holding
			await shot("mass")
	for target in humans:
		check(not target.is_restrained(), "Crowd leaves no holder")
	for unit in units:
		check(not unit.has_unit_action() and unit.unit_abilities._handlers[ID]._encounters.size() <= 1,
			"One local encounter record per zombie")
	conflicts = endings.count(&"unavailable")
	print("Crowd: 36 starts checked, %d activations, %d forced starts, %d simultaneous grips, %d at capture, %d conflicts, %d us / 90 steps, peak %d us" %
		[active, started, grips, captured, conflicts, spent, peak])
	check(started == 24 and grips == 12 and conflicts == 12, "Crowd supports one restraint per human")
	dispose(humans)
	for unit in units:
		unit.unit_abilities.update(0.1)
		check(unit.unit_abilities._handlers[ID]._encounters.is_empty(), "Freed targets leave no history")
	dispose(units)
	dispose(allies)


func check_timing_and_live_combat() -> void:
	var actors := pair(7.8)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var runtime = unit.unit_abilities
	var visual = unit._ordinary_visual
	unit._pursue_aggro_target(0.0)
	unit.attack_cycle.spend(0.01, 0.0)
	start_grasp(unit, target)
	check(visual.grasp_phase == G.LUNGE and unit.attack_cycle.is_stopped(), "Activation cancels the previous windup")
	runtime.update(0.199)
	check(target.is_restrained() and target.unit_vision.facing_angle() == 0.0 and outcomes.is_empty()
		and visual.grasp_phase == G.REAR and not target._body_sprite.is_physics_processing(), "Physical contact freezes the victim pose")
	target.unit_vision.face_for_pose(Vector2.LEFT)
	check(target.unit_vision.facing_angle() == 0.0, "A new pose cannot turn the restrained human")
	var before: float = target.current_health
	unit._on_encounter_attack_timer_timeout(target)
	check(target.current_health == before, "Stale normal impact cannot hit during restraint")
	for index in 3:
		var offset: float = U.DEFINITIONS[ID].parameters.bite_offsets[index]
		runtime.update(offset - runtime.phase_elapsed - 0.001)
		check(outcomes.size() == index, "No early bite at %.3f" % (offset - 0.001))
		runtime.update(0.001)
		check(outcomes.size() == index + 1 and visual.grasp_reaction == &"bitten",
			"One bite and its presentation at %.2f" % offset)
	runtime.update(0.199)
	check(target.is_restrained() and outcomes.size() == 3, "Grip remains active at 0.999 seconds")
	runtime.update(0.001)
	check(runtime.phase == G.RELEASE and target.is_restrained() and visual.grasp_phase == G.RELEASE
		and runtime.owns_motion and runtime.owns_attacks, "At one second the separate release begins")
	var holder_position: Vector2 = unit.global_position
	var victim_position: Vector2 = target.global_position
	var hp: float = target.current_health
	runtime.update(0.125)
	check(unit.global_position == holder_position and target.global_position == victim_position
		and visual.position.x < 0 and target._body_sprite.position.x < target._grasp_pose.origin.x,
		"Push and recoil move only the two sprites")
	await shot("release")
	runtime.update(0.124)
	check(target.is_restrained() and outcomes.size() == 3 and target.current_health == hp and draws == 1,
		"No more bites or rolls up to 1.249 seconds")
	runtime.update(0.001)
	check(not target.is_restrained() and visual.grasp_phase == &"" and target._body_sprite.is_physics_processing()
		and endings == [&"completed"] and is_equal_approx(unit.attack_cycle.cooldown_left, unit.effective_attack_interval()),
		"At 1.25 seconds release restores animation and the full interval")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	unit.aggro_target = null
	var orders: Array[Node2D] = [target]
	samples.assign([0.0])
	unit.issue_player_attack_order(orders)
	unit.set_physics_process(true)
	target.set_physics_process(true)
	await frames(24)
	check(target.is_restrained() and unit.has_unit_action() and draws == 1, "Real physics ticks initiate grasp from a player attack")
	await frames(75)
	check(not target.is_restrained() and endings == [&"completed"] and outcomes.size() == 3
		and unit.aggro_target == target and not unit.attack_cycle.is_stopped() and draws == 1,
		"Ordinary pursuit resumes without another roll on the same target")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	start_grasp(unit, target)
	unit.position.y += 6.0
	unit.unit_abilities.update(0.1)
	check(endings == [&"displaced"] and unit.position.y == ARENA.y + 6.0, "Forced displacement cannot redirect the lunge")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	start_grasp(unit, target)
	unit.unit_abilities.update(0.3)
	unit.position.y += 24.0
	unit.unit_abilities.update(0.3)
	check(endings == [&"separated"] and not target.is_restrained() and outcomes.is_empty(),
		"Displacing the holder breaks the grip before the next bite")
	dispose(actors)


func check_real_obstacles_and_orders() -> void:
	var actors := pair(40.0)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	start_grasp(unit, target)
	var section := BARRICADE.new()
	section.length = 38.0
	section.rotation = PI * 0.5
	section.position = ARENA + Vector2(20, 0)
	mission.add_child(section)
	section.build(section.max_hp)
	await frames(2)
	unit.unit_abilities.update(1.0)
	check(section.hp == section.max_hp and endings == [&"obstructed"] and unit.position.x < section.position.x,
		"Real barricade stops the sweep and takes no damage")
	dispose([unit, target, section])
	actors = pair()
	unit = actors[0]
	target = actors[1]
	var other := human(ARENA + Vector2(80, 0))
	start_grasp(unit, target)
	var orders: Array[Node2D] = [other]
	unit.issue_player_attack_order(orders)
	other.queue_free()
	unit.unit_abilities.update(1.5)
	check(not unit.has_player_order and unit.priority_targets.is_empty() and unit.aggro_target == null,
		"Invalid pending target falls back to hold")
	dispose([unit, target])
	actors = pair()
	unit = actors[0]
	target = actors[1]
	var building: InteractiveBuilding = mission.buildings[0]
	start_grasp(unit, target)
	unit.issue_player_building_order(building)
	check(not building.attackers.has(unit) and unit.has_unit_action(), "Assault waits for the maneuver")
	unit.unit_abilities.interrupt(&"stun")
	check(building.attackers.has(unit) and unit.building_task == building, "Assault resumes on release")
	building.cancel_assault(unit)
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	unit.issue_attack_move_order(ARENA + Vector2(160, 0))
	unit.aggro_candidates.append(target)
	samples.assign([0.0])
	unit._physics_process(0.01)
	check(unit.has_unit_action() and unit.attack_move != null and unit.unit_abilities.target == target,
		"Attack Move selects the target before the grasp")
	unit.unit_abilities.update(1.5)
	check(unit.attack_move != null and unit.target_position == ARENA + Vector2(160, 0),
		"Attack Move retains its original destination")
	dispose(actors)


func run() -> void:
	seed(423)
	capture = "--capture-grasp" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	await check_availability()
	check_activation()
	await check_lunge()
	await check_bites()
	check_orientation()
	check_infections()
	await check_defense()
	await check_interruptions()
	check_orders_and_pause()
	check_competition()
	check_combat()
	await check_timing_and_live_combat()
	await check_real_obstacles_and_orders()
	await check_building()
	await check_mass()
	var actors := pair()
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	start_grasp(unit, target)
	var runtime = unit.unit_abilities
	runtime.update(0.3)
	mission.queue_free()
	await frames(3)
	check(runtime.actor == null and runtime.active_id.is_empty() and endings.size() == 1, "Teardown releases the action once")
	DirAccess.remove_absolute(profile.path)
	print("Hungry Grasp: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
