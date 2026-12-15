extends RefCounted

const ATLAS := preload("res://assets/maps/mission_01/field_crops.png")
const UNIT_FEET_Y := preload("res://scripts/peasant_visual.gd").FEET_Y

enum Crop { WHEAT, WHEAT_LEANING, STUBBLE, SHEAF, CABBAGE, CABBAGE_OPEN, LEEK, TURNIP }

const REGIONS := [
	Rect2(8, 29, 112, 70), Rect2(136, 29, 112, 69),
	Rect2(264, 30, 112, 68), Rect2(411, 8, 74, 112),
	Rect2(8, 144, 112, 95), Rect2(136, 147, 112, 90),
	Rect2(264, 156, 112, 71), Rect2(392, 158, 112, 68),
]
const SIZES := [
	Vector2(21, 23), Vector2(21, 23), Vector2(12, 8), Vector2(16, 24),
	Vector2(23, 19), Vector2(22, 19), Vector2(21, 17), Vector2(25, 16),
]
const CONTACT_HEIGHTS := [0.93, 0.93, 0.84, 0.92, 0.58, 0.58, 0.88, 0.60]
const GARDEN_ROWS := {
	&"Garden0": [Crop.CABBAGE, Crop.LEEK, Crop.TURNIP],
	&"Garden3": [Crop.LEEK, Crop.TURNIP, Crop.LEEK],
	&"Garden7": [Crop.TURNIP, Crop.CABBAGE, Crop.CABBAGE],
}


static func row_spacing(plot_name: StringName) -> float:
	match plot_name:
		&"WestField":
			return 14.0
		&"EastField", &"Vegetables", &"SouthField":
			return 28.0
		_:
			return 17.0


static func add_plot(parent: Node2D, plot_name: StringName, outline: PackedVector2Array,
		across: Vector2, wind: ShaderMaterial) -> Vector2:
	var bounds := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(point)
	var along := Vector2(across.y, across.x)
	var spacing := row_spacing(plot_name)
	var small_garden := GARDEN_ROWS.has(plot_name)
	var along_step := 19.0 if plot_name == &"WestField" else (17.0 if small_garden else 29.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(plot_name)
	var plot := Node2D.new()
	plot.name = plot_name
	plot.y_sort_enabled = true
	parent.add_child(plot)

	for row in range(floori(bounds.size.dot(across) / spacing)):
		var row_start := bounds.position + across * ((row + 0.52) * spacing)
		var stagger := rng.randf_range(-0.15, 0.15)
		for slot in range(ceili(bounds.size.dot(along) / along_step)):
			var point := row_start + along * ((slot + 0.5 + stagger) * along_step)
			point += Vector2(rng.randf_range(-1.7, 1.7), rng.randf_range(-1.9, 1.9))
			var relative := (point - bounds.position) / bounds.size
			var size_factor := rng.randf_range(0.84, 1.10)
			var crop: Crop
			match plot_name:
				&"WestField":
					# Stagger pairs along the furrows so the tops leave some soil between bands.
					point.y -= float(slot % 2) * 3.0
					var harvest_edge := 0.64 + 0.047 * sin(relative.y * 13.0)
					if relative.x < harvest_edge:
						crop = Crop.WHEAT if rng.randf() < 0.53 else Crop.WHEAT_LEANING
					else:
						if relative.x > 0.76 and absf(relative.y - 0.40) < 0.055:
							continue # Leave a clear headland opposite the gap in the fence.
						if rng.randf() < 0.18:
							continue
						crop = Crop.STUBBLE
				&"EastField":
					crop = Crop.CABBAGE if rng.randf() < 0.53 else Crop.CABBAGE_OPEN
					if relative.y > 0.72:
						if rng.randf() < 0.24:
							continue
						size_factor *= 0.55
				&"Vegetables":
					crop = Crop.LEEK
				&"SouthField":
					crop = Crop.TURNIP
					if relative.x > 0.66:
						if slot % 2 == 0:
							continue
						size_factor *= 0.37
				_:
					if not small_garden:
						continue
					crop = GARDEN_ROWS[plot_name][row % 3]
					size_factor *= 0.68
			_place_crop(plot, point, outline, crop, size_factor, rng, wind)

	if plot_name == &"WestField":
		_place_crop(plot, bounds.position + bounds.size * Vector2(0.68, 0.72),
			outline, Crop.SHEAF, 1.0, rng, wind)
	return bounds.position


static func _place_crop(plot: Node2D, point: Vector2, outline: PackedVector2Array,
		crop: Crop, size_factor: float, rng: RandomNumberGenerator, wind: ShaderMaterial) -> void:
	var size: Vector2 = SIZES[crop] * size_factor
	# Check the footprint, with extra room for the wheat tops to lean in the wind.
	var margin := Vector2(size.x * 0.47, size.y * 0.28)
	for offset in [Vector2.ZERO, Vector2(-margin.x, 0), Vector2(margin.x, 0),
			Vector2(0, -margin.y), Vector2(0, margin.y)]:
		if not Geometry2D.is_point_in_polygon(point + offset, outline):
			return
	var frame: Rect2 = REGIONS[crop]
	var sprite := Sprite2D.new()
	sprite.texture = ATLAS
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	sprite.region_rect = frame
	sprite.position = plot.to_local(point)
	sprite.scale = size / frame.size
	sprite.offset.y = (0.5 - CONTACT_HEIGHTS[crop]) * frame.size.y
	sprite.flip_h = rng.randf() < 0.5
	var shade := rng.randf_range(0.80, 1.0)
	var tint := Color(0.90, 0.88, 0.80) if crop <= Crop.SHEAF else Color(0.83, 0.94, 0.95)
	sprite.modulate = tint * Color(shade, shade, shade)
	if crop in [Crop.WHEAT, Crop.WHEAT_LEANING]:
		# Sort the roots against the units' feet. The sprite origin stays at the roots for the wind shader.
		var depth_anchor := Node2D.new()
		depth_anchor.position = sprite.position - Vector2(0, UNIT_FEET_Y)
		depth_anchor.z_index = 1
		sprite.position = Vector2(0, UNIT_FEET_Y)
		sprite.material = wind
		plot.add_child(depth_anchor)
		depth_anchor.add_child(sprite)
	else:
		plot.add_child(sprite)
