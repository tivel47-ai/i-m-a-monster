# Godot --headless --path . --script tests/conversion_attention_validation.gd --fixed-fps 60
extends "res://tests/local_combat_noise_validation.gd"

const PROGRESSION = preload("res://scripts/zombie_progression.gd")

class FixedBuild extends "res://scripts/zombie_mission_build.gd":
	var form := ""
	func roll_conversion_form() -> String:
		return form


func run() -> void:
	await setup()
	await check_visible_clip()
	await clear_map()
	await setup()
	await check_brute()
	await clear_map()
	await setup()
	await check_interior()
	await clear_map()
	await setup()
	await check_priority()
	await clear_map()
	await setup()
	await check_instant()
	await clear_map()
	print("Conversion attention validation finished, failures: ", failures)
	quit(1 if failures else 0)


func choose_form(form: String) -> void:
	var build := FixedBuild.new(PROGRESSION._fresh_state(), 16, true)
	build.form = form
	map.mission_build = build


func check_visible_clip() -> void:
	var observer = map.villagers[1]
	var back = map.villagers[2]
	var distant = map.villagers[3]
	var guard = map.villagers.filter(func(a): return a.guard_variant == &"sword")[0]
	enable(observer, ORIGIN - Vector2(70, 0))
	enable(back, ORIGIN + Vector2(55, 55))
	enable(distant, ORIGIN - Vector2(260, 0))
	enable(guard, ORIGIN - Vector2(0, 85))
	await frames(4)
	check(observer.threat_detection.can_see(source) and not back.threat_detection.can_see(source),
		"Witness in front, second resident facing away")
	check(map.zombie_infection.infect(source), "Actual hidden infection")
	await frames(590)
	check(not observer.local_warning.attention_point.is_finite() and not guard.local_warning.attention_point.is_finite()
		and source.defense.alert.level == 0, "No response during ten-second incubation")
	await frames(15)
	check(source.has_node("ResidentConversionVisual") and observer.local_warning.attention_point == ORIGIN,
		"Visible human gesture attracts attention")
	await frames(45)
	check(not observer.local_warning.look_direction.is_zero_approx()
		and not guard.local_warning.look_direction.is_zero_approx(), "Civilian and guard watch")
	check(not back.local_warning.attention_point.is_finite() and not distant.local_warning.attention_point.is_finite(),
		"No hearing or distant notification")
	var facing := Vector2.from_angle(observer.unit_vision.facing_angle())
	check(facing.dot(observer.position.direction_to(ORIGIN)) > 0.95, "Visible pose and sector turn to the resident")
	var wait_left: float = observer.wait_remaining
	var other = map.villagers[4]
	other.position = observer.position - Vector2(55, 0)
	noise.emit_from(other, NOISE.CRY)
	paused = true
	var clip = source.get_node("ResidentConversionVisual")
	var phase: int = clip._frame
	await frames(20)
	paused = false
	check(clip._frame == phase and observer.local_warning.attention_point == ORIGIN,
		"Pause and competing cry preserve the first look")
	await frames(73)
	check(is_instance_valid(source) and observer.wait_remaining == wait_left and observer.local_warning.attention_point == ORIGIN,
		"Watch continues to the end of mutation without resuming activity")
	check(guard.guard_ai.memory.incidents.is_empty() and guard.guard_ai.visible_enemies.is_empty()
		and observer.get_recognized_threat() == null and not observer.threat_reaction.episode_active
		and not observer.local_warning.has_report() and source.defense.alert.level == 0,
		"No combat target, report, panic or suspicion before spawn")
	check(not back.local_warning.attention_point.is_finite(), "Unseen mutation remains silent")
	await frames(14)
	check(not is_instance_valid(source) and observer.threat_detection.awareness == observer.threat_detection.Awareness.RECOGNIZING,
		"Normal recognition starts only after spawn")
	await frames(65)
	check(observer.threat_reaction.episode_active and not observer.local_warning.attention_point.is_finite(),
		"Real threat takes priority over observation")


func check_brute() -> void:
	choose_form(PROGRESSION.BRUTE)
	var artisan = map.villagers.filter(func(a): return a.get_meta("village_role") == "artisan")[0]
	enable(artisan, ORIGIN - Vector2(92, 0))
	var blocked = map.villagers[2]
	enable(blocked, ORIGIN - Vector2(0, 80))
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(10, 110)
	wall.add_child(shape)
	wall.position = ORIGIN - Vector2(45, 0)
	map.add_child(wall)
	await frames(5)
	source._complete_conversion()
	check(source.get_node("ResidentConversionVisual").is_brute and not artisan.local_warning.attention_point.is_finite(),
		"Wall blocks view of brute intro")
	check(blocked.local_warning.attention_point == ORIGIN, "Initial view from the north")
	wall.position = ORIGIN - Vector2(0, 40)
	shape.shape.size = Vector2(60, 10)
	await frames(45)
	check(blocked.local_warning.look_direction.is_zero_approx(), "Line of sight rechecked before stopping")
	await frames(60)
	check(artisan.local_warning.attention_point == ORIGIN and not artisan.local_warning.look_direction.is_zero_approx(),
		"New witness can notice the transition to mutation")
	check(not blocked.local_warning.attention_point.is_finite(), "Obstacle still prevents observation")
	await frames(39)
	check(is_instance_valid(source) and not artisan.local_warning.look_direction.is_zero_approx()
		and not artisan.threat_reaction.episode_active, "Longer brute clip retains a peaceful observer")
	await frames(35)
	check(not is_instance_valid(source), "Brute spawns on the original timeline")


func check_interior() -> void:
	var room = map.shelter_buildings[map.get_node("VillagePointsOfInterest/Home1")]
	var observer = map.villagers[1]
	for actor in [source, observer]:
		actor.global_position = room.shelter_approach()
		check(room.request_shelter(actor), "Shelter accepted")
		for i in 180:
			if actor.interior_building == room: break
			await frames(1)
		if actor.interior_building != room:
			check(false, "Resident did not reach interior")
			return
	# Let the occupants finish their door assignment before testing a free witness.
	room.door_hp = room.max_door_hp()
	await frames(120)
	observer.autonomous_movement_enabled = true
	observer.threat_detection.detection_enabled = true
	observer.unit_vision.face_for_pose(observer.position.direction_to(source.position))
	var outsider = map.villagers[2]
	enable(outsider, room.shelter_approach())
	await frames(3)
	check(room.resident_at_rest(observer), "Indoor witness has no repair or exit assignment")
	check(observer.threat_detection.can_see(source), "Free indoor witness has sight")
	source._complete_conversion()
	await frames(50)
	check(not observer.local_warning.look_direction.is_zero_approx() and not outsider.local_warning.attention_point.is_finite(),
		"Only witnesses in the same room react")
	await frames(90)
	check(room.monsters.size() == 1 and observer.local_warning.look_direction.is_zero_approx(),
		"Room takes over combat at spawn")


func check_priority() -> void:
	var observer = map.villagers[1]
	var second = map.villagers[2]
	enable(observer, ORIGIN - Vector2(70, 0))
	observer.local_warning.hearing_radius = 0.0
	second.position = ORIGIN + Vector2(0, 45)
	await frames(4)
	source._complete_conversion()
	second._complete_conversion()
	await frames(45)
	check(observer.local_warning.attention_point == ORIGIN and not observer.local_warning.look_direction.is_zero_approx(),
		"Two conversions share one look even when hearing is disabled")
	observer.local_warning._accept_report(ORIGIN)
	await frames(26)
	check(observer.threat_reaction.episode_active and not observer.local_warning.attention_point.is_finite(),
		"Confirmed danger interrupts the look and the mutation cannot restart it")
	var idle = map.villagers[3]
	enable(idle, ORIGIN - Vector2(0, 70))
	source.defense.alert.set_debug_level(source.defense.alert.Level.ALARM)
	await frames(3)
	map.villagers[4].position = ORIGIN
	map.villagers[4]._complete_conversion()
	check(not idle.local_warning.attention_point.is_finite(), "No distraction after the bell")


func check_instant() -> void:
	choose_form(PROGRESSION.HOUND)
	var observer = map.villagers[1]
	enable(observer, ORIGIN - Vector2(70, 0))
	await frames(4)
	source._complete_conversion()
	check(not source.has_node("ResidentConversionVisual") and not observer.local_warning.attention_point.is_finite(),
		"Instant conversion has no fabricated preparation")
