# Godot --headless --path . --script res://tests/development_categories_validation.gd --fixed-fps 60
extends SceneTree

const MAIN := preload("res://scenes/main.tscn")
const P := preload("res://scripts/zombie_progression.gd")
const CATALOG := preload("res://scripts/mission_catalog.gd")
const CATEGORIES := preload("res://scripts/development_categories.gd")
const SPACE := preload("res://scripts/development_space.gd")

var path := "res://.godot/categories_%d.cfg" % OS.get_process_id()
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func settle() -> void:
	for frame in 4:
		await process_frame


func capture(label: String) -> void:
	if "--capture-categories" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/categories_%s.png" % label)


func select_zombies(app: Node) -> void:
	app._open_race_selection()
	# Keep the fixture independent of the player's saved cursor selection.
	app.selected_race = "zombie"
	app._roll_race_preview_appearances()
	app._update_preview()


func mouse(target: Control, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var position := target.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = position
		event.global_position = position
		event.pressed = pressed
		root.push_input(event, true)


func check_configuration() -> void:
	var definitions: Array = CATALOG.RACES.zombie.development_categories
	check(definitions.size() == 3 and definitions[0].id == "main" and definitions[1].id == "racial_abilities"
		and definitions[2].id == "unit_development" and definitions[2].title == "Развитие юнитов"
		and definitions[0].title == "Основное древо" and definitions[1].title == "Расовые способности",
		"Zombie categories have stable keys and ordered Russian titles")
	check(not CATALOG.RACES.human.has("development_categories"), "Humans have no development categories")
	var host := Control.new()
	root.add_child(host)
	var panel := CATEGORIES.new()
	host.add_child(panel)
	var extra := definitions.duplicate()
	extra.append({"id": "test_only", "title": "Test"})
	extra.append(definitions[0])
	extra.append({"id": "missing", "title": "Missing"})
	panel.setup(host, extra, {"main": SPACE.new(), "racial_abilities": SPACE.new(),
		"unit_development": SPACE.new(), "test_only": SPACE.new()})
	panel.select("test_only")
	panel.select("missing")
	check(panel.buttons.size() == 4 and panel.active_id == "test_only" and panel.active_space().visible,
		"A fourth category works, duplicates and missing content are ignored")
	host.queue_free()


func check_profiles() -> void:
	var config := ConfigFile.new()
	var slots := P.empty_slots()
	slots[2] = P.HUNGER
	var legacy := {"virus": 50, "paid": {P.FLESH: [8], P.HUNGER: [10]}, "slots": slots,
		"reveal_seen": true, "archive_humans": PackedStringArray(["artisan"]), "other_data": "keep"}
	for version in [1, 2, 3]:
		var data := legacy.duplicate(true)
		if version == 1:
			data.first_victory = true
		else:
			data.initial_unlocked = true
		if version == 3:
			data.revealed = PackedStringArray([P.SALIVA, P.TENDONS])
		config.set_value("zombies", "version", version)
		config.set_value("zombies", "profile", data)
		check(config.save(path) == OK, "Write disposable v%d profile" % version)
		var profile := P.new(path)
		check(profile.save_error == OK and profile.state.categories == P._fresh_state().categories
			and profile.state.virus == 50 and profile.state.paid == legacy.paid and profile.state.slots == slots
			and profile.state.archive_humans == legacy.archive_humans and profile.state.other_data == "keep",
			"v%d retains purchases, slots, currency, archive and other fields" % version)
		var draft := profile.begin_edit()
		draft.build.categories["test_only"] = {"marker": 1}
		draft.reset_category(P.MAIN_CATEGORY)
		check(draft.build.virus == 68 and draft.build.categories.test_only.marker == 1
			and not profile.state.categories.has("test_only"), "Main reset leaves other category data and saved state intact")
		check(profile.apply(draft) == OK and P.new(path).state == draft.build,
			"Category data survives the existing save path")
		check(profile.reset_progress() == OK and P.new(path).state.categories == P._fresh_state().categories
			and profile.state.virus == 0 and not profile.state.initial_unlocked, "Global reset clears all category data")
	# Restore a v3 profile without category data for the real screen.
	check(config.save(path) == OK, "Restore legacy fixture")


func run() -> void:
	root.size = Vector2i(1280, 720)
	check_configuration()
	check_profiles()
	var app := MAIN.instantiate()
	app.set_meta("progression_path", path)
	root.add_child(app)
	select_zombies(app)
	app._open_development()
	await settle()
	var editor = app.development
	var categories = editor.categories
	var tree = editor.tree
	var space = editor.infection_space
	var draft = editor.draft
	var before := FileAccess.get_file_as_bytes(path)
	await capture("main")
	check(categories.active_id == P.MAIN_CATEGORY and categories.buttons.size() == 3
		and tree.is_processing() and not space.is_processing() and editor.slots[2].ability == P.HUNGER,
		"Main tree opens first with the saved loadout")
	check(tree.get_child(0).material == tree._material and tree._fog_layer.get_index() < tree._overlay.get_index(),
		"Background and fog stay behind the painted tree")
	for dimensions in [Vector2i(960, 720), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		await settle()
		var panel: Rect2 = categories.get_global_rect()
		check(categories.buttons.values().all(func(tab): return panel.encloses(tab.get_global_rect()))
			and not panel.intersects(editor.reset_button.get_global_rect())
			and editor.nodes.values().all(func(node): return not panel.intersects(node.get_global_rect())),
			"Category navigation fits above the main tree at %s" % dimensions)
		if dimensions.x == 960:
			await capture("narrow")
	root.size = Vector2i(1280, 720)
	await settle()
	mouse(tree._core_hover)
	check(categories.active_id == P.MAIN_CATEGORY, "The original core is not a category shortcut")
	mouse(editor.nodes[P.FLESH])
	await settle()
	check(draft.build.virus == 34 and P.level(draft.build, P.FLESH) == 2 and editor.perk_tooltip.visible,
		"Main tree purchase and existing information card work")
	mouse(editor.nodes[P.FLESH], MOUSE_BUTTON_WHEEL_UP)
	var main_zoom: float = tree.zoom
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	editor._reset_input(button)
	editor._process(1.0)
	check(editor.reset_fill.value > 0.0, "Main reset is in progress")
	mouse(categories.buttons[P.RACIAL_ABILITIES])
	await settle()
	await capture("racial")
	check(categories.active_id == P.RACIAL_ABILITIES and categories.buttons[P.RACIAL_ABILITIES].button_pressed
		and not categories.buttons[P.MAIN_CATEGORY].button_pressed and not tree.is_processing()
		and space.is_processing() and not editor.perk_tooltip.visible and editor.reset_button.disabled
		and editor.reset_fill.value == 0.0, "Switch clears hover and hold, disables main input and reset")
	editor._process(2.0)
	editor._reset()
	editor._purchase(P.FLESH)
	button.button_index = MOUSE_BUTTON_RIGHT
	editor._refund_input(button, P.FLESH)
	mouse(space.core, MOUSE_BUTTON_RIGHT)
	await settle()
	await capture("hint")
	check(editor.perk_tooltip.visible and editor.perk_tooltip._hint == editor.core_hint
		and not editor.core_hint.has("progress") and draft.build.virus == 34
		and editor.balance.text == "Вирус: 34" and P.level(draft.build, P.FLESH) == 2,
		"Core uses the existing card and right click cannot spend or refund Virus")
	mouse(space.core, MOUSE_BUTTON_WHEEL_UP)
	Input.action_press("camera_right")
	space._process(0.1)
	Input.action_release("camera_right")
	var center: Vector2 = space._view_center
	check(is_equal_approx(main_zoom, 1.15) and is_equal_approx(space.zoom, main_zoom)
		and center.x > 0.5 and tree._view_center == Vector2(0.5, 0.5),
		"Both canvases use wheel and camera actions, with independent views")
	space.content_bounds = Rect2(0, 0, 3, 1)
	space._view_center = Vector2(3.0, 0.5)
	space._update_view()
	check(space._view_center.x > 1.0, "Expanded content extends the navigation range")
	space.content_bounds = Rect2(0, 0, 1, 1)
	space._view_center = center
	space._update_view()
	var count: int = editor.get_child_count()
	var connections: int = categories.buttons[P.MAIN_CATEGORY].pressed.get_connections().size()
	for iteration in 40:
		categories.select(P.MAIN_CATEGORY)
		categories.select(P.RACIAL_ABILITIES)
	categories.select("unknown")
	check(categories.active_space() == space and space._view_center == center and tree.zoom == main_zoom
		and editor.get_child_count() == count and categories.buttons[P.MAIN_CATEGORY].pressed.get_connections().size() == connections
		and is_same(editor.draft, draft) and editor.draft.build.virus == 34 and FileAccess.get_file_as_bytes(path) == before,
		"Repeated switches preserve the draft and cameras without new nodes, signals or saves")
	check(not tree.navigation_enabled and not tree.is_processing() and space.navigation_enabled,
		"Only the active category handles navigation")
	editor.request_exit()
	categories.select(P.MAIN_CATEGORY)
	check(editor.leave_dialog.visible and not space.navigation_enabled and categories.active_space() == space,
		"Exit confirmation blocks navigation and selection")
	editor.leave_dialog.hide()
	editor.apply_button.pressed.emit()
	check(P.new(path).state.virus == 34 and P.new(path).state.slots[2] == P.HUNGER
		and not editor.draft.changed(), "Apply from the second category saves the shared draft")
	categories.select(P.MAIN_CATEGORY)
	editor._reset()
	check(editor.draft.build.virus == 68 and editor.draft.build.paid.is_empty(), "Main reset refunds exactly once")
	editor.request_exit()
	editor.leave_dialog.get_ok_button().pressed.emit()
	await settle()
	check(app.screen == app.Screen.RACES and not tree.is_processing() and not space.is_processing()
		and not editor.perk_tooltip.visible and app.progression.state.virus == 34,
		"Leaving discards the reset and stops both canvases")
	check(not categories.input_enabled and not tree.navigation_enabled and not space.navigation_enabled,
		"Hidden screen disables the category panel and navigation")
	app._show(app.Screen.MAIN)
	select_zombies(app)
	app._open_development()
	await settle()
	check(categories.active_space() == tree and tree.zoom == 1.0 and space.zoom == 1.0
		and editor.slots[2].ability == P.HUNGER and editor.draft.build.virus == 34,
		"Reopening after race selection restores the applied profile and default views")
	editor.draft.purchase(P.FLESH)
	editor._refresh()
	editor.draft.purchase(P.BRUTE)
	editor._refresh()
	mouse(categories.buttons[P.RACIAL_ABILITIES])
	await settle()
	check(categories.active_space() == space and editor.balance.text == "Вирус: 6",
		"Category switching reflects additional purchases in the shared balance")
	editor.request_exit()
	editor.leave_dialog.get_ok_button().pressed.emit()
	await settle()
	app.progression.state.virus = 0
	app._open_development()
	await settle()
	mouse(categories.buttons[P.RACIAL_ABILITIES])
	await settle()
	check(categories.active_space() == space and editor.balance.text == "Вирус: 0" and not editor.draft.changed(),
		"An unlocked profile with no Virus can still open Racial Abilities")
	editor.request_exit()
	app.progression = P.new(path)
	app.selected_mission = "mission_1"
	app._start_mission()
	await settle()
	check(app.mission.zombie_infection.charges == 3 and app.mission.mission_build.hunger_slot == 2
		and P.level(app.mission.mission_build.build, P.FLESH) == 2 and app.mission.mission_hud.infection_button != null,
		"Mission 1 receives the applied loadout and mandatory Infection")
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("Development categories: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
