extends Polygon2D

const SURFACE := preload("res://scripts/mission_terrain_surface.gdshader")
const WIND := preload("res://scripts/mission_terrain_wind.gdshader")
const BOUNDARY_FOG := preload("res://scripts/mission_boundary_fog.gdshader")
const WEATHER_PROP := preload("res://scripts/mission_weather_prop.gdshader")
const TERRAIN_DISTANCE := preload("res://scripts/mission_terrain_distance.gd")
const WEATHER_VISUAL := preload("res://scripts/mission_weather_visual.gd")
const VILLAGE_LIFE := preload("res://scripts/mission_village_life.gd")
const FIELD_CROPS := preload("res://scripts/mission_field_crops.gd")
const MEADOW := preload("res://assets/maps/mission_01/meadow.png")
const DIRT := preload("res://assets/maps/mission_01/dirt.png")
const ROAD_ARTWORK := preload("res://assets/maps/mission_01/road_artwork.png")
const WATER := preload("res://assets/maps/mission_01/river.png")
const TIMBER := preload("res://assets/maps/mission_01/timber.png")
const GRASS := preload("res://assets/maps/mission_01/grass_tuft.png")
const TREES := preload("res://assets/maps/mission_01/trees.png")
const GROUND_DETAILS := preload("res://assets/maps/mission_01/ground_details.png")
const MEADOW_DETAILS := preload("res://assets/maps/mission_01/meadow_details.png")
const BOUNDARY_FOG_WIDTH := 156.0
const MEADOW_TILE_SIZE := Vector2(222, 222)
const ROAD_TILE_SIZE := Vector2(185, 185)

enum Kind { MEADOW, ROAD, FIELD, WATER, DECK, BANK, RAIL, ROAD_ARTWORK }
enum Detail { STONE, BUSH, PUDDLE, THICKET, WILD_GROWTH, GROUND_SCATTER }
const TREE_REGIONS := [
	Rect2(155, 157, 373, 355), Rect2(705, 60, 391, 465),
	Rect2(109, 731, 468, 398), Rect2(696, 703, 447, 426),
]
const TRUNK_ORIGINS := [
	Vector2(186, 339), Vector2(200, 449), Vector2(224, 382), Vector2(217, 410),
]
const TREE_ORDER := [0, 2, 1, 0, 2, 3, 0, 1, 2, 0, 1]
const GRASS_ROOT := Vector2(137, 278)
const DETAIL_REGIONS := [
	[Rect2(86, 134, 275, 185), Rect2(528, 174, 195, 122), Rect2(892, 158, 284, 152)],
	[Rect2(52, 502, 333, 236), Rect2(462, 528, 338, 198), Rect2(910, 525, 266, 200)],
	[Rect2(56, 954, 334, 192), Rect2(475, 996, 309, 124), Rect2(891, 971, 288, 156)],
	[Rect2(17, 75, 382, 317), Rect2(432, 88, 384, 283), Rect2(836, 86, 404, 289)],
	[Rect2(34, 479, 350, 306), Rect2(436, 494, 376, 282), Rect2(848, 497, 380, 278)],
	[Rect2(45, 932, 312, 203), Rect2(444, 934, 347, 196), Rect2(863, 936, 357, 199)],
]
const DETAIL_NAMES := ["Stone", "Bush", "Puddle", "Thicket", "WildGrowth", "GroundScatter"]
const DETAIL_WIDTHS := [
	Vector2(16, 39), Vector2(34, 60), Vector2(31, 60),
	Vector2(50, 81), Vector2(23, 48), Vector2(26, 48),
]
const PUDDLE_CLEARINGS := [
	Vector2(260, 320), Vector2(854, 245), Vector2(2545, 330), Vector2(2360, 126),
	Vector2(1370, 1120), Vector2(1690, 1030), Vector2(2250, 761), Vector2(2930, 905),
	Vector2(520, 1490), Vector2(2070, 1650), Vector2(2505, 1860),
]
const MEADOW_PATCHES := [
	# Clearings along the western edge and around the cottages.
	Vector2(152, 620), Vector2(243, 815), Vector2(100, 827), Vector2(402, 420), Vector2(710, 471),
	Vector2(914, 341), Vector2(1210, 478), Vector2(1140, 626), Vector2(565, 670),
	Vector2(637, 851), Vector2(1055, 789), Vector2(1233, 958), Vector2(1330, 1110),
	# Yards and open ground between the square, the smithy and the river.
	Vector2(1577, 685), Vector2(1650, 768), Vector2(1900, 592), Vector2(2085, 686),
	Vector2(2435, 701), Vector2(2525, 426), Vector2(1935, 982), Vector2(2162, 986), Vector2(2480, 1114),
	Vector2(2847, 689), Vector2(2905, 1011), Vector2(2865, 1293),
	# Margins of the fields and the larger southern meadows.
	Vector2(618, 1156), Vector2(485, 1470), Vector2(641, 1665), Vector2(737, 1530),
	Vector2(1442, 1330), Vector2(1517, 1660), Vector2(1660, 1526), Vector2(1900, 1650),
	Vector2(2050, 1465), Vector2(2490, 1491), Vector2(2525, 1681), Vector2(1350, 1848),
	Vector2(1593, 1873), Vector2(2135, 1868), Vector2(2274, 1588),
]

var _water: ShaderMaterial
var _grass_wind: ShaderMaterial
var _tree_wind: ShaderMaterial
var _bush_wind: ShaderMaterial
var _wheat_wind: ShaderMaterial
var _boundary_fog: ShaderMaterial
var _edge_fade: GradientTexture2D
var _tree_shadow: GradientTexture2D
var _blocked_ground: Array[Dictionary] = []
var _decoration_clearances: Array[Dictionary] = []
var _non_meadow_surfaces: Array[Dictionary] = []
var _motion_time := 0.0
var _vegetation_wind: Array[ShaderMaterial] = []
var _weather_materials: Array[ShaderMaterial] = []
var _puddle_weather: ShaderMaterial
var _stone_weather: ShaderMaterial
var _rain := -1.0
var _wetness := -1.0

@onready var _tree_canopies: Node2D = $"../TreeCanopies"


var _audio_dirt: Array[Dictionary] = []
var _audio_river := PackedVector2Array()
var _audio_bridge := PackedVector2Array()


func _ready() -> void:
	# The serialized texture is a terrain snapshot for the editor.
	texture = null
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material = _surface(Kind.MEADOW, MEADOW, MEADOW_TILE_SIZE)
	_puddle_weather = _weather_prop(2)
	_stone_weather = _weather_prop(0)
	_edge_fade = GradientTexture2D.new()
	_edge_fade.gradient = Gradient.new()
	_edge_fade.gradient.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	_edge_fade.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.WHITE, Color.TRANSPARENT])
	_edge_fade.fill_to = Vector2(0, 1)

	var map := get_parent()
	var roads := map.get_node("Roads") as Node2D
	var region := map.get_node("NavigationRegion2D") as Node2D
	var environment := map.get_node("Environment") as Node2D
	var map_size: Vector2 = map.get_meta("map_size")
	var map_bounds := Rect2(to_local(map.to_global(Vector2.ZERO)), map_size)
	var guard_surface := region.get_node_or_null("Buildings/Public/GuardPost/YardSurface") as Sprite2D
	_add_roads(roads, environment.get_node("WorkYard"), map_bounds, guard_surface)
	_add_fields(environment)
	var water_outline := _add_river(roads, region.get_node("River"), map_bounds)
	var decals := Node2D.new()
	decals.name = &"CombatFluidDecals"
	add_child(decals)
	_non_meadow_surfaces.assign(_blocked_ground)
	_non_meadow_surfaces.append_array(_decoration_clearances)
	_add_vegetation(region, map_bounds, water_outline, roads, environment)
	_add_boundary_fog(map_bounds)


func is_combat_fluid_meadow(world_point: Vector2) -> bool:
	var point := to_local(world_point)
	for surface in _non_meadow_surfaces:
		if surface.bounds.has_point(point) and Geometry2D.is_point_in_polygon(point, surface.points):
			return false
	return true


func audio_surface(world_point: Vector2) -> StringName:
	var point := to_local(world_point)
	if Geometry2D.is_point_in_polygon(point, _audio_bridge):
		return &"wood"
	if Geometry2D.is_point_in_polygon(point, _audio_river):
		return &"water"
	for surface in _audio_dirt:
		if surface.bounds.has_point(point) and Geometry2D.is_point_in_polygon(point, surface.points):
			return &"dirt"
	return &"grass"


func audio_river_geometry() -> PackedVector2Array:
	return global_transform * _audio_river


func _add_audio_dirt(points: PackedVector2Array) -> void:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	_audio_dirt.append({"bounds": bounds, "points": points})


func _process(delta: float) -> void:
	_motion_time += delta
	_water.set_shader_parameter("motion_time", _motion_time)
	for wind in _vegetation_wind:
		wind.set_shader_parameter("motion_time", _motion_time)
	_boundary_fog.set_shader_parameter("motion_time", _motion_time)


func set_atmosphere_wind(direction: Vector2, strength: float) -> void:
	for wind in _vegetation_wind:
		wind.set_shader_parameter("wind_direction", direction)
		wind.set_shader_parameter("wind_strength", strength)


func set_surface_weather(clock: float, rain: float, wetness: float) -> void:
	var new_rain := not is_equal_approx(rain, _rain)
	var new_wetness := not is_equal_approx(wetness, _wetness)
	if not new_rain and not new_wetness and rain <= 0.005:
		return
	for surface in _weather_materials:
		if new_rain:
			surface.set_shader_parameter("weather_rain", rain)
		if new_wetness:
			surface.set_shader_parameter("weather_wetness", wetness)
		if rain > 0.005:
			surface.set_shader_parameter("weather_time", clock)
	_rain = rain
	_wetness = wetness


func _weather_prop(kind: int) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = WEATHER_PROP
	result.set_shader_parameter("surface_kind", kind)
	_weather_materials.append(result)
	return result


func forest_centers() -> PackedVector2Array:
	var clusters: Dictionary = {}
	for tree: Node2D in get_parent().get_node("NavigationRegion2D/Trees").get_children():
		var label := String(tree.name)
		if not label.begins_with("Grove") or not label.contains("Tree"):
			continue
		var key := label.get_slice("Tree", 0)
		var positions: Array = clusters.get(key, [])
		positions.append(tree.global_position)
		clusters[key] = positions
	var centers := PackedVector2Array()
	for positions: Array in clusters.values():
		var center := Vector2.ZERO
		for point: Vector2 in positions:
			center += point
		centers.append(center / positions.size())
	return centers


func _add_boundary_fog(bounds: Rect2) -> void:
	var fog_width := minf(BOUNDARY_FOG_WIDTH, minf(bounds.size.x, bounds.size.y) * 0.25)
	var inner := bounds.grow(-fog_width)
	_boundary_fog = ShaderMaterial.new()
	_boundary_fog.shader = BOUNDARY_FOG
	_boundary_fog.set_shader_parameter("map_start", bounds.position)
	_boundary_fog.set_shader_parameter("map_end", bounds.end)
	_boundary_fog.set_shader_parameter("fog_width", fog_width)

	var fog := Polygon2D.new()
	fog.name = &"BoundaryFog"
	fog.z_as_relative = false
	fog.z_index = 8
	fog.material = _boundary_fog
	# Join the four sides in one mesh so the fog does not overlap at corners.
	fog.polygon = PackedVector2Array([
		bounds.position, Vector2(bounds.end.x, bounds.position.y),
		bounds.end, Vector2(bounds.position.x, bounds.end.y),
		inner.position, Vector2(inner.end.x, inner.position.y),
		inner.end, Vector2(inner.position.x, inner.end.y),
	])
	fog.polygons = [
		PackedInt32Array([0, 1, 5, 4]), PackedInt32Array([1, 2, 6, 5]),
		PackedInt32Array([2, 3, 7, 6]), PackedInt32Array([3, 0, 4, 7]),
	]
	add_child(fog)


func _surface(kind: Kind, detail: Texture2D, tile_size: Vector2) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = SURFACE
	result.set_shader_parameter("surface_kind", kind)
	result.set_shader_parameter("surface_texture", detail)
	result.set_shader_parameter("tile_size", tile_size)
	_weather_materials.append(result)
	return result


func _outline(source: Polygon2D, world_adjustment := Transform2D.IDENTITY) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in source.polygon:
		points.append(to_local(world_adjustment * source.to_global(point + source.offset)))
	return points


func _fill(title: StringName, points: PackedVector2Array, surface: ShaderMaterial) -> void:
	var fill := Polygon2D.new()
	fill.name = title
	fill.polygon = points
	fill.antialiased = true
	fill.material = surface
	add_child(fill)


func _fill_mask(title: StringName, mask: Dictionary, map_bounds: Rect2, surface: ShaderMaterial) -> void:
	_set_edge_map(surface, mask)
	var bounds := map_bounds.intersection(mask.bounds)
	_fill(title, PackedVector2Array([
		bounds.position, Vector2(bounds.end.x, bounds.position.y),
		bounds.end, Vector2(bounds.position.x, bounds.end.y),
	]), surface)


func _set_edge_map(surface: ShaderMaterial, mask: Dictionary) -> void:
	var bounds: Rect2 = mask.bounds
	surface.set_shader_parameter("edge_map", mask.texture)
	surface.set_shader_parameter("edge_origin", bounds.position)
	surface.set_shader_parameter("edge_size", bounds.size)
	surface.set_shader_parameter("edge_texel_size", TERRAIN_DISTANCE.TEXEL_SIZE)


func _feather(points: PackedVector2Array, surface: ShaderMaterial, width: float) -> void:
	var edge := Line2D.new()
	edge.points = points
	edge.closed = true
	edge.width = width
	edge.joint_mode = Line2D.LINE_JOINT_ROUND
	edge.texture = _edge_fade
	edge.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	edge.material = surface
	add_child(edge)


func _exclude(points: PackedVector2Array, preserve_decoration_layout := false) -> void:
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	var exclusions := _decoration_clearances if preserve_decoration_layout else _blocked_ground
	exclusions.append({"bounds": bounds, "points": points})


func _add_roads(roads: Node2D, yard: Polygon2D, map_bounds: Rect2, guard_surface: Sprite2D) -> void:
	var dirt := _surface(Kind.ROAD, DIRT, ROAD_TILE_SIZE)
	var yard_outline := _outline(yard)
	var contours: Array[PackedVector2Array] = [yard_outline]
	_exclude(yard_outline)
	_add_audio_dirt(yard_outline)
	yard.hide()

	for road in roads.get_children():
		if not road is Polygon2D or road.name in [&"RiverBanks", &"RiverWater"]:
			continue
		var points := _outline(road)
		_exclude(points, road.get_meta(&"preserve_decoration_layout", false))
		var contour := _extend_to_map_edge(points, map_bounds, Vector2.AXIS_X, 0.1)
		contours.append(contour)
		_add_audio_dirt(contour)
	var mask := TERRAIN_DISTANCE.build(contours)
	if guard_surface != null:
		var rect := guard_surface.get_rect()
		var origin := to_local(guard_surface.to_global(rect.position))
		var size := to_local(guard_surface.to_global(rect.end)) - origin
		dirt.set_shader_parameter("local_soil_texture", guard_surface.texture)
		dirt.set_shader_parameter("local_soil_bounds", Vector4(
			origin.x, origin.y, size.x, size.y))
	_fill_mask(&"RoadSurface", mask, map_bounds, dirt)
	# This map-aligned painting replaces the road finish below the live scenery.
	var artwork := Sprite2D.new()
	artwork.name = &"RoadArtwork"
	artwork.centered = false
	artwork.position = map_bounds.position
	artwork.scale = map_bounds.size / ROAD_ARTWORK.get_size()
	artwork.texture = ROAD_ARTWORK
	var artwork_material := _surface(Kind.ROAD_ARTWORK, DIRT, ROAD_TILE_SIZE)
	artwork_material.set_shader_parameter("meadow_texture", MEADOW)
	artwork_material.set_shader_parameter("meadow_tile_size", MEADOW_TILE_SIZE)
	artwork.material = artwork_material
	add_child(artwork)
	# The approved carpenter layout replaces the old painted workshop approach.
	# Draw only this fitted contour above the legacy road artwork, using the same
	# world-aligned dirt texture and feathering as the rest of the map.
	var carpenter_contours: Array[PackedVector2Array] = []
	for node_name in [&"CarpenterYardGround", &"WorkshopPath0"]:
		var polygon := roads.get_node_or_null(NodePath(node_name)) as Polygon2D
		if polygon != null and roads.has_node("CarpenterYardGround"):
			carpenter_contours.append(_outline(polygon))
	if not carpenter_contours.is_empty():
		var carpenter_dirt := _surface(Kind.ROAD, DIRT, ROAD_TILE_SIZE)
		# Match the neighbouring baked road finish without changing the shared texture.
		carpenter_dirt.set_shader_parameter("road_tint", Vector3(0.95, 0.91, 0.80))
		_fill_mask(&"CarpenterGround", TERRAIN_DISTANCE.build(carpenter_contours), map_bounds, carpenter_dirt)
	# Keep the original painted footpath. The new dirt only covers the work yard.
	var weaver_yard := roads.get_node_or_null("WeaverYardGround") as Polygon2D
	if weaver_yard != null:
		# The work yard has finer grit than the main cart roads.
		var weaver_dirt := _surface(Kind.ROAD, DIRT, ROAD_TILE_SIZE * 0.72)
		weaver_dirt.set_shader_parameter("road_tint", Vector3(0.91, 0.87, 0.78))
		_fill_mask(&"WeaverGround", TERRAIN_DISTANCE.build([_outline(weaver_yard)]), map_bounds, weaver_dirt)
	var storage_approach := roads.get_node_or_null("StorageApproachGround") as Polygon2D
	if storage_approach != null:
		var storage_dirt := _surface(Kind.ROAD, DIRT, ROAD_TILE_SIZE * 0.82)
		storage_dirt.set_shader_parameter("road_tint", Vector3(0.91, 0.88, 0.81))
		_fill_mask(&"StorageGround", TERRAIN_DISTANCE.build([_outline(storage_approach)]), map_bounds, storage_dirt)


func _extend_to_map_edge(points: PackedVector2Array, bounds: Rect2, axis: int, tolerance: float) -> PackedVector2Array:
	# Continue contours past the camera limits so open roads and river ends don't fade into grass.
	var result := points.duplicate()
	for index in range(points.size()):
		var point := points[index]
		var near_edge := absf(point[axis] - bounds.position[axis]) <= tolerance
		var far_edge := absf(point[axis] - bounds.end[axis]) <= tolerance
		if not near_edge and not far_edge:
			continue
		var previous := points[posmod(index - 1, points.size())]
		var next := points[(index + 1) % points.size()]
		var direction := point - (previous if absf(point[axis] - previous[axis]) > tolerance else next)
		if absf(direction[axis]) > tolerance:
			result[index] += direction * (TERRAIN_DISTANCE.PADDING / absf(direction[axis]))
	return result


func _add_fields(environment: Node2D) -> void:
	# The shared wind deforms the tips of the wheat sprites in atlas pixels.
	_wheat_wind = _wind(18.0, 62.0)
	var crops := Node2D.new()
	crops.name = &"FieldCrops"
	crops.y_sort_enabled = true
	crops.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	get_parent().get_node("VillageLifeProps").add_child(crops)
	for plot in environment.get_children():
		if not plot.is_in_group("simulation_fields"):
			continue
		var furrows := _surface(Kind.FIELD, DIRT, Vector2(145, 145))
		var axis := Vector2.RIGHT if plot.name in [&"Garden0", &"WestField"] else Vector2.DOWN
		furrows.set_shader_parameter("pattern_axis", axis)
		var points := _outline(plot)
		var origin := FIELD_CROPS.add_plot(crops, plot.name, global_transform * points, axis, _wheat_wind)
		furrows.set_shader_parameter("pattern_origin", origin)
		furrows.set_shader_parameter("furrow_spacing", FIELD_CROPS.row_spacing(plot.name))
		_feather(points, furrows, 7.0)
		_fill(plot.name, points, furrows)
		_exclude(points)
		_add_audio_dirt(points)
		plot.hide()


func _add_river(roads: Node2D, river: Node2D, map_bounds: Rect2) -> PackedVector2Array:
	# The river polygons were authored in the local coordinates of the physical river.
	var map := get_parent() as Node2D
	var river_transform := river.global_transform * map.global_transform.affine_inverse()
	var bank_outline := _outline(roads.get_node("RiverBanks"), river_transform)
	var bank_edge := _extend_to_map_edge(bank_outline, map_bounds, Vector2.AXIS_Y, 8.0)
	var bank_mask := TERRAIN_DISTANCE.build([bank_edge])
	var bank := _surface(Kind.BANK, DIRT, Vector2(172, 172))
	bank.set_shader_parameter("meadow_texture", MEADOW)
	bank.set_shader_parameter("meadow_tile_size", MEADOW_TILE_SIZE)
	_fill_mask(&"RiverBanks", bank_mask, map_bounds, bank)

	var water_outline := _outline(roads.get_node("RiverWater"), river_transform)
	var shoreline := _extend_to_map_edge(water_outline, map_bounds, Vector2.AXIS_Y, 8.0)
	_audio_river = shoreline
	var mask := TERRAIN_DISTANCE.build([shoreline])
	_water = _surface(Kind.WATER, WATER, Vector2(190, 180))
	var bank_bounds: Rect2 = bank_mask.bounds
	_water.set_shader_parameter("bank_map", bank_mask.texture)
	_water.set_shader_parameter("bank_bounds", Vector4(
		bank_bounds.position.x, bank_bounds.position.y, bank_bounds.size.x, bank_bounds.size.y))
	_fill_mask(&"RiverWater", mask, map_bounds, _water)
	_exclude(water_outline)

	var deck := roads.get_node("WoodenBridge/Deck") as Polygon2D
	var timber := _surface(Kind.DECK, TIMBER, Vector2(80, 155))
	timber.set_shader_parameter("pattern_origin", river_transform * deck.global_position)
	var deck_outline := _outline(deck, river_transform)
	_audio_bridge = deck_outline
	_fill(&"BridgeDeck", deck_outline, timber)
	_exclude(deck_outline)
	var guardrail := _surface(Kind.RAIL, TIMBER, Vector2(110, 40))
	for rail in river.get_node("BridgeRails").get_children():
		_fill(rail.name, _outline(rail.get_node("Footprint")), guardrail)
	return water_outline


func _wind(bend: float, height: float) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = WIND
	result.set_shader_parameter("bend", bend)
	result.set_shader_parameter("flexible_height", height)
	_vegetation_wind.append(result)
	return result


func _add_vegetation(region: Node2D, map_bounds: Rect2, water_outline: PackedVector2Array,
		roads: Node2D, environment: Node2D) -> void:
	_grass_wind = _wind(119.0, 250.0)
	_tree_wind = _wind(58.0, 320.0)
	_bush_wind = _wind(52.0, 170.0)
	var puddles := Node2D.new()
	puddles.name = "Puddles"
	add_child(puddles)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261119
	var map := get_parent() as Node2D
	for building in region.get_node("Buildings").find_children("Footprint", "Polygon2D"):
		_exclude(_outline(building), building.get_meta(&"preserve_decoration_layout", false))
	for group in [region.get_node("Trees"), region.get_node("Fences"), region.get_node("Boundaries"),
			region.get_node("River/BridgeRails"), region.get_node("River/RiverStore")]:
		for footprint in group.find_children("Footprint", "Polygon2D"):
			_exclude(_outline(footprint))
	var props := map.get_node("VillageLifeProps") as Node2D
	for pad: Rect2 in VILLAGE_LIFE.new().build(self, props, roads, environment, region, DIRT, _plantable):
		var margin := pad.grow(4.0)
		_exclude(PackedVector2Array([margin.position, Vector2(margin.end.x, margin.position.y),
			margin.end, Vector2(margin.position.x, margin.end.y)]))
	for _index in range(720):
		var position_on_map := Vector2(rng.randf_range(24.0, map_bounds.size.x - 24.0),
			rng.randf_range(36.0, map_bounds.size.y - 24.0))
		var anchor := to_local(map.to_global(position_on_map))
		if _plantable(anchor):
			_tuft(anchor, rng.randf_range(0.022, 0.058), rng.randf_range(0.66, 0.93))

	_tree_shadow = GradientTexture2D.new()
	_tree_shadow.gradient = Gradient.new()
	_tree_shadow.gradient.colors = PackedColorArray([Color(0.04, 0.06, 0.06, 0.48), Color(0.04, 0.06, 0.06, 0.0)])
	_tree_shadow.fill = GradientTexture2D.FILL_RADIAL
	_tree_shadow.fill_from = Vector2(0.5, 0.5)
	_tree_shadow.fill_to = Vector2(1, 0.5)
	var ground_vegetation := Node2D.new()
	ground_vegetation.name = "GroundVegetation"
	ground_vegetation.y_sort_enabled = true
	add_child(ground_vegetation)

	for index in range(19):
		var x := 52.0 + index * 158.0 + rng.randf_range(-26.0, 26.0)
		if x < 2590.0 or x > 2820.0:
			_edge_tree(ground_vegetation, Vector2(x, rng.randf_range(21.0, 44.0)), rng)
			_edge_tree(ground_vegetation, Vector2(x, map_bounds.size.y + rng.randf_range(-8.0, 20.0)), rng)
	for index in range(14):
		var y := 68.0 + index * 144.0 + rng.randf_range(-28.0, 28.0)
		if absf(y - 960.0) > 64.0:
			_edge_tree(ground_vegetation, Vector2(rng.randf_range(-12.0, 15.0), y), rng)
		_edge_tree(ground_vegetation, Vector2(map_bounds.size.x + rng.randf_range(-13.0, 8.0), y), rng)

	var tree_nodes := region.get_node("Trees").get_children()
	for index in range(tree_nodes.size()):
		var tree := tree_nodes[index] as StaticBody2D
		if tree == null:
			continue
		var collider := tree.get_node("CollisionPolygon2D") as CollisionPolygon2D
		var radius := collider.polygon[0].length()
		var variant: int = TREE_ORDER[index % TREE_ORDER.size()]
		if tree.name == &"FarBankOak":
			variant = 2
		elif tree.name == &"FarBankAsh":
			variant = 1
		_tree(ground_vegetation, tree.name, to_local(tree.global_position), variant, maxf(84.0, radius * 4.2), 1.0)

	_add_ground_details(region, map_bounds, ground_vegetation, puddles)
	_add_bank_details(water_outline, map_bounds, ground_vegetation)
	_blocked_ground.clear()
	_decoration_clearances.clear()


func _add_ground_details(region: Node2D, bounds: Rect2, vegetation: Node2D, puddles: Node2D) -> void:
	var trees := region.get_node("Trees")

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261120
	# Accepted positions and their clearances are shared by all three detail types.
	var placed: Array[Vector3] = []
	for point: Vector2 in PUDDLE_CLEARINGS:
		_place_detail(Detail.PUDDLE, puddles, bounds.position + point, bounds, placed, rng)
	var grove_details := [Detail.PUDDLE, Detail.BUSH, Detail.STONE, Detail.BUSH, Detail.STONE]
	for kind: Detail in grove_details:
		var layer := puddles if kind == Detail.PUDDLE else vegetation
		for tree: Node2D in trees.get_children():
			if kind == Detail.PUDDLE and rng.randf() > 0.35:
				continue
			var center := to_local(tree.global_position)
			for _attempt in range(4):
				var direction := Vector2.from_angle(rng.randf_range(0.0, TAU))
				var anchor := center + direction * rng.randf_range(41.0, 112.0)
				if _place_detail(kind, layer, anchor, bounds, placed, rng):
					break

	# Scatter more sparsely between groves, giving each patch of meadow a chance.
	const CELL_SIZE := 210.0
	for row in range(ceili(bounds.size.y / CELL_SIZE)):
		for column in range(ceili(bounds.size.x / CELL_SIZE)):
			if rng.randf() < 0.25:
				continue
			var cell := bounds.position + Vector2(column, row) * CELL_SIZE
			var kind := Detail.STONE if rng.randf() < 0.54 else Detail.BUSH
			for _attempt in range(3):
				var anchor := cell + Vector2(rng.randf(), rng.randf()) * CELL_SIZE
				if _place_detail(kind, vegetation, anchor, bounds, placed, rng):
					break
	_add_meadow_patches(bounds, vegetation, placed)


func _add_meadow_patches(bounds: Rect2, vegetation: Node2D, placed: Array[Vector3]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261121
	var composition := [Detail.THICKET, Detail.WILD_GROWTH, Detail.GROUND_SCATTER, Detail.WILD_GROWTH]
	for point: Vector2 in MEADOW_PATCHES:
		var center := bounds.position + point
		for kind: Detail in composition:
			for attempt in range(14):
				var anchor := center
				if kind != Detail.THICKET or attempt > 0:
					var direction := Vector2.from_angle(rng.randf_range(0.0, TAU))
					anchor += direction * rng.randf_range(28.0, 92.0)
				if _place_detail(kind, vegetation, anchor, bounds, placed, rng):
					break


func _place_detail(kind: Detail, layer: Node2D, anchor: Vector2, bounds: Rect2,
		placed: Array[Vector3], rng: RandomNumberGenerator) -> bool:
	var widths: Vector2 = DETAIL_WIDTHS[kind]
	var width := rng.randf_range(widths.x, widths.y)
	var clearance := width * 0.61 + 5.0
	if not bounds.grow(-clearance).has_point(anchor) or not _plantable(anchor, clearance):
		return false
	var meadow := kind >= Detail.THICKET
	# Allow foliage to meet in a patch while keeping each prop clear of authored features.
	var spacing_scale := 0.76 if meadow else 1.0
	var ground_aspect := Vector2(1.0, 1.22) if meadow else Vector2.ONE
	for other in placed:
		var spacing := (clearance + other.z) * spacing_scale
		var offset := (anchor - Vector2(other.x, other.y)) * ground_aspect
		if offset.length_squared() < spacing * spacing:
			return false

	var sprite := Sprite2D.new()
	sprite.name = DETAIL_NAMES[kind] + str(placed.size())
	sprite.texture = MEADOW_DETAILS if meadow else GROUND_DETAILS
	sprite.region_enabled = true
	var variant := rng.randi_range(0, 2)
	var cell: Rect2 = DETAIL_REGIONS[kind][variant]
	sprite.region_rect = cell
	sprite.position = anchor
	sprite.scale = Vector2.ONE * (width / cell.size.x)
	sprite.flip_h = rng.randf() < 0.5
	var shade := rng.randf_range(0.80, 0.97)
	sprite.modulate = Color(shade * 0.95, shade * 1.02, shade)
	var flat := kind == Detail.GROUND_SCATTER or (kind == Detail.WILD_GROWTH and variant == 2)
	if kind == Detail.PUDDLE:
		sprite.rotation = rng.randf_range(-0.48, 0.48)
		sprite.material = _puddle_weather
	else:
		sprite.offset.y = -cell.size.y * (0.12 if flat else 0.29)
	if kind == Detail.STONE:
		sprite.material = _stone_weather
	if kind == Detail.BUSH or kind == Detail.THICKET or (kind == Detail.WILD_GROWTH and not flat):
		sprite.material = _bush_wind
	# Reserve the seeded slot even when a new building or path clears its decoration.
	if _outside_surfaces(_decoration_clearances, anchor, clearance):
		layer.add_child(sprite)
	else:
		sprite.free()
	placed.append(Vector3(anchor.x, anchor.y, clearance))
	return true


func _bank_anchor(water_outline: PackedVector2Array, y: float, offset: float) -> Vector2:
	var banks := WEATHER_VISUAL._river_crossing(water_outline, y)
	return Vector2((banks.x if offset < 0 else banks.y) + offset, y)


func _add_bank_details(water_outline: PackedVector2Array, bounds: Rect2, layer: Node2D) -> void:
	# Signed offsets from the waterline keep the open shelves and the bridge approaches clear.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228
	var placed: Array[Vector3] = []
	for site: Vector2 in [Vector2(45, 106), Vector2(-49, 219), Vector2(58, 306),
			Vector2(-41, 438), Vector2(43, 568), Vector2(-42, 809), Vector2(54, 918),
			Vector2(-43, 1024), Vector2(46, 1356), Vector2(-49, 1488),
			Vector2(52, 1640), Vector2(45, 1710), Vector2(-42, 1867), Vector2(44, 1958)]:
		var anchor := _bank_anchor(water_outline, bounds.position.y + site.y, site.x)
		_place_detail(Detail.BUSH, layer, anchor, bounds, placed, rng)

	# Individual outcrops and scattered stones. The base is on land, the rock can overhang the water.
	# Signed distance to the water, downstream position, width, atlas variant.
	for site: Vector4 in [
			Vector4(-6, 62, 39, 2), Vector4(-19, 77, 18, 1),
			Vector4(9, 176, 26, 1), Vector4(5, 236, 45, 0), Vector4(18, 253, 26, 2),
			Vector4(-4, 328, 48, 2), Vector4(-14, 341, 24, 1), Vector4(-20, 353, 14, 1),
			Vector4(6, 460, 28, 0), Vector4(-10, 572, 25, 1), Vector4(-4, 607, 38, 0),
			Vector4(6, 705, 50, 2), Vector4(14, 718, 28, 0), Vector4(24, 738, 18, 1),
			Vector4(4, 840, 19, 1), Vector4(-4, 912, 46, 2), Vector4(-15, 921, 25, 0),
			Vector4(11, 1000, 29, 1), Vector4(-8, 1064, 21, 0),
			Vector4(4, 1294, 39, 2), Vector4(16, 1308, 20, 1), Vector4(-9, 1400, 23, 1),
			Vector4(4, 1473, 45, 0), Vector4(17, 1486, 22, 1), Vector4(-4, 1550, 36, 2),
			Vector4(-11, 1633, 20, 1), Vector4(-5, 1681, 48, 0), Vector4(-22, 1693, 26, 2),
			Vector4(5, 1793, 40, 2), Vector4(5, 1810, 18, 1), Vector4(-8, 1932, 24, 0)]:
		var anchor := _bank_anchor(water_outline, bounds.position.y + site.y, site.x)
		if not _plantable(anchor) or not _outside_surfaces(_decoration_clearances, anchor, 0.0):
			continue
		var rock := Sprite2D.new()
		rock.name = "BankStone%d" % int(site.y)
		rock.texture = GROUND_DETAILS
		rock.region_enabled = true
		rock.region_rect = DETAIL_REGIONS[Detail.STONE][int(site.w)]
		rock.position = anchor
		rock.scale = Vector2.ONE * (site.z / rock.region_rect.size.x)
		rock.offset.y = -rock.region_rect.size.y * 0.15
		rock.rotation = rng.randf_range(-0.45, 0.45)
		rock.flip_h = rng.randf() < 0.5
		rock.material = _stone_weather
		layer.add_child(rock)

	# Clumps follow the shoreline, independently of the number of polygon vertices.
	for site: Vector2 in [Vector2(1, 82), Vector2(-1, 280), Vector2(-1, 320),
			Vector2(1, 395), Vector2(-1, 503), Vector2(-1, 675), Vector2(-1, 712),
			Vector2(1, 841), Vector2(1, 889), Vector2(-1, 934), Vector2(1, 1060),
			Vector2(-1, 1315), Vector2(-1, 1361), Vector2(1, 1510), Vector2(-1, 1575),
			Vector2(1, 1770), Vector2(1, 1800), Vector2(-1, 1950)]:
		for blade in range(rng.randi_range(4, 8)):
			var y := bounds.position.y + site.y + rng.randf_range(-16.0, 16.0)
			var anchor := _bank_anchor(water_outline, y, site.x * rng.randf_range(3.0, 16.0))
			if _plantable(anchor):
				_tuft(anchor, rng.randf_range(0.031, 0.068), rng.randf_range(0.76, 0.99))


func _tuft(anchor: Vector2, size: float, shade: float) -> void:
	if not _outside_surfaces(_decoration_clearances, anchor, 0.0):
		return
	var tuft := Sprite2D.new()
	tuft.texture = GRASS
	tuft.material = _grass_wind
	tuft.centered = false
	tuft.offset = -GRASS_ROOT
	tuft.position = anchor
	tuft.scale = Vector2(size, size * 0.85)
	tuft.modulate = Color(shade * 0.94, shade, shade)
	add_child(tuft)


func _plantable(anchor: Vector2, clearance := 0.0) -> bool:
	return _outside_surfaces(_blocked_ground, anchor, clearance)


func _outside_surfaces(surfaces: Array[Dictionary], anchor: Vector2, clearance: float) -> bool:
	for shape in surfaces:
		var bounds: Rect2 = shape.bounds
		if not bounds.grow(clearance).has_point(anchor):
			continue
		var points: PackedVector2Array = shape.points
		if Geometry2D.is_point_in_polygon(anchor, points):
			return false
		if clearance > 0.0:
			for index in range(points.size()):
				var nearest := Geometry2D.get_closest_point_to_segment(
					anchor, points[index], points[(index + 1) % points.size()])
				if anchor.distance_squared_to(nearest) < clearance * clearance:
					return false
	return true


func _edge_tree(layer: Node2D, map_point: Vector2, rng: RandomNumberGenerator) -> void:
	var map := get_parent() as Node2D
	var anchor := to_local(map.to_global(map_point))
	_tree(layer, &"BorderTree", anchor, rng.randi_range(0, 3), rng.randf_range(76.0, 119.0), 0.82)


func _tree(ground_vegetation: Node2D, title: StringName, anchor: Vector2, variant: int, width: float, shade: float) -> void:
	var shadow := Sprite2D.new()
	shadow.texture = _tree_shadow
	shadow.scale = Vector2(width * 0.74, width * 0.28) / _tree_shadow.get_size()
	shadow.position = anchor
	shadow.offset = Vector2(3, -3) / shadow.scale
	ground_vegetation.add_child(shadow)
	var crown := Sprite2D.new()
	crown.name = title
	# Sort against living units at the trunk base while drawing above low fences.
	crown.z_index = 1
	crown.position = _tree_canopies.to_local(to_global(anchor))
	var region: Rect2 = TREE_REGIONS[variant]
	crown.texture = TREES
	crown.region_enabled = true
	crown.region_rect = region
	crown.centered = false
	crown.offset = -TRUNK_ORIGINS[variant]
	crown.scale = Vector2(1.0, 0.87) * width / region.size.x
	crown.modulate = Color(shade, shade, shade)
	crown.material = _tree_wind
	_tree_canopies.add_child(crown)
