extends SceneTree

const P = preload("res://scripts/zombie_progression.gd")
const MAIN = preload("res://scenes/main.tscn")
var failures := 0
var checks := 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Visual style validation requires a graphical run with --rendering-method gl_compatibility (no --headless)")
		quit(1)
		return
	call_deferred("run")


func check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(description)
	else:
		print("PASS: ", description)


func settle() -> void:
	for frame in 5:
		await process_frame


func capture(label: String) -> void:
	if "--capture-style" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/zombie_modular_%s.png" % label)


func run() -> void:
	root.size = Vector2i(1280, 720)
	var app := MAIN.instantiate()
	# The fixture never writes or reads the player's progression profile.
	app.set_meta("progression_path", "user://zombie_style_%d.cfg" % OS.get_process_id())
	root.add_child(app)
	app.progression.state.initial_unlocked = true
	app.progression.state.reveal_seen = true
	app.progression.state.virus = 5000
	app.selected_mission = "mission_1"
	app.selected_race = "zombie"
	app._show(app.Screen.RACES)
	app._update_preview()
	app._open_development()
	var editor = app.development
	await settle()
	var improvements: ScrollContainer = editor.upgrades.get_parent()
	var abilities: ScrollContainer = editor.learned.get_parent()
	check(not improvements.get_v_scroll_bar().visible and not abilities.get_v_scroll_bar().visible,
		"Empty panels have no scrollbar")
	await check_perk_tooltips(editor)
	check(not editor.nodes[P.BRUTE].visible and editor.nodes[P.BRUTE].hint.is_empty()
		and not editor.nodes[P.HOUND].visible and editor.nodes[P.HOUND].hint.is_empty(),
		"Both branches hide second-tier tooltips before their first perk is learned")
	check(editor.tree._branch_meshes.is_empty(),
		"No roots are drawn before learning any perk")
	await capture("empty_routes_1280")
	editor.draft.purchase(P.HUNGER)
	editor._refresh()
	await settle()
	check(not improvements.get_v_scroll_bar().visible and not abilities.get_v_scroll_bar().visible,
		"One upgrade and one learned ability have no scrollbar")
	check(editor.tree.node_state(P.TENDONS) == editor.tree.PerkView.AVAILABLE
		and editor.tree.node_state(P.SPASM) == editor.tree.PerkView.BLOCKED
		and editor.nodes[P.SPASM].visible and editor.nodes[P.SPASM].hint.progress.requirements[0].required == 3,
		"Hunger I exposes dark Tendons and gray Spasm with its exact missing rank")
	check(not editor.nodes[P.HOUND].visible and editor.nodes[P.HOUND].hint.is_empty()
		and editor.tree._frames[P.HOUND].visible,
		"The distant Hound retains only a faint silhouette without a tooltip")
	editor.tree._process(1.5)
	await settle()
	check(editor.tree._branch_meshes.size() == 1 and editor.tree.active_branch_count() == 1,
		"Only the root to Hunger is drawn after the first purchase")
	await capture("single_1280")
	editor._purchase(P.FLESH)
	var regen_tip: Dictionary = editor.nodes[P.REGENERATION].hint
	check(editor.tree.node_state(P.REGENERATION) == editor.tree.PerkView.BLOCKED
		and regen_tip.progress.level == 0 and regen_tip.progress.maximum == 5
		and regen_tip.stats[0].value == "0%" and regen_tip.stats[0].next == "0,1%"
		and regen_tip.progress.cost == 30 and regen_tip.progress.requirements[0].required == 5
		and regen_tip.stats[1].value == "5 с" and "50%" in regen_tip.warnings[0],
		"Regeneration shows current and next rate, delay, cap, price and Flesh V")
	for id in [P.MUSCLES, P.TISSUES]:
		var hint: Dictionary = editor.nodes[id].hint
		check(editor.tree.node_state(id) == editor.tree.PerkView.BLOCKED and hint.progress.level == 0
			and hint.stats[0].value == "0%" and "2%" in hint.stats[0].next and hint.progress.cost == 20
			and hint.progress.requirements[0].title == "Крепкая плоть"
			and hint.progress.requirements[0].required == P.NODES[id].requires[P.FLESH],
			"Blocked passive shows both effects, cost and required rank: " + id)
	editor._purchase(P.FLESH)
	editor._purchase(P.MUSCLES)
	var muscles_tip: Dictionary = editor.nodes[P.MUSCLES].hint
	check(muscles_tip.progress.level == 1 and muscles_tip.stats[0].value == "+2%" and muscles_tip.stats[0].next == "+4%"
		and muscles_tip.progress.cost == 40 and muscles_tip.progress.requirements[0].level == 2
		and editor.tree.node_state(P.TISSUES) == editor.tree.PerkView.BLOCKED,
		"Flesh II opens only Muscles and its next rank is inspectable")
	for level in 3:
		editor._purchase(P.FLESH)
	editor._purchase(P.REGENERATION)
	regen_tip = editor.nodes[P.REGENERATION].hint
	check(regen_tip.progress.level == 1 and regen_tip.stats[0].value == "0,1%" and regen_tip.stats[0].next == "0,2%"
		and regen_tip.progress.cost == 60 and regen_tip.progress.requirements[0].level == 5, "Regeneration I previews rank II")
	for level in 5:
		editor._purchase(P.SALIVA)
	var decay_tip: Dictionary = editor.nodes[P.DECAY].hint
	check(decay_tip.progress.level == 0 and decay_tip.progress.cost == 30 and decay_tip.stats[0].next == "+3 п. п."
		and decay_tip.stats[1].next == "5 с" and decay_tip.stats[2].next == "4 W"
		and decay_tip.stats[3].next == "1" and decay_tip.progress.requirements[0].required == 5,
		"Decay shows its first rank and Saliva V requirement")
	editor._purchase(P.DECAY)
	decay_tip = editor.nodes[P.DECAY].hint
	check(decay_tip.progress.level == 1 and decay_tip.stats[0].value == "+3 п. п." and decay_tip.stats[0].next == "+4 п. п."
		and decay_tip.progress.cost == 60 and decay_tip.stats[1].next == "6 с"
		and decay_tip.stats[2].next == "4,5 W" and decay_tip.stats[3].next == "2",
		"Decay previews the next rank and retains current stats")
	var decay_card = editor.learned.get_child(editor.learned.get_child_count() - 1)
	var slot = editor.slots[9]
	slot._drop_data(Vector2.ZERO, {"editor": editor, "index": -1, "id": decay_card.ability})
	check(slot.icon == P.NODES[P.DECAY].icon and slot.hint.level == 1
		and slot.hint.stats[0].value == "+3 п. п." and slot.hint.stats[0].next.is_empty(),
		"Decay I can be dragged to the last slot and shows only current stats")
	var right_click := InputEventMouseButton.new()
	right_click.pressed = true
	right_click.button_index = MOUSE_BUTTON_RIGHT
	slot._gui_input(right_click)
	check(slot.ability.is_empty() and slot.hint.is_empty() and P.level(editor.draft.build, P.DECAY) == 1,
		"Right click removes the assignment and tooltip only")
	editor._purchase(P.HUNGER)
	editor._purchase(P.HUNGER)
	for level in 5:
		editor._purchase(P.SPASM)
	var fury_tip: Dictionary = editor.nodes[P.FURY].hint
	check(fury_tip.progress.level == 0 and fury_tip.progress.cost == 30 and fury_tip.stats[0].next == "+10%"
		and fury_tip.stats[1].next == "+10%" and fury_tip.stats[2].next == "4 с"
		and fury_tip.stats[3].next == "4 W" and fury_tip.stats[4].next == "1"
		and "2%" in fury_tip.warnings[0] and "Возможна гибель" in fury_tip.warnings[0]
		and fury_tip.progress.requirements[0].title == "Голодная судорога"
		and fury_tip.progress.requirements[0].required == 5, "Fury lists the lethal cost and prerequisite")
	editor._purchase(P.FURY)
	fury_tip = editor.nodes[P.FURY].hint
	check(fury_tip.progress.level == 1 and fury_tip.stats[0].value == "+10%" and fury_tip.stats[0].next == "+12%"
		and fury_tip.stats[1].next == "+12%" and fury_tip.progress.cost == 60 and fury_tip.stats[2].next == "5 с"
		and fury_tip.stats[3].next == "4,5 W" and fury_tip.stats[4].next == "2", "Fury previews its next level")
	var fury_card: Button = editor.learned.get_child(editor.learned.get_child_count() - 1)
	slot._drop_data(Vector2.ZERO, {"editor": editor, "index": -1, "id": fury_card.ability})
	check(slot.icon == P.NODES[P.FURY].icon and slot.hint.level == 1 and not slot.hint.has("progress"),
		"Fury I can be assigned to slot ten")
	slot._gui_input(right_click)
	check(slot.ability.is_empty() and P.level(editor.draft.build, P.FURY) == 1, "Right click unassigns Fury")
	for id in P.NODES:
		while P.level(editor.draft.build, id) < P.NODES[id].costs.size():
			editor.draft.purchase(id)
	for index in 5:
		editor.draft.assign([P.HUNGER, P.FORTITUDE, P.SPASM, P.DECAY, P.FURY][index], index)
	editor._refresh()
	editor.tree.begin(editor.draft.build, false, false)
	await settle()
	check(editor.learned.columns == 2 and editor.learned.get_child_count() == 5,
		"Learned abilities use a two-column grid")
	var first: Button = editor.learned.get_child(0)
	var second: Button = editor.learned.get_child(1)
	var third: Button = editor.learned.get_child(2)
	check(is_equal_approx(first.position.y, second.position.y) and second.position.x > first.position.x
		and third.position.y >= first.position.y + first.size.y and is_equal_approx(first.position.x, third.position.x),
		"Abilities fill rows left to right, two per row")
	check(first.size.x < abilities.size.x * 0.55 and first.size.y >= 104,
		"Ability cards use compact half-panel width and readable icons")
	check(not abilities.get_v_scroll_bar().visible, "All five current abilities fit without a scrollbar")
	for card in editor.learned.get_children():
		check(card.icon == P.NODES[card.ability].icon and editor.slots[editor.draft.build.slots.find(card.ability)].icon == card.icon,
			"Learned card and hotbar share the definition's icon: " + card.ability)
		var assigned = editor.slots[editor.draft.build.slots.find(card.ability)]
		for target in [card, assigned]:
			await hover(target)
			var data: Dictionary = editor.perk_tooltip._hint
			check(editor.perk_tooltip.visible and data == card.hint and data.level == 5
				and (target == card or editor.perk_tooltip.get_global_rect().end.y < target.get_global_rect().position.y)
				and not data.has("progress") and data.stats.all(func(row): return row.next.is_empty())
				and target.tooltip_text.is_empty(), "Current ability tooltip on " + card.ability)
			if card.ability == P.SPASM and target == card:
				await capture("hint_learned")
			if card.ability == P.DECAY and target == assigned:
				await capture("hint_hotbar")
	await hover(editor.slots[9])
	check(not editor.perk_tooltip.visible, "Empty slots hide the structured tooltip")
	var emblems := {}
	for id in editor.tree.node_ids:
		check(editor.nodes[id].icon == P.NODES[id].icon, "Tree shares the definition's icon: " + id)
		var pixels: PackedByteArray = editor.nodes[id].icon.get_image().get_data()
		check(not emblems.has(pixels), "Duplicate perk emblem: %s and %s" % [id, emblems.get(pixels, "")])
		emblems[pixels] = id
	check(editor.tree._node_layer.get_index() > editor.tree._branch_layer.get_index()
		and editor.tree._node_layer.z_index == 0,
		"All medallions, including the original three, render above connections")
	for branch in editor.tree._branches:
		var path: Curve2D = branch.path
		var target: Vector2 = editor.tree.definitions[branch.to].tree_position * editor.tree.ART_SCALE
		var origin: Vector2 = editor.tree.CORE if branch.from.is_empty() else editor.tree.definitions[branch.from].tree_position
		var radius: Vector2 = editor.tree.CORE_RADIUS if branch.from.is_empty() else Vector2.ONE * editor.tree.NODE_RADIUS
		check(absf(((path.sample_baked(branch.start) - origin * editor.tree.ART_SCALE) / radius).length() - 1.0) < 0.04
			and absf(path.sample_baked(branch.end).distance_to(target) - editor.tree.NODE_RADIUS) < 0.002
			and editor.tree.NODE_RADIUS < 0.175 * 0.30,
			"Connection ends overlap solid bark under the upper node layer: " + branch.to)
	for texture in [editor.tree.BRANCH_ART, editor.tree.BRANCH_ART_B, editor.tree.BRANCH_ART_LONG]:
		check(continuous_stem(texture.get_image()), "Painted root has an opaque connected stem from end to end: " + texture.resource_path)
	check(unfolded_meshes(editor.tree._branch_meshes), "Painted roots have no folded or degenerate triangles")
	var conflicts: Array[String] = await painted_layout_conflicts(editor.tree)
	check(conflicts.is_empty(), "Painted roots do not cross outside shared nodes: " + ", ".join(conflicts))
	await stable_rank_geometry(editor.tree, editor.draft.build)
	for dimensions in [Vector2i(960, 720), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		await settle()
		var viewport_rect := root.get_visible_rect()
		check(editor.get_global_rect() == viewport_rect and editor.tree.get_global_rect() == viewport_rect
			and editor.tree._fog_layer.get_global_rect() == viewport_rect,
			"Development and its fog reach all viewport edges at %s" % dimensions)
		var left: Control = improvements.get_parent().get_parent()
		var right: Control = abilities.get_parent().get_parent()
		check(left.size.y > editor.size.y * 0.70 and right.size.y == left.size.y
			and left.get_global_rect().position.y > editor.reset_button.get_global_rect().end.y
			and left.get_global_rect().end.y < editor.back_button.get_global_rect().position.y,
			"Tall panels stay between header and footer at %s" % dimensions)
		for id in editor.nodes:
			var node: Control = editor.nodes[id]
			check(node.get_global_rect().position.x > left.get_global_rect().end.x
				and node.get_global_rect().end.x < right.get_global_rect().position.x,
				"Perk is clear of side panels at %s: %s" % [dimensions, id])
			if id in P.COMBAT_PASSIVES or id in [P.DECAY, P.FURY]:
				var rect := node.get_global_rect()
				check(editor.nodes.keys().all(func(other): return other == id or not rect.intersects(editor.nodes[other].get_global_rect()))
					and not rect.intersects(editor.tree._core_title.get_global_rect())
					and not rect.intersects(editor.tree._core_hover.get_global_rect()),
					"New perk has a separate click area at %s: %s" % [dimensions, id])
		await capture("full_%d" % dimensions.x)
	await perk_hover(editor)
	editor.tree.zoom = 2.5
	editor.tree._update_view()
	await settle()
	await capture("zoom_250")
	check(unfolded_meshes(editor.tree._branch_meshes), "Zoom preserves the root meshes without folds")
	editor.tree.zoom = 1.8
	editor.tree._view_center = Vector2(0.64, 0.58)
	editor.tree._update_view()
	await settle()
	await capture("roots_detail")
	editor.tree.zoom = 1.0
	editor.tree._view_center = Vector2(0.5, 0.5)
	editor.tree._update_view()
	root.size = Vector2i(1280, 720)
	await settle()
	check(improvements.get_v_scroll_bar().visible, "Upgrade descriptions scroll when they exceed the panel")
	# Future-sized content validates overflow without inventing more game abilities.
	for index in 16:
		editor.learned.add_child(first.duplicate())
	await settle()
	check(abilities.get_v_scroll_bar().visible, "Ability grid shows a scrollbar only when its rows overflow")
	abilities.scroll_vertical = 10000
	await settle()
	check(abilities.scroll_vertical > 0, "Overflowing ability rows can be scrolled")
	await capture("overflow_1280")
	editor._refresh()
	await settle()
	check(not abilities.get_v_scroll_bar().visible and abilities.scroll_vertical == 0,
		"Scrollbar and old offset disappear when the ability grid fits again")
	await scalability()
	app.queue_free()
	await process_frame
	print("Zombie development style: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func hover(target: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = target.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await settle()


func check_perk_tooltips(editor) -> void:
	var panel: Control = editor.perk_tooltip
	var flesh = editor.nodes[P.FLESH]
	var brute = editor.nodes[P.BRUTE]
	await hover(editor.tree._core_hover)
	var core: Dictionary = editor.core_hint
	check(panel.visible and core.icon == editor.tree._core_sprite.texture
		and not core.has("progress") and core.stats[0].value == "10 с"
		and core.stats[1].value == "3" and core.stats[3].value == "5", "Infection has charges and no upgrade")
	await capture("hint_core")
	await hover(flesh)
	check(panel.visible and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and root.gui_get_hovered_control() == flesh, "The tooltip leaves input on the perk")
	check("ЛКМ — изучить" in panel._content.get_child(-1).text, "An available perk offers only learning")
	editor.draft.build.virus = 8
	editor._refresh()
	editor._purchase(P.FLESH)
	check(panel._hint.progress.level == 1 and panel._hint.progress.balance == 0
		and panel._hint.progress.block == "Недостаточно Вируса", "Purchase refreshes the open tooltip immediately")
	check(panel._content.get_child(-1).text == "ПКМ — вернуть последний уровень", "Insufficient currency leaves only refund")
	await hover(brute)
	check(panel._hint.progress.requirements[0].level == 1 and panel._hint.progress.requirements[0].required == 2
		and panel._hint.progress.balance == 0, "Both missing prerequisite and insufficient currency are visible")
	await capture("hint_brute")
	editor.draft.build.virus = 5000
	editor._refresh()
	editor._purchase(P.FLESH)
	editor._purchase(P.BRUTE)
	check(panel._hint.progress.level == 1 and not panel._hint.progress.has("cost"), "A learned form has no next cost")
	check(panel._content.get_child(-2).text == "Максимальный уровень"
		and panel._content.get_child(-1).text == "ПКМ — вернуть последний уровень", "Max level only offers refund")
	editor.draft.refund(P.FLESH)
	editor._refresh()
	check(panel._hint.progress.level == 0 and panel._hint.stats[0].value == "0%", "Cascading refund resets the form")
	editor.draft.refund(P.FLESH)
	editor._refresh()
	check(not panel.visible and brute.hint.is_empty(), "A distant node loses its open tooltip immediately")
	editor.draft.build.virus = 5000
	editor._refresh()
	var form_stats := {
		P.BRUTE: ["10%", "360", "42", "3,07 с", "34,2 ед./с", "2%", "40%", "1,5 W", "≈ 0,5 W"],
		P.HOUND: ["8%", "115", "15", "1,15 с", "97,2 ед./с", "6%", "свыше 20,8 до 62,4", "от 41,6"],
		P.CARRIER: ["6%", "230", "13", "1,92 с", "43,2 ед./с", "16%"],
	}
	for id in P.NODES:
		var spec: Dictionary = P.NODES[id]
		var node = editor.nodes[id]
		var previous := []
		for rank in spec.costs.size() + 1:
			var data: Dictionary = node.hint
			var progress: Dictionary = data.progress
			var valid: bool = data.icon == spec.icon and data.title == spec.title and not data.usage.is_empty()
			valid = valid and progress.level == rank and progress.maximum == spec.costs.size()
			valid = valid and progress.balance == editor.draft.build.virus
			if rank < spec.costs.size():
				valid = valid and progress.cost == spec.costs[rank] and progress.block.is_empty()
				for requirement in progress.requirements:
					valid = valid and requirement.level >= requirement.required
			else:
				valid = valid and not progress.has("cost") and data.stats.all(func(row): return row.next.is_empty())
			for index in previous.size():
				if not previous[index].next.is_empty():
					valid = valid and previous[index].next == data.stats[index].value
			check(valid, "Perk data and value transition: %s %d" % [id, rank])
			previous = data.stats
			if rank < spec.costs.size():
				editor._purchase(id)
		if id in P.FORMS:
			check(previous.map(func(row): return row.value) == form_stats[id], "Base form stats: " + id)
		if id == P.SPASM:
			check("−15%" in node.hint.warnings[0], "Spasm displays the movement penalty")
		if id == P.SALIVA:
			check("Громилу" in node.hint.warnings[0] and previous[0].value == "+5 п. п.", "Saliva excludes Brute")
		if id == P.FURY or id == P.REGENERATION:
			editor.draft.refund(id)
			editor._refresh()
			editor.tree._process(1.5)
			await hover(node)
			await capture("hint_" + id)
			editor._purchase(id)
	for dimensions in [Vector2i(960, 720), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = dimensions
		await settle()
		for id in P.NODES:
			await hover(editor.nodes[id])
			var rect := Rect2(panel.global_position, panel.size * panel.scale)
			check(panel.visible and panel._hint.title == P.NODES[id].title and root.get_visible_rect().encloses(rect)
				and not rect.has_point(editor.nodes[id].get_global_rect().get_center()) and panel.scale.x >= 0.9,
				"Readable panel inside %s for %s" % [dimensions, id])
	root.size = Vector2i(1280, 720)
	editor._reset()
	editor.draft.build.virus = 5000
	editor._refresh()
	editor.tree.begin(editor.draft.build, false, false)
	await hover(editor.tree._core_hover)


func perk_hover(editor) -> void:
	var tree = editor.tree
	var perk: Button = editor.nodes[P.FLESH]
	var glow: TextureRect = tree._perk_hover_glow
	var motion := InputEventMouseMotion.new()
	motion.position = perk.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await settle()
	check(glow.visible and glow.get_global_rect().is_equal_approx(perk.get_global_rect()),
		"Mousing over a perk lights its own frame")
	var other: Button = editor.nodes[P.HUNGER]
	motion.position = other.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await settle()
	check(glow.visible and glow.get_global_rect().is_equal_approx(other.get_global_rect()),
		"Moving to another perk transfers the same glow")
	motion.position = tree._core_hover.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await settle()
	check(not glow.visible, "Leaving the perk for the central ability clears the glow")


func continuous_stem(image: Image) -> bool:
	# Connectivity catches cutout holes even when every column has some ink.
	var pending: Array[Vector2i] = []
	var visited := PackedByteArray()
	visited.resize(image.get_width() * image.get_height())
	for y in image.get_height():
		if image.get_pixel(0, y).a >= 0.65:
			pending.append(Vector2i(0, y))
			visited[y * image.get_width()] = 1
	var front := 0
	while front < pending.size():
		var point := pending[front]
		front += 1
		if point.x == image.get_width() - 1:
			return true
		for direction in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next: Vector2i = point + direction
			if next.x < 0 or next.y < 0 or next.x >= image.get_width() or next.y >= image.get_height():
				continue
			var index: int = next.y * image.get_width() + next.x
			if visited[index] == 0 and image.get_pixelv(next).a >= 0.65:
				visited[index] = 1
				pending.append(next)
	return false


func draw_patch(layer: Control, mesh: ArrayMesh, texture: Texture2D, factor: float) -> void:
	layer.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * factor)
	layer.draw_mesh(mesh, texture)


func painted_layout_conflicts(tree) -> Array[String]:
	# Render the actual textured meshes independently. Centre-line checks miss
	# crossings caused by the original painted bends and the root's width.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1672, 941)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var owners := PackedInt32Array()
	owners.resize(viewport.size.x * viewport.size.y)
	owners.fill(-1)
	var conflicts: Array[String] = []
	var reported := {}
	for index in tree._branches.size():
		var branch: Dictionary = tree._branches[index]
		var layer := Control.new()
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		viewport.add_child(layer)
		layer.draw.connect(draw_patch.bind(layer, tree._branch_meshes[index], branch.texture, 941.0 / tree._overlay.size.y))
		layer.queue_redraw()
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var data := image.get_data()
		var used := image.get_used_rect()
		for y in range(used.position.y, used.end.y):
			for x in range(used.position.x, used.end.x):
				var pixel := y * viewport.size.x + x
				if data[pixel * 4 + 3] < 115:
					continue
				var previous := owners[pixel]
				if previous == -1:
					owners[pixel] = index
					continue
				if previous == index:
					continue
				var other: Dictionary = tree._branches[previous]
				var shared := false
				for endpoint: String in [branch.from, branch.to]:
					if endpoint != other.from and endpoint != other.to:
						continue
					var center: Vector2 = tree.CORE if endpoint.is_empty() else tree.definitions[endpoint].tree_position
					center *= Vector2(1672, 941)
					var radius := Vector2(0.21, 0.15) * 941.0 if endpoint.is_empty() else Vector2.ONE * 78.0
					if ((Vector2(x, y) - center) / radius).length() < 1.0:
						shared = true
				if not shared:
					var pair := "%s / %s" % [other.to, branch.to]
					if not reported.has(pair):
						reported[pair] = true
						conflicts.append("%s at (%d, %d)" % [pair, x, y])
		layer.queue_free()
		await process_frame
	viewport.queue_free()
	await process_frame
	return conflicts


func mesh_geometry(tree) -> Array:
	var result := []
	for mesh: ArrayMesh in tree._branch_meshes:
		var arrays := mesh.surface_get_arrays(0)
		result.append([arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_TEX_UV], arrays[Mesh.ARRAY_INDEX]])
	return result


func stable_rank_geometry(tree, full_build: Dictionary) -> void:
	var build := full_build.duplicate(true)
	for id in build.paid:
		build.paid[id] = [1]
	tree.begin(build, false, false)
	await settle()
	var original := mesh_geometry(tree)
	for rank in [3, 5, 1]:
		for id in build.paid:
			build.paid[id] = Array(full_build.paid[id]).slice(0, mini(rank, full_build.paid[id].size()))
		tree.sync_ranks(build)
		await settle()
		check(mesh_geometry(tree) == original, "Root vertices, UVs and detail stay identical at rank %d" % rank)
	tree.begin(full_build, false, false)
	await settle()


func unfolded_meshes(meshes: Array[ArrayMesh]) -> bool:
	for mesh in meshes:
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var sign_area := 0.0
		for triangle in range(0, indices.size(), 3):
			var a := Vector2(vertices[indices[triangle]].x, vertices[indices[triangle]].y)
			var b := Vector2(vertices[indices[triangle + 1]].x, vertices[indices[triangle + 1]].y)
			var c := Vector2(vertices[indices[triangle + 2]].x, vertices[indices[triangle + 2]].y)
			var area := (b - a).cross(c - a)
			if absf(area) < 0.0001 or (sign_area != 0.0 and area * sign_area < 0.0):
				return false
			sign_area = area
	return true


func scalability() -> void:
	var tree = load("res://scripts/zombie_development_tree.gd").new()
	var definitions := P.NODES.duplicate(true)
	var build := {"initial_unlocked": true, "paid": {}, "revealed": PackedStringArray()}
	for index in 6:
		var id := "style_probe_%d" % index
		definitions[id] = {"tree_position": Vector2(0.22 + index * 0.11, 0.91),
			"requires": {P.FLESH: 1}, "costs": [1], "icon": P.NODES[P.FLESH].icon}
	definitions["style_probe_5"].requires[P.HUNGER] = 1
	for id: String in definitions:
		build.paid[id] = [1]
		build.revealed.append(id)
	tree.definitions = definitions
	tree.size = Vector2(1280, 720)
	root.add_child(tree)
	for id: String in definitions:
		tree.add_upgrade(id, Button.new())
	tree.begin(build, false, false)
	await settle()
	check(tree.node_ids.size() == P.NODES.size() + 6 and tree.active_branch_count() == tree.node_ids.size() + 1,
		"Six extra nodes and multiple prerequisites render without changing shaders or artwork")
	check(tree._frames.values().all(func(frame): return frame.texture == tree.FRAME),
		"Original, new and future nodes all use the same extracted painted frame")
	check(tree._branch_meshes.size() == tree.node_ids.size() + 1,
		"Every prerequisite produces exactly one real connection, with no decorative branches")
	tree.set_process(false)
	for id: String in definitions:
		build.paid.erase(id)
	tree.sync_ranks(build)
	for step in 8:
		tree._process(1.0)
	await settle()
	check(tree.active_branch_count() == 0 and tree.branch_growth.count(0.0) == tree.node_ids.size(),
		"Cascade retraction reaches zero even in the expanded graph")
	check(tree._branch_meshes.is_empty(),
		"No roots remain after refunding the expanded tree")
	tree.queue_free()
	await process_frame
