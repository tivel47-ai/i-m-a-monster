extends RefCounted

## One position snapshot per mission and due physics step. No unit references survive the query.
class Grid:
	var _frame := -1
	var _cells := {}
	var _centers := {}
	var _width: float

	func _cell(point: Vector2) -> Vector2i:
		return Vector2i((point / _width).floor())

	func _rebuild(actor: Node2D, fraction: float) -> void:
		_frame = Engine.get_physics_frames()
		_width = actor.UNIT_VISION.ZOMBIE_RADIUS * fraction
		var catalog = actor.PROGRESSION.UNITS
		_cells.clear()
		_centers.clear()
		for unit in actor.get_parent()._owned_zombies():
			if not unit is CharacterBody2D or not "zombie_form" in unit:
				continue
			if catalog.form_key(unit.zombie_form, unit.is_brute) != catalog.BASIC:
				continue
			var point: Vector2 = unit.global_position
			_centers[unit.get_instance_id()] = point
			var key := _cell(point)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(point)

	func count(actor: Node2D, radius: float, limit: int, fraction: float) -> int:
		if radius <= 0.0 or limit <= 0:
			return 0
		if _frame != Engine.get_physics_frames() or not Engine.is_in_physics_frame():
			_rebuild(actor, fraction)
		var id := actor.get_instance_id()
		if not _centers.has(id):
			return 0
		var center: Vector2 = _centers[id]
		var first := _cell(center - Vector2.ONE * radius)
		var last := _cell(center + Vector2.ONE * radius)
		var squared := radius * radius
		# The snapshot includes the actor exactly once, even for coincident centers.
		var matches := 0
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var key := Vector2i(x, y)
				if not _cells.has(key):
					continue
				for point: Vector2 in _cells[key]:
					var distance := center.distance_squared_to(point)
					if distance <= squared or is_equal_approx(distance, squared):
						matches += 1
						if matches > limit:
							return limit
		return matches - 1


var allies := 0
var outgoing := 0.0
var reduction := 0.0
var _elapsed := 0.0
var _data: Dictionary


func on_living(runtime) -> void:
	_reset(runtime)
	_data = runtime.definition(runtime.CATALOG.HORDE_FURY).parameters


func on_death(runtime) -> void:
	_reset(runtime)


func on_shutdown(runtime) -> void:
	_reset(runtime)


func _reset(runtime) -> void:
	_elapsed = 0.0
	if allies != 0:
		runtime.actor.set_horde_fury_glow(0.0)
	allies = 0
	outgoing = 0.0
	reduction = 0.0


func update(runtime, delta: float) -> void:
	var actor = runtime.actor
	var catalog = runtime.CATALOG
	if not actor.is_in_group("player_units") or catalog.form_key(actor.zombie_form, actor.is_brute) != catalog.BASIC:
		_reset(runtime)
		return
	var interval: float = _data.interval_seconds
	_elapsed += delta
	if _elapsed + 0.0000001 < interval:
		return
	# A long step samples the current world once and retains the fractional remainder.
	_elapsed = fposmod(_elapsed, interval) if _elapsed >= interval else 0.0
	var nearby := 0
	var mission: Node = actor.get_parent()
	if actor.unit_vision != null and mission.has_method("_owned_zombies"):
		if mission.horde_fury_grid == null:
			mission.horde_fury_grid = Grid.new()
		var radius: float = actor.unit_vision.radius * _data.vision_fraction
		nearby = mission.horde_fury_grid.count(actor, radius, _data.maximum_allies, _data.vision_fraction)
	if nearby == allies:
		return
	allies = nearby
	outgoing = minf(allies * _data.outgoing_per_ally, _data.maximum_outgoing)
	reduction = minf(allies * _data.reduction_per_ally, _data.maximum_reduction)
	actor.set_horde_fury_glow(outgoing / _data.maximum_outgoing)


func outgoing_damage(runtime, amount: float) -> float:
	if outgoing == 0.0:
		return amount
	return amount + runtime.actor.base_attack_damage() * outgoing


func incoming_reduction(_runtime, current: float, _ranged: bool) -> float:
	return current + reduction
