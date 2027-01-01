extends RefCounted

signal area_cast(id: String, point: Vector2)

const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const ZOMBIE = preload("res://scripts/zombie.gd")
const BALANCE = preload("res://scripts/mission_one_unit_balance.gd")
const UNIT_ABILITIES = preload("res://scripts/zombie_unit_abilities.gd")
const UNIT_RUNTIME = preload("res://scripts/unit_ability_runtime.gd")
const LEGACY_FORMS := {
	PROGRESSION.BRUTE: {"health": 2.0, "speed": 0.65, "damage": 1.5, "interval": 2.0, "infection": 0.02},
	PROGRESSION.HOUND: {"health": 0.70, "speed": 1.25, "damage": 0.70, "interval": 1.0, "infection": 0.15},
	PROGRESSION.CARRIER: {"health": 1.25, "speed": 0.80, "damage": 0.50, "interval": 1.0, "infection": 0.25},
}

var build: Dictionary
var infection_effects: Dictionary
var hunger: Dictionary = {}
var hunger_slot: int
var hunger_radius := 0.0
var active_ability := PROGRESSION.HUNGER
var abilities: Dictionary = {}
var available_uses: int:
	get: return uses_for(active_ability)
var targeting := false
var queued_points: Array[Vector2] = []
var queued_abilities: Array[String] = []
var virus_earned := 0
var revealed_development := false
var _character_width: float
var _use_mission_unit_balance: bool
var _developer_abilities: Array[String] = []
var _unit_snapshot: Dictionary
var _unlocked_units: Dictionary = {}


func _init(saved_build: Dictionary, character_width: float, use_mission_unit_balance := false,
		unit_investments: Variant = null, implementations: Dictionary = UNIT_ABILITIES.IMPLEMENTATIONS,
		definitions: Dictionary = UNIT_ABILITIES.DEFINITIONS) -> void:
	var totals: Dictionary = PROGRESSION.unit_investments(saved_build) if unit_investments == null else unit_investments
	for form in totals:
		if totals[form] is int:
			_unlocked_units[form] = UNIT_ABILITIES.unlocked(form, totals[form], definitions)
	_unit_snapshot = UNIT_ABILITIES.snapshot(totals, implementations, definitions)
	_character_width = character_width
	_use_mission_unit_balance = use_mission_unit_balance
	infection_effects = PROGRESSION.Infection.effects_for(saved_build)
	build = {"paid": saved_build.paid.duplicate(true), "slots": saved_build.slots.duplicate()}
	for id in build.slots:
		if id.is_empty() or PROGRESSION.level(build, id) == 0:
			continue
		_add_ability(id, PROGRESSION.level(build, id))
	hunger_slot = build.slots.find(PROGRESSION.HUNGER)
	var rank := PROGRESSION.level(build, PROGRESSION.HUNGER)
	if hunger_slot >= 0 and rank > 0:
		hunger = PROGRESSION.NODES[PROGRESSION.HUNGER].effects[rank - 1]
		hunger_radius = hunger.radius * character_width


func unlocked_unit_abilities(form: String, is_brute := false) -> Array:
	return _unlocked_units.get(UNIT_ABILITIES.form_key(form, is_brute), []).duplicate()


func _add_ability(id: String, rank: int) -> void:
	var effect: Dictionary = PROGRESSION.NODES[id].effects[rank - 1]
	abilities[id] = {"effect": effect, "radius": effect.radius * _character_width,
		"uses": effect.uses, "rank": rank}


func add_developer_ability(id: String) -> bool:
	var slot: int = build.slots.find("")
	if slot < 0 or id in build.slots or not PROGRESSION.NODES.get(id, {}).has("effects"):
		return false
	_add_ability(id, maxi(1, PROGRESSION.level(build, id)))
	build.slots[slot] = id
	_developer_abilities.append(id)
	return true


func clear_developer_abilities() -> void:
	if active_ability in _developer_abilities:
		targeting = false
		active_ability = PROGRESSION.HUNGER
	for index in range(queued_abilities.size() - 1, -1, -1):
		if queued_abilities[index] in _developer_abilities:
			queued_abilities.remove_at(index)
			queued_points.remove_at(index)
	for id in _developer_abilities:
		build.slots[build.slots.find(id)] = ""
		abilities.erase(id)
	_developer_abilities.clear()


func restore_charges() -> void:
	for ability in abilities.values():
		ability.uses = ability.effect.uses


func uses_for(id: String) -> int:
	return abilities[id].uses if abilities.has(id) else 0


func radius_for(id: String) -> float:
	return abilities[id].radius if abilities.has(id) else 0.0


func roll_conversion_form() -> String:
	return PROGRESSION.choose_form(build, randf())


func prepare_zombie(zombie: Node, converted: bool, selected_form: Variant = null) -> void:
	var form: String
	if selected_form != null:
		form = UNIT_ABILITIES.runtime_form(selected_form)
	elif converted:
		form = roll_conversion_form()
	else:
		form = UNIT_ABILITIES.runtime_form(zombie.zombie_form, zombie.is_brute)
	apply_form(zombie, form, _use_mission_unit_balance)
	var bonuses := passive_bonuses(build, form)
	zombie.max_health *= 1.0 + bonuses.health
	zombie.speed_modifiers[PROGRESSION.TENDONS] = bonuses.speed
	zombie.infection_chance += bonuses.infection
	zombie.entrance_damage_bonus = bonuses.entrance
	apply_combat_passives(zombie, bonuses)
	prepare_unit_abilities(zombie)


func prepare_unit_abilities(zombie: Node) -> void:
	if _unit_snapshot.is_empty() or zombie.unit_abilities != null:
		return
	var form := UNIT_ABILITIES.form_key(zombie.zombie_form, zombie.is_brute)
	if _unit_snapshot.has(form):
		zombie.unit_abilities = UNIT_RUNTIME.new(zombie, _unit_snapshot[form])


static func apply_combat_passives(zombie: Node, bonuses: Dictionary) -> void:
	zombie.muscle_damage_bonus = bonuses.damage
	zombie.attack_damage *= 1.0 + bonuses.damage
	zombie.ranged_damage_reduction = bonuses.ranged_reduction
	zombie.regeneration_rate = bonuses.regeneration


static func passive_bonuses(saved_build: Dictionary, form: String) -> Dictionary:
	return {
		"health": PROGRESSION.NODES[PROGRESSION.FLESH].hp_per_level * PROGRESSION.level(saved_build, PROGRESSION.FLESH),
		"speed": PROGRESSION.NODES[PROGRESSION.TENDONS].speed_per_level * PROGRESSION.level(saved_build, PROGRESSION.TENDONS),
		"infection": 0.0 if form == PROGRESSION.BRUTE else (
			PROGRESSION.NODES[PROGRESSION.SALIVA].infection_per_level * PROGRESSION.level(saved_build, PROGRESSION.SALIVA)),
		"entrance": PROGRESSION.NODES[PROGRESSION.GROWTHS].entrance_per_level * PROGRESSION.level(saved_build, PROGRESSION.GROWTHS),
		"damage": PROGRESSION.NODES[PROGRESSION.MUSCLES].damage_per_level * PROGRESSION.level(saved_build, PROGRESSION.MUSCLES),
		"ranged_reduction": PROGRESSION.NODES[PROGRESSION.TISSUES].ranged_reduction_per_level * PROGRESSION.level(saved_build, PROGRESSION.TISSUES),
		"regeneration": PROGRESSION.NODES[PROGRESSION.REGENERATION].rate_per_level * PROGRESSION.level(saved_build, PROGRESSION.REGENERATION),
	}


static func apply_form(zombie: Node, id: String, use_mission_unit_balance := false) -> void:
	zombie.zombie_form = id
	zombie.is_brute = id == PROGRESSION.BRUTE
	# move_speed уже содержит поправку ходьбы. В бою заменяем её нужным коэффициентом.
	zombie.combat_speed_factor = BALANCE.COMBAT_SPEED_FACTOR / BALANCE.WALK_SPEED_FACTOR if use_mission_unit_balance else 1.0
	zombie.run_speed_factor = BALANCE.RUN_SPEED_FACTOR / BALANCE.WALK_SPEED_FACTOR if use_mission_unit_balance else 1.0
	if use_mission_unit_balance:
		var profile: Dictionary = BALANCE.ZOMBIES[id]
		zombie.max_health = profile.health
		zombie.move_speed = profile.speed
		zombie.attack_damage = profile.damage
		zombie.attack_interval = profile.interval
		zombie.infection_chance = profile.infection
		return
	# Shared scenes and standalone fixtures keep their original relative form stats.
	if id.is_empty():
		return
	var form: Dictionary = LEGACY_FORMS[id]
	zombie.max_health *= form.health
	zombie.move_speed *= form.speed
	zombie.attack_damage *= form.damage
	zombie.attack_interval *= form.interval
	zombie.infection_chance = form.infection


func confirm(point: Vector2, tactical_pause: bool, mission: Node2D) -> void:
	if not targeting or available_uses <= 0:
		return
	abilities[active_ability].uses -= 1
	targeting = available_uses > 0
	if tactical_pause:
		queued_points.append(point)
		queued_abilities.append(active_ability)
	else:
		_activate(point, mission, active_ability)


func execute_queue(mission: Node2D) -> void:
	for index in queued_points.size():
		_activate(queued_points[index], mission, queued_abilities[index])
	queued_points.clear()
	queued_abilities.clear()


func _activate(point: Vector2, mission: Node2D, id: String = PROGRESSION.HUNGER) -> void:
	var effect: Dictionary = abilities[id].effect
	var radius_squared := radius_for(id) * radius_for(id)
	var precise_boundary := id == PROGRESSION.DECAY or id == PROGRESSION.FURY
	area_cast.emit(id, point)
	for zombie in mission.get_tree().get_nodes_in_group("player_units"):
		if not zombie is ZOMBIE or not mission.is_ancestor_of(zombie) or not zombie.is_alive() or zombie.is_queued_for_deletion():
			continue
		var distance_squared: float = zombie.global_position.distance_squared_to(point)
		# World coordinates are single precision, including positions exactly on the circle.
		if distance_squared <= radius_squared or (precise_boundary and is_equal_approx(distance_squared, radius_squared)):
			zombie.apply_racial_effect(id, effect)
