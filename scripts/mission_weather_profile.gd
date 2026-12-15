extends Resource
## Defaults for Mission 01. Weather selection is independent of the gust scheduler.

enum Weather { CLEAR, CLOUDY, FOGGY, LIGHT_RAIN, MODERATE_RAIN, HEAVY_RAIN, THUNDERSTORM }

const IDS: Array[StringName] = [&"clear", &"cloudy", &"foggy", &"light-rain",
	&"moderate-rain", &"heavy-rain", &"thunderstorm"]
# Cloud cover, rainfall, fog and minimum wind, all on a 0–1 scale.
const CONDITIONS := [
	Vector4(0.13, 0.0, 0.0, 0.0),
	Vector4(0.75, 0.0, 0.02, 0.09),
	Vector4(0.58, 0.0, 0.92, 0.0),
	Vector4(0.55, 0.30, 0.02, 0.12),
	Vector4(0.76, 0.61, 0.06, 0.23),
	Vector4(0.89, 0.90, 0.16, 0.34),
	Vector4(0.97, 1.0, 0.17, 0.53),
]

@export var initial_weights := PackedFloat32Array([30, 25, 15, 15, 9, 4, 2])
@export var change_interval := Vector2(300.0, 600.0)
@export var transition_duration := Vector2(20.0, 60.0)
@export_range(0.0, 1.0) var change_chance := 0.55
@export_range(0.0, 4.0) var transition_distance_bias := 0.65


func select_weather(rng: RandomNumberGenerator, previous := -1) -> int:
	var weights := PackedFloat32Array()
	for index in IDS.size():
		var weight := maxf(initial_weights[index], 0.0) if index < initial_weights.size() else 0.0
		if previous >= 0:
			weight /= 1.0 + transition_distance_bias * absf(index - previous)
		weights.append(0.0 if index == previous else weight)
	if weights.count(0.0) == weights.size():
		return maxi(previous, Weather.CLEAR)
	return rng.rand_weighted(weights)


static func sample_time(rng: RandomNumberGenerator, limits: Vector2) -> float:
	var shortest := maxf(0.05, minf(limits.x, limits.y))
	return rng.randf_range(shortest, maxf(shortest, maxf(limits.x, limits.y)))
