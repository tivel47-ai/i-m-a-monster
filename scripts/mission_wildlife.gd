extends Node2D
## Single scheduler for short decorative routes. Positions remain in world space off camera.

const PROFILE := preload("res://scripts/mission_wildlife_profile.gd")
const ATLAS := preload("res://assets/maps/mission_01/wildlife.png")
const WEATHER_VISUAL := preload("res://scripts/mission_weather_visual.gd")
const ROW := {&"crow": 0, &"finch": 2, &"hen": 4, &"rat": 5, &"squirrel": 6,
	&"frog": 7, &"butterfly": 8, &"dragonfly": 9}
const SCALE := [0.34, 0.44, 0.20, 0.24, 0.37, 0.25, 0.31, 0.22, 0.10, 0.115]
const SPEED := {&"crow": 106, &"finch": 125, &"hen": 14, &"rat": 52, &"squirrel": 66,
	&"frog": 39, &"butterfly": 13, &"dragonfly": 36, &"firefly": 8}
const STEP := 0.25

signal sound(kind: StringName, point: Vector2)

class Zone:
	var habitat: StringName
	var points: PackedVector2Array
	var roof: Node2D
	var kinds: Array
	var due := 0.0
	var quiet_until := 0.0

class Animal:
	var kind: StringName
	var zone: Zone
	var start: Vector2
	var end: Vector2
	var began: float
	var duration := 0.0
	var angle: float
	var phase: float
	var born: float
	var due: float
	var leave := false
	var body: WeakRef
	var sound_due: float

	func bird() -> bool:
		return kind == &"crow" or kind == &"finch"

	func progress(now: float) -> float:
		return clampf((now - began) / duration, 0.0, 1.0) if duration > 0 else 1.0

	func point(now: float) -> Vector2:
		var t := progress(now)
		var p := start.lerp(end, t)
		if t < 1.0:
			if bird():
				p.y -= sin(t * PI) * minf(26.0, duration * 11.0)
			elif kind == &"frog":
				p.y -= 4.0 * sin(t * PI)
			elif kind == &"butterfly" or kind == &"dragonfly":
				p.y += 3.0 * sin(t * TAU * 2.0) * sin(t * PI)
		return p

var profile: PROFILE
var zones: Array[Zone] = []
var animals: Array[Animal] = []
var clock := 0.0
var rng := RandomNumberGenerator.new()
var _mission: Node2D
var _sky := Zone.new()
var _remains := Zone.new()
var _next_sample := 0.0
var _next_draw := 0.0
var _weather := Vector3.ZERO
var _disturbances: Array[Vector3] = []
var _moving := PackedVector2Array()
var _residents: Dictionary[Node2D, bool] = {}
var _view := Rect2()
var _review_flock := false


func install(mission: Node2D, limits: PROFILE) -> void:
	_mission = mission
	profile = limits
	for actor in mission.villagers:
		_observe(actor)
	mission.child_entered_tree.connect(_observe)
	z_as_relative = false
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	_sky.habitat = &"sky"
	_sky.due = rng.randf_range(7, 18)
	_remains.habitat = &"remains"
	var region := mission.get_node("NavigationRegion2D")
	var graves := PackedVector2Array()
	for stone: Node2D in region.get_node("Buildings/Public").find_children("Grave*", "StaticBody2D", false):
		graves.append(stone.global_position + Vector2(0, -19))
	_zone(&"cemetery", graves, [&"crow"])
	var tavern := region.get_node("Buildings/Public/Tavern").find_child("Exterior", true, false) as Node2D
	var ridge := PackedVector2Array([tavern.to_global(Vector2(289, 137)), tavern.to_global(Vector2(721, 137))])
	_zone(&"roof", ridge, [&"crow", &"finch"])
	zones.back().roof = tavern
	var posts := region.get_node("CemeteryAndFences/SpritesAndRails").get_children()
	for marker in [&"FieldsWest", &"FieldsEast", &"FieldsSouth", &"Square"]:
		var center: Vector2 = mission.get_node("VillagePointsOfInterest/" + marker).global_position
		var perch := PackedVector2Array()
		for post: Node2D in posts:
			if post is Sprite2D and not str(post.name).begins_with("Grave") and post.global_position.distance_to(center) < 225:
				perch.append(post.global_position + Vector2(0, -16))
		if perch.size() >= 2:
			_zone(&"square" if marker == &"Square" else &"field", perch, [&"finch", &"crow"])
		if marker != &"Square":
			_patch(&"field", center + Vector2(26, 73), [&"butterfly", &"firefly"], 54)
	var ground := mission.get_node("Ground")
	for grove: Vector2 in ground.forest_centers():
		_patch(&"grove", grove + Vector2(0, 96), [&"squirrel", &"finch", &"butterfly", &"firefly"], 35)
	for yard in [Vector2(697, 548), Vector2(969, 756), Vector2(551, 890), Vector2(1127, 1167),
			Vector2(1835, 729), Vector2(815, 1187), Vector2(1704, 1705), Vector2(727, 1689)]:
		_patch(&"yard", yard, [&"hen", &"rat"], 28)
	_patch(&"square", Vector2(1343, 1047), [&"finch"], 23)
	var river: PackedVector2Array = ground.audio_river_geometry()
	for y in [360, 630, 950, 1270, 1470, 1800]:
		var banks := WEATHER_VISUAL._river_crossing(river, y)
		_patch(&"bank", Vector2(banks.x - 12, y), [&"frog", &"dragonfly", &"firefly"], 19)
	var fluids := mission.get_node("CombatFluids")
	fluids.impact.connect(disturb)
	fluids.body_settled.connect(offer_body)
	_review_flock = "--mission-wildlife=flock" in OS.get_cmdline_user_args()
	if _review_flock:
		_sky.due = 1.0


func _zone(habitat: StringName, points: PackedVector2Array, kinds: Array) -> void:
	var zone := Zone.new()
	zone.habitat = habitat
	zone.points = points
	zone.kinds = kinds
	zones.append(zone)


func _patch(habitat: StringName, center: Vector2, kinds: Array, radius: float) -> void:
	var points := PackedVector2Array()
	for i in 6:
		points.append(center + Vector2.from_angle(i * TAU / 6.0) * radius * Vector2(1.0, 0.68))
	_zone(habitat, points, kinds)


func _room(kind: StringName, zone: Zone, point: Vector2, moving: Animal = null) -> bool:
	if moving == null and animals.size() >= profile.total:
		return false
	var available := profile.total - animals.size()
	# Keep room for occasional crossings and bodies even when every yard is occupied.
	if moving == null and available <= floori(profile.total / 3.0):
		var reserved := 0
		if zone != _sky:
			reserved += maxi(0, int(profile.zone_limits[&"sky"]) - _count_zone(_sky))
		if zone != _remains:
			reserved += maxi(0, int(profile.species[&"flies"]) - _count_zone(_remains))
		if available <= reserved:
			return false
	var same := 0
	var local := 0
	var residents := 0
	for other in animals:
		if other == moving:
			continue
		same += int(other.kind == kind)
		residents += int(other.zone == zone)
		var distance := point.distance_to(other.end)
		if clock < other.began + other.duration:
			distance = minf(distance, point.distance_to(other.point(clock)))
		if distance < 9.0:
			return false
		local += int(distance < profile.local_radius)
	var species_limit := int(profile.species[kind])
	if zone != _sky and kind in [&"crow", &"finch"]:
		species_limit -= maxi(0, mini(3, floori(species_limit * 0.5)) - _count_zone(_sky))
	return same < species_limit and residents < profile.zone_limits[zone.habitat] and local < profile.local_limit


func _count_zone(zone: Zone) -> int:
	var count := 0
	for animal in animals:
		count += int(animal.zone == zone)
	return count


func _create(kind: StringName, zone: Zone, point: Vector2) -> Animal:
	var animal := Animal.new()
	animal.kind = kind
	animal.zone = zone
	animal.start = point
	animal.end = point
	animal.phase = rng.randf_range(0, TAU)
	animal.angle = rng.randf_range(-PI, PI)
	animal.born = clock
	animal.due = clock + rng.randf_range(1.5, 6.0)
	animal.sound_due = clock + rng.randf_range(3.0, 13.0)
	animals.append(animal)
	return animal


func _activity(kind: StringName) -> float:
	return profile.activity(kind, _weather.x, _weather.y, _weather.z)


func _populate(zone: Zone) -> void:
	zone.due = clock + rng.randf_range(5.0, 14.0)
	if zone.roof != null and zone.roof.modulate.a < 0.95:
		return
	var first := rng.randi_range(0, zone.kinds.size() - 1)
	for index in zone.kinds.size():
		var kind: StringName = zone.kinds[(index + first) % zone.kinds.size()]
		var p := zone.points[rng.randi_range(0, zone.points.size() - 1)]
		if rng.randf() >= _activity(kind) or not _room(kind, zone, p) or _threat(p).is_finite():
			continue
		_create(kind, zone, p)
		break


func _travel(animal: Animal, destination: Vector2, leaving: bool, pace := 1.0) -> void:
	animal.start = animal.point(clock)
	animal.end = destination
	animal.angle = animal.start.angle_to_point(destination)
	animal.began = clock
	animal.duration = maxf(0.22, animal.start.distance_to(destination) / (SPEED[animal.kind] * pace))
	animal.due = clock + animal.duration + rng.randf_range(1.5, 6.0)
	animal.leave = leaving
	if animal.bird() and animal.zone != _sky:
		sound.emit(&"wings", animal.start)


func _passage(flock := false) -> void:
	_sky.due = clock + rng.randf_range(21, 48)
	if not flock and rng.randf() >= _activity(&"finch"):
		return
	var angle := rng.randf_range(-PI, PI)
	var direction := Vector2.from_angle(angle)
	var center := _view.get_center().clamp(Vector2(250, 230), Vector2(2750, 1770))
	var length := clampf(_view.size.length() * 0.58, 510.0, 1700.0)
	var kind := &"crow" if rng.randf() < 0.35 else &"finch"
	var count := 1 if rng.randf() < 0.55 else rng.randi_range(2, 4)
	if flock:
		kind = &"finch"
		count = 3
		length = minf(length, 510.0)
	var pace := rng.randf_range(0.86, 1.29)
	for index in count:
		var offset := direction.orthogonal() * (index * 27.0) - direction * (index % 2 * 29.0)
		var start := center - direction * length + offset
		var end := center + direction * length + offset
		if _room(kind, _sky, end) and _room(kind, _sky, start):
			var bird := _create(kind, _sky, start)
			_travel(bird, end, true, pace + index * 0.008)


func disturb(point: Vector2) -> void:
	for index in _disturbances.size():
		var incident := _disturbances[index]
		if point.distance_to(Vector2(incident.x, incident.y)) < 76:
			_disturbances[index] = Vector3(point.x, point.y, clock + 5.0)
			return
	if _disturbances.size() >= 16:
		_disturbances.pop_front()
	_disturbances.append(Vector3(point.x, point.y, clock + 5.0))


func fighting_near(point: Vector2) -> bool:
	for incident in _disturbances:
		if point.distance_squared_to(Vector2(incident.x, incident.y)) < 190.0 * 190.0:
			return true
	return false


func _threat(point: Vector2) -> Vector2:
	for incident in _disturbances:
		var contact := Vector2(incident.x, incident.y)
		if point.distance_to(contact) < 155:
			return contact
	for unit in _moving:
		if point.distance_to(unit) < 54:
			return unit
	return Vector2.INF


func _observe(actor: Node) -> void:
	if actor is Node2D and actor.has_signal("died") and actor.has_signal("converted"):
		_residents[actor as Node2D] = true
		actor.died.connect(_forget, CONNECT_ONE_SHOT)
		actor.tree_exiting.connect(_forget.bind(actor), CONNECT_ONE_SHOT)


func _forget(actor: Node2D) -> void:
	_residents.erase(actor)


func _sample_movement() -> void:
	_moving.clear()
	for unit in _residents.keys() + _mission._owned_zombies():
		if is_instance_valid(unit) and unit.is_alive() and unit.interior_building == null and unit.velocity.length_squared() > 4:
			_moving.append(unit.global_position)


func offer_body(body: Node2D, point: Vector2) -> void:
	if rng.randf() >= profile.fly_chance:
		return
	for colony in animals:
		if colony.body != null and colony.end.distance_to(point) < profile.fly_spacing:
			return
	if not _room(&"flies", _remains, point):
		return
	var colony := _create(&"flies", _remains, point)
	colony.body = weakref(body)
	colony.born += rng.randf_range(profile.fly_delay.x, profile.fly_delay.y)
	colony.sound_due = colony.born + rng.randf_range(6, 14)


func _depart(animal: Animal, threat: Vector2) -> void:
	var point := animal.point(clock)
	var escape := threat.direction_to(point) if threat.is_finite() else Vector2.ZERO
	if escape.is_zero_approx():
		escape = Vector2.from_angle(rng.randf_range(-PI, PI))
	animal.zone.quiet_until = clock + rng.randf_range(profile.recovery_seconds.x, profile.recovery_seconds.y)
	_travel(animal, point + escape * (340.0 if animal.bird() else 32.0), true, 1.5 if animal.bird() else 2.0)


func _sample(animal: Animal) -> void:
	if animal.leave:
		if animal.progress(clock) >= 1.0:
			animals.erase(animal)
		return
	if animal.body != null:
		var body := animal.body.get_ref() as Node2D
		if not is_instance_valid(body) or not body.is_visible_in_tree() or body.is_queued_for_deletion() or body.is_alive():
			animals.erase(animal)
			return
		if clock < animal.born or _activity(animal.kind) <= 0.0:
			return
	else:
		var threat := _threat(animal.point(clock))
		var roof := animal.zone.roof
		if threat.is_finite() or _activity(animal.kind) <= 0.0 or (roof != null and roof.modulate.a < 0.95):
			_depart(animal, threat)
			return
		if animal.progress(clock) < 1.0:
			return
		if animal.kind == &"frog" and animal.duration > 0.0:
			animal.duration = 0.0
			if rng.randf() < 0.32:
				sound.emit(&"splash", animal.end)
		if clock >= animal.due:
			if rng.randf() < 0.16 or clock - animal.born > 55:
				_depart(animal, Vector2.INF)
				return
			var target := animal.zone.points[rng.randi_range(0, animal.zone.points.size() - 1)]
			if target != animal.end and _room(animal.kind, animal.zone, target, animal):
				_travel(animal, target, false, rng.randf_range(0.82, 1.21))
				return
			animal.due = clock + 2.0
	if clock >= animal.sound_due:
		animal.sound_due = clock + rng.randf_range(13, 30)
		if animal.kind in [&"crow", &"finch", &"hen", &"frog", &"flies"]:
			sound.emit(animal.kind, animal.end)


func _process(_delta: float) -> void:
	# On tactical pause the camera can still pan over the frozen world.
	var area := get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	if area != _view:
		_view = area
		queue_redraw()


func advance(delta: float, rain: float, wetness: float, darkness: float) -> void:
	clock += delta
	_weather = Vector3(rain, wetness, darkness)
	if clock >= _next_draw:
		_next_draw = clock + 1.0 / 40.0
		_view = get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
		queue_redraw()
	if clock < _next_sample:
		return
	_next_sample = clock + STEP
	for index in range(_disturbances.size() - 1, -1, -1):
		if _disturbances[index].z <= clock:
			_disturbances.remove_at(index)
	_sample_movement()
	for index in range(animals.size() - 1, -1, -1):
		_sample(animals[index])
	if _sky.due <= clock:
		_passage(_review_flock)
		_review_flock = false
	for zone in zones:
		if zone.due <= clock and zone.quiet_until <= clock:
			_populate(zone)


func _draw() -> void:
	draw_set_transform(Vector2.ZERO)
	var visible_area := _view.grow(35)
	for animal in animals:
		var p := animal.point(clock)
		if clock < animal.born or not visible_area.has_point(p):
			continue
		var alpha := smoothstep(0.0, 1.2, clock - animal.born)
		var t := animal.progress(clock)
		if animal.leave:
			alpha *= 1.0 - smoothstep(0.58, 1.0, t)
		var time := clock + animal.phase
		if animal.kind == &"flies":
			for i in 4:
				var turn := time * (4.7 + i) + i * 1.37
				var offset := Vector2(8 * sin(turn), 4.5 * cos(turn * 1.36) - 3)
				draw_circle(p + offset, 0.77, Color(0.09, 0.075, 0.04, alpha * _activity(&"flies")), true, -1, true)
		elif animal.kind == &"firefly":
			var pulse := alpha * _activity(&"firefly") * (0.50 + 0.47 * sin(time * 2.9))
			draw_circle(p, 3.2, Color(0.81, 0.92, 0.25, pulse * 0.17), true, -1, true)
			draw_circle(p, 0.94, Color(0.96, 1.0, 0.45, pulse), true, -1, true)
		else:
			var row: int = ROW[animal.kind]
			var flying := animal.bird() and t < 1.0
			if flying:
				row += 1
			var rate := 3.0
			if flying or row >= 8:
				rate = 34.0
			elif row == 7:
				time = t
				rate = 8.0
			elif t < 1.0:
				rate = 16.0
			var source := Rect2(Vector2(int(time * rate) % 8, row) * 64, Vector2(64, 64))
			var size := Vector2.ONE * 64.0 * float(SCALE[row])
			if flying:
				var altitude := 1.0 if animal.zone == _sky else sin(t * PI)
				draw_set_transform(p + Vector2(6, 32) * altitude, animal.angle)
				draw_texture_rect_region(ATLAS, Rect2(-size * 0.5, size), source, Color(0.04, 0.03, 0.02, alpha * 0.18 * altitude))
			elif row < 8:
				draw_set_transform(p + Vector2(0, 1), animal.angle, Vector2(1, 0.52))
				draw_circle(Vector2.ZERO, size.x * 0.23, Color(0.04, 0.03, 0.02, alpha * 0.43), true, -1, true)
			draw_set_transform(p, animal.angle)
			draw_texture_rect_region(ATLAS, Rect2(-size * 0.5, size), source, Color(0.96, 0.94, 0.88, alpha))
			draw_set_transform(Vector2.ZERO)
