extends RefCounted

const PROGRESSION := preload("res://scripts/zombie_progression.gd")
const INITIAL_CHARGES := PROGRESSION.BASE_INFECTION_CHARGES
const DURATION := float(PROGRESSION.BASE_INCUBATION_SECONDS)
const KILLS_PER_CHARGE := 5
const TARGET_ROLES := ["peasant", "artisan"]

var initial_charges: int
var incubation_seconds: float
var charges: int
var recovery_progress := 0
var targeting := false


func _init(effects: Dictionary = {}) -> void:
	initial_charges = effects.get("initial_charges", INITIAL_CHARGES)
	incubation_seconds = effects.get("incubation_seconds", DURATION)
	charges = initial_charges


func can_infect(resident: Variant) -> bool:
	return (
		is_instance_valid(resident)
		and str(resident.get_meta("village_role", "")) in TARGET_ROLES
		and resident.can_receive_player_infection()
	)


func infect(resident: Node) -> bool:
	if charges <= 0 or not can_infect(resident) or not resident.apply_player_infection(incubation_seconds):
		return false
	charges -= 1
	if charges == 0:
		targeting = false
	return true


func infect_occupant(building: InteractiveBuilding) -> bool:
	var candidates := building.residents.filter(can_infect)
	return not candidates.is_empty() and infect(candidates.pick_random())


func record_non_converting_kill() -> void:
	recovery_progress += 1
	if recovery_progress == KILLS_PER_CHARGE:
		recovery_progress = 0
		charges += 1


func restore_charges() -> void:
	charges = maxi(charges, initial_charges)
