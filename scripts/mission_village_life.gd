extends RefCounted

const PROPS := preload("res://assets/maps/mission_01/village_life_props.png")
const DETAILS := preload("res://assets/maps/mission_01/village_life_ground.png")
const WEAR := preload("res://scripts/mission_village_wear.gdshader")

enum Prop { STALL, SACK_CART, HAY_CART, LANTERN, BARRELS, CRATES, TUBS, LAUNDRY, RACKS,
	FIREWOOD, TROUGH, BASKETS, WATTLE, TRELLIS, WHEEL, TOOLS }
enum Detail { COBBLES, GRAVEL, STRAW, PUDDLE, RUTS, FOOTPRINTS, WEEDS, TWIGS }
enum Wear { YARD, TRACK, WET }

# Atlas rectangles and normalized ground contacts, in Prop order.
const PROP_FRAMES := [
	[Rect2(32, 42, 448, 427), Vector2(0.50, 0.95)],
	[Rect2(611, 32, 313, 448), Vector2(0.52, 0.68)],
	[Rect2(1119, 32, 321, 448), Vector2(0.48, 0.68)],
	[Rect2(1654, 32, 276, 448), Vector2(0.85, 0.99)],
	[Rect2(73, 544, 366, 448), Vector2(0.50, 0.91)],
	[Rect2(556, 544, 424, 448), Vector2(0.48, 0.89)],
	[Rect2(1056, 563, 448, 409), Vector2(0.52, 0.87)],
	[Rect2(1568, 622, 448, 291), Vector2(0.50, 0.72)],
	[Rect2(42, 1056, 427, 448), Vector2(0.50, 0.72)],
	[Rect2(544, 1113, 448, 333), Vector2(0.49, 0.89)],
	[Rect2(1056, 1163, 448, 233), Vector2(0.50, 0.93)],
	[Rect2(1568, 1100, 448, 359), Vector2(0.50, 0.85)],
	[Rect2(32, 1594, 448, 395), Vector2(0.48, 0.80)],
	[Rect2(544, 1626, 448, 331), Vector2(0.49, 0.78)],
	[Rect2(1056, 1615, 448, 353), Vector2(0.46, 0.55)],
	[Rect2(1588, 1568, 408, 448), Vector2(0.51, 0.54)],
]
const PROP_WIDTHS := [44.0, 49.0, 49.0, 23.0, 26.0, 29.0, 30.0, 46.0,
	49.0, 38.0, 36.0, 23.0, 34.0, 32.0, 28.0, 27.0]
# Yard clearances follow the original layout independently of the painted silhouettes.
const PLACEMENT_WIDTHS := [52.0, 62.0, 62.0, 23.0, 31.0, 34.0, 32.0, 52.0,
	58.0, 43.0, 38.0, 27.0, 40.0, 34.0, 30.0, 30.0]
const PROP_NAMES := ["Stall", "SackCart", "HayCart", "Lantern", "Barrels", "Crates", "Tubs",
	"Laundry", "Racks", "Firewood", "Trough", "Baskets", "Wattle", "Trellis", "Wheel", "Tools"]
const DETAIL_RECTS := [
	Rect2(103, 173, 259, 137), Rect2(584, 183, 167, 125),
	Rect2(1000, 181, 229, 125), Rect2(1405, 163, 295, 157),
	Rect2(109, 594, 239, 151), Rect2(576, 570, 207, 195),
	Rect2(966, 596, 257, 151), Rect2(1431, 594, 237, 155),
]

# Positions are in the mission's plan. Each row describes a working area around an existing landmark.
const YARDS := {
	"Market": [
		[Prop.STALL, Vector2(1284, 1060)], [Prop.SACK_CART, Vector2(1384, 1072)],
		[Prop.LANTERN, Vector2(1345, 987), true], [Prop.BASKETS, Vector2(1323, 1080)],
	],
	"Tavern": [
		[Prop.LAUNDRY, Vector2(2063, 1450)], [Prop.TUBS, Vector2(2054, 1491)],
		[Prop.TROUGH, Vector2(2051, 1549)], [Prop.BARRELS, Vector2(1812, 1484)],
		[Prop.CRATES, Vector2(2014, 1563)],
	],
	"Harvest": [
		[Prop.RACKS, Vector2(1630, 1440)], [Prop.CRATES, Vector2(1690, 1450)],
		[Prop.TOOLS, Vector2(1674, 1472)], [Prop.FIREWOOD, Vector2(1450, 1606)],
		[Prop.BASKETS, Vector2(1501, 1603)], [Prop.BARRELS, Vector2(1696, 1632)],
	],
	"NorthHomes": [
		[Prop.FIREWOOD, Vector2(735, 468)], [Prop.BASKETS, Vector2(530, 442)],
		[Prop.TUBS, Vector2(917, 460)], [Prop.BARRELS, Vector2(1138, 443)],
		[Prop.CRATES, Vector2(861, 624)], [Prop.FIREWOOD, Vector2(980, 726)],
		[Prop.WATTLE, Vector2(570, 836)], [Prop.TROUGH, Vector2(600, 873)],
		[Prop.FIREWOOD, Vector2(1185, 895)], [Prop.CRATES, Vector2(1221, 920)],
		[Prop.FIREWOOD, Vector2(1855, 682)], [Prop.BARRELS, Vector2(1689, 719)],
	],
	"KitchenGardens": [
		[Prop.BASKETS, Vector2(809, 1170)], [Prop.TOOLS, Vector2(808, 1203)],
		[Prop.WATTLE, Vector2(777, 1225)], [Prop.BARRELS, Vector2(1111, 1146)],
		[Prop.BASKETS, Vector2(1045, 1167)], [Prop.TOOLS, Vector2(1053, 1212)],
		[Prop.CRATES, Vector2(614, 1211)], [Prop.FIREWOOD, Vector2(468, 1249)],
	],
	"FieldYards": [
		[Prop.HAY_CART, Vector2(1096, 1459)], [Prop.FIREWOOD, Vector2(1127, 1497)],
		[Prop.WHEEL, Vector2(1098, 1534)], [Prop.WATTLE, Vector2(1050, 1431)],
		[Prop.TOOLS, Vector2(1102, 1640)], [Prop.RACKS, Vector2(805, 1446)],
		[Prop.BASKETS, Vector2(779, 1477)], [Prop.CRATES, Vector2(792, 1615)],
		[Prop.TOOLS, Vector2(686, 1475)], [Prop.HAY_CART, Vector2(506, 1418)],
		[Prop.RACKS, Vector2(461, 1484)], [Prop.TOOLS, Vector2(457, 1455)],
		[Prop.CRATES, Vector2(456, 1610)], [Prop.BASKETS, Vector2(588, 1776)],
		[Prop.TOOLS, Vector2(587, 1820)], [Prop.CRATES, Vector2(1178, 1862)],
	],
	"Workshops": [
		# Carpenter and weaver supplies are authored in their approved scenes.
		[Prop.BARRELS, Vector2(2145, 789)],
		[Prop.TOOLS, Vector2(2143, 827)],
		[Prop.CRATES, Vector2(2535, 1045)],
		[Prop.SACK_CART, Vector2(2537, 1122)], [Prop.BARRELS, Vector2(2374, 1160)],
	],
	"Outskirts": [
		[Prop.TOOLS, Vector2(1510, 455)], [Prop.BARRELS, Vector2(1290, 493)],
		[Prop.FIREWOOD, Vector2(2247, 1547)], [Prop.CRATES, Vector2(2524, 1600)],
		[Prop.BARRELS, Vector2(2538, 1568)], [Prop.LANTERN, Vector2(2638, 1098), false],
		[Prop.CRATES, Vector2(2864, 723)], [Prop.BARRELS, Vector2(2943, 717)],
		[Prop.WHEEL, Vector2(2918, 827)], [Prop.TOOLS, Vector2(2854, 1000)],
		[Prop.FIREWOOD, Vector2(240, 904)], [Prop.WHEEL, Vector2(280, 912)],
	],
}

# Post foot in mission coordinates and whether the arm extends to the right.
const STREET_LAMPS := {
	"Square": [
		[Vector2(1289, 860), true], [Vector2(1690, 856), false], [Vector2(1624, 1009), false],
	],
	"MainStreet": [
		[Vector2(265, 1050), true], [Vector2(565, 1018), false], [Vector2(1130, 754), false],
		[Vector2(1880, 917), true], [Vector2(2250, 990), false],
	],
	"NorthLane": [
		[Vector2(995, 597), true], [Vector2(1790, 536), true], [Vector2(2350, 590), false],
	],
	"SouthBypass": [
		[Vector2(432, 1164), false], [Vector2(920, 1401), true],
		[Vector2(1550, 1298), false], [Vector2(1705, 1331), true], [Vector2(2315, 1400), false],
	],
}

# Earth shared by neighboring props or joining a yard to the nearest worn path.
const WORK_AREAS := [
	[Vector2(1317, 1047), Vector2(158, 95), -0.29],
	[Vector2(1373, 1065), Vector2(107, 67), 0.21],
	[Vector2(1259, 1085), Vector2(76, 46), 0.41],
	[Vector2(1819, 1492), Vector2(96, 65), 0.47],
	[Vector2(2051, 1508), Vector2(144, 82), 1.38],
	[Vector2(1653, 1447), Vector2(162, 85), 0.35],
	[Vector2(1463, 1605), Vector2(139, 77), 0.18],
	[Vector2(1102, 1483), Vector2(152, 74), 1.24],
	[Vector2(790, 1456), Vector2(100, 64), -0.61],
	[Vector2(480, 1458), Vector2(146, 81), -0.68],
	[Vector2(790, 1206), Vector2(99, 66), 1.32],
	[Vector2(1055, 1167), Vector2(104, 49), 0.31],
	[Vector2(2261, 1156), Vector2(120, 63), 0.27],
	[Vector2(2521, 1104), Vector2(101, 57), 1.47],
	[Vector2(2889, 721), Vector2(108, 61), -0.57],
	[Vector2(256, 902), Vector2(116, 68), 0.24],
]

const SEARCH_OFFSETS := [
	Vector2.ZERO, Vector2(0, 12), Vector2(0, -12), Vector2(-14, 0), Vector2(14, 0),
	Vector2(-20, 15), Vector2(20, 15), Vector2(-20, -15), Vector2(20, -15),
]

var _ground: Polygon2D
var _floor: Node2D
var _props: Node2D
var _shadow: GradientTexture2D
var _wear: Array[ShaderMaterial] = []
var _reserved: Array[Rect2] = []
var _solid_outlines: Array[PackedVector2Array] = []
var _rng := RandomNumberGenerator.new()


func build(ground: Polygon2D, props: Node2D, roads: Node2D, environment: Node2D,
		region: Node2D, dirt: Texture2D, is_clear: Callable) -> Array[Rect2]:
	_ground = ground
	_props = props
	_rng.seed = 20261202
	_floor = Node2D.new()
	_floor.name = &"VillageLifeGround"
	_ground.add_child(_floor)
	_shadow = GradientTexture2D.new()
	_shadow.gradient = Gradient.new()
	_shadow.gradient.colors = PackedColorArray([Color(0.11, 0.10, 0.075, 0.54), Color(0.11, 0.10, 0.075, 0)])
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(1, 0.5)
	for config: Vector4 in [Vector4(1.13, 1.09, 0.96, 0.81),
			Vector4(1.22, 1.17, 1.06, 0.74), Vector4(0.65, 0.69, 0.68, 0.64)]:
		var material := ShaderMaterial.new()
		material.shader = WEAR
		material.set_shader_parameter(&"dirt", dirt)
		material.set_shader_parameter(&"tint", Vector3(config.x, config.y, config.z))
		material.set_shader_parameter(&"strength", config.w)
		_wear.append(material)

	for shape: CollisionPolygon2D in region.find_children("*", "CollisionPolygon2D", true, false):
		var points := PackedVector2Array()
		for corner in shape.polygon:
			points.append(_ground.to_local(shape.to_global(corner)))
		_solid_outlines.append(points)

	_add_public_ground()
	_add_road_details(roads)
	_add_plot_details(environment)
	_add_thresholds(region)

	var mission := ground.get_parent() as Node2D
	for zone: String in YARDS:
		for specification: Array in YARDS[zone]:
			var point: Vector2 = specification[1]
			var anchor := ground.to_local(mission.to_global(point))
			var faces_right: bool = specification[2] if specification[0] == Prop.LANTERN else false
			_place_prop(specification[0], anchor, zone, is_clear, faces_right)
	_place_prop(Prop.TUBS, ground.to_local(mission.to_global(Vector2(1461, 884))),
		"PlotOrWell", _clear_of_solids)
	# Place street lamps last so they don't change the seeded yard decoration.
	for street: String in STREET_LAMPS:
		for lamp: Array in STREET_LAMPS[street]:
			var anchor := ground.to_local(mission.to_global(lamp[0]))
			_place_prop(Prop.LANTERN, anchor, street, is_clear, lamp[1])
	return _reserved


func _add_public_ground() -> void:
	var mission := _ground.get_parent() as Node2D
	for patch: Array in WORK_AREAS:
		var anchor := _ground.to_local(mission.to_global(patch[0]))
		_wear_patch(Wear.YARD, anchor, patch[1], patch[2])
		var width: Vector2 = patch[1]
		_add_detail(Detail.GRAVEL, anchor + Vector2(0, width.y * 0.21), width.x * 0.38, patch[2], 0.56)
	for pair: Array in [
		[Vector2(1413, 911), Vector2(1334, 1014)], # Well to the market stall.
		[Vector2(1334, 1014), Vector2(1291, 1057)],
		[Vector2(1472, 1065), Vector2(1386, 1067)], # Street to the cart.
		[Vector2(1390, 1567), Vector2(1453, 1606)], # Cottage to the chopping block.
		[Vector2(1830, 1517), Vector2(1735, 1500)], # Path to the outdoor racks.
		[Vector2(1735, 1500), Vector2(1644, 1442)],
		[Vector2(1054, 1562), Vector2(1100, 1487)], # Field headland to the tools.
		[Vector2(2021, 1508), Vector2(2053, 1549)], # Tavern to the wash area.
	]:
		var start := _ground.to_local(mission.to_global(pair[0]))
		var end := _ground.to_local(mission.to_global(pair[1]))
		var length := start.distance_to(end)
		var angle := start.angle_to_point(end)
		_wear_patch(Wear.TRACK, start.lerp(end, 0.47), Vector2(length * 1.28, 29), angle)
		for fraction in [0.24, 0.58, 0.84]:
			_add_detail(Detail.FOOTPRINTS, start.lerp(end, fraction), 25, angle + 0.5, 0.48)
	for specification: Array in [[Vector2(1428, 890), 65.0], [Vector2(1411, 845), 31.0],
			[Vector2(1447, 851), 28.0], [Vector2(1874, 1489), 34.0],
			[Vector2(1895, 1522), 68.0], [Vector2(2041, 1519), 24.0],
			[Vector2(2050, 1536), 22.0], [Vector2(1534, 482), 35.0]]:
		var anchor := _ground.to_local(mission.to_global(specification[0]))
		_cobble_apron(anchor, specification[1], _rng.randf_range(-0.4, 0.4))
	var cart := _ground.to_local(mission.to_global(Vector2(1401, 1078)))
	_add_detail(Detail.RUTS, cart, 84, -0.25, 0.72)
	for point: Vector2 in [Vector2(320, 884), Vector2(209, 1004), Vector2(1805, 328),
			Vector2(2525, 516), Vector2(1270, 1832), Vector2(2328, 1774),
			Vector2(2632, 1345), Vector2(2816, 1026), Vector2(2863, 566)]:
		var anchor := _ground.to_local(mission.to_global(point))
		_add_detail(Detail.TWIGS, anchor, _rng.randf_range(24, 42), _rng.randf_range(-PI, PI), 0.58)


func _add_thresholds(region: Node2D) -> void:
	var buildings := region.get_node("Buildings")
	var doors := buildings.find_children("Door", "Polygon2D", true, false)
	doors.append(region.get_node("River/RiverStore/Door"))
	for door: Polygon2D in doors:
		if door.get_parent().name in [&"GuardPost", &"Tavern"]:
			continue # These yards have their own fitted entrance art.
		var point := _ground.to_local(door.to_global(door.offset))
		var toward_street := _ground.to_local(door.to_global(door.offset + Vector2.DOWN)) - point
		var normal := toward_street.normalized()
		var tangent := Vector2(normal.y, -normal.x)
		var center := point + normal * 12.0
		_wear_patch(Wear.YARD, center, Vector2(62, 42), tangent.angle())
		_wear_patch(Wear.WET, point + normal * 3.0, Vector2(58, 15), tangent.angle())
		_cobble_apron(center, _rng.randf_range(32.0, 44.0), tangent.angle())
		_add_detail(Detail.GRAVEL, center + normal * 11.0, 43, tangent.angle(), 0.62)
		var side := tangent * (20.0 if _rng.randf() > 0.5 else -20.0)
		_add_detail(Detail.WEEDS, point + normal * 8.0 + side, 32, tangent.angle(), 0.66)
		var footprint := door.get_parent().get_node_or_null("Footprint") as Polygon2D
		if footprint != null and door.get_parent().name != &"Church":
			_add_foundation(footprint)


func _add_foundation(footprint: Polygon2D) -> void:
	var outline := PackedVector2Array()
	for corner in footprint.polygon:
		outline.append(_ground.to_local(footprint.to_global(corner + footprint.offset)))
	for index in range(outline.size()):
		var start := outline[index]
		var end := outline[(index + 1) % outline.size()]
		var edge := end - start
		var middle := start.lerp(end, 0.5)
		var normal := edge.normalized().orthogonal()
		if Geometry2D.is_point_in_polygon(middle + normal * 3.0, outline):
			normal = -normal
		if normal.y < 0.55:
			continue
		var count := maxi(1, roundi(edge.length() / 39.0))
		for patch in range(count):
			var point := start.lerp(end, (patch + _rng.randf_range(0.28, 0.72)) / count)
			_wear_patch(Wear.WET, point + normal * 3.0, Vector2(56, 20), edge.angle())
			var kind := Detail.GRAVEL if patch % 3 != 1 else Detail.WEEDS
			_add_detail(kind, point + normal * 6.0, _rng.randf_range(20, 32), edge.angle(), 0.65)


func _cobble_apron(anchor: Vector2, width: float, angle: float) -> void:
	var across := Vector2.from_angle(angle)
	var rows := maxi(2, roundi(width / 9.0))
	for index in range(rows):
		var offset := width * (float(index + 0.5) / rows - 0.5)
		var at := anchor + across * offset + across.orthogonal() * _rng.randf_range(-5, 6)
		_add_detail(Detail.COBBLES, at, _rng.randf_range(11, 20), angle + _rng.randf_range(-0.63, 0.63), 0.72)


func _add_plot_details(environment: Node2D) -> void:
	for child in environment.get_children():
		var plot := child as Polygon2D
		if plot == null or not plot.is_in_group("simulation_fields"):
			continue
		var polygon := plot.polygon
		for index in range(polygon.size()):
			var start := _ground.to_local(plot.to_global(polygon[index]))
			var end := _ground.to_local(plot.to_global(polygon[(index + 1) % polygon.size()]))
			var count := maxi(1, roundi(start.distance_to(end) / 52.0))
			var angle := start.angle_to_point(end)
			for patch in range(count):
				var point := start.lerp(end, (patch + _rng.randf_range(0.25, 0.75)) / count)
				_wear_patch(Wear.YARD, point, Vector2(54, 25), angle)
				var kind := Detail.STRAW if _rng.randf() < 0.72 else Detail.WEEDS
				_add_detail(kind, point, _rng.randf_range(22, 38), angle, 0.63)


func _add_road_details(roads: Node2D) -> void:
	for road: Node2D in roads.get_children():
		var width: float = road.get_meta("road_width", 0.0)
		var points: PackedVector2Array = road.get_meta("centerline", PackedVector2Array())
		if width < 24.0 or points.size() < 2:
			continue
		var route := Curve2D.new()
		for point in points:
			if route.point_count == 0 or not point.is_equal_approx(route.get_point_position(route.point_count - 1)):
				route.add_point(point)
		var length := route.get_baked_length()
		var distance := _rng.randf_range(30, 78)
		while distance < length - 18:
			var direction := route.sample_baked(distance + 6) - route.sample_baked(distance - 6)
			var normal := direction.normalized().orthogonal()
			var side := -1.0 if _rng.randf() < 0.5 else 1.0
			var shoulder := route.sample_baked(distance) + normal * (side * width * 0.43)
			var center := _ground.to_local(road.to_global(shoulder))
			var angle := direction.angle()
			_add_detail(Detail.GRAVEL, center, _rng.randf_range(27.0, 46.0), angle, 0.56)
			var roll := _rng.randf()
			if width >= 46.0 and roll < 0.23:
				_wear_patch(Wear.WET, center, Vector2(48, 23), angle)
				_add_detail(Detail.PUDDLE, center, _rng.randf_range(24.0, 39.0), angle, 0.64)
			elif width >= 46.0 and roll < 0.41:
				var rut := _ground.to_local(road.to_global(route.sample_baked(distance)))
				_add_detail(Detail.RUTS, rut, 62.0, angle + 0.49, 0.45)
			elif roll < 0.46:
				_add_detail(Detail.WEEDS, center + normal * side * 4.0, 35, angle, 0.57)
			distance += _rng.randf_range(75, 120)


func _place_prop(kind: Prop, desired: Vector2, district: String, is_clear: Callable,
		faces_right := false) -> void:
	var width: float = PLACEMENT_WIDTHS[kind]
	for delta: Vector2 in SEARCH_OFFSETS:
		var anchor := desired + delta
		var pad := Rect2(anchor - Vector2(width * 0.48, width * 0.22), Vector2(width * 0.96, width * 0.29))
		if not is_clear.call(anchor - Vector2(0, width * 0.06), maxf(6.0, width * 0.30)):
			continue
		if _reserved.any(func(other: Rect2) -> bool: return other.intersects(pad)):
			continue
		_reserved.append(pad)
		var frame: Array = PROP_FRAMES[kind]
		var rect: Rect2 = frame[0]
		var support: Vector2 = frame[1]
		var prop := _sprite(PROPS, rect, PROP_WIDTHS[kind])
		prop.name = "%s%s%02d" % [district, PROP_NAMES[kind], _reserved.size()]
		prop.z_index = 1
		prop.position = _props.to_local(_ground.to_global(anchor))
		var random_flip := _rng.randf() > 0.58
		prop.flip_h = faces_right if kind == Prop.LANTERN else random_flip
		if prop.flip_h:
			support.x = 1.0 - support.x
		prop.offset = (Vector2(0.5, 0.5) - support) * rect.size
		var shade := _rng.randf_range(0.83, 0.99)
		prop.modulate = Color(shade * 0.84, shade * 0.90, shade * 0.97)
		_props.add_child(prop)
		_ground_contact(kind, anchor, width)
		return


func _clear_of_solids(anchor: Vector2, clearance: float) -> bool:
	var ends := PackedVector2Array([anchor, anchor + Vector2(clearance, 0),
		anchor - Vector2(clearance, 0), anchor + Vector2(0, clearance * 0.48),
		anchor - Vector2(0, clearance * 0.48)])
	for polygon in _solid_outlines:
		for point in ends:
			if Geometry2D.is_point_in_polygon(point, polygon):
				return false
	return true


func _ground_contact(kind: Prop, anchor: Vector2, width: float) -> void:
	_wear_patch(Wear.YARD, anchor + Vector2(0, 4), Vector2(width * 1.72, width * 0.96), -0.11)
	if kind in [Prop.TUBS, Prop.TROUGH]:
		_wear_patch(Wear.WET, anchor + Vector2(4, 6), Vector2(width * 1.35, width * 0.63), 0.36)
	var kind_on_ground := Detail.GRAVEL
	if kind in [Prop.HAY_CART, Prop.RACKS, Prop.BASKETS, Prop.TOOLS]:
		kind_on_ground = Detail.STRAW
	elif kind in [Prop.WHEEL, Prop.FIREWOOD]:
		kind_on_ground = Detail.TWIGS
	_add_detail(kind_on_ground, anchor + Vector2(width * 0.20, 6), width * 1.06, 0.1, 0.58)
	var shadow := Sprite2D.new()
	shadow.texture = _shadow
	shadow.scale = Vector2(width * 1.03, maxf(9.0, width * 0.31)) / _shadow.get_size()
	shadow.position = anchor + Vector2(2, 0)
	_floor.add_child(shadow)


func _wear_patch(kind: Wear, anchor: Vector2, size: Vector2, angle: float) -> void:
	var patch := Sprite2D.new()
	patch.texture = _shadow
	patch.position = anchor
	patch.scale = size / _shadow.get_size()
	patch.rotation = angle
	patch.material = _wear[kind]
	_floor.add_child(patch)


func _add_detail(kind: Detail, anchor: Vector2, width: float, angle: float, alpha: float) -> void:
	var sprite := _sprite(DETAILS, DETAIL_RECTS[kind], width)
	sprite.position = anchor
	sprite.rotation = angle
	sprite.flip_h = _rng.randf() > 0.5
	sprite.modulate = Color(0.83, 0.84, 0.79, alpha)
	_floor.add_child(sprite)


func _sprite(atlas: Texture2D, rect: Rect2, width: float) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = atlas
	sprite.region_enabled = true
	sprite.region_rect = rect
	sprite.region_filter_clip_enabled = true
	sprite.scale = Vector2.ONE * (width / rect.size.x)
	return sprite
