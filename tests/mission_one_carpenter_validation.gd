extends SceneTree

const SCENE := preload("res://scenes/village_simulation_map.tscn")
const PROGRESSION := preload("res://scripts/zombie_progression.gd")
const CARPENTER := NodePath("NavigationRegion2D/Buildings/Workshops/Carpenter")
const ACTOR_FEET_Y := preload("res://scripts/peasant_visual.gd").FEET_Y
const WORKSHOP_SCALE := 0.9
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		printerr("FAIL: ", message)

func _run() -> void:
	var mission := SCENE.instantiate() as Node2D
	var render := "--render" in OS.get_cmdline_user_args()
	var viewport: SubViewport
	if render:
		viewport = SubViewport.new()
		viewport.size = Vector2i(700, 600)
		viewport.world_2d = World2D.new()
		root.add_child(viewport)
		(mission.get_node("Camera2D") as Camera2D).enabled = false
		viewport.add_child(mission)
	else:
		root.add_child(mission)
	mission.mission_build = mission._make_ability_runtime(PROGRESSION._fresh_state())
	for frame in range(5):
		await physics_frame
	var shed := mission.get_node_or_null(CARPENTER) as StaticBody2D
	if shed == null:
		check(false, "Carpenter scene exists")
		quit(1)
		return
	check(shed.scene_file_path == "res://scenes/mission_one_carpenter.tscn" and not shed.has_node("InteractiveBuilding"),
			"Open workshop is a static exterior, not a closed shelter")
	check(mission.buildings.size() == 24, "Only the 24 enclosed buildings register as shelters")
	check(not mission.has_node("NavigationRegion2D/Buildings/Workshops/Timber"), "Obsolete lumber polygon removed")
	for body in [shed, shed.get_node("Sawhorse"), shed.get_node("ChoppingBlock"), shed.get_node("Stool"),
			shed.get_node("FenceLeft"), shed.get_node("FenceFront"), shed.get_node("FenceRight")]:
		var footprint := body.get_node("Footprint") as Polygon2D
		var collider := body.get_node("CollisionPolygon2D") as CollisionPolygon2D
		check(not footprint.visible and footprint.polygon == collider.polygon, "Aligned footprint/collider: " + str(body.name))
	var nav := mission.get_world_2d().navigation_map
	var approach := shed.get_node("Approach") as Marker2D
	var work := mission.get_node("ActivityZones/WorkCarpenter") as ActivityZone2D
	var marker := mission.get_node("VillagePointsOfInterest/Carpenter") as Marker2D
	check(marker.global_position.distance_to(approach.global_position) < 0.1, "Work marker aligns with open entrance")
	check(work.contains_world_point(marker.global_position), "Work marker lies in the artisan zone")
	check(NavigationServer2D.map_get_closest_point(nav, approach.global_position).distance_to(approach.global_position) < 1,
			"Courtyard entrance is navigable")
	var road := Vector2(2446, 969)
	var path := NavigationServer2D.map_get_path(nav, road, approach.global_position, true)
	check(path.size() >= 2 and path[-1].distance_to(approach.global_position) < 1.0, "Road reaches the entrance")
	var reachable := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	for index in range(64):
		for point in work.sample_polygon_point(rng):
			if NavigationServer2D.map_get_closest_point(nav, point).distance_to(point) < 1.0:
				reachable += 1
	check(reachable >= 32, "At least half of work-zone samples are navigable: %d/64" % reachable)
	var ground := mission.get_node("Ground")
	check(ground.audio_surface(approach.global_position) == &"dirt", "Courtyard uses native dirt/audio contour")
	check(ground.has_node("CarpenterGround") and ground.get_node("CarpenterGround").material.get_shader_parameter("surface_texture") == preload("res://assets/maps/mission_01/dirt.png"), "Native dirt overrides the legacy painted approach")
	var yard := mission.get_node("Roads/CarpenterYardGround") as Polygon2D
	check(Geometry2D.is_point_in_polygon(yard.to_local(Vector2(2453, 900)), yard.polygon), "Dirt contour covers courtyard")
	var space := mission.get_world_2d().direct_space_state
	for body in [shed, shed.get_node("Sawhorse"), shed.get_node("ChoppingBlock"), shed.get_node("FenceRight")]:
		var poly := body.get_node("CollisionPolygon2D") as CollisionPolygon2D
		var center := Vector2.ZERO
		for point in poly.polygon:
			center += point
		center /= poly.polygon.size()
		center = poly.to_global(center)
		var query := PhysicsPointQueryParameters2D.new()
		query.position = center
		query.collision_mask = 1
		var contact := false
		for hit in space.intersect_point(query):
			contact = contact or hit.collider == body
		check(contact, "Physics blocks solid: " + str(body.name))
	var exterior := shed.get_node("Exterior/Sprite") as Sprite2D
	var sprites := shed.find_children("*", "Sprite2D", true, false)
	var uniform := sprites.size() == 9
	for sprite: Sprite2D in sprites:
		uniform = uniform and sprite.global_scale.is_equal_approx(Vector2.ONE * (0.2 * WORKSHOP_SCALE))
	check(uniform, "All nine workshop textures use a uniform 90% of the previous scale")
	check(exterior.texture.get_image().get_pixel(0, 0).a < 0.01, "Exterior has transparent ground cutout")
	check(shed.modulate.is_equal_approx(Color(0.85, 0.77, 0.68, 1)), "Muted brown palette is applied uniformly without changing the source texture")
	for body in [shed, shed.get_node("Sawhorse"), shed.get_node("ChoppingBlock"), shed.get_node("Stool"),
			shed.get_node("FenceLeft"), shed.get_node("FenceFront"), shed.get_node("FenceRight")]:
		var pivot := body.get_node("Exterior" if body == shed else "Depth") as Node2D
		var collider := body.get_node("CollisionPolygon2D") as CollisionPolygon2D
		var front_y := -INF
		for vertex in collider.polygon:
			front_y = maxf(front_y, collider.to_global(vertex).y)
		var ancestor := pivot.get_parent() as Node2D
		var chain_sorted := true
		while ancestor != mission:
			chain_sorted = chain_sorted and ancestor.y_sort_enabled and ancestor.z_index == 0
			ancestor = ancestor.get_parent() as Node2D
		check(chain_sorted and mission.y_sort_enabled and pivot.z_index == 1 and
				is_equal_approx(pivot.global_position.y, front_y - ACTOR_FEET_Y), "Actor-depth ground anchor: " + str(body.name))
	await _check_patrol_passage(mission, shed)
	await _check_shelter_route(mission, marker)
	if render:
		await _check_render(mission, shed, viewport)
	print("Carpenter validation failures: ", failures)
	quit(0 if failures == 0 else 1)


func _check_patrol_passage(mission: Node2D, shed: Node2D) -> void:
	var routes := mission.get_node("GuardPatrolRoutes")
	var nav := mission.get_world_2d().navigation_map
	var guard := mission.get_node("Villagers/Guard28") as CharacterBody2D
	var collider := guard.get_node("CollisionShape2D") as CollisionShape2D
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collider.shape
	query.collision_mask = 1
	var space := mission.get_world_2d().direct_space_state
	var bounds := Rect2(shed.global_position + Vector2(-85, -100), Vector2(210, 235))
	for route_name in ["NorthCircuit", "BridgeCircuit"]:
		var route := routes.get_node(route_name) as GuardPatrolRoute2D
		var points := route.world_points()
		var checked := 0
		var blocked := 0
		for i in range(1, points.size()):
			if not bounds.has_point(points[i - 1]) or not bounds.has_point(points[i]):
				continue
			var steps := ceili(points[i - 1].distance_to(points[i]) / 4.0)
			for step in range(steps + 1):
				var point := points[i - 1].lerp(points[i], float(step) / maxi(steps, 1))
				query.transform = Transform2D(0.0, point) * collider.transform
				if NavigationServer2D.map_get_closest_point(nav, point).distance_to(point) > 1.0 or not space.intersect_shape(query, 1).is_empty():
					blocked += 1
				checked += 1
		check(checked > 0 and blocked == 0, "%s near the workshop: %d/%d samples on mesh and clear for guard body" % [route_name, checked - blocked, checked])

	for resident in mission.villagers:
		resident.autonomous_movement_enabled = resident == guard
	var patrol: Node = guard.get_node("GuardPatrol")
	# Start on the eastern lane and let the normal patrol controller follow the bend.
	var entrance := Vector2(2566, 755)
	var exit := Vector2(2458, 968)
	guard.global_position = entrance
	patrol.cancel_patrol()
	var crossed := false
	for tick in range(900):
		await physics_frame
		if guard.global_position.distance_to(exit) < 10.0:
			crossed = true
			break
	check(crossed and patrol.state == patrol.State.PATROL, "Guard walks the eastern lane and turns onto the southern road in patrol mode")


func _check_shelter_route(mission: Node2D, work: Marker2D) -> void:
	var carpenter := mission.get_node("Villagers/Artisan21")
	var home := mission.get_node("VillagePointsOfInterest/Home9")
	var cottage: InteractiveBuilding = mission.shelter_buildings[home]
	check(carpenter.get_node(carpenter.work_point_path) == work and carpenter.private_shelter_marker() == home,
		"Carpenter keeps the work assignment and uses Cottage09 as private shelter")
	for resident in mission.villagers:
		resident.autonomous_movement_enabled = resident == carpenter
		if resident != carpenter and resident.get_meta("village_role") == "artisan":
			var workshop: Node2D = resident.private_shelter_marker()
			check(workshop == resident.get_node(resident.work_point_path) and mission.shelter_buildings.has(workshop),
				"%s keeps a closed workshop as private shelter" % resident.name)

	var nav: RID = carpenter.navigation_agent.get_navigation_map()
	carpenter._stop_movement()
	carpenter.global_position = work.global_position
	var path := NavigationServer2D.map_get_path(nav, work.global_position, cottage.shelter_approach(), true)
	check(path.size() > 1 and path[-1].distance_to(cottage.shelter_approach()) < 2.0,
		"Cottage09 threshold is reachable from the carpenter yard")
	var escort: Node = carpenter.escort
	escort.alarm_home_probability = 1.0
	check(escort.choose_safety_marker() == home, "ALARM private shelter selection uses Cottage09")
	carpenter.defense.release_safety(carpenter)
	carpenter.local_warning._accept_report(work.global_position + Vector2(70, 0))
	for tick in 720:
		await physics_frame
		if carpenter.interior_building == cottage:
			break
	check(carpenter.interior_building == cottage, "A warned carpenter walks to Cottage09 and crosses the door")


func _check_render(mission: Node2D, shed: Node2D, viewport: SubViewport) -> void:
	mission.process_mode = Node.PROCESS_MODE_DISABLED
	for layer in mission.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	for resident in mission.villagers:
		resident.hide()
	var villager := mission.villagers[0] as CharacterBody2D
	villager.show()
	var zombie := preload("res://scenes/zombie.tscn").instantiate() as CharacterBody2D
	mission.mission_build.prepare_zombie(zombie, true, "")
	mission.add_child(zombie)
	zombie.hide()
	var origin := shed.global_position - Vector2(175, 150)
	viewport.canvas_transform = Transform2D(0.0, Vector2(2, 2), 0.0, -origin * 2.0)
	for actor in [villager, zombie]:
		actor.show()
		var probe := Polygon2D.new()
		probe.color = Color.MAGENTA
		probe.polygon = PackedVector2Array([Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)])
		actor.add_child(probe)
		for behind in [true, false]:
			actor.global_position = shed.global_position + WORKSHOP_SCALE * (Vector2(0, -95) if behind else Vector2(65, 10))
			probe.position = Vector2(0, -8 if behind else -14)
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var capture := viewport.get_texture().get_image()
			var pixel := capture.get_pixelv(Vector2i(viewport.canvas_transform * probe.global_position))
			var visible := pixel.r > 0.85 and pixel.b > 0.85 and pixel.g < 0.15
			check(visible != behind, "%s renderer: %s" % [actor.name, "behind roof" if behind else "in front of facade"])
		probe.queue_free()
		actor.hide()
	zombie.show()
	zombie.global_position = shed.global_position + WORKSHOP_SCALE * Vector2(65, 10)
	var rear := mission.villagers[1] as CharacterBody2D
	rear.show()
	rear.global_position = shed.global_position + WORKSHOP_SCALE * Vector2(0, -95)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var destination := OS.get_environment("TEMP").path_join("carpenter-depth-check.png")
	check(viewport.get_texture().get_image().save_png(destination) == OK, "Saved graphical depth check")
