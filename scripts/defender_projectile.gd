extends Node2D
## Straight, non-homing shot. Layer 8 (friendly residents) is deliberately excluded.
const BARRICADE = preload("res://scripts/last_stand_barricade.gd")
const ART = preload("res://scripts/civilian_equipment_visual.gd")
const CIVILIAN_BLOCKERS := 1 | BARRICADE.MONSTER_OBSTACLE | BuildingInterior.ACCESS_LAYER
const ARROW_FLIGHT_SIZE := Vector2(15.5, 3.0) * ART.BOW_ARROW_SCALE
const BOLT_SIZE := Vector2(9.0, 2.0)

signal impacted(weapon: StringName, world_point: Vector2, monster: Node2D)
signal obstacle_impacted(world_point: Vector2)

var weapon: StringName
var direction: Vector2
var damage: float
var speed: float = 280.0
var remaining: float = 150.0
var interior_building: Node
var low_cover: Array[RID] = []
var display_origin_offset := Vector2.ZERO
var display_convergence_distance := 1.0
var bow_launch_size := Vector2.ZERO
var bow_launch_angle := 0.0
var _distance_traveled := 0.0

func _ready() -> void:
	z_index = 3
	rotation = direction.angle()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	queue_redraw()

func _draw() -> void:
	var progress := minf(_distance_traveled / display_convergence_distance, 1.0)
	if weapon == &"hunting_bow":
		progress = smoothstep(0.0, 1.0, progress)
	var display_position := display_origin_offset.rotated(-rotation) * (1.0 - progress)
	match weapon:
		&"sling":
			draw_texture_rect(ART.STONE, Rect2(display_position - Vector2(1.8, 1.6), Vector2(3.6, 3.2)), false)
			return
		&"hunting_bow":
			var size := ARROW_FLIGHT_SIZE
			var angle := 0.0
			if bow_launch_size != Vector2.ZERO:
				size = bow_launch_size.lerp(size, progress)
				angle = lerp_angle(bow_launch_angle - rotation, 0.0, progress)
			draw_set_transform(display_position, angle)
			draw_texture_rect(ART.ARROW, Rect2(-size * 0.5, size), false)
			return
	draw_texture_rect(ART.ARROW, Rect2(display_position - Vector2(3.0, BOLT_SIZE.y * 0.5), BOLT_SIZE), false)

func _physics_process(delta: float) -> void:
	var distance = minf(speed * delta, remaining)
	var end = global_position + direction * distance
	var ray = PhysicsRayQueryParameters2D.create(global_position, end, 1 | 2)
	if not weapon.is_empty():
		ray.collision_mask = CIVILIAN_BLOCKERS | 2
		ray.exclude = low_cover
	var hit = get_world_2d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		var body = hit.collider
		var monster: Node2D
		if body.is_in_group("player_units") and body.interior_building == interior_building and body.is_alive():
			monster = body
			body.take_damage(damage, direction)
		elif not body.is_in_group("player_units"):
			obstacle_impacted.emit(hit.position)
		impacted.emit(weapon, hit.position, monster)
		queue_free()
		return
	global_position = end
	remaining -= distance
	if (display_origin_offset != Vector2.ZERO or bow_launch_size != Vector2.ZERO) \
			and _distance_traveled < display_convergence_distance:
		_distance_traveled += distance
		queue_redraw()
	if remaining <= 0.0: queue_free()
