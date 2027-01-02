extends "res://tests/civilian_armament_validation.gd"
## Short deterministic checks of the mission's presentation and real equipment signals.

const LIGHT := preload("res://scripts/local_firelight.gd")
const ATMOSPHERE := preload("res://scripts/mission_atmosphere.gd")
const LIFE := preload("res://scripts/mission_wildlife.gd")
const REGISTRY := preload("res://scripts/audio/audio_registry.gd")

var atmosphere: ATMOSPHERE
var life: LIFE


func _lighting() -> void:
	var lighting := atmosphere.lighting
	var sources := {}
	for lamp in lighting.lamps:
		var source := lamp.get_parent()
		sources[source] = sources.get(source, 0) + 1
	var props := mission.get_node("VillageLifeProps")
	var street_lamps := props.find_children("*Lantern*", "Sprite2D", false, false)
	check(street_lamps.size() == 18 and street_lamps.all(func(node): return sources.get(node) == 1),
		"Each of the 18 street lanterns has one light")
	var buildings := mission.get_node("NavigationRegion2D/Buildings")
	var lanterns := buildings.find_children("LanternGlow", "Polygon2D", true, false)
	check(lanterns.size() == 2 and lanterns.all(func(node): return sources.get(node) == 1),
		"The guard post and tavern each have a lantern")
	var tavern := buildings.get_node("Public/Tavern")
	check(sources.get(tavern.find_child("Exterior", true, false)) == 4
		and sources.get(tavern.find_child("EastWing", true, false)) == 1, "Five tavern windows")
	var forge := buildings.get_node("Workshops/Blacksmith").find_child("ForgeEmbers", true, false)
	check(sources.get(forge) == 1, "One forge light")
	var stoves := 0
	for building: InteractiveBuilding in mission.buildings:
		var art := building.layout._painted_cutaway as Sprite2D
		if art != null and art.texture.resource_path.get_file().begins_with("cottage_") and sources.get(art) == 1:
			stoves += 1
	check(stoves == 12, "One stove light in each of the 12 cottages")
	check(sources.get(lighting._chapel) == 3, "Church hearth and two candles")
	check(lighting.lamps.size() == 42, "Total static light count")
	var glow := lighting.lamps[0]
	check(glow.texture == lighting.lamps[1].texture and glow.radius > 0.0, "One shared radial texture")
	var fire := mission.get_node("LastStand").beacon_fire as AnimatedSprite2D
	check(sources.get(fire) == 1, "One beacon light")
	var beacon := lighting.lamps.back() as LIGHT
	check(not beacon.is_visible_in_tree() and not lighting._hearth.visible, "Both church fires start dark")
	fire.show()
	lighting._chapel.set_embers(0.5)
	lighting.advance(0.0, 0.8)
	check(beacon.is_visible_in_tree() and lighting._hearth.activation == 0.5, "Beacon and hearth follow source state")
	fire.hide()
	lighting._chapel.set_embers(0.0)
	atmosphere.set_weather_override(&"clear", true)
	var clear := glow.self_modulate.a
	for weather in [&"cloudy", &"foggy", &"heavy-rain", &"thunderstorm"]:
		atmosphere.set_weather_override(weather, true)
		check(glow.self_modulate.a > clear, "Warm contrast increases in " + weather)
	var before := glow.self_modulate.a
	atmosphere.lightning = 1.0
	atmosphere._apply_weather()
	check(glow.self_modulate.a < before, "Flash reduces local contrast")
	var smooth := true
	var previous := 1.0
	for frame in 240:
		var gain := LIGHT.variation(frame / 60.0, 5.0, 0.16, 0.0)
		smooth = smooth and absf(gain - previous) < 0.055 and absf(gain - 1.0) <= 0.16
		previous = gain
	check(smooth and previous != 1.0, "Flicker is continuous and bounded")
	var carrier := resident("peasant")
	choose_weapon(carrier, &"torch")
	check(carrier.escort.arm_from(WEAPONS.Source.SHELTER) and lighting.torches.has(carrier), "Real equipped torch creates light")
	if not lighting.torches.has(carrier):
		return
	var torch := lighting.torches[carrier]
	carrier.position += Vector2(32, 18)
	lighting.advance(5.0, 0.85)
	check(torch.global_position.is_equal_approx(carrier.civilian_torch_world_point()), "Torch tracks animated tip")
	var solo := torch.self_modulate.a
	var second := resident("artisan", carrier.global_position + Vector2.ONE)
	choose_weapon(second, &"torch")
	second.escort.arm_from(WEAPONS.Source.SHELTER)
	lighting.advance(5.0, 0.85)
	check(torch.self_modulate.a < solo and lighting.torches.size() == 2, "Overlapping torch pools attenuate")
	second.escort.clear_equipment()
	carrier._civilian_visual._equipment.hide()
	check(lighting.torches.is_empty() and not torch.visible, "Hidden and unequipped torches go dark")
	carrier._civilian_visual._equipment.show()
	carrier.escort.clear_equipment()
	check(lighting.torches.is_empty(), "Equipment can be shown and removed again")


func _wildlife() -> void:
	life.rng.seed = 98123
	life.animals.clear()
	for zone in life.zones:
		zone.due = 0.0
	life.advance(0.3, 0, 0, 0)
	var limits := life.profile
	check(life.animals.size() > 10 and life.animals.size() <= limits.total, "Scheduled activity is bounded")
	var valid := true
	for zone in life.zones:
		valid = valid and life._count_zone(zone) <= limits.zone_limits[zone.habitat]
	check(valid, "Habitat quotas")
	check(life._activity(&"firefly") == 0 and limits.activity(&"firefly", 0, 0, 0.85) > 0, "Fireflies need darkness")
	check(limits.activity(&"frog", 0.6, 0.8, 0.7) > life._activity(&"frog")
		and limits.activity(&"butterfly", 0.8, 0.8, 0.8) == 0
		and limits.activity(&"crow", 0.9, 0.8, 0.8) == 0, "Rain favours frogs and suppresses insects and birds")
	life.animals.clear()
	var cemetery := life.zones[0]
	var point := cemetery.points[0]
	var bird := life._create(&"crow", cemetery, point)
	life._travel(bird, cemetery.points[1], false)
	check(bird.point(life.clock + bird.duration * 0.5).y < point.lerp(bird.end, 0.5).y, "Flight arches over the ground")
	life.clock += bird.duration
	check(bird.point(life.clock) == bird.end, "Bird lands at another gravestone")
	var walker := resident("peasant", bird.end + Vector2(10, 5))
	walker.velocity = Vector2(10, 0)
	life.advance(0.3, 0, 0, 0)
	check(bird.leave and cemetery.quiet_until > life.clock, "Approaching unit triggers takeoff")
	walker.velocity = Vector2.ZERO
	var yard: LIFE.Zone = life.zones.filter(func(z): return z.habitat == &"yard")[0]
	var hen := life._create(&"hen", yard, yard.points[0])
	mission.get_node("CombatFluids").impact.emit(hen.end)
	life.advance(0.3, 0, 0, 0)
	check(hen.leave and life.fighting_near(hen.start) and not life.fighting_near(point), "Combat response stays local")
	life.advance(24, 0, 0, 0)
	check(not life.fighting_near(hen.start) and not life.animals.has(hen) and life._count_zone(cemetery) > 0,
		"After local cooldown new birds can return")
	life.animals.clear()
	life._passage()
	check(life._count_zone(life._sky) in [1, 2, 3, 4], "Individual or group crossing")
	life.animals.clear()
	life._passage(true)
	check(life._count_zone(life._sky) == 3, "Developer preview starts a small flock")
	life.animals.clear()
	var roof: LIFE.Zone = life.zones.filter(func(z): return z.habitat == &"roof")[0]
	var perched := life._create(&"crow", roof, roof.points[0])
	roof.roof.modulate.a = 0.3
	life._sample(perched)
	check(perched.leave, "Perched bird takes off as its supporting roof opens")
	roof.roof.modulate.a = 1.0
	life.animals.clear()
	limits.local_limit = 1
	life._create(&"hen", yard, yard.points[0])
	check(not life._room(&"rat", yard, yard.points[1]), "Local density blocks a neighbour")
	check(not life._room(&"hen", yard, yard.points[0]), "Occupied landing spot stays exclusive")
	limits.local_limit = 5
	limits.total = 1
	check(not life._room(&"crow", cemetery, point), "Total cap applies across habitats")
	limits.total = 36
	limits.species[&"hen"] = 1
	check(not life._room(&"hen", yard, yard.points[3]), "Species cap")
	check(life.get_child_count() == 0 and not life.is_in_group("player_units"), "Wildlife has no physics actors or units")


func _bodies() -> void:
	life.animals.clear()
	life.profile.fly_chance = 1.0
	var fluids := mission.get_node("CombatFluids")
	var body := resident("peasant", ARENA)
	body._die()
	fluids.settled(body, 0)
	var start := Time.get_ticks_usec()
	for i in 2000:
		fluids.body_settled.emit(body, ARENA + Vector2(i % 40, i % 23))
	print("2000 nearby settled notifications (us): ", Time.get_ticks_usec() - start)
	check(life.animals.size() == 1 and life.animals[0].born > life.clock, "One delayed cluster under a mass casualty burst")
	for i in range(1, 12):
		fluids.body_settled.emit(body, ARENA + Vector2(i * 211, 0))
	check(life._count_zone(life._remains) == 4, "Strict maximum includes pending clusters")
	life.advance(20.0, 0, 0, 0)
	check(life._count_zone(life._remains) == 4 and life.animals[0].born < life.clock, "Mature colonies stay bounded")
	body.hide()
	life.advance(0.3, 0, 0, 0)
	check(life._count_zone(life._remains) == 0, "Obsolete bodies lose their colonies")


func _audio_checks() -> void:
	var ambient := mission.get_node("MissionAudio")
	var audio = ambient._audio
	var count := 0
	for event in REGISTRY.EVENTS:
		if REGISTRY.EVENTS[event].get("budget") == REGISTRY.NATURE_BUDGET:
			count += int(audio.has_recordings(event))
	check(count == 8, "Eight original spatial nature effects imported")
	var buzz := &"environment.animal.flies"
	var listener: Vector2 = audio.listener_position()
	life._disturbances.clear()
	ambient._nature_due = 0.0
	life.sound.emit(&"flies", listener)
	var started := int(audio.diagnostics().started.get(buzz, 0))
	for i in 100:
		life.sound.emit(&"flies", listener)
	check(started == 1 and audio.diagnostics().started[buzz] == 1 and not audio.play_at(buzz, listener),
		"Buzz is spatial, infrequent and cannot stack")
	check(not audio.play_at(&"environment.animal.frog", listener + Vector2(1200, 0)), "Distance culling")
	ambient._nature_due = 0.0
	life.disturb(listener)
	life.sound.emit(&"hen", listener)
	check(not audio.diagnostics().started.has(&"environment.animal.hen"), "Combat suppresses nearby cues")
	life._disturbances.clear()
	life.sound.emit(&"hen", listener)
	check(audio.diagnostics().started.has(&"environment.animal.hen"), "A quiet yard can cluck again")


func run() -> void:
	await start_mission()
	mission.configure_progression(preload("res://scripts/zombie_progression.gd").new("res://.godot/living_profile.cfg"))
	atmosphere = mission.get_node("MissionAtmosphere")
	life = atmosphere.wildlife
	_lighting()
	_wildlife()
	_bodies()
	_audio_checks()
	var camera := mission.get_node("Camera2D")
	var time := life.clock
	var lamp := atmosphere.lighting.lamps[0]
	var gain := lamp.self_modulate
	mission.toggle_tactical_pause()
	for zoom in [0.45, 1.0, 2.0]:
		camera.global_position = Vector2(850, 600)
		camera._set_zoom_level(zoom)
		await process_frame
	check(paused and time == life.clock and lamp.self_modulate == gain, "Camera and zoom keep paused life and lights frozen")
	mission.toggle_tactical_pause()
	await frames(3)
	check(life.clock > time, "Local activity resumes")
	mission.set_menu_paused(true)
	time = life.clock
	await process_frame
	check(paused and time == life.clock, "Menu pause freezes the scheduler")
	mission.set_menu_paused(false)
	var old: WeakRef = weakref(life)
	mission.free()
	await start_mission()
	var fresh := mission.get_node("MissionAtmosphere") as ATMOSPHERE
	check(old.get_ref() == null and fresh.wildlife.clock < 1 and fresh.lighting.torches.is_empty()
		and fresh.wildlife._disturbances.is_empty(), "Restart releases previous state and bindings")
	mission.free()
	await process_frame
	print("Mission living: %d / %d checks passed." % [checks - failures, checks])
	quit(0 if failures == 0 else 1)
