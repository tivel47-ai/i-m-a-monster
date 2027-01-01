# Godot --headless --path . --script res://tests/infection_gameplay_validation.gd --fixed-fps 60
extends "res://tests/infection_validation.gd"

const BUILD := preload("res://scripts/zombie_mission_build.gd")
const INFECTION := preload("res://scripts/zombie_infection.gd")
const SCHEDULE := [
	[0, 3, 10], [15, 3, 9], [35, 4, 9], [65, 4, 8], [105, 5, 8], [155, 5, 7],
	[215, 6, 7], [285, 6, 6], [365, 7, 6], [450, 7, 5], [550, 8, 5],
]
var path := "res://.godot/infection_gameplay_%d.cfg" % OS.get_process_id()


func check_boundaries() -> void:
	var saved := PROGRESSION._fresh_state()
	saved.erase("categories")
	var legacy := BUILD.new(saved, 7.8, true)
	check(legacy.infection_effects == {"initial_charges": 3, "incubation_seconds": 10},
		"Legacy build without categories uses baseline")
	var standalone := INFECTION.new()
	check(standalone.charges == 3 and standalone.incubation_seconds == 10.0, "No profile uses baseline")
	for index in range(1, SCHEDULE.size()):
		for offset in [-1, 0, 1]:
			var total: int = SCHEDULE[index][0] + offset
			var expected: Array = SCHEDULE[index - 1] if offset < 0 else SCHEDULE[index]
			var draft := PROGRESSION.Draft.new(PROGRESSION._fresh_state(), 0)
			draft.build.virus = 600
			draft.invest_infection(total)
			var runtime := BUILD.new(draft.build, 7.8, true)
			var infection := INFECTION.new(runtime.infection_effects)
			check(infection.charges == expected[1] and infection.incubation_seconds == expected[2]
				and draft.build.virus == 600 - mini(total, 550) and runtime.abilities.is_empty(),
				"Boundary %d gives %d charges and %d seconds" % [total, expected[1], expected[2]])


func check_runtime(charges: int, duration: int) -> void:
	var hud = mission.mission_hud
	var hint: Dictionary = hud._ability_hints[hud.infection_button]
	check(ability.charges == charges and ability.initial_charges == charges and ability.recovery_progress == 0
		and hud.infection_charges.text == str(charges) and not hud.infection_button.disabled
		and hint.stats[0].value == "%d с" % duration and hint.stats[1].value == str(charges)
		and hud.ability_slots.size() == 10 and mission.mission_build.abilities.size() == 1
		and mission.mission_build.uses_for(PROGRESSION.HUNGER) == 1,
		"HUD, startup and loadout at %d charges and %d seconds" % [charges, duration])
	var target: Node2D = residents("peasant")[0]
	mission.toggle_infection_targeting()
	mission._infect_at(target.global_position)
	check(target.has_player_infection() and target.player_infection_timer.wait_time == duration
		and target.player_infection_timer.one_shot and ability.charges == charges - 1
		and hud.infection_charges.text == str(charges - 1), "Street target receives the effective one-shot timer")
	var timer: Timer = target.player_infection_timer
	hud.refresh_metaprogression()
	hud.refresh_infection()
	mission.cancel_infection_targeting()
	mission.toggle_infection_targeting()
	check(not ability.infect(target) and not ability.infect(residents("guard")[0])
		and target.player_infection_timer == timer and ability.charges == charges - 1,
		"Refresh, targeting, invalid and repeated casts never replenish or spend again")
	mission.cancel_infection_targeting()
	mission.developer_restore_charges()
	check(ability.charges == charges and hud.infection_charges.text == str(charges),
		"Developer restoration uses the mission starting count")


func check_forms() -> void:
	for form in ["", PROGRESSION.BRUTE, PROGRESSION.HOUND, PROGRESSION.CARRIER]:
		var zombie := ZOMBIE.instantiate()
		mission.mission_build.prepare_zombie(zombie, false, form)
		var chance: float = zombie.effective_infection_chance()
		zombie.apply_racial_effect(PROGRESSION.DECAY, PROGRESSION.NODES[PROGRESSION.DECAY].effects[0])
		check(is_equal_approx(chance, BUILD.BALANCE.ZOMBIES[form].infection)
			and is_equal_approx(zombie.effective_infection_chance(), chance + 0.03),
			"Combat chance and Decay stay independent for %s" % form)
		zombie.free()


func check_sources(charges: int, duration: int) -> void:
	var actors := residents("peasant")
	var target: Node2D = actors[0]
	var zombie := spawn_zombie(Vector2(100, 100))
	var timer: Timer = target.player_infection_timer
	target.receive_zombie_attack(1.0, 1.0, zombie, true)
	check(target.infection_source == target.InfectionSource.PLAYER_ABILITY and target.player_infection_timer == timer
		and not target.infected_by_player_zombie, "Combat cannot replace a direct infection")
	var initial_balance: int = app.progression.state.virus
	var combat: Node2D = actors[1]
	combat.begin_encounter(Color.GREEN, zombie)
	combat.receive_zombie_attack(1.0, 1.0, zombie)
	check(combat.infection_source == combat.InfectionSource.ZOMBIE_COMBAT and combat.player_infection_timer == null
		and combat.transformation_timer.wait_time == combat.transformation_duration and not ability.infect(combat),
		"Combat uses its own transformation timer and rejects direct infection")
	combat.transformation_timer.timeout.emit()
	var clip = combat.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	check(app.progression.state.virus == initial_balance + 1 and ability.recovery_progress == 0,
		"Combat conversion earns one Virus without restoring a charge")
	var sanctified: Node2D = actors[2]
	check(ability.infect(sanctified) and sanctified.expose_infection() and sanctified.sanctify_infection()
		and sanctified.player_infection_timer.is_stopped() and not ability.infect(sanctified),
		"Maledictum stops the direct timer and prevents repeat application")
	lethal_attack(sanctified, zombie)
	check(ability.recovery_progress == 1 and app.progression.state.virus == initial_balance + 1,
		"Sanctified death counts once without Virus")
	mission._on_resident_died(sanctified)
	for index in range(3, 6):
		lethal_attack(actors[index], zombie)
	check(ability.recovery_progress == 4 and ability.charges == charges - 1, "Four qualifying deaths give no charge")
	lethal_attack(residents("guard")[0], zombie)
	check(ability.recovery_progress == 0 and ability.charges == charges, "Fifth death grants exactly one charge")
	for step in 6:
		ability.record_non_converting_kill()
	mission.developer_restore_charges()
	check(ability.charges == charges + 1 and ability.recovery_progress == 1,
		"Recovery can exceed the starting count and developer restoration preserves excess and remainder")
	mission.toggle_tactical_pause()
	var remaining := timer.time_left
	for step in 10:
		await frame()
	check(timer.time_left == remaining and timer.wait_time == duration, "Tactical pause freezes incubation")
	mission.toggle_tactical_pause()
	var completed := await until(func(): return target.is_converted(), duration * 60 + 10)
	check(completed and app.progression.state.virus == initial_balance + 1 and ability.recovery_progress == 1,
		"Direct incubation finishes without Virus or recovery")


func check_exhaustion(charges: int) -> void:
	var targets := residents("peasant").filter(ability.can_infect)
	mission.toggle_infection_targeting()
	for index in charges:
		check(ability.infect(targets[index]), "One charge per valid target")
	mission.mission_hud.refresh_infection()
	check(ability.charges == 0 and not ability.targeting and mission.mission_hud.infection_button.disabled
		and not ability.infect(targets[charges]), "Zero charges block casting and clear targeting")
	mission.developer_restore_charges()
	check(ability.charges == charges, "Developer restore fills an empty supply")
	targets[0].take_damage(1000.0)
	check(targets[0].is_converted() and targets[0].infection_source == targets[0].InfectionSource.PLAYER_ABILITY,
		"Lethal damage ends direct incubation early")


func capture_hud() -> void:
	var hud = mission.mission_hud
	await frame()
	var motion := InputEventMouseMotion.new()
	motion.position = hud.infection_button.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	hud._process(0.0)
	check(hud.perk_tooltip.visible and hud.perk_tooltip._hint.stats[0].value == "5 с"
		and hud.perk_tooltip._hint.stats[1].value == "8", "The actual HUD card shows the maximum build")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/infection_hud_%d.png" % ability.charges)


func check_indoor(duration: int) -> void:
	var house: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home1")]
	var actor: Node2D = residents("peasant").filter(ability.can_infect).front()
	# Isolate the occupant cast from the variable time needed to cross the doorway.
	actor.interior_building = house
	house.residents.append(actor)
	check(ability.infect_occupant(house) and actor.has_player_infection()
		and actor.player_infection_timer.wait_time == duration, "Building applies %d seconds" % duration)


func check_combined_build() -> void:
	var draft = app.progression.begin_edit()
	draft.build.initial_unlocked = true
	draft.build.reveal_seen = true
	draft.adjust_virus(5000 - draft.build.virus)
	for id in PROGRESSION.NODES:
		for level in PROGRESSION.NODES[id].costs.size():
			draft.purchase(id)
	var loadout := [PROGRESSION.HUNGER, PROGRESSION.FORTITUDE, PROGRESSION.SPASM,
		PROGRESSION.DECAY, PROGRESSION.FURY]
	for index in loadout.size():
		draft.assign(loadout[index], index)
	draft.invest_infection(PROGRESSION.Infection.maximum())
	check(draft.build.virus == 719 and draft.build.categories.racial_abilities.infection_invested == 550,
		"All fifteen perks and the fully developed nucleus cost exactly 4281 Virus")
	check(app.progression.apply(draft) == OK and PROGRESSION.new(path).state == draft.build,
		"The combined build preserves the shared wallet, purchases, loadout and investment")
	app.progression = PROGRESSION.new(path)
	await launch()
	for attempt in 2:
		var runtime = mission.mission_build
		check(ability.charges == 8 and ability.incubation_seconds == 5.0 and runtime.abilities.size() == 5
			and loadout.all(func(id): return runtime.uses_for(id) == 5)
			and runtime.build.slots == draft.build.slots, "Fresh combined mission %d" % (attempt + 1))
		var unit := ZOMBIE.instantiate() as CharacterBody2D
		runtime.prepare_zombie(unit, false, "")
		unit.position = Vector2(350, 940)
		mission.add_child(unit)
		unit.set_physics_process(false)
		var base: Dictionary = BUILD.BALANCE.ZOMBIES[""]
		check(is_equal_approx(unit.attack_damage, base.damage * 1.1)
			and is_equal_approx(unit.ranged_damage_reduction, 0.1)
			and is_equal_approx(unit.regeneration_rate, 0.005)
			and unit.fury_remaining == 0.0 and unit.decay_remaining == 0.0,
			"Passives apply once and temporary effects start empty")
		unit.current_health = unit.max_health * 0.4
		unit._physics_process(6.0)
		check(is_equal_approx(unit.current_health, unit.max_health * 0.405), "Regeneration uses modified maximum HP")
		for id in loadout:
			mission.toggle_racial_targeting(id)
			runtime.confirm(unit.global_position, false, mission)
		check(loadout.all(func(id): return runtime.uses_for(id) == 4)
			and is_equal_approx(unit.effective_attack_damage(), base.damage * 1.28)
			and is_equal_approx(unit.entrance_damage(), base.damage * 1.28 * 1.25)
			and is_equal_approx(unit.effective_attack_interval(), base.interval / 1.41)
			and is_equal_approx(unit.effective_infection_chance(), base.infection + 0.12)
			and is_equal_approx(unit.damage_reduction, 0.23) and ability.charges == 8,
			"All five slot effects combine without spending a mandatory charge")
		unit._physics_process(1.0)
		check(is_equal_approx(unit.current_health, unit.max_health * 0.385) and unit._regeneration_time == 0.0,
			"Fury bypasses defenses and interrupts regeneration")
		if attempt == 0:
			await restart()
	app._dispose_mission()
	await frame()


func run() -> void:
	seed(1249)
	root.size = Vector2i(1280, 720)
	check_boundaries()
	app = MAIN.instantiate()
	app.set_meta("progression_path", path)
	root.add_child(app)
	app.developer_mode = true
	var profile = app.progression
	profile.credit_conversion()
	var draft = profile.begin_edit()
	draft.adjust_virus(700 - draft.build.virus)
	draft.build.reveal_seen = true
	draft.purchase(PROGRESSION.HUNGER)
	draft.assign(PROGRESSION.HUNGER, 2)
	check(profile.apply(draft) == OK, "Save a loadout on a disposable profile")
	if "--capture-hud" in OS.get_cmdline_user_args():
		draft = profile.begin_edit()
		draft.invest_infection(550)
		check(profile.apply(draft) == OK, "Apply maximum for the HUD capture")
		await launch()
		await capture_hud()
		check_runtime(8, 5)
		await finish()
		return
	for row in SCHEDULE:
		draft = profile.begin_edit()
		var amount: int = row[0] - draft.build.categories.racial_abilities.infection_invested
		draft.invest_infection(amount)
		check(profile.apply(draft) == OK, "Apply investment %d" % row[0])
		var balance: int = profile.state.virus
		await launch()
		settle_residents()
		check_runtime(row[1], row[2])
		check(profile.state.virus == balance, "Mission initialization has no extra cost")
		if row[0] in [0, 550]:
			check_forms()
			await check_sources(row[1], row[2])
			await restart()
			settle_residents()
			check_runtime(row[1], row[2])
		if row[0] in [0, 15, 65, 155, 285, 450]:
			check_indoor(row[2])
		if row[0] in [0, 550]:
			mission.developer_restore_charges()
			check_exhaustion(row[1])
		app._dispose_mission()
		await frame()
	app.progression = PROGRESSION.new(path)
	profile = app.progression
	await launch()
	check_runtime(8, 5)
	draft = profile.begin_edit()
	draft.reset_category(PROGRESSION.MAIN_CATEGORY)
	check(profile.apply(draft) == OK and ability.charges == 8 and mission.mission_build.hunger_slot == 2,
		"Active mission keeps its snapshot after a profile change")
	await restart()
	check(ability.charges == 8 and ability.incubation_seconds == 5.0 and mission.mission_build.abilities.is_empty(),
		"Main tree reset keeps both mutations")
	app._dispose_mission()
	draft = profile.begin_edit()
	draft.purchase(PROGRESSION.HUNGER)
	draft.assign(PROGRESSION.HUNGER, 2)
	draft.reset_category(PROGRESSION.RACIAL_ABILITIES)
	check(profile.apply(draft) == OK, "Apply independent Infection reset")
	await launch()
	check_runtime(3, 10)
	app._dispose_mission()
	check(profile.reset_progress() == OK, "Reset the disposable profile")
	await launch()
	check(ability.charges == 3 and ability.incubation_seconds == 10.0 and mission.mission_build.abilities.is_empty(),
		"Global reset restores the baseline")
	app._dispose_mission()
	await frame()
	await check_combined_build()
	await finish()


func finish() -> void:
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("Infection gameplay: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
