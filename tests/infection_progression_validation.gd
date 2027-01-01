# Godot --headless --path . --script res://tests/infection_progression_validation.gd --fixed-fps 60
extends "res://tests/development_categories_validation.gd"

const FOCUS := P.PRIMARY_FOCUS
const INCUBATION := P.ACCELERATED_INCUBATION
const THRESHOLDS := [15, 35, 65, 105, 155, 215, 285, 365, 450, 550]
const CATEGORY := P.RACIAL_ABILITIES
var app: Node
var editor
var space
var events: Array[Dictionary] = []
var rates: Array = []


func invested() -> int:
	return editor.draft.build.categories.racial_abilities.infection_invested


func check_economy() -> void:
	var profile := P.new(path)
	var draft := profile.begin_edit()
	draft.build.virus = 650
	check(P.Infection.maximum() == 550 and P.Infection.effects_for(draft.build) ==
		{"initial_charges": 3, "incubation_seconds": 10}, "Initial maximum and baseline effects")
	for value in [0, -1, 0.5, "1", null]:
		check(draft.invest_infection(value).is_empty() and draft.build.virus == 650,
			"Invalid request rejected: %s" % str(value))
	for index in THRESHOLDS.size():
		for offset in [-1, 0, 1]:
			var total: int = THRESHOLDS[index] + offset
			var sample := P.Draft.new(draft.build, 0)
			var result := sample.invest_infection(total)
			var steps := index if offset < 0 else index + 1
			var focus := steps / 2
			var incubation := steps - focus
			var accepted := mini(total, 550)
			check(result.accepted == accepted and sample.build.virus == 650 - accepted
				and result.invested == accepted and result.crossings.size() == steps
				and P.Infection.mutation_level(P.INFECTION_MUTATIONS[0], accepted) == focus
				and P.Infection.mutation_level(P.INFECTION_MUTATIONS[1], accepted) == incubation
				and P.Infection.effects_for(sample.build) == {"initial_charges": 3 + focus,
					"incubation_seconds": 10 - incubation}, "Threshold boundary %d" % total)
	draft.invest_infection(10)
	var batch := draft.invest_infection(100)
	check(batch.crossings.map(func(item): return item.threshold) == [15, 35, 65, 105]
		and batch.crossings.map(func(item): return item.id) == [INCUBATION, FOCUS, INCUBATION, FOCUS]
		and batch.crossings.map(func(item): return item.level) == [1, 1, 2, 2],
		"10 to 110 reports all four transitions once and in order")
	draft.invest_infection(438)
	draft.build.virus = 100
	batch = draft.invest_infection(10)
	check(batch.accepted == 2 and batch.invested == 550 and batch.reached_maximum
		and draft.build.virus == 98 and draft.invest_infection(1).is_empty(), "548 + 10 accepts only two")
	var expanded := P.INFECTION_MUTATIONS.duplicate(true)
	expanded.append({"id": "test_only", "title": "Test", "effect": "test", "thresholds": [600], "values": [1, 2]})
	check(P.Infection.maximum(expanded) == 600 and draft.invest_infection(60, expanded).accepted == 50
		and draft.build.virus == 48, "A new higher threshold extends the cap")
	check(draft.invest_infection(1).is_empty() and draft.build.categories.racial_abilities.infection_invested == 600,
		"Reduced cap preserves prior investment")
	draft.reset_category(CATEGORY)
	draft.reset_category(CATEGORY)
	check(draft.build.virus == 648 and not draft.can_reset_category(CATEGORY), "Over-cap refund is exact and idempotent")
	var tied := P.INFECTION_MUTATIONS.duplicate(true)
	tied[1].thresholds[0] = 35
	check(draft.invest_infection(35, tied).crossings.map(func(item): return item.id) == [INCUBATION, FOCUS],
		"Equal thresholds have a stable ID order")
	for invalid in [[], [P.INFECTION_MUTATIONS[0], P.INFECTION_MUTATIONS[0]]]:
		check(not P.Infection.mutation_config_error(invalid).is_empty(), "Empty or duplicate configuration")
	for thresholds in [[], [-1], [1, 1], [2, 1], [1.5], ["1"]]:
		var definition: Dictionary = P.INFECTION_MUTATIONS[0].duplicate(true)
		definition.thresholds = thresholds
		definition.values.resize(thresholds.size() + 1)
		definition.values.fill(1)
		check(not P.Infection.mutation_config_error([definition]).is_empty(), "Invalid thresholds %s" % str(thresholds))
	var missing: Dictionary = P.INFECTION_MUTATIONS[0].duplicate(true)
	missing.erase("thresholds")
	check(not P.Infection.mutation_config_error([missing]).is_empty(), "Missing thresholds")
	missing = P.INFECTION_MUTATIONS[0].duplicate(true)
	missing.values.pop_back()
	check(not P.Infection.mutation_config_error([missing]).is_empty(), "Inconsistent effects")
	draft.build.categories.racial_abilities.infection_invested = -1
	check(profile.apply(draft) == ERR_INVALID_DATA, "Negative investment is rejected before saving")
	draft.build.categories.racial_abilities.infection_invested = 1.5
	check(profile.apply(draft) == ERR_INVALID_DATA, "Fractional investment is rejected before saving")
	var saved := profile.begin_edit()
	saved.adjust_virus(750 - saved.build.virus)
	saved.build.virus = 150
	saved.build.categories.racial_abilities.infection_invested = 600
	check(profile.apply(saved) == OK and P.new(path).state == saved.build,
		"A saved value above the current cap is preserved without a refund")
	check(profile.reset_progress() == OK and not profile.can_edit(saved) and profile.apply(saved) == ERR_BUSY,
		"Global reset invalidates stale drafts")


func press(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = space.core.get_global_rect().get_center()
	event.global_position = event.position
	root.push_input(event, true)


func screenshot(label: String) -> void:
	if "--capture-core" in OS.get_cmdline_user_args():
		if not space.is_holding():
			var motion := InputEventMouseMotion.new()
			motion.position = Vector2(32, 32)
			motion.global_position = motion.position
			root.push_input(motion, true)
			editor._process(0.0)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/infection_core_%s.png" % label)


func sample_frames(label: String) -> void:
	if "--capture-core" not in OS.get_cmdline_user_args():
		return
	var start := Time.get_ticks_usec()
	for frame in 60:
		await RenderingServer.frame_post_draw
	print("Visual sample ", label, ": ", (Time.get_ticks_usec() - start) / 60000.0,
		" ms/frame, ", root.size, ", rate ", space.absorption_rate)


func move_pointer(target: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = target.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	editor._process(0.0)


func hover_mutation(target: Control) -> void:
	move_pointer(target)
	await settle()


func check_mutation_cards() -> void:
	var panel: Control = editor.perk_tooltip
	check(space.mutation_areas.is_empty(), "Hidden mutations have no hover targets")
	await hover_mutation(space.core)
	check(panel.visible and not panel._hint.has("progress") and panel._hint.stats[0].value == "10 с"
		and panel._hint.stats[1].value == "3" and not "мутаци" in str(panel._hint),
		"The initial core card reveals no hidden mutation information")
	editor._invest_infection(15)
	await hover_mutation(space.visual.cells[INCUBATION])
	check(panel.visible and panel._hint.title == "Ускоренная инкубация" and panel._hint.stats[0].value == "9 с"
		and not space.mutation_areas.has(FOCUS), "First discovery exposes only incubation")
	editor._invest_infection(20)
	await hover_mutation(space.visual.cells[FOCUS])
	check(panel.visible and panel._hint.stats[0].value == "4" and editor.draft.build.virus == 665,
		"Second discovery shows four charges at exactly 35 invested")
	editor._invest_infection(1)
	space._process(1.0)
	for definition in P.INFECTION_MUTATIONS:
		var id: String = definition.id
		await hover_mutation(space.visual.cells[id])
		var hint: Dictionary = panel._hint
		var expected := "9 с" if id == INCUBATION else "4"
		var next := "8 с" if id == INCUBATION else "5"
		check(panel.visible and hint.title == definition.title and hint.stats[0].value == expected
			and hint.stats[0].next == next and hint.progress.upcoming[0].threshold == definition.thresholds[1]
			and not hint.progress.has("cost") and not hint.progress.has("balance"),
			"Mutation card shows current effect and cumulative thresholds for " + id)
		await hover_mutation(space.mutations[id])
		check(panel.visible and is_same(panel._hint, hint) and root.get_visible_rect().encloses(panel.get_global_rect()),
			"Label and cell share the same card for " + id)
		check(not panel.get_global_rect().intersects(space.core.get_global_rect()),
			"Mutation information leaves the nucleus visible for " + id)
		if "--capture-core" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.godot/mutation_card_%s.png" % id)
		mouse(space.mutations[id])
		mouse(space.mutations[id], MOUSE_BUTTON_RIGHT)
		check(invested() == 36 and editor.draft.build.virus == 664, "Mutation clicks do not spend or refund Virus")
	app.selected_race = ""
	editor._process(0.0)
	check(not panel.visible and panel._hint.is_empty(), "A race change clears mutation information")
	app.selected_race = "zombie"
	await settle()
	move_pointer(space.mutations[INCUBATION])
	editor._invest_infection(69)
	check(panel.visible and panel._hint.has("progress") and panel._hint.progress.level == 2 and panel._hint.stats[0].value == "8 с",
		"An open card updates when the mutation gains a level")
	editor._invest_infection(445)
	await settle()
	move_pointer(space.mutations[INCUBATION])
	check(panel.visible and panel._hint.has("progress") and panel._hint.progress.level == 5 and panel._hint.progress.upcoming.is_empty()
		and panel._hint.stats[0].next.is_empty(), "Maximum rank has no next value or threshold")
	editor.categories.select(P.MAIN_CATEGORY)
	check(not panel.visible, "Changing categories hides the mutation card")
	editor.categories.select(CATEGORY)
	move_pointer(space.visual.cells[FOCUS])
	editor._reset()
	check((not panel.visible or panel._anchor == space.core) and not panel._hint.has("progress")
		and space.mutation_areas.values().all(func(area): return not area.visible and area.hint.is_empty()),
		"Reset clears the card and both hover targets before the remnants fade")
	space._process(2.0)
	events.clear()


func check_shared_wallet() -> void:
	var original := FileAccess.get_file_as_bytes(path)
	editor.categories.select(P.MAIN_CATEGORY)
	editor._purchase(P.FLESH)
	editor.categories.select(CATEGORY)
	editor._invest_infection(215)
	check(invested() == 215 and editor.draft.build.virus == 477 and editor.balance.text == "Вирус: 477"
		and FileAccess.get_file_as_bytes(path) == original, "A purchase and investment share the draft wallet")
	editor._reset()
	editor._reset()
	check(invested() == 0 and editor.draft.build.virus == 692 and P.level(editor.draft.build, P.FLESH) == 1
		and editor.draft.build.slots[2] == P.HUNGER, "A repeated reset refunds exactly 215 and keeps purchases and slots")
	editor.categories.select(P.MAIN_CATEGORY)
	editor.draft.refund(P.FLESH)
	editor._refresh()
	editor.categories.select(CATEGORY)
	editor._invest_infection(699)
	check(invested() == 550 and editor.draft.build.virus == 150, "A large request is clipped to the remaining capacity")
	editor._reset()
	editor.draft.build.virus = 1
	editor._refresh()
	press(true)
	space._process(10.0)
	press(false)
	check(invested() == 1 and editor.draft.build.virus == 0 and not space.is_holding(),
		"The last Virus is accepted once and cancels holding")
	editor._reset()
	editor.draft.build.virus = 700
	editor._refresh()
	space._process(2.0)
	events.clear()
	rates.clear()


func check_session() -> void:
	var before := FileAccess.get_file_as_bytes(path)
	var connections: int = space.progression_changed.get_connections().size()
	var node_count: int = space.get_child_count()
	var start := Time.get_ticks_usec()
	for iteration in 12:
		editor.categories.select(P.MAIN_CATEGORY)
		editor.categories.select(CATEGORY)
		editor._invest_infection(35)
		space._process(0.4)
		mouse(space.mutations[FOCUS], MOUSE_BUTTON_WHEEL_UP)
		Input.action_press("camera_right")
		space._process(0.04)
		Input.action_release("camera_right")
		await settle()
		await hover_mutation(space.mutations[FOCUS])
		check(editor.perk_tooltip.visible and editor.perk_tooltip._hint.title == "Первичный очаг",
			"Hover remains aligned after zoom and pan on visit %d" % iteration)
		editor._reset()
		editor.request_exit()
		if editor.leave_dialog.visible:
			editor.leave_dialog.get_ok_button().pressed.emit()
		await settle()
		check(not editor.perk_tooltip.visible and not space.is_processing() and space.visual.remnants.is_empty(),
			"Leaving clears the card and the reset transition")
		app._open_development()
		editor.categories.select(CATEGORY)
		await settle()
	check(space.get_child_count() == node_count and space.visual.get_child_count() == 1
		and space.progression_changed.get_connections().size() == connections
		and FileAccess.get_file_as_bytes(path) == before and editor.draft.build.virus == 700,
		"Repeated visits keep one field, stable connections and the saved balance")
	print("12 interface visits: ", (Time.get_ticks_usec() - start) / 12000.0, " ms/visit")
	events.clear()
	rates.clear()


func check_visuals() -> void:
	var visual = space.visual
	var origin: Vector2 = space.core.position
	var center: Vector2 = space._view_center
	var initial: float = visual._radius
	var clock: float = visual.clock
	space._process(0.1)
	check(visual.clock > clock and visual.growth == 0.0 and visual.cells.is_empty()
		and visual.remnants.is_empty() and visual.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Idle nucleus animates alone without hidden mutation hit regions")
	press(true)
	press(false)
	check(visual.pulse > 0.0 and visual.target_growth == 1.0 / P.Infection.maximum(),
		"One accepted click produces one impulse and a fractional growth target")
	space._process(0.2)
	check(visual._radius > initial and visual.growth < visual.target_growth,
		"The territory interpolates between thresholds")
	space._process(1.0)
	check(visual.pulse == 0.0 and visual.growth == visual.target_growth and invested() == 1,
		"Idle interpolation settles without spending")
	editor._invest_infection(14)
	var first = visual.cells[INCUBATION]
	check(first.emerging and first.rank == 1 and not visual.cells.has(FOCUS)
		and first.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Only the first cell emerges at 15")
	space._process(0.34)
	await screenshot("emergence")
	editor._invest_infection(50)
	check(visual.cells[INCUBATION] == first and not first.emerging and first.rank == 2
		and first.remaining > 0.0 and visual.cells[FOCUS].emerging, "Evolution interrupts emergence in place")
	space._process(1.0)
	var sizes := {}
	for threshold in THRESHOLDS:
		if threshold > invested():
			editor._invest_infection(threshold - invested())
			space._process(1.0)
		for definition in P.INFECTION_MUTATIONS:
			var cell = visual.cells[definition.id]
			var level := P.Infection.mutation_level(definition, invested())
			var hint: Dictionary = space.mutation_areas[definition.id].hint
			var suffix := " с" if definition.id == INCUBATION else ""
			var expected: String = str(definition.values[level]) + suffix
			var future: Array = hint.progress.upcoming
			var valid: bool = hint.progress.level == level and hint.stats[0].value == expected
			valid = valid and future.size() == definition.thresholds.size() - level
			for index in future.size():
				valid = valid and future[index].threshold == definition.thresholds[level + index]
				valid = valid and future[index].value == str(definition.values[level + index + 1]) + suffix
			check(valid and hint.stats[0].next == (future[0].value if not future.is_empty() else ""),
				"Current and future effects match the configuration at %d, %s" % [threshold, definition.id])
			check(cell.rank == level and cell.maturity == cell.target and cell.remaining == 0.0
				and cell.size.x >= sizes.get(definition.id, 0.0) and cell.size.x > 0.0,
				"Settled organic form at %d, %s" % [threshold, definition.id])
			sizes[definition.id] = cell.size.x
		if threshold == 215:
			await sample_frames("intermediate")
			await screenshot("intermediate")
	check(visual.growth == 1.0 and visual.cells.size() == 2 and space.core.position == origin
		and space._view_center == center and editor.draft.build.virus == 150,
		"Maximum growth keeps the core, camera and two cells fixed")
	await sample_frames("maximum")
	for zoom in [space.ZOOM_MIN, space.ZOOM_MAX]:
		space.zoom = zoom
		space._view_center = Vector2(0.0, 0.5)
		space._update_view()
		var offset: Vector2 = space.visual.cells[INCUBATION].get_global_rect().get_center() - space.core.get_global_rect().get_center()
		var expected: Vector2 = space.CELLS[INCUBATION].offset * space._overlay.size.y * zoom
		check(offset.is_equal_approx(expected) and space.core.get_global_rect().size.is_equal_approx(space.core.size * zoom),
			"Cell and nucleus share the canvas under pan and zoom %s" % zoom)
	space.reset_view()
	mouse(space.core)
	check(visual.pulse == 0.0 and visual.activity == 0.0, "A rejected click has no feedback")
	editor._reset()
	check(visual.cells.is_empty() and visual.remnants.size() == 2 and visual.reset_left > 0.0
		and visual.target_growth == 0.0 and editor.draft.build.virus == 700
		and visual.remnants.all(func(cell): return cell.mouse_filter == Control.MOUSE_FILTER_IGNORE),
		"Refund and concealment precede decorative contraction")
	space._process(0.6)
	await screenshot("wither")
	check(visual.growth > 0.0 and visual.growth < 1.0 and invested() == 0, "The mass contracts after reset")
	await sample_frames("reset")
	space._process(1.0)
	check(visual.remnants.is_empty() and visual._radius == initial, "Reset returns to the living nucleus")
	editor._invest_infection(35)
	space._process(0.2)
	editor._reset()
	press(true)
	check(visual.remnants.is_empty() and visual.reset_left == 0.0 and invested() == 1,
		"Fresh investment interrupts the previous reset")
	space._process(6.1)
	check(visual.activity == 1.0 and visual.cells.size() == 2, "Maximum speed aggregates a single response")
	await sample_frames("absorption")
	await screenshot("absorption")
	press(false)
	space._process(1.0)
	check(visual.activity == 0.0 and visual.pulse == 0.0, "Release restores idle activity")
	var connections: int = space.progression_changed.get_connections().size()
	var count: int = visual.get_child_count()
	for step in 5:
		editor.categories.select(P.MAIN_CATEGORY)
		clock = visual.clock
		space._process(0.1)
		check(visual.clock == clock and not space.is_processing(), "Hidden category stops its visual clock")
		editor.categories.select(CATEGORY)
		check(visual.growth == visual.target_growth and visual.pulse == 0.0
			and visual.cells.values().all(func(cell): return cell.remaining == 0.0)
			and space.progression_changed.get_connections().size() == connections
			and visual.get_child_count() == count, "Reopening restores the same cells without replay or duplicate connections")
	editor._reset()
	editor.categories.select(P.MAIN_CATEGORY)
	editor.categories.select(CATEGORY)
	check(visual.reset_left == 0.0 and visual.remnants.is_empty() and visual.cells.is_empty(),
		"Switching during reset clears all remnants")
	editor._invest_infection(35)
	editor._reset()
	editor.hide()
	editor.show()
	check(visual.reset_left == 0.0 and visual.remnants.is_empty() and visual.growth == 0.0,
		"Closing during reset leaves no old animation on return")
	events.clear()
	rates.clear()


func open_editor() -> void:
	app = MAIN.instantiate()
	app.set_meta("progression_path", path)
	root.add_child(app)
	select_zombies(app)
	app._open_development()
	await settle()
	editor = app.development
	space = editor.infection_space
	if editor.draft.build.categories.racial_abilities.infection_invested == 0 and editor.draft.build.virus == 700:
		await sample_frames("main")
	space.progression_changed.connect(func(change): events.append(change))
	space.absorption_changed.connect(func(active, rate): rates.append([active, rate]))
	editor.categories.select(CATEGORY)
	await settle()


func check_hold() -> void:
	press(true)
	press(true)
	check(invested() == 1 and editor.draft.build.virus == 699, "Only the first press spends Virus")
	space._process(0.29)
	check(invested() == 1 and space.absorption_rate == 0.0, "No repeat before delay")
	space._process(0.11)
	check(invested() == 2 and space.absorption_rate == 10.0, "First repeat at 0.4 seconds")
	space._process(1.6)
	check(invested() == 18 and space.absorption_rate == 25.0, "2 second boundary")
	space._process(2.0)
	check(invested() == 68 and space.absorption_rate == 50.0, "4 second boundary")
	space._process(2.0)
	check(invested() == 168 and space.absorption_rate == 100.0, "6 second boundary")
	space._process(0.25)
	press(false)
	space._process(10.0)
	check(invested() == 193 and not space.is_processing_input() and rates == [
		[true, 0.0], [true, 10.0], [true, 25.0], [true, 50.0], [true, 100.0], [false, 0.0]],
		"Release cancels repeat and reports the rate changes")
	editor._reset()
	for fps in [30, 60, 120]:
		press(true)
		for frame in fps * 6:
			space._process(1.0 / fps)
		space._process(0.25)
		press(false)
		check(invested() == 193, "Equivalent hold at %d FPS" % fps)
		editor._reset()
	press(true)
	for delta in [0.1, 0.35, 1.8, 0.5, 3.5]:
		space._process(delta)
	press(false)
	check(invested() == 193, "Variable duration frames cross rate boundaries")
	editor._reset()
	press(true)
	space._process(6.25)
	press(false)
	check(invested() == 193, "Single long frame matches short frames")
	editor._reset()


func check_cancellation() -> void:
	press(true)
	editor.categories.select(P.MAIN_CATEGORY)
	space._process(1.0)
	editor.categories.select(CATEGORY)
	check(invested() == 1 and not space.is_processing_input(), "Switch cancels hold")
	press(false)
	press(true)
	editor.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	space._process(1.0)
	check(invested() == 2 and not space.is_processing_input(), "Focus loss cancels hold")
	press(false)
	press(true)
	editor.request_exit()
	space._process(1.0)
	check(invested() == 3 and editor.leave_dialog.visible and not space.is_processing_input(),
		"Exit confirmation cancels hold")
	editor.leave_dialog.hide()
	press(false)
	press(true)
	app.selected_race = ""
	space._process(1.0)
	press(false)
	press(true)
	check(invested() == 4 and not space.is_processing_input(), "Race change cancels and blocks spending")
	app.selected_race = "zombie"
	press(false)
	press(true)
	editor.hide()
	space._process(1.0)
	editor.show()
	check(invested() == 5 and not space.is_processing_input(), "Hiding the screen cancels hold")
	press(false)
	press(true)
	editor._reset()
	space._process(5.0)
	press(false)
	check(invested() == 0 and editor.draft.build.virus == 700 and events.back().kind == "reset",
		"Reset cancels hold before refund")


func check_exhaustion() -> void:
	editor.draft.build.virus = 7
	editor._refresh()
	press(true)
	space._process(2.0)
	check(invested() == 7 and editor.draft.build.virus == 0 and not space.is_holding()
		and space.mutations.values().all(func(node): return not node.visible),
		"Exhaustion stops at zero without unlocking a mutation")
	press(false)
	space._process(1.0)
	mouse(space.core)
	check(invested() == 7 and editor.draft.build.virus == 0 and space.visual.activity == 0.0
		and space.visual.pulse == 0.0, "Empty balance rejects another click without feedback")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	editor._reset_input(event)
	editor._process(1.0)
	event.pressed = false
	editor._reset_input(event)
	editor._process(2.0)
	check(invested() == 7 and editor.draft.build.virus == 0, "Cancelled reset leaves investment intact")
	event.pressed = true
	editor._reset_input(event)
	editor._process(2.0)
	check(invested() == 0 and editor.draft.build.virus == 7 and editor.reset_button.disabled,
		"Confirmed hold refunds the full partial investment")
	editor.draft.build.virus = 700
	editor._refresh()


func check_mission(initial_charges: int, incubation: float) -> void:
	editor.request_exit()
	check(app.screen == app.Screen.RACES and not app.race_start_button.disabled,
		"Back returns to the selected race after applying the build")
	app.race_start_button.pressed.emit()
	app._select_mission("mission_1")
	check(app.screen == app.Screen.MISSIONS and not app.mission_start_button.disabled,
		"Start offers Mission 1 with the selected race")
	app.mission_start_button.pressed.emit()
	await settle()
	var mission = app.mission
	var ability = mission.zombie_infection
	check(ability.charges == initial_charges and ability.recovery_progress == 0 and mission.mission_build.hunger_slot == 2,
		"Mission starts with the expected charges and saved loadout")
	var target = mission.villagers.filter(func(unit): return ability.can_infect(unit)).front()
	check(ability.infect(target) and target.player_infection_timer.wait_time == incubation
		and target.infection_source == target.InfectionSource.PLAYER_ABILITY and ability.charges == initial_charges - 1,
		"Direct Infection uses the configured timer and spends one charge")
	for step in 5:
		ability.record_non_converting_kill()
	check(ability.charges == initial_charges and ability.recovery_progress == 0, "Five qualifying kills restore one charge")
	app.queue_free()
	await process_frame


func run() -> void:
	root.size = Vector2i(1280, 720)
	check_economy()
	var profile := P.new(path)
	profile.credit_conversion()
	var draft := profile.begin_edit()
	draft.adjust_virus(710 - draft.build.virus)
	draft.build.reveal_seen = true
	draft.purchase(P.HUNGER)
	draft.assign(P.HUNGER, 2)
	check(profile.apply(draft) == OK, "Save disposable profile")
	await open_editor()
	check(invested() == 0 and space.mutations.is_empty() and editor.reset_button.disabled
		and editor.balance.text == "Вирус: 700" and events.back().kind == "restore",
		"Fresh category has no visible nodes or costs")
	check("1 Вирус" in space.counter.text and "Удерживайте" in space.counter.text,
		"The nucleus explains single investment and acceleration")
	await screenshot("zero")
	await sample_frames("zero")
	await check_mutation_cards()
	check_shared_wallet()
	await check_session()
	await check_visuals()
	check_hold()
	check_cancellation()
	check_exhaustion()
	var original := FileAccess.get_file_as_bytes(path)
	var count: int = space.get_child_count()
	var connections: int = space.investment_requested.get_connections().size()
	var upgrades = editor.upgrades.get_child(0)
	for click in 14:
		mouse(space.core)
	check(invested() == 14 and not space.mutations[INCUBATION].visible and not space.mutations[FOCUS].visible,
		"Clicking 14 times leaves both mutations hidden")
	mouse(space.core)
	await settle()
	check(invested() == 15 and space.mutations[INCUBATION].visible and not space.mutations[FOCUS].visible
		and space.mutations[INCUBATION].mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Only Accelerated Incubation appears at 15")
	check(editor.core_hint.stats[0].value == "9 с" and editor.core_hint.stats[1].value == "3",
		"Development card reads the pending incubation level")
	press(true)
	editor._process(0.0)
	check(not editor.perk_tooltip.visible, "The core card stays out of the way during investment")
	await screenshot("first")
	press(false)
	var node = space.mutations[INCUBATION]
	editor._invest_infection(18)
	check(invested() == 34 and not space.mutations[FOCUS].visible, "Primary Focus stays hidden at 34")
	mouse(space.core)
	check(invested() == 35 and space.mutations[FOCUS].visible, "Primary Focus appears at 35")
	check(editor.core_hint.stats[0].value == "9 с" and editor.core_hint.stats[1].value == "4",
		"Development card reads the pending charge level")
	editor._invest_infection(119)
	check(invested() == 154 and space.mutations[INCUBATION] == node and space.mutations[FOCUS].visible
		and editor.balance.text == "Вирус: 546" and FileAccess.get_file_as_bytes(path) == original,
		"154 uses the same nodes and does not write before Apply")
	check(space.get_child_count() == count and space.investment_requested.get_connections().size() == connections
		and editor.upgrades.get_child(0) == upgrades, "Investment does not rebuild the screen or add callbacks")
	editor.apply_button.pressed.emit()
	check(P.new(path).state.virus == 546 and P.new(path).state.categories.racial_abilities.infection_invested == 154,
		"Apply persists between thresholds")
	editor._reset()
	check(invested() == 0 and editor.draft.build.virus == 700 and editor.draft.build.slots[2] == P.HUNGER
		and not node.visible and node.text.is_empty(), "Exact 154 refund retains the loadout and hides mutations")
	editor.request_exit()
	editor.leave_dialog.get_ok_button().pressed.emit()
	await settle()
	app.queue_free()
	await process_frame
	events.clear()
	await open_editor()
	check(invested() == 154 and events.size() == 1 and events[0].kind == "restore"
		and space.mutations[FOCUS].visible and editor.draft.build.virus == 546
		and space.visual.growth == space.visual.target_growth and space.visual.pulse == 0.0
		and space.visual.cells.values().all(func(cell): return cell.remaining == 0.0), "Reload restores without replay")
	editor._reset()
	events.clear()
	press(true)
	space._process(12.0)
	press(false)
	check(invested() == 550 and editor.draft.build.virus == 150 and events.size() == 2
		and events.back().crossings.map(func(item): return item.threshold) == THRESHOLDS
		and events.back().reached_maximum and not space.is_processing_input(),
		"One long frame emits all ten transitions and stops at maximum")
	space._process(1.0)
	check(space.visual.cells.size() == 2 and space.visual.growth == 1.0
		and space.visual.cells.values().all(func(cell): return cell.rank == 5 and cell.remaining == 0.0),
		"A single large packet settles to two mature cells")
	mouse(space.core)
	check(invested() == 550 and events.size() == 2, "Repeated click at maximum is ignored")
	mouse(editor.categories.buttons[CATEGORY])
	await settle()
	await screenshot("maximum")
	for dimensions in [Vector2i(960, 720), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		await settle()
		var left: Rect2 = space.mutations[INCUBATION].get_global_rect()
		var right: Rect2 = space.mutations[FOCUS].get_global_rect()
		for id in [INCUBATION, FOCUS]:
			await hover_mutation(space.visual.cells[id])
			check(editor.perk_tooltip.visible and editor.perk_tooltip._hint.progress.level == 5
				and root.get_visible_rect().encloses(editor.perk_tooltip.get_global_rect()),
				"Mutation card fits at %s for %s" % [dimensions, id])
			check(not space.mutation_areas[id].get_global_rect().intersects(space.core.get_global_rect()),
				"Mutation hover area leaves the nucleus free at %s" % dimensions)
		check(not left.intersects(space.core.get_global_rect()) and not right.intersects(space.core.get_global_rect())
			and left.position.x >= editor.upgrades.get_global_rect().end.x
			and right.end.x <= editor.learned.get_global_rect().position.x,
			"Both mutation labels fit at %s" % dimensions)
		if dimensions.x == 960:
			await screenshot("narrow")
	editor.categories.select(P.MAIN_CATEGORY)
	editor._reset()
	check(invested() == 550 and editor.draft.build.virus == 160, "Main reset preserves invested Virus")
	editor.draft.purchase(P.HUNGER)
	editor.draft.assign(P.HUNGER, 2)
	editor._refresh()
	editor.categories.select(CATEGORY)
	editor._apply()
	editor._reset()
	editor._reset()
	check(editor.draft.build.virus == 700 and invested() == 0, "Maximum refund happens once")
	check(editor.core_hint.stats[0].value == "10 с" and editor.core_hint.stats[1].value == "3",
		"Reset restores the baseline development card")
	editor.request_exit()
	editor.leave_dialog.get_ok_button().pressed.emit()
	await settle()
	app.queue_free()
	await process_frame
	events.clear()
	await open_editor()
	check(events.size() == 1 and events[0].kind == "restore" and invested() == 550
		and not space._available and space.mutations[FOCUS].visible and space.mutations[INCUBATION].visible,
		"Reload at the cap restores both mutations and blocks investment")
	await check_mission(8, 5.0)
	profile = P.new(path)
	check(profile.state.categories.racial_abilities.infection_invested == 550 and profile.state.virus == 150,
		"Discarding the reset preserves saved maximum")
	check(profile.reset_progress() == OK and P.new(path).state.categories.racial_abilities.infection_invested == 0,
		"Global reset removes investment")
	draft = profile.begin_edit()
	draft.build.initial_unlocked = true
	draft.build.reveal_seen = true
	draft.adjust_virus(10)
	draft.purchase(P.HUNGER)
	draft.assign(P.HUNGER, 2)
	check(profile.apply(draft) == OK, "Save the zero-investment mission fixture")
	await open_editor()
	await check_mission(3, 10.0)
	DirAccess.remove_absolute(path)
	print("Infection progression: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
