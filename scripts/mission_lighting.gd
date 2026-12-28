extends Node
## Bind only visible artwork in the configured mission, after facade depth sorting.

const LIGHT := preload("res://scripts/local_firelight.gd")
# Ember positions in the twelve painted cutaway textures.
const HEARTHS := [
	Vector2(757, 200), Vector2(351, 223), Vector2(633, 225), Vector2(523, 317),
	Vector2(860, 247), Vector2(379, 254), Vector2(805, 298), Vector2(353, 229),
	Vector2(905, 404), Vector2(783, 225), Vector2(825, 300), Vector2(528, 314),
]

var lamps: Array[LIGHT] = []
var torches: Dictionary[Node2D, LIGHT] = {}
var _falloff := LIGHT.make_falloff()
var _additive := CanvasItemMaterial.new()
var _hearth: LIGHT
var _chapel: ChurchCutaway


func install(mission: Node2D) -> void:
	_additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var buildings := mission.get_node("NavigationRegion2D/Buildings")
	for glow: Polygon2D in buildings.find_children("LanternGlow", "Polygon2D", true, false):
		_attach(glow, Vector2.ZERO, 59, 0.21, 0.23, 5.0).core = glow
	var forge := buildings.get_node("Workshops/Blacksmith").find_child("ForgeEmbers", true, false)
	_attach(forge, Vector2(860, 835), 84, 0.26, 0.17, 3.6).core = forge
	var tavern := buildings.get_node("Public/Tavern")
	var front := tavern.find_child("Exterior", true, false)
	for pane in [Vector2(347, 377), Vector2(793, 377), Vector2(530, 669), Vector2(690, 669)]:
		_attach(front, pane, 39, 0.19, 0.17, 3.2).accent(Vector2(14, 11), 0.37)
	_attach(tavern.find_child("EastWing", true, false), Vector2(976, 983), 42, 0.19, 0.17, 3.2).accent(Vector2(15, 12), 0.37)
	for lamp: Sprite2D in mission.get_node("VillageLifeProps").find_children("*Lantern*", "Sprite2D", false, false):
		var glass := Vector2(0.205, 0.39)
		if lamp.flip_h:
			glass.x = 1.0 - glass.x
		var frame := lamp.get_rect()
		_attach(lamp, frame.position + glass * frame.size, 61, 0.32, 0.23, 5.0).accent(Vector2(7, 9), 0.45, 12)
	for building: InteractiveBuilding in mission.buildings:
		var layout := building.layout
		if layout.church_cutaway != null:
			_chapel = layout.church_cutaway
			_hearth = _attach(_chapel, ChurchCutaway.FIRE, 63, 0.22)
			_hearth.phase = 0.0
			for candle in [Vector2(-83, -164), Vector2(-55, -164)]:
				_attach(_chapel, candle, 41, 0.24, 0.25, 6.2).accent(Vector2(4, 7), 0.55)
		var art := layout._painted_cutaway as Sprite2D
		if art != null and art.texture.resource_path.get_file().begins_with("cottage_"):
			var index := art.texture.resource_path.get_file().get_slice("_", 1).to_int() - 1
			var stove := _attach(art, art.get_rect().position + HEARTHS[index], 47, 0.28, 0.24, 4.2)
			stove.tint = Color("ff792b")
			stove.accent(Vector2(12, 5), 0.56, 18)
	var fire := mission.get_node("LastStand").beacon_fire as AnimatedSprite2D
	if fire != null:
		_attach(fire, Vector2(0, -12), 109, 0.26, 0.16, 5.3)
	for actor in mission.villagers:
		_observe(actor)
	mission.child_entered_tree.connect(_observe)


func _attach(source: Node2D, point: Vector2, radius: float, intensity: float,
		flicker := 0.12, speed := 5.0) -> LIGHT:
	var lamp := LIGHT.new()
	lamp.texture = _falloff
	lamp.material = _additive
	lamp.z_as_relative = false
	lamp.z_index = 3
	lamp.radius = radius
	lamp.intensity = intensity
	lamp.flicker = flicker
	lamp.speed = speed
	lamp.position = point
	source.add_child(lamp)
	lamp.phase = fposmod(lamp.global_position.dot(Vector2(0.84, 0.33)), 32.0)
	lamps.append(lamp)
	return lamp


func _observe(actor: Node) -> void:
	if actor.has_signal("civilian_torch_visibility_changed"):
		actor.civilian_torch_visibility_changed.connect(_torch.bind(actor))
		if actor._civilian_visual != null and actor._civilian_visual._torch_visible:
			_torch(true, actor)


func _torch(active: bool, actor: Node2D) -> void:
	if not active:
		if torches.has(actor):
			var old := torches[actor]
			torches.erase(actor)
			lamps.erase(old)
			old.hide()
			old.queue_free()
		return
	if torches.has(actor):
		return
	var lamp := _attach(actor, Vector2.ZERO, 68, 0.21, 0.18, 6.0)
	lamp.follow = actor.civilian_torch_world_point
	lamp.global_position = actor.civilian_torch_world_point()
	lamp.hide()
	torches[actor] = lamp
	var remove := _torch.bind(false, actor)
	if not actor.tree_exiting.is_connected(remove):
		actor.tree_exiting.connect(remove, CONNECT_ONE_SHOT)


func advance(clock: float, darkness: float) -> void:
	if is_instance_valid(_hearth):
		_hearth.activation = _chapel._embers
	for index in range(lamps.size() - 1, -1, -1):
		var lamp := lamps[index]
		if not is_instance_valid(lamp):
			lamps.remove_at(index)
			continue
		var neighbours := 0.0
		if lamp.follow.is_valid():
			var owner_actor := lamp.get_parent() as Node2D
			lamp.activation = owner_actor._civilian_visual._equipment.self_modulate.a if owner_actor.is_alive() else 0.0
			for actor in torches:
				if actor != owner_actor:
					neighbours += 1.0 - smoothstep(0.0, lamp.radius, actor.global_position.distance_to(owner_actor.global_position))
		var time := _chapel._ember_time if lamp == _hearth else clock
		lamp.illuminate(time, darkness, 1.0 / (1.0 + neighbours * 0.76))
