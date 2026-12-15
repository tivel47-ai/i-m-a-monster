extends MultiMeshInstance2D
## Bounded decorative leaves. The camera only influences where new leaves enter.

const LEAF := preload("res://scripts/mission_wind_leaf.gdshader")
const MAX_LEAVES := 40
const COLORS := [Color("#be9551"), Color("#8d783d"), Color("#b16e37"), Color("#9b9b57")]

class Leaf:
	var position: Vector2
	var age := 0.0
	var lifetime: float
	var size: float
	var phase: float
	var spin: float
	var drift: float
	var color: Color

var _leaves: Array[Leaf] = []
var _rng := RandomNumberGenerator.new()
var _spawn_credit := 0.0


func _ready() -> void:
	z_as_relative = false
	z_index = 4
	var quad := QuadMesh.new()
	quad.size = Vector2(3.8, 2.2)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = MAX_LEAVES
	multimesh.visible_instance_count = 0
	var leaf_material := ShaderMaterial.new()
	leaf_material.shader = LEAF
	material = leaf_material


func advance(delta: float, wind: Vector2, strength: float) -> void:
	var crosswind := wind.orthogonal()
	var speed := lerpf(19.0, 245.0, strength)
	_spawn_credit += delta * (0.05 + 2.0 * strength + 7.2 * pow(strength, 3.0))
	if _spawn_credit >= 1.0:
		_spawn_credit = fmod(_spawn_credit, 1.0)
		_spawn(wind, crosswind, strength)
	for index in range(_leaves.size() - 1, -1, -1):
		var leaf := _leaves[index]
		leaf.age += delta
		if leaf.age >= leaf.lifetime:
			_leaves.remove_at(index)
	for index in _leaves.size():
		var leaf := _leaves[index]
		var flutter := leaf.age * 7.5 + leaf.phase
		leaf.position += (wind * speed * leaf.drift + crosswind * sin(flutter) * 32.0) * delta
		var angle := wind.angle() + 0.48 * sin(flutter) + leaf.age * leaf.spin + leaf.phase
		var roll := 0.25 + 0.75 * absf(cos(flutter * 0.68))
		var transform := Transform2D(angle, Vector2(leaf.size, leaf.size * roll), 0.0, leaf.position)
		multimesh.set_instance_transform_2d(index, transform)
		var color := leaf.color
		color.a *= smoothstep(0.0, 0.36, leaf.age) * smoothstep(0.0, 0.66, leaf.lifetime - leaf.age)
		multimesh.set_instance_color(index, color)
	multimesh.visible_instance_count = _leaves.size()


func _spawn(wind: Vector2, crosswind: Vector2, strength: float) -> void:
	var viewport := get_viewport()
	var view := get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	var point := view.position + view.size * Vector2(_rng.randf(), _rng.randf())
	var cluster_size := _rng.randi_range(1, 3) if strength > 0.76 and _rng.randf() < 0.32 else 1
	for index in mini(cluster_size, MAX_LEAVES - _leaves.size()):
		var leaf := Leaf.new()
		leaf.position = to_local(point - wind * (36.0 + index * 21.0)
			+ crosswind * _rng.randf_range(-32.0, 32.0))
		leaf.lifetime = _rng.randf_range(1.7, 3.6)
		leaf.size = _rng.randf_range(0.66, 1.26)
		leaf.phase = _rng.randf_range(0.0, TAU)
		leaf.spin = _rng.randf_range(-3.2, 3.2)
		leaf.drift = _rng.randf_range(0.67, 1.12)
		leaf.color = COLORS[_rng.randi_range(0, COLORS.size() - 1)]
		leaf.color.a = _rng.randf_range(0.63, 0.94)
		_leaves.append(leaf)
