extends SceneTree

const SCENE := preload("res://scenes/village_simulation_map.tscn")
const PROGRESSION := preload("res://scripts/zombie_progression.gd")
const WEAVER := NodePath("NavigationRegion2D/Buildings/Workshops/Weaver")
const FEET_Y := preload("res://scripts/peasant_visual.gd").FEET_Y
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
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
		viewport.size = Vector2i(850, 740)
		viewport.world_2d = World2D.new()
		root.add_child(viewport)
		(mission.get_node("Camera2D") as Camera2D).enabled = false
		viewport.add_child(mission)
	else:
		root.add_child(mission)
	mission.mission_build = mission._make_ability_runtime(PROGRESSION._fresh_state())
	for frame in range(5):
		await physics_frame
	var shed := mission.get_node_or_null(WEAVER) as StaticBody2D
	if shed == null:
		check(false, "Weaver scene exists")
		quit(1)
		return
	check(shed.scene_file_path == "res://scenes/mission_one_weaver.tscn" and shed.has_node("InteractiveBuilding"),
			"Weaver retains InteractiveBuilding and its authored scene")
	check(mission.buildings.size() == 24, "Shelter count unchanged")
	var space := mission.get_world_2d().direct_space_state
	for body in [shed, shed.get_node("Awning"), shed.get_node("Loom"), shed.get_node("Stool"),
			shed.get_node("RackBack"), shed.get_node("RackFront"), shed.get_node("Flax")]:
		var footprint := body.get_node("Footprint") as Polygon2D
		var collider := body.get_node("CollisionPolygon2D") as CollisionPolygon2D
		var pivot := body.get_node("FacadeDepth" if body == shed else "Depth") as Node2D
		var sprite := pivot.get_node("Exterior" if body == shed else "Sprite") as Sprite2D
		check(not footprint.visible and footprint.polygon == collider.polygon, "Aligned footprint/collider: " + str(body.name))
		var front_y := -INF
		var center := Vector2.ZERO
		for point in collider.polygon:
			front_y = maxf(front_y, collider.to_global(point).y)
			center += point
		center = collider.to_global((collider.polygon[0] + collider.polygon[1]) / 2.0 if body == shed else center / collider.polygon.size())
		var query := PhysicsPointQueryParameters2D.new()
		query.position = center
		query.collision_mask = 1
		var contact := false
		for hit in space.intersect_point(query):
			contact = contact or hit.collider == body
		check(contact, "Physics blocks solid: " + str(body.name))
		var ancestor := pivot.get_parent() as Node2D
		var sorted := true
		while ancestor != mission:
			sorted = sorted and ancestor.y_sort_enabled and ancestor.z_index == 0
			ancestor = ancestor.get_parent() as Node2D
		check(sorted and mission.y_sort_enabled and pivot.z_index == 1 and
				absf(pivot.global_position.y - (front_y - FEET_Y)) < 0.01, "Actor-depth ground anchor: " + str(body.name))
		check(sprite.scale.is_equal_approx(Vector2.ONE / 7.0) and sprite.texture.get_image().get_pixel(0, 0).a < 0.01,
				"Uniform scale and transparent cutout: " + str(body.name))
	var nav := mission.get_world_2d().navigation_map
	var approach := shed.get_node("Approach") as Marker2D
	var marker := mission.get_node("VillagePointsOfInterest/Weaver") as Marker2D
	var work := mission.get_node("ActivityZones/WorkWeaver") as ActivityZone2D
	check(marker.global_position.distance_to(approach.global_position) < 0.1, "Work marker aligns with courtyard approach")
	check(work.contains_world_point(marker.global_position), "Work marker lies in the artisan zone")
	check(NavigationServer2D.map_get_closest_point(nav, approach.global_position).distance_to(approach.global_position) < 1.0,
			"Courtyard approach navigable")
	var road := Vector2(2065, 1237)
	var path := NavigationServer2D.map_get_path(nav, road, approach.global_position, true)
	check(path.size() >= 2 and path[-1].distance_to(approach.global_position) < 1.0, "Road reaches work yard")
	var shelter := shed.get_node("InteractiveBuilding") as InteractiveBuilding
	check(shelter.layout.exterior_door != null and shelter.layout.rest_points.size() > 0, "Door controller and interior rest positions retained")
	var leaves := shed.get_node("FacadeDepth/Exterior/DoorPanel") as Polygon2D
	check(shelter.door_closed and not shelter.layout.door_shape.disabled and
			is_zero_approx(float(leaves.get_instance_shader_parameter(&"opening"))), "Both leaves and the physical door start closed")
	var sill := leaves.to_global((leaves.polygon[2] + leaves.polygon[3]) * 0.5)
	check(sill.distance_to(shelter.layout.to_global(shelter.layout.entrance)) < 0.1, "Rendered sill aligns with the physical threshold")
	print("Weaver interior rest positions: ", shelter.layout.rest_points.size())
	var door_approach := shelter.shelter_approach()
	check(door_approach.is_finite() and NavigationServer2D.map_get_closest_point(nav, door_approach).distance_to(door_approach) < 1.0, "External door approach remains accessible")
	var reachable := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	for index in range(64):
		for point in work.sample_polygon_point(rng):
			if NavigationServer2D.map_get_closest_point(nav, point).distance_to(point) < 1.0:
				reachable += 1
	check(reachable >= 48, "At least 48 work-zone samples navigable: %d/64" % reachable)
	var ground := mission.get_node("Ground")
	check(ground.audio_surface(approach.global_position) == &"dirt", "Courtyard uses native dirt/audio contour")
	var yard_surface := ground.get_node("WeaverGround") as Polygon2D
	check(yard_surface.material.get_shader_parameter("surface_texture") ==
			preload("res://assets/maps/mission_01/dirt.png"), "Courtyard uses the native dirt texture")
	var artwork := ground.get_node("RoadArtwork") as Sprite2D
	var branch := Vector2(2086, 1223)
	var artwork_alpha := artwork.texture.get_image().get_pixelv(Vector2i(artwork.to_local(branch))).a
	var edge_origin: Vector2 = yard_surface.material.get_shader_parameter("edge_origin")
	var edge_texel: float = yard_surface.material.get_shader_parameter("edge_texel_size")
	var edge_map: Texture2D = yard_surface.material.get_shader_parameter("edge_map")
	var edge_pixel := Vector2i((yard_surface.to_local(branch) - edge_origin) / edge_texel)
	var distance_to_yard := (edge_map.get_image().get_pixelv(edge_pixel).r * 255.0 - 128.0) * (edge_texel / 4.0)
	check(artwork_alpha > 0.8 and distance_to_yard <= -5.0,
			"Painted branch at the junction is clear of the new dirt overlay")
	var yard := mission.get_node("Roads/WeaverYardGround") as Polygon2D
	check(yard.polygon.size() > 12 and Geometry2D.is_point_in_polygon(yard.to_local(marker.global_position), yard.polygon),
			"Irregular, non-rectangular dirt contour covers the working courtyard")
	check(ground.audio_surface(shed.global_position + Vector2(0, -20)) == &"grass",
			"Grass reaches the back of the workshop")
	if "--crossing" in OS.get_cmdline_user_args():
		await _check_crossing(mission, shelter)
	if render:
		await _check_render(mission, shed, viewport)
	print("Weaver validation: ", checks - failures, "/", checks, " passed")
	quit(0 if failures == 0 else 1)

func _check_crossing(mission: Node2D, shelter: InteractiveBuilding) -> void:
	mission.set_process(false)
	for resident in mission.villagers:
		resident.autonomous_movement_enabled = false
		resident.threat_detection.detection_enabled = false
	var artisan := mission.get_node("Villagers/Artisan22") as CharacterBody2D
	artisan.global_position = shelter.shelter_approach()
	check(shelter.request_shelter(artisan), "Artisan can reserve a place in the updated shelter")
	var passage_opened := false
	for frame in range(300):
		passage_opened = passage_opened or shelter.layout.door_shape.disabled
		if shelter.residents.has(artisan):
			break
		await physics_frame
		await process_frame
	check(shelter.residents.has(artisan) and artisan.interior_building == shelter, "Artisan physically crosses the new doorway")
	check(passage_opened and not shelter.layout.door_shape.disabled, "The closed door clears the passage and shuts after entry")

func _check_render(mission: Node2D, shed: Node2D, viewport: SubViewport) -> void:
	mission.process_mode = Node.PROCESS_MODE_DISABLED
	for layer in mission.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	for resident in mission.villagers:
		resident.hide()
	var origin := shed.global_position - Vector2(170, 95)
	viewport.canvas_transform = Transform2D(0.0, Vector2(2.5, 2.5), 0.0, -origin * 2.5)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	check(viewport.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join("weaver-preview.png")) == OK,
			"Saved gameplay-scale courtyard preview")
	var villager := mission.villagers[0] as CharacterBody2D
	var zombie := preload("res://scenes/zombie.tscn").instantiate() as CharacterBody2D
	mission.mission_build.prepare_zombie(zombie, true, "")
	mission.add_child(zombie)
	zombie.hide()
	for actor in [villager, zombie]:
		actor.show()
		var probe := Polygon2D.new()
		probe.color = Color.MAGENTA
		probe.polygon = PackedVector2Array([Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)])
		actor.add_child(probe)
		for behind in [true, false]:
			actor.global_position = shed.global_position + (Vector2(0, -6) if behind else Vector2(0, 64))
			probe.position = Vector2(0, -8 if behind else -16)
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var capture := viewport.get_texture().get_image()
			var pixel := capture.get_pixelv(Vector2i(viewport.canvas_transform * probe.global_position))
			# The mission lighting darkens the magenta marker even in clear weather.
			var visible := minf(pixel.r, pixel.b) - pixel.g > 0.5
			check(visible != behind, "%s renderer: %s" % [actor.name, "behind roof" if behind else "in front of facade"])
		probe.queue_free()
		actor.hide()
