extends RefCounted

const BASIC := "zombie"
const BRUTE := "brute"
const HOUND := "hound"
const CARRIER := "carrier"
const FORMS := [BRUTE, HOUND, CARRIER]
const ALL_FORMS := [BASIC, BRUTE, CARRIER, HOUND]
const HUNGRY_GRASP := "IDEA-009 / 1.1"
const HORDE_FURY := "IDEA-009 / 1.3"
const DEATH_IS_NOT_THE_END := "IDEA-009 / 1.2"
enum Kind { PASSIVE, AUTONOMOUS_ACTIVE }

# Only configuration. The order here is the investment order, not the ID order.
const DEFINITIONS := {
	HUNGRY_GRASP: {
		"id": HUNGRY_GRASP, "form": BASIC, "kind": Kind.AUTONOMOUS_ACTIVE,
		"threshold": 50, "presentation": "hungry_grasp",
		"icon": preload("res://assets/ui/zombie_style/hungry_grasp.png"),
		"parameters": {
			"activation_probability": 0.15, "range_multiplier": 2.0, "speed_multiplier": 2.0,
			"grab_seconds": 1.0, "release_seconds": 0.25, "bite_attempts": 3, "bite_damage_fraction": 0.2,
			"bite_offsets": [0.20, 0.50, 0.80],
			"maximum_damage_fraction": 0.6, "infection_multiplier": 1.25, "rear_degrees": 120,
			"rear_probability": 1.0, "front_health_factor": 0.75,
		},
	},
	HORDE_FURY: {
		"id": HORDE_FURY, "form": BASIC, "kind": Kind.PASSIVE, "trigger": "conditional",
		"threshold": 100, "presentation": "horde_fury",
		"icon": preload("res://assets/ui/zombie_style/horde_fury.png"),
		"parameters": {
			"outgoing_per_ally": 0.005, "reduction_per_ally": 0.005, "maximum_allies": 20,
			"maximum_outgoing": 0.1, "maximum_reduction": 0.1,
			"vision_fraction": 0.5, "interval_seconds": 1.0,
		},
	},
	DEATH_IS_NOT_THE_END: {
		"id": DEATH_IS_NOT_THE_END, "form": BASIC, "kind": Kind.PASSIVE, "trigger": "death",
		"threshold": 150, "presentation": "death_is_not_the_end",
		"icon": preload("res://assets/ui/zombie_style/death_is_not_the_end.png"),
		"parameters": {"probability": 0.05, "delay_seconds": 10.0, "rise_seconds": 2.0, "health_fraction": 0.3},
	},
}
const IMPLEMENTATIONS := {
	HUNGRY_GRASP: preload("res://scripts/hungry_grasp.gd"),
	HORDE_FURY: preload("res://scripts/horde_fury.gd"),
	DEATH_IS_NOT_THE_END: preload("res://scripts/death_is_not_the_end.gd"),
}


static func form_key(form: String, is_brute := false) -> String:
	if is_brute:
		return BRUTE
	return BASIC if form.is_empty() else form


static func runtime_form(form: String, is_brute := false) -> String:
	var key := form_key(form, is_brute)
	return "" if key == BASIC else key


static func definition(id: String) -> Dictionary:
	return DEFINITIONS.get(id, {})


static func unlocked(form: String, invested: int, definitions: Dictionary = DEFINITIONS) -> Array[String]:
	var result: Array[String] = []
	var key := form_key(form)
	if key not in ALL_FORMS:
		return result
	for id in definitions:
		var entry: Variant = definitions[id]
		if not id is String or id.is_empty() or not entry is Dictionary:
			continue
		if (entry.get("id") != id or entry.get("form") != key
				or entry.get("kind") not in [Kind.PASSIVE, Kind.AUTONOMOUS_ACTIVE]
				or not entry.get("threshold") is int or entry.threshold <= 0
				or not entry.get("parameters") is Dictionary
				or not entry.get("presentation") is String or entry.presentation.is_empty()):
			continue
		if invested >= entry.threshold:
			result.append(id)
	return result


static func capacity(form: String, definitions: Dictionary = DEFINITIONS) -> int:
	var maximum := 0
	for id in unlocked(form, 9223372036854775807, definitions):
		maximum = maxi(maximum, definitions[id].threshold)
	return maximum


## Resolve once per mission. Only registered implementations can create runtime state.
static func snapshot(investments: Dictionary, implementations: Dictionary = IMPLEMENTATIONS,
		definitions: Dictionary = DEFINITIONS) -> Dictionary:
	var result := {}
	if implementations.is_empty():
		return result
	for form in ALL_FORMS:
		var invested: Variant = investments.get(form, 0)
		if not invested is int:
			continue
		for id in unlocked(form, invested, definitions):
			var handler: Variant = implementations.get(id)
			if (not handler is GDScript or not handler.can_instantiate()
					or handler.get_instance_base_type() != &"RefCounted"):
				continue
			var entry: Dictionary = definitions[id].duplicate(true)
			entry.parameters.make_read_only()
			entry.make_read_only()
			if not result.has(form):
				result[form] = {}
			result[form][id] = {"definition": entry, "handler": handler}
	return result
