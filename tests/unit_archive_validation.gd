# Godot --headless --path . --script tests/unit_archive_validation.gd --fixed-fps 60
extends SceneTree

const MAIN = preload("res://scenes/main.tscn")
const DATA = preload("res://scripts/unit_archive_catalog.gd")
const ZOMBIE_STAGE = preload("res://scripts/unit_archive_zombie_stage.gd")
const P = DATA.PROGRESSION

var _failures := 0
var _checks := 0
var _capture_dir := ""
var _save_path := ProjectSettings.globalize_path("res://.godot/archive-test-%d.cfg" % OS.get_process_id())


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture="):
			_capture_dir = argument.trim_prefix("--capture=")
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(message)


func _esc() -> void:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var old := ConfigFile.new()
	var legacy := P._fresh_state()
	legacy.erase("archive_humans")
	old.set_value("zombies", "version", 3)
	old.set_value("zombies", "profile", legacy)
	_check(old.save(_save_path) == OK, "Legacy profile fixture is writable")
	var app := MAIN.instantiate()
	app.set_meta("progression_path", _save_path)
	root.add_child(app)
	await process_frame
	app.archive_entry_buttons[app.Screen.MAIN].pressed.emit()
	var archive = app.archive
	_check(app.screen == app.Screen.ARCHIVE and archive.is_visible_in_tree(),
		"The archive opens from the main menu")
	await process_frame
	_check(archive._appearance_title.size.y <= 40.0, "The appearance label stays clear of the portrait")
	_check(archive._unit_buttons.size() == 9 and not archive._unit_buttons.zombie.disabled,
		"Both races show all types and the starter zombie is available")
	_check(_detail_sections(archive._description) == ["Описание", "Характеристики"],
		"The starter card shows the description and stats without empty sections")
	_check(app.progression.state.archive_humans.is_empty() and archive._unit_buttons.peasant.disabled
		and archive._unit_buttons.brute.disabled, "Old profiles open with undiscovered humans and unpurchased forms locked")
	archive._select_unit("human", "peasant")
	_check(archive._selected_type == "zombie", "Selecting a locked entry cannot change the displayed card")
	var race_header := _button_starting_with(archive, "⌄    Люди")
	race_header.pressed.emit()
	_check(not archive._unit_buttons.peasant.is_visible_in_tree(), "Race header collapses its list")
	race_header.pressed.emit()
	_check(archive._unit_buttons.peasant.is_visible_in_tree(), "Race header reopens its list")
	archive._appearance_rng.seed = 20261208
	var appearances := {}
	for attempt in 32:
		archive._unit_buttons.zombie.pressed.emit()
		var art: String = archive._selected_skin.art
		if not appearances.has(art):
			appearances[art] = true
			await _capture(art)
	_check(appearances.size() == 4, "Repeated selection can show all four ordinary-zombie skins")
	_esc()
	_check(app.screen == app.Screen.MAIN and not paused, "Esc returns to main menu")

	app.progression.credit_conversion()
	var draft: P.Draft = app.progression.begin_edit()
	draft.adjust_virus(2000 - draft.build.virus)
	for id in [P.FLESH, P.SALIVA]:
		for level in 5:
			draft.purchase(id)
	draft.purchase(P.BRUTE)
	for level in 3:
		draft.purchase(P.HUNGER)
	draft.purchase(P.FORTITUDE)
	draft.purchase(P.SPASM)
	draft.purchase(P.TENDONS)
	draft.purchase(P.GROWTHS)
	draft.assign(P.HUNGER, 0)
	_check(app.progression.apply(draft) == OK, "Development is saved through the normal profile API")
	_check(P.level(app.progression.state, P.HUNGER) == 3 and P.level(app.progression.state, P.FORTITUDE) == 1
		and P.level(app.progression.state, P.SPASM) == 1 and app.progression.state.slots[0] == P.HUNGER,
		"The fixture learns all three player abilities and equips one")
	app.archive_entry_buttons[app.Screen.MAIN].pressed.emit()
	_check(not archive._unit_buttons.brute.disabled and archive._unit_buttons.hound.disabled
		and archive._unit_buttons.carrier.disabled, "Only purchased special forms are unlocked")
	_check(_has_label(archive._description, "180") and _has_label(archive._description, "(225)")
		and _has_label(archive._description, "(13%)"), "The card shows base and developed stats")
	_check(_has_label(archive._description, "Крепкая плоть V") and _has_label(archive._description, "Заразная слюна V")
		and _has_label(archive._description, "Цепкие сухожилия I") and _has_label(archive._description, "Костяные наросты I"),
		"All four purchased passives that affect the unit appear")
	_check(_detail_sections(archive._description) == ["Описание", "Характеристики", "Улучшения"],
		"Purchased passives appear in their own section below stats")
	_check(not _has_label(archive._description, "Зов голода III") and not _has_label(archive._description, "Мёртвая стойкость I")
		and not _has_label(archive._description, "Голодная судорога I"),
		"Learned race abilities are excluded whether assigned or unassigned")
	archive._unit_buttons.brute.pressed.emit()
	_check(_has_label(archive._description, "(2%)") and not _has_label(archive._description, "Заразная слюна V"),
		"The Brute keeps its infection chance and omits the inapplicable perk")
	_check(_detail_sections(archive._description) == ["Описание", "Характеристики", "Способности", "Улучшения"]
		and _has_label(archive._description, "Удар по площади"),
		"The Brute's ability precedes learned upgrades")
	archive._unit_buttons.zombie.pressed.emit()
	await _capture("zombie")
	archive.back_button.pressed.emit()
	await _check_zombie_portraits(app)

	app.selected_race = "zombie"
	app.selected_mission = "mission_1"
	app._start_mission()
	var mission = app.mission
	_check(is_instance_valid(mission) and not paused, "Mission 1 starts through the menu controller")
	if is_instance_valid(mission):
		await _check_mission(app, mission)
	draft = app.progression.begin_edit()
	draft.refund(P.BRUTE)
	_check(app.progression.apply(draft) == OK, "The form refund is applied normally")
	app.archive_entry_buttons[app.Screen.MAIN].pressed.emit()
	_check(archive._unit_buttons.brute.disabled and not archive._unit_buttons.peasant.disabled,
		"Refunding a form relocks it and preserves human discoveries")
	archive.back_button.pressed.emit()
	_check(app.progression.reset_progress() == OK, "Full progress reset is writable")
	app.archive_entry_buttons[app.Screen.MAIN].pressed.emit()
	_check(app.progression.state.archive_humans.is_empty() and archive._unit_buttons.peasant.disabled
		and archive._unit_buttons.brute.disabled, "Full reset relocks residents and purchased forms")
	for entry: Dictionary in DATA.ENTRIES.values():
		for skin: Dictionary in entry.skins:
			if skin.has("art"):
				_check(load(DATA.ART + skin.art + ".webp") is Texture2D, "Imported archive art " + skin.art)
	await process_frame
	app._menu_audio.set_music_active(false)
	await create_timer(0.8).timeout
	root.remove_child(app)
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute(_save_path)
	print("Unit archive: %d/%d checks passed." % [_checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _check_zombie_portraits(app: Node) -> void:
	var draft: P.Draft = app.progression.begin_edit()
	draft.purchase(P.TENDONS)
	draft.purchase(P.HOUND)
	draft.purchase(P.CARRIER)
	_check(app.progression.apply(draft) == OK, "All zombie portraits can be opened through the saved build")
	app.archive_entry_buttons[app.Screen.MAIN].pressed.emit()
	var archive = app.archive
	var heights := {}
	var first_ground := Vector2.ZERO
	await process_frame
	for type_id in ["zombie", P.BRUTE, P.HOUND, P.CARRIER]:
		archive._unit_buttons[type_id].pressed.emit()
		await process_frame
		var stage := archive._appearance as ZOMBIE_STAGE
		var bounds := stage._portrait_rect()
		heights[type_id] = bounds.size.y
		if type_id == "zombie":
			first_ground = stage._ground_point()
		_check(stage._portrait.get_image().detect_alpha() != Image.ALPHA_NONE,
			"%s uses a transparent portrait over the shared cemetery" % type_id)
		_check(stage._ground_point().is_equal_approx(first_ground)
			and is_equal_approx(bounds.end.y, first_ground.y) and not stage.is_processing(),
			"%s is static and aligned to the same ground point" % type_id)
		if type_id != "zombie":
			await _capture(type_id)
		if type_id == P.HOUND:
			_check(_has_label(archive._description, "Прыжок"), "The Runner's pounce appears in its card")
	_check(heights[P.HOUND] < heights.zombie and heights.zombie < heights[P.CARRIER]
		and heights[P.CARRIER] < heights[P.BRUTE], "Portrait sizes follow the four standing heights")
	_check(is_equal_approx(heights[P.HOUND] / heights[P.BRUTE], 22.5 / 33.6)
		and is_equal_approx(heights.zombie / heights[P.BRUTE], 24.192 / 33.6)
		and is_equal_approx(heights[P.CARRIER] / heights[P.BRUTE], 27.0 / 33.6),
		"Portrait scale uses the gameplay model ratios")
	var carrier := archive._appearance as ZOMBIE_STAGE
	_check(carrier._portrait.get_height() >= 720, "Carrier uses a high-resolution Archive portrait")
	var scroll := archive._detail_scroll as ScrollContainer
	var bar := scroll.get_v_scroll_bar()
	_check(bar.is_visible_in_tree()
		and bar.get_global_rect().position.x - archive._description.get_global_rect().end.x >= 10.0,
		"The overflowing Carrier card leaves a gutter before the scrollbar")
	scroll.scroll_vertical = int(bar.max_value)
	_check(scroll.scroll_vertical > 0, "The overflowing Carrier card can scroll")
	scroll.scroll_vertical = 0
	root.size = Vector2i(840, 720)
	await _capture("carrier_narrow")
	root.size = Vector2i(1280, 720)
	archive.back_button.pressed.emit()


func _check_mission(app: Node, mission: Node) -> void:
	var archive = app.archive
	var peasant: Node = _resident(mission, "peasant")
	var artisan: Node = _resident(mission, "artisan")
	var guard: Node = _resident(mission, "guard")
	var priest: Node = _resident(mission, "priest")
	var zombie := preload("res://scenes/zombie.tscn").instantiate()
	zombie.position = peasant.position
	mission.mission_build.prepare_zombie(zombie, false)
	mission.add_child(zombie)
	_check(is_equal_approx(zombie.max_health, 225.0) and is_equal_approx(zombie.infection_chance, 0.13),
		"Archive stats agree with the same passives on a Mission 1 zombie")
	_check(mission.zombie_infection.infect(peasant) and not peasant.is_converted(),
		"Direct ability infects a peasant before conversion")
	artisan.receive_zombie_attack(1.0, 1.0, zombie, true)
	guard.take_damage(1000.0, zombie)
	priest.take_damage(1000.0)
	var discoveries: PackedStringArray = app.progression.state.archive_humans
	_check(discoveries.size() == 3 and "peasant" in discoveries and "artisan" in discoveries and "guard" in discoveries,
		"Direct infection, combat infection and attributed death unlock their types; unattributed death is ignored")
	_check(P.new(_save_path).state.archive_humans == discoveries, "Discoveries survive reloading the profile")
	mission.toggle_tactical_pause()
	_esc()
	_check(paused and mission.menu_paused and mission.tactical_pause, "Esc opens menu over tactical pause")
	app.archive_entry_buttons[app.Screen.PAUSE].pressed.emit()
	_check(app.screen == app.Screen.ARCHIVE and paused and app.mission == mission, "Pause archive keeps the same mission paused")
	_check(not archive._unit_buttons.guard.disabled and archive._unit_buttons.priest.disabled,
		"Archive opened during Mission 1 reflects new discoveries and keeps undiscovered types locked")
	archive._appearance_rng.seed = 20261208
	var variants := {}
	var profiles_match := true
	for attempt in 32:
		archive._unit_buttons.guard.pressed.emit()
		var skin: Dictionary = archive._selected_skin
		var guard_profile: Dictionary = DATA.BALANCE.GUARD_VARIANTS[skin.variant]
		variants[skin.variant] = true
		profiles_match = profiles_match and _has_label(archive._description, String.num(guard_profile.health, 0))
	_check(profiles_match, "Selected guard art and baseline use the same loadout")
	_check(variants.size() == 4 and archive._unit_buttons.has("guard"), "All four guard loadouts share one unit entry")
	var portrait := archive._appearance as TextureRect
	_check(portrait != null and not portrait.is_processing() and portrait.material == null,
		"A human portrait is a static illustration during the mission pause")
	await _capture("guard")
	_esc()
	_check(app.screen == app.Screen.PAUSE and paused and mission.tactical_pause,
		"Esc from archive returns to the same pause menu")
	_esc()
	var escort := _resident(mission, "priest_guard")
	escort.take_damage(1000.0, zombie)
	app.progression.discover_human("priest")
	_esc()
	app.archive_entry_buttons[app.Screen.PAUSE].pressed.emit()
	_check(not archive._unit_buttons.priest_guard.disabled, "Personal escort unlocks its own type")
	archive._unit_buttons.priest_guard.pressed.emit()
	_check(_detail_sections(archive._description) == ["Описание", "Характеристики"],
		"The escort has no ability or upgrade section")
	if not _capture_dir.is_empty():
		await _capture("escort")
		root.size = Vector2i(840, 720)
		await _capture("escort_narrow")
	root.size = Vector2i(1280, 720)
	archive._unit_buttons.priest.pressed.emit()
	_check(_detail_sections(archive._description) == ["Описание", "Характеристики", "Способности"]
		and _has_label(archive._description, "Обнаружение скверны")
		and _has_label(archive._description, "Maledictum"),
		"The priest lists both own abilities without progression upgrades")
	if not _capture_dir.is_empty():
		await _capture("priest")
		root.size = Vector2i(840, 720)
		await _capture("priest_narrow")
		root.size = Vector2i(1280, 720)
	archive.back_button.pressed.emit()
	_check(app.screen == app.Screen.PAUSE and mission.menu_paused, "Back returns to pause")
	_esc()
	_check(app.screen == app.Screen.GAMEPLAY and mission.tactical_pause and not mission.menu_paused,
		"Resuming from pause preserves tactical pause")
	app._dispose_mission()
	app._show(app.Screen.MAIN)


func _resident(mission: Node, type_id: String) -> Node:
	for resident: Node in mission.villagers:
		if resident.get_meta("village_role", "") == type_id:
			return resident
	return null


func _button_starting_with(control: Control, prefix: String) -> Button:
	for button: Button in control.find_children("*", "Button", true, false):
		if button.text.begins_with(prefix):
			return button
	return null


func _has_label(control: Control, value: String) -> bool:
	for label: Label in control.find_children("*", "Label", true, false):
		if label.text == value:
			return true
	return false


func _detail_sections(card: Control) -> Array[String]:
	var sections: Array[String] = []
	for child in card.get_children():
		if child is Label and child.text in ["Описание", "Характеристики", "Способности", "Улучшения"]:
			sections.append(child.text)
	return sections


func _capture(name: String) -> void:
	if _capture_dir.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(_capture_dir.path_join("archive_" + name + ".png")) == OK,
		"Saved archive screenshot " + name)
