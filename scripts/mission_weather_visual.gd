extends Node2D
## Rendering for the mission's shared weather. All state and clocks live in MissionAtmosphere.

const AIR := preload("res://scripts/mission_weather_air.gdshader")
const MIST := preload("res://scripts/mission_weather_mist.gdshader")
const PROP := preload("res://scripts/mission_weather_prop.gdshader")
const COVERAGE := preload("res://scripts/mission_terrain_distance.gd")
const SHELTER_TEXEL := 3.0

var _bounds: Rect2
var _air: Polygon2D
var _mist: MultiMeshInstance2D
var _roof := ShaderMaterial.new()
var _shelter: Image
var _mist_offset := Vector2.ZERO
var _rain_offset := Vector2.ZERO
var _dense_rain_offset := Vector2.ZERO
var _current_wetness := -1.0


func install(mission: Node2D, bounds: Rect2, noise: Texture2D, river: PackedVector2Array,
		groves: PackedVector2Array) -> void:
	_bounds = bounds
	var pixels := Vector2i((bounds.size / SHELTER_TEXEL).ceil())
	_shelter = Image.create_empty(pixels.x, pixels.y, false, Image.FORMAT_L8)
	_air = Polygon2D.new()
	_air.name = &"PrecipitationAndHaze"
	_air.z_as_relative = false
	_air.z_index = 4
	_air.polygon = PackedVector2Array([bounds.position, Vector2(bounds.end.x, bounds.position.y),
		bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	var air_material := ShaderMaterial.new()
	air_material.shader = AIR
	air_material.set_shader_parameter("map_start", bounds.position)
	air_material.set_shader_parameter("map_size", Vector2(pixels) * SHELTER_TEXEL)
	air_material.set_shader_parameter("noise_map", noise)
	_air.material = air_material
	add_child(_air)
	_install_mist(mission.get_node("VillagePointsOfInterest"), river, groves, noise)
	_roof.shader = PROP
	_roof.set_shader_parameter("surface_kind", 1)
	mission.ready.connect(_bind_buildings.bind(mission), CONNECT_ONE_SHOT)


func render(delta: float, clock: float, rain: float, wetness: float, fog: float,
		wind: Vector2, strength: float) -> void:
	_mist_offset += wind * lerpf(3.0, 17.0, strength) * delta
	var raining := rain > 0.005
	_air.visible = raining or fog > 0.003
	if _air.visible:
		var air := _air.material as ShaderMaterial
		if raining:
			var rain_wind := wind * strength
			var lean := rain_wind.x * 0.85
			var fall := Vector2(lean, 1.0) * delta
			# Accumulate travel so changing the wind affects only this frame's displacement.
			_rain_offset += fall * (340.0 + rain_wind.y * 120.0)
			_dense_rain_offset += fall * (455.0 + rain_wind.y * 180.0)
			air.set_shader_parameter("rain_offset", _rain_offset)
			air.set_shader_parameter("dense_rain_offset", _dense_rain_offset)
			air.set_shader_parameter("rain_lean", lean)
		air.set_shader_parameter("mist_offset", _mist_offset)
		air.set_shader_parameter("rain", rain)
		air.set_shader_parameter("fog", fog)
	var local_density := (0.095 + fog * 0.48 + wetness * (1.0 - rain) * 0.11) * (1.0 - strength * 0.54)
	var mist := _mist.material as ShaderMaterial
	mist.set_shader_parameter("density", local_density)
	mist.set_shader_parameter("mist_offset", _mist_offset)
	_roof.set_shader_parameter("weather_rain", rain)
	if raining:
		_roof.set_shader_parameter("weather_time", clock)
	if not is_equal_approx(wetness, _current_wetness):
		_current_wetness = wetness
		_roof.set_shader_parameter("weather_wetness", wetness)


func _bind_buildings(mission: Node2D) -> void:
	var to_texel := Transform2D(0.0, Vector2.ONE / SHELTER_TEXEL, 0.0, -_bounds.position / SHELTER_TEXEL)
	for building: InteractiveBuilding in mission.buildings:
		var world_outline := building.layout.global_transform * building.layout.outline
		var expanded := Geometry2D.offset_polygon(world_outline, 3.0)
		for outline in expanded:
			COVERAGE.rasterize_coverage(_shelter, to_texel * outline)
	var air := _air.material as ShaderMaterial
	air.set_shader_parameter("shelter_map", ImageTexture.create_from_image(_shelter))

	var buildings := mission.get_node("NavigationRegion2D/Buildings")
	for exterior: Node2D in buildings.find_children("Exterior", "Node2D", true, false):
		_register_exterior(exterior)
		# The carpenter uses a plain Exterior parent for the roof sprite.
		if not (exterior is Sprite2D or exterior is Polygon2D):
			for child in exterior.get_children():
				_register_exterior(child)


func _register_exterior(item: Node) -> void:
	var bounds := Rect2()
	if item is Sprite2D and item.texture != null and item.material == null:
		bounds = item.global_transform * item.get_rect()
	elif item is Polygon2D and item.texture != null and item.material == null and item.polygon.size() > 2:
		var polygon: PackedVector2Array = item.global_transform * item.polygon
		bounds.position = polygon[0]
		for vertex in polygon:
			bounds = bounds.expand(vertex)
	else:
		return
	item.material = _roof
	item.set_instance_shader_parameter("roof_cutoff", bounds.position.y + bounds.size.y * 0.76)


func _install_mist(points: Node, river: PackedVector2Array, groves: PackedVector2Array,
		noise: Texture2D) -> void:
	var patches: Array[Vector4] = []
	for center in groves:
		patches.append(Vector4(center.x, center.y + 19.0, 360.0, 188.0))
	var cemetery: Vector2 = points.get_node("Cemetery").global_position
	patches.append(Vector4(cemetery.x, cemetery.y, 470.0, 282.0))
	var fields: Vector2 = points.get_node("FieldsWest").global_position
	patches.append(Vector4(fields.x + 62.0, fields.y + 132.0, 310.0, 142.0))
	for row in range(135, int(_bounds.size.y), 290):
		var y := _bounds.position.y + float(row)
		var banks := _river_crossing(river, y)
		if banks.y > banks.x:
			patches.append(Vector4(lerpf(banks.x, banks.y, 0.28), y, 288.0, 386.0))
	_mist = MultiMeshInstance2D.new()
	_mist.name = &"LocalMist"
	_mist.z_as_relative = false
	_mist.z_index = 0
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.mesh = quad
	batch.instance_count = patches.size()
	for index in patches.size():
		var patch := patches[index]
		var angle := -0.17 + float(index % 5) * 0.07
		batch.set_instance_transform_2d(index,
			Transform2D(angle, Vector2(patch.z, patch.w), 0.0, Vector2(patch.x, patch.y)))
		batch.set_instance_color(index, Color(1.0, 1.0, 1.0, 0.76 + float(index % 3) * 0.10))
	_mist.multimesh = batch
	var mist_material := ShaderMaterial.new()
	mist_material.shader = MIST
	mist_material.set_shader_parameter("noise_map", noise)
	_mist.material = mist_material
	add_child(_mist)


static func _river_crossing(outline: PackedVector2Array, y: float) -> Vector2:
	var left := INF
	var right := -INF
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		if y >= minf(a.y, b.y) and y < maxf(a.y, b.y):
			var x := lerpf(a.x, b.x, (y - a.y) / (b.y - a.y))
			left = minf(left, x)
			right = maxf(right, x)
	return Vector2(left, right)
