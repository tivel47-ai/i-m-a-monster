extends CharacterBody2D
const COMBAT_MOVEMENT = preload("res://scripts/combat_movement.gd")
const ATTACK_CYCLE = preload("res://scripts/attack_cycle.gd")
const ATTACK_MOVE = preload("res://scripts/attack_move.gd")
const AUDIO = preload("res://scripts/audio/audio_manager.gd")
const BARRICADE = preload("res://scripts/last_stand_barricade.gd")
@onready var attack_cycle := ATTACK_CYCLE.new()
var barricade_attack_remaining := 0.0

const VILLAGER_COLLISION_LAYER := 8
const VILLAGER_APPROACH_DISTANCE := 12.0
const BARRICADE_REACH := 14.0
# Center-to-center melee range.
const INFECTION_DISTANCE := 20.8
const AGGRO_REACQUIRE_DELAY_SECONDS := 0.3
const CROWD_PUSH_CLEARANCE := 48.0
const MOVEMENT_STALL_TIMEOUT := 3.0
const LOCAL_MELEE_ROUTE = preload("res://scripts/local_melee_route.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const REGENERATION = PROGRESSION.NODES[PROGRESSION.REGENERATION]
const FURY = PROGRESSION.NODES[PROGRESSION.FURY]
const ORDINARY_VISUAL = preload("res://scripts/ordinary_zombie_visual.gd")
const BRUTE_VISUAL = preload("res://scripts/brute_visual.gd")
const INFECTED_FORM_VISUAL = preload("res://scripts/infected_form_visual.gd")
const COMBAT_FLUIDS = preload("res://scripts/combat_fluids.gd")
const UNIT_VISION = preload("res://scripts/unit_vision.gd")
const UNIT_RUNTIME = preload("res://scripts/unit_ability_runtime.gd")
const POUNCE_RANGE := 3.0 * INFECTION_DISTANCE
const POUNCE_REARM_DISTANCE := 2.0 * INFECTION_DISTANCE
const POUNCE_LANDING_DISTANCE := 16.0
const POUNCE_TAKEOFF := 0.12
const POUNCE_CONTACT := 0.40

@export var move_speed: float = 100.0
@export var max_health: float = 120.0
@export var attack_damage: float = 20.0
@export var attack_interval: float = 1.0
@export_range(0.0, 1.0, 0.01) var infection_chance: float = 0.15
@export var crowd_push_distance: float = 24.0
@export var crowd_push_speed: float = 60.0
@export var crowd_return_delay: float = 0.75
@export var crowd_return_speed: float = 35.0
@export var navigation_recovery_distance: float = 40.0
@export var navigation_recovery_seconds: float = 1.5
@export var navigation_progress_window: float = 1.0
@export var navigation_min_progress: float = 6.0
@export var navigation_recovery_limit: int = 3

signal move_order_finished(reached: bool)
signal horde_move_failed(tactical: bool)
var last_move_reached: bool = false
var progress_position: Vector2
var stalled_seconds: float = 0.0
var detour_remaining: float = 0.0
var detour_point: Vector2
var detour_resume: Vector2
var navigation_recoveries: int = 0
var recovery_attempts: int = 0
var recovery_target_id: int = 0
var recovery_window_elapsed: float = 0.0
var recovery_window_origin: Vector2
var recovery_blocked_seconds: float = 0.0
var nearby_allies: Array[Node2D] = []

var is_selected: bool = false
var current_health: float:
	set(value):
		# Любая потеря HP прерывает восстановление, включая прямой расход здоровья.
		if value < current_health:
			_regeneration_time = 0.0
		current_health = value
var regeneration_rate := 0.0
var _regeneration_time := 0.0
var _rest_position: Vector2
var _melee_contacts: Array[Node2D] = []
var is_dead: bool = false
var is_brute := false
var zombie_form := ""
var unit_abilities: UNIT_RUNTIME
var order_revision := 0
var _deferred_order := {}
var _living_collision := {}
var _restored_frame := -1
var ordinary_appearance := -1
var conversion_idle_direction := -1
var _ordinary_visual: ORDINARY_VISUAL
var _brute_visual: BRUTE_VISUAL
var _infected_form_visual: INFECTED_FORM_VISUAL
var _pounce_elapsed := -1.0
var _pounce_origin: Vector2
var _pounce_motion: Vector2
var _last_pounce_target: Node2D
var _pounce_closed_gap := false
var _portrait_atlas: Texture2D
var _portrait_region: Rect2
var entrance_damage_bonus := 0.0
var damage_reduction := 0.0
var ranged_damage_reduction := 0.0
var attack_frequency_bonus := 0.0
var muscle_damage_bonus := 0.0
var fury_remaining := 0.0
var _fury_bonus := 0.0
var decay_remaining := 0.0
var _decay_infection_bonus := 0.0
var racial_timers: Dictionary[String, Timer] = {}
var speed_modifiers: Dictionary[String, float] = {}
var combat_speed_factor := 1.0
var run_speed_factor := 1.0
var hunger_timer: Timer
var _base_avoidance_speed: float
var building_task: Node:
	set(value):
		if value != building_task:
			_regeneration_time = 0.0
		building_task = value
var interior_building: Node
var target_position: Vector2
var has_target: bool = false
var priority_targets: Array[Node2D] = []
var has_player_order: bool = false
var _tactical_move_order := false
var follows_horde_order := false
var attack_move: ATTACK_MOVE
var clearing_building_exit := false
var aggro_reacquire_delay: float = 0.0
var aggro_target: Node2D:
	set(value):
		if value != aggro_target:
			_regeneration_time = 0.0
		aggro_target = value
var aggro_destination_origin: Vector2
var aggro_candidates: Array[Node2D] = []
var melee_route := LOCAL_MELEE_ROUTE.new()
var unit_vision: UNIT_VISION
var crowd_rest_position: Vector2
var crowd_is_displaced: bool = false
var crowd_is_returning: bool = false
var crowd_return_delay_remaining: float = 0.0
var crowd_pusher: Node2D
var crowd_default_navigation_radius: float
var crowd_default_target_desired_distance: float

@onready var _audio := AUDIO.service() as AUDIO
@onready var zombie_visual: Polygon2D = $Polygon2D
@onready var navigation_agent: NavigationAgent2D = $NavigationAgent2D
@onready var death_marker_a: Line2D = $DeathMarkerA
@onready var death_marker_b: Line2D = $DeathMarkerB


func _ready() -> void:
	_rest_position = global_position
	collision_mask |= BARRICADE.MONSTER_OBSTACLE
	if unit_abilities != null and not unit_abilities.definition(UNIT_RUNTIME.CATALOG.DEATH_IS_NOT_THE_END).is_empty():
		_living_collision = {
			"layer": collision_layer, "mask": collision_mask, "selection": $Area2D.collision_layer,
			"selection_mask": $Area2D.collision_mask, "navigation": navigation_agent.navigation_layers,
			"avoidance": navigation_agent.avoidance_enabled, "z": z_index,
		}
	current_health = maxf(max_health, 0.0)
	_base_avoidance_speed = navigation_agent.max_speed
	navigation_agent.max_speed = maxf(_base_avoidance_speed, movement_speed())
	crowd_default_navigation_radius = navigation_agent.radius
	crowd_default_target_desired_distance = navigation_agent.target_desired_distance
	attack_cycle.name = "EncounterAttackTimer"
	attack_cycle.wait_time = effective_attack_interval()
	attack_cycle.impact_due.connect(_on_encounter_attack_timer_timeout)
	add_child(attack_cycle)
	_setup_form_visual()
	unit_vision = UNIT_VISION.attach(self, null, UNIT_VISION.ZOMBIE_RADIUS, true)
	if unit_vision != null:
		var aggro_shape: CollisionShape2D = $AggroArea/CollisionShape2D
		var vision_circle := CircleShape2D.new()
		vision_circle.radius = unit_vision.radius
		aggro_shape.shape = vision_circle
	if current_health == 0.0:
		_die()
	elif unit_abilities != null:
		unit_abilities.living()


func _setup_form_visual() -> void:
	if is_brute:
		if _uses_form_sprites(&"brute_sprites"):
			_brute_visual = BRUTE_VISUAL.new()
			_brute_visual.name = "BruteVisual"
			_brute_visual.starting_idle_direction = conversion_idle_direction
			_attach_form_visual(_brute_visual)
			_portrait_region = Rect2(Vector2(2 * BRUTE_VISUAL.ART.CELL.x, 0), Vector2(BRUTE_VISUAL.ART.CELL))
		return
	if zombie_form in [PROGRESSION.CARRIER, PROGRESSION.HOUND] and _uses_form_sprites(&"infected_form_sprites"):
		_infected_form_visual = INFECTED_FORM_VISUAL.new()
		_infected_form_visual.name = "InfectedFormVisual"
		_infected_form_visual.is_runner = zombie_form == PROGRESSION.HOUND
		_attach_form_visual(_infected_form_visual)
		return
	if zombie_form.is_empty() and _uses_form_sprites(&"ordinary_zombie_sprites"):
		if ordinary_appearance < 0:
			ordinary_appearance = ORDINARY_VISUAL.ART.random_appearance()
		_ordinary_visual = ORDINARY_VISUAL.new()
		_ordinary_visual.death_finished.connect(_leave_slime_pool)
		_ordinary_visual.name = "OrdinaryZombieVisual"
		_ordinary_visual.appearance = ordinary_appearance
		_ordinary_visual.starting_idle_direction = conversion_idle_direction
		_attach_form_visual(_ordinary_visual)
		_portrait_atlas = ORDINARY_VISUAL.ART.TURN[ORDINARY_VISUAL.ART.Appearance.PLAIN]
		_portrait_region = Rect2(Vector2(ORDINARY_VISUAL.ART.CELL.x, 0), ORDINARY_VISUAL.ART.CELL)


func _attach_form_visual(visual: Sprite2D) -> void:
	add_child(visual)
	zombie_visual.hide()
	# Keep the starting pose even if the roster first sees this unit mid-animation.
	_portrait_atlas = visual.texture
	_portrait_region = visual.region_rect


func get_roster_portrait() -> Texture2D:
	if _portrait_atlas == null or not _portrait_region.has_area():
		return _portrait_atlas
	var portrait := AtlasTexture.new()
	portrait.atlas = _portrait_atlas
	portrait.region = _portrait_region
	portrait.filter_clip = true
	# Remove empty atlas padding so the whole figure stays readable at HUD size.
	var image := _portrait_atlas.get_image()
	if image != null and not image.is_empty() and not image.is_compressed():
		var bounds := image.get_region(Rect2i(_portrait_region)).get_used_rect()
		if bounds.has_area():
			portrait.region = Rect2(_portrait_region.position + Vector2(bounds.position), Vector2(bounds.size))
	return portrait


func _uses_form_sprites(flag: StringName) -> bool:
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor.get_meta(flag, false):
			return true
		ancestor = ancestor.get_parent()
	return false


func set_horde_fury_glow(intensity: float) -> void:
	if _ordinary_visual != null:
		_ordinary_visual.set_horde_fury_glow(intensity)


func present_grasp(phase: StringName, direction: Vector2, elapsed: float, reaction: StringName, reach := 0.0) -> void:
	if _ordinary_visual != null:
		_ordinary_visual.show_grasp(phase, direction, elapsed, reaction, reach)


func play_grasp_sound() -> void:
	if _audio != null and _audio.owns(self):
		_audio.play_attached(&"zombie.ordinary.attack", self, interior_building)


func end_grasp_presentation(reason: StringName) -> void:
	if _ordinary_visual != null:
		_ordinary_visual.end_grasp(reason)


func verify_grasp_contact() -> void:
	if unit_abilities != null:
		unit_abilities.verify_contact()


func play_attack_visual(world_point: Vector2) -> void:
	_regeneration_time = 0.0
	if _brute_visual != null:
		# Every caller reports a resolved hit. Only the encounter timer offers a windup.
		_brute_visual.play_attack(world_point - global_position, effective_attack_interval())
	elif _ordinary_visual != null:
		_ordinary_visual.play_attack(world_point - global_position, effective_attack_interval())
	elif _infected_form_visual != null:
		_infected_form_visual.play_attack(world_point - global_position, effective_attack_interval())


func movement_speed() -> float:
	var bonus := 0.0
	for modifier in speed_modifiers.values():
		bonus += modifier
	return maxf(0.0, move_speed * (1.0 + bonus))


func combat_movement_speed() -> float:
	return movement_speed() * combat_speed_factor


func running_speed() -> float:
	return movement_speed() * run_speed_factor


func apply_hunger(bonus: float, duration: float) -> void:
	if is_dead:
		return
	if hunger_timer == null:
		hunger_timer = Timer.new()
		hunger_timer.one_shot = true
		hunger_timer.timeout.connect(_expire_hunger)
		add_child(hunger_timer)
	speed_modifiers[PROGRESSION.HUNGER] = bonus
	navigation_agent.max_speed = maxf(_base_avoidance_speed, movement_speed())
	hunger_timer.start(duration)


func _expire_hunger() -> void:
	speed_modifiers.erase(PROGRESSION.HUNGER)
	navigation_agent.max_speed = maxf(_base_avoidance_speed, movement_speed())


func effective_attack_interval() -> float:
	return maxf(attack_interval / (1.0 + attack_frequency_bonus + _fury_bonus), 0.01)


func base_attack_damage() -> float:
	return attack_damage / (1.0 + muscle_damage_bonus)


func effective_attack_damage() -> float:
	if _fury_bonus == 0.0 and unit_abilities == null:
		return attack_damage
	var damage := attack_damage
	if _fury_bonus != 0.0:
		# attack_damage уже включает «Мёртвые мышцы». Обе прибавки считаются от урона формы.
		damage = base_attack_damage() * (1.0 + muscle_damage_bonus + _fury_bonus)
	return unit_abilities.outgoing_damage(damage) if unit_abilities != null and not is_dead else damage


func effective_infection_chance() -> float:
	return clampf(infection_chance + _decay_infection_bonus, 0.0, 1.0)


func entrance_damage() -> float:
	return effective_attack_damage() * (1.0 + entrance_damage_bonus)


func apply_racial_effect(id: String, effect: Dictionary) -> void:
	if is_dead:
		return
	if id == PROGRESSION.HUNGER:
		apply_hunger(effect.speed, effect.duration)
		return
	if id == PROGRESSION.DECAY:
		_decay_infection_bonus = effect.infection
		decay_remaining = effect.duration
		queue_redraw()
		return
	if id == PROGRESSION.FURY:
		_fury_bonus = effect.bonus
		fury_remaining = effect.duration
		_update_attack_frequency()
		queue_redraw()
		return
	if not racial_timers.has(id):
		var timer := Timer.new()
		timer.one_shot = true
		timer.timeout.connect(_expire_racial_effect.bind(id))
		add_child(timer)
		racial_timers[id] = timer
	if id == PROGRESSION.FORTITUDE:
		damage_reduction = effect.reduction
	elif id == PROGRESSION.SPASM:
		attack_frequency_bonus = effect.frequency
		speed_modifiers[id] = effect.speed
		_update_attack_frequency()
	racial_timers[id].start(effect.duration)
	navigation_agent.max_speed = maxf(_base_avoidance_speed, movement_speed())
	queue_redraw()


func _expire_racial_effect(id: String) -> void:
	if id == PROGRESSION.DECAY:
		_decay_infection_bonus = 0.0
		decay_remaining = 0.0
		queue_redraw()
		return
	if id == PROGRESSION.FURY:
		_fury_bonus = 0.0
		fury_remaining = 0.0
		_update_attack_frequency()
		queue_redraw()
		return
	if id == PROGRESSION.FORTITUDE:
		damage_reduction = 0.0
	elif id == PROGRESSION.SPASM:
		attack_frequency_bonus = 0.0
		speed_modifiers.erase(id)
		_update_attack_frequency()
	navigation_agent.max_speed = maxf(_base_avoidance_speed, movement_speed())
	queue_redraw()


func _update_attack_frequency() -> void:
	# Preserve the current swing; subsequent cycles use the new interval.
	attack_cycle.wait_time = effective_attack_interval()


func set_selected(value: bool) -> void:
	if is_dead:
		return
	is_selected = value and can_receive_player_orders()
	queue_redraw()


static func draw_form_marker(canvas: CanvasItem, form: String) -> void:
	if form == PROGRESSION.BRUTE:
		# Temporary shoulders identify the form without changing inherited infection color.
		canvas.draw_rect(Rect2(-6.5, -5.5, 13.0, 4.0), Color("db9d55"))
	elif form == PROGRESSION.HOUND:
		canvas.draw_polyline(PackedVector2Array([Vector2(-6, 5), Vector2(-2, -7), Vector2(3, -4), Vector2(6, 6)]), Color("c3bc91"), 2.0)
	elif form == PROGRESSION.CARRIER:
		canvas.draw_circle(Vector2(0, 1), 6.0, Color("718c3e"))
		canvas.draw_circle(Vector2(3, -2), 2.0, Color("c1b36e"))


func _draw() -> void:
	if is_dead:
		return

	var health_ratio := current_health / max_health if max_health > 0.0 else 0.0
	if _brute_visual == null and _infected_form_visual == null:
		draw_form_marker(self, PROGRESSION.BRUTE if is_brute else zombie_form)
	if damage_reduction > 0.0:
		draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 24, Color("b4c4a3"), 1.0)
	if attack_frequency_bonus > 0.0:
		draw_arc(Vector2.ZERO, 8.5, 0.0, PI, 12, Color("b96e54"), 1.5)
	if decay_remaining > 0.0:
		draw_arc(Vector2.ZERO, 11.0, 0.25, PI - 0.25, 16, Color("a6c85b"), 1.5)
	if fury_remaining > 0.0:
		draw_arc(Vector2.ZERO, 11.0, PI + 0.25, TAU - 0.25, 16, Color("ed6245"), 1.8)
	var health_y := ORDINARY_VISUAL.HEALTH_BAR_Y if _ordinary_visual != null else -16.25
	if _brute_visual != null:
		health_y = BRUTE_VISUAL.HEALTH_BAR_Y
	elif _infected_form_visual != null:
		health_y = _infected_form_visual.health_bar_y()
	var health_rect := Rect2(-5.85, health_y, 11.7, 2.6)
	draw_rect(health_rect, Color(0.12, 0.12, 0.12, 0.9), true)
	draw_rect(
		Rect2(health_rect.position + Vector2(0.65, 0.65), Vector2(10.4 * health_ratio, 1.3)),
		Color(0.25, 0.85, 0.25),
		true
	)
	draw_rect(health_rect, Color(0.05, 0.05, 0.05), false, 0.65)

	if is_selected:
		draw_arc(
			Vector2.ZERO,
			12.1,
			0.0,
			TAU,
			32,
			Color.YELLOW,
			1.3
		)

	if has_player_order and not follows_horde_order and not clearing_building_exit:
		var marker_position := to_local(target_position)
		var marker_color := Color(0.3, 0.9, 1.0)
		draw_arc(marker_position, 10.0, 0.0, TAU, 24, marker_color, 2.0)
		draw_line(
			marker_position + Vector2(-14.0, 0.0),
			marker_position + Vector2(14.0, 0.0),
			marker_color,
			2.0
		)
		draw_line(
			marker_position + Vector2(0.0, -14.0),
			marker_position + Vector2(0.0, 14.0),
			marker_color,
			2.0
		)


func take_projectile_damage(amount: float, direction: Vector2) -> void:
	take_damage(amount, direction, false, AUDIO.REGISTRY.FLESH, true)


func take_damage(amount: float, direction := Vector2.ZERO, organic_melee := false,
		impact_event := AUDIO.REGISTRY.FLESH, ranged := false) -> void:
	if is_dead or amount <= 0.0:
		return

	var previous_health := current_health
	var reduction := damage_reduction + (ranged_damage_reduction if ranged else 0.0)
	if unit_abilities != null:
		reduction = unit_abilities.incoming_reduction(reduction, ranged)
	current_health = maxf(current_health - amount * maxf(1.0 - reduction, 0.0), 0.0)
	queue_redraw()
	if current_health < previous_health:
		if organic_melee and _audio != null and _audio.owns(self):
			var event := impact_event if _audio.has_recordings(impact_event) else AUDIO.REGISTRY.FLESH
			_audio.play_at(event, global_position, get_instance_id(), interior_building)
		_show_slime_hit(direction, current_health == 0.0)
	if current_health == 0.0:
		_die()
	elif current_health < previous_health:
		if _brute_visual != null:
			_brute_visual.play_hurt()
		elif _ordinary_visual != null:
			_ordinary_visual.play_hurt()
		elif _infected_form_visual != null:
			_infected_form_visual.play_hurt()


func _show_slime_hit(direction: Vector2, lethal: bool) -> void:
	var fluids = COMBAT_FLUIDS.for_actor(self)
	if fluids == null:
		return
	var height := 15.6
	if _brute_visual != null:
		height = BRUTE_VISUAL.WORLD_HEIGHT
	elif _ordinary_visual != null:
		height = ORDINARY_VISUAL.ART.STANDING_HEIGHT * ORDINARY_VISUAL.PIXEL_SCALE
	elif _infected_form_visual != null:
		height = _infected_form_visual.body_height()
	fluids.hit(self, COMBAT_FLUIDS.Fluid.SLIME, direction, lethal, height)


func _leave_slime_pool() -> void:
	var fluids = COMBAT_FLUIDS.for_actor(self)
	if fluids != null:
		var pose: Sprite2D = _brute_visual if _brute_visual != null else _ordinary_visual
		if _infected_form_visual != null:
			pose = _infected_form_visual
		fluids.settled(self, COMBAT_FLUIDS.Fluid.SLIME, pose)


func _die() -> void:
	if is_dead:
		return

	is_dead = true
	order_revision += 1
	_clear_temporary_effects()
	if unit_abilities != null:
		unit_abilities.death()
	if is_instance_valid(building_task) and building_task.has_method("remove_dead_monster"):
		building_task.remove_dead_monster(self)
	clearing_building_exit = false
	_tactical_move_order = false
	melee_route.cancel()
	_reset_navigation_progress()
	_cancel_crowd_displacement()
	_last_pounce_target = null
	last_move_reached = false
	nearby_allies.clear()
	barricade_attack_remaining = 0.0
	set_physics_process(false)
	_deferred_order.clear()
	priority_targets.clear()
	_melee_contacts.clear()
	attack_move = null
	_cancel_pounce()
	current_health = 0.0
	is_selected = false
	has_target = false
	has_player_order = false
	follows_horde_order = false
	aggro_reacquire_delay = 0.0
	velocity = Vector2.ZERO
	aggro_candidates.clear()

	attack_cycle.reset_for_life()

	if (
		aggro_target != null
		and is_instance_valid(aggro_target)
		and aggro_target.has_method("leave_encounter")
	):
		aggro_target.call("leave_encounter", self)
	aggro_target = null

	remove_from_group("player_units")
	collision_layer = 0
	collision_mask = 0
	_disable_dead_body.call_deferred()
	$Area2D.collision_layer = 0
	$Area2D.collision_mask = 0
	navigation_agent.navigation_layers = 0
	navigation_agent.velocity = Vector2.ZERO
	navigation_agent.avoidance_enabled = false
	if not _uses_form_sprites(&"building_depth_sort"):
		z_index = 0
	if _brute_visual != null:
		_brute_visual.death_finished.connect(_leave_slime_pool, CONNECT_ONE_SHOT)
		_brute_visual.play_death()
	elif _ordinary_visual != null:
		_ordinary_visual.play_death()
	elif _infected_form_visual != null:
		_infected_form_visual.death_finished.connect(_leave_slime_pool, CONNECT_ONE_SHOT)
		_infected_form_visual.play_death()
	else:
		death_marker_a.show()
		death_marker_b.show()
		_leave_slime_pool.call_deferred()
	queue_redraw()


func _disable_dead_body() -> void:
	# A long simulation step can complete a resurrection before deferred calls run.
	if is_dead:
		$CollisionShape2D.disabled = true
		$AggroArea.monitoring = false
		$AggroArea.monitorable = false


func is_alive() -> bool:
	return not is_dead


func _clear_temporary_effects() -> void:
	_clear_area_effects()
	if hunger_timer != null:
		hunger_timer.stop()
		_expire_hunger()
	for id in racial_timers:
		racial_timers[id].stop()
		_expire_racial_effect(id)
	_regeneration_time = 0.0


func show_resurrection(progress: float) -> void:
	if _ordinary_visual != null:
		_ordinary_visual.show_resurrection(progress)


func restore_life(point: Vector2, room: Node, order: Dictionary, health_fraction: float) -> void:
	if not is_dead or not is_inside_tree() or is_queued_for_deletion() or _living_collision.is_empty():
		return
	global_position = point
	_rest_position = point
	target_position = point
	current_health = max_health * health_fraction
	collision_layer = _living_collision.layer
	collision_mask = _living_collision.mask
	$CollisionShape2D.disabled = false
	$Area2D.collision_layer = _living_collision.selection
	$Area2D.collision_mask = _living_collision.selection_mask
	$AggroArea.monitorable = true
	$AggroArea.monitoring = true
	navigation_agent.navigation_layers = _living_collision.navigation
	navigation_agent.target_position = point
	navigation_agent.avoidance_enabled = _living_collision.avoidance
	z_index = _living_collision.z
	death_marker_a.hide()
	death_marker_b.hide()
	if _ordinary_visual != null:
		_ordinary_visual.resume_living()
	interior_building = null
	if is_instance_valid(room) and room.is_inside_tree() and not room.is_queued_for_deletion():
		room.restore_monster(self)
	is_dead = false
	add_to_group("player_units")
	unit_abilities.living()
	_restored_frame = Engine.get_physics_frames() if Engine.is_in_physics_frame() else -1
	set_physics_process(true)
	_restore_resurrection_order(order)
	queue_redraw()


func can_see_order_target(opponent: Node2D) -> bool:
	return opponent.is_visible_in_tree() and _in_view(opponent) and _has_line_of_sight(opponent)


func capture_resurrection_order() -> Dictionary:
	if clearing_building_exit or is_instance_valid(interior_building):
		return {}
	if not _deferred_order.is_empty():
		var command := _deferred_order.duplicate()
		if command.has("horde"):
			var horde = command.horde.get_ref()
			if horde == null or command.revision != horde.move_revision:
				return {}
		if command.kind == &"attack":
			return {"kind": &"attack", "target": command.targets[0]} if not command.targets.is_empty() else {}
		return command
	if is_instance_valid(building_task):
		return {"kind": &"assault", "building": weakref(building_task)}
	if attack_move != null:
		return {"kind": &"attack_move", "destination": target_position}
	if has_player_order:
		return {"kind": &"move", "destination": target_position, "tactical": _tactical_move_order}
	if not priority_targets.is_empty():
		var target := aggro_target if priority_targets.has(aggro_target) else priority_targets[0]
		if _valid_priority_target(target):
			return {"kind": &"attack", "target": weakref(target)}
	return {}


func _restore_resurrection_order(order: Dictionary) -> void:
	if order.is_empty() or not can_receive_player_orders():
		return
	if order.kind == &"attack":
		var target: Node2D = order.target.get_ref()
		if not _valid_priority_target(target) or not get_parent().combat_residents().has(target):
			return
		if can_see_order_target(target):
			issue_player_attack_order([target])
			return
		if not order.has("last_known") or not order.last_known.is_finite():
			return
		order = {"kind": &"move", "destination": order.last_known, "tactical": false}
	if order.kind == &"assault":
		var building: Node = order.building.get_ref()
		if not is_instance_valid(building) or not get_parent().buildings.has(building):
			return
	order.erase("horde")
	_deferred_order = order
	_apply_deferred_order(true)


func has_unit_action() -> bool:
	return unit_abilities != null and not unit_abilities.active_id.is_empty()


func blocks_unit_motion() -> bool:
	return unit_abilities != null and unit_abilities.blocks_motion()


func blocks_unit_attacks() -> bool:
	return unit_abilities != null and unit_abilities.owns_attacks


func can_start_unit_action() -> bool:
	return (_pounce_elapsed < 0.0 and not clearing_building_exit
		and (not is_instance_valid(building_task) or not building_task.controls_crossing(self)))


func begin_unit_action() -> void:
	if unit_abilities.owns_motion:
		velocity = Vector2.ZERO
		navigation_agent.velocity = Vector2.ZERO
		_cancel_crowd_displacement()
	if unit_abilities.owns_attacks:
		attack_cycle.interrupt()


func end_unit_action() -> void:
	if is_dead or not is_inside_tree() or not can_process() or is_queued_for_deletion():
		return
	if not _deferred_order.is_empty():
		_apply_deferred_order()


func can_receive_player_orders() -> bool:
	return not is_dead and not clearing_building_exit and not is_instance_valid(interior_building)


func is_assaulting_building() -> bool:
	return can_receive_player_orders() and is_instance_valid(building_task)


func engage_close_exterior_resident() -> bool:
	for resident in aggro_candidates:
		if is_instance_valid(resident) and resident.is_alive() and _in_view(resident) and engage_defender(resident):
			return true
	return false


func _defer_order(command: Dictionary, horde: RefCounted = null) -> void:
	if horde != null:
		command.horde = weakref(horde)
		command.revision = horde.move_revision
	_deferred_order = command


func _accept_order() -> bool:
	order_revision += 1
	if has_unit_action():
		return false
	_deferred_order.clear()
	return true


func _apply_deferred_order(restoring := false) -> void:
	var command := _deferred_order
	_deferred_order = {}
	if not can_receive_player_orders():
		return
	var from_horde := command.has("horde")
	if from_horde:
		var horde: RefCounted = command.horde.get_ref()
		if horde == null or horde.move_revision != command.revision:
			return
	match command.kind:
		&"move", &"attack_move":
			var destination: Vector2 = command.destination
			var map := navigation_agent.get_navigation_map()
			if not _valid_order_destination(map, destination):
				if not restoring:
					issue_player_area_hold_order()
				return
			if command.kind == &"move":
				issue_player_area_move_order(destination, command.tactical)
			else:
				issue_attack_move_order(destination)
		&"attack":
			var targets: Array[Node2D] = []
			for reference in command.targets:
				var opponent: Node2D = reference.get_ref()
				if _valid_priority_target(opponent):
					targets.append(opponent)
			if targets.is_empty():
				issue_player_area_hold_order()
				return
			issue_player_attack_order(targets)
		&"assault":
			var building: Node = command.building.get_ref()
			if is_instance_valid(building) and building.is_inside_tree() and not building.is_queued_for_deletion():
				issue_player_building_order(building)
			else:
				issue_player_area_hold_order()
			return
		&"hold":
			issue_player_area_hold_order()
			if command.get("cancel", false):
				aggro_reacquire_delay = 0.0
			return
	if from_horde:
		follows_horde_order = true


func _valid_order_destination(map: RID, destination: Vector2) -> bool:
	if not destination.is_finite() or not map.is_valid() or NavigationServer2D.map_get_iteration_id(map) == 0:
		return false
	var path := NavigationServer2D.map_get_path(map, global_position, destination, true, navigation_agent.navigation_layers)
	return not path.is_empty() and path[-1].distance_to(destination) <= navigation_agent.target_desired_distance


func issue_player_building_order(building: Node) -> void:
	if not can_receive_player_orders() or not is_instance_valid(building):
		return
	if not _accept_order():
		_defer_order({"kind": &"assault", "building": weakref(building)})
		return
	_prepare_for_player_order()
	has_target = false
	has_player_order = false
	navigation_agent.velocity = Vector2.ZERO
	building.order_assault(self)


func issue_player_move_order(destination: Vector2) -> void:
	issue_player_area_move_order(destination)


func issue_player_area_move_order(destination: Vector2, continue_tactical := false, horde: RefCounted = null) -> void:
	if not can_receive_player_orders():
		return

	var tactical := continue_tactical or _tactical_move_order or is_instance_valid(aggro_target) or is_assaulting_building()
	if not _accept_order():
		_defer_order({"kind": &"move", "destination": destination, "tactical": tactical}, horde)
		return
	_prepare_for_player_order()
	_tactical_move_order = tactical
	target_position = destination
	_start_march()


func _start_march() -> void:
	has_player_order = true
	has_target = true
	navigation_agent.target_position = target_position
	queue_redraw()


func issue_attack_move_order(destination: Vector2, horde: RefCounted = null) -> void:
	if not can_receive_player_orders():
		return
	if not _accept_order():
		_defer_order({"kind": &"attack_move", "destination": destination}, horde)
		return
	target_position = destination
	# Redirecting the advance must not restart a swing, a jump or the leash.
	if attack_move != null and is_instance_valid(aggro_target):
		return
	_prepare_for_player_order()
	attack_move = ATTACK_MOVE.new()
	if zombie_form == PROGRESSION.HOUND:
		attack_move.leash = 150.0
		attack_move.pursuit_seconds = 3.5
	attack_move.prefer_groups = is_brute or zombie_form == PROGRESSION.CARRIER
	_start_march()


func issue_player_area_hold_order(horde: RefCounted = null) -> void:
	if not can_receive_player_orders():
		return

	if not _accept_order():
		_defer_order({"kind": &"hold"}, horde)
		return
	_prepare_for_player_order()
	has_target = false
	has_player_order = false
	aggro_reacquire_delay = AGGRO_REACQUIRE_DELAY_SECONDS
	target_position = global_position
	navigation_agent.target_position = global_position
	navigation_agent.velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	queue_redraw()


func cancel_horde_order() -> void:
	if not can_receive_player_orders():
		return
	if has_unit_action():
		if _deferred_order.has("horde") or (_deferred_order.is_empty() and follows_horde_order):
			order_revision += 1
			_defer_order({"kind": &"hold", "cancel": true})
		return
	if not follows_horde_order:
		return
	issue_player_area_hold_order()
	aggro_reacquire_delay = 0.0


func _prepare_for_player_order() -> void:
	attack_move = null
	_cancel_pounce()
	_tactical_move_order = false
	follows_horde_order = false
	melee_route.cancel()
	if is_instance_valid(building_task):
		building_task.cancel_assault(self)
	priority_targets.clear()
	_reset_navigation_progress()
	last_move_reached = false
	_cancel_crowd_displacement()
	_release_attack()
	has_player_order = true
	aggro_reacquire_delay = 0.0


func _reset_navigation_progress() -> void:
	detour_remaining = 0.0
	recovery_attempts = 0
	recovery_target_id = 0
	recovery_window_elapsed = 0.0
	recovery_blocked_seconds = 0.0
	recovery_window_origin = global_position
	progress_position = global_position
	stalled_seconds = 0.0


func _release_attack() -> void:
	if is_instance_valid(aggro_target) and aggro_target.is_encounter_owner(self):
		aggro_target.release_zombie_contact(self, true)

	aggro_target = null
	attack_cycle.interrupt()


func on_encounter_ended(villager: Node, keep_pursuit := false) -> void:
	if aggro_target != villager:
		return

	attack_cycle.interrupt()
	if not keep_pursuit or has_player_order or is_instance_valid(building_task):
		aggro_target = null
	if not has_player_order:
		has_target = false
	velocity = Vector2.ZERO


func _can_reach_melee(defender: Node2D) -> bool:
	return ATTACK_CYCLE.in_reach(self, defender, INFECTION_DISTANCE)


func engage_defender(defender: Node2D) -> bool:
	# A nearby autonomous defender uses the same combat cycle as aggro.
	if is_dead or _pounce_elapsed >= 0.0 or not _can_reach_melee(defender):
		return false
	if (blocks_unit_motion() or blocks_unit_attacks()) and defender.is_encounter_owner(self):
		return true
	if (blocks_unit_motion() or blocks_unit_attacks() or has_player_order
			or (is_instance_valid(aggro_target) and aggro_target != defender)):
		# A defender may hit a withdrawing unit without overriding its order.
		return defender.begin_encounter(zombie_visual.color, self, true)
	if not defender.begin_encounter(zombie_visual.color, self): return false
	aggro_target = defender
	_start_encounter_attack_timer()
	if not has_player_order:
		has_target = false
		velocity = Vector2.ZERO
	return true


func _on_encounter_attack_timer_timeout(opponent: Node = aggro_target) -> void:
	if (is_dead or blocks_unit_attacks() or not is_instance_valid(opponent)
			or opponent != aggro_target or not aggro_target.is_encounter_owner(self)):
		attack_cycle.interrupt()
		return
	if not _can_reach_melee(aggro_target):
		aggro_target.release_zombie_contact(self)
		return

	var villager := aggro_target
	if not villager.has_method("receive_zombie_attack"):
		return
	if is_brute:
		_brute_hit(villager)
	else:
		present_melee_execution(villager.global_position)
		villager.receive_zombie_attack(effective_attack_damage(), effective_infection_chance(), self)


func present_melee_execution(world_point: Vector2) -> void:
	play_attack_visual(world_point)
	if zombie_form.is_empty() and not is_brute and _audio != null and _audio.owns(self):
		_audio.play_attached(&"zombie.ordinary.attack", self, interior_building)


func _brute_hit(primary: Node2D) -> void:
	if not primary.is_alive() or primary.current_health <= 0.0:
		return
	var stats: Dictionary = PROGRESSION.NODES[PROGRESSION.BRUTE]
	var width: float = $CollisionShape2D.shape.size.x
	var center := primary.global_position
	var radius_squared := pow(width * float(stats.radius), 2)
	var splash_targets: Array[Node2D] = []
	for resident in get_parent().combat_residents():
		if not is_instance_valid(resident) or resident == primary or not resident.is_alive():
			continue
		if center.distance_squared_to(resident.global_position) <= radius_squared and _has_line_of_sight(resident, true):
			splash_targets.append(resident)
	play_attack_visual(center)
	primary.receive_knockback(global_position.direction_to(center) * width * stats.knockback)
	var chance := effective_infection_chance()
	var damage := effective_attack_damage()
	primary.receive_zombie_attack(damage, chance, self)
	for resident in splash_targets:
		resident.receive_zombie_attack(damage * stats.splash, chance, self, true)


func _on_aggro_area_body_entered(body: Node2D) -> void:
	if is_dead:
		return
	if not body is PhysicsBody2D:
		return
	var physics_body := body as PhysicsBody2D
	if (physics_body.collision_layer & VILLAGER_COLLISION_LAYER) == 0:
		return
	if not aggro_candidates.has(body):
		aggro_candidates.append(body)


func _on_aggro_area_body_exited(body: Node2D) -> void:
	if is_dead:
		return
	aggro_candidates.erase(body)
	if is_instance_valid(interior_building):
		return
	if body == aggro_target:
		if body.has_method("is_in_collision") and body.call("is_in_collision"):
			return
		aggro_target = null
		has_target = false
		velocity = Vector2.ZERO


func _update_aggro_target(delta: float) -> bool:
	if attack_move != null:
		return _update_attack_move(delta)
	if not priority_targets.is_empty():
		return _update_priority_attack(delta)
	if is_dead or has_player_order:
		return false
	if aggro_reacquire_delay > 0.0:
		aggro_reacquire_delay = maxf(aggro_reacquire_delay - delta, 0.0)
		return false

	if is_instance_valid(aggro_target) and (aggro_target.is_encounter_owner(self) or _in_view(aggro_target)) and _has_line_of_sight(aggro_target) and (
		aggro_target.is_available_for_infection() or aggro_target.is_in_collision()
	):
		return _pursue_aggro_target(delta)

	if aggro_target != null:
		if is_instance_valid(aggro_target) and aggro_target.is_encounter_owner(self):
			aggro_target.leave_encounter(self)
		aggro_target = null
		has_target = false
		velocity = Vector2.ZERO
	var closest_visible_target: Node2D
	var closest_distance_squared := INF
	for candidate in aggro_candidates:
		if not is_instance_valid(candidate) or not _in_view(candidate) or not _has_line_of_sight(candidate):
			continue
		if not candidate.has_method("is_available_for_infection"):
			continue
		var can_join_encounter: bool = (
			candidate.has_method("can_join_encounter")
			and candidate.call("can_join_encounter")
		)
		if not candidate.call("is_available_for_infection") and not can_join_encounter:
			continue

		var distance_squared := global_position.distance_squared_to(candidate.global_position)
		if distance_squared < closest_distance_squared:
			closest_distance_squared = distance_squared
			closest_visible_target = candidate

	if closest_visible_target == null:
		return false

	aggro_target = closest_visible_target
	has_target = false
	return _pursue_aggro_target(delta)


func _update_attack_move(delta: float) -> bool:
	attack_move.tick(delta)
	if attack_move.origin.is_finite():
		var contact: bool = is_instance_valid(aggro_target) and aggro_target.is_encounter_owner(self)
		if attack_move.exhausted(global_position, delta, contact):
			_resume_attack_move()
			return false
		if (is_instance_valid(aggro_target) and attack_move.eligible(self, aggro_target)
				and not attack_move.already_covered(self, aggro_target)):
			return _pursue_aggro_target(delta)
		_release_attack()
	elif not attack_move.ready_to_scan():
		return false

	var enemy := attack_move.choose(self)
	if enemy == null:
		if attack_move.origin.is_finite():
			_resume_attack_move()
		return false
	attack_move.engage(global_position, enemy)
	_reset_navigation_progress()
	has_player_order = false
	has_target = false
	aggro_target = enemy
	return _pursue_aggro_target(delta)


func _resume_attack_move() -> void:
	_release_attack()
	melee_route.cancel()
	attack_move.resume()
	_reset_navigation_progress()
	_start_march()


func _pursue_aggro_target(delta: float, ordered := false) -> bool:
	var target := aggro_target
	if delta > 0.0 and unit_abilities != null and unit_abilities.try_combat_action(target):
		return true
	var distance := global_position.distance_to(target.global_position)
	var obstruction := _barricade_on_approach(target)
	if not obstruction.is_empty():
		if target.is_encounter_owner(self):
			target.leave_encounter(self)
			aggro_target = target
		if delta > 0.0:
			_advance_to_barricade(obstruction, delta)
		return true
	var in_contact: bool = target.is_encounter_owner(self)
	var can_attack := _can_reach_melee(target)
	if in_contact:
		if can_attack:
			has_target = false
			if attack_cycle.is_stopped():
				_start_encounter_attack_timer()
			return _follow_in_contact(target, delta)
		target.release_zombie_contact(self)
		aggro_target = target
	if delta > 0.0 and _try_begin_pounce(target, distance):
		return true
	if can_attack:
		if target.begin_encounter(zombie_visual.color, self):
			has_target = false
			velocity = Vector2.ZERO
			_start_encounter_attack_timer()
			return _follow_in_contact(target, delta)
		if not ordered:
			aggro_target = null
			has_target = false
			return false
	if not has_target or aggro_destination_origin.distance_squared_to(target.global_position) >= 64.0:
		_set_aggro_destination()
	return false


func _follow_in_contact(target: Node2D, delta: float) -> bool:
	navigation_agent.velocity = Vector2.ZERO
	return not is_instance_valid(interior_building) and COMBAT_MOVEMENT.follow(
		self, target, INFECTION_DISTANCE, INFECTION_DISTANCE - VILLAGER_APPROACH_DISTANCE, running_speed(), delta
	)


func _start_encounter_attack_timer() -> void:
	if blocks_unit_attacks():
		return
	if _is_mission_runner() and not is_instance_valid(interior_building):
		_last_pounce_target = aggro_target
		_pounce_closed_gap = true
	melee_route.cancel()
	if detour_remaining > 0.0 and has_player_order:
		navigation_agent.target_position = detour_resume
	detour_remaining = 0.0
	var period := effective_attack_interval()
	var timing := Vector2(0.32, 0.33)
	if is_brute:
		timing = Vector2(0.46, 0.43)
	elif zombie_form == PROGRESSION.HOUND:
		timing = Vector2(0.45, 0.46)
	elif zombie_form == PROGRESSION.CARRIER:
		timing = Vector2(0.51, 0.46)
	attack_cycle.track(aggro_target, period, timing.x, minf(timing.y, period * 0.46))


func _is_mission_runner() -> bool:
	return _infected_form_visual != null and zombie_form == PROGRESSION.HOUND


func _update_pounce_readiness() -> void:
	if not is_instance_valid(_last_pounce_target):
		return
	if global_position.distance_to(_last_pounce_target.global_position) < POUNCE_REARM_DISTANCE:
		_pounce_closed_gap = true
	elif _pounce_closed_gap:
		_last_pounce_target = null


func _try_begin_pounce(target: Node2D, distance: float) -> bool:
	if (
		not _is_mission_runner() or has_unit_action() or target == _last_pounce_target
		or distance <= INFECTION_DISTANCE or distance > POUNCE_RANGE
		or is_instance_valid(interior_building) or not $EncounterAttackTimer.is_stopped()
		or not (target.is_available_for_infection() or target.can_join_encounter())
		or not _has_line_of_sight(target, true)
	):
		return false

	var motion := global_position.direction_to(target.global_position) * (distance - POUNCE_LANDING_DISTANCE)
	if test_move(global_transform, motion):
		return false
	var map := navigation_agent.get_navigation_map()
	if not map.is_valid() or NavigationServer2D.map_get_iteration_id(map) == 0:
		return false
	var samples := ceili(motion.length() / 4.0)
	for index in range(1, samples + 1):
		var point := global_position + motion * (float(index) / samples)
		if NavigationServer2D.map_get_closest_point(map, point).distance_squared_to(point) > 1.0:
			return false

	melee_route.cancel()
	_cancel_crowd_displacement()
	has_target = false
	detour_remaining = 0.0
	velocity = Vector2.ZERO
	navigation_agent.velocity = Vector2.ZERO
	_pounce_origin = global_position
	_pounce_motion = motion
	_pounce_elapsed = 0.0
	_last_pounce_target = target
	_pounce_closed_gap = distance < POUNCE_REARM_DISTANCE
	_infected_form_visual.show_pounce(motion, 0.0, 0.0)
	return true


func _advance_pounce(delta: float) -> void:
	var target := aggro_target
	if not is_instance_valid(target) or not target.is_alive() or is_instance_valid(target.interior_building):
		_cancel_pounce()
		return
	_pounce_elapsed = minf(_pounce_elapsed + delta, POUNCE_CONTACT)
	var flight := clampf(inverse_lerp(POUNCE_TAKEOFF, POUNCE_CONTACT, _pounce_elapsed), 0.0, 1.0)
	var travel := smoothstep(0.0, 1.0, flight)
	var motion := _pounce_origin + _pounce_motion * travel - global_position
	var collision := move_and_collide(motion) if not motion.is_zero_approx() else null
	if collision != null and collision.get_collider() != target:
		_cancel_pounce()
		return
	if collision == null and _pounce_elapsed < POUNCE_CONTACT:
		_infected_form_visual.show_pounce(_pounce_motion, _pounce_elapsed / POUNCE_TAKEOFF, flight)
		queue_redraw()
		return

	_pounce_elapsed = -1.0
	_infected_form_visual.finish_pounce(_pounce_motion)
	queue_redraw()
	if (
		_can_reach_melee(target)
		and target.begin_encounter(zombie_visual.color, self)
		and not is_dead and aggro_target == target and target.is_encounter_owner(self)
	):
		attack_cycle.spend(effective_attack_interval(), 0.36)
		_start_encounter_attack_timer()
		target.receive_zombie_attack(effective_attack_damage(), effective_infection_chance(), self)


func _cancel_pounce() -> void:
	if _pounce_elapsed >= 0.0:
		_pounce_elapsed = -1.0
		_infected_form_visual.cancel_pounce()
		queue_redraw()


func _set_aggro_destination() -> void:
	if aggro_target == null or not is_instance_valid(aggro_target):
		return
	if recovery_target_id != aggro_target.get_instance_id():
		recovery_target_id = aggro_target.get_instance_id()
		recovery_attempts = 0
		detour_remaining = 0.0
	if detour_remaining > 0.0: return

	_cancel_crowd_displacement()
	aggro_destination_origin = aggro_target.global_position
	if _uses_local_melee_route():
		has_target = false
		return
	var direction_to_zombie := aggro_target.global_position.direction_to(global_position)
	navigation_agent.target_position = _combat_approach(direction_to_zombie)
	has_target = true


func _uses_local_melee_route() -> bool:
	return (
		not has_player_order
		and melee_route.applies(self, aggro_target, INFECTION_DISTANCE)
		and not aggro_target.is_encounter_owner(self)
	)


func _combat_approach(direction: Vector2) -> Vector2:
	var center := aggro_target.global_position
	var fallback := center + direction * VILLAGER_APPROACH_DISTANCE
	var reserved: Array[Vector2] = []
	for ally in _nearby_allies():
		if ally.aggro_target == aggro_target:
			var point: Vector2 = ally.navigation_agent.target_position if ally.has_target else ally.global_position
			reserved.append(point)
	if reserved.is_empty():
		return fallback
	var best := fallback
	var distance := INF
	for angle in [0.0, -PI / 4, PI / 4, -PI / 2, PI / 2, -3 * PI / 4, 3 * PI / 4, PI]:
		var point := center + direction.rotated(angle) * (INFECTION_DISTANCE - 1.0)
		var cost := global_position.distance_squared_to(point)
		if cost >= distance or reserved.any(func(other):
			return absf(point.x - other.x) < 14.0 and absf(point.y - other.y) < 22.0):
			continue
		var ray := PhysicsRayQueryParameters2D.create(point, center, 1)
		if _can_yield_to(point) and get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			best = point
			distance = cost
	return best


func _in_view(target: Node2D) -> bool:
	return unit_vision == null or unit_vision.contains(target.global_position)


func _has_line_of_sight(target: Node2D, for_melee := false) -> bool:
	if interior_building != target.get("interior_building"):
		return false
	var mask := 1 | BARRICADE.MONSTER_OBSTACLE if for_melee else 1
	return _trace_to(target, mask).is_empty()


func _trace_to(target: Node2D, mask: int) -> Dictionary:
	var query := PhysicsRayQueryParameters2D.create(global_position, target.global_position, mask)
	return get_world_2d().direct_space_state.intersect_ray(query)


func _barricade_on_approach(target: Node2D) -> Dictionary:
	if is_instance_valid(interior_building) or is_instance_valid(target.interior_building):
		return {}
	var hit := _trace_to(target, 1 | BARRICADE.MONSTER_OBSTACLE)
	return hit if hit.get("collider") is BARRICADE else {}


func _advance_to_barricade(hit: Dictionary, delta: float) -> void:
	if melee_route.last_update >= 0:
		melee_route.cancel()
	_cancel_crowd_displacement()
	has_target = false
	detour_remaining = 0.0
	navigation_agent.velocity = Vector2.ZERO
	var point: Vector2 = hit.position
	var offset := point - global_position
	if offset.length_squared() <= BARRICADE_REACH * BARRICADE_REACH:
		velocity = Vector2.ZERO
		_attack_barricade(hit.collider)
	else:
		velocity = (offset / delta).limit_length(combat_movement_speed())
		move_and_slide()
		hit_blocking_barricade()


func set_melee_contact(resident: Node2D, active: bool) -> void:
	if regeneration_rate <= 0.0:
		return
	if active:
		_melee_contacts.append(resident)
		_regeneration_time = 0.0
	else:
		_melee_contacts.erase(resident)


func _update_regeneration(delta: float) -> void:
	# Односторонний контакт может существовать без собственной цели зомби.
	while not _melee_contacts.is_empty() and not is_instance_valid(_melee_contacts.back()):
		_melee_contacts.pop_back()
	if (global_position != _rest_position or not _melee_contacts.is_empty()
			or is_instance_valid(aggro_target) or not attack_cycle.is_stopped()
			or _pounce_elapsed >= 0.0 or (is_instance_valid(building_task) and building_task.blocks_regeneration(self))):
		_rest_position = global_position
		_regeneration_time = 0.0
		return
	_regeneration_time += delta
	# Сохраняем дробный остаток и начисляем только полные секунды после задержки.
	var seconds := floorf(_regeneration_time - REGENERATION.delay + 0.0000001)
	if seconds < 1.0:
		return
	_regeneration_time -= seconds
	current_health = minf(max_health * REGENERATION.cap, current_health + seconds * max_health * regeneration_rate)
	queue_redraw()


func _exit_tree() -> void:
	_deferred_order.clear()
	if unit_abilities != null:
		unit_abilities.shutdown()
		unit_abilities = null
	_clear_area_effects()


func _clear_area_effects() -> void:
	if decay_remaining > 0.0:
		_expire_racial_effect(PROGRESSION.DECAY)
	if fury_remaining > 0.0:
		_expire_racial_effect(PROGRESSION.FURY)


func _advance_fury(delta: float) -> void:
	var elapsed := minf(delta, fury_remaining)
	var cost: float = max_health * FURY.health_per_second * elapsed
	# Прямая потеря HP сбрасывает отдых через setter и не запускает реакцию на удар.
	if current_health <= cost or is_equal_approx(current_health, cost):
		_die()
		return
	current_health -= cost
	fury_remaining -= elapsed
	if fury_remaining <= 0.0000001:
		_expire_racial_effect(PROGRESSION.FURY)
	else:
		queue_redraw()


func _physics_process(delta: float) -> void:
	if is_dead or (Engine.is_in_physics_frame() and _restored_frame == Engine.get_physics_frames()):
		return
	if unit_abilities != null:
		if _deferred_order.get("kind") == &"attack" and not _deferred_order.targets.is_empty():
			unit_abilities.observe_player_target(_deferred_order.targets[0].get_ref())
		elif _deferred_order.is_empty() and not priority_targets.is_empty():
			unit_abilities.observe_player_target(aggro_target)
	if decay_remaining > 0.0:
		decay_remaining -= delta
		if decay_remaining <= 0.000001:
			_expire_racial_effect(PROGRESSION.DECAY)
	barricade_attack_remaining = maxf(barricade_attack_remaining - delta, 0.0)
	var rest_delta := delta
	if fury_remaining > 0.0:
		if is_queued_for_deletion():
			return
		rest_delta = maxf(0.0, delta - fury_remaining)
		_advance_fury(delta)
	if regeneration_rate > 0.0 and not is_dead and current_health > 0.0 and current_health < max_health * REGENERATION.cap:
		_update_regeneration(rest_delta)
	if is_dead:
		return
	if unit_abilities != null:
		if not has_unit_action() and not _deferred_order.is_empty():
			_apply_deferred_order()
		unit_abilities.update(delta)
		if is_dead or blocks_unit_motion():
			return
	if is_instance_valid(building_task):
		if unit_abilities != null and is_instance_valid(aggro_target) and aggro_target.is_encounter_owner(self):
			unit_abilities.try_combat_action(aggro_target)
		return
	if _pounce_elapsed >= 0.0:
		_advance_pounce(delta)
		return
	_update_pounce_readiness()
	if detour_remaining > 0.0:
		detour_remaining = maxf(detour_remaining - delta, 0.0)
		if detour_remaining == 0.0 or global_position.distance_to(detour_point) <= navigation_agent.target_desired_distance:
			detour_remaining = 0.0
			navigation_agent.target_position = detour_resume
			progress_position = global_position
			stalled_seconds = 0.0

	if has_target:
		recovery_window_elapsed += delta
		if recovery_window_elapsed >= navigation_progress_window:
			if global_position.distance_to(recovery_window_origin) < navigation_min_progress:
				recovery_blocked_seconds += recovery_window_elapsed
			else: recovery_blocked_seconds = 0.0
			recovery_window_elapsed = 0.0
			recovery_window_origin = global_position
		if global_position.distance_squared_to(progress_position) >= 4.0:
			progress_position = global_position
			stalled_seconds = 0.0
		else:
			stalled_seconds += delta
		if stalled_seconds >= MOVEMENT_STALL_TIMEOUT or recovery_blocked_seconds >= MOVEMENT_STALL_TIMEOUT:
			if _try_navigation_detour():
				stalled_seconds = 0.0
			else:
				_finish_movement_target()
				_cancel_crowd_displacement()
				if not has_player_order:
					aggro_target = null
					aggro_reacquire_delay = AGGRO_REACQUIRE_DELAY_SECONDS
			stalled_seconds = 0.0
			recovery_blocked_seconds = 0.0
			return
	else:
		recovery_window_elapsed = 0.0
		recovery_blocked_seconds = 0.0
		recovery_window_origin = global_position
	if _update_aggro_target(delta):
		return
	if _uses_local_melee_route():
		_cancel_crowd_displacement()
		has_target = false
		detour_remaining = 0.0
		stalled_seconds = 0.0
		var origin := attack_move.origin if attack_move != null else Vector2.INF
		var leash := attack_move.leash if attack_move != null else INF
		if melee_route.update(self, aggro_target, INFECTION_DISTANCE, origin, leash) and melee_route.path.size() != 1:
			_try_other_melee_target()
			if blocks_unit_motion():
				return
			if aggro_target.is_encounter_owner(self):
				navigation_agent.velocity = Vector2.ZERO
				return
			if attack_move != null and melee_route.path.is_empty():
				_resume_attack_move()
				return
		melee_route.move(self, navigation_agent, _combat_navigation_speed(), delta)
		return
	if melee_route.last_update >= 0:
		melee_route.cancel()
	if aggro_target != null:
		_cancel_crowd_displacement()
	elif crowd_is_displaced and not has_target and not has_player_order:
		if _crowd_pusher_is_nearby():
			crowd_return_delay_remaining = maxf(crowd_return_delay, 0.0)
		elif crowd_return_delay_remaining > 0.0:
			crowd_return_delay_remaining = maxf(crowd_return_delay_remaining - delta, 0.0)
		else:
			crowd_is_returning = true
			navigation_agent.target_desired_distance = 1.0
			has_target = true
			navigation_agent.target_position = crowd_rest_position

	if not has_target:
		navigation_agent.velocity = Vector2.ZERO
		velocity = Vector2.ZERO
		return

	if NavigationServer2D.map_get_iteration_id(
		navigation_agent.get_navigation_map()
	) == 0:
		navigation_agent.velocity = Vector2.ZERO
		velocity = Vector2.ZERO
		return

	var next_path_position := navigation_agent.get_next_path_position()
	if navigation_agent.is_navigation_finished():
		_finish_movement_target()
		return

	var desired_direction := global_position.direction_to(next_path_position)
	if has_player_order:
		nearby_allies = _nearby_allies()
	_push_blocking_idle_zombies(desired_direction)
	if has_player_order and _is_waiting_for_crowd_to_yield(desired_direction):
		navigation_agent.velocity = Vector2.ZERO
		velocity = Vector2.ZERO
		return

	var desired_speed := _combat_navigation_speed() if _uses_combat_navigation_speed() else movement_speed()
	if crowd_is_displaced:
		desired_speed = minf(
			desired_speed,
			crowd_return_speed if crowd_is_returning else crowd_push_speed
		)
	navigation_agent.velocity = desired_direction * desired_speed
	queue_redraw()


func _uses_combat_navigation_speed() -> bool:
	return (combat_speed_factor != 1.0 or run_speed_factor != 1.0) \
		and (_tactical_move_order or clearing_building_exit or is_instance_valid(aggro_target))


func _chases_moving_target() -> bool:
	return is_instance_valid(aggro_target) and aggro_target.velocity.length_squared() >= 1.0


func _combat_navigation_speed() -> float:
	return running_speed() if _tactical_move_order or _chases_moving_target() else combat_movement_speed()


func _try_navigation_detour() -> bool:
	# RVO can stop symmetrically in front of an idle body. Select a real,
	# reachable side waypoint, then resume the same order/visible target.
	if detour_remaining > 0.0 or move_speed <= 0.0 or recovery_attempts >= maxi(navigation_recovery_limit, 0): return false
	var original: Vector2 = navigation_agent.target_position
	var direction := global_position.direction_to(original)
	if direction.is_zero_approx(): return false
	var best := Vector2.INF
	var best_cost := INF
	for angle in [PI / 2, -PI / 2, PI / 3, -PI / 3, PI * 2 / 3, -PI * 2 / 3]:
		var point := global_position + direction.rotated(angle) * navigation_recovery_distance
		if not _can_yield_to(point): continue
		var cost := point.distance_to(original)
		if cost < best_cost:
			best = point
			best_cost = cost
	if not best.is_finite(): return false
	detour_point = best
	detour_resume = original
	detour_remaining = navigation_recovery_seconds
	navigation_agent.target_position = best
	progress_position = global_position
	recovery_window_origin = global_position
	recovery_window_elapsed = 0.0
	recovery_blocked_seconds = 0.0
	navigation_recoveries += 1
	recovery_attempts += 1
	return true


func _nearby_allies(min_radius := 0.0) -> Array[Node2D]:
	var shape := CircleShape2D.new()
	shape.radius = maxf(min_radius, maxf(navigation_agent.neighbor_distance, crowd_push_distance + navigation_agent.radius + 20.0) + 32.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = 2
	query.exclude = [get_rid()]
	var allies: Array[Node2D] = []
	for hit in get_world_2d().direct_space_state.intersect_shape(query, 128):
		if hit.collider.is_in_group("player_units") and hit.collider.interior_building == interior_building:
			allies.append(hit.collider)
	return allies


func _can_yield_to(destination: Vector2) -> bool:
	var map := navigation_agent.get_navigation_map()
	if NavigationServer2D.map_get_iteration_id(map) == 0:
		return false
	var path := NavigationServer2D.map_get_path(map, global_position, destination, true, navigation_agent.navigation_layers)
	if path.is_empty() or path[-1].distance_to(destination) > 2.0:
		return false
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = $CollisionShape2D.shape
	query.transform = Transform2D(0.0, destination)
	query.collision_mask = 11 | BARRICADE.MONSTER_OBSTACLE
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _push_blocking_idle_zombies(direction: Vector2) -> void:
	if not has_player_order:
		return

	for unit in nearby_allies:
		if unit == self or not unit.has_method("_receive_crowd_push"):
			continue

		var offset: Vector2 = unit.global_position - global_position
		var forward_distance := offset.dot(direction)
		var lateral_distance := absf(offset.cross(direction))
		var push_trigger_distance := maxf(
			crowd_push_distance + navigation_agent.radius + 20.0,
			navigation_agent.neighbor_distance
		)
		if (
			forward_distance > 0.0
			and forward_distance <= push_trigger_distance
			and lateral_distance <= 20.0
		):
			unit.call("_receive_crowd_push", direction, global_position, self)


func _is_waiting_for_crowd_to_yield(direction: Vector2) -> bool:
	var push_trigger_distance := maxf(
		crowd_push_distance + navigation_agent.radius + 20.0,
		navigation_agent.neighbor_distance
	)
	for unit in nearby_allies:
		if unit == self or not unit.crowd_is_displaced:
			continue

		var offset: Vector2 = unit.global_position - global_position
		var forward_distance := offset.dot(direction)
		var lateral_distance := absf(offset.cross(direction))
		if (
			forward_distance > -20.0
			and forward_distance <= push_trigger_distance
			and lateral_distance < CROWD_PUSH_CLEARANCE - 8.0
		):
			return true
	return false


func _on_navigation_agent_velocity_computed(safe_velocity: Vector2) -> void:
	if is_instance_valid(building_task) or _pounce_elapsed >= 0.0 or blocks_unit_motion():
		return
	if not is_dead and melee_route.last_update == Engine.get_physics_frames():
		return
	if is_dead or not has_target:
		velocity = Vector2.ZERO
		return

	if _uses_combat_navigation_speed():
		safe_velocity = safe_velocity.limit_length(_combat_navigation_speed())
	velocity = safe_velocity
	move_and_slide()
	hit_blocking_barricade()
	_push_crowd_zombies_from_collisions()
	if navigation_agent.is_navigation_finished():
		_finish_movement_target()


func hit_blocking_barricade() -> void:
	for i in get_slide_collision_count():
		var obstacle := get_slide_collision(i).get_collider()
		if obstacle is BARRICADE:
			_attack_barricade(obstacle)
			return


func _attack_barricade(section: StaticBody2D) -> void:
	if blocks_unit_attacks():
		return
	stalled_seconds = 0.0
	recovery_blocked_seconds = 0.0
	if barricade_attack_remaining <= 0.0:
		barricade_attack_remaining = effective_attack_interval()
		present_melee_execution(section.global_position)
		section.take_damage(entrance_damage())


func _push_crowd_zombies_from_collisions() -> void:
	if not has_player_order:
		return

	for collision_index in range(get_slide_collision_count()):
		var collision := get_slide_collision(collision_index)
		var other := collision.get_collider() as Node
		if (
			other == null
			or not other.is_in_group("player_units")
			or not other.has_method("_receive_crowd_push")
		):
			continue

		other.call("_receive_crowd_push", -collision.get_normal(), global_position, self)


func _receive_crowd_push(
	direction: Vector2, pusher_position: Vector2, pusher: Node2D
) -> void:
	if (
		is_dead
		or blocks_unit_motion()
		or is_instance_valid(building_task)
		or has_player_order
		or aggro_target != null
		or has_target and not crowd_is_displaced
		or not get_node("EncounterAttackTimer").is_stopped()
		or crowd_is_displaced
	):
		return

	var movement_direction := direction.normalized()
	if movement_direction.is_zero_approx():
		return
	var side_direction := movement_direction.orthogonal()
	var side_offset := (global_position - pusher_position).dot(side_direction)
	var side_sign := signf(side_offset)
	if is_zero_approx(side_sign):
		side_sign = 1.0 if get_instance_id() % 2 == 0 else -1.0
	var push_direction := side_direction * side_sign
	var push_distance := maxf(
		crowd_push_distance,
		CROWD_PUSH_CLEARANCE - absf(side_offset)
	)

	var destination := global_position + push_direction * maxf(push_distance, 1.0)
	if not _can_yield_to(destination):
		destination = global_position - push_direction * (CROWD_PUSH_CLEARANCE + absf(side_offset))
		if not _can_yield_to(destination):
			return
	progress_position = global_position
	stalled_seconds = 0.0
	if not crowd_is_displaced:
		crowd_rest_position = global_position
	crowd_is_displaced = true
	crowd_is_returning = false
	crowd_return_delay_remaining = 0.0
	crowd_pusher = pusher
	navigation_agent.radius = 0.0
	has_target = true
	navigation_agent.target_position = destination


func _crowd_pusher_is_nearby() -> bool:
	return (
		crowd_pusher != null
		and is_instance_valid(crowd_pusher)
		and not crowd_pusher.is_dead
		and crowd_pusher.has_player_order
		and crowd_pusher.global_position.distance_to(crowd_rest_position)
		<= crowd_push_distance + CROWD_PUSH_CLEARANCE
	)


func _cancel_crowd_displacement() -> void:
	crowd_is_displaced = false
	crowd_is_returning = false
	crowd_return_delay_remaining = 0.0
	crowd_pusher = null
	navigation_agent.radius = crowd_default_navigation_radius
	navigation_agent.target_desired_distance = crowd_default_target_desired_distance


func _finish_movement_target() -> void:
	var notify_order := has_player_order
	var tactical := _tactical_move_order
	_tactical_move_order = false
	if has_player_order:
		last_move_reached = global_position.distance_to(target_position) <= navigation_agent.target_desired_distance
	has_target = false
	navigation_agent.velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	if crowd_is_displaced:
		if crowd_is_returning:
			_cancel_crowd_displacement()
		else:
			crowd_return_delay_remaining = maxf(crowd_return_delay, 0.0)
	if aggro_target == null and has_player_order:
		attack_move = null
		has_player_order = false
		var retry_horde_move := follows_horde_order and not last_move_reached and _deferred_order.is_empty()
		follows_horde_order = false
		aggro_reacquire_delay = AGGRO_REACQUIRE_DELAY_SECONDS
		if retry_horde_move:
			horde_move_failed.emit(tactical)
	queue_redraw()
	if notify_order:
		move_order_finished.emit(last_move_reached)



func issue_player_attack_order(targets: Array[Node2D], first: int = 0, horde: RefCounted = null) -> void:
	if not can_receive_player_orders(): return
	if unit_abilities != null and not targets.is_empty():
		unit_abilities.observe_player_target(targets[first % targets.size()])
	if not _accept_order():
		var references: Array[WeakRef] = []
		for i in targets.size():
			var opponent := targets[(i + first) % targets.size()]
			if is_instance_valid(opponent):
				references.append(weakref(opponent))
		_defer_order({"kind": &"attack", "targets": references}, horde)
		return
	# Reissuing an area attack can reorder the list without changing the combatant.
	var continuing: bool = (
		not has_player_order and not is_instance_valid(building_task)
		and is_instance_valid(aggro_target) and targets.has(aggro_target)
		and (_pounce_elapsed >= 0.0 or aggro_target.is_encounter_owner(self)
			or melee_route.target == aggro_target)
	)
	if continuing:
		attack_move = null
		priority_targets.clear()
	else:
		_prepare_for_player_order()
	has_player_order = false
	for i in range(targets.size()): priority_targets.append(targets[(i + first) % targets.size()])
	if _pounce_elapsed < 0.0:
		_update_priority_attack()

func _valid_priority_target(opponent: Node2D) -> bool:
	return (is_instance_valid(opponent) and not opponent.is_queued_for_deletion()
		and opponent.is_inside_tree() and opponent.is_alive() and not is_instance_valid(opponent.interior_building))


func _update_priority_attack(delta := 0.0) -> bool:
	priority_targets = priority_targets.filter(_valid_priority_target)
	if priority_targets.is_empty():
		follows_horde_order = false
		if is_instance_valid(aggro_target): aggro_target.leave_encounter(self)
		aggro_target = null
		has_target = false
		aggro_reacquire_delay = AGGRO_REACQUIRE_DELAY_SECONDS
		return false
	var target := priority_targets[0]
	if is_instance_valid(aggro_target) and priority_targets.has(aggro_target):
		target = aggro_target
	if aggro_target != target:
		if is_instance_valid(aggro_target): aggro_target.leave_encounter(self)
		aggro_target = target
		has_target = false
	return _pursue_aggro_target(delta, true)


func _try_other_melee_target() -> void:
	if attack_move != null:
		var alternative := attack_move.choose(self)
		if alternative != null and _try_melee_approach(alternative, attack_move.origin, attack_move.leash):
			attack_move.engage(global_position, alternative)
		return
	var nearby: Array[Node2D] = []
	var candidates := priority_targets if not priority_targets.is_empty() else aggro_candidates
	var reach := LOCAL_MELEE_ROUTE.LOCAL_DISTANCE
	for candidate in candidates:
		if not is_instance_valid(candidate) or candidate.is_queued_for_deletion() or candidate == aggro_target:
			continue
		if priority_targets.is_empty() and not _in_view(candidate):
			continue
		var distance := global_position.distance_squared_to(candidate.global_position)
		if distance > reach * reach or (nearby.size() == 3 and distance >= global_position.distance_squared_to(nearby.back().global_position)):
			continue
		if not (candidate.is_available_for_infection() or candidate.can_join_encounter()) or not _has_line_of_sight(candidate, true):
			continue
		var index := nearby.size()
		while index > 0 and distance < global_position.distance_squared_to(nearby[index - 1].global_position):
			index -= 1
		nearby.insert(index, candidate)
		if nearby.size() > 3:
			nearby.pop_back()
	for candidate in nearby:
		if _try_melee_approach(candidate):
			return


func _try_melee_approach(candidate: Node2D, origin := Vector2.INF, leash := INF) -> bool:
	if global_position.distance_squared_to(candidate.global_position) <= INFECTION_DISTANCE * INFECTION_DISTANCE:
		if not _can_reach_melee(candidate) or not candidate.begin_encounter(zombie_visual.color, self):
			return false
		aggro_target = candidate
		if unit_abilities != null and unit_abilities.try_combat_action(candidate):
			return true
		_start_encounter_attack_timer()
		return true
	if not melee_route.try_target(self, candidate, INFECTION_DISTANCE, origin, leash):
		return false
	aggro_target = candidate
	return true
