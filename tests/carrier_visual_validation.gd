extends SceneTree

const MISSION = preload("res://scenes/village_simulation_map.tscn")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const VISUAL = preload("res://scripts/infected_form_visual.gd")
const CLIPS := [
	VISUAL.Clip.BREATH, VISUAL.Clip.GLANCE, VISUAL.Clip.WALK, VISUAL.Clip.RUN,
	VISUAL.Clip.SWIPE, VISUAL.Clip.GRAB, VISUAL.Clip.SPECIAL, VISUAL.Clip.HURT,
	VISUAL.Clip.FALL_FORWARD, VISUAL.Clip.FALL_BACK,
]

var _failures := 0
var _frames_checked := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var mission := MISSION.instantiate()
	mission.set_meta("developer_mode", true)
	root.add_child(mission)
	for tick in 6:
		await physics_frame
	if not mission.developer_place(PROGRESSION.CARRIER, Vector2(350, 1000)):
		push_error("Mission 1 could not place a Carrier")
		quit(1)
		return
	var carrier: CharacterBody2D = mission._owned_zombies().back()
	var visual := carrier.get_node_or_null("InfectedFormVisual") as VISUAL
	if visual == null or carrier.get_roster_portrait() == null:
		push_error("Mission 1 did not load the Carrier's sprite and portrait")
		quit(1)
		return

	var atlases: Array[Image] = []
	for texture in VISUAL.CARRIER_VIEWS:
		atlases.append(texture.get_image())
	for direction in 16:
		visual._direction = direction
		visual._idle_elapsed = 0.0
		visual._show(visual._turn_atlas, direction)
		_check_frame(visual, atlases[0], "turn %d" % direction)

	for sector in VISUAL.CARRIER_VIEWS.size():
		var angle := (sector * 4 + 2) * VISUAL.TURN_STEP
		visual._face(Vector2.from_angle(PI / 2.0 - angle))
		for clip in CLIPS:
			var frames: Vector2i = VISUAL.CLIPS[clip]
			var unique := {}
			for frame in frames.y:
				visual._show_clip(clip, frame)
				var label := "sector %d, clip %d, frame %d" % [sector, clip, frame]
				_check(visual.texture == VISUAL.CARRIER_VIEWS[sector] and not visual.flip_h, label)
				unique[_check_frame(visual, atlases[sector], label)] = true
			if clip in [VISUAL.Clip.WALK, VISUAL.Clip.RUN]:
				_check(unique.size() == frames.y and frames.y == 16, "16 distinct gait phases, sector %d" % sector)
		for attack in [VISUAL.Clip.SWIPE, VISUAL.Clip.GRAB, VISUAL.Clip.SPECIAL]:
			visual._next_attack = attack
			visual.play_attack(Vector2.from_angle(PI / 2.0 - angle), 1.5)
			var cell := Vector2i(visual.region_rect.position) / VISUAL.CELL
			var expected: int = VISUAL.CLIPS[attack].x + VISUAL.CONTACT_FRAME
			_check(cell.y * VISUAL.COLUMNS + cell.x == expected and VISUAL.CONTACT_FRAME == 4,
				"Attack contact uses phase five, sector %d, clip %d" % [sector, attack])
	_check(_frames_checked == 392, "All Carrier frame slots checked")
	print("Carrier visual validation: %d frames, %d failures" % [_frames_checked, _failures])
	quit(0 if _failures == 0 else 1)


func _check_frame(visual: VISUAL, image: Image, label: String) -> int:
	var cell := image.get_region(Rect2i(visual.region_rect))
	var bounds := cell.get_used_rect()
	var safe := Rect2i(Vector2i.ONE, VISUAL.CELL - Vector2i(2, 2))
	_check(bounds.size.x > 16 and bounds.size.y > 16 and safe.encloses(bounds),
		"Complete sprite within transparent cell borders: " + label)
	var world_top := visual.position.y + (bounds.position.y - 92) * visual.scale.y
	_check(world_top > visual.health_bar_y(), "Sprite clears health bar: " + label)
	_frames_checked += 1
	return hash(cell.get_data())


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error(label)
