# Godot --headless --path . --script res://tests/horde_fury_validation.gd --fixed-fps 60
extends "res://tests/hungry_grasp_validation.gd"

const FURY_ID := U.HORDE_FURY
const HINTS := preload("res://scripts/zombie_perk_hints.gd")
const FULL := P.NODES[P.FURY].effects[4]
var enabled: BUILD
var disabled: BUILD


func fury(unit: Node2D):
	return unit.unit_abilities._handlers[FURY_ID]


func check_unlock() -> void:
	await check_availability()
	var draft := profile.begin_edit()
	draft.invest_unit("", 49)
	check(profile.apply(draft) == OK, "Apply 99 Virus")
	disabled = BUILD.new(profile.state, 7.8, true)
	draft = profile.begin_edit()
	draft.invest_unit("", 1)
	check(BUILD.new(profile.state, 7.8, true).unlocked_unit_abilities("") == [ID], "Draft 100 stays hidden")
	check(profile.apply(draft) == OK, "Apply 100 Virus")
	enabled = BUILD.new(profile.state, 7.8, true)
	mission.mission_build = disabled
	var unit := spawn()
	unit.unit_abilities.update(2.0)
	check(unit.unit_abilities._handlers.keys() == [ID] and mission.horde_fury_grid == null
		and unit.effective_attack_damage() == 21.0, "99 has only Grasp and no spatial work")
	unit.free()
	mission.mission_build = enabled
	var hint := HINTS.unit_ability(FURY_ID, "Обычный зомби")
	check(hint.stats.size() == 8 and "100" not in hint.note and hint.icon != null, "Published passive hint")
	for skin in 4:
		unit = spawn(ARENA, U.BASIC, skin)
		check(unit.unit_abilities._handlers.keys() == [ID, FURY_ID] and fury(unit).allies == 0
			and unit._ordinary_visual.horde_fury_glow == 0.0, "New Basic appearance %d starts at zero" % skin)
		unit.free()
	var full := BUILD.new(profile.state, 7.8, true, {U.BASIC: 150})
	check(full._unit_snapshot[U.BASIC].keys() == [ID, FURY_ID, U.DEATH_IS_NOT_THE_END] and full.abilities.is_empty(),
		"150 adds resurrection without using a slot")
	var locked := P._fresh_state()
	locked.categories[P.UNIT_DEVELOPMENT] = {"invested_by_form": {U.BASIC: 100}}
	check(BUILD.new(locked, 7.8, true)._unit_snapshot.is_empty(), "Locked category rejects stale totals")


func group_at(point: Vector2, number: int) -> Array:
	var actors := []
	for i in number:
		actors.append(spawn(point + Vector2((i % 5 - 2) * 18, (i / 5 - 2) * 20), "", i % 4))
	return actors


func check_numbers() -> void:
	var unit := spawn()
	var visual = unit._ordinary_visual
	var neighbors := []
	var speed: float = unit.movement_speed()
	var infection: float = unit.effective_infection_chance()
	var interval: float = unit.effective_attack_interval()
	var health: float = unit.max_health
	var rewards: int = mission.mission_build.virus_earned
	for amount in [0, 1, 2, 5, 10, 15, 19, 20, 21, 50, 0]:
		while neighbors.size() < amount:
			neighbors.append(spawn(ARENA + Vector2(18, 0), "", neighbors.size() % 4))
		while neighbors.size() > amount:
			neighbors.pop_back().free()
		await physics_frame
		unit.unit_abilities.update(1.0)
		var count := mini(amount, 20)
		var bonus := count * 0.005
		var passive = fury(unit)
		check(passive.allies == count and is_equal_approx(passive.outgoing, bonus)
			and is_equal_approx(passive.reduction, bonus) and is_equal_approx(visual.horde_fury_glow, count / 20.0),
			"Count, both modifiers and intensity at %d" % amount)
		check(is_equal_approx(unit.effective_attack_damage(), 21.0 * (1.0 + bonus))
			and is_equal_approx(unit.unit_abilities.incoming_reduction(0.0, false), bonus)
			and unit.attack_damage == 21.0 and unit.movement_speed() == speed and unit.max_health == health
			and unit.effective_infection_chance() == infection and unit.effective_attack_interval() == interval
			and mission.mission_build.virus_earned == rewards, "Combat values and unchanged stats at %d" % amount)
		print("Allies %d: damage %.3f, reduction %.3f, glow %.2f" % [
			amount, unit.effective_attack_damage(), passive.reduction, visual.horde_fury_glow])
	check(visual.material == null and unit.effective_attack_damage() == 21.0, "Return to zero removes glow and drift")
	dispose([unit])


func check_neighbors() -> void:
	var unit := spawn()
	var nearby := spawn(ARENA + Vector2(100, 0))
	var outside := spawn(ARENA + Vector2(100.01, 0))
	var actors := [unit, nearby, outside]
	for form in P.FORMS:
		var other := spawn(ARENA + Vector2(0, 24), form)
		check(other.unit_abilities == null, "No passive for " + form)
		actors.append(other)
	var hostile := spawn(ARENA + Vector2(0, -20))
	hostile.remove_from_group("player_units")
	actors.append(hostile)
	var dead := spawn(ARENA + Vector2(20, 0))
	dead._die()
	actors.append(dead)
	var removed := spawn(ARENA + Vector2(-20, 0))
	removed.queue_free()
	var person := human(ARENA + Vector2(0, 16))
	check(person.apply_player_infection(20.0), "Unconverted infected resident")
	actors.append(person)
	var sibling := Node2D.new()
	root.add_child(sibling)
	var foreign := ZOMBIE.instantiate()
	foreign.position = ARENA
	sibling.add_child(foreign)
	foreign.set_physics_process(false)
	var barrier := BARRICADE.new()
	barrier.length = 38.0
	barrier.rotation = PI * 0.5
	barrier.position = ARENA + Vector2(40, 0)
	mission.add_child(barrier)
	barrier.build(barrier.max_hp)
	actors.append(barrier)
	nearby.unit_vision.radius = 80.0
	await frames(2)
	unit.unit_abilities.update(1.0)
	nearby.unit_abilities.update(1.0)
	check(fury(unit).allies == 1 and fury(nearby).allies == 1 and unit.unit_vision.radius == 200.0,
		"Boundary behind barricade, mixed forms, other mission, hostile, dead and infected excluded")
	outside.position += Vector2(30, 0)
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.zoom = Vector2.ONE * 2.0
	await physics_frame
	unit.unit_abilities.update(1.0)
	nearby.unit_abilities.update(1.0)
	check(fury(unit).allies == 1 and fury(nearby).allies == 1, "Camera independent, short radius includes neighbor")
	outside.position += Vector2(20, 0)
	await physics_frame
	nearby.unit_abilities.update(1.0)
	check(fury(nearby).allies == 0 and fury(unit).allies == 1, "No mutual radius requirement")
	unit.unit_vision.radius = 310.0
	await physics_frame
	unit.unit_abilities.update(1.0)
	check(fury(unit).allies == 2 and not mission.developer_vision, "Effective vision expands query without revealing units")
	camera.zoom = Vector2.ONE * 6.0
	dispose(actors)
	sibling.free()
	var building: InteractiveBuilding = mission.buildings[0]
	unit = spawn(building.layout.interior())
	building._enter_monster(unit)
	nearby = spawn(unit.global_position + Vector2(24, 0))
	await physics_frame
	unit.unit_abilities.update(1.0)
	nearby.unit_abilities.update(1.0)
	check(unit.interior_building == building and nearby.interior_building == null
		and fury(unit).allies == 1 and fury(nearby).allies == 1, "World distance across room boundary")
	building.monsters.erase(unit)
	dispose([unit, nearby])


func check_timing() -> void:
	var unit := spawn()
	var neighbors := group_at(ARENA, 20)
	await physics_frame
	var runtime = unit.unit_abilities
	var passive = fury(unit)
	var visual = unit._ordinary_visual
	runtime.update(0.6)
	mission.toggle_tactical_pause()
	runtime.update(4.0)
	unit.issue_attack_move_order(ARENA + Vector2(120, 0))
	check(passive._elapsed == 0.6 and passive.allies == 0 and unit.attack_move != null, "Initial pause and command")
	mission.toggle_tactical_pause()
	runtime.update(0.399)
	check(passive.allies == 0 and visual.material == null, "No early calculation even in dense horde")
	runtime.update(0.001)
	check(passive.allies == 20 and visual.horde_fury_glow == 1.0 and not unit.has_unit_action()
		and not unit.blocks_unit_motion() and not unit.blocks_unit_attacks(), "First second, no action ownership")
	for i in 5:
		neighbors[i].position += Vector2(250, 0)
	runtime.update(0.45)
	mission.toggle_tactical_pause()
	runtime.update(3.0)
	check(passive._elapsed == 0.45 and visual.horde_fury_glow == 1.0, "Pause freezes recurring interval and glow")
	mission.toggle_tactical_pause()
	await physics_frame
	runtime.update(0.549)
	check(passive.allies == 20 and is_equal_approx(unit.effective_attack_damage(), 23.1), "Cached before next sample")
	runtime.update(0.001)
	check(passive.allies == 15 and is_equal_approx(visual.horde_fury_glow, 0.75), "20 to 15 at exactly two seconds")
	neighbors[5]._die()
	check(passive.allies == 15, "Neighbor death is cached")
	await physics_frame
	runtime.update(2.25)
	check(passive.allies == 14 and is_equal_approx(passive._elapsed, 0.25), "Long delta samples current world and carries time")
	unit._die()
	check(passive.allies == 0 and passive.outgoing == 0.0 and passive.reduction == 0.0 and visual.material == null,
		"Death clears passive immediately")
	runtime.death()
	runtime.update(1.0)
	check(passive.allies == 0 and passive._elapsed == 0.0, "Dead actor stays inactive")
	dispose(neighbors + [unit])


func check_damage() -> void:
	var unit := spawn()
	var actors := group_at(ARENA, 20)
	var bonuses := BUILD.passive_bonuses(profile.state, "")
	bonuses.damage = P.NODES[P.MUSCLES].damage_per_level * 5
	bonuses.ranged_reduction = P.NODES[P.TISSUES].ranged_reduction_per_level * 5
	BUILD.apply_combat_passives(unit, bonuses)
	unit.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[4])
	unit.apply_racial_effect(P.FURY, FULL)
	var interval: float = unit.effective_attack_interval()
	var speed: float = unit.movement_speed()
	var health: float = unit.max_health
	unit._advance_fury(1.0)
	check(is_equal_approx(unit.current_health, health * 0.98) and is_equal_approx(unit.effective_attack_damage(), 26.88),
		"Corpse Fury without allies costs 2% and adds to Muscles")
	await physics_frame
	unit.unit_abilities.update(1.0)
	unit._advance_fury(1.0)
	check(is_equal_approx(unit.current_health, health * 0.96) and is_equal_approx(unit.effective_attack_damage(), 28.98)
		and unit.effective_attack_interval() == interval and unit.movement_speed() == speed,
		"Muscles 10%, Corpse Fury 18%, Horde Fury 10% and unchanged cost")
	unit.entrance_damage_bonus = 0.2
	check(is_equal_approx(unit.entrance_damage(), 28.98 * 1.2), "Structure multiplier follows additive group")
	unit.current_health = health
	unit.take_damage(100.0)
	check(is_equal_approx(unit.current_health, health - 67.0), "Melee 23% + 10%")
	unit.current_health = health
	unit.take_projectile_damage(100.0, Vector2.RIGHT)
	check(is_equal_approx(unit.current_health, health - 57.0), "Ranged 23% + 10% + 10%")
	unit.damage_reduction = 0.95
	unit.take_damage(100.0)
	check(is_equal_approx(unit.current_health, health - 57.0), "Existing zero floor")
	unit.damage_reduction = 0.23
	unit._expire_racial_effect(P.FURY)
	check(is_equal_approx(unit.effective_attack_damage(), 25.2), "Muscles and Horde Fury without Corpse Fury")
	unit.apply_racial_effect(P.FURY, FULL)
	unit.current_health = health * 0.02
	unit._advance_fury(1.0)
	check(unit.is_dead and fury(unit).allies == 0 and unit.current_health == 0.0, "Lethal direct expenditure")
	dispose(actors + [unit])


func check_ordinary_attack() -> void:
	var actors := pair(16.0, Vector2.LEFT)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	var allies := group_at(ARENA - Vector2(48, 0), 20)
	await physics_frame
	unit.unit_abilities.update(1.0)
	check(unit.engage_defender(target), "Ordinary encounter with Horde Fury")
	var hp: float = target.current_health
	unit._on_encounter_attack_timer_timeout(target)
	check(is_equal_approx(target.current_health, hp - 23.1) and not unit.has_unit_action()
		and fury(unit)._elapsed == 0.0, "One ordinary hit uses cached damage once without a new sample")
	var visual = unit._ordinary_visual
	var prior: ShaderMaterial = visual._eye_material
	for i in 15:
		allies[i].position += Vector2(300, 0)
	await physics_frame
	unit.unit_abilities.update(1.0)
	check(fury(unit).allies == 5 and visual._eye_material == prior and is_equal_approx(visual.horde_fury_glow, 0.25),
		"20 to 5 updates the same material")
	unit.is_brute = true
	unit.unit_abilities.update(0.01)
	check(fury(unit).allies == 0 and visual.material == null and unit.effective_attack_damage() == 21.0,
		"Loss of Basic eligibility clears only the passive")
	dispose(actors + allies)


func check_grasp() -> void:
	var actors := pair(32.0, Vector2.LEFT)
	var unit: Node2D = actors[0]
	var target: Node2D = actors[1]
	target.position = ARENA + Vector2(22, 22)
	var allies := group_at(ARENA - Vector2(48, 0), 20)
	var runtime = unit.unit_abilities
	var hp: float = target.current_health
	await physics_frame
	for ally in allies:
		ally.unit_abilities.update(1.0)
	runtime.update(1.0)
	runtime.update(0.45)
	start_grasp(unit, target, [0.149, 0.0, 0.0, 0.0])
	check(runtime.phase == G.LUNGE and fury(unit).allies == 20 and unit._ordinary_visual.material != null,
		"Passive remains visible during lunge")
	runtime.update(0.3)
	check(runtime.phase == G.FRONT and unit._ordinary_visual.material != null, "Front restraint retains eyes")
	if capture:
		var camera: Camera2D = mission.get_node("Camera2D")
		camera.global_position = ARENA + Vector2(-20, 0)
		camera.zoom = Vector2.ONE * 4.5
		camera.force_update_scroll()
		mission.mission_hud.refresh_units()
		await shot("fury_grasp")
	var health: float = unit.current_health
	target._on_encounter_attack_timer_timeout(unit)
	check(is_equal_approx(unit.current_health, health - target.attack_damage * 0.9), "Counterattack mitigated once")
	runtime.update(0.22)
	check(outcomes == [&"bitten"] and is_equal_approx(target.current_health, hp - 4.62), "First bite 20% of 23.1")
	dispose(allies)
	unit.issue_attack_move_order(ARENA + Vector2(180, 0))
	await physics_frame
	runtime.update(0.30)
	check(fury(unit).allies == 0 and outcomes.size() == 2 and is_equal_approx(target.current_health, hp - 4.62 - 4.2),
		"Scheduled update between bites removes bonus once")
	runtime.update(0.3)
	check(outcomes.size() == 3 and is_equal_approx(target.current_health, hp - 4.62 - 8.4)
		and target.is_restrained(), "Third bite uses current damage")
	runtime.update(0.3)
	check(runtime.phase == G.RELEASE and unit._ordinary_visual.material == null, "Zero bonus stays dark in release")
	runtime.update(0.25)
	check(not unit.has_unit_action() and not target.is_restrained() and unit.attack_move != null
		and is_equal_approx(unit.attack_cycle.cooldown_left, unit.effective_attack_interval()), "Release and deferred order")
	dispose(actors)
	actors = pair()
	unit = actors[0]
	target = actors[1]
	var ally := spawn(ARENA + Vector2(-30, 0))
	await physics_frame
	unit.unit_abilities.update(1.0)
	start_grasp(unit, target)
	unit.unit_abilities.update(0.3)
	unit.unit_abilities.interrupt(&"stun")
	check(not target.is_restrained() and fury(unit).allies == 1 and not unit.has_unit_action(),
		"Interrupt releases only active action")
	dispose(actors + [ally])


func check_conversion() -> void:
	var unit := spawn()
	var target := human(ARENA + Vector2(24, 0))
	await physics_frame
	unit.unit_abilities.update(1.0)
	target._complete_conversion()
	var clip := target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	var born: Node2D = mission._owned_zombies().back()
	born.set_physics_process(false)
	check(born != unit and fury(born).allies == 0 and fury(unit).allies == 0, "Conversion starts empty and preserves cache")
	await physics_frame
	born.unit_abilities.update(0.999)
	unit.unit_abilities.update(1.0)
	check(fury(born).allies == 0 and fury(unit).allies == 1, "Independent clocks after conversion")
	born.unit_abilities.update(0.001)
	check(fury(born).allies == 1, "Converted zombie waits full second")
	dispose([unit, born])


func check_live_steps() -> void:
	var unit := spawn()
	var ally := spawn(ARENA + Vector2(0, -35))
	await physics_frame
	unit.navigation_agent.avoidance_enabled = true
	unit.set_physics_process(true)
	ally.set_physics_process(true)
	await frames(59)
	check(fury(unit).allies == 0 and fury(ally).allies == 0, "59 completed physics steps")
	await physics_frame
	check(fury(unit).allies == 1 and fury(ally).allies == 1, "60 completed physics steps")
	var selected: Array[Node] = [unit]
	mission.horde_commands.issue_attack_move(ARENA + Vector2(155, 0), 24.0, selected)
	await frames(24)
	print("Live march: ", unit.global_position, " destination ", unit.target_position)
	check(unit.attack_move != null and unit.global_position.x > ARENA.x and not unit.has_unit_action(),
		"Live Attack Move advances while empowered")
	var prior: float = fury(unit)._elapsed
	mission.toggle_tactical_pause()
	await frames(12)
	check(fury(unit)._elapsed == prior and is_equal_approx(unit._ordinary_visual.horde_fury_glow, 0.05),
		"World pause preserves cache")
	mission.toggle_tactical_pause()
	dispose([unit, ally])


func check_turnover() -> void:
	var actors := group_at(ARENA, 21)
	var center: Node2D = actors[0]
	await physics_frame
	center.unit_abilities.update(1.0)
	for i in range(1, 11):
		actors[i]._die()
	for i in 10:
		var resident_node := human(ARENA + Vector2(i * 3, 10))
		mission._spawn_converted_resident(resident_node, resident_node.global_position, "")
		var born: Node2D = mission._owned_zombies().back()
		born.set_physics_process(false)
		actors.append(born)
	check(fury(center).allies == 20 and fury(actors.back()).allies == 0, "Ten deaths and conversions preserve independent caches")
	await physics_frame
	center.unit_abilities.update(1.0)
	actors.back().unit_abilities.update(1.0)
	check(fury(center).allies == 20 and fury(actors.back()).allies == 20, "Replacements count after the next interval")
	dispose(actors)


func check_visuals() -> void:
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.global_position = ARENA + Vector2(16, 15)
	camera.zoom = Vector2.ONE * 4.5
	camera.force_update_scroll()
	var units := []
	for skin in 4:
		var actor := spawn(ARENA + Vector2(24 * skin, 0), "", skin)
		units.append(actor)
		var sprite = actor._ordinary_visual
		sprite.set_physics_process(false)
		sprite.set_horde_fury_glow(0.5)
		var positions := 0
		for direction in 8:
			sprite._direction = direction
			sprite._show_turn()
			if (sprite.material != null) == (direction in [0, 1, 2, 6, 7]):
				positions += 1
			if direction % 2 == 0:
				continue
			for row in 9:
				for frame in 6:
					sprite._show_cycle(row, frame)
					if (sprite.material != null) == (direction in [1, 7] and row < 7):
						positions += 1
		check(positions == 224, "All directions, turns and clips of appearance %d" % skin)
		for phase in [G.LUNGE, G.FRONT, G.REAR, G.RELEASE]:
			sprite.show_grasp(phase, Vector2(1, 1).normalized(), 0.5, &"bitten")
			check(sprite.material != null and sprite.horde_fury_glow == 0.5, "Eyes follow %s on skin %d" % [phase, skin])
		sprite.end_grasp(&"completed")
		sprite._direction = 1
		sprite._show_turn()
	check(units[0]._ordinary_visual.material != units[1]._ordinary_visual.material, "Per-actor intensity")
	dispose(units)
	for amount in [0, 5, 10, 20]:
		var group := group_at(ARENA + Vector2(16, 12), amount + 1)
		if amount == 0:
			group[0].position = ARENA + Vector2(16, 0)
		elif amount == 5:
			for i in 6:
				group[i].position = ARENA + Vector2((i % 3 - 1) * 24 + 16, (i / 3) * 28 - 14)
		elif amount == 10:
			for i in 11:
				group[i].position = ARENA + Vector2((i % 4 - 1.5) * 20 + 16, (i / 4 - 1) * 25)
		elif amount == 20:
			for i in 21:
				group[i].position = ARENA + Vector2((i % 5 - 2) * 15 + 16, (i / 5 - 2) * 18 + 12)
			group[20].position = ARENA + Vector2(16, 48)
		await physics_frame
		for actor in group:
			actor.unit_abilities.update(1.0)
			var sprite = actor._ordinary_visual
			sprite.set_physics_process(false)
			sprite._direction = 1
			sprite._show_turn()
		check(group.all(func(actor): return fury(actor).allies == amount), "Capture group %d" % amount)
		mission.mission_hud.refresh_units()
		await shot("fury_%d" % amount)
		dispose(group)
	var group := group_at(ARENA, 21)
	camera.zoom = Vector2.ONE * 4.0
	camera.global_position = ARENA + Vector2(42, 0)
	camera.force_update_scroll()
	var edge := spawn(ARENA + Vector2(124, 0))
	edge._ordinary_visual._direction = 7
	edge._ordinary_visual._show_turn()
	await physics_frame
	for actor in group + [edge]:
		actor.unit_abilities.update(1.0)
	check(fury(group[0]).allies == 20 and fury(edge).allies < 20 and fury(edge).allies > 0,
		"Different local intensity in one horde")
	print("Edge allies: ", fury(edge).allies)
	mission.mission_hud.refresh_units()
	await shot("fury_edge")
	dispose(group + [edge])
	camera.zoom = Vector2.ONE * 6.0
	camera.global_position = ARENA + Vector2(16, 0)
	camera.force_update_scroll()


func check_crowd(size: int, layout: String, active: bool) -> void:
	mission.mission_build = enabled if active else disabled
	var units := []
	var basic := []
	var memory := OS.get_static_memory_usage()
	for i in size:
		var point := ARENA + Vector2((i % 15) * 14, (i / 15) * 19)
		var form := ""
		if layout == "wide":
			point = ARENA + Vector2((i % 15) * 125, (i / 15) * 125)
		elif layout == "mixed":
			point += Vector2((i / 50) * 320, 0)
			if i % 4 == 0:
				form = P.FORMS[(i / 4) % 3]
		var unit := spawn(point, form, i % 4)
		units.append(unit)
		if form.is_empty():
			unit._ordinary_visual.set_physics_process(false)
			basic.append(unit)
	await frames(2)
	var added := OS.get_static_memory_usage() - memory
	var total := 0
	var peak := 0
	var due := 0
	var batches := 0
	var changed := 0
	var previous := {}
	var queried := 0
	var valid := true
	for tick in 120:
		await physics_frame
		if tick == 60 and layout == "mixed":
			for i in 12:
				basic[i].position += Vector2(220, 0)
			for i in range(12, 24):
				basic[i]._die()
		var start := Time.get_ticks_usec()
		for actor in units:
			actor._physics_process(1.0 / 60.0)
		var elapsed := Time.get_ticks_usec() - start
		total += elapsed
		peak = maxi(peak, elapsed)
		if tick % 60 == 59:
			due += elapsed
			if active:
				batches += int(mission.horde_fury_grid._frame == Engine.get_physics_frames())
			for actor in basic:
				if not actor.is_alive():
					continue
				var expected := 0
				for other in basic:
					if other != actor and other.is_alive() and actor.global_position.distance_squared_to(other.global_position) <= 10000.0:
						expected += 1
				if active:
					queried += 1
					var state = fury(actor)
					valid = valid and state.allies == mini(expected, 20)
					if state.allies != previous.get(actor, 0):
						changed += 1
					previous[actor] = state.allies
				else:
					valid = valid and actor._ordinary_visual.horde_fury_glow == 0.0
	check(valid and batches == (2 if active else 0), "Crowd oracle %d %s %s" % [size, layout, active])
	var passive_cost := 0
	if active:
		await physics_frame
		var start := Time.get_ticks_usec()
		for actor in basic:
			if actor.is_alive():
				fury(actor).update(actor.unit_abilities, 1.0)
		passive_cost = Time.get_ticks_usec() - start
	print("Crowd %d %s %s: 120 steps %d us, peak %d us, due %d us, %d queries, %d batches, %d changes, %d bytes, extra passive batch %d us" %
		[size, layout, active, total, peak, due, queried, batches, changed, added, passive_cost])
	dispose(units)
	await frames(2)


func run() -> void:
	seed(423)
	capture = "--capture-fury" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	await check_unlock()
	await check_visuals()
	await check_numbers()
	await check_neighbors()
	await check_timing()
	await check_damage()
	await check_ordinary_attack()
	await check_grasp()
	await check_conversion()
	await check_live_steps()
	await check_turnover()
	capture = false
	await check_mass()
	for size in [25, 50, 100, 200]:
		for active in [false, true]:
			await check_crowd(size, "dense", active)
	for layout in ["wide", "mixed"]:
		for active in [false, true]:
			await check_crowd(200, layout, active)
	mission.mission_build = enabled
	var unit := spawn()
	var ally := spawn(ARENA + Vector2(20, 0))
	await physics_frame
	var runtime = unit.unit_abilities
	var passive = fury(unit)
	runtime.update(1.0)
	check(passive.allies == 1, "Teardown starts with active bonus")
	mission.queue_free()
	await frames(3)
	runtime.shutdown()
	check(runtime.actor == null and passive.allies == 0 and passive.outgoing == 0.0 and passive.reduction == 0.0
		and not is_instance_valid(ally), "Idempotent teardown")
	DirAccess.remove_absolute(profile.path)
	print("Horde Fury: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
