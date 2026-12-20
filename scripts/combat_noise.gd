extends RefCounted
## Unconfirmed outdoor sounds. One instance per mission, independent of audio playback.

const MELEE := 100.0
const CROSSBOW := 120.0
const CRY := 140.0
const CELL_SIZE := 48.0
const REPEAT_SECONDS := 1.0
const RESIDENT_MASK := 8

var _recent: Dictionary[Vector3i, float] = {}
var _cleanup_at := 0.0
var _circle := CircleShape2D.new()
var _query := PhysicsShapeQueryParameters2D.new()
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_query.shape = _circle
	_query.collision_mask = RESIDENT_MASK


func emit_from(source: Node2D, radius: float) -> void:
	var defense = source.defense
	if is_instance_valid(source.interior_building) or defense.alert.level >= defense.alert.Level.ALARM:
		return
	var now: float = defense.elapsed
	var origin := source.global_position
	# Merge repeated impacts, but never let a quieter impact suppress a cry.
	if now >= _cleanup_at:
		for key in _recent.keys():
			if _recent[key] <= now:
				_recent.erase(key)
		_cleanup_at = now + REPEAT_SECONDS
	var cell := Vector2i((origin / CELL_SIZE).floor())
	var bucket := Vector3i(cell.x, cell.y, int(radius))
	if _recent.get(bucket, 0.0) > now:
		return
	_recent[bucket] = now + REPEAT_SECONDS
	_circle.radius = radius
	_query.transform = Transform2D(0.0, origin)
	# Dense crowds may exceed the combat target query's 64 bodies.
	for hit in source.get_world_2d().direct_space_state.intersect_shape(_query, 1024):
		var listener = hit.collider
		if listener == source or not listener.is_in_group(&"civilian_warning_receivers"):
			continue
		if listener.defense == defense and origin.distance_squared_to(listener.global_position) <= radius * radius:
			listener.local_warning.hear_noise(origin, _rng)
