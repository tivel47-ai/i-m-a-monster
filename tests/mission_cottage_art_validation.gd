extends SceneTree

const MISSION := preload("res://scenes/village_simulation_map.tscn")
const PAINTED_HOUSES := [&"Cottage01", &"Cottage02", &"Cottage03", &"Cottage04", &"Cottage05",
	&"Cottage06", &"Cottage07", &"Cottage08", &"Farmhouse12"]

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_validate")


func _validate() -> void:
	var mission := MISSION.instantiate() as Node2D
	root.add_child(mission)
	var houses := get_nodes_in_group("simulation_houses")
	_check(houses.size() == 12, "Mission 1 has 12 residential houses")
	var textures: Dictionary[String, bool] = {}
	var layouts: Array[BuildingInterior] = []
	for house: StaticBody2D in houses:
		var building := house.get_node("InteractiveBuilding") as InteractiveBuilding
		var layout := building.layout
		var exterior := layout.exterior_art as Sprite2D
		var door := exterior.get_node_or_null("DoorPanel") as Polygon2D if exterior != null else null
		var label := String(house.name)
		_check(exterior != null and door != null, label + " has an exterior and animated door")
		if exterior == null or door == null:
			continue
		var door_material := door.material as ShaderMaterial
		_check(door_material != null and door_material.get_shader_parameter(&"single_leaf") == true,
			label + " uses one leaf hinged at the left jamb")
		var texture_path := exterior.texture.resource_path
		_check(not textures.has(texture_path), label + " has its own exterior art")
		textures[texture_path] = true
		var image := exterior.texture.get_image()
		_check(image.get_width() > 200 and image.get_height() > 200 and image.get_pixel(0, 0).a < 0.02,
			label + " has a full-resolution transparent sprite")
		_check(is_zero_approx(exterior.global_rotation)
			and is_equal_approx(exterior.global_scale.x, exterior.global_scale.y),
			label + " keeps verticals upright with uniform sprite scale")
		_check(exterior.get_parent().name == &"FacadeDepth" and exterior.z_index == 0,
			label + " sorts its exterior at the building foundation")
		var sill := door.to_global((door.polygon[0] + door.polygon[3]) * 0.5)
		_check(sill.distance_to(layout.to_global(layout.entrance)) < 0.25,
			label + " aligns the art with the existing gameplay threshold")
		_check(building.door_closed and not layout.exterior_door.initially_open
			and is_zero_approx(float(layout.exterior_door.get_instance_shader_parameter(&"opening")))
			and not layout.door_shape.disabled,
			label + " starts with a closed visual and physical door")
		var smoke := exterior.get_node_or_null("ChimneySmoke") as Polygon2D
		_check(smoke != null and smoke.material.shader.resource_path.ends_with("/chimney_smoke.gdshader")
			and image.get_pixelv(Vector2i(smoke.position)).a > 0.9,
			label + " reuses the smoke shader over its roof")
		var interior := layout.get_node("InteriorArt") as Node2D
		layout.set_roof_alpha(0.0)
		_check(is_zero_approx(exterior.modulate.a) and is_equal_approx(interior.modulate.a, 1.0),
			label + " fades the exterior and reveals the interior")
		if house.name in PAINTED_HOUSES:
			_validate_painted_cutaway(label, layout, interior)
		else:
			_check(not interior.has_node("InteriorCutaway"), label + " keeps its existing interior")
		layout.set_roof_alpha(1.0)
		layout.set_blocked(true, true)
		layouts.append(layout)

	await create_timer(0.45).timeout
	for layout in layouts:
		var door := layout.exterior_door
		_check(is_zero_approx(float(door.get_instance_shader_parameter(&"opening"))),
			"Closed cottage door finishes its swing")
		layout.set_blocked(false, false)
		_check(not door.get_instance_shader_parameter(&"intact")
			and is_equal_approx(float(door.get_instance_shader_parameter(&"opening")), 1.0),
			"Broken cottage door clears the opening")
	var camera := mission.get_node("Camera2D")
	camera._set_zoom_level(camera.max_zoom)
	await create_timer(0.35).timeout
	_check(layouts.all(func(layout): return is_zero_approx(layout.roof_alpha())),
		"Camera zoom reveals the cottage interiors")
	camera._set_zoom_level(camera.min_zoom)
	await create_timer(0.35).timeout
	_check(layouts.all(func(layout): return is_equal_approx(layout.roof_alpha(), 1.0)),
		"Zooming out covers the cottage interiors again")
	print("Mission 1 cottage art: %d/%d checks passed" % [checks - failures, checks])
	quit(0 if failures == 0 else 1)


func _validate_painted_cutaway(label: String, layout: BuildingInterior, interior: Node2D) -> void:
	var cutaway := interior.get_node_or_null("InteriorCutaway") as Sprite2D
	_check(cutaway != null and cutaway.visible
		and cutaway.texture.resource_path.ends_with("/cottage_%s_interior.png" % label.right(2)),
		label + " reveals its own approved painted interior")
	if cutaway == null:
		return
	_check(is_zero_approx(cutaway.global_rotation)
		and is_equal_approx(cutaway.global_scale.x, cutaway.global_scale.y),
		label + " preserves the painted perspective and uniform scale")
	var painted_sill := Vector2(606, 929) if label == "Cottage04" else -cutaway.offset
	_check(cutaway.to_global(painted_sill + cutaway.offset).distance_to(layout.to_global(layout.entrance)) < 0.1,
		label + " registers its painted sill at the existing physical entrance")
	layout.set_roof_alpha(0.4)
	_check(is_equal_approx(interior.modulate.a, 0.6)
		and is_equal_approx(layout.door_visual.modulate.a, 0.6)
		and is_equal_approx(layout.exterior_art.modulate.a, 0.4),
		label + " crossfades the cutaway and both door presentations")
	_check(not layout._entrance_marker.visible and layout.door_visual.visible,
		label + " shows the closed leaf on the painted sill without a second marker")
	layout.set_blocked(false, false)
	_check(not layout.door_visual.visible and layout.door_shape.disabled,
		label + " removes the visual leaf and its blocking slab on breach")
	var decals := layout.combat_fluid_layer()
	_check(decals.get_parent().clip_children == CanvasItem.CLIP_CHILDREN_ONLY,
		label + " clips floor effects without drawing over the paint")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
