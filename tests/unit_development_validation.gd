# Godot --headless --path . --script res://tests/unit_development_validation.gd --fixed-fps 60
extends "res://tests/development_categories_validation.gd"

const U := P.UNITS
const BUILD := preload("res://scripts/zombie_mission_build.gd")
const UNIT := P.UNIT_DEVELOPMENT
const IDS := [U.HUNGRY_GRASP, U.HORDE_FURY, U.DEATH_IS_NOT_THE_END]
const MISSION := preload("res://scenes/village_simulation_map.tscn")
const ZOMBIE := preload("res://scenes/zombie.tscn")

class Handler extends RefCounted:
	var count := 0

var captures := false
var events: Array = []
var editor: Control
var space: Control
var basic: Control


func funded() -> P.Draft:
	var profile := P.new(path)
	var draft := profile.begin_edit()
	draft.adjust_virus(1000 - draft.build.virus)
	draft.build.initial_unlocked = true
	draft.build.reveal_seen = true
	return draft


func buy_form(draft: P.Draft, form: String) -> void:
	for parent in P.NODES[form].requires:
		for prerequisite in P.NODES[parent].requires:
			if P.level(draft.build, prerequisite) == 0:
				draft.purchase(prerequisite)
		while P.level(draft.build, parent) < P.NODES[form].requires[parent]:
			var before := P.level(draft.build, parent)
			draft.purchase(parent)
			if P.level(draft.build, parent) == before:
				break
	draft.purchase(form)


func totals(draft: P.Draft) -> Dictionary:
	return draft.build.categories.unit_development.invested_by_form


func synthetic() -> Dictionary:
	var definitions := U.DEFINITIONS.duplicate(true)
	for form in [U.BRUTE, U.HOUND, U.CARRIER]:
		var threshold := 100 if form == U.BRUTE else 75
		definitions[form] = {"id": form, "form": form, "kind": U.Kind.PASSIVE,
			"threshold": threshold, "presentation": "test", "parameters": {}}
	return definitions


func check_economy() -> void:
	var draft := funded()
	draft.purchase(P.FLESH)
	draft.purchase(P.FLESH)
	draft.purchase(U.BRUTE)
	draft.refund(U.BRUTE)
	check(P.is_revealed(draft.build, U.BRUTE) and not P.Draft.unit_access(draft.build) and draft.invest_unit(U.BASIC, 1).is_empty(),
		"Historical discovery and funds do not provide access")
	for form in P.FORMS:
		draft = funded()
		buy_form(draft, form)
		check(P.Draft.unit_access(draft.build) and draft.invest_unit("", 1).accepted == 1,
			"Each owned form opens Basic independently " + form)
		for other in P.FORMS:
			check(draft.invest_unit(other, 50).is_empty() and totals(draft)[other] == 0
				and U.capacity(other) == 0 and U.unlocked(other, 1000).is_empty(),
				"Unimplemented core rejects investment " + other)
			if other != form:
				check(draft.invest_unit(other, 50, synthetic()).is_empty(), "Locked configured form " + other)
	draft = funded()
	buy_form(draft, U.BRUTE)
	var initial: int = draft.build.virus
	for value in [null, 0, -1, 1.5, "1", true]:
		check(draft.invest_unit(U.BASIC, value).is_empty() and draft.build.virus == initial,
			"Invalid request " + str(value))
	check(draft.invest_unit("unknown", 1).is_empty(), "Unknown form")
	var crossed := []
	var previous := 0
	for amount in [0, 49, 50, 51, 99, 100, 101, 149, 150]:
		if amount > 0:
			var change := draft.invest_unit(U.BASIC, amount - previous)
			crossed.append_array(change.crossings.map(func(item): return item.id))
		check(U.unlocked("", totals(draft).zombie) == IDS.slice(0, amount / 50)
			and draft.build.virus == initial - amount and totals(draft).zombie == amount,
			"Threshold and exact spending at %d" % amount)
		previous = amount
	check(crossed == IDS and draft.invest_unit("", 1).is_empty(), "Each unlock only once")
	draft.reset_category(UNIT)
	var batch := draft.invest_unit("", P.MAX_VIRUS)
	check(batch.accepted == 150 and batch.reached_maximum and batch.crossings.map(func(entry): return entry.id) == IDS
		and batch.crossings.all(func(entry): return not entry.has("level")), "Single transaction crosses all thresholds")
	draft.reset_category(UNIT)
	draft.adjust_virus(7 - draft.build.virus)
	check(draft.invest_unit("", 100).accepted == 7 and draft.build.virus == 0
		and draft.invest_unit("", 1).is_empty(), "Wallet exhaustion")


func check_resets() -> void:
	var draft := funded()
	var defs := synthetic()
	buy_form(draft, U.BRUTE)
	buy_form(draft, U.HOUND)
	draft.invest_infection(20)
	draft.invest_unit("", 150)
	draft.invest_unit(U.BRUTE, 200, defs)
	draft.invest_unit(U.HOUND, 200, defs)
	var before: int = draft.build.virus
	check(totals(draft) == {"zombie": 150, "brute": 100, "hound": 75, "carrier": 0}
		and P.Draft.wallet_total(draft.build) == 1000, "Independent capacities and shared wallet")
	var manual := P.Draft.new(draft.build, 0)
	manual.reset_category(UNIT)
	manual.reset_category(UNIT)
	check(manual.build.virus == before + 325 and manual.build.paid == draft.build.paid
		and manual.build.categories.racial_abilities.infection_invested == 20
		and not manual.can_reset_category(UNIT), "Manual reset refunds 325 once")
	var main := P.Draft.new(draft.build, 0)
	main.reset_category(P.MAIN_CATEGORY)
	main.reset_category(P.MAIN_CATEGORY)
	check(main.build.virus == 980 and not P.Draft.unit_access(main.build)
		and main.build.categories.racial_abilities.infection_invested == 20
		and totals(main) == totals(funded()), "Main reset refunds everything except Infection")
	draft.refund(U.BRUTE)
	check(draft.build.virus == before + 100 + 25 and totals(draft).brute == 0
		and totals(draft).zombie == 150 and totals(draft).hound == 75
		and P.Draft.unit_access(draft.build), "IDEA-009.70 refunds only Brute")
	draft.refund(U.HOUND)
	check(draft.build.virus == before + 325 + 25 + 30 and totals(draft) == totals(funded())
		and not P.Draft.unit_access(draft.build), "Final form refunds the remaining 225")
	draft = funded()
	buy_form(draft, U.BRUTE)
	buy_form(draft, U.CARRIER)
	for form in [U.BASIC, U.BRUTE, U.CARRIER]:
		draft.invest_unit(form, 200, defs)
	draft.refund(P.FLESH)
	draft.refund(P.FLESH)
	check(draft.build.virus == 1000 and totals(draft) == totals(funded()) and draft.build.paid.is_empty(),
		"One refund closes both dependent forms and returns all investments")


func check_persistence() -> void:
	var profile := P.new(path)
	var draft := profile.begin_edit()
	draft.adjust_virus(1000)
	draft.build.initial_unlocked = true
	draft.build.reveal_seen = true
	buy_form(draft, U.BRUTE)
	draft.purchase(P.HUNGER)
	draft.assign(P.HUNGER, 2)
	draft.invest_infection(20)
	draft.invest_unit("", 100)
	draft.build.categories["extra"] = {"marker": 42}
	var before := BUILD.new(profile.state, 7.8, true)
	check(before.unlocked_unit_abilities("").is_empty() and profile.state.virus == 0, "Unapplied funds are isolated")
	var stale := profile.begin_edit()
	check(profile.apply(draft) == OK and profile.apply(stale) == ERR_BUSY and stale.invest_unit("", 1).is_empty(),
		"Apply and stale edit rejection")
	var config := ConfigFile.new()
	config.load(path)
	var saved_bytes := FileAccess.get_file_as_bytes(path)
	check(config.get_value("zombies", "version") == 4 and P.new(path).state == draft.build
		and P.new(path).state == draft.build and FileAccess.get_file_as_bytes(path) == saved_bytes,
		"v4 repeated loads preserve actual prices, slots, Infection and extras")
	var mission := MISSION.instantiate()
	mission.configure_progression(profile)
	root.add_child(mission)
	var snapshot: BUILD = mission.mission_build
	var unit := ZOMBIE.instantiate()
	snapshot.prepare_zombie(unit, false)
	check(snapshot.unlocked_unit_abilities("") == IDS.slice(0, 2) and snapshot.unlocked_unit_abilities("", true).is_empty()
		and unit.unit_abilities != null and unit.unit_abilities._handlers.keys() == IDS.slice(0, 2)
		and snapshot.uses_for(P.HUNGER) > 0, "Both implemented IDs become executable")
	unit.free()
	var synthetic_build := BUILD.new(profile.state, 7.8, true, null, {U.HORDE_FURY: Handler})
	var a := ZOMBIE.instantiate()
	var b := ZOMBIE.instantiate()
	synthetic_build.prepare_zombie(a, false)
	synthetic_build.prepare_zombie(b, false)
	check(a.unit_abilities != null and a.unit_abilities != b.unit_abilities
		and a.unit_abilities._handlers[U.HORDE_FURY] != b.unit_abilities._handlers[U.HORDE_FURY],
		"Applied availability gives independent handlers")
	a.free()
	b.free()
	var changed := profile.begin_edit()
	changed.refund(U.BRUTE)
	check(profile.apply(changed) == OK and snapshot.unlocked_unit_abilities("") == IDS.slice(0, 2)
		and BUILD.new(profile.state, 7.8).unlocked_unit_abilities("").is_empty(), "Mission snapshot survives a live reset")
	mission.free()
	var original := FileAccess.get_file_as_bytes(path)
	var invalid := profile.begin_edit()
	invalid.build.virus += 1
	check(profile.apply(invalid) == ERR_INVALID_DATA, "Reject unauthorized change to the total")
	var failed := profile.begin_edit()
	buy_form(failed, U.BRUTE)
	failed.invest_unit("", 50)
	profile.path = path + "/unwritable"
	check(profile.apply(failed) != OK and profile.can_edit(failed) and totals(failed).zombie == 50
		and profile.state == changed.build and original == FileAccess.get_file_as_bytes(path),
		"Failed write preserves draft and last applied state")
	var limit := profile.begin_edit()
	limit.adjust_virus(P.MAX_VIRUS)
	buy_form(limit, U.BRUTE)
	limit.invest_unit("", 150)
	limit.reset()
	check(P.Draft.wallet_total(limit.build) == P.MAX_VIRUS and limit.build.virus == P.MAX_VIRUS - 20,
		"Checked arithmetic at the signed limit")
	var gift := P.new(path)
	gift.state.virus = P.MAX_VIRUS - 20 - 34
	gift.credit_conversion()
	check(P.Draft.wallet_total(gift.state) == P.MAX_VIRUS and gift.save_error != OK,
		"Conversion cannot overflow the refundable total")
	for value in [-1, 1.5, 151, {"bad": 1}, null, 50]:
		var broken := profile.begin_edit()
		totals(broken).zombie = value
		check(profile.apply(broken) == ERR_INVALID_DATA, "Invalid or inaccessible total " + str(value))
	var corrupt := draft.build.duplicate(true)
	for data in [{"zombie": 151}, {"unknown": 1}, {"brute": 1}, {"hound": 20}, {"zombie": -1},
			{"zombie": 1.5}, [], null]:
		corrupt.categories.unit_development.invested_by_form = data
		config.set_value("zombies", "profile", corrupt)
		config.save(path)
		var bytes := FileAccess.get_file_as_bytes(path)
		var bad := P.new(path)
		bad.flush()
		check(bad.save_error != OK and not bad.can_edit(bad.begin_edit()) and bytes == FileAccess.get_file_as_bytes(path),
			"Malformed profile preserved " + str(data))
	corrupt.categories.unit_development = {}
	config.set_value("zombies", "profile", corrupt)
	config.save(path)
	check(totals(P.new(path).begin_edit()) == totals(funded()), "Missing fields default to zero")
	corrupt.virus = P.MAX_VIRUS
	config.set_value("zombies", "profile", corrupt)
	config.save(path)
	check(P.new(path).save_error != OK, "Reject overflow including paid prices and Infection")
	DirAccess.remove_absolute(path)


func shot(label: String) -> void:
	if not captures:
		return
	if not label.begins_with("hint"):
		var move := InputEventMouseMotion.new()
		move.position = Vector2(18, 18)
		move.global_position = move.position
		root.push_input(move, true)
	await settle()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/unit_development_%s.png" % label)


func press_core(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = basic.core.get_global_rect().get_center()
	event.global_position = event.position
	root.push_input(event, true)


func check_screen() -> void:
	var app := MAIN.instantiate()
	app.set_meta("progression_path", path)
	root.add_child(app)
	app.developer_mode = true
	app.progression.credit_conversion()
	app.progression.state.virus = 1000
	select_zombies(app)
	app._open_development()
	await settle()
	editor = app.development
	space = editor.unit_space
	basic = space.trees[U.BASIC]
	var tabs = editor.categories
	var draft: P.Draft = editor.draft
	tabs.select(UNIT)
	mouse(tabs.buttons[UNIT])
	check(tabs.active_id == P.MAIN_CATEGORY and tabs.buttons[UNIT].disabled and not space.is_visible_in_tree(),
		"Locked tab rejects programmatic and pointer input in developer mode")
	await shot("locked")
	for form in P.FORMS:
		buy_form(draft, form)
	editor._refresh()
	mouse(tabs.buttons[UNIT])
	await settle()
	check(tabs.active_id == UNIT and space.trees.size() == 4 and basic.available and basic.growth == 0.0
		and basic.nodes.is_empty() and basic.core_hint.stats.is_empty() and not basic.core_hint.has("progress")
		and not basic.core_hint.has("note"), "Shared canvas with no thresholds or numeric progress")
	check(basic.core.texture == space.ZOMBIE_CORE and basic.title.text == "Зомби"
		and basic.core_hint.title == basic.title.text, "The zombie tree uses its own core and matching title")
	for form in P.FORMS:
		var tree = space.trees[form]
		check(tree.owned and not tree.available and tree.maximum == 0 and tree.growth == 0.0
			and tree.nodes.is_empty() and tree.core.modulate != Color.WHITE,
			"Shadowed core with roots only " + form)
		mouse(tree.core)
	check(totals(draft).zombie == 0, "Other cores cannot spend")
	var old_center: Vector2 = space._view_center
	Input.action_press("camera_right")
	space._process(0.1)
	Input.action_release("camera_right")
	check(space._view_center.x > old_center.x, "Shared camera pans across all cores")
	space.reset_view()
	await shot("zero")
	var hover := InputEventMouseMotion.new()
	hover.position = basic.core.get_global_rect().get_center()
	hover.global_position = hover.position
	root.push_input(hover, true)
	editor._update_perk_tooltip()
	check(editor.perk_tooltip.visible and editor.perk_tooltip._hint == basic.core_hint
		and "ЛКМ" in basic.core_hint.usage, "Only the feeding instructions and description appear at the core")
	await shot("hint_core")
	var menu_players: Array[Node] = app._menu_audio.find_children("*", "AudioStreamPlayer", true, false)
	check(menu_players.size() == 3, "Only the menu music and click players are present")
	var wood: AudioStreamPlayer = space._wood
	var recording: AudioStreamWAV = wood.stream
	check(recording == space.WOOD_SOUND and is_equal_approx(recording.get_length(), 3.4)
		and recording.loop_mode == AudioStreamWAV.LOOP_DISABLED, "The original wood sound loads without looping")
	space.progression_changed.connect(func(change): events.append(change))
	mouse(basic.core)
	check(totals(draft).zombie == 1 and not space.is_holding(), "Single click")
	check(wood.playing and wood.bus == &"UI", "The first investment starts the wood sound on UI")
	press_core(true)
	wood.stop()
	space._process(0.35)
	check(basic.activity > 0, "Feeding activates the pulse")
	check(totals(draft).zombie == 2, "Fractional repeat")
	space._process(0.05)
	check(totals(draft).zombie == 3, "Fractional carry")
	space._process(1.6)
	check(totals(draft).zombie == 19 and space.absorption_rate == 25.0, "Two seconds")
	space._process(2.0)
	check(totals(draft).zombie == 69 and space.absorption_rate == 50.0, "Four seconds")
	space._process(2.0)
	check(totals(draft).zombie == 150 and not space.is_holding() and events.back().reached_maximum,
		"Large delta stops at capacity")
	check(not wood.playing, "Holding through the last investment does not restart the sound")
	press_core(false)
	editor._reset()
	press_core(true)
	space._process(6.1)
	press_core(false)
	check(events.back().crossings.map(func(item): return item.id) == IDS and not space.is_holding(),
		"Single batch reports all unlocks")
	editor._reset()
	press_core(true)
	tabs.select(P.RACIAL_ABILITIES)
	check(not wood.playing, "Leaving the unit category stops the wood sound")
	check(app._menu_audio.find_children("*", "AudioStreamPlayer", true, false) == menu_players,
		"Feeding, reset and navigation create no additional menu players")
	tabs.select(UNIT)
	check(not space.is_holding() and totals(draft).zombie == 1, "Tab change cancels hold")
	press_core(false)
	press_core(true)
	editor.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not space.is_holding(), "Focus loss cancels hold")
	press_core(false)
	press_core(true)
	basic.core.mouse_exited.emit()
	check(not space.is_holding(), "Leaving core cancels hold")
	press_core(false)
	press_core(true)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	space._gui_input(wheel)
	check(not space.is_holding() and space.zoom > 1.0, "Zoom cancels hold")
	press_core(false)
	space.reset_view()
	editor._reset()
	press_core(true)
	editor._reset()
	space._process(1.0)
	check(not space.is_holding() and totals(draft).zombie == 0, "Reset interrupts an active hold")
	press_core(false)
	var started := Time.get_ticks_usec()
	for step in 150:
		editor._invest_unit("", 1)
	var elapsed := Time.get_ticks_usec() - started
	print("150 single investments, including UI updates, in %d us" % elapsed)
	check(basic.nodes.size() == 3 and not space.is_holding(), "All single investments update one tree")
	editor._reset()
	for amount in [25, 49, 50, 75, 100, 150]:
		editor._invest_unit("", amount - totals(draft).zombie)
		space._process(1.0)
		check(basic.nodes.keys() == IDS.slice(0, amount / 50) and is_equal_approx(basic.growth, amount / 150.0),
			"Growth and node visibility at %d" % amount)
		if amount == 25 or amount == 75:
			check(is_equal_approx(basic.displayed, basic.growth), "Continuous growth reaches the investment")
			await shot(str(amount))
			continue
		if amount == 49:
			check(basic.nodes.is_empty() and (not editor.perk_tooltip.visible or editor.perk_tooltip._hint == basic.core_hint),
				"No hidden ability information")
		else:
			await shot(str(amount))
			await settle()
			var node = basic.nodes.get(IDS[amount / 50 - 1])
			if node == null:
				continue
			var move := InputEventMouseMotion.new()
			move.position = node.get_global_rect().get_center()
			move.global_position = move.position
			root.push_input(move, true)
			await settle()
			check(editor.perk_tooltip.visible and editor.perk_tooltip._hint == node.hint
				and not node.hint.has("level") and not node.hint.has("progress") and not node.hint.stats.is_empty()
				and node.hint.icon == U.definition(IDS[amount / 50 - 1]).icon and not str(amount) in node.hint.note,
				"Standard tooltip with no ranks %d" % amount)
			if amount == 50:
				await shot("hint")
			else:
				await shot("hint_%d" % amount)
	check(basic.mature and not basic.available and "созрело" in basic.core_hint.usage,
		"Mature core changes its description and accepts no more Virus")
	var balance: int = draft.build.virus
	mouse(basic.core)
	check(draft.build.virus == balance and not space.is_holding(), "No extra cost at maturity")
	root.push_input(hover, true)
	await settle()
	await shot("hint_mature")
	if captures:
		space.zoom = 0.55
		space._update_view()
		await shot("minimum_zoom")
		space.reset_view()
		root.size = Vector2i(960, 540)
		await shot("narrow")
		root.size = Vector2i(1280, 720)
		await settle()
	var reset := InputEventMouseButton.new()
	reset.button_index = MOUSE_BUTTON_LEFT
	reset.pressed = true
	editor._reset_input(reset)
	editor._process(2.1)
	check(basic.nodes.is_empty() and basic.growth == 0
		and (not editor.perk_tooltip.visible or editor.perk_tooltip._hint == basic.core_hint)
		and editor.reset_button.disabled, "Confirmed reset clears nodes and hint")
	check(basic.reset_left > 0.0 and basic._remnants.all(func(node): return node.hint.is_empty() and node.mouse_filter == Control.MOUSE_FILTER_IGNORE),
		"Withering leaves no interactive nodes")
	space._process(0.75)
	await shot("wither")
	space._process(1.0)
	check(basic.displayed == 0.0 and basic._remnants.is_empty(), "Withering ends at the original roots")
	await shot("reset")
	editor._invest_unit("", 100)
	editor._apply()
	check(app.progression.state.categories.unit_development.invested_by_form.zombie == 100
		and not editor.draft.changed(), "Apply publishes the draft")
	editor._reset()
	editor.request_exit()
	check(editor.leave_dialog.visible and not space.navigation_enabled, "Modal blocks navigation")
	editor.leave_dialog.get_ok_button().pressed.emit()
	await settle()
	app._open_development()
	tabs.select(UNIT)
	await settle()
	check(basic.nodes.size() == 2 and basic.invested == 100, "Discard and re-entry restore applied nodes")
	press_core(true)
	editor.draft.reset()
	editor._process(0.01)
	check(tabs.active_id == P.MAIN_CATEGORY and tabs.buttons[UNIT].disabled and not space.is_holding()
		and basic.nodes.is_empty(), "Lost access cancels interaction and returns to main")
	press_core(false)
	editor.request_exit()
	editor.leave_dialog.hide()
	tabs.select(UNIT)
	check(tabs.active_id == P.MAIN_CATEGORY and tabs.buttons[UNIT].disabled, "Modal close preserves lock")
	editor.open(app.progression, app.settings.keys, true, 500.0)
	tabs.select(UNIT)
	press_core(true)
	app.progression.credit_conversion()
	space._process(0.5)
	editor._process(0.01)
	check(not space.is_holding() and tabs.active_id == P.MAIN_CATEGORY and basic.nodes.is_empty(),
		"Stale draft blocks further investment and clears ability information")
	press_core(false)
	app.queue_free()
	await settle()


func run() -> void:
	root.size = Vector2i(1280, 720)
	captures = "--capture-units" in OS.get_cmdline_user_args()
	check_economy()
	check_resets()
	check_persistence()
	await check_screen()
	DirAccess.remove_absolute(path)
	print("Unit Development: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
