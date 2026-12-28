# Godot --headless --path . --script tests/menu_validation.gd --fixed-fps 60
extends SceneTree

var failures := 0
var app: Node

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if ok: print("PASS: ", message)
	else:
		failures += 1
		push_error(message)

func frames(count := 3) -> void:
	for i in range(count):
		await physics_frame
		await process_frame

func esc(echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	event = InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func select_mission(index: int) -> void:
	app._select_mission("village" if index == 0 else "mission_1")

func wheel_at(point: Vector2, direction: MouseButton = MOUSE_BUTTON_WHEEL_UP) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = direction
		event.pressed = pressed
		event.position = point
		event.global_position = point
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func physical_key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func click(title: String) -> void:
	for button in app.pages[app.screen].find_children("*", "Button", true, false):
		if button.text == title:
			button.pressed.emit()
			return
	check(false, "Button exists: " + title)

func pointer_click(title: String, parent: Control = null) -> void:
	if parent == null:
		parent = app.pages[app.screen]
	for button in parent.find_children("*", "Button", true, false):
		if button.text != title: continue
		pointer_click_at(button.get_global_rect().get_center())
		return
	check(false, "Pointer target exists: " + title)

func move_pointer(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	Input.parse_input_event(motion)
	Input.flush_buffered_events()

func pointer_click_at(point: Vector2) -> void:
	move_pointer(point)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func launch() -> void:
	click("Начать игру")
	click("Зомби")
	click("Начать")
	select_mission(0)
	click("Начать миссию")
	await frames(5)

func run() -> void:
	root.size = Vector2i(1280, 720)
	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	await frames()
	check(app.screen == app.Screen.MAIN and app.mission == null and not paused, "Boot opens menu without running gameplay")
	pointer_click("Настройки")
	check(app.screen == app.Screen.SETTINGS, "Settings button opens settings")
	await frames()
	click("Назад")
	check(app.screen == app.Screen.MAIN, "Settings Back returns to main")
	click("Настройки")
	esc()
	check(app.screen == app.Screen.MAIN, "Settings Esc returns to main")
	pointer_click("Начать игру")
	check(app.screen == app.Screen.RACES and app.selected_mission.is_empty() and app.mission == null,
		"Start Game opens race selection before choosing a mission")
	esc()
	check(app.screen == app.Screen.MAIN, "Race selection Esc returns to main")
	click("Начать игру")
	click("Назад")
	check(app.screen == app.Screen.MAIN, "Race selection Back returns to main")
	app.developer_mode = true
	click("Начать игру")
	check(app.selected_race.is_empty() and not app.race_buttons.zombie.button_pressed
		and app.race_start_button.disabled and app.development_button.disabled
		and app.race_preview.get_child_count() == 0 and app.race_details.get_child_count() == 0,
		"Race selection opens empty with no enabled race actions even in developer mode")
	click("Начать")
	check(app.screen == app.Screen.RACES and app.mission == null, "Cannot open the atlas without choosing a race")
	await frames()
	check(root.gui_get_focus_owner() == app.race_back_button, "Initial focus stays off the race list")
	pointer_click("Зомби")
	check(not app.race_start_button.disabled and not app.development_button.disabled and app.mission == null,
		"Race selection enables its actions without launching")
	await frames()
	check(app.race_list.get_global_rect().end.x < app.race_preview.get_global_rect().position.x and app.race_preview.get_global_rect().end.x < app.race_details.get_global_rect().position.x, "Race list, appearance and details form three columns")
	check(app.race_buttons.zombie.button_pressed, "Selected race is highlighted")
	check(app.race_preview.find_children("*", "MeshInstance2D", true, false).size() == 3 and get_nodes_in_group("player_units").is_empty(), "Race preview shows three ordinary zombie portraits without running units")
	var details := ""
	for label in app.race_details.find_children("*", "Label", true, false): details += label.text
	check("Зомби" in details and "Сильные стороны" in details and "Слабые стороны" in details, "Description and strengths/weaknesses appear on the right")
	check(app.race_back_button.position.x < app.race_start_button.position.x and app.race_back_button.global_position.y == app.race_start_button.global_position.y, "Back and Start occupy left and right ends of footer")
	click("Зомби")
	check(app.race_preview.find_children("*", "MeshInstance2D", true, false).size() == 3, "Repeated selection replaces the preview without duplicates")
	click("Развитие")
	check(app.screen == app.Screen.DEVELOPMENT and app.selected_mission.is_empty(), "Development opens before choosing a mission")
	esc()
	await frames()
	check(app.screen == app.Screen.RACES and app.race_buttons.zombie.button_pressed and not app.race_start_button.disabled
		and app.race_preview.find_children("*", "MeshInstance2D", true, false).size() == 3
		and app.race_details.get_child_count() > 0, "Returning from Development restores the selected race and its content")
	app.developer_mode = false
	click("Назад")
	click("Начать игру")
	check(app.selected_race.is_empty() and not app.race_buttons.zombie.button_pressed
		and app.race_start_button.disabled and app.development_button.disabled
		and app.race_preview.get_child_count() == 0 and app.race_details.get_child_count() == 0,
		"Opening race selection from main again clears the previous choice")
	click("Зомби")
	await frames()
	pointer_click("Начать")
	check(app.screen == app.Screen.MISSIONS and app.selected_race == "zombie" and app.mission == null,
		"Start on the race screen opens the atlas with the selected race")
	await frames()
	pointer_click("Назад")
	check(app.screen == app.Screen.RACES and app.race_buttons.zombie.button_pressed,
		"Atlas Back returns to the selected race")
	click("Начать")
	esc()
	check(app.screen == app.Screen.RACES and app.race_buttons.zombie.button_pressed and not app.race_start_button.disabled,
		"Atlas Esc returns to the selected race with its actions available")
	click("Начать")
	await frames()
	var page: Control = app.pages[app.Screen.MISSIONS]
	var world: Control = app.mission_world_map
	check(app.mission_start_button.disabled and not app.mission_details.visible, "Details and Start Mission are unavailable before mission selection")
	check(world.get_global_rect() == page.get_global_rect() and page.size == root.get_visible_rect().size
		and not app.mission_preview.visible and not app.mission_preview.map_rect.has_area(),
		"Atlas fills the viewport before any mission preview is loaded")
	check(world.marker_button("mission_1").visible and world.marker_button("village") == null
		and app.test_map_button.visible, "Only the campaign mission has a world marker")
	click("Начать миссию")
	check(app.screen == app.Screen.MISSIONS and app.mission == null, "Cannot launch without selecting a mission")
	var atlas_frame: Rect2 = world.REGIONS[0].frame
	var atlas_path: String = world.REGIONS[0].path
	var atlas: Texture2D = world._region_texture(atlas_path)
	var viewport_rect := Rect2(Vector2.ZERO, world.size)
	var north: Rect2 = world.REGIONS[1].frame
	var east: Rect2 = world.REGIONS[3].frame
	var all_regions := atlas_frame.merge(north).merge(east).merge(world.REGIONS[2].frame)
	var region_textures: Array[Texture2D] = []
	for region in world.REGIONS:
		region_textures.append(world._region_texture(region.path))
	check(world.REGIONS.size() == 4 and all_regions == world._bounds
		and north.end.y == atlas_frame.position.y and east.position.x == atlas_frame.end.x
		and world.REGIONS[2].frame.position == Vector2(east.position.x, north.position.y)
		and viewport_rect.grow(0.01).encloses(world._screen_rect(all_regions)),
		"Opening the atlas frames four neighboring regions around the unchanged mission coordinates")
	var distinct_textures := {}
	for texture in region_textures:
		if texture != null and texture.get_size() == Vector2(4096, 2305):
			distinct_textures[texture.resource_path] = true
	check(distinct_textures.size() == 4, "Each region loads its own full-resolution artwork")
	for i in range(10):
		wheel_at(viewport_rect.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(world.camera_zoom, world.MIN_ZOOM) and viewport_rect.encloses(world._screen_rect(all_regions)),
		"Minimum zoom exposes the whole connected world with space around it")
	for i in range(18):
		wheel_at(viewport_rect.get_center())
	check(is_equal_approx(world.camera_zoom, world._max_browse_zoom()) and atlas.get_width() >= 4096,
		"Manual zoom reaches the display-aware limit with the same full-resolution atlas")
	for region in world.REGIONS:
		var frame: Rect2 = region.frame
		world._set_browse_view(frame.get_center(), world.MAX_ZOOM)
		var artwork_rect: Rect2 = world._screen_rect(frame)
		var screen_scale := root.get_stretch_transform().get_scale()
		check(world.camera_center.is_equal_approx(frame.get_center()) and artwork_rect.encloses(viewport_rect)
			and artwork_rect.size.x * screen_scale.x <= 4096 * world.BROWSE_PIXELS_PER_TEXEL + 0.1,
			"Every region is reachable at a close zoom within the texture sampling limit")
	world.reset_camera()
	var site: Dictionary = app.CATALOG.MISSIONS.mission_1.world_site
	var village: Button = world._markers.mission_1.picture
	move_pointer(world._screen_point(site.target))
	await frames()
	check(village.is_hovered(), "Hovering inside the village outline targets its marker")
	move_pointer(village.global_position + Vector2(2, 2))
	await frames()
	check(not village.is_hovered(), "The corner outside the village outline does not highlight it")
	var pointer := world.size * Vector2(0.54, 0.58)
	var anchor: Vector2 = world.camera_center + (pointer - world.size * 0.5) / world._scale()
	var old_zoom: float = world.camera_zoom
	wheel_at(pointer)
	await frames()
	check(world.camera_zoom > old_zoom and world._screen_point(anchor).distance_to(pointer) < 0.1,
		"Scrolling zooms toward the map position beneath the pointer")
	var before_pan: Vector2 = world.camera_center
	physical_key(KEY_D, true)
	await frames(5)
	physical_key(KEY_D, false)
	check(world.camera_center.x > before_pan.x and is_equal_approx(world.camera_center.y, before_pan.y),
		"Physical D pans the atlas right")
	var departure: Vector2 = world.camera_center
	var departure_zoom: float = world.camera_zoom
	pointer_click_at(world._screen_point(site.target))
	await frames(16)
	check(app._mission_view == app.MissionView.APPROACH and world.camera_center != departure
		and not app.mission_preview.visible and app.selected_mission.is_empty(),
		"Clicking the settlement starts travel before the fog or details")
	esc()
	await frames()
	check(app.screen == app.Screen.MISSIONS and app._mission_view == app.MissionView.WORLD
		and world.camera_center.is_equal_approx(departure)
		and is_equal_approx(world.camera_zoom, departure_zoom) and not app.mission_preview.visible and app.selected_race == "zombie",
		"Esc interrupts travel and restores the browsing view")
	pointer_click("Миссия №1")
	for i in range(90):
		if app._mission_view == app.MissionView.REVEAL: break
		await frames(1)
	check(app._mission_view == app.MissionView.REVEAL and world.camera_center.is_equal_approx(site.target)
		and world._region_texture(atlas_path) == atlas
		and world.camera_zoom >= minf(world.APPROACH_ZOOM, world._texel_zoom_limit(world.APPROACH_PIXELS_PER_TEXEL)) - 0.0001
		and app.mission_preview.visible,
		"Camera arrives over the settlement on the same atlas before reveal")
	check(app.mission_start_button.disabled and not app.mission_details.visible, "Details remain hidden during the fog reveal")
	click("Начать миссию")
	check(app.screen == app.Screen.MISSIONS and app.mission == null, "Cannot launch during the reveal")
	var map_image: Texture2D = app.mission_preview.preview_texture
	check(map_image != null and map_image.resource_path == "res://assets/maps/mission_01_preview.png"
		and app.mission_preview.map_rect == Rect2(Vector2.ZERO, map_image.get_size())
		and is_equal_approx(map_image.get_width() / float(map_image.get_height()), 3.0 / 2.0)
		and app.mission_preview.shapes.is_empty() and app.mission == null,
		"Mission 1 uses the captured map without starting gameplay")
	if map_image != null:
		# A stale imported texture can have the correct path and dimensions.
		var source := Image.new()
		var decoded := source.load_png_from_buffer(FileAccess.get_file_as_bytes(map_image.resource_path))
		var displayed := map_image.get_image()
		displayed.clear_mipmaps()
		displayed.convert(Image.FORMAT_RGBA8)
		if decoded == OK:
			source.convert(Image.FORMAT_RGBA8)
		check(decoded == OK and displayed.get_data() == source.get_data(),
			"Mission 1 preview matches the exported PNG pixel for pixel")
	check(app.mission_objectives.text == "Заразите или уничтожьте не менее 80% жителей деревни."
		and "44" not in app.mission_description.text, "Mission 1 preview expresses the goal as a percentage only")
	await frames(14)
	check(app.mission_preview.reveal_progress > 0.0 and app.mission_preview.reveal_progress < 1.0,
		"The existing fog advances through an intermediate reveal")
	await frames(65)
	check(app.mission_preview.reveal_progress == 1.0 and app.mission_details.visible
		and not app.mission_start_button.disabled and app.mission_title.text == "Миссия №1"
		and app.selected_race == "zombie" and root.gui_get_focus_owner() == app.mission_start_button,
		"Mission 1 reveals before enabling and focusing Start Mission with the selected race")
	check(app.mission_details.get_global_rect().position.y > page.size.y * 0.75
		and app.mission_start_button.get_global_rect().position.x > page.size.x * 0.5,
		"Description and objective stay at the bottom with Start Mission on the right")
	pointer_click("К карте")
	await frames(78)
	check(app._mission_view == app.MissionView.WORLD and app.selected_mission.is_empty()
		and world.camera_center.is_equal_approx(departure) and is_equal_approx(world.camera_zoom, departure_zoom)
		and app.selected_race == "zombie", "Returning to the atlas restores the view and keeps the selected race")
	pointer_click("Тестовая карта")
	check(app.selected_mission == "village" and app.mission_preview.visible
		and app.mission_preview.preview_texture == null and not app.mission_preview.shapes.is_empty()
		and get_nodes_in_group("player_units").is_empty(), "The separate test map still previews its geometry without gameplay")
	if "--mission-selection-only" in OS.get_cmdline_user_args():
		click("К карте")
		pointer_click("Миссия №1")
		for i in range(180):
			if app._mission_view == app.MissionView.DETAILS: break
			await frames(1)
		pointer_click("Начать миссию")
		await frames(5)
		check(app.screen == app.Screen.GAMEPLAY and app.mission != null
			and app.mission.get_meta("race_id") == "zombie" and app.selected_mission == "mission_1",
			"Start Mission launches Mission 1 with the selected race")
		app._show(app.Screen.RESULTS)
		click("К выбору миссии")
		check(app.screen == app.Screen.MISSIONS and app._mission_view == app.MissionView.WORLD
			and not app.mission_preview.visible and app.selected_race == "zombie" and app.mission == null,
			"Returning from results opens the atlas and keeps the selected race")
		print("Mission selection validation failures: ", failures)
		quit(1 if failures else 0)
		return
	click("Начать миссию")
	var first: Node = app.mission
	app._start_mission()
	await frames(5)
	check(first == app.mission and get_nodes_in_group("player_units").size() == 3, "Rapid launch cannot duplicate mission")
	check(app.mission.get_meta("race_id") == "zombie" and app.mission.get_node("Camera2D").move_speed == app.settings.camera_speed, "Loader passes race and camera setting")
	var unit: Node2D = get_nodes_in_group("player_units")[0]
	unit.set_selected(true)
	app.mission.command_active = true
	esc()
	check(not app.mission.command_active and not paused and app.screen == app.Screen.GAMEPLAY, "Esc cancels command preview before opening pause")
	unit.issue_player_move_order(Vector2(160, 420))
	await frames(5)
	esc()
	check(paused and app.screen == app.Screen.PAUSE, "Esc pauses scene tree")
	var position := unit.position
	var residents := []
	for resident in app.mission.villagers: residents.append(resident.position)
	var timer: Timer = unit.get_node("EncounterAttackTimer")
	timer.start(4)
	var remaining := timer.time_left
	var order: Vector2 = unit.target_position
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_RIGHT
	mouse.pressed = true
	mouse.position = Vector2(700, 600)
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()
	await frames(20)
	check(unit.position == position and timer.time_left == remaining and unit.target_position == order, "Pause freezes movement/timer and blocks orders")
	var unchanged := true
	for i in range(residents.size()): unchanged = unchanged and app.mission.villagers[i].position == residents[i]
	check(unchanged, "Pause freezes civilian AI movement")
	esc(true)
	check(paused, "Held Esc echo does not toggle pause")
	esc()
	check(not paused and first == app.mission, "Esc resumes same mission")
	await frames(5)
	check(unit.position != position, "Movement continues after resume")
	esc()
	click("В главное меню")
	click("Остаться")
	check(paused and app.screen == app.Screen.PAUSE and app.mission == first, "Stay keeps attempt paused")
	click("В главное меню")
	esc()
	check(paused and app.screen == app.Screen.PAUSE, "Confirmation Esc stays paused")
	click("В главное меню")
	click("Выйти")
	app._leave_mission()
	await frames()
	check(not paused and app.mission == null and app.screen == app.Screen.MAIN and get_nodes_in_group("player_units").is_empty(), "Leave removes attempt without results and resets pause")
	await launch()
	for resident in app.mission.villagers.duplicate():
		app.mission._on_resident_died(resident)
	esc()
	check(paused, "Pause can coincide with deferred mission completion")
	await frames()
	check(app.screen == app.Screen.RESULTS and "Победа" in app.result_text.text and "Убито: 4" in app.result_text.text, "Existing mission objective opens victory with real counters")
	check(app.mission.process_mode == Node.PROCESS_MODE_DISABLED and not paused, "Completed gameplay stops and clears coinciding pause")
	click("К выбору миссии")
	await frames()
	check(app.screen == app.Screen.MISSIONS and not paused, "Results returns to mission selection")
	select_mission(0)
	click("Начать миссию")
	await frames(5)
	for zombie in get_nodes_in_group("player_units"): zombie._die()
	await frames()
	check(app.screen == app.Screen.GAMEPLAY and not paused, "Loss of all zombies leaves the test attempt active")
	esc()
	click("Перезапустить миссию")
	await frames()
	check(app.screen == app.Screen.GAMEPLAY and get_nodes_in_group("player_units").size() == 3, "Pause menu restarts after total army loss")
	esc()
	click("В главное меню")
	click("Выйти")
	await frames()
	check(not paused and app.mission == null, "Voluntary exit cleans up without results")
	click("Начать игру")
	click("Зомби")
	click("Начать")
	select_mission(1)
	check(app.selected_mission == "mission_1" and app.selected_race == "zombie", "Changing missions keeps the selected race")
	click("Начать миссию")
	await frames(5)
	check(app.mission.total_residents == 44 and get_nodes_in_group("player_units").is_empty(), "Mission 1 launches through the shared menu loader without zombies")
	esc()
	var new_positions := []
	for resident in app.mission.villagers: new_positions.append(resident.position)
	await frames(10)
	var new_frozen := true
	for i in range(app.mission.villagers.size()): new_frozen = new_frozen and app.mission.villagers[i].position == new_positions[i]
	check(paused and new_frozen, "Mission 1 pauses all residents through existing menu")
	check(not app.finish_mission_button.is_visible_in_tree(), "Finish Mission is hidden at the start of the attempt")
	esc()
	for i in range(35): app.mission._on_resident_died(app.mission.villagers[i])
	esc()
	app._finish_mission()
	check(app.screen == app.Screen.PAUSE and not app.finish_mission_button.is_visible_in_tree(),
		"Finish Mission stays unavailable below the victory threshold")
	esc()
	app.mission._on_resident_died(app.mission.villagers[35])
	esc()
	await frames()
	check(app.screen == app.Screen.PAUSE and app.finish_mission_button.is_visible_in_tree() and paused,
		"Esc opens pause with Finish Mission at 36 of 44")
	click("Продолжить")
	check(app.screen == app.Screen.GAMEPLAY and not paused and app.mission.mission_hud.victory_notice.visible
		and "Победа" in app.mission.mission_hud.objective_label.text, "Victory appears in the HUD and allows resuming")
	esc()
	click("Перезапустить миссию")
	await frames()
	esc()
	check(not app.finish_mission_button.is_visible_in_tree(), "Restart clears victory and hides Finish Mission")
	esc()
	for i in range(37): app.mission._on_resident_died(app.mission.villagers[i])
	pointer_click("⚙ Пауза", app.mission.mission_hud)
	await frames()
	check(paused and app.finish_mission_button.is_visible_in_tree(), "HUD gear exposes Finish Mission after victory")
	pointer_click("Завершить миссию")
	check(app.screen == app.Screen.RESULTS and "Миссия №1" in app.result_text.text and "Жителей: 44" in app.result_text.text
		and "Убито: 37" in app.result_text.text and "Вирус за попытку:" in app.result_text.text,
		"Finish Mission shows current victory totals and Virus summary")
	check(app.mission.process_mode == Node.PROCESS_MODE_DISABLED and not paused, "Manual finish stops gameplay and releases tree pause")
	click("К выбору миссии")
	await frames()
	check(app.mission == null and get_nodes_in_group("player_units").is_empty(), "New map cleans up fully for mission switching and restart")
	# Verify persistence without replacing an existing user's preferences.
	var path: String = app.settings.PATH
	var existed := FileAccess.file_exists(path)
	var previous := FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	app.settings.camera_speed = 650
	check(app.settings.save_settings() == OK, "Settings save succeeds")
	var reloaded = load("res://scripts/game_settings.gd").new()
	reloaded.load_settings()
	check(reloaded.camera_speed == 650, "Settings survive reload")
	if existed:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(previous)
			file.close()
		else:
			check(false, "Settings backup can be restored")
	else: DirAccess.remove_absolute(path)
	app.queue_free()
	await frames()
	print("Menu validation failures: ", failures)
	quit(1 if failures else 0)
