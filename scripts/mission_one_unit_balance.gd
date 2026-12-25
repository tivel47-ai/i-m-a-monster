extends RefCounted

# Коэффициенты v0.4 к исходным профилям. В v0.3 частота атак и скорость
# в бою составляли 90% исходных значений, скорость бега — 85%.
const WALK_SPEED_FACTOR := 0.90
const COMBAT_SPEED_FACTOR := 0.90 * 0.85
const RUN_SPEED_FACTOR := 0.85 * 0.85
const ATTACK_INTERVAL_FACTOR := 1.15 / 0.90
const SHIELD := &"shield"
const SWORD := &"sword"
const SPEAR := &"spear"
const CROSSBOW := &"crossbow"

const ZOMBIES := {
	"": {"health": 180.0, "speed": 58.0 * WALK_SPEED_FACTOR, "damage": 21.0, "interval": 1.4 * ATTACK_INTERVAL_FACTOR, "infection": 0.08},
	"brute": {"health": 360.0, "speed": 38.0 * WALK_SPEED_FACTOR, "damage": 42.0, "interval": 2.4 * ATTACK_INTERVAL_FACTOR, "infection": 0.02},
	"hound": {"health": 115.0, "speed": 108.0 * WALK_SPEED_FACTOR, "damage": 15.0, "interval": 0.9 * ATTACK_INTERVAL_FACTOR, "infection": 0.06},
	"carrier": {"health": 230.0, "speed": 48.0 * WALK_SPEED_FACTOR, "damage": 13.0, "interval": 1.5 * ATTACK_INTERVAL_FACTOR, "infection": 0.16},
}

const HUMANS := {
	&"peasant": {"health": 75.0, "damage": 8.0, "interval": 1.4 * ATTACK_INTERVAL_FACTOR, "peaceful": 24.0 * WALK_SPEED_FACTOR,
		"tactical": 60.0, "fleeing": 95.0, "armed_damage": 15.0, "armed_interval": 1.2 * ATTACK_INTERVAL_FACTOR},
	&"artisan": {"health": 90.0, "damage": 10.0, "interval": 1.4 * ATTACK_INTERVAL_FACTOR, "peaceful": 25.0 * WALK_SPEED_FACTOR,
		"tactical": 60.0, "fleeing": 87.0, "armed_damage": 18.0, "armed_interval": 1.3 * ATTACK_INTERVAL_FACTOR},
	&"priest_guard": {"health": 180.0, "damage": 30.0, "interval": 1.0 * ATTACK_INTERVAL_FACTOR, "peaceful": 30.0 * WALK_SPEED_FACTOR, "tactical": 75.0},
	&"priest": {"health": 80.0, "damage": 0.0, "interval": 0.0, "peaceful": 22.0 * WALK_SPEED_FACTOR, "tactical": 65.0},
}

const GUARD_VARIANTS := {
	SHIELD: {"health": 140.0, "damage": 26.0, "interval": 1.1 * ATTACK_INTERVAL_FACTOR, "peaceful": 35.0 * WALK_SPEED_FACTOR, "tactical": 80.0,
		"pursuit_factor": 0.8},
	SWORD: {"health": 155.0, "damage": 28.0, "interval": 1.1 * ATTACK_INTERVAL_FACTOR, "peaceful": 35.0 * WALK_SPEED_FACTOR, "tactical": 80.0},
	SPEAR: {"health": 130.0, "damage": 32.0, "interval": 1.4 * ATTACK_INTERVAL_FACTOR, "peaceful": 35.0 * WALK_SPEED_FACTOR, "tactical": 75.0,
		"support_priority": 25.0},
	CROSSBOW: {"health": 100.0, "damage": 8.0, "interval": 1.6 * ATTACK_INTERVAL_FACTOR, "peaceful": 35.0 * WALK_SPEED_FACTOR, "tactical": 85.0,
		"ranged_damage": 40.0, "ranged_interval": 2.8 * ATTACK_INTERVAL_FACTOR, "ranged_distance": 200.0, "projectile_speed": 280.0},
}

const CROSSBOW_TACTICS := {
	"preferred_distance": 150.0,
	"disengage_distance": 60.0,
	"protection_radius": 150.0,
	"protection_offset": 35.0,
	"maneuver_interval": 4.0,
	"retreat_budget": 120.0,
	"quiet_seconds": 12.0,
	"minimum_gain": 10.0,
}
