class_name BuildingInterior
extends Node2D

signal roof_alpha_changed(alpha: float)

const ACCESS_LAYER := 16
const WALL_WIDTH := 5.0
const DOOR_HALF_DEPTH := WALL_WIDTH / 2.0
const NAV_CLEARANCE := 14.0
const FURNITURE_CLEARANCE := Vector2(5.0, 8.0)
const PORTAL_OFFSET := 18.0
const EXTERIOR_OFFSET := 32.0
const ACTOR_FEET_Y := preload("res://scripts/peasant_visual.gd").FEET_Y

var outline: PackedVector2Array
var entrance: Vector2
var outward: Vector2
var across: Vector2
var half_width: float
var painted_half_width: float
var repair_points: PackedVector2Array
var rest_points: PackedVector2Array
var roof: Array[CanvasItem] = []
var threshold: StaticBody2D
var door_shape: CollisionShape2D
var door_visual: Polygon2D
var exterior_art: Node2D
var exterior_door: ChurchDoorVisual
var door_health_bar: Node2D
var door_health_ratio := 0.0
var _door_health_bar_enabled := true
var church_cutaway: ChurchCutaway
var map := RID()
var region := RID()
var _fade_interior_with_roof := false
var _interior_art: Node2D
var _painted_cutaway: CanvasItem
var _floor_obstacles: Array[Rect2] = []
var _navigation_obstacles: Array[Rect2] = []
var _floor_visual: Polygon2D
var _entrance_marker: Polygon2D
var _combat_fluid_decals: Node2D
var _airborne_effects: Node2D
var _roof_alpha := 1.0


func configure(body: StaticBody2D, door_hint: Vector2) -> bool:
	var shape := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var polygon := body.get_node_or_null("CollisionPolygon2D") as CollisionPolygon2D
	if polygon != null:
		outline = polygon.transform * polygon.polygon
	elif shape != null and shape.shape is RectangleShape2D:
		var size: Vector2 = shape.shape.size
		outline = shape.transform * _rectangle(Rect2(-size / 2.0, size))
	else:
		return false
	var edge := _choose_entrance(door_hint, body.get_meta(&"entrance_half_width", 28.0))
	if edge < 0:
		return false
	var inset := Geometry2D.offset_polygon(outline, -NAV_CLEARANCE)
	if inset.size() != 1:
		return false
	var floor: PackedVector2Array = inset[0]
	if not Geometry2D.is_point_in_polygon(entrance - outward * PORTAL_OFFSET, floor):
		return false
	_interior_art = Node2D.new()
	_interior_art.name = &"InteriorArt"
	add_child(_interior_art)
	church_cutaway = body.get_node_or_null("ChurchCutaway") as ChurchCutaway
	_painted_cutaway = church_cutaway
	if church_cutaway != null:
		_floor_obstacles = ChurchCutaway.FLOOR_OBSTACLES
	else:
		_painted_cutaway = body.get_node_or_null("InteriorCutaway") as CanvasItem
		if _painted_cutaway != null and _painted_cutaway.has_meta(&"floor_obstacles"):
			_floor_obstacles.assign(_painted_cutaway.get_meta(&"floor_obstacles"))
	painted_half_width = half_width
	if _painted_cutaway != null:
		painted_half_width = _painted_cutaway.get_meta(&"door_half_width", half_width)
	for obstacle in _floor_obstacles:
		_navigation_obstacles.append(obstacle.grow(10.0) if church_cutaway != null else
			obstacle.grow_individual(FURNITURE_CLEARANCE.x, FURNITURE_CLEARANCE.y,
				FURNITURE_CLEARANCE.x, FURNITURE_CLEARANCE.y))
	_build_walls(body, edge, floor)
	if polygon != null:
		polygon.disabled = true
	else:
		shape.disabled = true
	_create_navigation(floor)
	if _painted_cutaway != null:
		_painted_cutaway.reparent(_interior_art, false)
		_painted_cutaway.show()
	_create_presentation(body)
	repair_points = PackedVector2Array([
		_floor_point(entrance - outward * 22.0 - across * (half_width - 4.0), floor),
		_floor_point(entrance - outward * 22.0 + across * (half_width - 4.0), floor),
	])
	if _painted_cutaway != null:
		repair_points = _painted_cutaway.get_meta(&"repair_points", repair_points)
	rest_points = _rest_positions(floor, body.get_meta(&"shelter_door_clearance", 33.0))
	return true


func _choose_entrance(hint: Vector2, preferred_half_width: float) -> int:
	var best := INF
	var edge := -1
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var length := a.distance_to(b)
		if length < 38.0:
			continue
		var tangent := a.direction_to(b)
		var width := minf(preferred_half_width, (length - 12.0) * 0.5)
		var at := a + tangent * clampf((hint - a).dot(tangent), width + 6.0, length - width - 6.0)
		var distance := at.distance_squared_to(hint)
		if distance < best:
			best = distance
			edge = i
			entrance = at
			across = tangent
			half_width = width
	if edge != -1:
		outward = across.orthogonal()
		if Geometry2D.is_point_in_polygon(entrance + outward * 2.0, outline):
			outward = -outward
	return edge


func _build_walls(body: StaticBody2D, edge: int, floor: PackedVector2Array) -> void:
	var draw_segments: bool = _painted_cutaway == null and not (
		body.get_meta(&"inset_interior_walls", false) and _create_inset_wall())
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if i == edge:
			_wall(body, a, entrance - across * half_width, draw_segments)
			_wall(body, entrance + across * half_width, b, draw_segments)
		else:
			_wall(body, a, b, draw_segments)
	_add_partition(body, floor)
	for bounds in _floor_obstacles:
		var shape := RectangleShape2D.new()
		shape.size = bounds.size
		var collider := CollisionShape2D.new()
		collider.shape = shape
		collider.position = bounds.get_center()
		body.add_child(collider)
	threshold = StaticBody2D.new()
	threshold.name = "EntranceAccess"
	threshold.collision_layer = ACCESS_LAYER
	threshold.collision_mask = 0
	add_child(threshold)
	var a := entrance - across * half_width
	var b := entrance + across * half_width
	# Keep the blocking slab on the exterior side. A body entirely past the
	# footprint edge is already clear to close the door behind it.
	_add_shape(threshold, a, b).position += outward * DOOR_HALF_DEPTH
	var door := StaticBody2D.new()
	door.name = "Door"
	door.collision_mask = 0
	add_child(door)
	door_shape = _add_shape(door, a, b)
	door_shape.position += outward * DOOR_HALF_DEPTH
	door_shape.disabled = true
	door_visual = _segment(a, b, Color("69492f"), WALL_WIDTH + 2.0)
	door_visual.z_index = 4
	if church_cutaway != null:
		# Project a narrow band of the original wooden leaves into the cutaway.
		door_visual.uv = _rectangle(Rect2(4.0, 46.0, 104.0, 21.0))
		door_visual.texture = ChurchCutaway.DOOR_WOOD
		door_visual.color = Color.WHITE
	elif _painted_cutaway != null:
		# The original physical slab stays available to the passage controller.
		# Its painted counterpart spans only the opening between the jambs.
		var side := across * painted_half_width
		var strip := outward * 1.5
		var center: Vector2 = entrance + _painted_cutaway.get_meta(&"door_visual_offset", Vector2.ZERO)
		door_visual.polygon = PackedVector2Array([center - side - strip, center + side - strip,
			center + side + strip, center - side + strip])
		door_visual.uv = _rectangle(Rect2(4.0, 46.0, 104.0, 21.0))
		door_visual.texture = ChurchCutaway.DOOR_WOOD
		door_visual.color = Color("a8957d")
	door_visual.hide()


func _add_partition(body: StaticBody2D, floor: PackedVector2Array) -> void:
	if outline.size() != 4:
		return
	# Work in doorway coordinates so a rotated footprint keeps the partition
	# across the room, clear of the entrance and both work positions.
	var min_side := INF
	var max_side := -INF
	var depth := 0.0
	for point in outline:
		var relative := point - entrance
		min_side = minf(min_side, relative.dot(across))
		max_side = maxf(max_side, relative.dot(across))
		depth = maxf(depth, relative.dot(-outward))
	if max_side - min_side < 105.0 or depth < 88.0:
		return
	var middle := entrance - outward * depth * 0.5
	var wall_side := min_side if -min_side > max_side else max_side
	var start := middle + across * wall_side
	var end := middle + across * ((min_side + max_side) * 0.5 + signf(wall_side) * 8.0)
	var along := start.direction_to(end)
	var padding := along.orthogonal() * (NAV_CLEARANCE + WALL_WIDTH / 2.0)
	var near_end := start - along * NAV_CLEARANCE
	var far_end := end + along * NAV_CLEARANCE
	var barrier := PackedVector2Array([near_end - padding, far_end - padding, far_end + padding, near_end + padding])
	var rooms := Geometry2D.clip_polygons(floor, barrier)
	if rooms.size() == 1 and rooms[0].size() >= 4:
		floor.clear()
		floor.append_array(rooms[0])
		_wall(body, start, end, _painted_cutaway == null)


func _create_inset_wall() -> bool:
	var interior := Geometry2D.offset_polygon(outline, -WALL_WIDTH, Geometry2D.JOIN_MITER)
	if interior.size() != 1:
		return false
	# Open the inset at the doorway so the difference produces one joined wall.
	var side := across * half_width
	var outside := entrance + outward * WALL_WIDTH
	var inside := entrance - outward * (WALL_WIDTH * 2.0)
	var doorway := PackedVector2Array([outside - side, outside + side, inside + side, inside - side])
	var opening := Geometry2D.merge_polygons(interior[0], doorway)
	if opening.size() != 1:
		return false
	var walls := Geometry2D.clip_polygons(outline, opening[0])
	if walls.size() != 1:
		return false
	var surface := _surface(walls[0], Color("484037"))
	surface.z_index = 1
	surface.antialiased = true
	surface.reparent(_interior_art, false)
	return true


func _wall(body: StaticBody2D, a: Vector2, b: Vector2, draw_segment: bool = true) -> void:
	if a.distance_to(b) < 0.1:
		return
	_add_shape(body, a, b)
	if not draw_segment:
		return
	var surface := _segment(a, b, Color("484037"), WALL_WIDTH)
	surface.z_index = 1
	surface.reparent(_interior_art, false)


func _add_shape(body: StaticBody2D, a: Vector2, b: Vector2) -> CollisionShape2D:
	var collider := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(a.distance_to(b), WALL_WIDTH)
	collider.shape = rectangle
	collider.position = (a + b) / 2.0
	collider.rotation = (b - a).angle()
	body.add_child(collider)
	return collider


func _segment(a: Vector2, b: Vector2, color: Color, width: float) -> Polygon2D:
	var side := a.direction_to(b).orthogonal() * width / 2.0
	return _surface(PackedVector2Array([a - side, b - side, b + side, a + side]), color)


func _surface(points: PackedVector2Array, color: Color) -> Polygon2D:
	var surface := Polygon2D.new()
	surface.polygon = points
	surface.color = color
	add_child(surface)
	return surface


func _create_presentation(body: StaticBody2D) -> void:
	var footprint := body.get_node_or_null("Footprint") as Polygon2D
	exterior_art = body.get_node_or_null("Exterior") as Node2D
	exterior_door = body.get_node_or_null("Exterior/DoorPanel") as ChurchDoorVisual
	_fade_interior_with_roof = body.get_meta(&"fade_interior_with_roof", false)
	if _fade_interior_with_roof:
		door_visual.z_index = 5
		_interior_art.modulate.a = 0.0
		if exterior_door != null or _painted_cutaway != null:
			door_visual.modulate.a = 0.0
	_floor_visual = _surface(outline, Color("85705a"))
	_floor_visual.reparent(_interior_art, false)
	if _painted_cutaway != null:
		_floor_visual.hide()
	for child in body.get_children():
		if child is Polygon2D or child is Sprite2D or child is Line2D or child is Label:
			child.z_index = 5
			roof.append(child)
	if church_cutaway != null:
		# Both presentations use the same masonry below the wing roofs.
		church_cutaway.preserve_wing_facades(body, roof)
	if footprint != null:
		footprint.z_index = 4
	# The painted facade shows the entrance while the exterior is visible.
	var step := entrance + outward * 6.0
	_entrance_marker = _segment(step - across * half_width, step + across * half_width, Color("b8a17e"), 4.0)
	_entrance_marker.z_index = 3
	_entrance_marker.visible = _painted_cutaway == null
	if exterior_art != null:
		_entrance_marker.modulate.a = 0.0
	door_health_bar = Node2D.new()
	door_health_bar.name = "DoorHealth"
	door_health_bar.z_index = 6
	door_health_bar.hide()
	add_child(door_health_bar)
	door_health_bar.global_position = to_global(step) + Vector2(0.0, -10.0)
	door_health_bar.global_rotation = 0.0
	door_health_bar.draw.connect(_draw_door_health_bar)


func sort_exterior(body: StaticBody2D, mission: Node2D) -> void:
	# Keep each piece with its building while letting it sort with residents and zombies.
	var ancestor: Node2D = body
	while ancestor != mission:
		ancestor.y_sort_enabled = true
		ancestor = ancestor.get_parent() as Node2D
	var front_y := -INF
	for vertex in outline:
		front_y = maxf(front_y, body.to_global(vertex).y)
	var facade := _exterior_pivot(body, &"FacadeDepth", front_y)
	for part in roof:
		if part.visible and not part.has_meta(&"ground_anchor"):
			part.z_index = 0
			part.reparent(facade)
	for part: Node2D in body.find_children("*", "Node2D", true, false):
		if not part.has_meta(&"ground_anchor"):
			continue
		var anchor: Vector2 = part.get_meta(&"ground_anchor")
		var parent := part.get_parent() as Node2D
		var world_y := parent.to_global(anchor).y
		var pivot := _exterior_pivot(body, StringName(str(part.name) + "Depth"), world_y)
		part.z_index = 0
		part.reparent(pivot)
	door_visual.z_index = 0
	door_visual.reparent(_exterior_pivot(body, &"DoorDepth", to_global(entrance).y))
	_entrance_marker.z_index = 0


func _exterior_pivot(body: Node2D, title: StringName, ground_y: float) -> Node2D:
	var pivot := Node2D.new()
	pivot.name = title
	pivot.z_index = 1
	body.add_child(pivot, true)
	pivot.global_position = Vector2(body.global_position.x, ground_y - ACTOR_FEET_Y)
	return pivot


func set_roof_alpha(alpha: float) -> void:
	_roof_alpha = alpha
	for part in roof:
		part.modulate.a = alpha
	if exterior_art != null:
		_entrance_marker.modulate.a = 1.0 - alpha
	if _fade_interior_with_roof:
		_interior_art.modulate.a = 1.0 - alpha
		if exterior_door != null or _painted_cutaway != null:
			door_visual.modulate.a = _interior_art.modulate.a
	if _airborne_effects != null:
		_airborne_effects.modulate.a = 1.0 - alpha
	roof_alpha_changed.emit(alpha)


func roof_alpha() -> float:
	return _roof_alpha


func airborne_effect_layer() -> Node2D:
	if _airborne_effects == null:
		_airborne_effects = Node2D.new()
		_airborne_effects.name = &"InteriorAirborneEffects"
		_airborne_effects.modulate.a = 1.0 - _roof_alpha
		add_child(_airborne_effects)
	return _airborne_effects


func combat_fluid_layer() -> Node2D:
	if _combat_fluid_decals == null:
		_combat_fluid_decals = Node2D.new()
		_combat_fluid_decals.name = &"CombatFluidDecals"
		_floor_visual.clip_children = CanvasItem.CLIP_CHILDREN_ONLY if _painted_cutaway != null else CanvasItem.CLIP_CHILDREN_AND_DRAW
		_floor_visual.add_child(_combat_fluid_decals)
		_floor_visual.show()
	return _combat_fluid_decals


func set_door_health(current: float, maximum: float) -> void:
	door_health_ratio = clampf(current / maxf(maximum, 0.01), 0.0, 1.0)
	_refresh_door_health_bar()


func set_door_health_bar_visible(enabled: bool) -> void:
	_door_health_bar_enabled = enabled
	_refresh_door_health_bar()


func _refresh_door_health_bar() -> void:
	door_health_bar.visible = _door_health_bar_enabled and door_health_ratio > 0.0
	if door_health_bar.visible:
		door_health_bar.queue_redraw()


func _draw_door_health_bar() -> void:
	door_health_bar.draw_rect(Rect2(-15.0, -2.0, 30.0, 4.0), Color("221c17"))
	door_health_bar.draw_rect(Rect2(-14.0, -1.0, 28.0 * door_health_ratio, 2.0), Color("d4ac66"))


func _create_navigation(floor: PackedVector2Array) -> void:
	map = NavigationServer2D.map_create()
	NavigationServer2D.map_set_active(map, true)
	region = NavigationServer2D.region_create()
	var nav := NavigationPolygon.new()
	if not _navigation_obstacles.is_empty():
		# The shell is already inset. Expand the visible interior obstructions.
		var source := NavigationMeshSourceGeometryData2D.new()
		source.add_traversable_outline(floor)
		for bounds in _navigation_obstacles:
			source.add_obstruction_outline(_rectangle(bounds))
		nav.agent_radius = 0.0
		NavigationServer2D.bake_from_source_geometry_data(nav, source)
	else:
		nav.vertices = floor
		var indices := Geometry2D.triangulate_polygon(floor)
		for i in range(0, indices.size(), 3):
			nav.add_polygon(PackedInt32Array([indices[i], indices[i + 1], indices[i + 2]]))
	NavigationServer2D.region_set_navigation_polygon(region, nav)
	NavigationServer2D.region_set_transform(region, global_transform)
	NavigationServer2D.region_set_map(region, map)


func _floor_point(point: Vector2, floor: PackedVector2Array) -> Vector2:
	if Geometry2D.is_point_in_polygon(point, floor):
		return point
	var nearest := floor[0]
	for i in floor.size():
		var candidate := Geometry2D.get_closest_point_to_segment(point, floor[i], floor[(i + 1) % floor.size()])
		if candidate.distance_squared_to(point) < nearest.distance_squared_to(point):
			nearest = candidate
	return nearest


func _rest_positions(floor: PackedVector2Array, door_clearance: float) -> PackedVector2Array:
	# Small rooms can have a shorter authored setback than the usual 33 units.
	var minimum_depth := minf(33.0, door_clearance)
	var bounds := Rect2(floor[0], Vector2.ZERO)
	for point in floor:
		bounds = bounds.expand(point)
	var candidates: Array[Vector2] = []
	var furnished_cottage := _painted_cutaway != null and church_cutaway == null and not _navigation_obstacles.is_empty()
	var spacing := 2 if furnished_cottage else 18
	for y in range(ceili(bounds.position.y + 1), floori(bounds.end.y), spacing):
		for x in range(ceili(bounds.position.x + 1), floori(bounds.end.x), spacing):
			var point := Vector2(x, y)
			if church_cutaway != null and not church_cutaway.permits_rest_at(point):
				continue
			if furnished_cottage and _navigation_obstacles.any(func(obstacle: Rect2): return obstacle.has_point(point)):
				continue
			if point.distance_to(entrance) > minimum_depth and Geometry2D.is_point_in_polygon(point, floor):
				candidates.append(point)
	candidates.sort_custom(func(a: Vector2, b: Vector2): return a.distance_squared_to(entrance) > b.distance_squared_to(entrance))
	if candidates.is_empty():
		candidates.append(entrance - outward * PORTAL_OFFSET)
	return PackedVector2Array(candidates)


func exterior(offset: float = EXTERIOR_OFFSET, side: float = 0.0) -> Vector2:
	return to_global(entrance + outward * offset + across * side)


func interior(side: float = 0.0, depth: float = PORTAL_OFFSET) -> Vector2:
	return to_global(entrance - outward * depth + across * side)


func depth(actor: CharacterBody2D) -> float:
	return depth_at(actor.global_position)


func depth_at(point: Vector2) -> float:
	return (to_local(point) - entrance).dot(outward)


func clearance(actor: CharacterBody2D) -> float:
	return _body_extent(actor, outward) + WALL_WIDTH


func entry_clearance(actor: CharacterBody2D) -> float:
	return _body_extent(actor, outward) + 0.1


func side_clearance(actor: CharacterBody2D) -> float:
	return _body_extent(actor, across)


func _body_extent(actor: CharacterBody2D, axis: Vector2) -> float:
	var shape: RectangleShape2D = actor.get_node("CollisionShape2D").shape
	var direction := (to_global(axis) - global_position).normalized()
	return (absf(direction.x) * shape.size.x + absf(direction.y) * shape.size.y) * 0.5


func set_blocked(blocked: bool, intact: bool) -> void:
	door_shape.disabled = not blocked
	door_visual.visible = blocked
	if exterior_door != null:
		exterior_door.update_door(blocked, intact)


func _exit_tree() -> void:
	if region.is_valid():
		NavigationServer2D.free_rid(region)
	if map.is_valid():
		NavigationServer2D.free_rid(map)


static func _rectangle(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])
