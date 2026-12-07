extends SceneTree

const MISSION = preload("res://scenes/village_simulation_map.tscn")
const MONSTER = preload("res://scenes/zombie.tscn")

var mission: Node2D
var last: Node
var defense: Node
var alert: Node
var priest: Node2D
var guards: Array
var protectors: Array
var checks := 0
var failed := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, description: String) -> void:
	checks += 1
	if value:
		print("PASS: ", description)
	else:
		failed += 1
		push_error(description)

func step() -> void:
	await physics_frame
	await process_frame

func wait_for(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if predicate.call(): return true
		await step()
	return predicate.call()

func setup() -> void:
	if is_instance_valid(mission):
		mission.queue_free()
		await step()
		await step()
	mission = MISSION.instantiate()
	root.add_child(mission)
	last = mission.get_node("LastStand")
	defense = mission.get_node("VillageDefense")
	alert = defense.alert
	priest = mission.get_node("Villagers/Priest30")
	guards = mission.villagers.filter(func(actor): return actor.guard_ai != null)
	protectors = mission.villagers.filter(func(actor): return actor.priest_guard != null)
	for actor in mission.villagers:
		actor.autonomous_movement_enabled = false
		actor.threat_detection.detection_enabled = false
	for i in 4:
		await step()
	await wait_for(func(): return last.church.shelter_approach().is_finite(), 150)

func shelter(witness: bool) -> bool:
	priest.global_position = last.church.shelter_approach()
	if witness:
		var monster := MONSTER.instantiate()
		monster.position = priest.position + Vector2(0, 95)
		mission.add_child(monster)
		monster.set_physics_process(false)
		monster.get_node("AggroArea").monitoring = false
		priest.autonomous_movement_enabled = true
		await step()
		priest.threat_reaction.recognize_threat(monster)
		check(priest.threat_reaction.shelter_after_sighting, "A visible living zombie marks the priest's shelter episode")
		priest.autonomous_movement_enabled = false
		monster.queue_free()
		await step()
		priest.global_position = last.church.shelter_approach()
	if not last.church.request_shelter(priest):
		return false
	return await wait_for(func(): return priest.interior_building == last.church, 180)

func priest_steps_on_church_floor() -> bool:
	var layout: BuildingInterior = last.church.layout
	var feet := layout.to_local(priest.global_position + Vector2.DOWN * BuildingInterior.ACTOR_FEET_Y)
	return Geometry2D.is_point_in_polygon(feet, layout.outline) and ChurchCutaway.FLOOR_OBSTACLES.all(
		func(bounds: Rect2) -> bool: return not bounds.has_point(feet))


func priest_walks_to_rest() -> void:
	var target: Vector2 = last.church._rest.get(priest, Vector2.INF)
	var floor_only := target.is_finite()
	for frame in 660:
		floor_only = floor_only and priest_steps_on_church_floor()
		if priest.global_position.distance_to(target) <= 2.0:
			break
		await step()
	check(floor_only and priest.global_position.distance_to(target) <= 2.0,
		"Priest walks from the threshold to a valid resting place without stepping on masonry or furniture")


func wing_roofs_and_facades_align() -> bool:
	var body: Node = last.church.get_parent()
	for name in ["WestWing", "EastWing"]:
		var wing := body.find_child(name, true, false) as Sprite2D
		var facade := body.find_child(name + "Facade", true, false) as Sprite2D
		var eave := body.find_child(name + "Eave", true, false) as Sprite2D
		var rear_slope := body.find_child(name + "RearSlope", true, false) as Polygon2D
		if wing == null or facade == null or eave == null or rear_slope == null:
			return false
		if facade.modulate.a != 1.0 or eave.modulate.a > 0.01 or rear_slope.modulate.a > 0.01:
			return false
		if rear_slope.texture != wing.texture or not rear_slope.global_transform.is_equal_approx(wing.global_transform):
			return false
		var roof_edge := wing.to_global(wing.offset + facade.region_rect.position - wing.region_rect.position)
		if not facade.to_global(facade.offset).is_equal_approx(roof_edge):
			return false
	return true

func church_alarm_and_beacon() -> void:
	await setup()
	check(guards.all(func(actor): return last.church_search_route(actor).size() == 3),
		"Every starting ordinary guard has three accessible church observation points")
	check(await shelter(true), "Priest physically enters the church")
	check(last.church.door_closed and last.church.door_hp == 500.0 and last.church.signal_sealed,
		"Full crossing seals the 500 HP door in the same physics frame")
	check(alert.level == alert.Level.NORMAL and is_finite(last.church_bell_ends_at), "Personal sighting starts a timer before any global alert")
	var cutaway: ChurchCutaway = last.church.layout.church_cutaway
	check(cutaway != null and cutaway.get_parent().modulate.a == 0.0, "The roof hides the authored interior without disabling the work positions")
	var exterior: Sprite2D = last.church.layout.exterior_art
	var tower := exterior.get_node_or_null("BeaconTower") as Sprite2D
	var flame: AnimatedSprite2D = last.beacon_fire
	var mission_audio := mission.get_node("MissionAudio")
	var audio = mission_audio._audio
	check(tower != null and flame != null and flame.get_parent() == tower and not flame.visible
		and not audio.diagnostics().loops.has(&"beacon"), "The covered tower starts unlit and silent")
	check(tower != null and tower.to_global(Vector2(0.0, tower.region_rect.size.y)).is_equal_approx(exterior.to_global(exterior.offset)),
		"The covered tower joins the lower facade edge to edge without the old platform underneath")
	var camera := mission.get_node("Camera2D") as Camera2D
	camera._set_zoom_level(camera.max_zoom)
	check(await wait_for(func(): return cutaway.get_parent().modulate.a > 0.99, 30), "Zoom reveal exposes the cutaway")
	check(exterior.modulate.a < 0.01 and exterior.is_ancestor_of(tower), "The covered tower fades with the exterior when the church opens")
	check(wing_roofs_and_facades_align(), "The rear slopes share the wing texture and registration and fade while the window facades stay visible")
	check(priest.get_node_or_null("BellPullPose") == null, "The walk to the rope uses normal locomotion")
	for actor in protectors:
		actor.global_position = last.door_post(actor.priest_guard.slot) + Vector2(0, 22)
		actor.autonomous_movement_enabled = true
	check(await wait_for(func(): return protectors.all(func(actor):
		return actor.global_position.distance_to(last.door_post(actor.priest_guard.slot)) <= actor.arrival_tolerance), 100),
		"Both bodyguards physically take their doorway posts while the village is still calm")
	var civilian: Node2D = mission.villagers.filter(func(actor): return actor.escort != null and actor.escort.can_recruit())[0]
	civilian.global_position = defense.organized.center + Vector2(0, 68)
	check(defense.steadfast(civilian), "Sheltered priest gives courage from the church before the bell")
	civilian.global_position += Vector2(0, 600)
	check(defense.steadfast(civilian), "Courage has the existing residual effect")
	var guard: Node2D = guards[0]
	guard.global_position = Vector2(1390, 669)
	civilian.global_position = Vector2(1412, 665)
	civilian.escort.courage = 1.0
	check(await wait_for(func(): return last._bell_at_rope, 780), "The rope approach goes around church furnishings")
	var ends_at: float = last.church_bell_ends_at
	check(await wait_for(func(): return defense.elapsed >= ends_at - 0.1, 700), "Countdown uses mission time")
	check(alert.level == alert.Level.NORMAL and not alert.activate_church_bell(priest), "An early call cannot complete the church bell")
	check(last.church.resident_at_work(priest) and priest_steps_on_church_floor() and cutaway._rope.distance_to(ChurchCutaway.ROPE_REST) > 1.0,
		"Priest reaches the role's work point and takes the rope before the first stroke")
	check(await wait_for(func(): return alert.level == alert.Level.ALARM, 25), "Church bell raises the global level at the end of the pull")
	check(alert.bell_source == alert.BellSource.CHURCH and alert.danger == 0.0, "Alarm identifies the church and starts the usual danger meter at zero")
	check(alert.bell_audio.playing, "The church plays the shared bell sound on successful activation")
	var priest_pose := priest.get_node_or_null("BellPullPose") as Sprite2D
	check(priest_pose != null and priest_pose.visible and priest_pose.region_rect.position.y == 2 * ChurchCutaway.BELL.CELL.y,
		"Priest uses the five-frame shared rope clip over the tower audio")
	check(await wait_for(func(): return absf(last.church_bell.rotation) > 0.01, 12)
		and last._ringing_audio == alert.bell_audio, "The tower bell swings to the shared recording")
	check(protectors[0].get_node_or_null("BellPullPose") == null, "Church ringing pose is scoped to its priest")
	check(guards.all(func(actor): return actor.guard_ai.church_inspection_until > defense.elapsed and not actor.guard_ai.mobilizing), "Ordinary guards receive church inspection instead of square mobilization")
	check(protectors.all(func(actor): return actor.guard_ai == null), "Bodyguards stay assigned to the doorway")
	guard.autonomous_movement_enabled = true
	civilian.autonomous_movement_enabled = true
	check(await wait_for(func(): return civilian.escort.leader == guard.guard_ai, 100), "Guard recruits a visible citizen during the church route")
	var route: PackedVector2Array = guard.guard_ai.church_inspection_route
	check(route.size() == 3 and Array(route).all(func(point): return last.keeps_door_clear(point, last.defense_spacing)), "Church route uses three exterior observation points and leaves the doorway clear")
	check(await wait_for(func(): return guard.guard_ai.church_inspection_until < 0.0, 1250), "Guard completes the observation route and resumes ALARM duties")
	check(guard.guard_ai.church_inspection_index == route.size() and civilian.escort.leader == guard.guard_ai, "The observation task ends with its follower still in the group")
	last.church._damage_entrance(90.0)
	alert.add_danger(alert.danger_threshold)
	check(alert.level == alert.Level.ORGANIZED_DEFENSE and last.operator == priest and last.signal_remaining == 10.0,
		"Entering organized defense starts a ten-second beacon preparation with the priest already inside")
	check(not last.construction_enabled and last.church.door_hp == 410.0 and last.wave == last.Wave.UNSENT,
		"Beacon starts ahead of construction without restoring the door or starting the wave early")
	last.church._damage_entrance(410.0)
	last.church.request_resident_exit(priest)
	check(not last.church.departing.has(priest), "Early sheltered priest stays inside during organized defense after a breach")
	check(await wait_for(func(): return last.church.resident_at_work(priest), 220), "Priest physically approaches the separate hearth position")
	check(priest_steps_on_church_floor(), "Hearth working pose is anchored to the floor in front of the fireplace")
	check(last.signal_remaining >= 9.95, "The hearth countdown starts after arrival")
	check(await wait_for(func(): return priest.get_node_or_null("HearthWorkPose") != null, 12), "Priest enters the hearth clip")
	var remaining: float = last.signal_remaining
	paused = true
	for i in 4:
		await step()
	check(last.signal_remaining == remaining, "Tactical pause freezes the working clip and its timer")
	paused = false
	priest.global_position = last.church.layout.to_global(Vector2(-36, -66))
	await step()
	await step()
	check(last.signal_remaining == 10.0 and not priest.get_node("HearthWorkPose").visible and cutaway._embers == 0.0,
		"Leaving the hearth before contact releases the pose and resets the unlit hearth")
	check(await wait_for(func(): return last.church.resident_at_work(priest), 220), "The interrupted operator walks back to retry")
	check(await wait_for(func(): return last.beacon_lit, 615), "Hearth contact lights the beacon after preparation")
	check(alert.level == alert.Level.LAST_STAND and last.wave == last.Wave.TRAVELING and is_equal_approx(last.travel_remaining, 90.0),
		"The beacon starts the regular 90-second reinforcement timer")
	var voice = audio._loops.get(&"beacon")
	check(voice != null and voice.event == &"environment.fire.loop" and voice.following.get_ref() == flame,
		"Ignition starts the original positional fire loop at the upper brazier")
	check(flame != null and flame.visible and flame.is_playing() and flame.animation == &"burn"
		and flame.get_node("Firelight").is_visible_in_tree(), "The upper chamber lights with the original flame clip")
	var ignition_frame := flame.frame
	check(await wait_for(func(): return flame.frame != ignition_frame, 14), "The covered flame advances through its animation frames")
	check(await wait_for(func(): return not priest.get_node("HearthWorkPose").visible, 45), "The finite action releases the priest's pose")
	check(cutaway._embers > 0.99 and not last.church.resident_at_work(priest), "The fire stays lit after the work position is released")

func interrupted_bells() -> void:
	await setup()
	check(await shelter(true), "Priest starts preparation in the breach fixture")
	last.church._damage_entrance(500.0)
	await step()
	await step()
	check(not is_finite(last.church_bell_ends_at) and alert.level < alert.Level.ALARM, "A destroyed door cancels the attempt")
	check(not alert.bell_audio.playing, "An interrupted bell stays silent")
	alert.set_debug_level(alert.Level.ALARM)
	check(not alert.bell_audio.playing, "The debug selector changes the level without ringing")

	await setup()
	check(await shelter(true), "Priest starts preparation in the square-first fixture")
	var guard: Node2D = guards[0]
	guard.global_position = defense.bell.global_position + Vector2(0, 39)
	check(defense.ring(guard), "Ordinary guard physically rings the square bell")
	check(alert.bell_audio.playing, "The square plays the shared bell sound on successful activation")
	await step()
	await step()
	check(not is_finite(last.church_bell_ends_at) and alert.bell_source == alert.BellSource.SQUARE
		and guard.guard_ai.mobilizing and guard.guard_ai.church_inspection_until < 0.0, "Square bell cancels the church countdown and preserves normal mobilization")

	await setup()
	check(await shelter(false), "Priest can shelter without a personal sighting")
	check(last.church.door_hp == 500.0 and not is_finite(last.church_bell_ends_at), "Shelter and doorway posts do not require a sighting, but the bell does")
	await priest_walks_to_rest()

	await setup()
	check(await shelter(true), "Priest starts preparation before transformation")
	priest._start_transformation(null, true)
	await step()
	await step()
	check(not is_finite(last.church_bell_ends_at) and alert.level < alert.Level.ALARM, "Starting transformation cancels the bell")
	var nearby: Node2D = guards[0]
	nearby.global_position = defense.organized.center + Vector2(0, 68)
	check(defense.steadfast(nearby), "A living priest still provides church morale while transforming")

func run() -> void:
	await church_alarm_and_beacon()
	await interrupted_bells()
	mission.queue_free()
	await step()
	print("Church bell: ", checks - failed, "/", checks)
	quit(1 if failed else 0)
