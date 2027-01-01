extends RefCounted

const BALANCE = preload("res://scripts/mission_one_unit_balance.gd")
const UNITS = preload("res://scripts/zombie_unit_abilities.gd")
const PROFILE_VERSION := 4
const MAX_VIRUS := 9223372036854775807
const SAVE_PATH := "user://zombie_progression.cfg"
const SLOT_COUNT := 10
const MAIN_CATEGORY := "main"
const RACIAL_ABILITIES := "racial_abilities"
const UNIT_DEVELOPMENT := "unit_development"
const PRIMARY_FOCUS := "primary_focus"
const ACCELERATED_INCUBATION := "accelerated_incubation"
const BASE_INFECTION_CHARGES := 3
const BASE_INCUBATION_SECONDS := 10
const INFECTION_MUTATIONS := [
	{"id": PRIMARY_FOCUS, "title": "Первичный очаг", "effect": "initial_charges",
		"thresholds": [35, 105, 215, 365, 550], "values": [BASE_INFECTION_CHARGES, 4, 5, 6, 7, 8]},
	{"id": ACCELERATED_INCUBATION, "title": "Ускоренная инкубация", "effect": "incubation_seconds",
		"thresholds": [15, 65, 155, 285, 450], "values": [BASE_INCUBATION_SECONDS, 9, 8, 7, 6, 5]},
]
const FLESH := "tough_flesh"
const BRUTE := UNITS.BRUTE
const HUNGER := "call_of_hunger"
const TENDONS := "grasping_tendons"
const SALIVA := "infectious_saliva"
const GROWTHS := "bone_growths"
const HOUND := UNITS.HOUND
const CARRIER := UNITS.CARRIER
const FORTITUDE := "dead_fortitude"
const SPASM := "hungry_spasm"
const MUSCLES := "dead_muscles"
const TISSUES := "necrotic_tissues"
const REGENERATION := "rotting_regeneration"
const DECAY := "call_of_decay"
const FURY := "corpse_fury"
const COMBAT_PASSIVES := [MUSCLES, TISSUES, REGENERATION]
const COMBAT_PASSIVE_COSTS := [20, 40, 65, 95, 130]
const FORMS := UNITS.FORMS
const NODES := {
	FLESH: {
		"tree_position": Vector2(0.289, 0.274),
		"icon": preload("res://assets/ui/zombie_style/tough_flesh.png"),
		"title": "Крепкая плоть", "costs": [8, 16, 28, 45, 65], "requires": {},
		"unlock": "initial_unlocked", "hp_per_level": 0.05,
	},
	BRUTE: {
		"tree_position": Vector2(0.163, 0.122),
		"icon": preload("res://assets/ui/zombie_style/brute.png"),
		"title": "Громила", "costs": [25], "requires": {FLESH: 2},
		"unlock": "initial_unlocked", "chance": 0.10,
		"splash": 0.4, "radius": 1.5, "knockback": 0.5,
	},
	HUNGER: {
		"tree_position": Vector2(0.726, 0.716),
		"title": "Зов голода", "costs": [10, 20, 35, 55, 80], "requires": {},
		"unlock": "initial_unlocked", "optional": true,
		"icon": preload("res://assets/ui/zombie_style/call_of_hunger.png"),
		"effects": [
			{"speed": 0.25, "duration": 10.0, "radius": 3.0, "uses": 1},
			{"speed": 0.27, "duration": 11.0, "radius": 3.3, "uses": 2},
			{"speed": 0.29, "duration": 12.0, "radius": 3.6, "uses": 3},
			{"speed": 0.31, "duration": 13.0, "radius": 3.9, "uses": 4},
			{"speed": 0.33, "duration": 14.0, "radius": 4.2, "uses": 5},
		],
	},
	TENDONS: {
		"tree_position": Vector2(0.86, 0.55),
		"title": "Цепкие сухожилия", "costs": [8, 16, 28, 45, 65], "requires": {HUNGER: 1},
		"speed_per_level": 0.02, "icon": preload("res://assets/ui/zombie_style/grasping_tendons.png"),
	},
	SALIVA: {
		"tree_position": Vector2(0.28, 0.015),
		"tree_via": [Vector2(0.255, 0.185), Vector2(0.255, 0.115)],
		"title": "Заразная слюна", "costs": [10, 20, 35, 55, 80], "requires": {FLESH: 1},
		"infection_per_level": 0.01, "icon": preload("res://assets/ui/zombie_style/infectious_saliva.png"),
	},
	GROWTHS: {
		"tree_position": Vector2(0.10, 0.72),
		"tree_via": [Vector2(0.05, 0.28), Vector2(0.06, 0.58)],
		"title": "Костяные наросты", "costs": [8, 16, 28, 45, 65], "requires": {BRUTE: 1},
		"entrance_per_level": 0.05, "icon": preload("res://assets/ui/zombie_style/bone_growths.png"),
	},
	HOUND: {
		"tree_position": Vector2(0.94, 0.70),
		"title": "Бегун", "costs": [30], "requires": {TENDONS: 2},
		"chance": 0.08, "icon": preload("res://assets/ui/zombie_style/hound.png"),
	},
	CARRIER: {
		"tree_position": Vector2(0.56, 0.04),
		"title": "Носитель", "costs": [40], "requires": {SALIVA: 2},
		"chance": 0.06, "icon": preload("res://assets/ui/zombie_style/carrier.png"),
	},
	FORTITUDE: {
		"tree_position": Vector2(0.30, 0.70),
		"title": "Мёртвая стойкость", "costs": [10, 20, 35, 55, 80], "requires": {FLESH: 3},
		"optional": true, "icon": preload("res://assets/ui/zombie_style/dead_fortitude.png"),
		"effects": [
			{"reduction": 0.15, "duration": 8.0, "radius": 3.0, "uses": 1},
			{"reduction": 0.17, "duration": 9.0, "radius": 3.3, "uses": 2},
			{"reduction": 0.19, "duration": 10.0, "radius": 3.6, "uses": 3},
			{"reduction": 0.21, "duration": 11.0, "radius": 3.9, "uses": 4},
			{"reduction": 0.23, "duration": 12.0, "radius": 4.2, "uses": 5},
		],
	},
	SPASM: {
		"tree_position": Vector2(0.85, 0.81),
		"title": "Голодная судорога", "costs": [10, 20, 35, 55, 80], "requires": {HUNGER: 3},
		"optional": true, "icon": preload("res://assets/ui/zombie_style/hungry_spasm.png"),
		"effects": [
			{"frequency": 0.15, "speed": -0.15, "duration": 6.0, "radius": 3.0, "uses": 1},
			{"frequency": 0.17, "speed": -0.15, "duration": 7.0, "radius": 3.3, "uses": 2},
			{"frequency": 0.19, "speed": -0.15, "duration": 8.0, "radius": 3.6, "uses": 3},
			{"frequency": 0.21, "speed": -0.15, "duration": 9.0, "radius": 3.9, "uses": 4},
			{"frequency": 0.23, "speed": -0.15, "duration": 10.0, "radius": 4.2, "uses": 5},
		],
	},
	MUSCLES: {
		"tree_position": Vector2(0.184, 0.45),
		"title": "Мёртвые мышцы", "costs": COMBAT_PASSIVE_COSTS, "requires": {FLESH: 2},
		"damage_per_level": 0.02, "icon": preload("res://assets/ui/zombie_style/dead_muscles.png"),
	},
	TISSUES: {
		"tree_position": Vector2(0.42, 0.82),
		"tree_via": [Vector2(0.363, 0.365), Vector2(0.37, 0.59)],
		"title": "Омертвевшие ткани", "costs": COMBAT_PASSIVE_COSTS, "requires": {FLESH: 3},
		"ranged_reduction_per_level": 0.02, "icon": preload("res://assets/ui/zombie_style/necrotic_tissues.png"),
	},
	REGENERATION: {
		"tree_position": Vector2(0.45, 0.16),
		"tree_via": [Vector2(0.35, 0.17)],
		"tree_root_b": true,
		"title": "Гниющая регенерация", "costs": [30, 60, 100, 150, 210], "requires": {FLESH: 5},
		"rate_per_level": 0.001, "delay": 5.0, "cap": 0.5,
		"icon": preload("res://assets/ui/zombie_style/rotting_regeneration.png"),
	},
	DECAY: {
		"tree_position": Vector2(0.15, -0.07),
		"title": "Зов разложения", "costs": [30, 60, 100, 150, 210], "requires": {SALIVA: 5},
		"optional": true, "icon": preload("res://assets/ui/zombie_style/call_of_decay.png"),
		"effects": [
			{"infection": 0.03, "duration": 5.0, "radius": 4.0, "uses": 1},
			{"infection": 0.04, "duration": 6.0, "radius": 4.5, "uses": 2},
			{"infection": 0.05, "duration": 7.0, "radius": 5.0, "uses": 3},
			{"infection": 0.06, "duration": 8.0, "radius": 5.5, "uses": 4},
			{"infection": 0.07, "duration": 9.0, "radius": 6.0, "uses": 5},
		],
	},
	FURY: {
		"tree_position": Vector2(0.96, 0.923),
		"title": "Трупная ярость", "costs": [30, 60, 100, 150, 210], "requires": {SPASM: 5},
		"optional": true, "icon": preload("res://assets/ui/zombie_style/corpse_fury.png"),
		"health_per_second": 0.02,
		"effects": [
			{"bonus": 0.10, "duration": 4.0, "radius": 4.0, "uses": 1},
			{"bonus": 0.12, "duration": 5.0, "radius": 4.5, "uses": 2},
			{"bonus": 0.14, "duration": 6.0, "radius": 5.0, "uses": 3},
			{"bonus": 0.16, "duration": 7.0, "radius": 5.5, "uses": 4},
			{"bonus": 0.18, "duration": 8.0, "radius": 6.0, "uses": 5},
		],
	},
}

var state := _fresh_state()
var path: String
var save_error: Error = OK
var _read_only := false
var _dirty := false
var _revision := 0


func _init(save_path := SAVE_PATH) -> void:
	path = save_path
	var config := ConfigFile.new()
	var error := config.load(path)
	if error == ERR_FILE_NOT_FOUND:
		return
	var loaded: Variant = config.get_value("zombies", "profile", null) if error == OK else null
	var version: Variant = config.get_value("zombies", "version", 0) if error == OK else 0
	if version == 1 and loaded is Dictionary:
		var virus: Variant = loaded.get("virus")
		loaded.initial_unlocked = loaded.get("first_victory", false) == true or (virus is int and virus > 0)
		loaded.erase("first_victory")
	if version in [1, 2] and loaded is Dictionary and loaded.get("paid") is Dictionary and loaded.paid.values().all(func(costs): return costs is Array):
		loaded.revealed = PackedStringArray()
		for id in NODES:
			if not NODES[id].has("unlock") and Draft.requirements_met(loaded, id):
				loaded.revealed.append(id)
	if version is int and version in [1, 2, 3, PROFILE_VERSION] and _valid(loaded):
		if not loaded.has("archive_humans"):
			loaded.archive_humans = PackedStringArray()
		if not loaded.has("categories"):
			loaded.categories = {}
		if not loaded.categories.has(RACIAL_ABILITIES):
			loaded.categories[RACIAL_ABILITIES] = {}
		if not loaded.categories.racial_abilities.has("infection_invested"):
			loaded.categories.racial_abilities.infection_invested = 0
		if not loaded.categories.has(UNIT_DEVELOPMENT):
			loaded.categories[UNIT_DEVELOPMENT] = {}
		var category: Dictionary = loaded.categories[UNIT_DEVELOPMENT]
		if not category.has("invested_by_form"):
			category.invested_by_form = {}
		for form in UNITS.ALL_FORMS:
			if not category.invested_by_form.has(form):
				category.invested_by_form[form] = 0
		state = loaded
		_dirty = version < 3
		# В старых профилях v3 родитель уже мог быть изучен до появления этих ветвей.
		for id in COMBAT_PASSIVES + [DECAY, FURY]:
			if id not in state.revealed and Draft.requirements_met(state, id):
				state.revealed.append(id)
				_dirty = true
	else:
		_read_only = true
		_record_error(ERR_FILE_CORRUPT if error == OK else error)


static func empty_slots() -> PackedStringArray:
	var slots := PackedStringArray()
	slots.resize(SLOT_COUNT)
	return slots


static func _fresh_state() -> Dictionary:
	return {"virus": 0, "paid": {}, "slots": empty_slots(),
		"categories": {RACIAL_ABILITIES: {"infection_invested": 0},
			UNIT_DEVELOPMENT: {"invested_by_form": {UNITS.BASIC: 0, BRUTE: 0, CARRIER: 0, HOUND: 0}}},
		"initial_unlocked": false, "reveal_seen": false, "revealed": PackedStringArray(),
		"archive_humans": PackedStringArray()}


class Infection:
	static func mutation_config_error(definitions: Array) -> String:
		if definitions.is_empty():
			return "Нет мутаций «Инфицирования»"
		var ids := {}
		for definition in definitions:
			if not definition is Dictionary or not definition.get("id") is String or definition.id.is_empty():
				return "Не задан идентификатор мутации"
			var id: String = definition.id
			if ids.has(id):
				return "Повтор идентификатора мутации " + id
			ids[id] = true
			if not definition.get("title") is String or definition.title.is_empty() \
					or not definition.get("effect") is String or definition.effect.is_empty():
				return "Не задано название или эффект мутации " + id
			if not definition.get("thresholds") is Array or definition.thresholds.is_empty():
				return "Не заданы пороги мутации " + id
			if not definition.get("values") is Array or definition.values.size() != definition.thresholds.size() + 1:
				return "Число значений эффекта не соответствует уровням " + id
			var previous := 0
			for threshold in definition.thresholds:
				if not threshold is int or threshold <= previous:
					return "Пороги должны быть строго возрастающими положительными целыми числами для " + id
				previous = threshold
			for value in definition.values:
				if not value is int or value <= 0:
					return "Недопустимое значение эффекта мутации " + id
		return ""


	static func maximum(definitions: Array = INFECTION_MUTATIONS) -> int:
		var error := mutation_config_error(definitions)
		if not error.is_empty():
			push_error(error)
			return 0
		var limit := 0
		for mutation in definitions:
			limit = maxi(limit, mutation.thresholds.back())
		return limit


	static func mutation_level(mutation: Dictionary, invested: int) -> int:
		var rank := 0
		for threshold in mutation.thresholds:
			if invested < threshold:
				break
			rank += 1
		return rank


	static func effects_for(build: Dictionary) -> Dictionary:
		var invested: int = build.get("categories", {}).get(RACIAL_ABILITIES, {}).get("infection_invested", 0)
		var effects := {}
		for mutation in INFECTION_MUTATIONS:
			effects[mutation.effect] = mutation.values[mutation_level(mutation, invested)]
		return effects

static func level(build: Dictionary, id: String) -> int:
	return Draft.level(build, id)


static func effect_text(id: String, rank: int) -> String:
	match id:
		FLESH: return "+%d%% к максимуму HP всех форм" % roundi(NODES[id].hp_per_level * rank * 100)
		BRUTE, HOUND, CARRIER:
			var stats: Dictionary = BALANCE.ZOMBIES[id]
			var description := "%d%% при обращении · %d HP · скорость %s · %d урона каждые %s с · заражение %d%% до пассивов." % [
				roundi(NODES[id].chance * 100), stats.health, ("%.1f" % stats.speed).replace(".", ","), stats.damage,
				("%.2f" % stats.interval).replace(".", ","), roundi(stats.infection * 100)]
			if id == BRUTE:
				description += " Удар по площади и отталкивание цели."
			return description
		TENDONS: return "+%d%% скорости всех форм от базовой скорости формы" % (rank * 2)
		SALIVA: return "+%d п.п. заражения обычных зомби, Бегунов и Носителей. Громила сохраняет 2%%." % rank
		GROWTHS: return "+%d%% урона дверям и баррикадам всех форм" % (rank * 5)
		MUSCLES: return "+%d%% к урону всех форм зомби" % roundi(NODES[id].damage_per_level * rank * 100)
		TISSUES: return "−%d%% урона от дальнобойных атак для всех форм зомби" % roundi(NODES[id].ranged_reduction_per_level * rank * 100)
		REGENERATION:
			var data: Dictionary = NODES[id]
			var rate := ("%.1f" % (data.rate_per_level * rank * 100)).replace(".", ",")
			return "%s%% макс. HP в секунду после %d с без движения и боя. До %d%% макс. HP." % [
				rate, data.delay, roundi(data.cap * 100)]
		DECAY:
			var data: Dictionary = NODES[id].effects[rank - 1]
			return "+%d п.п. заражения · %d с · %sW · %d прим." % [
				roundi(data.infection * 100), data.duration, str(data.radius).trim_suffix(".0").replace(".", ","), data.uses]
		FURY:
			var data: Dictionary = NODES[id].effects[rank - 1]
			var percent := roundi(data.bonus * 100)
			return "+%d%% урона · +%d%% частоты атак · %d с · %sW · %d прим.\n−%d%% макс. HP в секунду. Возможна гибель." % [
				percent, percent, data.duration, str(data.radius).trim_suffix(".0").replace(".", ","),
				data.uses, roundi(NODES[id].health_per_second * 100)]
		FORTITUDE:
			var data: Dictionary = NODES[id].effects[rank - 1]
			return "−%d%% входящего урона · %s с · %sW · %d прим. Без лечения." % [roundi(data.reduction * 100), data.duration, data.radius, data.uses]
		SPASM:
			var data: Dictionary = NODES[id].effects[rank - 1]
			return "+%d%% частоты атак · −15%% скорости · %s с · %sW · %d прим." % [roundi(data.frequency * 100), data.duration, data.radius, data.uses]
		HUNGER:
			var data: Dictionary = NODES[id].effects[rank - 1]
			return "+%d%% скорости · %s с · %sW · %d прим." % [
				roundi(data.speed * 100), data.duration, data.radius, data.uses]
	return ""


static func is_revealed(build: Dictionary, id: String) -> bool:
	return Draft.is_revealed(build, id)


static func choose_form(build: Dictionary, roll: float) -> String:
	# Fixed disjoint intervals: an unowned form's share belongs to ordinary zombies.
	var edge := 0.0
	for id in FORMS:
		edge += NODES[id].chance
		if roll < edge:
			return id if level(build, id) > 0 else ""
	return ""


func credit_conversion() -> bool:
	var total := Draft.wallet_total(state)
	if _read_only or total < 0 or total == MAX_VIRUS:
		_record_error(ERR_INVALID_DATA if not _read_only else save_error)
		return false
	var revealed: bool = not state.initial_unlocked
	state.virus += 1
	state.initial_unlocked = true
	_changed()
	return revealed


func discover_human(type_id: String) -> void:
	if type_id.is_empty() or type_id in state.archive_humans:
		return
	state.archive_humans.append(type_id)
	_changed()


func mark_reveal_seen() -> void:
	if state.initial_unlocked and not state.reveal_seen:
		state.reveal_seen = true
		_changed()


func begin_edit() -> Draft:
	return Draft.new(state, _revision, self)


func can_edit(draft: Draft) -> bool:
	return not _read_only and draft != null and draft.revision == _revision and draft._owner == self


func apply(draft: Draft) -> Error:
	if not can_edit(draft):
		return ERR_BUSY
	var proposed: Dictionary = draft.build.duplicate(true)
	if not _valid(proposed) or Draft.wallet_total(proposed) != draft._expected_total:
		return ERR_INVALID_DATA
	if not proposed.has("categories") or not proposed.categories.has(UNIT_DEVELOPMENT):
		return ERR_INVALID_DATA
	if proposed.categories.unit_development.get("invested_by_form", {}).size() != UNITS.ALL_FORMS.size():
		return ERR_INVALID_DATA
	var error := _write(proposed)
	if error == OK:
		state = proposed
		_dirty = false
		_revision += 1
	return error


func flush() -> void:
	if _dirty and _write(state) == OK:
		_dirty = false


func reset_progress() -> Error:
	var fresh := _fresh_state()
	var error := _write(fresh, true)
	if error == OK:
		state = fresh
		_read_only = false
		_dirty = false
		_revision += 1
	return error


func _changed() -> void:
	_revision += 1
	_dirty = true
	flush()


func _write(profile: Dictionary, replace_unreadable := false) -> Error:
	if _read_only and not replace_unreadable:
		return save_error
	var config := ConfigFile.new()
	config.set_value("zombies", "version", PROFILE_VERSION)
	config.set_value("zombies", "profile", profile)
	var temporary := path + ".tmp"
	var error := config.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, path)
	_record_error(error)
	return error


func _record_error(error: Error) -> void:
	if error != OK and error != save_error:
		push_error("Zombie progression save (%s): %s" % [path, error_string(error)])
	save_error = error


static func unit_investments(build: Dictionary) -> Dictionary:
	var result := {}
	var totals: Dictionary = build.get("categories", {}).get(UNIT_DEVELOPMENT, {}).get("invested_by_form", {})
	for form in UNITS.ALL_FORMS:
		if Draft.unit_owned(build, form):
			var amount: Variant = totals.get(form, 0)
			if amount is int and amount > 0 and amount <= UNITS.capacity(form):
				result[form] = amount
	return result


func _valid(profile: Variant) -> bool:
	if not profile is Dictionary:
		return false
	if not profile.get("virus") is int or profile.virus < 0 or not profile.get("paid") is Dictionary:
		return false
	if not profile.get("initial_unlocked") is bool or not profile.get("reveal_seen") is bool:
		return false
	if not profile.get("slots") is PackedStringArray or profile.slots.size() != SLOT_COUNT:
		return false
	if not profile.get("revealed") is PackedStringArray:
		return false
	if not profile.get("archive_humans", PackedStringArray()) is PackedStringArray:
		return false
	var categories: Variant = profile.get("categories", {})
	if not categories is Dictionary:
		return false
	for id in categories:
		if not id is String or id.is_empty() or not categories[id] is Dictionary:
			return false
	var totals: Variant = categories.get(UNIT_DEVELOPMENT, {}).get("invested_by_form", {})
	if not totals is Dictionary:
		return false
	var seen := {}
	for id in profile.revealed:
		if not NODES.has(id) or NODES[id].has("unlock") or seen.has(id) or not profile.initial_unlocked:
			return false
		seen[id] = true
	for id in profile.paid:
		var costs: Variant = profile.paid[id]
		if not NODES.has(id) or not costs is Array or costs.size() > NODES[id].costs.size():
			return false
		for cost in costs:
			if not cost is int or cost <= 0:
				return false
		if not costs.is_empty() and not is_revealed(profile, id):
			return false
	for id in profile.paid:
		if level(profile, id) > 0 and not Draft.requirements_met(profile, id):
			return false
	for form in totals:
		var amount: Variant = totals[form]
		if not form is String or form not in UNITS.ALL_FORMS or not amount is int or amount < 0:
			return false
		if amount > 0 and (not Draft.unit_owned(profile, form) or amount > UNITS.capacity(form)):
			return false
	if Draft.wallet_total(profile) < 0:
		return false
	var assigned := {}
	for id in profile.slots:
		if id.is_empty():
			continue
		if not NODES.has(id) or not NODES[id].get("optional", false) or level(profile, id) == 0 or assigned.has(id):
			return false
		assigned[id] = true
	return true


class Draft:
	static func unit_access(build: Dictionary) -> bool:
		for form in FORMS:
			if level(build, form) > 0:
				return true
		return false


	static func unit_owned(build: Dictionary, form: String) -> bool:
		return unit_access(build) if form == UNITS.BASIC else form in FORMS and level(build, form) > 0


	## Check headroom before adding each refundable amount. Negative means invalid.
	static func wallet_total(build: Dictionary) -> int:
		var total: Variant = build.get("virus")
		if not total is int or total < 0:
			return -1
		var categories: Variant = build.get("categories", {})
		if not categories is Dictionary or not build.get("paid") is Dictionary:
			return -1
		var racial: Variant = categories.get(RACIAL_ABILITIES, {})
		var units: Variant = categories.get(UNIT_DEVELOPMENT, {})
		if not racial is Dictionary or not units is Dictionary or not units.get("invested_by_form", {}) is Dictionary:
			return -1
		var amounts := [racial.get("infection_invested", 0)]
		amounts.append_array(units.get("invested_by_form", {}).values())
		for costs in build.paid.values():
			if not costs is Array:
				return -1
			amounts.append_array(costs)
		for amount in amounts:
			if not amount is int or amount < 0 or amount > MAX_VIRUS - total:
				return -1
			total += amount
		return total


	var original: Dictionary
	var build: Dictionary
	var revision: int
	var _owner: RefCounted
	var _expected_total: int

	static func level(profile: Dictionary, id: String) -> int:
		return profile.paid.get(id, []).size()

	static func is_revealed(profile: Dictionary, id: String) -> bool:
		return profile.get("initial_unlocked", false) if NODES[id].has("unlock") else id in profile.get("revealed", [])

	static func requirements_met(profile: Dictionary, id: String) -> bool:
		for parent in NODES[id].requires:
			if level(profile, parent) < NODES[id].requires[parent]:
				return false
		return true

	func _init(saved: Dictionary, saved_revision: int, owner: RefCounted = null) -> void:
		original = saved.duplicate(true)
		build = saved.duplicate(true)
		revision = saved_revision
		_owner = owner
		_expected_total = wallet_total(build)

	func _editable() -> bool:
		return _owner == null or _owner.can_edit(self)

	func adjust_virus(delta: int) -> void:
		if not _editable():
			return
		var total := wallet_total(build)
		if total < 0 or total != _expected_total:
			return
		var change := clampi(delta, -build.virus, MAX_VIRUS - total)
		build.virus += change
		_expected_total += change

	func changed() -> bool:
		return original != build

	func purchase_block(id: String, preview := false) -> String:
		var node: Dictionary = NODES[id]
		var rank := level(build, id)
		if not preview and not is_revealed(build, id):
			return "Откроется при развитии предыдущего узла" if not node.has("unlock") else "Откроется после первого начисления Вируса"
		for parent in node.requires:
			if level(build, parent) < node.requires[parent]:
				return "Требуется «%s», ур. %d" % [NODES[parent].title, node.requires[parent]]
		if rank >= node.costs.size():
			return "Максимальный уровень"
		if build.virus < node.costs[rank]:
			return "Недостаточно Вируса"
		return ""

	func purchase(id: String) -> void:
		if not _editable() or not purchase_block(id).is_empty():
			return
		var cost: int = NODES[id].costs[level(build, id)]
		if not build.paid.has(id):
			build.paid[id] = []
		build.paid[id].append(cost)
		build.virus -= cost
		for next_id in NODES:
			if not NODES[next_id].has("unlock") and requirements_met(build, next_id) and next_id not in build.revealed:
				build.revealed.append(next_id)

	func refund(id: String) -> void:
		if not _editable() or wallet_total(build) < 0:
			return
		_refund_levels(id, false)
		var cascade := true
		while cascade:
			cascade = false
			for dependent in NODES:
				if level(build, dependent) > 0 and not requirements_met(build, dependent):
					_refund_levels(dependent, true)
					cascade = true
		_refund_units(false)

	func reset() -> void:
		if not _editable() or wallet_total(build) < 0:
			return
		for id in NODES:
			_refund_levels(id, true)
		_refund_units(true)

	func _refund_units(all_forms: bool) -> void:
		var totals: Dictionary = build.categories.unit_development.invested_by_form
		var clear_all := all_forms or not unit_access(build)
		for form in UNITS.ALL_FORMS:
			if clear_all or (form != UNITS.BASIC and level(build, form) == 0):
				build.virus += totals[form]
				totals[form] = 0

	func _accepted(requested: Variant, before: Variant, maximum: int) -> int:
		if not _editable() or not requested is int or requested <= 0 or not before is int or before < 0:
			return 0
		if before >= maximum or wallet_total(build) < 0:
			return 0
		return mini(requested, mini(build.virus, maximum - before))

	func invest_unit(form: String, requested: Variant, definitions: Dictionary = UNITS.DEFINITIONS) -> Dictionary:
		var key := UNITS.form_key(form)
		if not _editable() or not unit_owned(build, key) or wallet_total(build) < 0:
			return {}
		var totals: Dictionary = build.get("categories", {}).get(UNIT_DEVELOPMENT, {}).get("invested_by_form", {})
		var maximum := UNITS.capacity(key, definitions)
		var accepted := _accepted(requested, totals.get(key), maximum)
		if accepted <= 0:
			return {}
		var before: int = totals[key]
		var after := before + accepted
		var crossings: Array[Dictionary] = []
		for id in UNITS.unlocked(key, after, definitions):
			var threshold: int = definitions[id].threshold
			if threshold > before:
				crossings.append({"id": id, "threshold": threshold})
		build.virus -= accepted
		totals[key] = after
		return {"form": key, "accepted": accepted, "invested": after, "maximum": maximum,
			"reached_maximum": after == maximum, "crossings": crossings}


	func invest_infection(requested: Variant, definitions: Array = INFECTION_MUTATIONS) -> Dictionary:
		var maximum := Infection.maximum(definitions)
		var category: Dictionary = build.categories.racial_abilities
		var accepted := _accepted(requested, category.infection_invested, maximum)
		if accepted <= 0:
			return {}
		var before: int = category.infection_invested
		var after := before + accepted
		var crossings: Array[Dictionary] = []
		for mutation in definitions:
			for index in mutation.thresholds.size():
				var threshold: int = mutation.thresholds[index]
				if before < threshold and threshold <= after:
					crossings.append({"id": mutation.id, "level": index + 1, "threshold": threshold})
		crossings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.id < b.id if a.threshold == b.threshold else a.threshold < b.threshold)
		build.virus -= accepted
		category.infection_invested = after
		return {"accepted": accepted, "invested": after, "maximum": maximum,
			"reached_maximum": after == maximum, "crossings": crossings}


	func can_reset_category(id: String) -> bool:
		if not _editable() or wallet_total(build) < 0:
			return false
		if id == UNIT_DEVELOPMENT:
			return unit_access(build) and build.categories.unit_development.invested_by_form.values().any(func(value): return value > 0)
		if id == RACIAL_ABILITIES:
			var invested: int = build.categories.racial_abilities.infection_invested
			return invested > 0 and invested <= 9223372036854775807 - build.virus
		return id == MAIN_CATEGORY and not build.paid.is_empty()


	func reset_category(id: String) -> void:
		if not can_reset_category(id):
			return
		if id == UNIT_DEVELOPMENT:
			_refund_units(true)
		elif id == RACIAL_ABILITIES:
			build.virus += build.categories.racial_abilities.infection_invested
			build.categories.racial_abilities.infection_invested = 0
		else:
			reset()


	func _refund_levels(id: String, all_levels: bool) -> void:
		if level(build, id) == 0:
			return
		var costs: Array = build.paid[id]
		build.virus += costs.pop_back()
		if all_levels:
			for cost in costs:
				build.virus += cost
			costs.clear()
		if costs.is_empty():
			build.paid.erase(id)
			var slot: int = build.slots.find(id)
			if slot >= 0:
				build.slots[slot] = ""

	func assign(id: String, target: int, from_slot := -1) -> void:
		if target < 0 or target >= SLOT_COUNT or not NODES.has(id):
			return
		if not NODES[id].get("optional", false) or level(build, id) == 0:
			return
		var previous: int = build.slots.find(id)
		if previous == target:
			return
		if previous >= 0:
			build.slots[previous] = build.slots[target] if previous == from_slot else ""
		build.slots[target] = id

	func unassign(slot: int) -> void:
		if slot >= 0 and slot < SLOT_COUNT:
			build.slots[slot] = ""
