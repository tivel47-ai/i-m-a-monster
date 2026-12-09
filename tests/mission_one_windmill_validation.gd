extends SceneTree

const MISSION_SCENE := "res://scenes/village_simulation_map.tscn"
const WINDMILL_PATH := NodePath("NavigationRegion2D/Buildings/Agricultural/Windmill")
const PATH_TO_ROAD := NodePath("Roads/WindmillPath0")
const TURN_RATE := TAU / 24.0
const ROAD_JUNCTION := Vector2(427, 1285)
const PROGRESSION := preload("res://scripts/zombie_progression.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", description)
	else:
		_failures += 1
		printerr("FAIL: ", description)


func _run() -> void:
	var scene_path := MISSION_SCENE
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--scene="):
			scene_path = argument.trim_prefix("--scene=")
	var scene := load(scene_path) as PackedScene
	var mission := scene.instantiate() as Node2D
	root.add_child(mission)
	mission.mission_build = mission._make_ability_runtime(PROGRESSION._fresh_state())
	for frame in range(5):
		await physics_frame

	var windmill := mission.get_node_or_null(WINDMILL_PATH) as StaticBody2D
	var road := mission.get_node_or_null(PATH_TO_ROAD) as Polygon2D
	_check(windmill != null and road != null, "Mission contains the windmill and its road")
	if windmill == null or road == null:
		quit(1)
		return
	_check(windmill.global_position.is_equal_approx(Vector2(290, 1290)), "Windmill is at the approved clearing")
	_check(not windmill.has_node("InteractiveBuilding"), "Windmill is a static obstacle")

	var stair := windmill.get_node("StairFoot") as Marker2D
	var approach := windmill.get_node("Approach") as Marker2D
	var centerline: PackedVector2Array = road.get_meta("centerline")
	_check(road.to_global(centerline[0]).is_equal_approx(stair.global_position), "Trail starts at the foot of the stairs")
	_check(road.to_global(centerline[-1]).distance_to(ROAD_JUNCTION) < 16.0, "Trail joins the farm road")
	var ground := mission.get_node("Ground")
	_check(ground.audio_surface(road.to_global(centerline[7])) == &"dirt", "Trail uses the ground and footstep system")

	var footprint := windmill.get_node("Footprint") as Polygon2D
	var collider := windmill.get_node("CollisionPolygon2D") as CollisionPolygon2D
	_check(footprint.polygon == collider.polygon, "Vegetation exclusion matches the static footprint")
	var from := Vector2(290, 1225)
	var to := Vector2(272, 1344)
	var space := mission.get_world_2d().direct_space_state
	var ray := PhysicsRayQueryParameters2D.create(from, to, 1)
	var hit := space.intersect_ray(ray)
	_check(hit.get("collider") == windmill, "Foundation blocks the exterior physics ray")
	var stairs_center := windmill.to_global(Vector2(54, 12))
	ray = PhysicsRayQueryParameters2D.create(stairs_center + Vector2(35, 0), stairs_center, 1)
	_check(space.intersect_ray(ray).get("collider") == windmill, "Staircase is included in the collision")
	var nav := mission.get_world_2d().navigation_map
	_check(NavigationServer2D.map_get_closest_point(nav, windmill.global_position).distance_to(
			windmill.global_position) > 24.0, "Baked navigation excludes the foundation")
	var access := NavigationServer2D.map_get_path(nav, ROAD_JUNCTION, approach.global_position, true)
	_check(access.size() >= 2 and access[-1].distance_to(approach.global_position) < 1.0,
			"Ground outside the stairs is reachable from the farm road: %s" % [access])
	var detour := NavigationServer2D.map_get_path(nav, from, to, true)
	var clear := detour.size() > 2 and detour[-1].distance_to(to) < 1.0
	for index in range(1, detour.size()):
		ray = PhysicsRayQueryParameters2D.create(detour[index - 1], detour[index], 1)
		clear = clear and space.intersect_ray(ray).is_empty()
	_check(clear, "Baked route goes around the windmill: %s" % [detour])

	var visual := windmill.get_node("Visual") as Node2D
	var projection := visual.get_node("Projection") as Node2D
	var rotor := projection.get_node("Rotor") as Node2D
	var player := windmill.get_node("AnimationPlayer") as AnimationPlayer
	_check(rotor.get_child_count() == 4 and projection.transform.y.is_equal_approx(Vector2(259.0, 276.0) / 365.0),
			"Four blades rotate inside the approved projection")
	_check(player.is_playing() and player.current_animation == &"turn", "Rotor starts in a normal mission launch")
	player.seek(6.0, true)
	_check(is_equal_approx(rotor.rotation, PI * 0.5), "The rotor advances by a quarter turn in six seconds")
	player.seek(23.95, true)
	var initial_angle := rotor.rotation
	player.advance(0.1)
	_check(is_equal_approx(angle_difference(initial_angle, rotor.rotation), TURN_RATE * 0.1),
			"Angular velocity is continuous across the loop")

	mission.toggle_tactical_pause()
	initial_angle = rotor.rotation
	await process_frame
	await process_frame
	await process_frame
	_check(paused and is_equal_approx(rotor.rotation, initial_angle), "Tactical pause freezes the rotor")
	mission.toggle_tactical_pause()
	await process_frame
	await process_frame
	await process_frame
	_check(not paused and angle_difference(initial_angle, rotor.rotation) > 0.0, "Rotor resumes from the paused angle")

	print("Windmill checks: ", _checks - _failures, "/", _checks)
	quit(0 if _failures == 0 else 1)
