extends "res://tests/civilian_armament_validation.gd"
## Focused checks of the presentation and its real gameplay entry points.
## Run with a graphics backend and -- --capture for a 1280 x 720 mission image.

const EQUIPMENT = preload("res://scripts/civilian_equipment_visual.gd")
const CIVILIAN = preload("res://scripts/peasant_visual.gd")
var _phases: Array[StringName] = []


func run() -> void:
	await start_mission()
	check(EQUIPMENT.ART.size() == mission.civilian_weapon_catalog.weapons.size(), "One specific art entry per catalogue weapon")
	for role in ["peasant", "artisan"]:
		var unit := resident(role)
		var body: CIVILIAN = unit._civilian_visual
		check(body._equipment == null, "Unarmed " + role + " has no equipment renderer")
		for id: StringName in EQUIPMENT.ART:
			if role == "peasant" and id == &"hammer":
				continue
			unit.escort.clear_equipment()
			choose_weapon(unit, id)
			unit.escort.arm_from(WEAPONS.Source.SHELTER)
			var layer: EQUIPMENT = body._equipment
			check(layer.weapon == id and layer.is_visible_in_tree(), role + " immediately shows " + str(id))
			unit.escort.arm_from(WEAPONS.Source.CHURCH)
			check(body.get_child_count() == 1 and body._equipment == layer and layer.weapon == id,
				"Repeated armament keeps the existing layer and weapon")
			check(_check_poses(body), role + " " + str(id) + " has attachments on the turntable, walk and run")
			if id == &"hunting_bow":
				_check_bow_poses(body, role)
			elif id == &"pitchfork":
				_check_tool_handedness(body, role)
			elif id == &"torch":
				body._direction = 12
				body._motion = CIVILIAN.Motion.RUN
				body._show_locomotion()
				check(layer.torch_tip.x < layer._grip.x, role + " carries the torch ahead of the face when running west")
		unit.queue_free()
	await frames(2)
	_check_escort_stride()
	await _check_shot(&"sling")
	await _check_shot(&"hunting_bow")
	await _check_indoor_work("--capture" in OS.get_cmdline_user_args())
	if "--capture" in OS.get_cmdline_user_args():
		await _capture()
	await _check_church_work("--capture" in OS.get_cmdline_user_args())
	# Обращение создаёт нового зомби на площадке. Проверяем его последним.
	await _check_melee_and_work()
	print("Civilian equipment presentation: ", checks - failures, "/", checks, " passed")
	quit(0 if failures == 0 else 1)


func _check_poses(body: CIVILIAN) -> bool:
	for facing in 16:
		body._direction = facing
		body._show_turn()
		if not body._equipment._grip.is_finite() or not body._equipment.visible:
			return false
	for facing in range(0, 16, 2):
		body._direction = facing
		for motion in [CIVILIAN.Motion.WALK, CIVILIAN.Motion.RUN]:
			body._motion = motion
			for phase in (12 if motion == CIVILIAN.Motion.WALK else 10):
				body._stride = (phase + 0.1) / (12.0 if motion == CIVILIAN.Motion.WALK else 10.0)
				body._show_locomotion()
				if body._equipment._frame != phase or not body._equipment.visible:
					return false
	return true


func _check_bow_poses(body: CIVILIAN, role: String) -> void:
	var layer: EQUIPMENT = body._equipment
	var correct_atlas := true
	var anchored := true
	var visible_palms := true
	var joins_carry := true
	var recoil := true
	var arrow_handoff := true
	var footprint := true
	var pixels := body._bow_atlas.get_image()
	var normal := body._body_atlas.get_image()
	for direction in range(8):
		body._direction = direction * 2
		body._show_turn()
		var idle_hand := layer._grip
		var idle_angle := layer._angle
		var idle_depth := layer.show_behind_parent
		var size := Vector2i(CIVILIAN.CELL)
		var idle := normal.get_region(Rect2i(Vector2i(body.region_rect.position), size))
		var ground := idle.get_used_rect().end.y
		var bearing := direction * TAU / 8.0
		var aim := Vector2(sin(bearing), cos(bearing) * 0.64).normalized()
		var launch := Vector2.ZERO
		for phase in range(CIVILIAN.ACTION_FRAMES):
			body._show_pose(phase, body._action_view_row() + body._shot_row(),
				body._direction > 8, 1.0, EQUIPMENT.Pose.SHOT)
			correct_atlas = correct_atlas and body.texture == body._bow_atlas and not body.flip_h
			correct_atlas = correct_atlas and body.region_rect.position == Vector2(phase, direction) * CIVILIAN.CELL
			anchored = anchored and layer._grip == layer._source_grip - CIVILIAN.ANCHOR
			anchored = anchored and layer._support_grip == (phase in [2, 3])
			var cell := Vector2i(body.region_rect.position)
			var sprite := pixels.get_region(Rect2i(cell, size))
			var bounds := sprite.get_used_rect()
			visible_palms = visible_palms and sprite.get_pixelv(Vector2i(layer._source_grip)).a > 0.5
			footprint = footprint and absi(bounds.end.y - ground) <= 2 and bounds.position.x > 0 and bounds.end.x < size.x
			if layer._support_grip:
				anchored = anchored and layer._bow_nock.distance_to(layer._other_hand) <= 1.0
				visible_palms = visible_palms and sprite.get_pixelv(Vector2i(layer._source_support)).a > 0.5
				var rest := layer._grip + EQUIPMENT.BOW_REST
				var shaft := rest - layer._bow_arrow_origin
				anchored = anchored and shaft.normalized().dot(layer._bow_aim) > 0.99
				anchored = anchored and layer._bow_aim.dot(aim) > 0.83
				anchored = anchored and layer._bow_arrow_rect.end.x - shaft.length() >= 4.0
			if phase in [0, 7]:
				joins_carry = joins_carry and sprite.get_data() == idle.get_data()
				joins_carry = joins_carry and layer._grip == idle_hand and is_equal_approx(layer._angle, idle_angle)
				joins_carry = joins_carry and layer.show_behind_parent == idle_depth
			elif phase == 3:
				launch = layer._bow_arrow_origin + layer._bow_aim * layer._bow_arrow_rect.get_center().x
			elif phase == 4:
				var flight := layer.bow_arrow_world_transform()
				arrow_handoff = arrow_handoff and flight.origin.is_equal_approx(layer.to_global(launch))
				var length := 26.0 if direction in [0, 4] else 61.5
				arrow_handoff = arrow_handoff and layer._bow_arrow_rect.size.is_equal_approx(Vector2(length, 9.2) * 0.85)
		var drawn: Vector4i = layer._bow_grips[direction][3]
		var release: Vector4i = layer._bow_grips[direction][4]
		var follow_through: Vector4i = layer._bow_grips[direction][5]
		recoil = recoil and Vector2i(drawn.x, drawn.y) == Vector2i(release.x, release.y)
		recoil = recoil and Vector2i(release.z, release.w) != Vector2i(follow_through.z, follow_through.w)
	check(correct_atlas, role + " uses the unmirrored bow atlas for all eight views and phases")
	check(anchored, role + " keeps the string and nocked arrow on the drawing hand until release")
	check(visible_palms, role + " has painted bow-holding palms at the authored sockets")
	check(joins_carry, role + " joins carry without jumping at the hands, body or weapon depth")
	check(recoil, role + " releases with the bow hand planted and the drawing hand recoiling")
	check(arrow_handoff, role + " launches the smaller arrow from the preceding nocked sprite in all eight views")
	check(footprint, role + " keeps the ground contact and fits the whole pose inside each atlas cel")
	body._show_turn()
	check(body.texture == body._body_atlas and layer._pose == EQUIPMENT.Pose.CARRY,
		role + " returns to the normal body atlas and carried bow after a shot")


func _check_tool_handedness(body: CIVILIAN, role: String) -> void:
	var layer: EQUIPMENT = body._equipment
	body._motion = CIVILIAN.Motion.WALK
	body._stride = 0.0
	body._direction = 2
	body._show_locomotion()
	var source_right := layer._source_grip
	var source_left := layer._source_support
	body._direction = 14
	body._show_locomotion()
	check(source_right != source_left and body.flip_h and layer._source_grip == source_left
		and layer._source_support == source_right,
		role + " swaps source sockets across mirrored gait to keep the tool in the right hand")


func _check_escort_stride() -> void:
	var unit := resident("peasant")
	choose_weapon(unit, &"pitchfork")
	unit.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	var body: CIVILIAN = unit._civilian_visual
	var layer: EQUIPMENT = body._equipment
	body.set_physics_process(false)
	body._motion = CIVILIAN.Motion.WALK
	body._direction = 0
	body._show_locomotion()
	var palm := layer._source_grip
	var angle := layer._angle
	body._direction = 15
	body._show_locomotion()
	check(layer._source_grip == palm and layer._angle == angle and not layer.show_behind_parent,
		"The same unmirrored south frame keeps its grip across the turn boundary")
	body._direction = 4
	body._desired_direction = 4
	var stable := true
	for step in 36:
		unit.position += Vector2(1.0, 0.4 if step % 2 == 0 else -0.4)
		body._physics_process(1.0 / 60.0)
		if step >= 8:
			stable = stable and body._last_pose.y in [8, 9] and body._direction == 4
	check(stable, "Alternating corrections along the escort path keep the eastward gait")
	body._direction = 4
	body._motion = CIVILIAN.Motion.WALK
	body._show_locomotion()
	angle = layer._angle
	var unchanged := true
	for step in 12:
		body._stride = (step + 0.1) / 12.0
		body._show_locomotion()
		unchanged = unchanged and layer._angle == angle
	check(unchanged, "The carried tool follows the wrist without reversing as the arms move")
	body.play_impact(Vector2(17, 0), unit.attack_interval)
	check(layer._pose == EQUIPMENT.Pose.MELEE and layer._frame == CIVILIAN.CONTACT_FRAME
		and layer._tool_scale.y < layer._held_scale.y, "Close pitchfork contact foreshortens the visible shaft")
	body._show_turn()
	check(layer._tool_scale == layer._held_scale, "Carrying the pitchfork restores its normal silhouette")
	unit.queue_free()


func _check_melee_and_work() -> void:
	var unit := resident("artisan")
	var body: CIVILIAN = unit._civilian_visual
	var enemy := monster(ARENA + Vector2(19, 0))
	choose_weapon(unit, &"torch")
	unit.escort.arm_from(WEAPONS.Source.RECRUITMENT)
	unit.civilian_weapon_pose_started.connect(func(_id: StringName, phase: StringName): _phases.append(phase))
	var layer: EQUIPMENT = body._equipment
	check(layer._tool_scale.y < layer._held_scale.y, "Carried torch keeps the flame lower than the combat pose")
	var hp: float = enemy.current_health
	unit.civilian_melee_executed.connect(func(_target): check(
		layer._pose == EQUIPMENT.Pose.MELEE and layer._frame == CIVILIAN.CONTACT_FRAME,
		"Actual melee contact renders phase 5 before the damage event returns"), CONNECT_ONE_SHOT)
	check(unit.begin_encounter(Color.WHITE, enemy, true), "Melee fixture creates a real encounter")
	unit.encounter_attack_timer.start(0.34)
	await frames(13)
	check(&"melee_prepare" in _phases and enemy.current_health == hp, "Melee preparation precedes damage")
	var fire_time := layer._frame_time
	var pose := layer._frame
	paused = true
	await frames(4)
	check(layer._frame_time == fire_time and layer._frame == pose, "Tactical pause holds torch and melee pose")
	paused = false
	await frames(15)
	check(&"melee_contact" in _phases and enemy.current_health < hp, "Damage follows the existing encounter timer")
	unit.cancel_encounter()
	await frames(26)
	unit.take_damage(1.0, enemy)
	check(body._clip == CIVILIAN.Clip.HURT and layer.visible, "Nonlethal hit keeps the equipped torch in the reaction")
	await frames(22)
	fire_time = layer._frame_time
	var speed := Engine.time_scale
	Engine.time_scale = 2.0
	await frames(6)
	Engine.time_scale = speed
	check(layer._frame_time - fire_time > 0.15, "Torch flicker uses scaled simulation delta")
	unit.note_barricade_work_visual()
	check(not body._torch_visible and not layer.visible and unit.escort.weapon == &"torch", "Barricade work hides the equipped torch")
	await frames(4)
	check(body._torch_visible and layer.visible, "When work ends the carried torch reappears")
	body.hide()
	check(not body._torch_visible, "An inherited visibility change silences the torch presentation")
	body.show()
	check(body._torch_visible, "Torch visibility resumes with the parent body")
	unit._complete_conversion()
	check(not layer.is_visible_in_tree() and not body._torch_visible and layer.weapon.is_empty(), "Conversion cleans up torch presentation")
	enemy.queue_free()
	await frames(2)


func _check_shot(id: StringName) -> void:
	var unit := resident("peasant")
	var body: CIVILIAN = unit._civilian_visual
	var enemy := monster(ARENA + Vector2(90, 0))
	choose_weapon(unit, id)
	unit.escort.arm_from(WEAPONS.Source.SHELTER)
	aim(unit, id == &"hunting_bow")
	unit.unit_vision.face_at_rest(Vector2.RIGHT)
	await frames(3)
	projectile = null
	unit.civilian_weapon_pose_started.connect(func(_id: StringName, phase: StringName): _phases.append(phase))
	unit.civilian_projectile_released.connect(func(shot): projectile = shot)
	_phases.clear()
	var fired: bool = unit.try_fire_defense_bolt(enemy)
	check(fired and is_instance_valid(projectile), "First " + str(id) + " shot releases immediately")
	if not is_instance_valid(projectile):
		unit.queue_free()
		enemy.queue_free()
		return
	var layer: EQUIPMENT = body._equipment
	var origin: Vector2 = layer.to_global(layer.release_point)
	check(layer._frame == CIVILIAN.CONTACT_FRAME and _phases == [&"release"],
		"Physical projectile starts on the release phase")
	check(origin.is_equal_approx(projectile.global_position + projectile.display_origin_offset)
		and projectile.global_position.is_equal_approx(unit.global_position),
		"Only the displayed muzzle is offset from the physical start")
	if id == &"hunting_bow":
		var launch := layer.bow_arrow_world_transform()
		check(projectile.bow_launch_size.is_equal_approx(launch.get_scale())
			and absf(angle_difference(projectile.bow_launch_angle, launch.get_rotation())) < 0.001
			and absf(angle_difference(projectile.bow_launch_angle, projectile.direction.angle())) > 0.1,
			"An inaccurate bow shot starts in the nocked shape and angle while the physical shot can miss")
	var shot: Node2D = projectile
	var frozen: Vector2 = projectile.global_position
	paused = true
	await frames(5)
	check(is_instance_valid(shot) and shot.global_position == frozen and layer._frame == CIVILIAN.CONTACT_FRAME,
		"Pause holds the physical projectile and release pose")
	paused = false
	await frames(30)
	unit.ranged_ready_at = unit.defense.elapsed + 0.40
	for count in 12:
		unit.try_fire_defense_bolt(enemy)
		await frames(1)
	var preparation := &"wind_sling" if id == &"sling" else &"draw_bow"
	check(preparation in _phases and layer._pose == EQUIPMENT.Pose.SHOT and layer._frame < CIVILIAN.CONTACT_FRAME,
		"Follow-up " + str(id) + " preparation tracks actual readiness")
	await frames(4)
	check(layer._pose == EQUIPMENT.Pose.CARRY and &"release" in _phases, "Aim cancellation ends preparation")
	enemy.global_position = unit.global_position + Vector2(14, 0)
	unit.ranged_ready_at = unit.defense.elapsed
	unit.begin_encounter(Color.WHITE, enemy, true)
	body.play_impact(Vector2.RIGHT, unit.attack_interval)
	check(not layer.visible and unit.escort.weapon == id, "Unarmed fallback stows the ranged weapon")
	# Разводим участников, иначе житель успевает начать ещё один ответный удар.
	enemy.global_position = unit.global_position + Vector2(90, 0)
	unit.cancel_encounter()
	await frames(27)
	check(not unit.is_in_collision() and layer.visible and layer.weapon == id, "Ranged weapon returns after fallback: " + str(id))
	unit._die(enemy)
	check(not layer.visible and layer.weapon.is_empty(), "Death removes the equipment and restores the existing fall")
	unit.queue_free()
	enemy.queue_free()
	await frames(2)


func _check_indoor_work(capture: bool) -> void:
	var workshop: InteractiveBuilding
	for building in mission.buildings:
		if building.get_parent().name == &"Blacksmith":
			workshop = building
			break
	if workshop == null:
		check(false, "Mission has a workshop fixture")
		return
	var point: Vector2 = workshop.layout.to_global(workshop.layout.repair_points[0])
	var worker := resident("artisan", point)
	var watcher := resident("peasant", workshop.layout.interior() + Vector2(12, -10))
	worker.building_task = workshop
	watcher.building_task = workshop
	worker.interior_building = workshop
	watcher.interior_building = workshop
	workshop.residents.append(worker)
	workshop.residents.append(watcher)
	choose_weapon(worker, &"torch")
	choose_weapon(watcher, &"hunting_bow")
	workshop.door_closed = false
	workshop._refresh_entrance()
	workshop.door_closed = true
	workshop._refresh_entrance()
	var torch: EQUIPMENT = worker._civilian_visual._equipment
	var bow: EQUIPMENT = watcher._civilian_visual._equipment
	check(torch != null and bow != null and torch.weapon == &"torch" and bow.weapon == &"hunting_bow",
		"Locking a real workshop equips both residents")
	if torch == null or bow == null:
		return
	workshop.layout.set_roof_alpha(1.0)
	check(is_zero_approx(torch.self_modulate.a) and is_zero_approx(bow.self_modulate.a)
		and not worker._civilian_visual._torch_visible, "Roof fully conceals indoor equipment and glow")
	workshop.layout.set_roof_alpha(0.0)
	check(is_equal_approx(torch.self_modulate.a, 1.0) and worker._civilian_visual._torch_visible
		and is_equal_approx(bow.self_modulate.a, 1.0), "Indoor equipment follows the actual roof fade")
	if capture:
		_capture_camera(workshop.layout.global_position, 1.6)
		await _save_frame("mission-01-civilian-equipment-interior")
	workshop.residents.erase(watcher)
	watcher.queue_free()
	workshop.recovery_remaining = 0.0
	workshop.door_hp = workshop.rules.initial_door_hp
	workshop.workers[0] = worker
	workshop._update_residents(0.05)
	check(not torch.visible and worker.escort.armed and workshop.door_hp > workshop.rules.initial_door_hp,
		"Actual door repair hides the torch for the worker")
	if capture:
		workshop.set_physics_process(true)
		await _save_frame("mission-01-civilian-equipment-work")
		workshop.set_physics_process(false)
	workshop.door_hp = workshop.max_door_hp()
	workshop.residents.erase(worker)
	worker.interior_building = null
	worker.building_task = null
	worker.global_position = workshop.shelter_approach()
	await frames(4)
	check(torch.visible and torch.weapon == &"torch", "Leaving indoor work restores the same equipment")
	workshop.layout.set_roof_alpha(1.0)
	worker.queue_free()
	await frames(2)


func _check_church_work(capture: bool) -> void:
	var last: Node = mission.get_node("LastStand")
	var section: StaticBody2D = last.get_node("Barricades/South")
	var formation: Node = last.formation
	var nav: RID = mission.get_world_2d().navigation_map
	if section.work_points.is_empty():
		section.prepare_work_points(nav, formation.center, last.work_spacing, 10.0)
	check(not section.work_points.is_empty(), "An authored church section supplies an outside work point")
	if section.work_points.is_empty():
		return
	var point: Vector2 = section.work_points[0]
	var unit: Node2D
	for candidate in last.residents:
		if is_instance_valid(candidate) and candidate.get_meta("village_role", &"") == &"artisan" \
			and candidate.is_available_for_infection() and candidate.building_task == null and not candidate.escort.armed:
			unit = candidate
			break
	check(unit != null, "Select a civilian from the mission roster eligible for Last Stand work")
	if unit == null:
		return
	unit.global_position = point
	var body: CIVILIAN = unit._civilian_visual
	choose_weapon(unit, &"torch")
	mission.get_node("VillageAlert").set_debug_level(mission.get_node("VillageAlert").Level.ORGANIZED_DEFENSE)
	formation.check_arrival(unit)
	check(formation.arrived(unit) and body._equipment != null and body._equipment.visible,
		"Physical church arrival immediately renders the assigned weapon")
	if body._equipment == null:
		return
	last.construction_enabled = true
	last.assignments[unit] = {"section": section, "index": 0}
	formation.places[unit.get_instance_id()] = point
	var controller: RefCounted = formation.controller(unit)
	var hp: float = section.hp
	check(last.update_work(controller, 0.5) and section.hp > hp and not body._equipment.visible,
		"Actual work on the church section hides carried equipment")
	if capture:
		_capture_camera(point, 1.7)
		for frame in 4:
			last.update_work(controller, 0.5)
			await physics_frame
		await _save_frame("mission-01-civilian-equipment-barricade", 0)
	section.take_damage(1.0)
	hp = section.hp
	check(last.update_work(controller, 0.3) and section.hp > hp and not body._torch_visible,
		"Repair also hides the flame and restores section HP")
	var danger := monster(point + Vector2(3, 0))
	controller.enemies.append(danger)
	check(not last.update_work(controller, 0.1) and not last.assignments.has(unit),
		"A local threat interrupts actual church work")
	await frames(4)
	check(body._torch_visible and unit.escort.weapon == &"torch", "Interrupted church work restores the original weapon")


func _capture() -> void:
	# Optional renderer fixture, never registered with the developer menus.
	var staging := Vector2(1420, 550)
	_capture_camera(staging, 1.0)
	for index in 7:
		var id: StringName = EQUIPMENT.ART.keys()[index]
		var unit := resident("artisan", staging + Vector2((index - 3) * 62, 64))
		choose_weapon(unit, id)
		unit.escort.arm_from(WEAPONS.Source.SHELTER)
		unit._civilian_visual.set_physics_process(false)
		unit._civilian_visual._direction = index * 2
		unit._civilian_visual._show_turn()
		if id != &"hammer":
			var peasant := resident("peasant", staging + Vector2((index - 3) * 62, 100))
			choose_weapon(peasant, id)
			peasant.escort.arm_from(WEAPONS.Source.RECRUITMENT)
			peasant._civilian_visual.set_physics_process(false)
			peasant._civilian_visual._direction = (16 - index * 2) % 16
			peasant._civilian_visual._show_turn()
	resident("peasant", staging + Vector2(-245, 74))
	resident("artisan", staging + Vector2(250, 74))
	resident("guard", staging + Vector2(308, 74))
	await _save_frame("mission-01-civilian-equipment-review")
	staging += Vector2(0, 190)
	for index in 5:
		var id: StringName = EQUIPMENT.ART.keys()[index]
		var origin := staging + Vector2((index - 2) * 78, 0)
		var unit := resident("artisan", origin)
		choose_weapon(unit, id)
		unit.escort.arm_from(WEAPONS.Source.CHURCH)
		var enemy := monster(origin + Vector2(17, -4))
		unit.begin_encounter(Color.WHITE, enemy, true)
		unit._on_encounter_attack_timer_timeout()
		unit._civilian_visual.set_physics_process(false)
		unit.encounter_attack_timer.stop()
	for index in 2:
		var id: StringName = [&"sling", &"hunting_bow"][index]
		var origin := staging + Vector2(-150 + 180 * index, 60)
		var unit := resident("peasant", origin)
		choose_weapon(unit, id)
		unit.escort.arm_from(WEAPONS.Source.CHURCH)
		var enemy := monster(origin + Vector2(75, 0))
		unit.unit_vision.face_at_rest(Vector2.RIGHT)
		await frames(2)
		aim(unit, false)
		unit.try_fire_defense_bolt(enemy)
		unit._civilian_visual.set_physics_process(false)
	await _save_frame("mission-01-civilian-equipment-combat")
	_capture_camera(staging + Vector2(0, 45), 1.8)
	await _save_frame("mission-01-civilian-equipment-combat-close")


func _capture_camera(point: Vector2, zoom: float) -> void:
	root.size = Vector2i(1280, 720)
	var camera: Camera2D = mission.get_node("Camera2D")
	camera.position = point
	camera.zoom = Vector2.ONE * zoom
	camera.position_smoothing_enabled = false
	camera.reset_smoothing()


func _save_frame(name: String, wait_frames := 3) -> void:
	await frames(wait_frames)
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png("res://.godot/" + name + ".png")
	check(err == OK, "Saved Mission 1 frame " + name)

