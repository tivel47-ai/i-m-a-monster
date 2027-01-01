# Godot --headless --path . --script res://tests/unit_ability_validation.gd --fixed-fps 60
extends "res://tests/civilian_armament_validation.gd"

const CATALOG = preload("res://scripts/zombie_unit_abilities.gd")
const BUILD = preload("res://scripts/zombie_mission_build.gd")
const P = preload("res://scripts/zombie_progression.gd")
const RUNTIME = preload("res://scripts/unit_ability_runtime.gd")
const ACTION := "test_action"
const OTHER := "test_other"
const PERIODIC := "test_periodic"
const EVENTS := "test_events"
const RUNNER := "test_runner"
const PROFILE := "res://.godot/unit_ability_validation_%d.cfg"


class Periodic extends RefCounted:
	var remainder := 0.0
	var samples := 0

	func update(_runtime: RUNTIME, delta: float) -> void:
		remainder += delta
		while remainder >= 0.25:
			remainder -= 0.25
			samples += 1

	func outgoing_damage(_runtime: RUNTIME, damage: float) -> float:
		return damage + 1.0


class Events extends RefCounted:
	var lives := 0
	var deaths := 0
	var death_roll := false

	func on_living(_runtime: RUNTIME) -> void:
		lives += 1

	func on_death(runtime: RUNTIME) -> void:
		deaths += 1
		death_roll = runtime.roll(EVENTS, deaths, 1.0)

	func incoming_reduction(_runtime: RUNTIME, reduction: float, _ranged: bool) -> float:
		return reduction + 0.1


class Action extends RefCounted:
	var advances := 0
	var finishes := 0
	var auto_start := false

	func update(runtime: RUNTIME, _delta: float) -> void:
		if auto_start and runtime.roll(ACTION, 1, 1.0):
			runtime.start(ACTION, null, &"first")

	func advance(runtime: RUNTIME, token: int, delta: float) -> void:
		advances += 1
		if runtime.owns_motion:
			runtime.actor.position += Vector2.RIGHT * delta
		if runtime.elapsed >= 0.5:
			runtime.resolve(token, &"observed")
			runtime.finish(token)
		elif runtime.elapsed >= 0.25:
			runtime.change_phase(token, &"second")

	func on_finish(_runtime: RUNTIME, _reason: StringName) -> void:
		finishes += 1


var samples: Array[float] = []
var signal_log: Array[StringName] = []
var profile_path := PROFILE % OS.get_process_id()


func sample() -> float:
	return samples.pop_front()


func fixture_definition(id: String, kind: int, form := CATALOG.BASIC) -> Dictionary:
	return {"id": id, "kind": kind, "form": form, "threshold": 1,
		"presentation": "fixture", "parameters": {"value": 1}}


func test_build() -> BUILD:
	var definitions := {
		ACTION: fixture_definition(ACTION, CATALOG.Kind.AUTONOMOUS_ACTIVE),
		OTHER: fixture_definition(OTHER, CATALOG.Kind.AUTONOMOUS_ACTIVE),
		EVENTS: fixture_definition(EVENTS, CATALOG.Kind.PASSIVE),
		PERIODIC: fixture_definition(PERIODIC, CATALOG.Kind.PASSIVE),
		RUNNER: fixture_definition(RUNNER, CATALOG.Kind.AUTONOMOUS_ACTIVE, P.HOUND),
	}
	var handlers := {ACTION: Action, OTHER: Action, EVENTS: Events, PERIODIC: Periodic, RUNNER: Action}
	var invested := {CATALOG.BASIC: 1, P.HOUND: 1}
	var build := BUILD.new(P._fresh_state(), 7.8, true, invested, handlers, definitions)
	definitions[ACTION].parameters.value = 99
	handlers.clear()
	invested.clear()
	return build


func spawn(point := ARENA, form := "", appearance := -1) -> Node2D:
	var unit := ZOMBIE.instantiate()
	mission.mission_build.prepare_zombie(unit, false, form)
	unit.ordinary_appearance = appearance
	unit.position = point
	mission.add_child(unit)
	unit.set_physics_process(false)
	unit.navigation_agent.avoidance_enabled = false
	unit.get_node("AggroArea").monitoring = false
	return unit


func check_catalog() -> void:
	var ids := [CATALOG.HUNGRY_GRASP, CATALOG.HORDE_FURY, CATALOG.DEATH_IS_NOT_THE_END]
	check(ids == ["IDEA-009 / 1.1", "IDEA-009 / 1.3", "IDEA-009 / 1.2"], "Stable IDs and investment order")
	for invested in [0, 49, 50, 99, 100, 149, 150, 151]:
		check(CATALOG.unlocked("", invested) == ids.slice(0, mini(3, invested / 50)),
			"Cumulative investment %d" % invested)
	check(CATALOG.form_key("") == "zombie" and CATALOG.form_key("zombie") == "zombie"
		and CATALOG.form_key("", true) == P.BRUTE, "Basic and legacy Brute normalize consistently")
	for form in [P.BRUTE, P.CARRIER, P.HOUND, "unknown"]:
		check(CATALOG.form_key(form) == form and CATALOG.unlocked(form, 150).is_empty(),
			"No Basic abilities for " + form)
	check(CATALOG.definition("unknown").is_empty() and CATALOG.unlocked("", 1, {"bad": 2}).is_empty()
		and CATALOG.snapshot({"zombie": 150}, {CATALOG.HUNGRY_GRASP: 3}).is_empty(),
		"Unknown, malformed and non-executable entries are ignored")
	var grasp := CATALOG.definition(ids[0])
	var fury := CATALOG.definition(ids[1])
	var death := CATALOG.definition(ids[2])
	check(grasp.kind == CATALOG.Kind.AUTONOMOUS_ACTIVE and fury.kind == CATALOG.Kind.PASSIVE
		and death.kind == CATALOG.Kind.PASSIVE and grasp.parameters.bite_attempts == 3
		and fury.parameters.maximum_allies == 20 and death.parameters.delay_seconds == 10.0,
		"Approved definitions are data only")
	check(grasp.is_read_only() and grasp.parameters.is_read_only()
		and fury.parameters.is_read_only() and death.parameters.is_read_only(), "Production configuration is immutable")
	var production := BUILD.new(P._fresh_state(), 7.8, true, {"zombie": 150})
	var unit := ZOMBIE.instantiate()
	production.prepare_zombie(unit, false)
	check(unit.unit_abilities != null and unit.unit_abilities._handlers.keys() == [CATALOG.HUNGRY_GRASP]
		and production.abilities.is_empty() and unit.attack_damage == 21.0,
		"Only Hungry Grasp has a production handler at full investment")
	unit.free()


func check_initialization() -> void:
	var units: Array[Node2D] = []
	for appearance in 4:
		var unit := spawn(ARENA + Vector2(0, appearance * 32), "", appearance)
		units.append(unit)
		check(unit.unit_abilities != null and unit.ordinary_appearance == appearance
			and unit.unit_abilities.definition(ACTION).parameters.value == 1
			and unit.unit_abilities.definition(ACTION).parameters.is_read_only(),
			"Basic appearance %d receives the frozen snapshot" % appearance)
	var first: RUNTIME = units[0].unit_abilities
	var second: RUNTIME = units[1].unit_abilities
	check(first != second and first._handlers[EVENTS] != second._handlers[EVENTS]
		and first._handlers[EVENTS].lives == 1, "Handlers and living events are per instance")
	var damage: float = units[0].attack_damage
	mission.mission_build.prepare_unit_abilities(units[0])
	check(units[0].unit_abilities == first and units[0].attack_damage == damage,
		"Repeated attachment cannot multiply permanent modifiers")
	for unit in units:
		unit.free()
	var legacy := ZOMBIE.instantiate()
	legacy.is_brute = true
	mission.mission_build.prepare_zombie(legacy, false)
	check(legacy.unit_abilities == null and legacy.zombie_form == P.BRUTE, "Legacy Brute cannot receive Basic abilities")
	legacy.free()
	for form in [P.BRUTE, P.CARRIER, P.HOUND, CATALOG.BASIC]:
		check(mission.developer_place(form, ARENA), "Developer placement " + form)
		var unit: Node2D = mission._owned_zombies().back()
		var runtime: RUNTIME = unit.unit_abilities
		check((runtime != null) == (form in [P.HOUND, CATALOG.BASIC])
			and (runtime == null or not runtime.definition(RUNNER if form == P.HOUND else ACTION).is_empty()),
			"Developer placement respects the form gate " + form)
		unit.free()


func check_runtime() -> void:
	var unit := spawn()
	var other := spawn(ARENA + Vector2(0, 40))
	var runtime: RUNTIME = unit.unit_abilities
	var independent: RUNTIME = other.unit_abilities
	runtime._sample = sample
	samples.assign([0.14, 0.15, 0.16])
	check(not runtime.roll("unknown", 1, 0.15) and not runtime.roll(ACTION, 1, 0.0)
		and runtime.roll(ACTION, 2, 1.0) and samples.size() == 3, "Unavailable, zero and certain events use no draws")
	check(runtime.roll(ACTION, 3, 0.15) and not runtime.roll(ACTION, 3, 0.15)
		and not runtime.roll(ACTION, 4, 0.15) and not runtime.roll(ACTION, 5, 0.15)
		and samples.is_empty(), "Strict comparison and one draw per event")
	seed(423)
	var expected := randf()
	seed(423)
	independent.roll(ACTION, 0, 0.5)
	check(randf() == expected, "Ability randomness is isolated from global randomness")
	runtime.action_started.connect(func(_id, _token): signal_log.append(&"start"))
	runtime.phase_changed.connect(func(_token, phase): signal_log.append(phase))
	runtime.outcome_resolved.connect(func(_token, outcome): signal_log.append(outcome))
	runtime.action_finished.connect(func(_token, reason): signal_log.append(reason))
	var token := runtime.start(ACTION, null, &"first")
	check(token > 0 and runtime.start(OTHER, null, &"first") == 0
		and runtime.start(EVENTS, null, &"first") == 0 and runtime.start("bad", null, &"first") == 0,
		"Only an available active ability may acquire an idle unit")
	check(independent.start(OTHER, null, &"first") > 0, "Other units can act simultaneously")
	unit._physics_process(0.25)
	check(runtime.phase == &"second" and runtime.elapsed == 0.25 and runtime.phase_elapsed == 0.0
		and runtime._handlers[PERIODIC].samples == 1 and independent._handlers[PERIODIC].samples == 0,
		"Independent periodic passives advance while the action runs")
	var health: float = unit.current_health
	unit.take_damage(10.0)
	check(unit.current_health == health - 9.0 and unit.effective_attack_damage() == 22.0,
		"Incoming and outgoing hooks coexist during the action")
	unit._physics_process(0.25)
	check(signal_log == [&"start", &"second", &"observed", &"completed"]
		and runtime.active_id.is_empty() and not runtime.owns_attacks and not runtime.owns_motion,
		"Presentation observes simulation events and completion releases ownership")
	var next := runtime.start(OTHER, null, &"first")
	runtime.finish(token, &"stale")
	runtime.change_phase(token, &"stale")
	check(next > token and runtime.active_id == OTHER and runtime.phase == &"first", "No cooldown or stale token takeover")
	runtime.finish(next, &"failed")
	runtime.finish(next, &"interrupted")
	check(runtime._handlers[OTHER].finishes == 1 and signal_log.back() == &"failed", "Failure cleans up once")
	var interrupted := runtime.start(ACTION, null, &"first")
	runtime.finish(interrupted, &"interrupted")
	check(runtime.active_id.is_empty() and signal_log.back() == &"interrupted", "External interruption releases action")
	unit.free()
	other.free()


func check_orders() -> void:
	var unit := spawn()
	var other := spawn(ARENA + Vector2(0, 40))
	var target := resident("peasant", ARENA + Vector2(65, 0))
	var next := resident("artisan", ARENA + Vector2(90, 0))
	var runtime: RUNTIME = unit.unit_abilities
	var horde = mission.horde_commands
	var group: Array[Node] = [unit, other]
	var targets: Array[Node2D] = [target, next]
	var original := ARENA + Vector2(120, 0)
	unit.issue_attack_move_order(original)
	unit.aggro_target = target
	var token := runtime.start(ACTION, target, &"first")
	horde.issue_attack_move(ARENA + Vector2(160, 0), 24.0, group)
	check(unit.target_position == original and runtime.target == target and unit.aggro_target == target
		and other.target_position == horde.move_slots[other] and other.follows_horde_order,
		"Attack-move redirect waits while another unit marches")
	var destination: Vector2 = horde.move_slots[unit]
	runtime.finish(token)
	check(unit.target_position == destination and unit.follows_horde_order and unit.attack_move != null,
		"Release applies the assigned redirect through the original entry")
	token = runtime.start(ACTION, target, &"first")
	horde.issue_move(ARENA + Vector2(150, 0), 24.0, group)
	horde.issue_attack(targets, group)
	targets.reverse()
	check(runtime.target == target and unit.attack_move != null and other.priority_targets[0] == next,
		"A newer group attack replaces the pending move without changing the locked target")
	runtime.finish(token)
	var revision: int = unit.order_revision
	runtime.finish(token)
	check(unit.priority_targets == [target, next] and unit.attack_move == null and unit.order_revision == revision,
		"Copied priority order executes exactly once")
	token = runtime.start(ACTION, target, &"first")
	horde.issue_move(ARENA + Vector2(150, 0), 24.0, group)
	horde.cancel()
	check(unit.has_unit_action() and unit.aggro_target == target, "Cancel waits for the maneuver")
	runtime.finish(token)
	check(not unit.follows_horde_order and not unit.has_player_order and unit.aggro_target == null,
		"Canceled pending move does not restart")
	token = runtime.start(ACTION, target, &"first")
	targets.assign([next, target])
	unit.issue_player_attack_order(targets, 1)
	target.queue_free()
	runtime.finish(token)
	check(unit.priority_targets == [next] and unit.aggro_target == next, "Queued targets are removed without changing remaining priorities")
	token = runtime.start(ACTION, next, &"first")
	unit.issue_player_area_hold_order()
	runtime.finish(token)
	check(not unit.has_target and not unit.has_player_order and unit.aggro_target == null,
		"Deferred hold clears attack and movement")
	token = runtime.start(ACTION, null, &"first")
	unit.issue_player_move_order(Vector2.INF)
	runtime.finish(token)
	check(not unit.has_target, "Invalid destination falls back to hold")
	horde.issue_move(ARENA + Vector2(140, 0), 24.0, group)
	var old_revision: int = unit.order_revision
	token = runtime.start(ACTION, null, &"first")
	unit.issue_player_area_hold_order()
	runtime.finish(token)
	horde._retry_move(unit, horde.move_revision, false, old_revision)
	check(not unit.has_target and not unit.follows_horde_order, "Old retry cannot override a newer individual order")
	horde.issue_move(ARENA + Vector2(140, 0), 24.0, group)
	token = runtime.start(ACTION, null, &"first", false, true)
	unit.issue_player_area_hold_order()
	unit._finish_movement_target()
	check(not horde.retried_moves.has(unit) and unit._deferred_order.kind == &"hold",
		"An old march ending during an attack-only action cannot schedule a retry for the new order")
	runtime.finish(token)
	token = runtime.start(ACTION, null, &"first")
	var building: InteractiveBuilding = mission.buildings[0]
	unit.issue_player_building_order(building)
	horde.cancel()
	check(not building.attackers.has(unit) and unit.has_unit_action(), "Assault is deferred independently of global cancellation")
	runtime.finish(token)
	check(building.attackers.has(unit) and unit.building_task == building, "Confirmed assault survives cancellation")
	token = runtime.start(ACTION, null, &"first")
	horde.issue_move(ARENA + Vector2(100, 0), 24.0, group)
	check(building.attackers.has(unit), "Group allocation cannot withdraw a busy attacker early")
	runtime.finish(token)
	check(not building.attackers.has(unit) and unit.has_player_order, "Withdrawal occurs on release")
	unit.free()
	other.free()
	next.free()


func check_callbacks() -> void:
	var unit := spawn()
	var runtime: RUNTIME = unit.unit_abilities
	var handler: Action = runtime._handlers[ACTION]
	handler.auto_start = true
	unit._physics_process(0.125)
	check(runtime.active_id == ACTION and runtime.elapsed == 0.0 and handler.advances == 0,
		"Conditional activation occurs on a simulation update without consuming the same step twice")
	var enemy := resident("peasant", ARENA + Vector2(70, 0))
	runtime.finish(runtime._token)
	var token := runtime.start(ACTION, enemy, &"first")
	runtime.outcome_resolved.connect(func(_token, _outcome):
		enemy.take_damage(1000.0)
		runtime.start(OTHER, null, &"next"), CONNECT_ONE_SHOT)
	unit._physics_process(0.5)
	check(enemy.is_dead() and runtime.active_id == OTHER and runtime.elapsed == 0.0 and handler.finishes == 2,
		"A synchronous death and replacement survive the previous action's completion callback")
	runtime.finish(token, &"stale")
	check(runtime.active_id == OTHER, "A late terminal callback cannot release the replacement")
	unit.free()
	enemy.free()


func check_motion_and_combat() -> void:
	var unit := spawn()
	var enemy := resident("peasant", ARENA + Vector2(18, 0))
	var runtime: RUNTIME = unit.unit_abilities
	var targets: Array[Node2D] = [enemy]
	unit.issue_player_attack_order(targets)
	check(not unit.attack_cycle.is_stopped(), "Ordinary weapon cycle starts")
	var token := runtime.start(ACTION, enemy, &"first")
	var health: float = enemy.current_health
	unit._on_encounter_attack_timer_timeout(enemy)
	unit._start_encounter_attack_timer()
	check(unit.attack_cycle.is_stopped() and enemy.current_health == health, "Reserved weapon cannot restart or deliver a stale impact")
	check(unit.engage_defender(enemy) and unit.attack_cycle.is_stopped(), "Defender contact cannot claim the reserved attack")
	var position: Vector2 = unit.global_position
	unit._on_navigation_agent_velocity_computed(Vector2(100, 0))
	unit._receive_crowd_push(Vector2.RIGHT, position - Vector2(10, 0), enemy)
	unit._physics_process(0.125)
	check(unit.global_position == position + Vector2(0.125, 0) and not unit.crowd_is_displaced,
		"Only synthetic movement advances")
	runtime.finish(token)
	unit._on_navigation_agent_velocity_computed(Vector2(100, 0))
	check(unit.global_position == position + Vector2(0.125, 0), "Late navigation callbacks cannot move a unit twice in one step")
	await frames(1)
	unit._physics_process(0.01)
	check(not unit.attack_cycle.is_stopped(), "Original combat can resume")
	token = runtime.start(ACTION, enemy, &"first", true, false)
	check(not unit.attack_cycle.is_stopped() and not runtime.owns_attacks, "Motion-only action leaves the weapon running")
	runtime.finish(token)
	await frames(1)
	unit.issue_player_move_order(ARENA + Vector2(100, 0))
	token = runtime.start(ACTION, null, &"first", false, true)
	unit._physics_process(0.01)
	check(unit.navigation_agent.velocity.length() > 0.0, "Attack-only action allows normal navigation")
	runtime.finish(token)
	unit.free()
	enemy.free()

	var runner := spawn(ARENA, P.HOUND)
	enemy = resident("peasant", ARENA + Vector2(43, 0))
	targets.assign([enemy])
	runner.issue_player_attack_order(targets)
	runner._physics_process(0.01)
	check(runner._pounce_elapsed >= 0.0 and runner.unit_abilities.start(RUNNER, enemy, &"first") == 0,
		"Innate leap excludes a new special action")
	runner.issue_player_move_order(ARENA + Vector2(100, 0))
	check(runner._pounce_elapsed < 0.0 and runner.has_player_order, "Existing Runner cancellation remains available")
	runner.free()
	enemy.free()


func check_pause() -> void:
	var unit := spawn()
	var runtime: RUNTIME = unit.unit_abilities
	var enemy := resident("peasant", ARENA + Vector2(70, 0))
	var token := runtime.start(ACTION, enemy, &"first")
	unit._physics_process(0.125)
	var position: Vector2 = unit.global_position
	unit.set_physics_process(true)
	runtime._sample = sample
	samples.assign([0.1])
	mission.toggle_tactical_pause()
	var targets: Array[Node2D] = [enemy]
	unit.issue_player_attack_order(targets)
	unit.issue_player_move_order(ARENA + Vector2(130, 0))
	runtime.update(0.5)
	check(not runtime.roll(ACTION, 6, 0.5) and samples.size() == 1
		and runtime.start(OTHER, enemy, &"first") == 0, "Paused input cannot activate or draw")
	await frames(5)
	check(runtime.elapsed == 0.125 and runtime._handlers[PERIODIC].samples == 0
		and unit.global_position == position and runtime.target == enemy, "Pause freezes action and periodic time")
	mission.toggle_tactical_pause()
	await frames(3)
	unit.set_physics_process(false)
	check(runtime.elapsed > 0.125 and runtime.roll(ACTION, 6, 0.5), "Resuming preserves the unused draw and elapsed time")
	runtime.finish(token)
	check(unit.has_player_order and unit.target_position == ARENA + Vector2(130, 0)
		and runtime._handlers[ACTION].finishes == 1, "Newest paused assignment executes once")
	unit.free()
	enemy.free()


func check_paused_callbacks() -> void:
	var unit := spawn()
	var runtime: RUNTIME = unit.unit_abilities
	var enemy := resident("peasant", ARENA + Vector2(70, 0))
	var token := runtime.start(ACTION, enemy, &"first")
	var outcomes: Array[StringName] = []
	runtime.outcome_resolved.connect(func(_token, outcome): outcomes.append(outcome))
	runtime.action_finished.connect(func(_token, reason): outcomes.append(reason))
	mission.toggle_tactical_pause()
	unit.issue_player_move_order(ARENA + Vector2(130, 0))
	runtime.change_phase(token, &"second")
	runtime.resolve(token, &"impact")
	enemy.free()
	runtime.finish(token)
	check(runtime.phase == &"first" and runtime.owns_motion and runtime.target == null
		and outcomes.is_empty() and not unit.has_player_order,
		"Paused callbacks detach a removed target without advancing the action or applying orders")
	mission.toggle_tactical_pause()
	unit._physics_process(0.125)
	unit._physics_process(0.125)
	check(outcomes == [&"invalid_target"] and runtime._handlers[ACTION].advances == 0
		and unit.has_player_order and unit.target_position == ARENA + Vector2(130, 0),
		"Resuming terminates the invalid action once before any advance and applies the saved order")
	unit.free()


func check_lifecycle() -> void:
	var unit := spawn()
	var runtime: RUNTIME = unit.unit_abilities
	var target := resident("peasant", ARENA + Vector2(70, 0))
	var connections: int = target.died.get_connections().size()
	var token := runtime.start(ACTION, target, &"first")
	check(target.died.get_connections().size() == connections + 1, "Target subscription exists only during execution")
	runtime.finish(token)
	check(target.died.get_connections().size() == connections, "Target subscription is disconnected")
	token = runtime.start(ACTION, target, &"first")
	target.free()
	check(runtime.active_id.is_empty() and runtime.target == null, "Removed target releases ownership")
	target = resident("peasant", ARENA + Vector2(70, 0))
	token = runtime.start(ACTION, target, &"first")
	target.take_damage(1000.0)
	check(runtime.active_id.is_empty() and target.is_dead(), "Participant death interrupts immediately")
	target.free()
	target = resident("peasant", ARENA + Vector2(70, 0))
	token = runtime.start(ACTION, target, &"first")
	check(mission.zombie_infection.infect(target), "Manual Infection accepts the target")
	target.player_infection_timer.timeout.emit()
	var clip := target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	var converted: Node2D = mission._owned_zombies().back()
	check(runtime.active_id.is_empty() and converted.unit_abilities != null
		and converted.unit_abilities != runtime and mission.progression.state.virus == 0,
		"Conversion interrupts and attaches a fresh runtime without Virus")
	converted.free()
	target = resident("peasant", ARENA + Vector2(70, 0))
	target.begin_encounter(Color.GREEN, unit)
	target.receive_zombie_attack(1.0, 1.0, unit)
	target.transformation_timer.timeout.emit()
	clip = target.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	converted = mission._owned_zombies().back()
	check(converted.unit_abilities != null and mission.progression.state.virus == 1,
		"Combat conversion receives abilities and earns one Virus")
	converted.free()
	token = runtime.start(ACTION, null, &"first")
	unit.issue_player_move_order(ARENA + Vector2(100, 0))
	unit.current_health = 0.1
	unit.apply_racial_effect(P.FURY, P.NODES[P.FURY].effects[0])
	unit._physics_process(0.25)
	unit._die()
	runtime.finish(token)
	var events: Events = runtime._handlers[EVENTS]
	check(unit.is_dead and not unit.is_in_group("player_units") and not unit.has_player_order
		and events.deaths == 1 and events.death_roll and runtime._handlers[PERIODIC].samples == 0,
		"Lethal direct expenditure ends the action, drops orders and fires one death hook")
	unit._physics_process(1.0)
	check(runtime._handlers[PERIODIC].samples == 0 and not runtime.roll(ACTION, 9, 1.0),
		"Dead units cannot advance or roll outside the death event")
	unit.free()


func check_building() -> void:
	var building: InteractiveBuilding = mission.buildings[0]
	var unit := spawn(building.layout.exterior())
	var runtime: RUNTIME = unit.unit_abilities
	unit.issue_player_building_order(building)
	var token := runtime.start(ACTION, null, &"first")
	var position: Vector2 = unit.global_position
	building._update_attackers(0.1)
	building._choose_crossing()
	check(unit.global_position == position and building._crossing != unit and building.attackers.has(unit),
		"Assault owner respects the unit motion lock")
	runtime.finish(token)
	building.cancel_assault(unit)
	unit.free()
	var victim := resident("peasant", building.layout.interior())
	victim.building_task = building
	victim.interior_building = building
	building.residents.append(victim)
	victim.apply_player_infection(10.0)
	victim.player_infection_timer.timeout.emit()
	var clip := victim.get_node_or_null("ResidentConversionVisual")
	if clip != null:
		clip._physics_process(clip.DURATION)
	unit = mission._owned_zombies().back()
	runtime = unit.unit_abilities
	check(runtime != null and unit.interior_building == building and building.monsters.has(unit)
		and not unit.can_receive_player_orders(), "Indoor conversion adopts the initialized unit")
	token = runtime.start(ACTION, null, &"first")
	position = unit.global_position
	unit.issue_player_move_order(ARENA)
	building._update_battle(0.1)
	check(token > 0 and unit.global_position == position and unit._deferred_order.is_empty(),
		"Indoor movement respects ownership and rejects exterior commands")
	runtime.finish(token)
	unit.free()


func run() -> void:
	seed(423)
	check_catalog()
	mission = MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	mission.progression = P.new(profile_path)
	mission.mission_build = test_build()
	var preplaced := ZOMBIE.instantiate()
	preplaced.position = ARENA
	mission.add_child(preplaced)
	root.add_child(mission)
	for human in mission.villagers:
		human.autonomous_movement_enabled = false
		human.threat_detection.detection_enabled = false
	await frames(6)
	check(preplaced.unit_abilities != null and preplaced.unit_abilities._handlers[EVENTS].lives == 1,
		"Preplaced fixture is prepared before entering the scene")
	preplaced.free()
	check_initialization()
	check_runtime()
	check_orders()
	check_callbacks()
	await check_motion_and_combat()
	await check_pause()
	check_paused_callbacks()
	check_lifecycle()
	check_building()
	var last := spawn()
	var runtime: RUNTIME = last.unit_abilities
	runtime.start(ACTION, null, &"first")
	last.issue_player_move_order(ARENA + Vector2(100, 0))
	mission.queue_free()
	await frames(3)
	check(runtime.actor == null and runtime.active_id.is_empty() and runtime._handlers[ACTION].finishes == 1,
		"Mission disposal cleans up the action exactly once")
	if FileAccess.file_exists(profile_path):
		DirAccess.remove_absolute(profile_path)
	print("Unit ability framework: %d/%d passed" % [checks - failures, checks])
	quit(1 if failures else 0)
