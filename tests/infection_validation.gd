# Godot --headless --path . --script tests/infection_validation.gd --fixed-fps 60
extends SceneTree

const MAIN = preload("res://scenes/main.tscn")
const ZOMBIE = preload("res://scenes/zombie.tscn")
const ORDINARY_ART = preload("res://assets/sprites/characters/ordinary_zombie/frames.gd")
const CONVERSION = preload("res://scripts/peasant_conversion_visual.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const CONVERSION_TICKS := 140

class BruteBuild extends "res://scripts/zombie_mission_build.gd":
	func roll_conversion_form() -> String:
		return PROGRESSION.BRUTE


var app: Node
var mission: Node2D
var ability: RefCounted
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error(message)


func frame() -> void:
	await physics_frame
	await process_frame


func until(predicate: Callable, frame_limit: int) -> bool:
	for i in frame_limit:
		if predicate.call():
			return true
		await frame()
	return predicate.call()


func launch() -> void:
	app.selected_mission = "mission_1"
	app.selected_race = "zombie"
	app._show(app.Screen.RACES)
	app._start_mission()
	mission = app.mission
	ability = mission.zombie_infection
	await frame()


func restart() -> void:
	app._pause()
	app._restart_mission()
	mission = app.mission
	ability = mission.zombie_infection
	await frame()


func residents(role: String) -> Array:
	return mission.villagers.filter(func(actor):
		return is_instance_valid(actor) and actor.is_alive() and actor.get_meta("village_role", "") == role)


func tap_screen(point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		event.position = point
		event.global_position = point
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func tap_world(point: Vector2) -> void:
	var camera := mission.get_node("Camera2D") as Camera2D
	camera.global_position = point
	camera.force_update_scroll()
	tap_screen(root.get_canvas_transform() * point)


func choose_infection() -> void:
	tap_screen(mission.mission_hud.infection_button.get_global_rect().get_center())


func sprite_head_point(sprite: Sprite2D) -> Vector2:
	var frame := Rect2i(sprite.region_rect)
	var image := sprite.texture.get_image()
	for y in floori(frame.size.y / 3.0):
		for x in frame.size.x:
			if image.get_pixelv(frame.position + Vector2i(x, y)).a > 0.95:
				var column := frame.size.x - 1 - x if sprite.flip_h else x
				var local_point := sprite.get_rect().position + Vector2(column + 0.5, y + 0.5)
				return sprite.to_global(local_point)
	return Vector2.INF


func spawn_zombie(point: Vector2) -> Node2D:
	var zombie := ZOMBIE.instantiate() as CharacterBody2D
	zombie.position = mission.to_local(point)
	mission.add_child(zombie)
	zombie.set_physics_process(false)
	return zombie


func lethal_attack(actor: Node2D, zombie: Node2D, chance := 0.0) -> void:
	actor.begin_encounter(Color.GREEN, zombie)
	actor.receive_zombie_attack(1000.0, chance, zombie)


func has_conversion_visual(zombie: Node) -> bool:
	if not zombie.zombie_form.is_empty():
		return zombie.ordinary_appearance == -1
	var appearance: int = zombie.ordinary_appearance
	var visual := zombie.get_node_or_null("OrdinaryZombieVisual") as Sprite2D
	return appearance >= 0 and appearance < ORDINARY_ART.TURN.size() and visual != null \
		and visual.appearance == appearance


func settle_residents() -> void:
	for actor in mission.villagers:
		if is_instance_valid(actor):
			actor.autonomous_movement_enabled = false


func run() -> void:
	seed(1249)
	root.size = Vector2i(1280, 720)
	var profile_path := "res://.godot/infection_validation_%d.cfg" % OS.get_process_id()
	app = MAIN.instantiate()
	app.set_meta("progression_path", profile_path)
	root.add_child(app)
	await launch()
	check_conversion_frames()
	if "--obscured-interior-only" in OS.get_cmdline_user_args():
		await obscured_interior()
	elif "--resident-conversion-only" in OS.get_cmdline_user_args():
		await resident_conversion_clips(false)
		await restart()
		await resident_conversion_clips(true)
		await restart()
		await threshold_conversion()
	elif "--brute-conversion-only" in OS.get_cmdline_user_args():
		check_brute_conversion_frames()
		await resident_conversion_clips(false, true)
		await restart()
		await resident_conversion_clips(true, true)
		await restart()
		await threshold_conversion(true)
	else:
		await outdoors_and_recovery()
		await restart()
		await interiors()
		await restart()
		await obscured_interior()
		await restart()
		await threshold_conversion()
		await lifecycle()
	app.queue_free()
	await frame()
	if FileAccess.file_exists(profile_path):
		DirAccess.remove_absolute(profile_path)
	print("Infection and mission lifecycle: ", checks - failures, "/", checks, " passed")
	quit(0 if failures == 0 else 1)


func check_conversion_frames() -> void:
	var image := CONVERSION.TRANSITION_ATLAS.get_image()
	var covered_cells: Dictionary = {}
	var all_frames_fit := image.has_mipmaps()
	var idle_matches := true
	for faces_west in [false, true]:
		for appearance in ORDINARY_ART.VIEWS.size():
			var clip := CONVERSION.new()
			clip.appearance = appearance
			clip.faces_west = faces_west
			var idle := preload("res://scripts/ordinary_zombie_visual.gd").new()
			idle.appearance = appearance
			idle._direction = clip.idle_direction()
			idle._setup_sprite()
			idle._show_idle()
			for pose in range(1, CONVERSION.FRAME_COUNT - 1):
				clip._show_frame(pose)
				var rect := Rect2i(clip.region_rect)
				var bounds := image.get_region(rect).get_used_rect()
				covered_cells[rect.position] = true
				all_frames_fit = all_frames_fit and bounds.has_area() and bounds.position.y >= 4 \
					and bounds.end.y <= 119
			clip._show_frame(CONVERSION.FRAME_COUNT - 1)
			idle_matches = idle_matches and clip.texture == idle.texture \
				and clip.region_rect == idle.region_rect and clip.flip_h == idle.flip_h
			clip.free()
			idle.free()
	check(all_frames_fit and covered_cells.size() == 64,
		"All 64 transition cells have mipmaps and fit the shared foot anchor")
	check(idle_matches, "All eight endings use the exact first idle frame of the same appearance and direction")
	check_artisan_conversion_frames()
	check_guard_and_church_conversion_frames()


func check_artisan_conversion_frames() -> void:
	var artisan := CONVERSION.new()
	artisan.is_artisan = true
	var atlas := CONVERSION.ARTISAN_TRANSITION_ATLAS.get_image()
	var cells_fit := atlas.has_mipmaps()
	var frames_match := true
	var common := CONVERSION.new()
	for west in [false, true]:
		artisan.faces_west = west
		common.faces_west = west
		artisan._show_frame(0)
		frames_match = frames_match and artisan.texture == CONVERSION.ARTISAN_ATLAS
		for pose in range(1, CONVERSION.VARIANT_START):
			artisan._show_frame(pose)
			common._show_frame(pose)
			var bounds := atlas.get_region(Rect2i(artisan.region_rect)).get_used_rect()
			cells_fit = cells_fit and bounds.has_area() and bounds.position.y >= 4 and bounds.end.y <= 119
			frames_match = frames_match and artisan.texture == CONVERSION.ARTISAN_TRANSITION_ATLAS \
				and artisan.flip_h == west and artisan.region_rect == common.region_rect
		for appearance in ORDINARY_ART.VIEWS.size():
			artisan.appearance = appearance
			common.appearance = appearance
			for pose in range(CONVERSION.VARIANT_START, CONVERSION.FRAME_COUNT):
				artisan._show_frame(pose)
				common._show_frame(pose)
				frames_match = frames_match and artisan.texture == common.texture \
					and artisan.region_rect == common.region_rect and artisan.flip_h == common.flip_h
	check(cells_fit, "All 15 craftsman transition cels have mipmaps and fit the foot anchor")
	check(frames_match, "Both craftsman diagonals keep their identity through frame 15 and match all four zombie endings")
	artisan.free()
	common.free()


func check_brute_conversion_frames() -> void:
	var atlas := CONVERSION.BRUTE_TRANSITION.get_image()
	var cells := {}
	var fits := atlas.has_mipmaps()
	for west in [false, true]:
		var clip := CONVERSION.new()
		clip.is_brute = true
		clip.faces_west = west
		for pose in range(CONVERSION.INTRO_FRAME_COUNT, CONVERSION.BRUTE_IDLE_FRAME):
			clip._show_frame(pose)
			var rect := Rect2i(clip.region_rect)
			var bounds := atlas.get_region(rect).get_used_rect()
			cells[rect.position] = true
			fits = fits and clip.texture == CONVERSION.BRUTE_TRANSITION and not clip.flip_h \
				and bounds.has_area() and bounds.position.y >= 3 and bounds.end.y <= 159
		clip.free()
	check(fits and cells.size() == 32, "All 32 drawn Brute mutation cells are anchored, visible and have mipmaps")
	var peasant := CONVERSION.TRANSITION_ATLAS.get_image()
	var knees := peasant.get_region(Rect2i(160, 128, 160, 128))
	check(knees.get_pixel(80, 72).a > 0.94 and knees.get_pixel(77, 78).a > 0.94,
		"Corrected peasant pose has solid pixels in the chest and tunic")


func enable_brute_conversions() -> void:
	var state := PROGRESSION._fresh_state()
	state.paid[PROGRESSION.BRUTE] = [PROGRESSION.NODES[PROGRESSION.BRUTE].costs[0]]
	mission.mission_build = BruteBuild.new(state, mission.ability_runtime()._character_width, mission.use_mission_unit_balance)


func check_guard_and_church_conversion_frames() -> void:
	var clips := CONVERSION.GUARD_TRANSITIONS.duplicate()
	clips.merge({"crossbow": CONVERSION.CROSSBOW_TRANSITION,
		"priest": CONVERSION.PRIEST_TRANSITION, "priest escort": CONVERSION.ESCORT_TRANSITION})
	var human := CONVERSION.new()
	var common := CONVERSION.new()
	for role in clips:
		var atlas: Texture2D = clips[role]
		human.human_transition = atlas
		var pixels := atlas.get_image()
		var valid_frames := pixels.has_mipmaps()
		var endings_match := true
		var kneel_matches := true
		for west in [false, true]:
			human.faces_west = west
			common.faces_west = west
			var bounds := Rect2i()
			for pose in CONVERSION.VARIANT_START:
				human._show_frame(pose)
				var rect := Rect2i(human.region_rect)
				var cell: int = pose + (CONVERSION.VARIANT_START if west else 0)
				@warning_ignore("integer_division")
				var expected := Vector2i(cell % 8, cell / 8) * Vector2i(CONVERSION.PEASANT.CELL)
				var region := pixels.get_region(rect).get_used_rect()
				valid_frames = valid_frames and human.texture == atlas and not human.flip_h \
					and rect.position == expected and region.has_area() \
					and region.position.x > 0 and region.end.x < rect.size.x \
					and region.position.y >= 4 and region.end.y <= 119
				if pose == 0:
					bounds = region
				elif pose == CONVERSION.INTRO_FRAME_COUNT - 1:
					kneel_matches = kneel_matches and region.size.y < bounds.size.y \
						and absi(region.end.y - bounds.end.y) <= 8
			for appearance in ORDINARY_ART.VIEWS.size():
				human.appearance = appearance
				common.appearance = appearance
				for pose in range(CONVERSION.VARIANT_START, CONVERSION.FRAME_COUNT):
					human._show_frame(pose)
					common._show_frame(pose)
					endings_match = endings_match and human.texture == common.texture \
						and human.region_rect == common.region_rect and human.flip_h == common.flip_h
		check(valid_frames, "%s has 32 anchored human frames with mipmaps" % role)
		check(kneel_matches, "%s ends both shared intros on a low pose at the standing anchor" % role)
		check(endings_match, "%s hands off to all four ordinary zombie endings in both directions" % role)
	human.free()
	common.free()


func outdoors_and_recovery() -> void:
	var hud = mission.mission_hud
	var peasants := residents("peasant")
	var artisan: Node2D = residents("artisan")[0]
	var priest: Node2D = residents("priest")[0]
	var guard: Node2D = residents("guard")[0]
	var initial := {}
	for actor in peasants:
		initial[actor] = actor.position
	var alert = mission.get_node("VillageAlert")
	check(get_nodes_in_group("player_units").is_empty() and app.screen == app.Screen.GAMEPLAY and not paused,
		"Mission 1 starts active, without zombies or initial pause")
	var walking := func(actor):
		return (actor.has_destination and actor.position.distance_to(initial[actor]) > 2.0
			and actor.global_position.distance_to(actor.destination) > actor.arrival_tolerance + 20.0)
	var found_walker := await until(func(): return peasants.any(walking), 240)
	check(found_walker,
		"A peasant is walking toward a distant destination before the outbreak")
	if not found_walker:
		return
	var peasant: Node2D = peasants.filter(walking).front()
	var orb_center: Vector2 = hud.infection_button.get_global_rect().get_center()
	check(ability.charges == 3 and hud.infection_charges.text == "3"
		and hud.infection_orb_material.get_shader_parameter("fill_level") == 0.0
		and hud.infection_charges.position.y > 0
		and is_equal_approx(orb_center.x, hud.hotbar.get_global_rect().get_center().x)
		and is_equal_approx(orb_center.x, root.get_visible_rect().get_center().x),
		"The orb starts empty at the center of the hotbar with three charges beneath it")
	choose_infection()
	check(ability.targeting and hud.infection_orb_material.get_shader_parameter("targeting"),
		"Clicking the dedicated button enters targeting and lights the orb")
	tap_world(priest.global_position)
	tap_world(guard.global_position)
	tap_world(Vector2(1500, 920))
	check(ability.charges == 3 and not guard.has_player_infection() and not priest.has_player_infection(),
		"Guard, priest and empty ground consume no charges")
	var peasant_sprite := peasant.get_node_or_null("PeasantVisual") as Sprite2D
	if peasant_sprite != null:
		peasant_sprite.flip_h = true
		var transparent_corner := peasant_sprite.get_rect().position + Vector2(2.0, 2.0)
		tap_world(peasant_sprite.to_global(transparent_corner))
		check(ability.charges == 3, "Transparent sprite padding does not count as an infection target")
	var aim := sprite_head_point(peasant_sprite) if peasant_sprite != null else Vector2.INF
	var placeholder: Polygon2D = peasant.polygon
	var hits_sprite_only := aim.is_finite() and not Geometry2D.is_point_in_polygon(
		placeholder.to_local(aim) - placeholder.offset, placeholder.polygon)
	check(hits_sprite_only and not placeholder.is_visible_in_tree(),
		"Mirrored peasant head is visible outside the hidden graybox body")
	if hits_sprite_only:
		tap_world(aim)
	check(peasant.has_player_infection() and ability.targeting and ability.charges == 2
		and peasant.infection_source == peasant.InfectionSource.PLAYER_ABILITY
		and is_equal_approx(peasant.player_infection_timer.wait_time, 10.0),
		"Click on the mirrored head starts ten-second infection and leaves targeting active")
	tap_world(peasant.global_position)
	check(ability.charges == 2, "Same resident cannot be infected again")
	var after_cast := peasant.position
	check(await until(func(): return peasant.position.distance_to(after_cast) > 2.0, 90)
		and peasant.is_available_for_infection() and alert.level == alert.Level.NORMAL
		and mission.infected_residents == 0 and get_nodes_in_group("player_units").is_empty(),
		"Secret infection preserves movement, eligibility for zombie combat, alert and objective counters")
	var remaining: float = peasant.player_infection_timer.time_left
	app._pause()
	for i in 20:
		await frame()
	check(is_equal_approx(peasant.player_infection_timer.time_left, remaining), "Pause menu freezes infection simulation time")
	app._resume()
	var camera := mission.get_node("Camera2D") as Camera2D
	var camera_before := camera.position
	check(await until(func(): return is_instance_valid(peasant) and peasant.player_infection_timer.time_left < 0.2, 650),
		"Pending infection persists until near the end of its ten-second timer")
	check(mission.infected_residents == 0, "Pending infection adds no victory progress")
	check(await until(func(): return peasant.has_node("ResidentConversionVisual"), 30),
		"Natural expiry starts the peasant conversion clip")
	var clip := peasant.get_node_or_null("ResidentConversionVisual") as CONVERSION
	if clip == null:
		return
	var appearance := clip.appearance
	var facing := clip.idle_direction()
	var anchor := peasant.global_position
	mission._on_resident_converted(peasant)
	check(mission.infected_residents == 0 and get_nodes_in_group("player_units").is_empty()
		and not peasant.is_alive() and peasant.get_node("ResidentConversionVisual") == clip,
		"Conversion is committed once while the body is inactive and the zombie has not spawned")
	mission.toggle_tactical_pause()
	var clip_time := clip._elapsed
	for i in 12:
		await frame()
	check(clip._elapsed == clip_time and peasant.global_position == anchor,
		"Tactical pause freezes conversion at the original foot position")
	mission.toggle_tactical_pause()
	check(await until(func(): return mission.infected_residents == 1, CONVERSION_TICKS)
		and get_nodes_in_group("player_units").size() == 1 and camera.position == camera_before,
		"Natural expiry spawns one player zombie without moving the camera")
	settle_residents()
	var zombie: Node2D = get_nodes_in_group("player_units")[0]
	check(has_conversion_visual(zombie) and zombie.ordinary_appearance == appearance
		and zombie.conversion_idle_direction == facing and zombie.global_position.distance_to(anchor) < 2.0,
		"Outdoor conversion keeps the chosen appearance, matching direction and anchor")
	zombie.set_physics_process(false)
	zombie.set_selected(true)
	var destination := Vector2(200, 900)
	zombie.issue_player_area_move_order(destination)
	tap_screen(Vector2(640, 360), MOUSE_BUTTON_RIGHT)
	check(not ability.targeting and zombie.is_selected and zombie.target_position == destination,
		"RMB cancels ability aiming without changing selection or issuing an order")
	choose_infection()
	var artisan_sprite := artisan.get_node_or_null("ArtisanVisual") as Sprite2D
	var artisan_head := sprite_head_point(artisan_sprite) if artisan_sprite != null else Vector2.INF
	var artisan_body: Polygon2D = artisan.polygon
	check(artisan_head.is_finite() and not artisan_body.is_visible_in_tree() and not Geometry2D.is_point_in_polygon(
		artisan_body.to_local(artisan_head) - artisan_body.offset, artisan_body.polygon),
		"Craftsman head extends outside the hidden graybox body")
	if artisan_head.is_finite():
		tap_world(artisan_head)
	check(artisan.has_player_infection() and ability.charges == 1
		and zombie.is_selected and zombie.target_position == destination, "Craftsman sprite can be infected without replacing a selected zombie's order")
	lethal_attack(artisan, zombie, 1.0)
	artisan._on_transformation_timer_timeout()
	artisan._complete_conversion()
	check(artisan.has_node("ResidentConversionVisual") and artisan.player_infection_timer.is_stopped()
		and await until(func(): return mission.infected_residents == 2, CONVERSION_TICKS)
		and mission.killed_residents == 0 and ability.recovery_progress == 0
		and get_nodes_in_group("player_units").size() == 2,
		"Lethal zombie hit converts secretly infected resident once and earns no kill credit")
	var uncredited: Node2D = residents("peasant")[0]
	uncredited.take_damage(1000.0)
	check(ability.recovery_progress == 0, "Unattributed deaths earn no charge progress")
	var combat_conversion: Node2D = residents("peasant")[0]
	combat_conversion.begin_encounter(Color.GREEN, zombie)
	combat_conversion.receive_zombie_attack(1.0, 1.0, zombie)
	check(combat_conversion.infection_state == combat_conversion.InfectionState.TRANSFORMING
		and not ability.infect(combat_conversion), "Existing successful combat infection excludes a duplicate player application")
	check(await until(func(): return mission.infected_residents == 3, 135 + CONVERSION_TICKS) and ability.recovery_progress == 0,
		"Ordinary combat conversion retains its own timer and earns no charge progress")
	check(get_nodes_in_group("player_units").all(has_conversion_visual),
		"Normal and lethal combat conversions attach the same appearance system")
	lethal_attack(guard, zombie)
	lethal_attack(priest, zombie)
	mission._on_resident_died(priest)
	check(ability.recovery_progress == 2 and ability.charges == 1,
		"Guard and priest kills each count once toward a charge")
	hud._animate_infection_fill(0.30)
	var rising: float = hud.infection_orb_material.get_shader_parameter("fill_level")
	check(rising > 0.0 and rising < 0.4, "The liquid moves toward the credited level without snapping")
	hud._animate_infection_fill(1.65)
	check(is_equal_approx(hud.infection_orb_material.get_shader_parameter("fill_level"), 0.4),
		"Two credited kills settle at 40 percent of the orb's height")
	for i in 18:
		lethal_attack(residents("peasant")[0], zombie)
	check(ability.charges == 5 and ability.recovery_progress == 0 and hud.infection_charges.text == "5",
		"Twenty qualifying kills restore four immediately available charges with no three-charge cap")
	hud._animate_infection_fill(2.0)
	check(hud.infection_orb_material.get_shader_parameter("fill_level") == 1.0,
		"The orb reaches full after a charge rolls over")
	hud._animate_infection_fill(0.5)
	hud._animate_infection_fill(0.3)
	var draining: float = hud.infection_orb_material.get_shader_parameter("fill_level")
	check(draining > 0.0 and draining < 1.0, "The orb drains smoothly after showing full")
	lethal_attack(residents("peasant")[0], zombie)
	hud._animate_infection_fill(1.5)
	check(ability.recovery_progress == 1 and hud.infection_orb_material.get_shader_parameter("fill_level") == 0.0,
		"The completed cycle reaches empty even if another kill arrives while draining")
	hud._animate_infection_fill(1.8)
	check(is_equal_approx(hud.infection_orb_material.get_shader_parameter("fill_level"), 0.2),
		"The next cycle fills to the progress earned while draining")


func shelter(building: InteractiveBuilding, actor: Node2D) -> bool:
	var navigation_ready := func() -> bool:
		return (NavigationServer2D.map_get_iteration_id(building.layout.map) > 0
			and building.shelter_approach().is_finite())
	if not await until(navigation_ready, 300):
		return false
	actor.global_position = building.shelter_approach()
	return building.request_shelter(actor) and await until(func(): return actor.interior_building == building, 150)


func resident_conversion_clips(indoors: bool, as_brute := false) -> void:
	settle_residents()
	if as_brute:
		enable_brute_conversions()
	var cases := {}
	for resident in mission.villagers:
		var role: String = resident.get_meta("village_role")
		var label: String = resident.guard_variant if role == "guard" else role
		if not cases.has(label):
			cases[label] = resident
	var location := "indoors" if indoors else "outdoors"
	check(cases.size() == 8, "All five human types and all four guard variants covered " + location)
	if not indoors:
		var reinforcement: Node2D = mission._spawn_reinforcement(&"spear", Vector2(2200, 1520), null)
		reinforcement.autonomous_movement_enabled = false
		cases["reinforcement guard"] = reinforcement
	if indoors:
		var home := 1
		for actor in cases.values():
			var house: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home%d" % home)]
			check(await shelter(house, actor), "%s reaches a cottage interior" % actor.name)
			home += 1

	var attacking: Array[Node2D] = []
	var expected: Array[Dictionary] = []
	var role_atlases := CONVERSION.GUARD_TRANSITIONS.duplicate()
	role_atlases.merge({"crossbow": CONVERSION.CROSSBOW_TRANSITION,
		"reinforcement guard": CONVERSION.GUARD_TRANSITIONS[CONVERSION.GUARD.SPEAR],
		"priest": CONVERSION.PRIEST_TRANSITION, "priest_guard": CONVERSION.ESCORT_TRANSITION})
	for label in cases:
		var actor: Node2D = cases[label]
		var house: InteractiveBuilding = actor.interior_building
		var attacker := spawn_zombie(actor.global_position + Vector2(12, 0))
		if house != null:
			house._enter_monster(attacker)
		attacking.append(attacker)
		var body: Sprite2D = actor.body_visual_sprite()
		lethal_attack(actor, attacker, 1.0)
		var clip := actor.get_node_or_null("ResidentConversionVisual") as CONVERSION
		check(clip != null and actor.is_converted()
			and clip.is_brute == as_brute
			and (not indoors or house != null and house.battle_active),
			"%s starts a conversion clip after lethal combat %s" % [label, location])
		if clip == null or clip.is_brute != as_brute:
			continue
		var opening_atlas: Texture2D = role_atlases.get(label)
		var early_atlas := opening_atlas
		match label:
			"peasant":
				opening_atlas = CONVERSION.PEASANT.ATLAS
				early_atlas = CONVERSION.TRANSITION_ATLAS
			"artisan":
				opening_atlas = CONVERSION.ARTISAN_ATLAS
				early_atlas = CONVERSION.ARTISAN_TRANSITION_ATLAS
		check(clip.get_parent() == actor and opening_atlas != null and clip.texture == opening_atlas
			and not body.visible and not body.is_physics_processing(),
			"%s opens on its human appearance %s" % [label, location])
		expected.append({"clip": clip, "house": house, "point": actor.global_position,
			"appearance": clip.appearance, "direction": clip.idle_direction(), "label": label,
			"early_atlas": early_atlas})

	for tick in 13:
		await frame()
	for entry in expected:
		var clip := entry.clip as CONVERSION
		check(clip._frame == 2 and clip.texture == entry.early_atlas,
			"%s plays its first infection poses in its own outfit %s" % [entry.label, location])
	for tick in 42:
		await frame()
	check(mission.infected_residents == 0 and mission.killed_residents == 0,
		"Pending clips do not change the counters " + location)
	for entry in expected:
		var clip := entry.clip as CONVERSION
		check(is_instance_valid(clip) and clip._frame == CONVERSION.INTRO_FRAME_COUNT - 1
			and clip.texture == entry.early_atlas,
			"%s ends the shared intro in its own outfit %s" % [entry.label, location])
	if as_brute and not expected.is_empty():
		var clip := expected[0].clip as CONVERSION
		mission.toggle_tactical_pause()
		var paused_pose := clip._frame
		for tick in 9:
			await frame()
		check(clip._frame == paused_pose, "Tactical pause holds the kneeling Brute conversion pose " + location)
		mission.toggle_tactical_pause()
		check(await until(func(): return clip._frame >= CONVERSION.INTRO_FRAME_COUNT + 5, 65),
			"Brute conversion reaches the stone-fist phase " + location)
		for entry in expected:
			var active := entry.clip as CONVERSION
			check(active.texture == CONVERSION.BRUTE_TRANSITION and active.offset == -CONVERSION.BRUTE_ANCHOR
				and not active.flip_h and (entry.house == null or entry.house.monsters.size() == 1),
				"%s uses the approved Brute atlas before the new unit exists %s" % [entry.label, location])
		var idle_pose := func() -> bool:
			return is_instance_valid(clip) and clip._frame == CONVERSION.BRUTE_IDLE_FRAME
		var idle_reached := await until(idle_pose, 100)
		check(idle_reached, "Brute conversion reaches the exact idle stance " + location)
		if not idle_reached:
			return
		for entry in expected:
			var last := entry.clip as CONVERSION
			entry.final_rect = last.region_rect
			entry.final_atlas = last.texture
			entry.final_scale = last.scale
	check(await until(func(): return mission.infected_residents == cases.size(), CONVERSION_TICKS)
		and mission.killed_residents == 0 and mission.reinforcement_units.is_empty(),
		"Each completed clip creates one zombie and counts one outcome " + location)
	var converted := get_nodes_in_group("player_units").filter(func(unit): return not attacking.has(unit))
	for entry in expected:
		var matches := func(unit) -> bool:
			var handoff: bool = has_conversion_visual(unit) and not unit.is_brute
			if as_brute:
				var visual := unit.get_node_or_null("BruteVisual") as CONVERSION.BRUTE
				handoff = (visual != null and visual.starting_idle_direction == entry.direction
					and visual.texture == entry.final_atlas and visual.region_rect == entry.final_rect
					and visual.scale.is_equal_approx(entry.final_scale))
			return (unit.interior_building == entry.house and handoff
				and unit.ordinary_appearance == entry.appearance and unit.conversion_idle_direction == entry.direction
				and unit.global_position.distance_to(entry.point) < 3.0)
		check(converted.any(matches),
			"%s hands off to the same position, interior and appearance %s" % [entry.label, location])


func obscured_interior() -> void:
	settle_residents()
	var house: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home5")]
	var first: Node2D = residents("peasant")[0]
	var second: Node2D = residents("peasant")[1]
	var sheltered := await shelter(house, first) and await shelter(house, second)
	var settled := func() -> bool:
		return (first.global_position.distance_to(house._rest[first]) < 2.0
			and second.global_position.distance_to(house._rest[second]) < 2.0)
	var obscured := sheltered and await until(settled, 900) and not house._line_clear(first, second)
	check(obscured, "Cottage05 furniture blocks sight between two settled residents")
	if not obscured:
		return
	choose_infection()
	tap_world(house.global_position)
	var converted := await until(func(): return house.monsters.size() == 1, 600 + CONVERSION_TICKS)
	check(converted and house.residents.size() == 1, "One occupant turns after a single building cast")
	if not converted or house.residents.size() != 1:
		return
	var zombie: Node2D = house.monsters[0]
	var survivor: Node2D = house.residents[0]
	var health: float = survivor.current_health
	check(zombie.aggro_target == null and not house._line_clear(zombie, survivor),
		"The new zombie starts without a target behind the furniture")
	var found := await until(func(): return zombie.aggro_target == survivor, 180)
	check(found and house._line_clear(zombie, survivor) and survivor.current_health == health,
		"The zombie moves into sight before acquiring the survivor")
	check(await until(func(): return survivor.current_health < health, 240),
		"The zombie closes the distance and damages the survivor")


func interiors() -> void:
	settle_residents()
	var building: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home1")]
	var first: Node2D = residents("peasant")[0]
	var second: Node2D = residents("peasant")[1]
	var walking: Node2D = residents("peasant")[2]
	var guard: Node2D = residents("guard")[0]
	for i in 5:
		await frame()
	check(await shelter(building, guard) and await shelter(building, first) and await shelter(building, second),
		"Two peasants and a guard enter via standard building transitions")
	choose_infection()
	tap_world(building.global_position)
	check(first.has_player_infection() != second.has_player_infection() and not guard.has_player_infection()
		and ability.charges == 2, "Building click selects one eligible occupant and excludes the guard")
	tap_world(building.global_position)
	tap_world(building.global_position)
	check(first.has_player_infection() and second.has_player_infection() and ability.charges == 1 and ability.targeting,
		"Repeated building clicks target different residents and skip an exhausted candidate pool")
	walking.global_position = building.shelter_approach()
	tap_world(walking.global_position)
	check(walking.has_player_infection() and ability.charges == 0 and not ability.targeting
		and mission.mission_hud.infection_button.disabled, "Last charge exits targeting and disables the button")
	var walking_shelter: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home2")]
	check(await shelter(walking_shelter, walking) and walking.has_player_infection(),
		"An outdoor infection follows the same resident into a building")
	walking_shelter.request_resident_exit(walking)
	check(await until(func(): return walking.interior_building == null, 180)
		and walking.has_player_infection(), "Indoor-to-outdoor transition retains the infection")
	walking.take_damage(1000.0)
	check(walking.has_node("ResidentConversionVisual")
		and await until(func(): return mission.infected_residents == 1, CONVERSION_TICKS)
		and building.monsters.is_empty(),
		"Lethal damage after exiting converts at the outdoor location")
	var outdoor: Node2D = get_nodes_in_group("player_units")[0]
	outdoor.global_position = Vector2(170, 900)
	outdoor.set_physics_process(false)
	building.door_hp = 25.0
	building.door_closed = true
	building._refresh_entrance()
	first.take_damage(1000.0)
	check(first.has_node("ResidentConversionVisual") and building.monsters.is_empty()
		and await until(func(): return not building.monsters.is_empty(), CONVERSION_TICKS),
		"A peasant inside the house animates before the building receives the new zombie")
	var first_inside: Node2D = building.monsters[0]
	first_inside.current_health = 1000.0
	first_inside.attack_damage = 0.0
	first_inside.infection_chance = 0.0
	check(await until(func(): return building.monsters.size() == 2, 650 + CONVERSION_TICKS)
		and mission.infected_residents == 3 and ability.recovery_progress == 0,
		"Interior death and normal expiry create exactly two inside zombies, without recovery credit")
	if building.monsters.size() != 2:
		return
	check(building.monsters.all(has_conversion_visual), "Both interior conversion paths use the appearance system")
	var inside: Node2D = building.monsters[0]
	building.monsters[0].infection_chance = 0.0
	building.monsters[1].infection_chance = 0.0
	inside.attack_damage = 1000.0
	inside.issue_player_area_move_order(Vector2(200, 800))
	check(not inside.can_receive_player_orders() and not inside.has_target
		and mission._command_units() == [outdoor], "Global recipients and direct orders exclude interior zombies")
	check(await until(func(): return guard.is_dead(), 360)
		and ability.recovery_progress == 1, "Interior combat uses existing AI, and a non-converting interior kill counts")
	check(await until(func(): return building.monsters.is_empty() and inside.can_receive_player_orders(), 480 + CONVERSION_TICKS)
		and building.door_hp == 0.0, "Both zombies destroy the door from inside and exit")
	check(not inside.follows_horde_order and not inside.has_player_order and mission._command_units().has(inside),
		"After clearing the exit with no global order, the converted zombie returns to autonomous AI")


func threshold_conversion(as_brute := false) -> void:
	settle_residents()
	if as_brute:
		enable_brute_conversions()
	var building: InteractiveBuilding = mission.shelter_buildings[mission.get_node("VillagePointsOfInterest/Home1")]
	var resident: Node2D = residents("peasant")[0]
	var sheltered := await shelter(building, resident)
	check(sheltered, "Resident enters before threshold conversion test")
	if not sheltered:
		return
	ability.infect(resident)
	building.request_resident_exit(resident)
	if not await until(func(): return building._crossing_started and building.layout.depth(resident) > -5.0, 180):
		check(false, "Resident reaches the threshold on their way out")
		return
	resident.take_damage(1000.0)
	var clip := resident.get_node_or_null("ResidentConversionVisual") as CONVERSION
	check(clip != null and clip.is_brute == as_brute and building._crossing == null
		and building.monsters.is_empty(),
		"Conversion at the threshold plays on the interior side and releases the crossing at once")
	check(await until(func(): return building.monsters.size() == 1, 200 if as_brute else CONVERSION_TICKS),
		"The building receives the zombie after the threshold clip")
	if building.monsters.is_empty():
		return
	var zombie: Node2D = building.monsters[0]
	check(await until(func(): return zombie.can_receive_player_orders(), 480),
		"Converted zombie can open a route out through the original blocked door")


func lifecycle() -> void:
	await restart()
	settle_residents()
	var previous: Node2D = mission
	var actors := residents("peasant")
	var zombie := spawn_zombie(Vector2(170, 900))
	lethal_attack(residents("guard")[0], zombie)
	zombie._die()
	for i in 3:
		ability.infect(actors[i])
	actors[0].take_damage(1000.0)
	check(ability.charges == 0 and get_nodes_in_group("player_units").is_empty(), "Mission permits zero units and no unused charges")
	await restart()
	check(not is_instance_valid(previous) and ability.charges == 3 and ability.recovery_progress == 0
		and mission.infected_residents == 0 and get_nodes_in_group("player_units").is_empty(),
		"Restart discards pending timers and a running conversion, and resets charges, progress and army")
	for i in 3:
		var resident: Node2D = residents("peasant")[0]
		ability.infect(resident)
		resident.take_damage(1000.0)
	check(await until(func(): return mission.infected_residents == 3, CONVERSION_TICKS),
		"Three parallel conversion clips each create exactly one zombie")
	for unit in get_nodes_in_group("player_units"):
		unit._die()
	var alert = mission.get_node("VillageAlert")
	for stage in [alert.Level.NORMAL, alert.Level.ORGANIZED_DEFENSE]:
		alert.set_debug_level(stage)
		var observer: Node2D = residents("peasant")[-1]
		var start := observer.position
		check(await until(func(): return observer.position.distance_to(start) > 0.5, 150)
			and app.screen == app.Screen.GAMEPLAY and mission.mission_state == mission.MissionState.ACTIVE
			and ability.charges == 0 and get_nodes_in_group("player_units").is_empty(),
			"Zero monsters, charges and pending infections leave simulation active at level %d" % stage)
	app._pause()
	app._show(app.Screen.CONFIRM_LEAVE)
	app._leave_mission()
	await frame()
	check(app.screen == app.Screen.ATTEMPT_SUMMARY and app.mission == null and not paused,
		"Voluntary exit from depleted attempt shows a compact summary")
	await launch()
	settle_residents()
	var pending: Node2D = residents("peasant")[0]
	var still_infected: Node2D = residents("peasant")[1]
	var active_alert = mission.get_node("VillageAlert")
	active_alert.set_debug_level(active_alert.Level.ORGANIZED_DEFENSE)
	check(ability.infect(pending) and ability.infect(still_infected),
		"Organized defense does not block new infections")
	var victims: Array[Node] = mission.villagers
	for actor in victims:
		if actor not in [pending, still_infected] and mission.killed_residents < 35:
			actor.take_damage(1000.0)
	check(mission.mission_state == mission.MissionState.ACTIVE and mission.infected_residents == 0,
		"35 outcomes and one pending infection do not meet the objective")
	pending.take_damage(1000.0)
	check(mission.mission_state == mission.MissionState.ACTIVE,
		"Victory progress waits for the conversion clip to complete")
	await until(func(): return mission.infected_residents == 1, CONVERSION_TICKS)
	check(mission.mission_state == mission.MissionState.WON and mission.infected_residents == 1
		and app.screen == app.Screen.GAMEPLAY and not paused, "36th completed outcome secures victory during gameplay")
	var remaining: float = still_infected.player_infection_timer.time_left
	for i in 10:
		await frame()
	check(still_infected.player_infection_timer.time_left < remaining and app.screen == app.Screen.GAMEPLAY,
		"Pending infection timers keep running after victory")
	choose_infection()
	check(ability.targeting and not mission.mission_hud.building_button.disabled,
		"Infection targeting and building orders remain available after victory")
	mission.toggle_tactical_pause()
	check(mission.tactical_pause and paused, "Tactical pause stays available after victory")
	mission.toggle_tactical_pause()
	still_infected.take_damage(1000.0)
	await until(func(): return mission.infected_residents == 2, CONVERSION_TICKS)
	app._pause()
	app._finish_mission()
	check(app.screen == app.Screen.RESULTS and "Победа" in app.result_text.text
		and "Заражено: 2" in app.result_text.text and "Убито: 35" in app.result_text.text,
		"Manual finish includes conversions completed after reaching the objective")
