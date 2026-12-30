extends "res://test/test_top_grab_bar.gd"

# Where screens overlap the pointer takes the one drawn in front (ScreenOrder), and the
# bars of one that is covered neither take it nor are drawn over the other.

var controls := CompositionScreenControls.new()

func _run() -> void:
	Engine.physics_ticks_per_second = 1000 # Hundreds of places to look, a step or two each.
	await _set_up()
	controls._scene_root = owner
	await _test_crossing()
	await _test_covered_whole()
	await _test_smaller_nearer()
	await _test_bar_past_the_edge()
	await _test_menu_first()
	await _test_turned_away()
	await _test_two_bars()
	await _test_drawn()
	await _test_three()
	owner.free()
	print("All pointer_follows_front tests passed")
	quit()

func _put(i: int, yaw: float, away: float, size := Vector2(14.17, 7.97), up := 0.0) -> VRScreen:
	var screen: VRScreen = owner.screens[i]
	var turn := Basis(Vector3.UP, deg_to_rad(-yaw))
	screen.global_transform = Transform3D(turn, turn * Vector3(0, up, -away))
	screen.own_turn = Quaternion.IDENTITY
	screen.mesh_size = size
	screen.mesh.size = size
	screen.set_collision_flat()
	screen.update_corner_positions()
	return screen

func _direction(yaw: float, pitch: float) -> Vector3:
	return Basis(Vector3.UP, deg_to_rad(-yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Vector3(0, 0, -10)

func _moved() -> void:
	await _let_go()
	_aim(Vector3(0, 30, 1))
	for i in 60: _frame()
	await process_frame
	for i in 3: await physics_frame

func _hit(at: Vector3) -> Dictionary: return await _settle(at, 1)

func _local(screen: VRScreen, x: float, y: float) -> Vector3:
	return screen.to_global(Vector3(x * screen.mesh_size.x, y * screen.mesh_size.y, 0))

func _hidden(screen: VRScreen) -> bool: return controls._is_hidden(screen, 0.0, screen.grab_bar_arc_y())

## As on a Quest 3: both 10 m away and 43 degrees apart, one passing through the other.
func _test_crossing() -> void:
	for main_one in 2:
		owner.primary_screen = owner.screens[main_one]
		var left := _put(0, 38.0, 10.0)
		var right := _put(1, 81.0, 10.0)
		await _moved()
		var front: VRScreen = owner.primary_screen
		for yaw in [47.0, 53.0, 58.0, 61.0, 66.0, 71.0]:
			var hit := await _hit(_direction(yaw, 3.0))
			assert(hit.screen == front and hit.role == &"screen", "%s %s" % [main_one, yaw])
		# Past the overlap each has its own.
		assert((await _hit(_direction(20.0, 3.0))).screen == left)
		assert((await _hit(_direction(100.0, 3.0))).screen == right)
	owner.primary_screen = owner.screens[0]

## Put right over another, whether its surface is a little nearer or further.
func _test_covered_whole() -> void:
	for away in [9.7, 9.9, 10.0, 10.2, 10.4, 12.0]:
		for size in [Vector2(14.17, 7.97), Vector2(10, 5.6), Vector2(8, 4.5)]:
			var front := _put(0, 0.0, 10.0)
			var back := _put(1, 0.0, away, size)
			await _moved()
			for x in [-0.45, -0.2, 0.0, 0.2, 0.45]:
				for y in [-0.45, -0.3, 0.0, 0.3, 0.45]:
					var hit := await _hit(_local(front, x, y))
					assert(hit.screen == front and hit.role in [&"screen", &"corner"], "%s %s %s %s %s" % [away, size, x, y, hit.role])
			# All that could be taken of the one behind.
			for at: Vector3 in [back.grab_bar.global_position] + back.corner_handles.map(func(corner): return corner.global_position):
				var hit := await _hit(at)
				assert(hit.screen != back, "%s %s %s" % [away, size, hit.role])
			var bar := await _hit(front.grab_bar.global_position)
			assert(bar.screen == front and bar.role == &"grab_bar")
			assert(not _hidden(front))
			assert(_hidden(back), "Nor is its bar drawn over it")
			owner.grabbed_node = back
			assert(not _hidden(back), "But for one in hand")
			owner.grabbed_node = null

## A small one well in front of the main screen is seen and taken over it.
func _test_smaller_nearer() -> void:
	var main_screen := _put(0, 0.0, 10.0)
	var small := _put(1, 0.0, 4.0, Vector2(2.4, 1.35))
	await _moved()
	assert((await _hit(_local(small, 0.2, 0.1))).screen == small)
	var bar := await _hit(small.grab_bar.global_position)
	assert(bar.screen == small and bar.role == &"grab_bar")
	assert(not _hidden(small) and not _hidden(main_screen))
	assert((await _hit(_local(main_screen, 0.4, 0.1))).screen == main_screen)

## One above another keeps the bar that hangs over that one, its edge just behind it.
func _test_bar_past_the_edge() -> void:
	var main_screen := _put(0, 0.0, 10.0)
	for overlap in [0.0, 0.4]:
		var above := _put(1, 0.0, 10.1, Vector2(14.17, 7.97), 7.97 - overlap)
		await _moved()
		var bar := await _hit(above.grab_bar.global_position)
		assert(bar.screen == above and bar.role == &"grab_bar", str(overlap))
		assert(not _hidden(above))
		assert((await _hit(_local(main_screen, 0.0, 0.2))).screen == main_screen)
	# Halfway behind it, it is covered.
	var behind := _put(1, 0.0, 10.1, Vector2(14.17, 7.97), 4.0)
	await _moved()
	assert((await _hit(behind.grab_bar.global_position)).screen == main_screen)
	assert(_hidden(behind))
	assert((await _hit(_local(behind, 0.2, 0.3))).screen == behind)

## The menu in front of them, or between them, is still what the pointer meets.
func _test_menu_first() -> void:
	var front := _put(0, 0.0, 10.0)
	_put(1, 0.0, 9.6)
	var panel := Area3D.new()
	panel.collision_layer = 2
	panel.set_meta(&"nf_role", &"panel")
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = Vector3(1, 1, 0.01)
	panel.add_child(collision)
	owner.add_child(panel)
	panel.global_position = Vector3(0, 0, -2)
	await _moved()
	_aim(Vector3(0, 0, -10))
	hands._prioritize_tab_overlay()
	assert(PointerTarget.resolve(owner.hand_raycast.get_collider()).role == &"panel")
	panel.global_position = Vector3(30, 0, -2)
	for i in 3: await physics_frame
	assert((await _hit(Vector3(0, 0, -10))).screen == front)

## From behind there is nothing of a screen to see, whatever its place.
func _test_turned_away() -> void:
	var main_screen := _put(0, 0.0, 10.0)
	main_screen.rotate_y(PI)
	var other := _put(1, 0.0, 9.8)
	await _moved()
	assert((await _hit(Vector3(0.5, 0.5, -10))).screen == other)

## Where two bars are over one another, that of the screen in front is taken.
func _test_two_bars() -> void:
	var front := _put(0, -60.0, 10.0)
	var other := _put(1, 60.0, 10.0)
	await _moved()
	var hits: Array[Dictionary] = []
	for screen: VRScreen in [other, front]:
		hits.append({"collider": null, "at": screen.grab_bar.global_position, "role": &"grab_bar", "screen": screen,
			"hover": false, "top": false, "order": ScreenOrder.order_of(owner, screen)})
	hits[1].at = hits[0].at
	assert(hands._seen_hit(hits) == 1)
	hits.reverse()
	assert(hands._seen_hit(hits) == 0)

## What is really drawn of the controls.
func _test_drawn() -> void:
	var origin := Node3D.new()
	owner.add_child(origin)
	for screen: VRScreen in owner.screens: controls.setup(owner, origin, owner.screen_shortcuts, screen)
	_put(0, 0.0, 10.0)
	var other := _put(1, 0.0, 10.2)
	for case in ["covered", "half", "beside"]:
		if case == "half": _put(1, 35.0, 10.2)
		if case == "beside": _put(1, 100.0, 10.2)
		await _moved()
		for screen: VRScreen in owner.screens: controls._update_corners(screen, true, true, true)
		var strip: Control = other.comp_corner_viewport.get_node("ShortcutStrip")
		var corners := other.comp_corner_rects.map(func(rect): return rect.visible)
		if case == "covered": assert(not strip.visible and corners == [false, false, false, false], str(corners))
		elif case == "half": assert(corners == [false, true, false, true], str(corners))
		else: assert(strip.visible and corners == [true, true, true, true])
		assert(owner.screens[0].comp_corner_viewport.get_node("ShortcutStrip").visible)

## One further back doesn't cover the one it lies over; the one in front of both does.
func _test_three() -> void:
	var third: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
	third.main = owner
	third.curvature = 0
	owner.add_child(third)
	third.monitor_id = "z"
	third._comp_cyl_radius = 1000.0
	third.create_corner_handles()
	var viewport := SubViewport.new()
	root.add_child(viewport)
	var menu := ScreenTabStrip.new(owner, third, Strip.FakeBrowser.new())
	menu.attach(third, viewport)
	owner.screen_sources.menus[third] = menu
	owner.screens[1].monitor_id = "a"
	owner.screens.append(third)
	_put(0, 120.0, 10.0)
	var middle := _put(1, 0.0, 10.0)
	_put(2, 0.0, 9.8)
	await _moved()
	assert(not _hidden(middle) and _hidden(third))
	_put(0, 0.0, 10.0)
	await _moved()
	assert(_hidden(middle) and _hidden(third))
