class_name BuildingRules
extends Resource

@export_group("Door")
@export_range(1.0, 1000.0) var initial_door_hp := 75.0
@export_range(0.1, 100.0) var build_per_second := 10.0
@export_range(0.0, 1.0) var second_worker_efficiency := 0.6
@export_range(0.1, 4.0) var crossing_clearance := 0.5

@export_group("Recovery")
@export_range(0.0, 60.0) var recovery_seconds := 5.0
@export_range(0.0, 100.0) var healing_per_second := 1.0

@export_group("Roof")
@export_range(0.0, 1.0) var reveal_at_zoom_fraction := 0.85
@export_range(0.1, 20.0) var roof_fade_speed := 6.0
