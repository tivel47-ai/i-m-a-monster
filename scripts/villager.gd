extends CharacterBody2D
const COMBAT_MOVEMENT = preload("res://scripts/combat_movement.gd")
const COMBAT_TARGET = preload("res://scripts/local_combat_target.gd")
const COMBAT_NOISE = preload("res://scripts/combat_noise.gd")
const ATTACK_CYCLE = preload("res://scripts/attack_cycle.gd")
const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const DEFENDER_PROJECTILE = preload("res://scripts/defender_projectile.gd")

const LOCAL_MELEE_ROUTE = preload("res://scripts/local_melee_route.gd")
const PEASANT_VISUAL = preload("res://scripts/peasant_visual.gd")
const SQUARE_WELL = preload("res://scripts/square_well.gd")
const ARTISAN_ATLAS = preload("res://assets/sprites/characters/artisan/frames.png")
const GUARD_VISUAL = preload("res://scripts/guard_visual.gd")
const CROSSBOW_VISUAL = preload("res://scripts/crossbow_guard_visual.gd")
const CHURCH_CHARACTER_VISUAL = preload("res://scripts/church_character_visual.gd")
const COMBAT_FLUIDS = preload("res://scripts/combat_fluids.gd")
const INFECTION_MARK_VISUAL = preload("res://scripts/infection_mark_visual.gd")
const EXPOSED_INFECTION_TEXTURE := preload("res://assets/sprites/effects/priest/exposed_infection_mark.png")
const MISSION_BALANCE = preload("res://scripts/mission_one_unit_balance.gd")
const UNIT_VISION = preload("res://scripts/unit_vision.gd")
const ZOMBIE = preload("res://scripts/zombie.gd")
var melee_route := LOCAL_MELEE_ROUTE.new()
var unit_vision: UNIT_VISION
var _body_sprite: Sprite2D
var _civilian_visual: PEASANT_VISUAL
var _guard_visual: GUARD_VISUAL
var _crossbow_visual: CROSSBOW_VISUAL
var _church_visual: CHURCH_CHARACTER_VISUAL
var _bell_pose: Sprite2D
var _well_pose: Sprite2D
var _hearth_pose: Sprite2D
var _skip_well_once: SQUARE_WELL

const MOVEMENT_STALL_TIMEOUT := 3.0
const ROUTE_YIELD_DELAY := 0.75
const ROUTE_YIELD_WINDOW := 0.75
const RESIDENT_BODY_LAYER := 4
const HEALTH_BAR_Y := -16.25
const HIDDEN_INFECTION_GROUP := &"hidden_zombie_infections"
const MONSTER_CONTACT_DISTANCE := ZOMBIE.INFECTION_DISTANCE

var visual_ui_offset_y := 0.0
var grasp_holder: Node2D
var grasp_rear := false
var grasp_defense: Callable
var _grasp_pose: Transform2D
var _grasp_was_processing := false
var _grasp_counter_time := -1.0
var _defense_reaction: Tween

signal converted(villager: Node)
signal died(villager: Node)
signal player_infected(villager: Node)
signal interior_changed
signal threat_recognized(zombie: Node2D)
signal warning_attempted(villager: Node2D, threat_position: Vector2)
signal encounter_started(zombie: Node2D)
signal civilian_weapon_changed(weapon: StringName)
signal civilian_melee_executed(target: Node2D)
signal civilian_projectile_released(projectile: Node2D)
signal civilian_weapon_pose_started(weapon: StringName, phase: StringName)
signal civilian_weapon_pose_ended(weapon: StringName, phase: StringName)
signal civilian_torch_visibility_changed(active: bool)

enum InfectionState {
	AVAILABLE,
	IN_COLLISION,
	TRANSFORMING,
	CONVERTED,
	DEAD,
}

enum Activity { NONE = -1, HOME, WORK, SOCIAL, WANDER }
enum NavigationResult { MOVING, ARRIVED, FAILED }
enum InfectionSource { NONE, ZOMBIE_COMBAT, PLAYER_ABILITY }

@export var max_health: float = 100.0
@export var attack_damage: float = 15.0
@export var attack_interval: float = 1.0
@export var transformation_duration: float = 2.0
@export var autonomous_movement_enabled: bool = true
@export var points_of_interest_path: NodePath
@export var move_speed: float = 35.0
@export var wait_duration_min: float = 2.0
@export var wait_duration_max: float = 5.0
@export var arrival_tolerance: float = 4.0
@export var guard_variant: StringName
@export_group("Defensive ranged equipment")
## Opt-in equipment; existing maps keep their current melee assignments.
@export var defense_ranged_weapon: bool = false
## Negative values preserve the shared attack profile for legacy equipment.
@export var defense_ranged_damage: float = -1.0
@export var defense_ranged_interval: float = -1.0
@export var defense_weapon_range: float = 150.0
@export var defense_projectile_speed: float = 280.0
var combat_movement := COMBAT_MOVEMENT.new()
var _retreat_step := false
var _peaceful_step := false
var _next_pain_cry := 0.0
var ranged_clock := ATTACK_CYCLE.WeaponClock.new()
var ranged_ready_at: float:
	get: return ranged_clock.ready_at
	set(value): ranged_clock.ready_at = value
var _one_way_contacts: Array[Node2D] = []

@export_group("Peaceful activities")
@export_enum("Villager", "Peasant", "Craftsman") var civilian_profile: String = "Villager"
@export_enum("Brown tunic", "Olive tunic", "Linen kerchief") var peasant_skin: int = 0
@export var home_point_path: NodePath
@export var work_point_path: NodePath
@export var home_weight: float = 25.0
@export var work_weight: float = 45.0
@export var social_weight: float = 20.0
@export var wander_weight: float = 10.0
@export var home_duration: Vector2 = Vector2(12.0, 24.0)
@export var work_duration: Vector2 = Vector2(18.0, 36.0)
@export var social_duration: Vector2 = Vector2(9.0, 18.0)
@export var wander_duration: Vector2 = Vector2(6.0, 12.0)

@export_group("Activity zones")
## Explicit assignments only; empty keeps the existing marker-based behavior.
@export var activity_zone_paths: Array[NodePath] = []
## Functional shelter markers may remain available without serving peaceful AI.
@export var marker_activity_fallback_enabled: bool = true
@export var preferred_district: StringName
@export_range(1, 10, 0.1) var district_zone_preference: float = 3.0
## Zero disables distance preference; otherwise this is the distance falloff scale.
@export_range(0, 3000, 10) var nearby_zone_distance: float = 0.0
## X: radius factor, Y: pause-duration factor, Z: movement-probability factor.
@export var home_local_rules: Vector3 = Vector3(0.65, 1.5, 0.6)
@export var work_local_rules: Vector3 = Vector3(0.5, 2.0, 0.4)
@export var social_local_rules: Vector3 = Vector3(0.8, 1.0, 1.2)
@export var wander_local_rules: Vector3 = Vector3(1.3, 0.5, 1.8)
@export_range(0, 1, 0.01) var local_long_move_chance: float = 0.1
@export_range(0, 1, 0.01) var idle_glance_chance := 0.25

var _using_zone: bool = false
var current_zone: ActivityZone2D
var local_wait_remaining: float = 0.0
var _glance_at_remaining := -1.0
var _last_local_origin: Vector2 = Vector2.INF
var current_activity: Activity = Activity.NONE
var is_performing_activity: bool = false

var has_destination: bool = false
var destination: Vector2
var wait_remaining: float = 0.0
var progress_position: Vector2
var stalled_seconds: float = 0.0
var _route_waypoint := Vector2.INF
var _route_best_distance := INF
var _route_stalled_seconds := 0.0
var _route_yield_remaining := 0.0
var _route_step_frame := -2
var _route_yield_velocity := Vector2.ZERO

var infection_state: InfectionState = InfectionState.AVAILABLE
var infection_source := InfectionSource.NONE
var _infection_exposed := false
var _transformation_suppressed := false
var infected_by_player_zombie := false
var immediate_combat_conversion := false
var player_infection_timer: Timer
var _infection_mark: INFECTION_MARK_VISUAL
var _exposure_mark: Sprite2D
var killed_by_player_monster := false
var current_health: float
var _audio_step_distance := 0.0
var converted_color: Color
var encounter_participants: Array[Node2D] = []
var building_task: Node
var interior_building: Node:
	set(value):
		interior_building = value
		var exterior := not is_instance_valid(value)
		if _civilian_visual != null:
			_civilian_visual.set_equipment_room(value.layout if is_instance_valid(value) else null)
		if is_instance_valid(_infection_mark):
			_infection_mark.visible = exterior
		elif has_player_infection():
			queue_redraw()
		if is_instance_valid(_exposure_mark):
			_exposure_mark.visible = exterior
		for indicator in [threat_detection, threat_reaction, local_warning]:
			if is_instance_valid(indicator):
				indicator.queue_redraw()
		if is_instance_valid(value) and is_instance_valid(priest_routine) and is_instance_valid(priest_routine.sermon_label):
			priest_routine.sermon_label.hide()
		interior_changed.emit()
var defense: Node
var reinforcement_squad: Node
var guard_ai: Node
var escort: Node
var priest_ai: Node
var _balance_profile: Dictionary = {}
@onready var priest_guard = get_node_or_null("PriestGuard")

@onready var polygon: Polygon2D = $Polygon2D
@onready var transformation_timer: Timer = $TransformationTimer
@onready var encounter_attack_timer := ATTACK_CYCLE.new()
@onready var death_marker_a: Line2D = $DeathMarkerA
@onready var death_marker_b: Line2D = $DeathMarkerB
@onready var _audio := AUDIO.service() as AUDIO
@onready var navigation_agent: NavigationAgent2D = $NavigationAgent2D
@onready var threat_detection = $ThreatDetection
@onready var threat_reaction = $ThreatReaction
@onready var local_warning = $LocalWarning
@onready var guard_patrol = get_node_or_null("GuardPatrol")
@onready var priest_routine = get_node_or_null("PriestRoutine")


func private_shelter_marker(residential := false) -> Node2D:
	if not residential and str(get_meta("village_role", "")) == "artisan":
		var work := get_node_or_null(work_point_path) as Node2D if not work_point_path.is_empty() else null
		if work != null and not work.get_meta(&"outdoor_workplace", false):
			return work
	return get_node_or_null(home_point_path) as Node2D if not home_point_path.is_empty() else null


func configure_mission_balance() -> void:
	var type_id := StringName(get_meta("village_role", ""))
	if type_id == &"guard":
		if not MISSION_BALANCE.GUARD_VARIANTS.has(guard_variant):
			guard_variant = MISSION_BALANCE.SHIELD
		_balance_profile = MISSION_BALANCE.GUARD_VARIANTS[guard_variant]
		defense_ranged_weapon = guard_variant == MISSION_BALANCE.CROSSBOW
		if defense_ranged_weapon:
			defense_ranged_damage = _balance_profile.ranged_damage
			defense_ranged_interval = _balance_profile.ranged_interval
			defense_weapon_range = _balance_profile.ranged_distance
			defense_projectile_speed = _balance_profile.projectile_speed
	else:
		_balance_profile = MISSION_BALANCE.HUMANS.get(type_id, {})
	if _balance_profile.is_empty():
		return
	max_health = _balance_profile.health
	attack_damage = _balance_profile.damage
	attack_interval = _balance_profile.interval
	move_speed = _balance_profile.peaceful


func base_tactical_move_speed(fallback: float) -> float:
	return _balance_profile.get("tactical", fallback)


func tactical_move_speed(fallback: float) -> float:
	return fallback if _balance_profile.is_empty() else base_tactical_move_speed(fallback) * MISSION_BALANCE.COMBAT_SPEED_FACTOR


func walking_move_speed(speed: float) -> float:
	return speed if _balance_profile.is_empty() else speed * MISSION_BALANCE.WALK_SPEED_FACTOR


func running_move_speed(speed: float) -> float:
	return speed if _balance_profile.is_empty() else speed * MISSION_BALANCE.RUN_SPEED_FACTOR


func guard_pursuit_limit(limit: float) -> float:
	return limit * _balance_profile.get("pursuit_factor", 1.0)


func guard_support_priority() -> float:
	return _balance_profile.get("support_priority", 0.0)


func has_mission_crossbow() -> bool:
	return guard_variant == MISSION_BALANCE.CROSSBOW and _balance_profile.has("ranged_damage")


func has_civilian_ranged_weapon() -> bool:
	return escort != null and escort.armed and escort.weapon_profile.get("ranged", false)


func has_civilian_melee_weapon() -> bool:
	return escort != null and escort.armed and escort.weapon_profile.has("melee")


func melee_reach() -> float:
	var modifiers: Vector3 = escort.weapon_profile.get("melee", Vector3.ONE) if escort != null else Vector3.ONE
	return ZOMBIE.INFECTION_DISTANCE * modifiers.z


## Both directions use the same geometry, but each attacker supplies its own reach.
func in_melee_reach(enemy: Node2D, reach: float) -> bool:
	return ATTACK_CYCLE.in_reach(self, enemy, reach)


func try_melee_contact(enemy: Node2D) -> bool:
	if threat_detection.knows_exposure(enemy):
		if not (guard_ai != null or priest_guard != null or has_civilian_melee_weapon() or has_civilian_ranged_weapon()):
			return false
		return in_melee_reach(enemy, melee_reach()) and begin_encounter(Color.WHITE, enemy, true)
	if not has_civilian_melee_weapon():
		return enemy.engage_defender(self)
	if not in_melee_reach(enemy, melee_reach()):
		return false
	if global_position.distance_to(enemy.global_position) <= ZOMBIE.INFECTION_DISTANCE:
		return enemy.engage_defender(self)
	# A long weapon can make contact before the monster can bite back.
	return begin_encounter(Color.WHITE, enemy, true)


func civilian_attack_line_clear(enemy: Node2D, low_cover: Array[RID] = []) -> bool:
	if interior_building != enemy.interior_building:
		return false
	var ray := PhysicsRayQueryParameters2D.create(global_position, enemy.global_position,
		DEFENDER_PROJECTILE.CIVILIAN_BLOCKERS, low_cover)
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func close_civilian_melee_gap(delta: float) -> void:
	if (not autonomous_movement_enabled or infection_state != InfectionState.IN_COLLISION
		or not has_civilian_melee_weapon() or melee_reach() >= ZOMBIE.INFECTION_DISTANCE):
		return
	var approach := Vector2.ZERO
	var nearest := ZOMBIE.INFECTION_DISTANCE
	for enemy in encounter_participants:
		if not is_instance_valid(enemy) or not enemy.is_alive() or not civilian_attack_line_clear(enemy):
			continue
		var offset := enemy.global_position - global_position
		var distance := offset.length()
		if distance <= melee_reach():
			return
		if distance <= nearest:
			nearest = distance
			approach = offset.normalized() * minf(distance - melee_reach() + 0.5, tactical_move_speed(move_speed) * delta)
	if approach.is_zero_approx():
		return
	var formation: Node = defense.organized
	if is_instance_valid(formation) and formation.active() and formation.arrived(self):
		var post: Vector2 = formation.places.get(get_instance_id(), global_position)
		var point := global_position + approach
		if not formation.inside(point) or formation.sector(point) != formation.sector(post):
			return
	move_and_collide(approach)


func apply_civilian_weapon(profile: Dictionary) -> void:
	if profile.get("ranged", false):
		defense_ranged_weapon = true
		defense_ranged_damage = profile.damage
		defense_ranged_interval = profile.interval
		if not _balance_profile.is_empty():
			defense_ranged_interval *= MISSION_BALANCE.ATTACK_INTERVAL_FACTOR
		defense_weapon_range = profile.reach
		defense_projectile_speed = profile.speed
		if not encounter_attack_timer.is_stopped():
			ranged_ready_at = maxf(ranged_ready_at, defense.elapsed + encounter_attack_timer.time_left)
	else:
		var modifiers: Vector3 = profile.melee
		attack_damage = _balance_profile.armed_damage * modifiers.x
		attack_interval = _balance_profile.armed_interval * modifiers.y
		# Updating wait_time only changes the following cycle, not the active one.
		encounter_attack_timer.wait_time = attack_interval
	if is_instance_valid(encounter_attack_timer.target):
		_update_melee_cycle()
	civilian_weapon_changed.emit(escort.weapon)


func clear_civilian_weapon() -> void:
	defense_ranged_weapon = false
	attack_damage = _balance_profile.damage
	attack_interval = _balance_profile.interval
	encounter_attack_timer.wait_time = attack_interval
	civilian_weapon_changed.emit(&"")


func note_barricade_work_visual() -> void:
	if _civilian_visual != null:
		_civilian_visual.note_barricade_work()


func civilian_torch_world_point() -> Vector2:
	return _civilian_visual.torch_world_point() if _civilian_visual != null else global_position


func hold_civilian_position(enemy: Node2D) -> bool:
	if melee_route.target != null:
		melee_route.cancel()
	if has_destination or not velocity.is_zero_approx() or current_activity != Activity.NONE:
		_stop_movement()
	if has_civilian_ranged_weapon() and try_fire_defense_bolt(enemy):
		return true
	var direction := enemy.global_position - global_position
	if _civilian_visual != null:
		_civilian_visual._aim(direction)
	elif unit_vision != null:
		unit_vision.face_at_rest(direction)
	return false


func try_fire_defense_bolt(enemy: Node2D, low_cover: Array[RID] = []) -> bool:
	if not defense_ranged_weapon or not is_instance_valid(defense) or not can_process():
		return false
	if not is_available_for_infection() or is_in_collision() or has_destination or not velocity.is_zero_approx():
		return false
	if not threat_detection._is_visible_target(enemy):
		return false
	var offset := enemy.global_position - global_position
	if offset.length_squared() > defense_weapon_range * defense_weapon_range or offset.is_zero_approx():
		return false
	var civilian_shot := has_civilian_ranged_weapon()
	if civilian_shot and not civilian_attack_line_clear(enemy, low_cover):
		return false
	if unit_vision != null:
		unit_vision.face_at_rest(offset)
	if _crossbow_visual != null:
		_crossbow_visual.hold_aim()
	elif civilian_shot and _civilian_visual != null:
		_civilian_visual.hold_civilian_aim(offset)
	var interval := defense_ranged_interval if defense_ranged_interval >= 0.0 else attack_interval
	var recovery := minf(0.36, interval * 0.23) if civilian_shot else CROSSBOW_VISUAL.RELOAD_DELAY
	if not ranged_clock.try_release(defense.elapsed, interval, recovery):
		return true
	var battlefield: Node2D = defense.get_parent()
	if is_instance_valid(interior_building) and battlefield.get_meta(&"building_depth_sort", false):
		battlefield = interior_building.layout.airborne_effect_layer()
	var bolt := DEFENDER_PROJECTILE.new()
	bolt.position = battlefield.to_local(global_position)
	bolt.direction = offset.normalized()
	bolt.damage = defense_ranged_damage if defense_ranged_damage >= 0.0 else attack_damage
	bolt.speed = defense_projectile_speed
	bolt.remaining = defense_weapon_range
	bolt.interior_building = interior_building
	if threat_detection.knows_exposure(enemy):
		bolt.set_carrier_target(self, enemy)
	if civilian_shot:
		var shape := enemy.get_node("CollisionShape2D") as CollisionShape2D
		var radius := shape.shape.get_rect().size.length() * 0.5 * maxf(absf(shape.global_scale.x), absf(shape.global_scale.y))
		bolt.weapon = escort.weapon
		bolt.low_cover = low_cover
		bolt.direction = escort.catalog.shot_direction(offset, radius, escort.weapon_profile, escort.weapon_rng)
		if _civilian_visual != null:
			var launch := _civilian_visual.play_civilian_shot(offset, interval)
			bolt.display_origin_offset = launch.origin - global_position
			bolt.display_convergence_distance = minf(16.0, offset.length() * 0.30)
			if bolt.weapon == &"hunting_bow":
				bolt.bow_launch_angle = launch.get_rotation()
				bolt.bow_launch_size = launch.get_scale()
				# Give the launch height room to converge without pulling the arrow backwards.
				bolt.display_convergence_distance = maxf(minf(48.0, offset.length()),
					2.0 * bolt.display_origin_offset.dot(bolt.direction))
	if _crossbow_visual != null:
		_crossbow_visual.play_shot(offset, defense.elapsed)
		bolt.display_origin_offset = _crossbow_visual.bolt_display_offset()
		bolt.display_convergence_distance = maxf(offset.length(), 1.0)
	battlefield.add_child(bolt)
	if guard_variant == MISSION_BALANCE.CROSSBOW and defense.combat_noise != null:
		defense.combat_noise.emit_from(self, COMBAT_NOISE.CROSSBOW)
	if civilian_shot:
		civilian_projectile_released.emit(bolt)
	return true


func apply_armed_combat_profile() -> void:
	if not _balance_profile.has("armed_damage"):
		return
	attack_damage = _balance_profile.armed_damage
	attack_interval = _balance_profile.armed_interval
	encounter_attack_timer.wait_time = attack_interval


func _ready() -> void:
	add_to_group("activity_zone_residents")
	current_health = maxf(max_health, 0.0)
	if not _balance_profile.is_empty():
		navigation_agent.max_speed = move_speed
		threat_reaction.fleeing_speed = running_move_speed(_balance_profile.get("fleeing", threat_reaction.fleeing_speed))
	encounter_attack_timer.name = "EncounterAttackTimer"
	if _can_counterattack():
		encounter_attack_timer.wait_time = maxf(attack_interval, 0.01)
	encounter_attack_timer.impact_due.connect(_on_encounter_attack_timer_timeout)
	add_child(encounter_attack_timer)
	_setup_body_sprite()
	# Crossbow tactics already set the resident's heading on firing and after disengagement.
	var vision_visual := _body_sprite if _crossbow_visual == null else null
	unit_vision = UNIT_VISION.attach(self, vision_visual, UNIT_VISION.RESIDENT_RADIUS,
		priest_routine != null or get_meta("village_role", "") == "priest")
	if current_health == 0.0:
		_die()


func _setup_body_sprite() -> void:
	var role := StringName(get_meta("village_role", ""))
	if role in [&"priest", &"priest_guard"]:
		if _sprite_map(&"church_character_sprites") == null:
			return
		_church_visual = CHURCH_CHARACTER_VISUAL.new()
		_church_visual.is_escort = role == &"priest_guard"
		_church_visual.name = "PriestGuardVisual" if _church_visual.is_escort else "PriestVisual"
		_body_sprite = _church_visual
		visual_ui_offset_y = CHURCH_CHARACTER_VISUAL.HEALTH_BAR_Y - HEALTH_BAR_Y
	elif role == &"guard":
		if _sprite_map(&"guard_sprites") == null:
			return
		if guard_variant == MISSION_BALANCE.CROSSBOW:
			_crossbow_visual = CROSSBOW_VISUAL.new()
			_crossbow_visual.name = "CrossbowVisual"
			_body_sprite = _crossbow_visual
			visual_ui_offset_y = CROSSBOW_VISUAL.HEALTH_BAR_Y - HEALTH_BAR_Y
		elif defense_ranged_weapon:
			return
		else:
			_guard_visual = GUARD_VISUAL.new()
			_guard_visual.name = "GuardVisual"
			_guard_visual.appearance = guard_variant if GUARD_VISUAL.ATLASES.has(guard_variant) else GUARD_VISUAL.SHIELD
			_body_sprite = _guard_visual
			visual_ui_offset_y = _guard_visual.health_bar_y() - HEALTH_BAR_Y
	elif civilian_profile == "Peasant" and _sprite_map(&"peasant_sprites") != null:
		_setup_civilian_sprite("PeasantVisual")
	elif civilian_profile == "Craftsman" and _sprite_map(&"artisan_sprites") != null:
		_setup_civilian_sprite("ArtisanVisual", ARTISAN_ATLAS)
	else:
		return
	add_child(_body_sprite)
	polygon.hide()


func _setup_civilian_sprite(visual_name: String, atlas: Texture2D = null) -> void:
	_civilian_visual = PEASANT_VISUAL.new()
	_civilian_visual.name = visual_name
	_civilian_visual.texture = atlas
	if civilian_profile == "Peasant":
		_civilian_visual.peasant_skin = peasant_skin
	_body_sprite = _civilian_visual
	visual_ui_offset_y = PEASANT_VISUAL.COMBAT_HEALTH_BAR_Y - HEALTH_BAR_Y
	civilian_weapon_changed.connect(_civilian_visual.set_equipment)
	_civilian_visual.equipment_phase_started.connect(civilian_weapon_pose_started.emit)
	_civilian_visual.equipment_phase_ended.connect(civilian_weapon_pose_ended.emit)
	_civilian_visual.torch_visibility_changed.connect(civilian_torch_visibility_changed.emit)


func _sprite_map(flag: StringName) -> Node:
	var ancestor := get_parent()
	while ancestor != null and not ancestor.get_meta(flag, false):
		ancestor = ancestor.get_parent()
	return ancestor


func body_visual_sprite() -> Sprite2D:
	for pose in [_bell_pose, _well_pose, _hearth_pose]:
		if pose != null and pose.visible:
			return pose
	return _body_sprite


func contains_visual_point(world_position: Vector2) -> bool:
	var sprite := body_visual_sprite()
	var sprite_visible := sprite != null and sprite.is_visible_in_tree()
	if sprite_visible and sprite.is_pixel_opaque(sprite.to_local(world_position)):
		return true
	return (sprite_visible or polygon.is_visible_in_tree()) and Geometry2D.is_point_in_polygon(
		polygon.to_local(world_position) - polygon.offset, polygon.polygon)


func bell_pose_role() -> StringName:
	if _crossbow_visual != null:
		return MISSION_BALANCE.CROSSBOW
	if _guard_visual != null:
		return _guard_visual.appearance
	return StringName(get_meta("village_role", "peasant"))


func show_bell_pose(atlas: Texture2D, frame: Rect2, feet: Vector2, direction := Vector2.ZERO) -> void:
	_bell_pose = _show_activity_pose(_bell_pose, &"BellPullPose", atlas, frame, feet, direction)


func show_well_pose(atlas: Texture2D, frame: Rect2, feet: Vector2) -> void:
	_well_pose = _show_activity_pose(_well_pose, &"WellWorkPose", atlas, frame, feet, Vector2.RIGHT)


func show_hearth_pose(atlas: Texture2D, frame: Rect2, feet: Vector2, mirrored := false) -> void:
	_hearth_pose = _show_activity_pose(_hearth_pose, &"HearthWorkPose", atlas, frame, feet, Vector2(-1.0, -1.0))
	_hearth_pose.flip_h = mirrored


func clear_hearth_pose() -> void:
	_clear_activity_pose(_hearth_pose)


func _show_activity_pose(pose: Sprite2D, pose_name: StringName, atlas: Texture2D,
		frame: Rect2, feet: Vector2, direction: Vector2) -> Sprite2D:
	if unit_vision != null:
		unit_vision.face_for_pose(direction)
	if pose == null:
		pose = Sprite2D.new()
		pose.name = pose_name
		pose.centered = false
		pose.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		pose.region_enabled = true
		pose.region_filter_clip_enabled = true
		pose.scale = Vector2.ONE * (PEASANT_VISUAL.WORLD_HEIGHT / PEASANT_VISUAL.FRAME_HEIGHT)
		pose.position.y = PEASANT_VISUAL.FEET_Y
		add_child(pose)
	pose.texture = atlas
	pose.region_rect = frame
	pose.offset = -feet
	if _body_sprite != null:
		_body_sprite.hide()
	else:
		polygon.hide()
	pose.show()
	return pose


func clear_bell_pose() -> void:
	_clear_activity_pose(_bell_pose)


func clear_well_pose() -> void:
	_clear_activity_pose(_well_pose)


func _clear_activity_pose(pose: Sprite2D) -> void:
	if pose == null or not pose.visible: return
	pose.hide()
	if body_visual_sprite() != _body_sprite: return
	if unit_vision != null:
		unit_vision.face_for_pose(Vector2.ZERO)
	if infection_state == InfectionState.CONVERTED: return
	if _body_sprite == null:
		polygon.show()
	else:
		_body_sprite.show()


func guard_look_direction() -> Vector2:
	if local_warning.attention_point.is_finite():
		return local_warning.look_direction
	if guard_patrol != null and threat_detection.awareness == threat_detection.Awareness.UNAWARE:
		return guard_patrol.look_direction
	return Vector2.ZERO


func _physics_process(delta: float) -> void:
	_retreat_step = false
	_peaceful_step = false
	_update_actions(delta)
	if not _peaceful_step or local_warning.attention_point.is_finite():
		_glance_at_remaining = -1.0
		if guard_patrol != null:
			guard_patrol.cancel_scan()
	if not _peaceful_step and local_warning.attention_point.is_finite():
		local_warning.cancel_look()
	if infection_state == InfectionState.IN_COLLISION:
		if (not is_restrained() and not _retreat_step and has_civilian_melee_weapon()
			and not is_instance_valid(building_task) and not threat_reaction.is_exposure_frozen()):
			close_civilian_melee_gap(delta)
		combat_movement.update_retreat(_retreat_step, global_position, delta)
		if not combat_movement.can_counterattack():
			encounter_attack_timer.interrupt()
		elif encounter_attack_timer.is_stopped():
			_update_melee_cycle()


func _update_actions(delta: float) -> void:
	var has_corruption_abilities: bool = is_instance_valid(priest_ai) and priest_ai.corruption_enabled
	if has_corruption_abilities:
		priest_ai.update_corruption(delta)
	if not encounter_participants.is_empty():
		_refresh_melee_contacts()
	if threat_reaction.is_exposure_frozen():
		threat_reaction.update_exposure_freeze(delta)
		return
	if is_restrained():
		velocity = Vector2.ZERO
		return
	if is_instance_valid(building_task):
		if local_warning.attention_point.is_finite() and building_task == interior_building:
			_peaceful_step = true
			local_warning.observe()
		if has_corruption_abilities:
			if building_task != interior_building or not building_task.resident_at_rest(self):
				priest_ai.interrupt_maledictum(&"building_task")
			elif is_instance_valid(defense.last_stand) and defense.last_stand.priest_has_church_duty(self):
				priest_ai.interrupt_maledictum(&"church_duty")
			else:
				priest_ai.update_maledictum(delta)
		return
	if is_instance_valid(defense) and defense.operating_bell(self):
		if is_instance_valid(priest_ai): priest_ai.interrupt_maledictum(&"bell")
		_stop_movement()
		return
	if (is_instance_valid(defense) and is_instance_valid(defense.last_stand)
		and defense.last_stand.operator == self and not defense.last_stand.beacon_lit
		and is_available_for_infection()):
		if is_instance_valid(priest_ai): priest_ai.interrupt_maledictum(&"holy_beacon")
		_stop_movement()
		return
	if autonomous_movement_enabled and infection_state == InfectionState.IN_COLLISION:
		if threat_reaction.is_escaping() and threat_reaction.update_response(delta):
			return
		if has_civilian_ranged_weapon() and escort.continue_ranged_retreat(delta):
			return
		if (is_instance_valid(priest_ai) and priest_ai.alarm_active()
			and (not is_instance_valid(defense.organized) or not defense.organized.active())):
			priest_ai.interrupt_maledictum(&"alarm_shelter")
			if priest_ai.update_priest(delta): return
	if threat_reaction.exposure_retreat and is_available_for_infection():
		if threat_reaction.update_response(delta): return
	if has_corruption_abilities and _update_priest_actions(delta): return
	if defense != null and priest_guard != null and autonomous_movement_enabled:
		if priest_guard.update_ai(delta): return
	if defense != null and guard_ai != null and autonomous_movement_enabled:
		if guard_ai.update_ai(delta): return
	if defense != null and defense.organized != null and autonomous_movement_enabled:
		if defense.organized.update_actor(self, delta): return
	if escort != null and autonomous_movement_enabled and infection_state == InfectionState.IN_COLLISION:
		escort.update_combat()
		if threat_reaction.is_escaping() and threat_reaction.update_response(delta):
			return
	if not autonomous_movement_enabled or infection_state != InfectionState.AVAILABLE:
		if not threat_reaction.exposure_retreat:
			threat_reaction.cancel_response()
		_stop_movement()
		return
	var navigation_map := navigation_agent.get_navigation_map()
	if NavigationServer2D.map_get_iteration_id(navigation_map) == 0:
		return
	if not has_corruption_abilities:
		if is_instance_valid(priest_ai) and priest_ai.update_priest(delta): return
		if escort != null and escort.update_escort(delta): return
		if not has_tactical_controller() and threat_reaction.update_response(delta): return
	# All tactical actions take precedence. Pause without releasing the path or patrol.
	_peaceful_step = true
	if local_warning.attention_point.is_finite():
		if is_performing_activity and is_instance_valid(current_zone) and _work_well(current_zone) != null:
			local_warning.cancel_look()
		elif local_warning.observe():
			velocity = Vector2.ZERO
			navigation_agent.velocity = Vector2.ZERO
			if _body_sprite == null:
				unit_vision.face_at_rest(local_warning.look_direction)
			return
	if guard_patrol!=null and guard_patrol.update_patrol(delta):
		if _body_sprite == null and not guard_patrol.look_direction.is_zero_approx():
			unit_vision.face_at_rest(guard_patrol.look_direction)
		return
	if _using_zone:
		if not is_instance_valid(current_zone) or not current_zone.allows_resident(self) or not current_zone.has_valid_polygon():
			_begin_wait()
			return
		if is_performing_activity:
			var active_well := _work_well(current_zone)
			if active_well != null:
				_update_well_visit(active_well, delta)
			else:
				_update_zone_activity(delta)
			return
	if not has_destination:
		wait_remaining = maxf(wait_remaining - delta, 0.0)
		if wait_remaining == 0.0:
			_choose_destination(navigation_map)
		return
	var well := _work_well(current_zone)
	var tolerance := SQUARE_WELL.APPROACH_DISTANCE if well != null else arrival_tolerance
	var result := _advance_navigation(destination, move_speed, delta, tolerance)
	if result == NavigationResult.MOVING:
		return
	if well == null:
		_begin_wait(result == NavigationResult.ARRIVED)
	elif result == NavigationResult.ARRIVED and well.join_queue(self):
		is_performing_activity = true
		_update_well_visit(well, delta)
	else:
		_leave_well_visit(well)


func _update_priest_actions(delta: float) -> bool:
	if not autonomous_movement_enabled or not is_available_for_infection():
		priest_ai.interrupt_maledictum(&"priest_unavailable")
		return false
	if NavigationServer2D.map_get_iteration_id(navigation_agent.get_navigation_map()) == 0:
		priest_ai.interrupt_maledictum(&"navigation_unavailable")
		return false
	if defense.organized.active():
		defense.organized.check_arrival(self)
		if not defense.organized.arrived(self):
			priest_ai.interrupt_maledictum(&"church_mobilization")
			return false
	elif priest_ai.alarm_active():
		priest_ai.prepare_alarm_site()
		if not priest_ai.in_site(priest_ai.site, global_position):
			priest_ai.interrupt_maledictum(&"alarm_shelter")
			return priest_ai.update_priest(delta)
	else:
		if escort != null and escort.update_escort(delta):
			priest_ai.interrupt_maledictum(&"escort_duty")
			return true
		if threat_reaction.update_response(delta):
			priest_ai.interrupt_maledictum(&"survival")
			return true
	if priest_ai.update_maledictum(delta): return true
	return priest_ai.update_priest(delta)


func _uses_local_melee_route(enemy: Node2D) -> bool:
	return melee_route.applies(self, enemy, melee_reach())


func _advance_melee_route(
	enemy: Node2D, speed: float, delta: float, home := Vector2.INF, leash := INF
) -> bool:
	melee_route.update(self, enemy, melee_reach(), home, leash, COMBAT_TARGET.enabled(self))
	if melee_route.path.is_empty() and not melee_route.pending:
		return false
	if has_destination:
		_stop_movement()
	melee_route.move(self, navigation_agent, speed, delta)
	return true


func _advance_navigation(goal: Vector2, speed: float, delta: float, tolerance := -1.0) -> NavigationResult:
	navigation_agent.max_speed = maxf(speed, 0.0)
	navigation_agent.target_desired_distance = maxf(arrival_tolerance if tolerance < 0.0 else tolerance, 0.5)
	if global_position.distance_to(goal) <= navigation_agent.target_desired_distance:
		return NavigationResult.ARRIVED
	if global_position.distance_squared_to(progress_position) >= 4.0:
		progress_position = global_position
		stalled_seconds = 0.0
	else:
		stalled_seconds += delta
	if stalled_seconds >= MOVEMENT_STALL_TIMEOUT:
		return NavigationResult.FAILED
	var next_position := navigation_agent.get_next_path_position()
	if navigation_agent.is_navigation_finished():
		return NavigationResult.FAILED
	if (has_destination and not _using_zone and not is_instance_valid(interior_building)
		and is_instance_valid(defense) and is_instance_valid(defense.last_stand)):
		_track_route_progress(next_position, speed, delta)
		if _route_stalled_seconds >= MOVEMENT_STALL_TIMEOUT:
			return NavigationResult.FAILED
	# Only a current route submitted by the active controller can move in contact.
	_retreat_step = infection_state == InfectionState.IN_COLLISION
	navigation_agent.velocity = global_position.direction_to(next_position) * maxf(speed, 0.0)
	return NavigationResult.MOVING


func _track_route_progress(waypoint: Vector2, speed: float, delta: float) -> void:
	var frame := Engine.get_physics_frames()
	var distance := global_position.distance_to(waypoint)
	if _route_step_frame < frame - 1 or not _route_waypoint.is_equal_approx(waypoint):
		_route_waypoint = waypoint
		_route_best_distance = distance
		_route_yield_remaining = 0.0
		_route_stalled_seconds = 0.0
	elif distance <= _route_best_distance - 2.0:
		_route_best_distance = distance
		_route_stalled_seconds = 0.0
	else:
		_route_stalled_seconds += delta
	_route_step_frame = frame
	_route_yield_velocity = Vector2.ZERO
	if _route_stalled_seconds >= ROUTE_YIELD_DELAY and _route_stalled_seconds - delta < ROUTE_YIELD_DELAY:
		_route_yield_remaining = ROUTE_YIELD_WINDOW
	if _route_yield_remaining > 0.0 and delta > 0.0:
		_route_yield_remaining = maxf(_route_yield_remaining - delta, 0.0)
		# Stay on the current navigation segment while passing friendly bodies.
		_route_yield_velocity = (waypoint - global_position).limit_length(maxf(speed, 0.0) * delta) / delta


func _choose_destination(navigation_map: RID) -> void:
	var points := get_node_or_null(points_of_interest_path) if not points_of_interest_path.is_empty() else null
	var skipped_well := _skip_well_once
	_skip_well_once = null
	var options: Array[Dictionary] = []
	var total_weight := 0.0
	for activity in [Activity.HOME, Activity.WORK, Activity.SOCIAL, Activity.WANDER]:
		var weight := _activity_weight(activity)
		if weight <= 0.0:
			continue
		var candidates: Array[Dictionary] = []
		for path in activity_zone_paths:
			var zone := get_node_or_null(path) as ActivityZone2D if not path.is_empty() else null
			if zone == null or zone.activity != activity or not zone.allows_resident(self):
				continue
			var well := _work_well(zone)
			if well != null:
				var approach := well.approach_position()
				if well != skipped_well and zone.contains_world_point(approach) and (
					global_position.distance_to(approach) <= SQUARE_WELL.APPROACH_DISTANCE
					or _is_destination_valid(approach, navigation_map)
				):
					candidates.append({"point": approach, "zone": zone})
				continue
			var clearance := maxf(arrival_tolerance, 0.5) + 1.0
			var sample := zone.sample_destination(self, _zone_reservations(zone), null, clearance, clearance)
			if not sample.is_empty():
				candidates.append({"point": sample[0], "zone": zone})
		# Prefer assigned zones; unavailable assignments retain safe marker fallback.
		if candidates.is_empty() and marker_activity_fallback_enabled:
			for candidate in _activity_points(activity, points):
				if _is_destination_valid(candidate.global_position, navigation_map):
					candidates.append({"point": candidate.global_position, "zone": null})
		if not candidates.is_empty():
			options.append({"activity": activity, "weight": weight, "points": candidates})
			total_weight += weight
	if priest_routine != null and priest_routine.routine_enabled:
		options = priest_routine.filter_options(options)
		total_weight = 0.0
		for option in options: total_weight += float(option.weight)
	if options.is_empty():
		_begin_wait()
		return
	var roll := randf() * total_weight
	var selected: Dictionary = options[-1]
	for option in options:
		roll -= float(option["weight"])
		if roll < 0.0:
			selected = option
			break
	current_activity = selected["activity"]
	is_performing_activity = false
	var candidates: Array = selected["points"]
	var target := _choose_activity_target(candidates)
	current_zone = target["zone"]
	_using_zone = current_zone != null
	wait_remaining = 0.0
	local_wait_remaining = 0.0
	_last_local_origin = Vector2.INF
	_set_peaceful_destination(target["point"])


func _zone_preference_weight(zone: ActivityZone2D) -> float:
	var weight := 1.0
	if not preferred_district.is_empty() and zone.district_id == preferred_district:
		weight *= maxf(district_zone_preference, 1.0)
	if nearby_zone_distance > 0.0:
		weight /= 1.0 + global_position.distance_to(zone.global_position) / nearby_zone_distance
	return weight


func _choose_activity_target(candidates: Array) -> Dictionary:
	# Neutral assignments retain Stage 2's uniform choice and random sequence.
	if preferred_district.is_empty() and nearby_zone_distance <= 0.0:
		return candidates.pick_random()
	var total := 0.0
	for candidate in candidates:
		total += _zone_preference_weight(candidate["zone"]) if candidate["zone"] != null else 1.0
	var roll := randf() * total
	for candidate in candidates:
		roll -= _zone_preference_weight(candidate["zone"]) if candidate["zone"] != null else 1.0
		if roll < 0.0: return candidate
	return candidates[-1]


func _activity_points(activity: Activity, points: Node) -> Array[Marker2D]:
	var result: Array[Marker2D] = []
	if points == null:
		return result
	if activity == Activity.HOME or activity == Activity.WORK:
		var path := home_point_path if activity == Activity.HOME else work_point_path
		var marker := get_node_or_null(path) if not path.is_empty() else null
		if marker is Marker2D:
			result.append(marker)
	else:
		for marker in points.get_children():
			if marker is Marker2D and (activity == Activity.WANDER or marker.is_in_group("civilian_social_points")):
				result.append(marker)
	return result


func _activity_weight(activity: Activity) -> float:
	match activity:
		Activity.HOME: return maxf(home_weight, 0.0)
		Activity.WORK: return maxf(work_weight, 0.0)
		Activity.SOCIAL: return maxf(social_weight, 0.0)
		Activity.WANDER: return maxf(wander_weight, 0.0)
	return 0.0


func _activity_duration(activity: Activity) -> Vector2:
	if is_instance_valid(current_zone) and current_zone.activity == activity and current_zone.duration_override != Vector2.ZERO:
		return current_zone.duration_override
	if priest_routine != null and priest_routine.routine_enabled:
		return priest_routine.activity_duration(current_zone, Vector2(wait_duration_min, wait_duration_max))
	match activity:
		Activity.HOME: return home_duration
		Activity.WORK: return work_duration
		Activity.SOCIAL: return social_duration
		Activity.WANDER: return wander_duration
	return Vector2(wait_duration_min, wait_duration_max)


func _is_destination_valid(point: Vector2, navigation_map: RID) -> bool:
	return not _validated_path_to(point, navigation_map).is_empty()


func _validated_path_to(point: Vector2, navigation_map: RID) -> PackedVector2Array:
	if global_position.distance_to(point) <= maxf(arrival_tolerance, 0.5):
		return PackedVector2Array()
	if NavigationServer2D.map_get_closest_point(navigation_map, point).distance_to(point) > 1.0:
		return PackedVector2Array()
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = $CollisionShape2D.shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1
	if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		return PackedVector2Array()
	var path := NavigationServer2D.map_get_path(navigation_map, global_position, point, true, navigation_agent.navigation_layers)
	return path if not path.is_empty() and path[-1].distance_to(point) <= 1.0 else PackedVector2Array()


func _stop_movement() -> void:
	var well := _work_well(current_zone) if is_instance_valid(current_zone) else null
	if well != null:
		well.release(self)
	if guard_patrol!=null: guard_patrol.cancel_patrol()
	if _using_zone:
		wait_remaining = 0.0
	_using_zone = false
	current_zone = null
	local_wait_remaining = 0.0
	_glance_at_remaining = -1.0
	_last_local_origin = Vector2.INF
	has_destination = false
	current_activity = Activity.NONE
	is_performing_activity = false
	velocity = Vector2.ZERO
	navigation_agent.velocity = Vector2.ZERO


func _begin_wait(arrived: bool = false) -> void:
	var activity := current_activity if arrived else Activity.NONE
	var zone := current_zone if arrived and is_instance_valid(current_zone) else null
	_stop_movement()
	current_zone = zone
	_using_zone = zone != null
	current_activity = activity
	is_performing_activity = activity != Activity.NONE
	var duration := _activity_duration(activity)
	var minimum := maxf(duration.x, 0.0)
	wait_remaining = randf_range(minimum, maxf(duration.y, minimum))
	if current_zone != null:
		_begin_local_pause()


func _local_rules(activity: Activity) -> Vector3:
	if priest_routine != null and priest_routine.routine_enabled:
		var base := _civilian_local_rules(activity)
		return priest_routine.local_rules(current_zone, base)
	return _civilian_local_rules(activity)


func _civilian_local_rules(activity: Activity) -> Vector3:
	match activity:
		Activity.HOME: return home_local_rules
		Activity.WORK: return work_local_rules
		Activity.SOCIAL: return social_local_rules
		Activity.WANDER: return wander_local_rules
	return Vector3.ONE


func _zone_local_speed() -> float:
	var speed := minf(maxf(walking_move_speed(current_zone.local_move_speed), 0.0), maxf(move_speed, 0.0) * 0.9)
	if priest_routine != null and priest_routine.routine_enabled and priest_routine.zone_territory(current_zone) in [0, 1]:
		speed = minf(speed, maxf(walking_move_speed(priest_routine.primary_local_speed), 0.0))
	return speed


func _set_peaceful_destination(point: Vector2) -> void:
	destination = point
	navigation_agent.target_position = point
	has_destination = true
	progress_position = global_position
	stalled_seconds = 0.0


func _zone_reservations(zone: ActivityZone2D) -> PackedVector2Array:
	var positions := PackedVector2Array()
	for resident in get_tree().get_nodes_in_group("activity_zone_residents"):
		if resident == self or resident.is_queued_for_deletion() or resident.get_world_2d() != get_world_2d():
			continue
		if is_instance_valid(resident.current_zone) and resident.has_destination and resident.is_available_for_infection() and zone.contains_world_point(resident.destination):
			positions.append(resident.destination)
	return positions


func _begin_local_pause() -> void:
	has_destination = false
	velocity = Vector2.ZERO
	navigation_agent.velocity = Vector2.ZERO
	stalled_seconds = 0.0
	var interval := current_zone.local_pause_duration * maxf(_local_rules(current_activity).y, 0.0)
	var minimum := maxf(interval.x, 0.25)
	local_wait_remaining = randf_range(minimum, maxf(interval.y, minimum))
	_glance_at_remaining = -1.0
	var available := minf(local_wait_remaining, wait_remaining)
	if available < 2.5 or unit_vision == null or defense == null or idle_glance_chance <= 0.0:
		return
	if get_meta(&"village_role", &"") not in [&"peasant", &"artisan"]:
		return
	var chance := idle_glance_chance * (2.0 if current_activity == Activity.SOCIAL else 1.0)
	if defense.idle_rng.randf() < chance:
		_glance_at_remaining = local_wait_remaining - available * defense.idle_rng.randf_range(0.3, 0.6)


func _social_direction() -> Vector2:
	# Only sample at the instant of a glance. No ongoing tracking or reciprocal order.
	var nearest := 72.0
	var direction := Vector2.ZERO
	for other in defense.nearby(self, nearest, 8, 8):
		if not other.is_in_group(&"civilian_warning_receivers") or other.current_zone != current_zone:
			continue
		if not other.is_performing_activity or other.has_destination or not other.is_available_for_infection():
			continue
		var distance := global_position.distance_to(other.global_position)
		if distance <= nearest and threat_detection.can_see(other):
			nearest = distance
			direction = global_position.direction_to(other.global_position)
	return direction


func _glance_during_pause() -> void:
	_glance_at_remaining = -1.0
	if (defense.alert.level >= defense.alert.Level.ALARM or local_warning.attention_point.is_finite()
			or threat_detection.awareness != threat_detection.Awareness.UNAWARE
			or threat_reaction.seeking_home or escort == null or is_instance_valid(escort.leader) or escort.armed):
		return
	var direction := _social_direction() if current_activity == Activity.SOCIAL else Vector2.ZERO
	if direction.is_zero_approx():
		var side := -1.0 if defense.idle_rng.randf() < 0.5 else 1.0
		direction = Vector2.from_angle(unit_vision.facing_angle() + side * PI / 4.0)
	if _civilian_visual != null:
		_civilian_visual.glance(direction)
	else:
		unit_vision.face_at_rest(direction)


func _update_zone_activity(delta: float) -> void:
	if not current_zone.contains_world_point(global_position):
		_begin_wait()
		return
	# One activity clock covers every local route and every intentional pause.
	wait_remaining = maxf(wait_remaining - delta, 0.0)
	if wait_remaining == 0.0:
		if priest_routine != null and priest_routine.routine_enabled:
			priest_routine.activity_completed(current_zone)
		_stop_movement()
		return
	if not has_destination and local_wait_remaining <= _glance_at_remaining:
		_glance_during_pause()
	_advance_local_zone_cycle(delta)


func _update_well_visit(well: SQUARE_WELL, delta: float) -> void:
	var point := well.visit_position(self)
	if not current_zone.contains_world_point(global_position) or not point.is_finite():
		_leave_well_visit(well)
		return
	var at_crank := point.is_equal_approx(well.work_position())
	var approach := well.approach_position()
	if at_crank and not destination.is_equal_approx(point) and global_position.distance_to(approach) > SQUARE_WELL.APPROACH_DISTANCE:
		# Feed the crank from the same side after a promotion, clear of the outgoing worker.
		if not has_destination or not destination.is_equal_approx(approach):
			_set_peaceful_destination(approach)
		if _advance_navigation(approach, move_speed, delta, SQUARE_WELL.APPROACH_DISTANCE) == NavigationResult.FAILED:
			_leave_well_visit(well)
		return
	var tolerance := SQUARE_WELL.ARRIVAL_DISTANCE if at_crank else SQUARE_WELL.QUEUE_DISTANCE
	if global_position.distance_to(point) > tolerance:
		if not has_destination or not destination.is_equal_approx(point):
			_set_peaceful_destination(point)
		if _advance_navigation(point, move_speed, delta, tolerance) == NavigationResult.FAILED:
			_leave_well_visit(well)
		return
	has_destination = false
	velocity = Vector2.ZERO
	navigation_agent.velocity = Vector2.ZERO
	if at_crank and not well.work(self, delta):
		_leave_well_visit(well)


func _leave_well_visit(well: SQUARE_WELL) -> void:
	# Use the normal scheduler on the next tick, excluding the just-finished visit.
	_stop_movement()
	_skip_well_once = well


func _work_well(zone: ActivityZone2D) -> SQUARE_WELL:
	if not is_instance_valid(zone) or zone.activity != Activity.WORK or zone.location_path.is_empty():
		return null
	return zone.get_node_or_null(zone.location_path) as SQUARE_WELL


func _advance_local_zone_cycle(delta: float) -> void:
	if has_destination:
		var result := _advance_navigation(destination, _zone_local_speed(), delta)
		if result != NavigationResult.MOVING:
			_begin_local_pause()
		return
	local_wait_remaining = maxf(local_wait_remaining - delta, 0.0)
	if local_wait_remaining > 0.0:
		return
	var rules := _local_rules(current_activity)
	var probability := clampf(current_zone.local_move_probability * rules.z, 0.0, 1.0)
	if _zone_local_speed() <= 0.0 or randf() >= probability:
		_begin_local_pause()
		return
	var radius := maxf(current_zone.local_move_radius * rules.x, 0.0)
	if randf() < clampf(local_long_move_chance, 0.0, 1.0):
		radius *= 1.8
	var sample := current_zone.sample_local_destination(self, radius,
		maxf(arrival_tolerance * 3.0, 10.0), _last_local_origin, _zone_reservations(current_zone))
	if sample.is_empty():
		_begin_local_pause()
		return
	_last_local_origin = global_position
	_set_peaceful_destination(sample[0])


func _on_navigation_velocity_computed(safe_velocity: Vector2) -> void:
	if is_restrained() or is_instance_valid(building_task):
		return
	if not local_warning.look_direction.is_zero_approx():
		velocity = Vector2.ZERO
		return
	if (
		autonomous_movement_enabled and infection_state == InfectionState.AVAILABLE
		and not melee_route.path.is_empty()
		and melee_route.last_update == Engine.get_physics_frames()
	):
		return
	var retreat := infection_state == InfectionState.IN_COLLISION and _retreat_step
	if not autonomous_movement_enabled or not (is_available_for_infection() or retreat) or not (has_destination or threat_reaction.has_route):
		velocity = Vector2.ZERO
		return
	if _using_zone and not is_instance_valid(current_zone):
		velocity = Vector2.ZERO
		return
	if is_performing_activity and is_instance_valid(current_zone) and not threat_reaction.has_route:
		# Bound avoidance/slide displacement by the distance to any polygon edge.
		# Geometry only: no per-frame path or physics-space queries.
		var clearance := maxf(current_zone.distance_to_boundary(global_position) - 0.05, 0.0)
		safe_velocity = safe_velocity.limit_length(clearance / maxf(get_physics_process_delta_time(), 0.000001))
	if _route_step_frame == Engine.get_physics_frames() and not _route_yield_velocity.is_zero_approx():
		var mask := collision_mask
		set_collision_mask_value(RESIDENT_BODY_LAYER, false)
		velocity = _route_yield_velocity * barricade_speed_factor()
		_move_with_audio_steps()
		collision_mask = mask
		return
	velocity = safe_velocity * barricade_speed_factor()
	_move_with_audio_steps()


func _move_with_audio_steps() -> void:
	var before := global_position
	var speed := velocity.length()
	move_and_slide()
	if speed < 2.0 or is_instance_valid(interior_building) or (_audio == null or not _audio.owns(self)) \
		or get_meta("village_role", &"peasant") not in [&"peasant", &"artisan"]:
		_audio_step_distance = 0.0
		return
	var moved := global_position.distance_to(before)
	if moved > speed * get_physics_process_delta_time() + 0.5:
		_audio_step_distance = 0.0
		return
	_audio_step_distance += moved
	var stride := lerpf(16.0, 24.0, smoothstep(45.0, 85.0, speed))
	if _audio_step_distance < stride:
		return
	_audio_step_distance -= stride
	var terrain = defense.get_parent().get_node_or_null("Ground") if is_instance_valid(defense) else null
	if terrain != null and terrain.has_method("audio_surface") and terrain.audio_surface(global_position) == &"dirt":
		_audio.play_at(&"movement.footstep.dirt.light", global_position, get_instance_id())


func barricade_speed_factor() -> float:
	return defense.crossing_speed(self) if is_instance_valid(defense) else 1.0


func has_tactical_controller() -> bool:
	if is_instance_valid(priest_ai) and priest_ai.alarm_active():
		return true
	return priest_guard != null or (guard_ai != null and guard_ai.enabled) or (defense != null and defense.organized != null and defense.organized.active())


func get_recognized_threat() -> Node2D:
	return threat_detection.get_recognized_target()


func _on_threat_recognized(zombie: Node2D) -> void:
	if is_available_for_infection():
		if not has_tactical_controller() and (escort == null or not escort.handles_sighting(zombie)):
			threat_reaction.recognize_threat(zombie)
		threat_recognized.emit(zombie)


func _on_warning_attempted(threat_position: Vector2) -> void:
	if is_available_for_infection():
		warning_attempted.emit(self, threat_position)


func is_available_for_infection() -> bool:
	return infection_state == InfectionState.AVAILABLE and current_health > 0.0


func is_in_collision() -> bool:
	return not encounter_participants.is_empty()


func can_join_encounter() -> bool:
	return (
		current_health > 0.0
		and infection_state in [InfectionState.IN_COLLISION, InfectionState.TRANSFORMING]
		and (infection_state != InfectionState.TRANSFORMING or not encounter_participants.is_empty())
	)


func is_converted() -> bool:
	return infection_state == InfectionState.CONVERTED


func is_dead() -> bool:
	return infection_state == InfectionState.DEAD


func is_alive() -> bool:
	return (
		infection_state != InfectionState.DEAD
		and infection_state != InfectionState.CONVERTED
	)


func has_player_infection() -> bool:
	return infection_source == InfectionSource.PLAYER_ABILITY and is_alive()


func has_hidden_infection() -> bool:
	return has_player_infection() and current_health > 0.0 and not is_queued_for_deletion() \
		and infection_state != InfectionState.TRANSFORMING and not _infection_exposed


func has_exposed_infection() -> bool:
	return _infection_exposed and has_player_infection() and current_health > 0.0 and not is_queued_for_deletion()


func has_sanctified_infection() -> bool:
	return _transformation_suppressed and has_exposed_infection()


func exposure_mark_position() -> Vector2:
	return Vector2(0.0, HEALTH_BAR_Y + visual_ui_offset_y - 19.0)


func expose_infection() -> bool:
	if not has_hidden_infection():
		return false
	_infection_exposed = true
	remove_from_group(HIDDEN_INFECTION_GROUP)
	_show_exposure_mark()
	return true


func _show_exposure_mark() -> void:
	_exposure_mark = Sprite2D.new()
	_exposure_mark.name = "ExposedInfectionMark"
	_exposure_mark.texture = EXPOSED_INFECTION_TEXTURE
	_exposure_mark.position = exposure_mark_position()
	_exposure_mark.scale = Vector2.ONE * 0.25
	_exposure_mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_exposure_mark.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	_exposure_mark.z_index = 1
	_exposure_mark.visible = not is_instance_valid(interior_building)
	add_child(_exposure_mark)


func sanctify_infection() -> bool:
	if not has_exposed_infection() or _transformation_suppressed:
		return false
	_transformation_suppressed = true
	player_infection_timer.stop()
	return true


func can_receive_player_infection() -> bool:
	return (
		current_health > 0.0
		and infection_state in [InfectionState.AVAILABLE, InfectionState.IN_COLLISION]
		and infection_source == InfectionSource.NONE
	)


func apply_player_infection(duration: float) -> bool:
	if not can_receive_player_infection():
		return false
	infection_source = InfectionSource.PLAYER_ABILITY
	add_to_group(HIDDEN_INFECTION_GROUP)
	player_infection_timer = Timer.new()
	player_infection_timer.one_shot = true
	player_infection_timer.timeout.connect(_complete_conversion)
	add_child(player_infection_timer)
	player_infection_timer.start(duration)
	if _sprite_map(&"infection_mark_sprites") != null:
		_infection_mark = INFECTION_MARK_VISUAL.new()
		_infection_mark.name = "InfectionMark"
		var health_y := HEALTH_BAR_Y + visual_ui_offset_y
		_infection_mark.position.y = health_y - INFECTION_MARK_VISUAL.CENTER_ABOVE_HEALTH_BAR
		_infection_mark.visible = not is_instance_valid(interior_building)
		add_child(_infection_mark)
	else:
		queue_redraw()
	player_infected.emit(self)
	return true


func _signal_attack_noise() -> void:
	if not is_instance_valid(defense) or defense.combat_noise == null:
		return
	if is_instance_valid(interior_building) or defense.alert.level >= defense.alert.Level.ALARM:
		return
	if defense.elapsed < _next_pain_cry:
		defense.combat_noise.emit_from(self, COMBAT_NOISE.MELEE)
		return
	_next_pain_cry = defense.elapsed + 5.0
	defense.combat_noise.emit_from(self, COMBAT_NOISE.CRY)
	if _audio != null and _audio.owns(self) and get_meta(&"village_role", &"") in [&"peasant", &"artisan"]:
		_audio.play_at(&"human.civilian.fear", global_position, get_instance_id())


func take_damage(amount: float, attacker: Node = null, organic_melee := false) -> void:
	if not is_alive() or current_health <= 0.0 or amount <= 0.0:
		return

	threat_reaction.interrupt_warning()
	var monster_hit := is_instance_valid(attacker) and attacker.is_in_group(&"player_units")
	if monster_hit:
		_signal_attack_noise()
	current_health = maxf(current_health - amount, 0.0)
	if organic_melee and _audio != null and _audio.owns(self) \
		and get_meta("village_role", &"peasant") in [&"peasant", &"artisan", &"priest"]:
		_audio.play_at(&"combat.impact.flesh", global_position, get_instance_id(), interior_building)
	queue_redraw()
	if current_health > 0.0:
		_show_blood_hit(attacker, false)
		if monster_hit and is_instance_valid(defense) and defense.react_to_monster_hits:
			threat_reaction.on_monster_hit(attacker)
		if has_exposed_infection() and is_instance_valid(attacker) and attacker.is_in_group("activity_zone_residents"):
			threat_reaction.flee_attacker(attacker)
		if _church_visual != null:
			_church_visual.play_hurt()
		elif _civilian_visual != null:
			_civilian_visual.play_hurt()
		elif _crossbow_visual != null:
			_crossbow_visual.play_hurt()
		return

	if infection_state == InfectionState.TRANSFORMING:
		if immediate_combat_conversion:
			_complete_conversion()
		else:
			_end_encounter()
	else:
		_show_blood_hit(attacker, true)
		_die(attacker)


func _show_blood_hit(attacker: Node, lethal: bool) -> void:
	var fluids = COMBAT_FLUIDS.for_actor(self)
	if fluids == null:
		return
	var direction := Vector2.ZERO
	if is_instance_valid(attacker) and attacker is Node2D:
		direction = global_position - attacker.global_position
	var height := PEASANT_VISUAL.WORLD_HEIGHT if _body_sprite != null else 15.6
	fluids.hit(self, COMBAT_FLUIDS.Fluid.BLOOD, direction, lethal, height)


func _leave_blood_pool() -> void:
	var fluids = COMBAT_FLUIDS.for_actor(self)
	if fluids != null:
		fluids.settled(self, COMBAT_FLUIDS.Fluid.BLOOD, _body_sprite)


func is_restrained() -> bool:
	return is_instance_valid(grasp_holder)


func can_be_grabbed() -> bool:
	return (not is_restrained() and not is_queued_for_deletion()
		and (is_available_for_infection() or can_join_encounter())
		and (not is_instance_valid(building_task) or not building_task.controls_crossing(self)))


## A future defense may veto the contact or a single bite. No defense is rolled here.
func resolve_grasp_defense(holder: Node2D, stage: StringName) -> StringName:
	return grasp_defense.call(holder, stage) if grasp_defense.is_valid() else &""


func grasp_facing() -> Vector2:
	if unit_vision != null:
		return Vector2.from_angle(unit_vision.facing_angle())
	if _body_sprite != null and _body_sprite.has_method("vision_direction"):
		return Vector2.from_angle(PI / 2.0 - _body_sprite.vision_direction() * TAU / 8.0)
	return Vector2.ZERO


func acquire_grasp(holder: Node2D, rear: bool) -> bool:
	if not can_be_grabbed():
		return false
	grasp_holder = holder
	grasp_rear = rear
	_grasp_counter_time = -1.0
	_clear_grasp_defense()
	if unit_vision != null:
		unit_vision.lock_facing()
	if _body_sprite != null:
		_grasp_pose = _body_sprite.transform
		_grasp_was_processing = _body_sprite.is_physics_processing()
		_body_sprite.set_physics_process(false)
	velocity = Vector2.ZERO
	navigation_agent.velocity = Vector2.ZERO
	combat_movement.update_retreat(false, global_position, 0.0)
	if not begin_encounter(holder.zombie_visual.color, holder):
		release_grasp(holder)
		return false
	return grasp_holder == holder and is_alive()


func present_grasp(elapsed: float, reaction: StringName) -> void:
	if _body_sprite == null or not is_restrained():
		return
	var direction := global_position.direction_to(grasp_holder.global_position)
	var struggle := sin(elapsed * TAU * 3.0)
	var counter := _grasp_counter_time >= 0.0 and elapsed - _grasp_counter_time < 0.14
	_body_sprite.grasp_pose(direction, grasp_rear, reaction, struggle)
	var recoil := 0.0
	if counter:
		recoil = 3.0
	elif reaction == &"bitten":
		recoil = -2.0
	elif reaction != &"":
		recoil = -1.0
	_body_sprite.transform = _grasp_pose
	_body_sprite.position += direction * (recoil + struggle * 0.7)
	_body_sprite.rotation += (0.12 if grasp_rear else -0.07) * direction.x + struggle * 0.06
	if reaction == &"bitten":
		_body_sprite.rotation -= direction.x * 0.16
	elif reaction != &"":
		_body_sprite.position += direction.orthogonal() * 1.6


func present_grasp_release(progress: float) -> void:
	if _body_sprite == null or not is_restrained():
		return
	var direction := global_position.direction_to(grasp_holder.global_position)
	var push := sin(PI * progress)
	_body_sprite.grasp_pose(direction, grasp_rear, &"", 0.0, progress)
	_body_sprite.transform = _grasp_pose
	_body_sprite.position += direction * (2.8 * push)
	_body_sprite.rotation += direction.x * 0.22 * push
	_body_sprite.scale.y *= 1.0 - 0.06 * push


func present_grasp_defense(holder: Node2D, outcome: StringName) -> void:
	if _body_sprite == null or outcome not in [&"block", &"evade"]:
		return
	_clear_grasp_defense()
	_grasp_pose = _body_sprite.transform
	var direction := holder.global_position.direction_to(global_position)
	var offset := direction * 2.0 if outcome == &"block" else direction.orthogonal() * 4.0
	_body_sprite.position += offset
	_defense_reaction = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_defense_reaction.tween_property(_body_sprite, "position", _grasp_pose.origin, 0.16)


func _clear_grasp_defense() -> void:
	if _defense_reaction != null and _defense_reaction.is_valid():
		_defense_reaction.kill()
		_body_sprite.position = _grasp_pose.origin
	_defense_reaction = null


func release_grasp(holder: Node2D) -> void:
	if grasp_holder != holder:
		return
	grasp_holder = null
	grasp_rear = false
	if unit_vision != null:
		unit_vision.unlock_facing()
	if is_instance_valid(_body_sprite):
		_body_sprite.transform = _grasp_pose
		if not is_converted():
			if _civilian_visual != null and is_alive():
				_civilian_visual._show_turn()
			_body_sprite.set_physics_process(_grasp_was_processing)
	if (is_alive() and not is_queued_for_deletion() and encounter_attack_timer.is_inside_tree()
			and not encounter_participants.is_empty()):
		_update_melee_cycle()


func receive_knockback(motion: Vector2) -> void:
	move_and_collide(motion)
	if is_restrained():
		grasp_holder.verify_grasp_contact()


func receive_zombie_attack(amount: float, chance: float, zombie: Node2D, splash := false,
		infection_roll := Callable()) -> void:
	if (
		not is_alive()
		or current_health <= 0.0
		or (not splash and not encounter_participants.has(zombie))
		or amount <= 0.0
	):
		return

	var can_be_infected := infection_state == InfectionState.IN_COLLISION or (
		splash and infection_state == InfectionState.AVAILABLE)
	if can_be_infected and infection_source == InfectionSource.NONE:
		var probability := clampf(chance, 0.0, 1.0)
		var infected: bool = infection_roll.call(probability) if infection_roll.is_valid() else randf() < probability
		if infected:
			_apply_combat_infection(zombie, splash)
	if is_alive():
		take_damage(amount, zombie, not splash)


func _apply_combat_infection(zombie: Node2D, splash: bool) -> void:
	var zombie_visual := zombie.get_node_or_null("Polygon2D") as Polygon2D
	if zombie_visual != null:
		converted_color = zombie_visual.color
	_start_transformation(zombie, splash)


func _start_transformation(zombie: Node2D = null, splash := false) -> void:
	if infection_source != InfectionSource.NONE:
		return
	if infection_state != InfectionState.IN_COLLISION and not (splash and infection_state == InfectionState.AVAILABLE):
		return

	infection_state = InfectionState.TRANSFORMING
	if _civilian_visual != null:
		_civilian_visual.suppress_equipment()
	if _audio != null and _audio.owns(self):
		_audio.stop_source_event(&"human.civilian.fear", get_instance_id())
	infection_source = InfectionSource.ZOMBIE_COMBAT
	infected_by_player_zombie = is_instance_valid(zombie) and zombie.is_in_group("player_units")
	local_warning.clear_report()
	threat_reaction.cancel_response()
	threat_detection.reset_awareness()
	_stop_movement()
	transformation_timer.wait_time = maxf(transformation_duration, 0.01)
	transformation_timer.start()
	if infected_by_player_zombie:
		player_infected.emit(self)


func _die(attacker: Node = null) -> void:
	if not is_alive():
		return
	if has_player_infection() and not _transformation_suppressed:
		_complete_conversion()
		return

	_clear_grasp_defense()
	killed_by_player_monster = is_instance_valid(attacker) and attacker.is_in_group("player_units")
	infection_state = InfectionState.DEAD
	_clear_infection_presentation()
	local_warning.clear_report()
	threat_reaction.cancel_response()
	threat_detection.reset_awareness()
	_stop_movement()
	navigation_agent.avoidance_enabled = false
	current_health = 0.0
	transformation_timer.stop()
	_end_encounter()
	if escort != null:
		escort.clear_equipment()
	if _sprite_map(&"building_depth_sort") == null:
		z_index = 0
	collision_layer = 0
	collision_mask = 0
	$CollisionShape2D.set_deferred("disabled", true)
	clear_hearth_pose()
	if _church_visual != null:
		clear_bell_pose()
		_church_visual.death_finished.connect(_leave_blood_pool, CONNECT_ONE_SHOT)
		_church_visual.play_death()
	elif _guard_visual != null:
		_guard_visual.death_finished.connect(_leave_blood_pool, CONNECT_ONE_SHOT)
		_guard_visual.play_death()
	elif _crossbow_visual != null:
		clear_bell_pose()
		_crossbow_visual.death_finished.connect(_leave_blood_pool, CONNECT_ONE_SHOT)
		_crossbow_visual.play_death()
	elif _civilian_visual != null:
		clear_bell_pose()
		_civilian_visual.death_finished.connect(_leave_blood_pool, CONNECT_ONE_SHOT)
		_civilian_visual.play_death()
	else:
		death_marker_a.show()
		death_marker_b.show()
		_leave_blood_pool.call_deferred()
	queue_redraw()
	died.emit(self)


func begin_encounter(result_color: Color, zombie: Node2D, one_way := false) -> bool:
	if (
		not is_alive()
		or current_health <= 0.0
		or infection_state
		not in [InfectionState.AVAILABLE, InfectionState.IN_COLLISION, InfectionState.TRANSFORMING]
		or (
			infection_state == InfectionState.TRANSFORMING
			and encounter_participants.is_empty()
		)
		or not zombie.has_method("is_alive")
		or not zombie.call("is_alive")
		or interior_building != zombie.get("interior_building")
	):
		return false

	var starting_encounter := infection_state == InfectionState.AVAILABLE
	if starting_encounter:
		melee_route.cancel()
		var escaping: bool = autonomous_movement_enabled and threat_reaction.is_escaping()
		if not is_instance_valid(interior_building) and not has_tactical_controller():
			threat_reaction.seeking_home = true
			if not escaping:
				threat_reaction.threat_position = zombie.global_position
			local_warning._remember_observation(zombie)
		infection_state = InfectionState.IN_COLLISION
		if escaping:
			threat_reaction.continue_escape(zombie)
			_retreat_step = threat_reaction.has_route
		elif autonomous_movement_enabled and has_civilian_ranged_weapon() and escort.has_ranged_retreat():
			_retreat_step = true
		else:
			if not threat_reaction.exposure_retreat:
				threat_reaction.cancel_response()
			threat_detection.reset_awareness()
			_begin_wait()
		combat_movement.update_retreat(_retreat_step, global_position, 0.0)
		converted_color = result_color
	var new_contact := not encounter_participants.has(zombie)
	if new_contact:
		encounter_participants.append(zombie)
		if zombie is ZOMBIE:
			zombie.set_melee_contact(self, true)
		if one_way:
			_one_way_contacts.append(zombie)
	if not one_way:
		_one_way_contacts.erase(zombie)
	_update_melee_cycle()
	if starting_encounter:
		encounter_started.emit(zombie)
	return true


func is_encounter_owner(zombie: Node2D) -> bool:
	return encounter_participants.has(zombie) and not _one_way_contacts.has(zombie)


func _refresh_melee_contacts() -> void:
	for enemy in encounter_participants.duplicate():
		if not is_instance_valid(enemy):
			leave_encounter(enemy)
			continue
		var mutual := enemy is ZOMBIE and is_encounter_owner(enemy)
		if mutual:
			if not in_melee_reach(enemy, ZOMBIE.INFECTION_DISTANCE):
				release_zombie_contact(enemy)
			elif (encounter_attack_timer.target == enemy
				and global_position.distance_squared_to(enemy.global_position) > melee_reach() ** 2):
				# A shorter weapon can lose its own windup while still under attack.
				encounter_attack_timer.interrupt()
			continue
		if not in_melee_reach(enemy, melee_reach()):
			leave_encounter(enemy)


func release_zombie_contact(zombie: Node2D, new_order := false) -> void:
	# Whichever actor updates first, losing reach ends the timer, not the pursuit.
	var keep_pursuit: bool = (
		not new_order and is_alive() and zombie.is_alive()
		and not is_instance_valid(interior_building) and not is_instance_valid(zombie.interior_building)
	)
	# Only the unit receiving an order cancels its own swing. A longer weapon
	# can also keep its contact after the other side runs out of reach.
	if (new_order or melee_reach() > ZOMBIE.INFECTION_DISTANCE) and _valid_melee_target(zombie):
		if not _one_way_contacts.has(zombie):
			_one_way_contacts.append(zombie)
		zombie.on_encounter_ended(self, keep_pursuit)
	else:
		leave_encounter(zombie, keep_pursuit)


func cancel_encounter() -> void:
	for participant in encounter_participants.duplicate():
		leave_encounter(participant)


func leave_encounter(zombie: Variant, keep_pursuit := false) -> void:
	if is_instance_valid(zombie):
		if not encounter_participants.has(zombie): return
		encounter_participants.erase(zombie)
		if zombie is ZOMBIE:
			zombie.set_melee_contact(self, false)
		var one_way := _one_way_contacts.has(zombie)
		_one_way_contacts.erase(zombie)
		if not one_way and zombie.has_method("on_encounter_ended"):
			zombie.on_encounter_ended(self, keep_pursuit)
	else:
		# A despawned opponent cannot be passed to a typed Array.has/erase.
		for index in range(encounter_participants.size() - 1, -1, -1):
			if not is_instance_valid(encounter_participants[index]): encounter_participants.remove_at(index)
		_one_way_contacts = _one_way_contacts.filter(func(enemy): return is_instance_valid(enemy))
	var locked := encounter_attack_timer.target
	if encounter_participants.is_empty() or not is_instance_valid(locked) or locked == zombie:
		encounter_attack_timer.interrupt()
		if not encounter_participants.is_empty():
			_update_melee_cycle()
	if encounter_participants.is_empty() and infection_state == InfectionState.IN_COLLISION:
		infection_state = InfectionState.AVAILABLE
		combat_movement.update_retreat(false, global_position, 0.0)
		_retreat_step = false
		if not is_instance_valid(interior_building) and not has_tactical_controller() and not threat_reaction.is_escaping():
			threat_reaction.request_reassessment()
	elif encounter_participants.is_empty() and infection_state == InfectionState.TRANSFORMING:
		collision_layer = 0
		collision_mask = 0
		$CollisionShape2D.set_deferred("disabled", true)


func _end_encounter() -> void:
	for participant in encounter_participants.duplicate():
		leave_encounter(participant)


func _update_melee_cycle(after_hit := false) -> void:
	var opponent := _encounter_attack_target(after_hit)
	if opponent == null or threat_reaction.is_exposure_frozen():
		encounter_attack_timer.interrupt()
		return
	var windup := 0.30
	var recovery := 0.30
	if get_meta("village_role", "") in ["peasant", "artisan"]:
		windup = 0.40
		recovery = minf(0.36, attack_interval * 0.44)
		if has_civilian_melee_weapon():
			windup = escort.catalog.STRIKE_WINDUP.get(escort.weapon, windup)
			recovery = minf(windup, attack_interval * 0.36)
	var earliest := 0.0
	if has_civilian_ranged_weapon():
		earliest = ranged_ready_at - defense.elapsed
	encounter_attack_timer.track(opponent, attack_interval, windup, recovery, earliest)


func _on_encounter_attack_timer_timeout(participant: Node2D = encounter_attack_timer.target) -> void:
	if not _valid_melee_target(participant) or threat_reaction.is_exposure_frozen():
		encounter_attack_timer.interrupt()
		return
	if has_civilian_ranged_weapon() and ranged_ready_at - defense.elapsed > 0.00001:
		encounter_attack_timer.start(ranged_ready_at - defense.elapsed)
		encounter_attack_timer.wait_time = attack_interval
		return
	if escort != null and escort.catalog != null:
		ranged_clock.spend(defense.elapsed, attack_interval, encounter_attack_timer.recovery)
	if is_restrained():
		_grasp_counter_time = grasp_holder.unit_abilities.phase_elapsed
	elif _church_visual != null:
		_church_visual.play_impact(participant.global_position - global_position, encounter_attack_timer.wait_time)
	elif _guard_visual != null:
		_guard_visual.play_impact(participant.global_position - global_position, encounter_attack_timer.wait_time)
	elif _crossbow_visual != null:
		var heading := participant.global_position - global_position
		if unit_vision != null:
			unit_vision.face(heading)
		_crossbow_visual.play_impact(heading, encounter_attack_timer.wait_time)
	elif _civilian_visual != null:
		_civilian_visual.play_impact(participant.global_position - global_position, encounter_attack_timer.wait_time)
	elif unit_vision != null:
		unit_vision.face(participant.global_position - global_position)
	var heading := participant.global_position - global_position
	var armed_melee := has_civilian_melee_weapon()
	if is_instance_valid(defense) and defense.combat_noise != null:
		defense.combat_noise.emit_from(self, COMBAT_NOISE.MELEE)
	if armed_melee and participant is ZOMBIE and _audio != null and _audio.owns(self):
		var profile: Dictionary = AUDIO.REGISTRY.CIVILIAN_WEAPONS.get(escort.weapon, {})
		var impact: StringName = profile.get("impact", AUDIO.REGISTRY.FLESH)
		participant.take_damage(attack_damage, heading, true, impact)
	elif participant is ZOMBIE:
		participant.call("take_damage", attack_damage, heading, true)
	else:
		participant.take_damage(attack_damage, self, true)
	if armed_melee or has_civilian_ranged_weapon():
		civilian_melee_executed.emit(participant)
	# Только между ударами. Смерть или уход цели уже могли запустить новый цикл.
	if (encounter_participants.size() > 1 and encounter_attack_timer.target == participant
			and COMBAT_TARGET.enabled(self)):
		_update_melee_cycle(true)


func _can_counterattack() -> bool:
	return combat_movement.can_counterattack() and priest_routine == null and get_meta("village_role", "") != "priest"


func _valid_melee_target(opponent: Variant) -> bool:
	return (
		_can_counterattack() and is_instance_valid(opponent) and encounter_participants.has(opponent)
		and not (grasp_rear and opponent == grasp_holder)
		and opponent.has_method("take_damage") and in_melee_reach(opponent, melee_reach())
	)


func _encounter_attack_target(after_hit := false) -> Node2D:
	var locked := encounter_attack_timer.target
	var valid := _valid_melee_target(locked)
	if valid and not after_hit:
		return locked
	if after_hit or (encounter_participants.size() > 1 and COMBAT_TARGET.enabled(self)):
		var available := encounter_participants.filter(_valid_melee_target)
		return COMBAT_TARGET.choose(self, available, locked if valid else null)
	for participant in encounter_participants:
		if _valid_melee_target(participant):
			return participant
	return null


func _on_transformation_timer_timeout() -> void:
	if infection_state == InfectionState.TRANSFORMING:
		_complete_conversion()


func _complete_conversion() -> void:
	if not is_alive() or _transformation_suppressed:
		return

	_clear_grasp_defense()
	infection_state = InfectionState.CONVERTED
	transformation_timer.stop()
	_clear_infection_presentation()
	local_warning.clear_report()
	threat_reaction.cancel_response()
	threat_detection.reset_awareness()
	_stop_movement()
	navigation_agent.avoidance_enabled = false
	_end_encounter()
	if escort != null:
		escort.clear_equipment()
	collision_layer = 0
	collision_mask = 0
	$CollisionShape2D.set_deferred("disabled", true)
	if infection_source == InfectionSource.ZOMBIE_COMBAT:
		polygon.color = converted_color
	clear_bell_pose()
	clear_well_pose()
	clear_hearth_pose()
	if _body_sprite != null:
		_body_sprite.hide()
		_body_sprite.set_physics_process(false)
	queue_redraw()
	converted.emit(self)


func _clear_infection_presentation() -> void:
	if is_in_group(HIDDEN_INFECTION_GROUP):
		remove_from_group(HIDDEN_INFECTION_GROUP)
	if is_instance_valid(player_infection_timer):
		player_infection_timer.stop()
	if is_instance_valid(_infection_mark):
		_infection_mark.hide()
		_infection_mark.queue_free()
		_infection_mark = null
	if is_instance_valid(_exposure_mark):
		_exposure_mark.hide()
		_exposure_mark.queue_free()
		_exposure_mark = null


func _draw() -> void:
	if not is_alive():
		return

	var health_ratio := current_health / max_health if max_health > 0.0 else 0.0
	var health_y := HEALTH_BAR_Y + visual_ui_offset_y
	var health_rect := Rect2(-5.85, health_y, 11.7, 2.6)
	draw_rect(health_rect, Color(0.12, 0.12, 0.12, 0.9), true)
	draw_rect(
		Rect2(health_rect.position + Vector2(0.65, 0.65), Vector2(10.4 * health_ratio, 1.3)),
		Color(0.9, 0.2, 0.2),
		true
	)
	draw_rect(health_rect, Color(0.05, 0.05, 0.05), false, 0.65)
	if has_player_infection() and _infection_mark == null and not is_instance_valid(interior_building):
		var marker_y := health_y - (10.75 if _body_sprite != null else 4.75)
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(0, marker_y - 3), Vector2(3, marker_y),
				Vector2(0, marker_y + 3), Vector2(-3, marker_y),
			]),
			Color("b8dc79")
		)
