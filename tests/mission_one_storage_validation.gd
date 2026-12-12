extends SceneTree

const MISSION := "res://scenes/village_simulation_map.tscn"
const STORAGE := NodePath("NavigationRegion2D/Buildings/Workshops/Storage")
const FEET_Y := preload("res://scripts/peasant_visual.gd").FEET_Y

var checks := 0
var failures := 0
var viewport: SubViewport
var render_directory := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var mission_path := MISSION
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--scene="):
			mission_path = argument.trim_prefix("--scene=")
		if argument.begins_with("--render-dir="):
			render_directory = argument.trim_prefix("--render-dir=")
	var mission := (load(mission_path) as PackedScene).instantiate() as Node2D
	if render_directory.is_empty():
		root.add_child(mission)
	else:
		viewport = SubViewport.new()
		viewport.size = Vector2i(700, 540)
		viewport.world_2d = World2D.new()
		root.add_child(viewport)
		(mission.get_node("Camera2D") as Camera2D).enabled = false
		viewport.add_child(mission)
	for frame in range(5):
		await physics_frame

	var shed := mission.get_node(STORAGE) as StaticBody2D
	var shelter := shed.get_node("InteractiveBuilding") as InteractiveBuilding
	var layout := shelter.layout
	var facade := shed.get_node("FacadeDepth/Exterior") as Sprite2D
	var gate := facade.get_node("DoorPanel") as Polygon2D
	var leaves := layout.exterior_door
	_check(shed.scene_file_path == "res://scenes/mission_one_storage.tscn" and mission.buildings.size() == 24,
			"Storage is an authored scene and retains its shelter")
	_check(shed.global_position.is_equal_approx(Vector2(2445, 1085)) and is_equal_approx(shed.rotation, 0.08)
			and layout.outline == PackedVector2Array([Vector2(-60, -40), Vector2(60, -40),
			Vector2(60, 40), Vector2(-60, 40)]), "Original position, angle and collision footprint")
	var sill := gate.to_global((gate.polygon[2] + gate.polygon[3]) * 0.5)
	_check(sill.distance_to(layout.to_global(layout.entrance)) < 0.02 and is_equal_approx(layout.half_width, 28.0)
			and absf(gate.to_global(gate.polygon[2]).distance_to(gate.to_global(gate.polygon[3])) - 56.0) < 0.02,
			"Drawn gate aligns with the full 56-unit physical entrance")
	var front_y := shed.to_global(Vector2(60, 40)).y
	_check(absf(facade.get_parent().global_position.y - (front_y - FEET_Y)) < 0.02
			and facade.get_parent().z_index == 1 and is_zero_approx(facade.global_rotation)
			and is_equal_approx(facade.global_scale.x, facade.global_scale.y),
			"Ground-depth sorting and orthographic art placement")
	_check(not shelter.door_closed and layout.door_shape.disabled and leaves.is_fully_open(),
			"Storage retains its open initial entrance")
	var marker := mission.get_node("VillagePointsOfInterest/Storage") as Marker2D
	var work := mission.get_node("ActivityZones/WorkStorage") as ActivityZone2D
	var nav := mission.get_world_2d().navigation_map
	var approach := shelter.shelter_approach()
	_check(work.contains_world_point(marker.global_position) and approach.is_finite()
			and NavigationServer2D.map_get_closest_point(nav, approach).distance_to(approach) < 1.0,
			"Work yard and shelter approach still reachable")
	var ground := mission.get_node("Ground")
	var apron := mission.get_node("Roads/StorageApproachGround") as Polygon2D
	var path := mission.get_node("Roads/StoragePath0") as Polygon2D
	var path_points: PackedVector2Array = path.get_meta(&"centerline")
	var path_start := path.to_global(path_points[0])
	var dirt := ground.get_node("StorageGround") as Polygon2D
	_check(Geometry2D.is_point_in_polygon(apron.to_local(sill), apron.polygon)
			and Geometry2D.is_point_in_polygon(apron.to_local(path_start), apron.polygon)
			and ground.audio_surface(sill) == &"dirt"
			and dirt.material.get_shader_parameter("surface_texture") ==
			preload("res://assets/maps/mission_01/dirt.png"), "Native dirt joins the path and threshold")
	var carts := mission.get_node("VillageLifeProps").find_children("WorkshopsSackCart*", "Sprite2D", false, false)
	_check(carts.size() == 1 and (carts[0] as Sprite2D).global_position.x >= 2535.0,
			"Warehouse cart is placed near the road with room beside the wall")

	mission.set_process(false)
	for resident in mission.villagers:
		resident.autonomous_movement_enabled = false
		resident.threat_detection.detection_enabled = false
		if viewport != null:
			resident.hide()
	if viewport != null:
		for layer in mission.find_children("*", "CanvasLayer", true, false):
			layer.hide()
		var origin := shed.global_position - Vector2(175, 125)
		viewport.canvas_transform = Transform2D(0.0, Vector2(2, 2), 0.0, -origin * 2.0)
		await _capture("storage-open")
	var artisan := mission.get_node("Villagers/Artisan23") as CharacterBody2D
	await _enter(shelter, artisan, false)
	await create_timer(ChurchDoorVisual.SWING_SECONDS + 0.05).timeout
	_check(shelter.door_closed and not layout.door_shape.disabled
			and is_zero_approx(float(gate.get_instance_shader_parameter(&"opening"))),
			"Both leaves and collision close after entry")
	_check(is_zero_approx(layout.door_visual.modulate.a), "Cutaway door stays hidden with the exterior closed")
	if viewport != null:
		await _capture("storage-closed")
	var visitor := mission.get_node("Villagers/Artisan22") as CharacterBody2D
	await _enter(shelter, visitor, true)
	shelter.show_interior(true)
	await create_timer(0.35).timeout
	_check(is_zero_approx(layout.roof_alpha()) and is_zero_approx(facade.modulate.a)
			and is_equal_approx(layout.door_visual.modulate.a, 1.0),
			"Facade and gate fade while the interior door becomes visible")
	if viewport != null:
		await _capture("storage-interior")

	print("Storage validation: ", checks - failures, "/", checks, " passed")
	quit(0 if failures == 0 else 1)


func _enter(shelter: InteractiveBuilding, resident: CharacterBody2D, expect_swing: bool) -> void:
	resident.global_position = shelter.shelter_approach()
	_check(shelter.request_shelter(resident), "%s reserves a shelter place" % resident.name)
	var waited_outside := false
	for frame in range(300):
		var layout := shelter.layout
		if layout.door_shape.disabled and not layout.exterior_door.is_fully_open():
			waited_outside = waited_outside or layout.depth(resident) >= layout.clearance(resident)
		if shelter.residents.has(resident):
			break
		await physics_frame
		await process_frame
	_check(shelter.residents.has(resident) and resident.interior_building == shelter,
			"%s crosses the physical gate" % resident.name)
	if expect_swing:
		_check(waited_outside, "Second resident waits outside while the leaves open")


func _capture(title: String) -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	_check(image.save_png(render_directory.path_join(title + ".png")) == OK, "Rendered " + title)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		printerr("FAIL: ", message)
