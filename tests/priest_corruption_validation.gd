# Godot --headless --path . --fixed-fps 60 --script tests/priest_corruption_validation.gd
extends SceneTree

const MAP = preload("res://scenes/village_simulation_map.tscn")
const ZOMBIE = preload("res://scenes/zombie.tscn")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const ORIGIN := Vector2(2340, 955)
var mission: Node2D
var priest: Node2D
var ai: Node
var ability: RefCounted
var targets: Array[Node2D] = []
var escorts: Array[Node2D] = []
var guard: Node2D
var guard_peer: Node2D
var detected: Array[int] = []
var sanctified: Array[int] = []
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok: print("PASS: ", message)
	else:
		failures += 1
		push_error(message)

func sync_space() -> void:
	await physics_frame
	await process_frame
	await physics_frame
	await process_frame

func fixture() -> void:
	mission = MAP.instantiate()
	mission.configure_progression(PROGRESSION.new("user://priest_corruption_validation_%d.cfg" % OS.get_process_id()))
	root.add_child(mission)
	ai = mission.get_node("VillageDefense").priest_ai
	priest = ai.actor
	ability = mission.zombie_infection
	targets.clear()
	escorts.clear()
	detected.clear()
	sanctified.clear()
	var guards: Array[Node2D] = []
	for actor in mission.villagers:
		actor.set_physics_process(false)
		actor.threat_detection.set_physics_process(false)
		actor.local_warning.set_physics_process(false)
		actor.global_position = ORIGIN + Vector2(-900.0, mission.villagers.find(actor) * 10.0)
		if actor.priest_guard != null: escorts.append(actor)
		elif actor.guard_ai != null: guards.append(actor)
		elif actor.get_meta("village_role") == "peasant": targets.append(actor)
	guard = guards[0]
	guard_peer = guards[1]
	ai.corruption_rng.seed = 412
	ai.corruption_detected.connect(func(target): detected.append(target.get_instance_id()))
	ai.maledictum_succeeded.connect(func(target): sanctified.append(target.get_instance_id()))
	priest.global_position = ORIGIN
	await sync_space()

func dispose() -> void:
	mission.queue_free()
	await process_frame
	await process_frame

func blocker(at: Vector2) -> StaticBody2D:
	var obstacle := StaticBody2D.new()
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(12, 44)
	collision.shape = shape
	obstacle.add_child(collision)
	mission.add_child(obstacle)
	obstacle.global_position = at
	return obstacle

func infect_at(index: int, offset: Vector2) -> Node2D:
	var target := targets[index]
	target.global_position = ORIGIN + offset
	check(target.apply_player_infection(10.0), "Fixture applies normal hidden infection to resident %d" % index)
	return target

func expose(target: Node2D) -> void:
	check(target.expose_infection() and priest.threat_detection.learn_exposure(target), "Fixture commits exposure and priest knowledge")

func detection_and_knowledge() -> void:
	await fixture()
	var eye: Sprite2D = ai._corruption_visual
	var a := infect_at(0, Vector2(80, 0))
	var b := infect_at(1, Vector2(0, 80))
	var c := infect_at(2, Vector2(-251, 0))
	var civilian := targets[3]
	civilian.global_position = ORIGIN + Vector2(15, 27)
	civilian.unit_vision.face(Vector2.RIGHT)
	guard.global_position = ORIGIN + Vector2(20, -16)
	guard.unit_vision.face(Vector2.RIGHT)
	escorts[0].global_position = ORIGIN + Vector2(74, 0)
	escorts[0].unit_vision.face(Vector2.RIGHT)
	var a_id := a.get_instance_id()
	var b_id := b.get_instance_id()
	var wall := blocker(ORIGIN + Vector2(40, 0))
	await sync_space()
	check(ai.corruption_enabled and priest.unit_vision.panoramic and priest.unit_vision.radius == 250.0,
		"Mission enables the abilities with the existing 250-unit circular sight")
	check(ai.maledictum_cooldown == 0.0 and not ai.update_maledictum(0.5), "Ready initially, but hidden and uninfected humans cannot be cast on")
	ai.update_corruption(0.0)
	check(eye.visible and eye.frame == 0 and eye.texture.get_size() == Vector2(320, 168)
		and eye.hframes == 4 and eye.vframes == 3 and eye.get_parent() == priest,
		"One world-space eye is immediately visible at zero progress and uses the 12-frame production atlas")
	ai.update_corruption(0.5)
	check(ai.detection_progress.size() == 1 and ai.detection_progress.has(b_id), "Out-of-range, obstructed and uninfected residents give no progress")
	wall.position += Vector2(0, -160)
	await sync_space()
	priest.has_destination = true
	ai.update_corruption(0.0)
	ai.update_corruption(1.0)
	check(is_equal_approx(ai.detection_progress[a_id], 1.0) and is_equal_approx(ai.detection_progress[b_id], 1.5)
		and priest.has_destination and is_equal_approx(ai.max_detection_progress, 0.75), "Passive timing is independent and the maximum drives one indicator")
	check(eye.frame == 8 and priest.find_children("CorruptionFeedback", "Sprite2D", false, false).size() == 1,
		"The eye shows the maximum with a single sprite regardless of the number of candidates")
	check(a.get_node_or_null("InfectionMark") != null and a.get_node_or_null("ExposedInfectionMark") == null
		and not a.has_exposed_infection(), "The existing player mark remains the sole target marker during hidden incubation")
	b.global_position = ORIGIN + Vector2(0, 251)
	ai.update_corruption(0.25)
	check(not ai.detection_progress.has(b_id) and is_equal_approx(ai.max_detection_progress, 0.625), "Range exit resets only the lost target and changes the maximum")
	check(eye.frame == 6 and eye.visible, "The eye immediately falls back from the leading target to the next current frame")
	wall.global_position = ORIGIN + Vector2(40, 0)
	await sync_space()
	ai.update_corruption(0.25)
	check(ai.detection_progress.is_empty() and ai.max_detection_progress == 0.0, "Wall occlusion clears partial progress and hides the progress indicator")
	check(not eye.visible, "The eye hides after the last valid target is lost")
	wall.queue_free()
	await sync_space()
	ai.update_corruption(0.0)
	ai.update_corruption(0.25)
	b.global_position = ORIGIN + Vector2(0, 90)
	await sync_space()
	ai.update_corruption(0.0)
	ai.update_corruption(1.74)
	check(detected.is_empty() and not a.has_exposed_infection() and not b.has_exposed_infection(), "Both targets must restart the full interval")
	var timer_left: float = a.player_infection_timer.time_left
	ai.update_corruption(0.01)
	check(detected == [a_id] and not b.has_exposed_infection() and is_equal_approx(ai.max_detection_progress, 0.875),
		"Completing the leading target preserves the next maximum behind the completion flash")
	var exposure_mark := a.get_node_or_null("ExposedInfectionMark") as Sprite2D
	check(eye.frame == 11 and eye.visible and exposure_mark != null and exposure_mark.visible
		and exposure_mark.position == a.exposure_mark_position() and exposure_mark.texture.get_size() == Vector2(48, 48)
		and a.get_node("InfectionMark").visible, "Exposure opens the eye fully and adds the static seal above the original Infection mark")
	eye._physics_process(eye.DETECTION_HOLD)
	check(eye.frame == 9 and eye.visible, "Completing the visual hold reveals the live progress of the remaining target")
	ai.update_corruption(0.25)
	check(detected.size() == 2 and a.has_exposed_infection() and b.has_exposed_infection() and not c.has_exposed_infection(), "Two uninterrupted observations commit once each")
	check(a.is_available_for_infection() and a.threat_reaction.is_exposure_frozen() and b.threat_reaction.is_exposure_frozen()
		and a.player_infection_timer.time_left == timer_left and mission.infected_residents == 0 and mission.killed_residents == 0,
		"Every discovered carrier freezes without changing incubation or population credit")
	b._physics_process(b.threat_reaction.action_remaining)
	check(b.threat_reaction.reaction_state == b.threat_reaction.Reaction.FLEEING and not b.threat_reaction.has_attacker(),
		"An exposed carrier outside starts fleeing even if no guard has struck")
	check(ai.detection_progress.is_empty() and ai._corruption_visual._completion > 0.0, "The success flash survives removal from progress tracking")
	eye._physics_process(eye.DETECTION_HOLD)
	check(not eye.visible, "The eye hides after the final success hold expires")
	check(escorts.all(func(actor): return actor.threat_detection.knows_exposure(a)), "Both linked personal guards receive identity knowledge")
	check(guard.threat_detection.knows_exposure(a) and civilian.threat_detection.knows_exposure(a)
		and not guard_peer.threat_detection.knows_exposure(a), "Knowledge reaches local listeners and stays unavailable to a distant guard")
	check(mission.get_node("VillageAlert").level < mission.get_node("VillageAlert").Level.ALARM, "Exposure does not activate the global alarm")
	guard.guard_ai.sense()
	civilian.threat_detection._physics_process(0.0)
	check(guard.guard_ai.visible_enemies.has(a) and civilian.threat_reaction.episode_active, "Informed guard recognizes the threat and an unarmed witness reacts")
	check(not civilian.try_melee_contact(a), "Exposure does not authorize an unarmed civilian to attack")
	escorts[0].priest_guard.update_ai(1.0 / 60.0)
	check(escorts[0].encounter_participants.has(a) and ai.maledictum_target == null, "Personal guard enters melee independently of Maledictum")
	escorts[0]._on_encounter_attack_timer_timeout()
	check(a.current_health < a.max_health and a.threat_reaction.has_attacker() and a.threat_reaction.is_exposure_frozen(),
		"A guard hit registers the pursuer without interrupting the exposure freeze")
	a.global_position = ORIGIN + Vector2(290, 0)
	check(guard.threat_detection.knows_exposure(a) and not guard.threat_detection._is_visible_target(a), "Permanent identity knowledge does not expose the carrier's current position")
	check(exposure_mark.visible and exposure_mark.global_position == a.global_position + a.exposure_mark_position(),
		"The seal follows the carrier and persists after loss of sight")
	ai.update_corruption(2.0)
	check(detected.size() == 2, "Exposed carriers are never detected again")
	priest.take_damage(1000.0)
	check(a.has_exposed_infection() and b.has_exposed_infection() and escorts[0].threat_detection.knows_exposure(a)
		and ai.detection_progress.is_empty() and ai._corruption_visual._completion == 0.0, "Priest death clears its feedback and preserves committed exposure and local knowledge")
	check(not eye.visible and exposure_mark.visible, "Priest death clears the eye while the carrier keeps the seal")
	await dispose()

func casting_and_timing() -> void:
	await fixture()
	var a := infect_at(0, Vector2(70, 0))
	var b := infect_at(1, Vector2(70, 45))
	var hidden := infect_at(2, Vector2(0, 75))
	await sync_space()
	expose(a)
	expose(b)
	var picked := {}
	var all_started := true
	for attempt in 24:
		if not ai.update_maledictum(0.25):
			all_started = false
			break
		var chosen: Node2D = ai.maledictum_target
		picked[chosen] = true
		ai.update_maledictum(0.25)
		if attempt == 0:
			check(ai.maledictum_target == chosen and ai.maledictum_progress == 0.25 and not chosen.has_sanctified_infection(), "A valid cast holds its original target and commits nothing early")
		ai.interrupt_maledictum(&"test_reset")
	check(all_started and picked.size() == 2 and not picked.has(hidden) and sanctified.is_empty() and ai.maledictum_cooldown == 0.0,
		"Reproducible random selection can pick either valid target; interrupted casts award nothing")
	b.global_position = ORIGIN + Vector2(300, 0)
	check(ai.update_maledictum(0.0) and ai.maledictum_target == a, "Out-of-range exposed target is ineligible")
	var wall := blocker(ORIGIN + Vector2(35, 0))
	await sync_space()
	check(not ai.update_maledictum(0.5) and ai.maledictum_target == null and sanctified.is_empty()
		and ai.maledictum_cooldown == 0.0, "Occlusion interrupts a cast without a success event or cooldown")
	check(a.get_node_or_null("MaledictumBeam") == null, "Interrupted casts produce no beam")
	check(not ai.update_maledictum(0.0), "A new cast cannot begin through an opaque obstacle")
	wall.queue_free()
	await sync_space()
	check(ai.update_maledictum(0.0), "A valid target can be acquired again after the wall is gone")
	a.global_position = ORIGIN + Vector2(251, 0)
	check(not ai.update_maledictum(0.5) and ai.maledictum_target == null and ai.maledictum_cooldown == 0.0,
		"Leaving range during a cast clears it without consuming the cooldown")
	a.global_position = ORIGIN + Vector2(70, 0)
	await sync_space()
	ai.update_corruption(0.0)
	ai.update_corruption(0.7)
	ai.update_maledictum(0.0)
	ai.update_maledictum(0.2)
	var hidden_id := hidden.get_instance_id()
	var progress: float = ai.detection_progress[hidden_id]
	var eye_frame: int = ai._corruption_visual.frame
	mission.toggle_tactical_pause()
	priest.set_physics_process(true)
	await sync_space()
	check(paused and ai.maledictum_progress == 0.2 and ai.detection_progress[hidden_id] == progress
		and ai._corruption_visual.frame == eye_frame, "Live tactical pause freezes cast, detection and the eye")
	priest.set_physics_process(false)
	mission.toggle_tactical_pause()
	priest.take_damage(1.0)
	ai.update_maledictum(0.29)
	check(not a.has_sanctified_infection() and ai.maledictum_target == a, "Nonlethal damage alone leaves the cast active through 0.49 seconds")
	check(a.get_node_or_null("MaledictumBeam") == null, "The beam is absent before the 0.5-second cast commits")
	ai.update_maledictum(0.01)
	check(a.has_sanctified_infection() and a.has_exposed_infection() and a.has_player_infection()
		and sanctified == [a.get_instance_id()] and ai.maledictum_target == null and ai.maledictum_cooldown == 10.0,
		"At 0.5 seconds one successful cast preserves infection and starts the 10-second cooldown")
	var beam := a.get_node_or_null("MaledictumBeam")
	var head: float = beam.get("_head_y") if beam != null else 0.0
	var feet: float = a.body_visual_sprite().position.y
	var initial_tip: float = beam.get("_front_y") if beam != null else 0.0
	check(beam != null and beam.visible and initial_tip < a.exposure_mark_position().y
		and a.get_node("ExposedInfectionMark").visible,
		"Commit starts the effect high above the carrier without delaying suppression")
	mission.toggle_tactical_pause()
	priest.set_physics_process(true)
	await sync_space()
	check(ai.maledictum_cooldown == 10.0, "Live tactical pause freezes a successful cast's cooldown")
	check(is_instance_valid(beam) and beam.get("_front_y") == initial_tip and beam.get("_elapsed") == 0.0,
		"Tactical pause freezes the descent, reflected light and particles")
	priest.set_physics_process(false)
	mission.toggle_tactical_pause()
	var original_speed := Engine.time_scale
	Engine.time_scale = 2.0
	for _tick in 21:
		await physics_frame
	check(is_instance_valid(beam) and beam.get("_front_y") > initial_tip and beam.get("_front_y") < head
		and beam.get("_flow_opacity") > 0.0, "At 2× the resumed light approaches the target from above")
	a.global_position += Vector2(15, -7)
	for _tick in 10:
		await physics_frame
	check(is_instance_valid(beam) and beam.get("_front_y") > head and beam.get("_front_y") < feet
		and beam.get("_flow").global_position == a.global_position
		and beam.get("_body_light").global_position == a.body_visual_sprite().global_position,
		"The light reaches the upper body and tracks a moving carrier in both layers")
	for _tick in 12:
		await physics_frame
	var arrival_alpha: float = beam.get("_flow_opacity") if is_instance_valid(beam) else 0.0
	check(is_instance_valid(beam) and beam.get("_front_y") >= feet and arrival_alpha > 0.65,
		"The light reaches the feet before its trailing glow fades")
	var backdrop: Node2D = beam.get("_flow") if is_instance_valid(beam) else null
	var sparks: Node2D = beam.get("_back_sparks") if is_instance_valid(beam) else null
	for _tick in 14:
		await physics_frame
	check(is_instance_valid(beam) and beam.get("_flow_opacity") > 0.0 and beam.get("_flow_opacity") < arrival_alpha,
		"The curtain fades after passing over the carrier")
	for _tick in 18:
		await physics_frame
	Engine.time_scale = original_speed
	check(not is_instance_valid(beam) and not is_instance_valid(backdrop) and not is_instance_valid(sparks)
		and a.get_node("ExposedInfectionMark").visible, "The 2× one-shot and its layers are removed and the seal remains")
	ai.update_corruption(9.75)
	check(is_equal_approx(ai.maledictum_cooldown, 0.25) and not ai.update_maledictum(0.25), "Cooldown advances by gameplay delta and blocks re-cast")
	ai.update_corruption(0.25)
	b.global_position = ORIGIN + Vector2(70, 45)
	check(ai.update_maledictum(0.0) and ai.maledictum_target != a, "Cooldown expires, but the sanctified carrier cannot be chosen again")
	ai.interrupt_maledictum(&"test_reset")
	# Use the normal actor entry point for priority arbitration.
	check(ai.update_maledictum(0.0), "A new cast starts from zero")
	var during_beacon := infect_at(3, Vector2(0, 95))
	priest.defense.last_stand.operator = priest
	priest._physics_process(0.0)
	priest._physics_process(0.5)
	check(ai.maledictum_target == null and ai.maledictum_cooldown == 0.0 and ai.last_maledictum_interruption == &"holy_beacon",
		"Holy Beacon operation interrupts casting through the resident AI")
	check(ai.detection_progress.get(during_beacon.get_instance_id(), -1.0) == 0.5,
		"Passive detection continues through a higher-priority action with valid sight")
	priest.defense.last_stand.operator = null
	var church: Node = priest.defense.last_stand.church
	priest.interior_building = church
	ai.update_corruption(2.0)
	check(ai.detection_progress.is_empty() and not ai.update_maledictum(0.0), "The priest cannot detect or sanctify outside through building occupancy")
	priest.interior_building = null
	priest._physics_process(1.0 / 60.0)
	check(ai.maledictum_target != null, "Normal priest AI can start a cast after the priority is released")
	priest.take_damage(1000.0)
	check(ai.maledictum_target == null and a.has_sanctified_infection() and ai.last_maledictum_interruption == &"priest_unavailable", "Priest death interrupts its active cast and preserves prior sanctification")
	await dispose()

func terminal_outcomes_and_economy() -> void:
	await fixture()
	var a := infect_at(0, Vector2(80, 0))
	var b := infect_at(1, Vector2(0, 80))
	var c := infect_at(2, Vector2(60, 60))
	await sync_space()
	guard.global_position = ORIGIN + Vector2(60, 60)
	expose(a)
	ai.update_maledictum(0.0)
	var converted_id := a.get_instance_id()
	a.take_damage(1000.0, guard)
	check(a.is_converted() and not ai.update_maledictum(0.5) and ai.maledictum_cooldown == 0.0
		and not a.has_exposed_infection() and a.get_node_or_null("InfectionMark").is_queued_for_deletion(),
		"A guard kill before the commit converts normally, clears presentation and interrupts the cast")
	check(not a.get_node("ExposedInfectionMark").visible and a.get_node("ExposedInfectionMark").is_queued_for_deletion(),
		"Conversion immediately hides and removes the exposure seal")
	ai.update_corruption(0.0)
	ai.update_corruption(1.0)
	b.player_infection_timer.timeout.emit()
	ai.update_corruption(1.0)
	check(b.is_converted() and not ai.detection_progress.has(b.get_instance_id()) and not detected.has(b.get_instance_id()),
		"Incubation expiry during detection removes the terminal target without false exposure")
	check(not mission.dead_resident_ids.has(converted_id) and ability.recovery_progress == 0, "Conversions cannot also be counted as deaths or award recovery")
	check(c.has_exposed_infection() and c.sanctify_infection(), "Surviving exposed target receives permanent transformation suppression")
	var player_mark: Node2D = c.get_node("InfectionMark")
	c.player_infection_timer.timeout.emit()
	check(c.has_sanctified_infection() and c.player_infection_timer.is_stopped() and not c.is_converted() and player_mark.visible,
		"Sanctification blocks even a stale incubation callback and preserves the existing player mark")
	var before: int = ability.charges
	check(not ability.infect(c) and ability.charges == before, "Sanctified carrier rejects a repeated application without charge cost")
	var room: Node = priest.defense.last_stand.church
	room.residents.append(c)
	check(not ability.infect_occupant(room) and ability.charges == before, "Building selection also rejects the sanctified occupant")
	room.residents.erase(c)
	var monster := ZOMBIE.instantiate() as Node2D
	monster.position = ORIGIN + Vector2(65, 60)
	mission.add_child(monster)
	monster.set_physics_process(false)
	for index in range(3, 7):
		targets[index].take_damage(1000.0, monster)
	check(ability.recovery_progress == 4, "Four ordinary player kills accumulate four recovery steps")
	c.receive_zombie_attack(1000.0, 1.0, monster, true)
	check(c.is_dead() and c.infection_source == c.InfectionSource.PLAYER_ABILITY and not c.has_exposed_infection()
		and ability.charges == before + 1 and ability.recovery_progress == 0 and mission.dead_resident_ids.has(c.get_instance_id()),
		"Monster lethal hit cannot re-infect and the sanctified kill completes a charge")
	check(not c.get_node("ExposedInfectionMark").visible and c.get_node("ExposedInfectionMark").is_queued_for_deletion(),
		"An ordinary death immediately hides and removes the exposure seal")
	c.take_damage(1000.0, monster)
	c._complete_conversion()
	check(ability.charges == before + 1 and ability.recovery_progress == 0 and not mission.converted_resident_ids.has(c.get_instance_id()), "Duplicate terminal callbacks cannot create a zombie or duplicate recovery")
	var human_kill := infect_at(7, Vector2(80, 55))
	human_kill.expose_infection()
	human_kill.sanctify_infection()
	human_kill.take_damage(1000.0, guard)
	check(human_kill.is_dead() and not human_kill.killed_by_player_monster and ability.recovery_progress == 0, "Human kill uses normal death and grants no recovery")
	for target in targets.slice(8, 13):
		target.apply_player_infection(10.0)
		target.expose_infection()
		target.sanctify_infection()
		target.take_damage(1000.0, monster)
	check(ability.charges == before + 2 and ability.recovery_progress == 0, "Five sanctified kills alone also restore exactly one charge")
	check(mission.mission_build.virus_earned == 0 and mission.progression.state.virus == 0,
		"Player Infection and blocked transformations do not award Virus through either lethal path")
	await dispose()

func defender_weapon_integration() -> void:
	await fixture()
	var carrier := infect_at(0, Vector2(90, 0))
	var bystander := targets[1]
	bystander.global_position = ORIGIN + Vector2(65, 0)
	guard.global_position = ORIGIN + Vector2(45, 0)
	guard.unit_vision.face(Vector2.RIGHT)
	guard.defense_ranged_weapon = true
	guard.defense_weapon_range = 150.0
	guard.defense_ranged_damage = 8.0
	guard.defense_projectile_speed = 360.0
	await sync_space()
	expose(carrier)
	check(not guard.try_fire_defense_bolt(carrier), "An uninformed shooter cannot fire at an exposed human")
	priest.defense.report_exposure(priest, carrier)
	var post = priest.defense.organized.controller(guard)
	post.sample_fortified_threats()
	check(post.enemies.has(carrier) and not post.enemies.has(bystander), "Fortified defender samples locally known carriers alongside ordinary threats")
	check(guard.try_fire_defense_bolt(carrier), "An informed shooter can use its native ranged weapon on the carrier")
	for frame in 12:
		await physics_frame
	check(carrier.current_health == carrier.max_health - 8.0 and bystander.current_health == bystander.max_health,
		"A physical projectile hits the chosen carrier and ignores intervening ordinary residents")
	var remaining_health: float = carrier.current_health
	guard.ranged_ready_at = 0.0
	var wall := blocker(ORIGIN + Vector2(70, 0))
	await sync_space()
	check(not guard.try_fire_defense_bolt(carrier) and carrier.current_health == remaining_health, "Ranged attack requires the shooter's own current line of sight")
	wall.queue_free()
	await dispose()

func interior_integration() -> void:
	await fixture()
	var last: Node = priest.defense.last_stand
	var room: Node = last.church
	var carrier := infect_at(0, Vector2.ZERO)
	var protector := escorts[0]
	var occupants := [priest, carrier, protector]
	for i in occupants.size():
		var resident: Node2D = occupants[i]
		resident.global_position = room.layout.interior(float(i) * 15.0, 35.0)
		resident.interior_building = room
		resident.building_task = room
		room.residents.append(resident)
	protector.global_position = carrier.global_position + Vector2(6, 0)
	await sync_space()
	protector.unit_vision.face_for_pose(Vector2.LEFT)
	priest._physics_process(0.0)
	priest._physics_process(2.0)
	check(carrier.has_exposed_infection() and ai.maledictum_target == carrier, "Settled priest can detect and begin casting on a visible occupant of the same room")
	last.sheltered_priest = priest
	last.church_bell_ends_at = priest.defense.elapsed + 1.0
	priest._physics_process(0.5)
	check(ai.maledictum_target == null and ai.maledictum_cooldown == 0.0 and ai.last_maledictum_interruption == &"church_duty",
		"Church bell preparation overrides a cast inside the church")
	last.church_bell_ends_at = INF
	priest._physics_process(0.0)
	priest._physics_process(0.5)
	check(carrier.has_sanctified_infection(), "An interior cast can succeed when bell and signal duties are clear")
	check(not ai._corruption_visual.visible and not carrier.get_node("InfectionMark").visible
		and not carrier.get_node("ExposedInfectionMark").visible and carrier.get_node_or_null("MaledictumBeam") == null,
		"Occupied interiors suppress the eye, both marks and beam without affecting the cast")
	check(protector.threat_detection._is_visible_target(carrier), "Personal guard has local knowledge and direct interior sight")
	room._update_residents(0.0)
	check(protector.encounter_participants.has(carrier), "An informed personal guard uses existing interior combat on the visible carrier")
	protector._on_encounter_attack_timer_timeout()
	check(carrier.threat_reaction.is_exposure_frozen() and not room.departing.has(carrier),
		"An attacked carrier freezes before starting an interior escape")
	carrier._physics_process(carrier.threat_reaction.action_remaining)
	check(room.departing.has(carrier), "After freezing, the attacked carrier uses normal exit from a safe interior")
	await dispose()

func escape_to_assigned_home() -> void:
	await fixture()
	var carrier: Node2D
	for actor in mission.villagers:
		if actor.get_meta("village_role") == "artisan":
			carrier = actor
			break
	var response: Node = carrier.threat_reaction
	response.frozen_duration = Vector2.ONE
	response.hesitation_probability = 0.0
	var home: InteractiveBuilding = mission.shelter_buildings[carrier.private_shelter_marker(true)]
	var workshop: InteractiveBuilding = mission.shelter_buildings[carrier.private_shelter_marker()]
	carrier.global_position = Vector2(1410, 1760)
	priest.global_position = Vector2(1540, 1815)
	await sync_space()
	check(carrier.apply_player_infection(10.0), "Artisan starts with a normal hidden infection")
	ai.update_corruption(0.0)
	ai.update_corruption(ai.zombie_detection_seconds)
	check(response.is_exposure_frozen() and response.action_remaining == 1.0,
		"Exposure forces the existing stun even when normal hesitation probability is zero")
	if not response.is_exposure_frozen():
		await dispose()
		return
	check(carrier.sanctify_infection(), "Maledictum allows observing the complete shelter and barricade sequence")
	var origin := carrier.global_position
	var protector := escorts[0]
	protector.global_position = origin + Vector2(10, 0)
	carrier._physics_process(0.4)
	carrier.take_damage(5.0, protector)
	check(carrier.global_position == origin and response.is_exposure_frozen()
		and not response.has_route and is_equal_approx(response.action_remaining, 0.6),
		"The carrier stays still and an intervening hit neither skips nor restarts the stun")
	carrier._physics_process(0.6)
	check(response.reaction_state == response.Reaction.FLEEING and response.has_route,
		"The carrier starts an escape route after the full stun")
	protector.global_position = Vector2(1540, 1815)
	carrier.set_physics_process(true)
	var ran := false
	var returned_home := false
	for frame in 900:
		await physics_frame
		if response.reaction_state == response.Reaction.FLEEING and carrier.global_position.distance_to(origin) > 24.0:
			ran = true
		if response.reaction_state == response.Reaction.SEEKING_SHELTER and not response.has_attacker():
			returned_home = returned_home or response.home_destination.is_equal_approx(home.shelter_approach())
		if carrier.interior_building == home and home.door_hp > home.rules.initial_door_hp:
			break
	check(ran and returned_home, "After breaking contact the carrier keeps running to the assigned home entrance")
	check(carrier.interior_building == home and carrier.interior_building != workshop
		and home.door_closed and home.door_hp > home.rules.initial_door_hp,
		"The artisan enters the residence, closes the door and starts reinforcing it")
	await dispose()

func moving_carrier_melee() -> void:
	await fixture()
	priest.global_position = Vector2(1540, 1815)
	var carrier := infect_at(0, Vector2(1410, 1760) - ORIGIN)
	expose(carrier)
	carrier.sanctify_infection()
	var protector := escorts[0]
	protector.global_position = carrier.global_position - Vector2(32, 0)
	protector.unit_vision.face(Vector2.RIGHT)
	protector.priest_guard.receive_exposure(carrier)
	carrier.navigation_agent.avoidance_enabled = false
	await sync_space()
	protector.set_physics_process(true)
	var damage_times: Array[int] = []
	var last_health: float = carrier.current_health
	var advanced_at_each_hit := true
	for frame in 240:
		await physics_frame
		var previous_position := carrier.global_position
		carrier.velocity = Vector2.RIGHT * carrier.threat_reaction.fleeing_speed
		carrier.move_and_slide()
		if carrier.current_health < last_health:
			damage_times.append(frame)
			last_health = carrier.current_health
			advanced_at_each_hit = advanced_at_each_hit and carrier.global_position.x > previous_position.x
		if damage_times.size() == 2: break
	check(damage_times.size() == 2 and advanced_at_each_hit, "Personal guard catches and strikes the carrier twice while it is still running at normal flee speed")
	check(damage_times.size() == 2 and absi(damage_times[1] - damage_times[0] - roundi(protector.attack_interval * 60.0)) <= 1,
		"Mobile contact preserves the personal guard's normal attack interval")
	await dispose()

func effect_cleanup() -> void:
	await fixture()
	var carriers: Array[Node2D] = [
		infect_at(0, Vector2(70, 0)),
		infect_at(1, Vector2(70, 45)),
		infect_at(2, Vector2(0, 75)),
	]
	for carrier in carriers:
		expose(carrier)

	var beams: Array[Node] = []
	var entered: Node2D
	for phase in carriers.size():
		check(ai.update_maledictum(0.0), "A live exterior carrier is available for cleanup case %d" % phase)
		var carrier: Node2D = ai.maledictum_target
		if not is_instance_valid(carrier):
			await dispose()
			return
		ai.update_maledictum(0.5)
		var beam := carrier.get_node_or_null("MaledictumBeam") as Node2D
		check(beam != null and beam.visible, "Cleanup case %d starts a visible one-shot" % phase)
		if beam == null:
			await dispose()
			return
		beams.append(beam)
		if phase == 0:
			entered = carrier
			carrier.interior_building = priest.defense.last_stand.church
			check(not beam.visible and beam.is_queued_for_deletion() and not carrier.get_node("ExposedInfectionMark").visible,
				"Crossing inside stops a live beam and hides the seal")
		elif phase == 1:
			carrier.take_damage(1000.0)
			check(not beam.visible and beam.is_queued_for_deletion(), "Target death stops the beam immediately")
		ai.update_corruption(10.0)
		await sync_space()
		if phase == 0:
			entered.interior_building = null
			check(entered.get_node("ExposedInfectionMark").visible and entered.get_node("InfectionMark").visible
				and entered.get_node_or_null("MaledictumBeam") == null, "Leaving the room restores both marks without replaying the beam")
	var exit_eye: Node2D = ai._corruption_visual
	var exit_mark: Node2D = entered.get_node("ExposedInfectionMark")
	check(is_instance_valid(beams[-1]), "The third beam is still active when the mission exits")
	await dispose()
	check(not is_instance_valid(exit_eye) and not is_instance_valid(exit_mark)
		and beams.all(func(effect): return not is_instance_valid(effect)), "Mission exit frees the eye, the mark and all beams")


func restart_state() -> void:
	await fixture()
	check(ai.detection_progress.is_empty() and ai.maledictum_target == null and ai.maledictum_cooldown == 0.0
		and ability.recovery_progress == 0 and ability.charges == 3, "A new mission has fresh detection, cast, cooldown and economy state")
	check(not ai._corruption_visual.visible and targets[0].get_node_or_null("ExposedInfectionMark") == null
		and targets[0].get_node_or_null("MaledictumBeam") == null, "A restarted mission has no carried-over presentation")
	await dispose()

func run() -> void:
	await detection_and_knowledge()
	await casting_and_timing()
	await terminal_outcomes_and_economy()
	await defender_weapon_integration()
	await interior_integration()
	await escape_to_assigned_home()
	await moving_carrier_melee()
	await effect_cleanup()
	await restart_state()
	print("IDEA-004: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
