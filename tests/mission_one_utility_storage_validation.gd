extends SceneTree

const MISSION := "res://scenes/village_simulation_map.tscn"
const ZOMBIE := preload("res://scenes/zombie.tscn")
const BUILDINGS := [
	{
		"id": "shed01", "path": NodePath("NavigationRegion2D/Buildings/Agricultural/HomeShed1"),
		"texture": "shed-01-interior.png", "resident": "Peasant1",
		"half_width": 18.0, "door_half_width": 7.65, "sill_height": 23.0,
		"facade_jambs": [Vector2(77.8, 292.6), Vector2(138.2, 302.3)],
		"cutaway_jambs": [Vector2(223.6, 548.25), Vector2(344.4, 567.75)],
		"stations": [Vector2(-2, -7), Vector2(4, -6)],
	},
	{
		"id": "shed06", "path": NodePath("NavigationRegion2D/Buildings/Agricultural/HomeShed6"),
		"texture": "shed-06-interior.png", "resident": "Peasant6", "obstacles": 3,
		"half_width": 18.0, "door_half_width": 10.5, "sill_height": 23.0,
		"facade_jambs": [Vector2(222, 585), Vector2(387.5, 613)],
		"cutaway_jambs": [Vector2(291.88, 559.35), Vector2(457.42, 587.77)],
		"door_offset": Vector2(11.5, 0),
		"scale_ratio": 1.0, "stations": [Vector2(1, -7), Vector2(6, 2)],
	},
	{
		"id": "shed11", "path": NodePath("NavigationRegion2D/Buildings/Agricultural/HomeShed11"),
		"texture": "shed-11-interior.png", "resident": "Peasant11",
		"half_width": 18.0, "door_half_width": 7.65, "sill_height": 23.0,
		"facade_jambs": [Vector2(102, 266.7), Vector2(163, 257)],
		"cutaway_jambs": [Vector2(223.5, 567.8), Vector2(344.5, 548.2)],
		"stations": [Vector2(-3, -1), Vector2(3, 5)],
	},
	{
		"id": "weaver", "path": NodePath("NavigationRegion2D/Buildings/Workshops/Weaver"),
		"texture": "weaver/interior.png", "resident": "Artisan21",
		"half_width": 10.0, "door_half_width": 10.0, "sill_height": 50.171, "sill_x": 9.49,
		"facade_jambs": [Vector2(557.539, 712.986), Vector2(695.327, 689.411)],
		"cutaway_jambs": [Vector2(752.53, 822.86), Vector2(947.47, 794.14)],
		"scale_ratio": 0.1015 / 0.142857, "rotation": -0.023,
		"stations": [Vector2(-10, 25), Vector2(28, 20), Vector2(2, 10)],
	},
	{
		"id": "smithy", "path": NodePath("NavigationRegion2D/Buildings/Workshops/Blacksmith"),
		"texture": "blacksmith/interior.png", "resident": "Artisan20", "obstacles": 6,
		"half_width": 10.1, "door_half_width": 9.42, "sill_height": 50.0, "sill_x": -49.0,
		"facade_jambs": [Vector2(359, 975), Vector2(472, 963)],
		"cutaway_jambs": [Vector2(309.5, 946.6), Vector2(431.5, 934.4)],
		"scale_ratio": 0.1536 / 0.16666667,
		"stations": [Vector2(-49, 0), Vector2(19, 8), Vector2(23, 12)],
	},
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
	{
		"id": "tavern", "path": NodePath("NavigationRegion2D/Buildings/Public/Tavern"),
		"texture": "tavern/interior.png", "resident": "Peasant9",
		"half_width": 9.0, "door_half_width": 9.0, "sill_height": -2.0, "sill_x": -50.5,
		"facade_jambs": [Vector2(239, 780), Vector2(349, 780)],
		"cutaway_jambs": [Vector2(395, 1300), Vector2(575, 1300)],
		"stations": [Vector2(-45, -62), Vector2(30, -46), Vector2(61, 10), Vector2(65, 20), Vector2(60, 34)],
	},
	{
		"id": "guard", "path": NodePath("NavigationRegion2D/Buildings/Public/GuardPost"),
		"texture": "guard_post/interior.png", "resident": "Guard25", "obstacles": 12,
		"half_width": 9.0, "door_half_width": 9.0, "sill_height": 29.0, "sill_x": 1.0,
		"facade_jambs": [Vector2(610, 590), Vector2(679, 590)],
		"cutaway_jambs": [Vector2(801.74, 834), Vector2(958.26, 834)],
		"stations": [Vector2(-39, -14), Vector2(-63, -14), Vector2(-73, -21), Vector2(-59, -21),
			Vector2(-21, -14), Vector2(10, -4), Vector2(25, -8), Vector2(16, 8)],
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
	print("Mission 1 building interiors: %d/%d passed" % [checks - failures, checks])
	quit(0 if failures == 0 else 1)


func _validate_building(mission: Node2D, camera: Camera2D, spec: Dictionary, resident: CharacterBody2D) -> void:
	var label: String = spec.id
	var tavern := label == "tavern"
	var store := mission.get_node(spec.path) as StaticBody2D
	var building := store.get_node_or_null("InteractiveBuilding") as InteractiveBuilding
	_check(building != null, label + ": building retains its shelter controller")
	if building == null:
		return
	var layout := building.layout
	var facade := layout.exterior_art
	var interior := layout.get_node("InteriorArt") as Node2D
	var cutaway = interior.get_node_or_null("InteriorCutaway")
	_check(cutaway != null and cutaway.visible
		and cutaway.texture.resource_path.ends_with("/" + spec.texture),
		label + ": the building uses its own painted cutaway")
	if cutaway == null:
		return
	var sill := layout.to_global(layout.entrance)
	var jambs_match := true
	for i in 2:
		var painted: Vector2 = cutaway.to_global(spec.cutaway_jambs[i] + cutaway.offset)
		var existing := facade.to_global(spec.facade_jambs[i])
		# The tavern leaf ends above the stone step. Compare the jamb axes at floor level.
		if tavern:
			_check(absf(existing.y - painted.y + 1.3) < 0.02, "tavern: leaf meets the upper step")
			existing.y = sill.y
		var tolerance := 0.75 if label == "barn" or label.begins_with("shed") else 0.35
		jambs_match = jambs_match and painted.distance_to(existing) < tolerance
		var along: float = spec.door_half_width if i == 0 else -spec.door_half_width
		var offset: Vector2 = spec.get("door_offset", Vector2.ZERO)
		jambs_match = jambs_match and painted.distance_to(layout.to_global(layout.entrance + offset + layout.across * along)) < 0.02
	_check(jambs_match and cutaway.global_position.distance_to(sill) < 0.02
		and layout.entrance.distance_to(Vector2(spec.get("sill_x", 0.0), spec.sill_height)) < 0.01
		and is_equal_approx(layout.half_width, spec.half_width)
		and is_equal_approx(layout.painted_half_width, spec.door_half_width),
		label + ": facade jambs and original physical threshold register")
	var scale_ratio: float = spec.get("scale_ratio", 0.1 / 0.165 if tavern else 0.5)
	if label == "guard":
		scale_ratio = 0.115 / 0.26
	_check(is_equal_approx(cutaway.global_rotation, spec.get("rotation", 0.0))
		and cutaway.global_scale.is_equal_approx(facade.global_scale * scale_ratio)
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
	_check(cargo.size() == spec.get("obstacles", 7 if tavern else 4) and cargo.all(func(bounds: Rect2):
		var point := layout.to_global(bounds.get_center())
		return not building._can_stand(resident, point, 1) and (
			NavigationServer2D.map_get_closest_point(layout.map, point).distance_to(point) > 2.0)),
		label + ": furniture blocks physical movement and the navigation mesh")
	_check(layout.repair_points.size() == 2 and Array(layout.repair_points).all(func(point: Vector2):
		var goal := layout.to_global(point)
		return building._can_stand(resident, goal, 1) and not building._path(layout.interior(), goal, layout.map, 1.0).is_empty()),
		label + ": both repair positions are clear and reachable")

	if label == "shed06":
		var strip := layout.door_visual
		var center := strip.to_global((strip.polygon[0] + strip.polygon[2]) / 2.0)
		_check(center.distance_to(layout.to_global(Vector2(11.5, 23))) < 0.02,
			"shed06: the closed strip covers the open bay to the right of the central post")
		# Compare the same log ends and a point on the bark in both textures.
		var aligned := true
		var facade_image: Image = facade.texture.get_image()
		var room_image: Image = cutaway.texture.get_image()
		for pixel: Vector2i in [Vector2i(136, 468), Vector2i(202, 478), Vector2i(134, 511), Vector2i(132, 459)]:
			var on_facade := facade.to_global(Vector2(pixel) + Vector2(-70, 25.5))
			var in_room: Vector2 = cutaway.to_global(Vector2(pixel) + cutaway.offset)
			aligned = aligned and on_facade.distance_to(in_room) < 0.1
			var outside_color := facade_image.get_pixelv(pixel + Vector2i(-70, 26))
			var inside_color := room_image.get_pixelv(pixel)
			# The roof casts a shadow on the exposed bark.
			aligned = aligned and outside_color.a > 0.99 and inside_color.a > 0.99
			aligned = aligned and absf(outside_color.r - inside_color.r) < 0.12
			aligned = aligned and absf(outside_color.g - inside_color.g) < 0.12
			aligned = aligned and absf(outside_color.b - inside_color.b) < 0.12
		_check(aligned, "shed06: the log stack keeps its position and direction under the roof")
	if label == "weaver":
		_check([&"Awning", &"Loom", &"Stool", &"RackBack", &"RackFront", &"Flax"].all(func(title: StringName):
			var prop := store.get_node(NodePath(title)) as StaticBody2D
			return prop.is_visible_in_tree() and not layout.roof.has(prop)),
			"weaver: the awning and outdoor equipment remain separate from the fading roof")
	if label == "smithy":
		_check(layout.outline.size() == 6 and layout.outline.has(Vector2(-4, -47))
			and layout.outline.has(Vector2(-4, -23)) and not building.contains(layout.to_global(Vector2(25, -35))),
			"smithy: the back recess stays outside the room")
		_check([&"Anvil", &"QuenchTub"].all(func(title: StringName):
			var prop := store.get_parent().get_node(NodePath(title)) as StaticBody2D
			return (prop.is_visible_in_tree() and not building.contains(prop.global_position)
				and not building._can_stand(resident, prop.global_position, 1))),
			"smithy: the anvil and quench tub stay outside with their own collisions")
		_check(layout.roof.has(facade) and facade.has_node("ForgeEmbers") and facade.has_node("ChimneySmoke")
			and store.get_node("Apron").visible and is_zero_approx(interior.modulate.a),
			"smithy: the exterior effects belong to the fading facade and the paving stays outside")
	if label == "guard":
		_check(facade.polygon.has(Vector2(188, 478)) and facade.polygon.has(Vector2(1040, 478))
			and facade.polygon.has(Vector2(232, 225)) and facade.polygon.has(Vector2(998, 225))
			and facade.get_node("ChimneySmoke").position == Vector2(369, 215),
			"guard: the original roof overhangs, back corners and flue are intact")
		var walls: PackedVector2Array = cutaway.polygon
		var left := cutaway.to_global(walls[0] + cutaway.offset) as Vector2
		var right := cutaway.to_global(walls[5] + cutaway.offset) as Vector2
		_check(walls[0].x == walls[3].x and walls[1].x == walls[2].x
			and walls[4].x == walls[7].x and walls[5].x == walls[6].x
			and walls[0].y == walls[5].y and walls[3].y == walls[6].y
			and left.distance_to(facade.to_global(Vector2(205, 225))) < 0.1
			and right.distance_to(facade.to_global(Vector2(1017, 225))) < 0.1
			and absf(layout.to_global(layout.outline[0]).x - left.x) < 0.1
			and absf(layout.to_global(layout.outline[1]).x - right.x) < 0.1
			and absf(layout.to_global(layout.outline[2]).x - right.x) < 0.1
			and absf(layout.to_global(layout.outline[3]).x - left.x) < 0.1,
			"guard: the cutaway is rectangular and matches the facade wall axes")
		var floor := cutaway.get_node("Floor") as Polygon2D
		var threshold := store.get_node("ThresholdDepth/Threshold/Stonework") as Polygon2D
		_check(threshold.texture == facade.texture and threshold.global_transform.is_equal_approx(facade.global_transform)
			and threshold.polygon.has(Vector2(687, 626)) and threshold.polygon.has(Vector2(596, 626))
			and not layout.roof.has(threshold.get_parent()) and threshold.is_visible_in_tree(),
			"guard: both views share the original steps and jamb bases")
		var sills_aligned := true
		for i in [20, 32]:
			var center := (walls[i] + walls[i + 2]) * 0.5
			var window_x := 476.0 if i == 20 else 826.0
			sills_aligned = sills_aligned and walls[i].y >= 787 and walls[i + 2].y == 834
			sills_aligned = sills_aligned and absf(cutaway.to_global(center + cutaway.offset).x
				- facade.to_global(Vector2(window_x, 540)).x) < 0.1
		_check(sills_aligned, "guard: both window sills align with the facade in the low front wall")
		_check(cargo.has(Rect2(-107, -43, 16, 30)) and cargo.has(Rect2(-89, -41, 7, 26))
			and cargo.has(Rect2(-49, -47, 16, 24)) and cargo.has(Rect2(-29, -47, 16, 24))
			and cargo.has(Rect2(-72, -5, 16, 24)) and cargo.has(Rect2(-30, -5, 16, 24)),
			"guard: the west table and bench and both pairs of beds have matching footprints")
		_check(floor.show_behind_parent and floor.polygon.size() == 4 and floor.uv.size() == 4
			and floor.texture.resource_path.ends_with("/guard_post/floor.png"),
			"guard: one continuous floor under the furnishings")
		_check([Vector2(610, 580), Vector2(679, 580)].all(func(point: Vector2):
			return Geometry2D.is_point_in_polygon(floor.to_local(threshold.to_global(point)), floor.polygon)),
			"guard: floor overlaps the stone threshold across the entire doorway")
		var gallery := store.get_node("StoreGallery") as StaticBody2D
		var fence := store.get_node("YardWall") as StaticBody2D
		var west := store.get_node("ExteriorDepth/Exterior") as Polygon2D
		var east := store.get_node("SideNorthDepth/SideNorth") as Polygon2D
		var rack := store.get_node("WeaponRackDepth/WeaponRack") as Polygon2D
		var west_base: PackedVector2Array = gallery.get_node("Footprint").polygon
		var east_base: PackedVector2Array = fence.get_node("Footprint").polygon
		_check(west.polygon.has(Vector2(180, 823)) and west.polygon.has(Vector2(205, 478))
			and east.polygon.has(Vector2(1015, 530)) and east.polygon.has(Vector2(1046.5966, 675))
			and west.uv.is_empty() and east.uv.is_empty() and rack.global_transform.is_equal_approx(facade.global_transform)
			and west_base.has(Vector2(-118, 139)) and east_base.has(Vector2(119, 139)),
			"guard: the yard keeps its original gallery, angled fence, rack and collision outlines")
		_check(building.door_closed and not layout.door_shape.disabled and not layout.exterior_door.is_fully_open(),
			"guard: the guardhouse starts with closed leaves and a blocked entrance")
		_check(store.get_node("StoreGallery").visible and store.get_node("TrainingDummy").visible
			and store.get_node("YardWall").visible and store.get_node("YardDetails").visible,
			"guard: the training yard remains outside the cutaway")
	if tavern:
		_check(cargo.has(Rect2(75, 6, 10, 29)) and cargo.has(Rect2(39, 5.5, 13.5, 32.3))
			and building._can_stand(resident, layout.to_global(Vector2(32, -74)), 1),
			"tavern: the stairs face the shelf in the east wing and the hearth aisle is clear")
		var yard := store.get_node("YardTable") as StaticBody2D
		_check(not building.contains(yard.global_position) and not building._can_stand(resident, yard.global_position, 1),
			"tavern: the outdoor table remains a separate obstacle in the recess")
		_check(layout.roof.has(facade) and layout.roof.any(func(part: CanvasItem): return part.name == "EastWing")
			and layout.roof.all(func(part: CanvasItem): return is_equal_approx(part.modulate.a, 1.0))
			and is_zero_approx(interior.modulate.a), "tavern: both wings start covered")
	if label == "barn":
		var partition := layout.to_global(Vector2(-35, 0))
		_check(not building._can_stand(resident, partition, 1)
			and NavigationServer2D.map_get_closest_point(layout.map, partition).distance_to(partition) > 14.0
			and building._can_stand(resident, layout.to_global(Vector2(10, 0)), 1),
			"barn: the partition blocks the left bay and leaves the right aisle clear")
		_check(interior.get_child_count() == 2, "barn: the painted partition has no second wall drawn over it")
	if viewport != null:
		var origin := store.global_position - Vector2(160, 165 if tavern else 105)
		if label == "weaver":
			origin = store.global_position - Vector2(160, 90)
		if label.begins_with("shed"):
			origin = store.global_position - Vector2(80, 68)
			viewport.canvas_transform = Transform2D(0.0, Vector2(4, 4), 0.0, -origin * 4.0)
		else:
			viewport.canvas_transform = Transform2D(0.0, Vector2(2, 2), 0.0, -origin * 2.0)
		await _capture(label + "-facade")
	resident.global_position = approach
	resident.show()
	var reserved := building.request_shelter(resident)
	_check(reserved, label + ": a resident can reserve a place from outside")
	if not reserved:
		return
	_check(await _cross_through_jambs(building, resident, spec.door_half_width, true),
		label + ": a resident enters through the painted gate")
	if resident.interior_building != building:
		return
	if label.begins_with("shed"):
		_check(await _until(func(): return building.door_hp == building.max_door_hp(), 720),
			label + ": the resident reinforces the closed door")
		_check(await _until(func(): return resident.global_position.distance_to(building._rest.get(resident, Vector2.INF)) <= 2.0),
			label + ": the resident reaches a reserved spot clear of the doorway")
	_check(building.door_closed and not layout.door_shape.disabled and layout.door_visual.visible
		and is_zero_approx(layout.door_visual.modulate.a), label + ": the closed cutaway strip stays hidden behind the facade")
	var transitions: Array[Vector3] = []
	var record_fade := func(alpha: float) -> void:
		if alpha > 0.0 and alpha < 1.0:
			transitions.append(Vector3(facade.modulate.a, interior.modulate.a, layout.door_visual.modulate.a))
			if not layout.roof.all(func(part: CanvasItem): return is_equal_approx(part.modulate.a, alpha)):
				transitions.append(Vector3.ZERO)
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
			"%s: resident reaches %s past the obstacles" % [label, station])
	if tavern:
		_check(layout.roof.all(func(part: Node2D): return is_zero_approx(part.modulate.a))
			and store.get_node("YardTable").visible, "tavern: both roofs fade while the yard table stays visible")
	building.release_resident_work(resident)
	if viewport != null:
		await _capture(label + "-interior")
	building.request_resident_exit(resident)
	_check(await _cross_through_jambs(building, resident, spec.door_half_width, false),
		label + ": resident returns from the rear and exits through the painted gate")
	if label == "smithy":
		_check(building.door_closed and not layout.door_shape.disabled and layout.door_visual.visible,
			"smithy: the door closes again after the artisan exits")
	else:
		_check(not building.door_closed and layout.door_shape.disabled and not layout.door_visual.visible,
			label + ": the open cutaway shows a clear entrance")
	if viewport != null and label != "smithy":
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
	if viewport != null and label == "smithy":
		await _capture(label + "-open")
	attacker.queue_free()
	camera._set_zoom_level(camera.min_zoom)
	_check(await _until(func(): return is_equal_approx(layout.roof_alpha(), 1.0))
		and is_equal_approx(facade.modulate.a, 1.0) and is_zero_approx(interior.modulate.a),
		label + ": zooming out covers the building again")
	if tavern:
		_check(layout.roof.all(func(part: Node2D): return is_equal_approx(part.modulate.a, 1.0)),
			"tavern: both wings return to full opacity")


func _cross_through_jambs(building: InteractiveBuilding, resident: CharacterBody2D, half_width: float, entering: bool) -> bool:
	var layout := building.layout
	var crossed := false
	var max_side := 0.0
	for frame in range(420):
		# The east wing crosses the infinite sill line far from the actual door.
		if building._crossing_started and building._crossing == resident and absf(layout.depth(resident)) < 4.0:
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


func _until(condition: Callable, frames := 420) -> bool:
	for frame in range(frames):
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
