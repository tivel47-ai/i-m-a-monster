extends Resource
## Counts include fading animals and pending fly colonies. Each route is one local zone.

@export_range(0, 80) var total := 36
@export var species := {&"crow": 5, &"finch": 8, &"butterfly": 6, &"dragonfly": 4,
	&"frog": 5, &"rat": 3, &"squirrel": 3, &"hen": 5, &"firefly": 8, &"flies": 4}
@export var zone_limits := {&"cemetery": 3, &"grove": 3, &"field": 4, &"bank": 4,
	&"yard": 3, &"square": 2, &"roof": 1, &"sky": 4, &"remains": 4}
@export_range(1, 10) var local_limit := 5
@export var local_radius := 115.0
@export var fly_spacing := 165.0
@export var fly_delay := Vector2(8, 18)
@export var fly_chance := 0.42
@export var insect_rain_limit := 0.48
@export var bird_rain_limit := 0.82
@export var firefly_darkness := 0.67
@export var recovery_seconds := Vector2(9, 21)
@export var sound_gap := Vector2(3.5, 7.0)


func activity(kind: StringName, rain: float, wet: float, dark: float) -> float:
	match kind:
		&"crow", &"finch":
			return 1.0 - smoothstep(0.18, bird_rain_limit, rain)
		&"butterfly", &"dragonfly":
			return (1.0 - smoothstep(0.05, insect_rain_limit, rain)) * (1.0 - dark * 0.56)
		&"frog":
			return clampf(0.32 + wet + rain, 0.0, 1.0)
		&"firefly":
			return smoothstep(firefly_darkness, firefly_darkness + 0.12, dark) * (1.0 - smoothstep(0.25, 0.67, rain))
		&"flies":
			return 1.0 - smoothstep(0.42, 0.90, rain)
		_:
			return 1.0 - smoothstep(0.32, 1.0, rain) * 0.9
