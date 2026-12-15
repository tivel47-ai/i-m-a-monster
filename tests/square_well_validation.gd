# Godot --headless --path . --script tests/square_well_validation.gd --fixed-fps 60
extends SceneTree

const MISSION = preload("res://scenes/village_simulation_map.tscn")
const WELL = preload("res://scripts/square_well.gd")
const VISIT_FRAMES := int((WELL.FINISH_AT + WELL.PICKUP_TIME) * 60.0) + 2

var checks := 0
var failures := 0
var mission: Node2D
var well: WELL
var zone: ActivityZone2D


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures += 1
		push_error(description)


func step() -> void:
	await physics_frame
	await process_frame


func until(predicate: Callable, steps: int) -> bool:
	for _index in steps:
		if predicate.call():
			return true
		await step()
	return predicate.call()


func send_to_work(actor: Node2D, start: Vector2) -> void:
	actor._stop_movement()
	actor.global_position = start
	actor.home_weight = 0.0
	actor.social_weight = 0.0
	actor.wander_weight = 0.0
	actor.work_weight = 100.0
	actor.activity_zone_paths.assign([actor.get_path_to(zone)])
	actor.wait_remaining = 0.0
	actor.autonomous_movement_enabled = true


func also_assign_square(actor: Node2D) -> void:
	actor.activity_zone_paths.append(actor.get_path_to(mission.get_node("ActivityZones/WorkSquare")))


func check_hoist() -> void:
	var previous := well._bail
	var longest_step := 0.0
	var lowered_frames := 0
	var raised_frames := 0
	var tethered := true
	var submerged := false
	for _index in VISIT_FRAMES:
		await step()
		if well._time > WELL.LIFT_END or well.is_free():
			break
		var travel := well._bail.y - previous.y
		longest_step = maxf(longest_step, absf(travel))
		if travel > 0.02:
			lowered_frames += 1
		if travel < -0.02:
			raised_frames += 1
		tethered = tethered and well._rope_end.is_equal_approx(well._bail)
		submerged = submerged or (well._bail.y >= WELL.WATER_LEVEL_Y and well._full)
		previous = well._bail
	check(lowered_frames >= 45 and raised_frames >= 40 and longest_step < 0.65,
		"The pail visibly travels down and up with intermediate positions across both crank turns")
	check(tethered, "The rope end follows the same pail through both turns and the pause at the bottom")
	check(submerged and well._water_touched_at > WELL.LOWER_START and well._water_touched_at < WELL.LOWER_END,
		"The pail crosses the waterline, fills under water and rises above it")
	check(well._bail.y + WELL.PAIL_OFFSET.y + WELL.PAIL_SIZE.y < WELL.WATER_LEVEL_Y and well._full,
		"The full pail clears the water before it swings out for placement")


func check_queue(worker: Node2D) -> void:
	var first: Node2D = mission.get_node("Villagers/Peasant1")
	var middle: Node2D = mission.get_node("Villagers/Peasant2")
	var last: Node2D = mission.get_node("Villagers/Peasant3")
	var overflow: Node2D = mission.get_node("Villagers/Peasant4")
	var queue_entry := well.approach_position() + Vector2(-9.0, -4.0)
	var square := mission.get_node("ActivityZones/WorkSquare")
	var nav: RID = worker.navigation_agent.get_navigation_map()
	for offset in [WELL.APPROACH_POINT] + WELL.QUEUE_POINTS:
		var point := well.to_global(offset)
		check(zone.contains_world_point(point) and NavigationServer2D.map_get_closest_point(nav, point).distance_to(point) < 0.5,
			"The approach or waiting point %s is inside WorkWell and on the authored mesh" % point)
	send_to_work(worker, Vector2(1352, 857))
	check(await until(func(): return well._worker == worker, 190), "The queue scenario starts with one resident drawing water")
	also_assign_square(worker)
	for actor in [first, middle, last]:
		send_to_work(actor, queue_entry)
		check(await until(func(): return actor.current_zone == zone, 20), "%s selects the well through the schedule" % actor.name)
		also_assign_square(actor)
		check(await until(func(): return well._queue.has(actor) and actor.global_position.y > queue_entry.y + 22.0, 75),
			"%s joins in arrival order and walks towards a waiting position" % actor.name)
	check(well._queue == [first, middle, last] and well._worker == worker,
		"The busy well accepts exactly three waiting residents in arrival order")
	send_to_work(overflow, queue_entry)
	check(await until(func(): return overflow.current_zone == zone, 20), "A fourth waiter initially selects the well")
	also_assign_square(overflow)
	check(await until(func(): return overflow.current_zone == square, 65) and not well._queue.has(overflow) and well._worker == worker,
		"A fourth waiter skips the well and chooses the next activity while the well is still busy")
	for actor in [first, middle]:
		check(await until(func(): return well._worker == worker and well._queue.has(actor) and actor.global_position.distance_to(
			well.to_global(WELL.QUEUE_POINTS[well._queue.find(actor)])) <= WELL.QUEUE_DISTANCE + 0.5, 90),
			"%s stops at a separate waiting point (%s, elapsed %.2f)" % [actor.name, actor.global_position, well._elapsed])
	middle.queue_free()
	check(await until(func(): return well._queue == [first, last], 5) and well._queue_requests.size() == 2,
		"A removed waiter relinquishes the place without changing the order")
	check(await until(func(): return well._worker == first, VISIT_FRAMES + 120) and well._picking_up,
		"The first waiter walks to the crank and picks up the pail left by the previous resident (%s, %s, %s)" % [
			first.global_position, first.current_zone, well._worker])
	check(worker.current_zone == square and worker.has_destination,
		"After setting the pail down, the previous worker has resumed the ordinary schedule")
	check(await until(func(): return well._worker == first and well._queue == [last] and last.global_position.distance_to(
		well.to_global(WELL.QUEUE_POINTS[0])) <= WELL.QUEUE_DISTANCE + 0.5, 120),
		"The remaining waiter moves up and stops at the front waiting point (%s, target %s, %s, %s)" % [
			last.global_position, last.destination, last.current_zone, well._queue])
	check(await until(func(): return well._worker == last, VISIT_FRAMES + 245) and well._queue.is_empty(),
		"The next remaining waiter works after the first and the queue drains (%s, target %s, %s, %s)" % [
			last.global_position, last.destination, last.current_zone, well._next_worker])
	check(await until(func(): return well.is_free() and last.current_zone == square, VISIT_FRAMES + 30) and well._grounded,
		"The final waiter leaves for the next activity and the pail stays on the ground")


func run() -> void:
	seed(1204)
	mission = MISSION.instantiate()
	root.add_child(mission)
	well = mission.get_node("SquareWell") as WELL
	zone = mission.get_node("ActivityZones/WorkWell") as ActivityZone2D
	for actor in mission.villagers:
		actor.autonomous_movement_enabled = false
		actor.threat_detection.detection_enabled = false
	for _index in 5:
		await step()
	var peasant: Node2D = mission.get_node("Villagers/Peasant6")
	var artisan: Node2D = mission.get_node("Villagers/Artisan20")
	var nav: RID = peasant.navigation_agent.get_navigation_map()
	check(zone.get_node(zone.location_path) == well and zone.contains_world_point(well.work_position()),
		"The real work zone owns a reachable operating point at the well")
	var projected := NavigationServer2D.map_get_closest_point(nav, well.work_position())
	check(projected.distance_to(well.work_position()) < 0.5,
		"The operating point lies on the authored navigation mesh (%s → %s)" % [well.work_position(), projected])
	var mechanism := well.get_node("Visual/Mechanism") as Node2D
	var well_body := well.get_node("Visual/Body") as Sprite2D
	check(mechanism.get_parent() == well_body.get_parent() and not well_body.get_parent().y_sort_enabled
		and mechanism.get_index() > well_body.get_index(),
		"The rope and pail draw over the well body inside a single world-sorted visual group")
	var original_sprite: Sprite2D = peasant.body_visual_sprite()
	send_to_work(peasant, Vector2(1352, 857))
	check(await until(func(): return well._worker == peasant, 160),
		"A peasant selects WorkWell, walks to the crank and starts the clip")
	check(peasant.global_position.distance_to(well.work_position()) <= WELL.ARRIVAL_DISTANCE + 0.75,
		"The peasant reaches the operating point with his physical body")
	var work_sprite: Sprite2D = peasant.body_visual_sprite()
	check(work_sprite != original_sprite and work_sprite.texture == WELL.poses_for(peasant),
		"Work displays the peasant's assigned appearance with the dedicated pose atlas")
	var artisan_start := artisan.global_position
	artisan.autonomous_movement_enabled = true
	artisan.global_position = well.work_position()
	check(not well.work(artisan, 0.016) and well._worker == peasant,
		"A second resident cannot take an occupied mechanism")
	artisan.autonomous_movement_enabled = false
	artisan.global_position = artisan_start
	await check_hoist()
	check(await until(func(): return well._grounded, 90), "The pail touches down before release")
	check(await until(well.is_free, 75) and peasant.body_visual_sprite() == original_sprite and well._grounded,
		"The clip ends with the peasant back in his normal visual and the pail on the ground")
	for _index in 12:
		await step()
	check(well.is_free(), "The same visit does not immediately restart the completed clip")
	peasant.autonomous_movement_enabled = false
	peasant.global_position = Vector2(1350, 790)
	await step()
	await step()
	send_to_work(artisan, Vector2(1352, 857))
	var artisan_started := await until(func(): return well._worker == artisan, 160)
	check(artisan_started, "An artisan can operate the well on the next visit (%s, %s, %s, %s)" % [
		artisan.global_position, artisan.destination, artisan.current_zone, artisan.is_performing_activity])
	check(artisan.body_visual_sprite().texture == WELL.ARTISAN_POSES and well._picking_up,
		"A later visit retrieves the previous pail and uses the artisan pose atlas")
	artisan.autonomous_movement_enabled = false
	check(await until(well.is_free, 5) and artisan.body_visual_sprite().name == "ArtisanVisual" and well._grounded,
		"Interrupting before pickup releases the station and leaves the pail in place")
	send_to_work(artisan, Vector2(1352, 857))
	check(await until(func(): return well._worker == artisan and not well._grounded, 190),
		"On retry the artisan picks up the grounded pail")
	check(await until(well.is_free, VISIT_FRAMES) and well._grounded and artisan.body_visual_sprite().name == "ArtisanVisual",
		"The artisan finishes a full repeat cycle and returns to the normal visual")
	artisan.autonomous_movement_enabled = false
	artisan.global_position = Vector2(1300, 820)
	await check_queue(peasant)
	print("Square well: ", checks - failures, "/", checks)
	mission.queue_free()
	await step()
	quit(0 if failures == 0 else 1)
