extends SceneTree

const P = preload("res://scripts/zombie_progression.gd")
const BUILD = preload("res://scripts/zombie_mission_build.gd")
const ZOMBIE = preload("res://scenes/zombie.tscn")
const MAIN = preload("res://scenes/main.tscn")
const BARRICADE = preload("res://scripts/last_stand_barricade.gd")
const ARCHIVE = preload("res://scripts/unit_archive_catalog.gd")
var checks := 0
var failures := 0
var save_path := "user://zombie_expansion_%s.cfg" % OS.get_process_id()


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(description)
	else:
		print("PASS: ", description)


func buy(draft: P.Draft, id: String, rank: int) -> void:
	while P.level(draft.build, id) < rank:
		var before := P.level(draft.build, id)
		draft.purchase(id)
		if P.level(draft.build, id) == before:
			check(false, "Could not purchase " + id)
			break


func spawn_form(runtime: BUILD, form: String) -> Node2D:
	var found := false
	for value in 1000:
		seed(value)
		if P.choose_form(runtime.build, randf()) == form:
			seed(value)
			found = true
			break
	check(found, "Found deterministic conversion roll for " + form)
	var unit := ZOMBIE.instantiate()
	if form.is_empty():
		runtime.prepare_zombie(unit, false)
	runtime.prepare_zombie(unit, true)
	root.add_child(unit)
	unit.set_physics_process(false)
	return unit


func check_combat_passives() -> void:
	var profile := P.new(save_path)
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.adjust_virus(752 - draft.build.virus)
	for rank in [1, 2, 3]:
		draft.purchase(P.FLESH)
		for id in [P.MUSCLES, P.TISSUES]:
			var required := 2 if id == P.MUSCLES else 3
			check(P.is_revealed(draft.build, id) == (rank >= required), "Flesh %d reveals %s at the correct rank" % [rank, id])
			if rank < required:
				var before: int = draft.build.virus
				draft.purchase(id)
				check(draft.build.virus == before and P.level(draft.build, id) == 0, "Missing prerequisite blocks " + id)
	var unit := ZOMBIE.instantiate()
	root.add_child(unit)
	unit.set_physics_process(false)
	var costs := [20, 40, 65, 95, 130]
	for rank in range(6):
		if rank > 0:
			for id in [P.TISSUES, P.MUSCLES]:
				var cost: int = costs[rank - 1]
				var before: int = draft.build.virus
				draft.build.virus = cost - 1
				draft.purchase(id)
				check(draft.build.virus == cost - 1 and P.level(draft.build, id) == rank - 1, "Insufficient Virus blocks " + id)
				draft.build.virus = before
				draft.purchase(id)
				check(draft.build.virus == before - cost and P.level(draft.build, id) == rank, "Exact cost for %s rank %d" % [id, rank])
				draft.assign(id, 0)
		var runtime := BUILD.new(draft.build, 7.8, true)
		for form in ["", P.BRUTE, P.HOUND, P.CARRIER]:
			var fresh := ZOMBIE.instantiate()
			runtime.prepare_zombie(fresh, false, form)
			var base: Dictionary = BUILD.BALANCE.ZOMBIES[form]
			check(is_equal_approx(fresh.attack_damage, base.damage * (1.0 + rank * 0.02))
				and is_equal_approx(fresh.ranged_damage_reduction, rank * 0.02),
				"Form %s receives both passives once at rank %d" % [form if form else "ordinary", rank])
			fresh.free()
		unit.attack_damage = 100.0
		unit.current_health = 180.0
		BUILD.apply_combat_passives(unit, BUILD.passive_bonuses(draft.build, ""))
		unit.take_projectile_damage(100.0, Vector2.RIGHT)
		check(is_equal_approx(unit.attack_damage, 100.0 + 2.0 * rank)
			and is_equal_approx(180.0 - unit.current_health, 100.0 - 2.0 * rank), "Normalized attack and projectile at rank %d" % rank)
		unit.current_health = 180.0
		unit.take_damage(100.0, Vector2.RIGHT, true)
		check(unit.current_health == 80.0, "Melee ignores Tissues at rank %d" % rank)
	unit.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[4])
	unit.current_health = 180.0
	unit.take_projectile_damage(100.0, Vector2.RIGHT)
	check(is_equal_approx(unit.current_health, 113.0), "Tissues V and Fortitude V reduce 100 ranged damage to 67")
	unit.current_health = 180.0
	unit.take_damage(100.0, Vector2.RIGHT, true)
	check(is_equal_approx(unit.current_health, 103.0), "Fortitude V alone reduces 100 melee damage to 77")
	unit.damage_reduction = 1.0
	unit.take_projectile_damage(100.0, Vector2.RIGHT)
	check(is_equal_approx(unit.current_health, 103.0), "Excess resistance cannot heal")
	unit.queue_free()
	for id in [P.MUSCLES, P.TISSUES]:
		check(draft.purchase_block(id) == "Максимальный уровень", "Rank cap for " + id)
		draft.purchase(id)
	check(draft.build.virus == 0 and draft.build.slots == P.empty_slots(), "Both passives cost 700 and use no slots")
	check(profile.apply(draft) == OK and P.new(save_path).state == draft.build, "Both passives persist in v3")
	draft = P.new(save_path).begin_edit()
	draft.refund(P.FLESH)
	check(draft.build.virus == 378 and P.level(draft.build, P.MUSCLES) == 5 and P.level(draft.build, P.TISSUES) == 0,
		"Flesh II refunds only Tissues and the third Flesh rank")
	draft = profile.begin_edit()
	draft.reset()
	check(profile.apply(draft) == OK, "Full reset saves successfully")
	var saved := P.new(save_path)
	var runtime := BUILD.new(saved.state, 7.8, true)
	var fresh := ZOMBIE.instantiate()
	runtime.prepare_zombie(fresh, false)
	check(saved.state.virus == 752 and saved.state.paid.is_empty() and fresh.attack_damage == 21.0
		and fresh.ranged_damage_reduction == 0.0, "Full reset refunds 700 plus Flesh and restores base stats after reload")
	fresh.free()
	DirAccess.remove_absolute(save_path)


func run() -> void:
	root.size = Vector2i(1280, 720)
	check_combat_passives()
	var profile := P.new(save_path)
	check(P.NODES.size() == 15 and profile.state.revealed.is_empty(), "Fifteen purchasable nodes, no new sectors in a fresh profile")
	profile.credit_conversion()
	check(P.NODES.keys().filter(func(id): return P.is_revealed(profile.state, id)).size() == 3,
		"The first Virus still reveals exactly three original nodes")
	var draft := profile.begin_edit()
	draft.adjust_virus(3731 - draft.build.virus)
	check(not draft.purchase_block(P.SALIVA).is_empty(), "A hidden continuation cannot be bought")
	buy(draft, P.FLESH, 1)
	check(P.is_revealed(draft.build, P.SALIVA) and not P.is_revealed(draft.build, P.FORTITUDE), "Flesh I reveals saliva, not Flesh III fortitude")
	buy(draft, P.SALIVA, 2)
	buy(draft, P.CARRIER, 1)
	draft.refund(P.FLESH)
	check(draft.build.virus == 3731 and P.level(draft.build, P.CARRIER) == 0 and P.level(draft.build, P.SALIVA) == 0,
		"Cascade refunds both new dependent nodes at full actual cost")
	check(P.is_revealed(draft.build, P.CARRIER) and P.is_revealed(draft.build, P.SALIVA), "Cascade refunds preserve revealed sectors")
	check(profile.apply(draft) == OK and P.new(save_path).state.revealed == draft.build.revealed, "Reveals survive save and reload")
	draft = profile.begin_edit()
	for id in P.NODES:
		if id in P.COMBAT_PASSIVES or id in [P.DECAY, P.FURY]:
			continue
		buy(draft, id, P.NODES[id].costs.size())
	check(draft.build.virus == 2350, "The original ten nodes still cost 1381 Virus")
	buy(draft, P.MUSCLES, 5)
	buy(draft, P.TISSUES, 5)
	check(draft.build.virus == 1650, "The first twelve nodes still cost 2081 Virus")
	buy(draft, P.REGENERATION, 5)
	check(draft.build.virus == 1100, "The first thirteen nodes still cost 2631 Virus")
	buy(draft, P.DECAY, 5)
	check(draft.build.virus == 550, "The first fourteen nodes still cost 3181 Virus")
	buy(draft, P.FURY, 5)
	check(draft.build.virus == 0, "Full expanded tree costs 3731 Virus")
	draft.assign(P.HUNGER, 0)
	draft.assign(P.FORTITUDE, 3)
	draft.assign(P.SPASM, 7)
	draft.assign(P.DECAY, 9)
	draft.assign(P.FURY, 8)
	check(profile.apply(draft) == OK, "Expanded build with five active abilities saves")
	var counts := {"": 0, P.BRUTE: 0, P.HOUND: 0, P.CARRIER: 0}
	for index in 1000:
		counts[P.choose_form(profile.state, (index + 0.5) / 1000.0)] += 1
	check(counts == {"": 760, P.BRUTE: 100, P.HOUND: 80, P.CARRIER: 60}, "One shared roll has exact disjoint 76/10/8/6 shares")
	var only_brute := profile.state.duplicate(true)
	only_brute.paid.erase(P.HOUND)
	only_brute.paid.erase(P.CARRIER)
	check(P.choose_form(only_brute, 0.12).is_empty() and P.choose_form(only_brute, 0.20).is_empty()
		and P.choose_form(only_brute, 0.05) == P.BRUTE, "Unowned shares return to ordinary zombies without changing Brute")
	var runtime := BUILD.new(profile.state, 7.8, true)
	var ordinary := spawn_form(runtime, "")
	var brute := spawn_form(runtime, P.BRUTE)
	var hound := spawn_form(runtime, P.HOUND)
	var carrier := spawn_form(runtime, P.CARRIER)
	check(is_equal_approx(ordinary.max_health, 225.0) and is_equal_approx(ordinary.infection_chance, 0.13),
		"Preparing an ordinary zombie twice applies Flesh V and Saliva V once")
	check(brute.is_brute and is_equal_approx(brute.max_health, 450.0) and is_equal_approx(brute.attack_damage, 46.2)
		and is_equal_approx(brute.infection_chance, 0.02) and is_equal_approx(brute.attack_interval, 2.4 * 1.15 / 0.9),
		"Brute uses mission combat parameters and retains 2% infection")
	check(hound.zombie_form == P.HOUND and not hound.is_brute and is_equal_approx(hound.max_health, 143.75)
		and is_equal_approx(hound.move_speed, 97.2) and is_equal_approx(hound.attack_damage, 16.5)
		and is_equal_approx(hound.infection_chance, 0.11), "Hound has its approved form and passive parameters")
	check(carrier.zombie_form == P.CARRIER and not carrier.is_brute and is_equal_approx(carrier.max_health, 287.5)
		and is_equal_approx(carrier.move_speed, 43.2) and is_equal_approx(carrier.attack_damage, 14.3)
		and is_equal_approx(carrier.infection_chance, 0.21), "Carrier has its approved form and passive parameters")
	check(is_equal_approx(ordinary.movement_speed(), 57.42) and is_equal_approx(brute.movement_speed(), 37.62)
		and is_equal_approx(hound.movement_speed(), 106.92) and is_equal_approx(carrier.movement_speed(), 47.52), "Tendons add speed relative to each form's base")
	check(is_equal_approx(brute.entrance_damage(), 57.75) and is_equal_approx(ordinary.entrance_damage(), 28.875)
		and is_equal_approx(ordinary.attack_damage, 23.1), "Bone growths increase entrance damage without changing resident damage")
	check(is_equal_approx(hound.attack_interval, P.BALANCE.ZOMBIES[P.HOUND].interval)
		and is_equal_approx(carrier.attack_interval, P.BALANCE.ZOMBIES[P.CARRIER].interval)
		and is_equal_approx(ordinary.attack_interval, P.BALANCE.ZOMBIES[""].interval),
		"Muscles and Tissues leave base attack intervals unchanged")
	for unit in [ordinary, brute, hound, carrier]:
		var hp: float = unit.current_health
		unit.take_projectile_damage(100.0, Vector2.RIGHT)
		check(is_equal_approx(hp - unit.current_health, 90.0), "Tissues V protects form: " + unit.zombie_form)
		unit.current_health = hp
	ordinary.apply_racial_effect(P.FORTITUDE, P.NODES[P.FORTITUDE].effects[4])
	var health_before: float = ordinary.current_health
	ordinary.take_damage(20.0)
	check(is_equal_approx(health_before - ordinary.current_health, 15.4), "Fortitude V reduces actual incoming damage by 23% without healing")
	ordinary.apply_hunger(0.33, 14.0)
	ordinary.apply_racial_effect(P.SPASM, P.NODES[P.SPASM].effects[4])
	check(is_equal_approx(ordinary.movement_speed(), 66.816)
		and is_equal_approx(ordinary.effective_attack_interval(), 1.4 * 1.15 / (0.9 * 1.23)),
		"Hunger, tendons and spasm add speed modifiers; attack frequency uses the reciprocal interval")
	ordinary.apply_racial_effect(P.SPASM, P.NODES[P.SPASM].effects[4])
	check(is_equal_approx(ordinary.attack_frequency_bonus, 0.23) and is_equal_approx(ordinary.racial_timers[P.SPASM].time_left, 10.0), "Repeated spasm refreshes duration without stacking")
	ordinary._expire_racial_effect(P.SPASM)
	ordinary._expire_racial_effect(P.FORTITUDE)
	check(ordinary.damage_reduction == 0.0 and is_equal_approx(ordinary.effective_attack_interval(), 1.4 * 1.15 / 0.9)
		and is_equal_approx(ordinary.movement_speed(), 74.646), "Expiring new buffs preserves hunger and tendons")
	for unit in [ordinary, brute, hound, carrier]:
		unit.queue_free()
	await process_frame
	profile.mark_reveal_seen()
	await integration(profile)
	check_migration(profile)
	draft = profile.begin_edit()
	draft.reset()
	check(draft.build.revealed.size() == 12 and draft.build.slots == P.empty_slots() and draft.build.virus == 3731,
		"Full tree refund clears all slots and purchases, retains all twelve reveals, refunds 100%")
	check(profile.reset_progress() == OK and profile.state.revealed.is_empty(), "Full profile reset also removes sector reveals")
	DirAccess.remove_absolute(save_path)
	print("Zombie expansion: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func integration(profile: P) -> void:
	var app := MAIN.instantiate()
	app.set_meta("progression_path", save_path)
	root.add_child(app)
	app.selected_mission = "mission_1"
	app.selected_race = "zombie"
	app._show(app.Screen.RACES)
	app._update_preview()
	app._open_development()
	await process_frame
	check(app.development.nodes.values().all(func(button): return button.visible and not button.hint.is_empty()), "All purchased or revealed nodes have visible, inspectable tree controls")
	for id in [P.FORTITUDE, P.SPASM, P.DECAY, P.FURY]:
		check(app.development.nodes[id].icon == P.NODES[id].icon, "New active tree emblem uses its shared definition: " + id)
	if "--capture-expansion" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_expansion_tree.png")
	app.development.request_exit()
	app._start_mission()
	var mission = app.mission
	for resident in mission.villagers:
		resident.set_physics_process(false)
	var runtime: BUILD = mission.mission_build
	var unit := ZOMBIE.instantiate()
	runtime.prepare_zombie(unit, false)
	unit.position = Vector2(400, 400)
	mission.add_child(unit)
	unit.set_physics_process(false)
	var hud = mission.mission_hud
	check(runtime.abilities.size() == 5 and [0, 3, 7, 8, 9].all(func(index): return hud.ability_slots[index].icon == P.NODES[runtime.build.slots[index]].icon), "Mission HUD uses the shared icons of all five assigned abilities")
	for frame in 5:
		await process_frame
	for index in [0, 3, 7, 8, 9]:
		var slot: Button = hud.ability_slots[index]
		var motion := InputEventMouseMotion.new()
		motion.position = slot.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion, true)
		for frame in 4:
			await process_frame
		var hint: Dictionary = hud.perk_tooltip._hint
		check(hud.perk_tooltip.visible and hint.icon == slot.icon and hint.level == runtime.abilities[runtime.build.slots[index]].rank
			and hud.perk_tooltip.get_global_rect().end.y < slot.get_global_rect().position.y
			and not hint.has("progress") and hint.stats.all(func(row): return row.next.is_empty())
			and "Перетащите" not in hint.usage and slot.tooltip_text.is_empty(),
			"Mission tooltip for slot %d (%s, %s)" % [index, hint.get("title", ""), hud.perk_tooltip.get_global_rect()])
		if index == 8 and "--capture-expansion" in OS.get_cmdline_user_args():
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.godot/zombie_expansion_hint.png")
	check(hud._ability_hints[hud.infection_button].icon == app.development.tree.CORE_ART
		and not hud._ability_hints[hud.infection_button].has("progress"), "Mission Infection uses the tree icon")
	var leave := InputEventMouseMotion.new()
	leave.position = Vector2(640, 360)
	leave.global_position = leave.position
	root.push_input(leave, true)
	await process_frame
	mission.toggle_tactical_pause()
	for id in [P.HUNGER, P.FORTITUDE, P.SPASM, P.DECAY, P.FURY]:
		mission.toggle_racial_targeting(id)
		runtime.confirm(unit.global_position, true, mission)
	check(runtime.queued_abilities == [P.HUNGER, P.FORTITUDE, P.SPASM, P.DECAY, P.FURY]
		and runtime.abilities.values().all(func(ability): return ability.uses == 4)
		and unit.hunger_timer == null and unit.damage_reduction == 0.0 and unit.decay_remaining == 0.0
		and unit.fury_remaining == 0.0, "Mixed paused queue reserves each independent stock without starting effects")
	mission.toggle_racial_targeting(P.FURY)
	check(not runtime.targeting and runtime.queued_points.size() == 5, "Cancelling targeting preserves all confirmed abilities")
	mission.toggle_tactical_pause()
	check(runtime.queued_points.is_empty() and unit.hunger_timer != null
		and is_equal_approx(unit.damage_reduction, 0.23) and is_equal_approx(unit.attack_frequency_bonus, 0.23)
		and unit.decay_remaining == 9.0 and is_equal_approx(unit.effective_infection_chance(), 0.20)
		and unit.fury_remaining == 8.0 and is_equal_approx(unit.effective_attack_damage(), 21.0 * 1.28)
		and runtime.abilities.values().all(func(ability): return ability.uses == 4), "Resuming executes the mixed queue with no second charge deduction")
	if "--capture-expansion" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_expansion_hud.png")
	mission.toggle_racial_targeting(P.FORTITUDE)
	runtime.confirm(Vector2(-1000, -1000), false, mission)
	check(runtime.uses_for(P.FORTITUDE) == 3 and runtime.uses_for(P.SPASM) == 4, "Empty area spends only the selected ability's stock")
	var late := ZOMBIE.instantiate()
	runtime.prepare_zombie(late, false)
	late.position = unit.position
	mission.add_child(late)
	late.set_physics_process(false)
	check(late.damage_reduction == 0.0 and late.attack_frequency_bonus == 0.0 and late.hunger_timer == null
		and late.fury_remaining == 0.0, "Late arrivals do not inherit previously applied area buffs")
	var remaining: float = unit.racial_timers[P.FORTITUDE].time_left
	mission.toggle_tactical_pause()
	await create_timer(0.04, true).timeout
	check(unit.racial_timers[P.FORTITUDE].time_left == remaining, "Tactical pause freezes the new effect timers")
	mission.toggle_tactical_pause()
	unit.apply_racial_effect(P.FORTITUDE, {"reduction": 0.15, "duration": 0.02})
	unit.apply_racial_effect(P.SPASM, {"frequency": 0.15, "speed": -0.15, "duration": 0.02})
	await create_timer(0.08).timeout
	check(unit.damage_reduction == 0.0 and unit.attack_frequency_bonus == 0.0 and unit.hunger_timer.time_left > 0.0, "Both new effects expire through their real timers without clearing hunger")
	check(is_equal_approx(unit.ranged_damage_reduction, 0.1), "Expiration preserves Tissues")
	check_entrances(mission, runtime)
	await check_hits(mission, runtime)
	app.queue_free()
	await process_frame
	check(P.new(save_path).state == profile.state, "Mission use does not rewrite purchases or saved build")


func check_hits(mission: Node2D, runtime: BUILD) -> void:
	var actors: Array = mission.villagers.filter(func(actor): return actor.is_alive() and actor.get_meta("village_role", "") == "peasant")
	var primary: Node2D = actors[0]
	var secondary: Node2D = actors[1]
	var unit := ZOMBIE.instantiate()
	runtime.prepare_zombie(unit, false)
	mission.add_child(unit)
	unit.set_physics_process(false)
	unit.global_position = Vector2(410, 900)
	primary.global_position = Vector2(422, 900)
	secondary.global_position = Vector2(422, 910)
	unit.infection_chance = 0.0
	primary.current_health = 100.0
	secondary.current_health = 100.0
	check(unit.engage_defender(primary), "Ordinary zombie enters melee")
	unit._on_encounter_attack_timer_timeout()
	check(is_equal_approx(primary.current_health, 76.9), "Muscles V applies once to ordinary melee")
	unit.apply_racial_effect(P.FURY, P.NODES[P.FURY].effects[4])
	unit._on_encounter_attack_timer_timeout()
	check(is_equal_approx(primary.current_health, 76.9 - 21.0 * 1.28), "Muscles and Fury add on ordinary melee")
	primary.leave_encounter(unit)
	unit.queue_free()
	var brute := ZOMBIE.instantiate()
	runtime.prepare_zombie(brute, true, P.BRUTE)
	mission.add_child(brute)
	brute.set_physics_process(false)
	brute.global_position = Vector2(410, 900)
	brute.infection_chance = 0.0
	primary.current_health = 100.0
	primary.begin_encounter(Color.GREEN, brute)
	brute._brute_hit(primary)
	check(is_equal_approx(primary.current_health, 53.8) and is_equal_approx(secondary.current_health, 81.52),
		"Brute hits once at 46.2 and splashes once at 40%")
	var section := BARRICADE.new()
	section.position = Vector2(510, 900)
	mission.add_child(section)
	section.build(100.0)
	brute._attack_barricade(section)
	check(is_equal_approx(section.hp, 42.25), "Barricade takes 46.2 times 1.25 exactly once")
	brute.apply_racial_effect(P.FURY, P.NODES[P.FURY].effects[4])
	primary.global_position = Vector2(422, 900)
	primary.current_health = 100.0
	secondary.current_health = 100.0
	brute._brute_hit(primary)
	check(is_equal_approx(primary.current_health, 100.0 - 42.0 * 1.28)
		and is_equal_approx(secondary.current_health, 100.0 - 42.0 * 1.28 * 0.4), "Fury preserves the Brute splash coefficient")
	section.hp = 100.0
	brute.barricade_attack_remaining = 0.0
	brute._attack_barricade(section)
	check(is_equal_approx(section.hp, 100.0 - 42.0 * 1.28 * 1.25)
		and is_equal_approx(brute.barricade_attack_remaining, brute.attack_interval / 1.18), "Fury and Bone Growths on barricade")
	section.queue_free()
	primary.leave_encounter(brute)
	brute.queue_free()
	await process_frame
	for type in ["zombie", P.BRUTE, P.HOUND, P.CARRIER]:
		var form: String = "" if type == "zombie" else type
		var rows := ARCHIVE.stats("zombie", type, {}, runtime.build)
		check(P.MUSCLES in ARCHIVE.learned_upgrades("zombie", type, runtime.build)
			and P.TISSUES in ARCHIVE.learned_upgrades("zombie", type, runtime.build)
			and P.REGENERATION in ARCHIVE.learned_upgrades("zombie", type, runtime.build)
			and is_equal_approx(rows[2][2], P.BALANCE.ZOMBIES[form].damage * 1.1), "Archive lists all three passives and effective damage: " + type)


func check_entrances(mission: Node2D, runtime: BUILD) -> void:
	var building: InteractiveBuilding = mission.buildings[0]
	for other in mission.buildings:
		other.set_physics_process(false)
	var unit := ZOMBIE.instantiate() as CharacterBody2D
	runtime.prepare_zombie(unit, false)
	mission.add_child(unit)
	unit.set_physics_process(false)
	unit.apply_racial_effect(P.SPASM, P.NODES[P.SPASM].effects[4])
	unit.global_position = building.layout.exterior(building.layout.clearance(unit) + 1.0)
	building.door_closed = true
	building.door_hp = 100.0
	building._crossing = null
	building.order_assault(unit)
	building.set_physics_process(false)
	building._update_attackers(1.0 / 60.0)
	check(is_equal_approx(building.door_hp, 71.125)
		and is_equal_approx(building.attackers[unit].next_hit - building._elapsed, 1.4 * 1.15 / (0.9 * 1.23)),
		"Actual exterior assault uses bone growth damage and spasm attack interval")
	unit.apply_racial_effect(P.FURY, P.NODES[P.FURY].effects[4])
	building.door_hp = 100.0
	building.attackers[unit].next_hit = building._elapsed
	building._update_attackers(1.0 / 60.0)
	check(is_equal_approx(building.door_hp, 100.0 - 21.0 * 1.28 * 1.25)
		and is_equal_approx(building.attackers[unit].next_hit - building._elapsed, 1.4 * 1.15 / (0.9 * 1.41)),
		"Fury and Spasm on the exterior door")
	building.cancel_assault(unit)
	building.door_hp = 100.0
	unit.interior_building = building
	unit.global_position = building.layout.interior(0.0, 5.0)
	building._crossing = unit
	building._crossing_out = true
	building._crossing_started = false
	building._crossing_approach = unit.global_position
	building._crossing_lane = 0.0
	building._next_exit_hit = 0.0
	building._advance_crossing(1.0 / 60.0)
	check(is_equal_approx(building.door_hp, 100.0 - 21.0 * 1.28 * 1.25)
		and is_equal_approx(building._next_exit_hit - building._elapsed, 1.4 * 1.15 / (0.9 * 1.41)),
		"Actual inside exit attack uses the same Fury, Growths and Spasm modifiers")


func check_migration(profile: P) -> void:
	var legacy := P._fresh_state()
	legacy.initial_unlocked = true
	legacy.paid = {P.FLESH: [8, 16, 28], P.BRUTE: [25], P.HUNGER: [10, 20, 35]}
	legacy.slots[2] = P.HUNGER
	legacy.virus = 91
	legacy.erase("revealed")
	var config := ConfigFile.new()
	config.set_value("zombies", "version", 2)
	config.set_value("zombies", "profile", legacy)
	var path := save_path + ".legacy"
	config.save(path)
	var migrated := P.new(path)
	check(migrated.save_error == OK and migrated.state.virus == 91 and migrated.state.paid == legacy.paid
		and migrated.state.slots == legacy.slots and migrated.state.revealed.size() == 7,
		"Version 2 migration preserves wallet, purchases and slots and reveals eligible continuations")
	migrated.flush()
	check(P.new(path).state == migrated.state, "Migrated expanded profile reloads in version 3")
	legacy.revealed = PackedStringArray([P.SALIVA, P.GROWTHS, P.TENDONS, P.FORTITUDE, P.SPASM])
	config.set_value("zombies", "version", 3)
	config.set_value("zombies", "profile", legacy)
	config.save(path)
	var old := P.new(path)
	check(old.save_error == OK and old.state.virus == 91 and old.state.slots == legacy.slots
		and old.state.paid == legacy.paid and P.level(old.state, P.MUSCLES) == 0 and P.level(old.state, P.TISSUES) == 0
		and P.is_revealed(old.state, P.MUSCLES) and P.is_revealed(old.state, P.TISSUES),
		"Old v3 keeps purchases, wallet and slots, revealing eligible passives at rank zero")
	old.flush()
	check(P.new(path).state == old.state, "Old v3 upgrades persist without duplicate reveals")
	DirAccess.remove_absolute(path)
