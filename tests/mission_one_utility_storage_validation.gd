extends SceneTree

const MISSION := "res://scenes/village_simulation_map.tscn"
const ZOMBIE := preload("res://scenes/zombie.tscn")
const BUILDINGS := [
	{
		"id": "river", "path": NodePath("NavigationRegion2D/River/RiverStore"),
		"texture": "river-store-interior.png", "resident": "Artisan23",
		"half_width": 18.0, "door_half_width": 5.95, "sill_height": 25.0,
		"facade_jambs": [Vector2(79.4, 273.4), Vector2(126.5, 273.4)],
		"cutaway_jambs": [Vector2(170.36143, 557.48790), Vector2(265.41154, 557.48790)],
		"stations": [Vector2(0, -6), Vector2(1, -10)],
	},
	{
		"id": "field", "path": NodePath("NavigationRegion2D/Buildings/Agricultural/FieldStore"),
		"texture": "field-store-interior.png", "resident": "Artisan22",
		"half_width": 28.0, "door_half_width": 6.93, "sill_height": 27.0,
		"facade_jambs": [Vector2(127.3, 319.2), Vector2(182.0, 327.5)],
		"cutaway_jambs": [Vector2(266.26136, 651.87470), Vector2(375.76227, 669.54590)],
		"stations": [Vector2(-5, -9), Vector2(5, -11)],
	},
	{
		"id": "barn", "path": NodePath("NavigationRegion2D/Buildings/Agricultural/Barn"),
		"texture": "barn-interior.png", "resident": "Peasant8",
		"half_width": 28.0, "door_half_width": 17.65, "sill_height": 50.0,
		"facade_jambs": [Vector2(252, 569), Vector2(392, 557)],
		"cutaway_jambs": [Vector2(518.832, 1151.694), Vector2(799.698, 1123.513)],
		"stations": [Vector2(12, -28), Vector2(-18, -28)],
	},
]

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
	var mission := (load(mission_path) as PackedScene).instantiate()
	var camera := mission.get_node("Camera2D")
	if render_directory.is_empty():
		root.add_child(mission)
	else:
		viewport = SubViewport.new()
		viewport.size = Vector2i(640, 480)
		viewport.world_2d = World2D.new()
		root.add_child(viewport)
		camera.enabled = false
		viewport.add_child(mission)
	mission.set_process(false)
	for resident in mission.villagers:
		resident.autonomous_movement_enabled = false
		resident.threat_detection.detection_enabled = false
		if viewport != null:
			resident.hide()
	if viewport != null:
		for layer in mission.find_children("*", "CanvasLayer", true, false):
			layer.hide()
	for spec in BUILDINGS:
		var resident: CharacterBody2D = mission.get_node("Villagers/" + spec.resident)
		await _validate_building(mission, camera, spec, resident)
	print("Mission 1 utility interiors: %d/%d passed" % [checks - failures, checks])
	quit(0 if failures == 0 else 1)


func _validate_building(mission: Node2D, camera: Camera2D, spec: Dictionary, resident: CharacterBody2D) -> void:
	var label: String = spec.id
	var store := mission.get_node(spec.path) as StaticBody2D
	var building := store.get_node_or_null("InteractiveBuilding") as InteractiveBuilding
	_check(building != null, label + ": warehouse retains its shelter controller")
	if building == null:
		return
	var layout := building.layout
	var facade := layout.exterior_art as Sprite2D
	var interior := layout.get_node("InteriorArt") as Node2D
	var cutaway := interior.get_node_or_null("InteriorCutaway") as Sprite2D
	_check(cutaway != null and cutaway.visible
		and cutaway.texture.resource_path.ends_with("/" + spec.texture),
		label + ": the warehouse uses its own painted cutaway")
	if cutaway == null:
		return
	var sill := layout.to_global(layout.entrance)
	var jambs_match := true
	for i in 2:
		var painted := cutaway.to_global(spec.cutaway_jambs[i] + cutaway.offset)
		var existing := facade.to_global(spec.facade_jambs[i])
		var tolerance := 0.75 if label == "barn" else 0.35
		jambs_match = jambs_match and painted.distance_to(existing) < tolerance
		var along: float = spec.door_half_width if i == 0 else -spec.door_half_width
		jambs_match = jambs_match and painted.distance_to(layout.exterior(0, along)) < 0.02
	_check(jambs_match and cutaway.global_position.distance_to(sill) < 0.02
		and layout.entrance.is_equal_approx(Vector2(0, spec.sill_height))
		and is_equal_approx(layout.half_width, spec.half_width)
		and is_equal_approx(layout.painted_half_width, spec.door_half_width),
		label + ": facade jambs and original physical threshold register")
	_check(is_zero_approx(cutaway.global_rotation) and cutaway.global_scale.is_equal_approx(facade.global_scale * 0.5)
		and is_equal_approx(cutaway.global_scale.x, cutaway.global_scale.y),
		label + ": cutaway matches the facade scale and orientation")

	var exterior_map := mission.get_world_2d().navigation_map
	var navigation_ready := func() -> bool:
		return NavigationServer2D.map_get_iteration_id(exterior_map) > 0 and NavigationServer2D.map_get_iteration_id(layout.map) > 0
	_check(await _until(navigation_ready), label + ": exterior and interior navigation are active")
	_check(await _until(func(): return building.shelter_approach().is_finite()),
		label + ": original exterior approach remains reachable")
	var approach := building.shelter_approach()
	if not approach.is_finite():
		return
	var cargo: Array[Rect2] = cutaway.get_meta(&"floor_obstacles")
	_check(cargo.size() == 4 and cargo.all(func(bounds: Rect2):
		var point := layout.to_global(bounds.get_center())
		return not building._can_stand(resident, point, 1) and (
			NavigationServer2D.map_get_closest_point(layout.map, point).distance_to(point) > 2.0)),
		label + ": all four indoor loads block physical movement and the navigation mesh")
	_check(layout.repair_points.size() == 2 and Array(layout.repair_points).all(func(point: Vector2):
		var goal := layout.to_global(point)
		return building._can_stand(resident, goal, 1) and not building._path(layout.interior(), goal, layout.map, 1.0).is_empty()),
		label + ": both repair positions are clear and reachable")

	if label == "barn":
		var partition := layout.to_global(Vector2(-35, 0))
		_check(not building._can_stand(resident, partition, 1)
			and NavigationServer2D.map_get_closest_point(layout.map, partition).distance_to(partition) > 14.0
			and building._can_stand(resident, layout.to_global(Vector2(10, 0)), 1),
			"barn: the partition blocks the left bay and leaves the right aisle clear")
		_check(interior.get_child_count() == 2, "barn: the painted partition has no second wall drawn over it")
	if viewport != null:
		var origin := store.global_position - Vector2(160, 105)
		viewport.canvas_transform = Transform2D(0.0, Vector2(2, 2), 0.0, -origin * 2.0)
		await _capture(label + "-facade")
	resident.global_position = approach
	resident.show()
	_check(building.request_shelter(resident), label + ": a resident can reserve a place from outside")
	_check(await _cross_through_jambs(building, resident, spec.door_half_width, true),
		label + ": a resident enters through the painted gate")
	if resident.interior_building != building:
		return
	_check(building.door_closed and not layout.door_shape.disabled and layout.door_visual.visible
		and is_zero_approx(layout.door_visual.modulate.a), label + ": the closed cutaway strip stays hidden behind the facade")
	var transitions: Array[Vector3] = []
	var record_fade := func(alpha: float) -> void:
		if alpha > 0.0 and alpha < 1.0:
			transitions.append(Vector3(facade.modulate.a, interior.modulate.a, layout.door_visual.modulate.a))
	layout.roof_alpha_changed.connect(record_fade)
	camera._set_zoom_level(camera.max_zoom)
	_check(await _until(func(): return is_zero_approx(layout.roof_alpha()))
		and is_zero_approx(facade.modulate.a) and is_equal_approx(interior.modulate.a, 1.0)
		and is_equal_approx(layout.door_visual.modulate.a, 1.0),
		label + ": zoom reveals the painted room and its closed gate")
	layout.roof_alpha_changed.disconnect(record_fade)
	_check(not transitions.is_empty() and transitions.all(func(alpha: Vector3):
		return is_equal_approx(alpha.x + alpha.y, 1.0) and is_equal_approx(alpha.y, alpha.z)),
		label + ": facade, cutaway and closed gate crossfade together")
	for station: Vector2 in spec.stations:
		building.assign_resident_work(resident, station)
		_check(await _until(func(): return building.resident_at_work(resident)),
			"%s: resident reaches %s past the cargo" % [label, station])
	building.release_resident_work(resident)
	if viewport != null:
		await _capture(label + "-interior")
	building.request_resident_exit(resident)
	_check(await _cross_through_jambs(building, resident, spec.door_half_width, false),
		label + ": resident returns from the rear and exits through the painted gate")
	_check(not building.door_closed and layout.door_shape.disabled and not layout.door_visual.visible,
		label + ": the open cutaway shows a clear entrance")
	if viewport != null:
		await _capture(label + "-open")
	resident.global_position = approach
	_check(building.request_shelter(resident) and await _cross_through_jambs(building, resident, spec.door_half_width, true),
		label + ": the resident can return and close the gate again")
	var attacker := ZOMBIE.instantiate() as CharacterBody2D
	attacker.position = mission.to_local(NavigationServer2D.map_get_closest_point(exterior_map, layout.exterior(48.0)))
	attacker.attack_damage = building.max_door_hp()
	attacker.get_node("AggroArea").monitoring = false
	mission.add_child(attacker)
	attacker.issue_player_building_order(building)
	_check(await _cross_through_jambs(building, attacker, spec.door_half_width, true),
		label + ": a zombie breaches and enters through the painted gate")
	_check(is_zero_approx(building.door_hp) and layout.door_shape.disabled and not layout.door_visual.visible,
		label + ": a breach clears both the physical door and the cutaway strip")
	attacker.queue_free()
	camera._set_zoom_level(camera.min_zoom)
	_check(await _until(func(): return is_equal_approx(layout.roof_alpha(), 1.0))
		and is_equal_approx(facade.modulate.a, 1.0) and is_zero_approx(interior.modulate.a),
		label + ": zooming out covers the warehouse again")


func _cross_through_jambs(building: InteractiveBuilding, resident: CharacterBody2D, half_width: float, entering: bool) -> bool:
	var layout := building.layout
	var crossed := false
	var max_side := 0.0
	for frame in range(420):
		if absf(layout.depth(resident)) < 4.0:
			crossed = true
			max_side = maxf(max_side, absf((layout.to_local(resident.global_position) - layout.entrance).dot(layout.across)))
		if (resident.interior_building == building) == entering:
			return crossed and max_side + layout.side_clearance(resident) <= half_width + 0.5
		await physics_frame
		await process_frame
	return false


func _capture(title: String) -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	_check(viewport.get_texture().get_image().save_png(render_directory.path_join(title + ".png")) == OK, "Rendered " + title)


func _until(condition: Callable) -> bool:
	for frame in range(420):
		if condition.call():
			return true
		await physics_frame
		await process_frame
	return condition.call()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		printerr("FAIL: ", message)
