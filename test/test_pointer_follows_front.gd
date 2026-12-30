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
	await _test_none_lost()
	await _test_smaller_nearer()
	await _test_bar_past_the_edge()
	await _test_menu_first()
	await _test_open_menu()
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

## With neither of the two the main screen.
func _two_others() -> void:
	if elsewhere == null:
		elsewhere = VRScreen.new()
		owner.screens[0].monitor_id = "a"
		owner.screens[1].monitor_id = "b"
	owner.primary_screen = elsewhere

var elsewhere: VRScreen

## Put right over another as large, whether its surface is a little nearer or further.
func _test_covered_whole() -> void:
	_two_others()
	for away in [9.7, 9.9, 10.0, 10.2, 10.4]:
		var front := _put(0, 0.0, 10.0)
		var back := _put(1, 0.0, away)
		await _moved()
		for x in [-0.45, -0.2, 0.0, 0.2, 0.45]:
			for y in [-0.45, -0.3, 0.0, 0.3, 0.45]:
				var hit := await _hit(_local(front, x, y))
				assert(hit.screen == front and hit.role in [&"screen", &"corner"], "%s %s %s %s" % [away, x, y, hit.role])
		# All that could be taken of the one behind.
		for at: Vector3 in [back.grab_bar.global_position] + back.corner_handles.map(func(corner): return corner.global_position):
			var hit := await _hit(at)
			assert(hit.screen != back, "%s %s" % [away, hit.role])
		var bar := await _hit(front.grab_bar.global_position)
		assert(bar.screen == front and bar.role == &"grab_bar")
		assert(not _hidden(front))
		assert(_hidden(back), "Nor is its bar drawn over it")
		owner.grabbed_node = back
		assert(not _hidden(back), "But for one in hand")
		owner.grabbed_node = null
	owner.primary_screen = owner.screens[0]

func _in_front(screen: VRScreen) -> bool:
	var other: VRScreen = owner.screens[1 if screen == owner.screens[0] else 0]
	return ScreenOrder.order_of(owner, screen) > ScreenOrder.order_of(owner, other)

## Behind the main screen, which takes the others along, none of a screen's grab bars could
## be reached: it is in front then, and only then.
func _test_none_lost() -> void:
	var main_screen := _put(0, 0.0, 10.0)
	for away in [9.7, 10.0, 10.4, 14.0]:
		for size in [Vector2(14.17, 7.97), Vector2(8, 4.5), Vector2(3.2, 1.8)]:
			for at in [[0.0, 0.0], [2.0, 0.4]]:
				var covered := _put(1, at[0], away, size, at[1])
				await _moved()
				assert(_in_front(covered), "%s %s %s" % [away, size, at])
				var bar := await _hit(covered.grab_bar.global_position)
				assert(bar.screen == covered and bar.role == &"grab_bar" and not _hidden(covered))
				assert((await _hit(_local(covered, 0.2, 0.1))).screen == covered)
				# Leaning over doesn't change it.
				owner.xr_camera.global_position = Vector3(0.4, 0.2, -0.3)
				await process_frame
				assert(_in_front(covered))
				owner.xr_camera.global_position = Vector3.ZERO
	# One bar is enough to leave it behind: below, above, left or right.
	for case in [[0.0, -3.0], [0.0, 3.0], [15.0, 0.0], [-15.0, 0.0], [60.0, 0.0]]:
		var partly := _put(1, case[0], 10.2, Vector2(14.17, 7.97), case[1])
		await _moved()
		assert(not _in_front(partly), str(case))
	# But not a side bar that has no room to come up, nor where there are none.
	var beside := _put(1, 15.0, 10.2)
	owner.comp.in_use = false
	await _moved()
	assert(_in_front(beside))
	owner.comp.in_use = true
	await _moved()
	assert(not _in_front(beside))
	# The main screen grown over one.
	var small := _put(1, 30.0, 10.2, Vector2(4, 2.25))
	_put(0, 0.0, 10.0, Vector2(8, 4.5))
	await _moved()
	assert(not _in_front(small))
	_put(0, 0.0, 10.0, Vector2(20, 11.25))
	await _moved()
	assert(_in_front(small))
	# What covers the main screen stays over it: that can be moved.
	main_screen = _put(0, 0.0, 10.0, Vector2(6, 3.4))
	var over := _put(1, 0.0, 5.0)
	await _moved()
	assert(_in_front(over) and _hidden(main_screen))
	# Dragged there, too, and out again.
	_put(1, 60.0, 10.2)
	await _moved()
	owner.grabbed_node = over
	for case in [[0.0, true], [60.0, false]]:
		_put(0, 0.0, 10.0)
		_put(1, case[0], 10.2)
		for i in ScreenOrder.HELD_FRAMES * 2:
			_in_front(over)
			await physics_frame
			await process_frame
		assert(_in_front(over) == case[1])
	owner.grabbed_node = null
	# Worked out only when something has moved.
	await _moved()
	for i in 6:
		_in_front(over)
		await physics_frame
		await process_frame
	var last := ScreenOrder._worked_out
	for i in 6:
		_in_front(over)
		await process_frame
	assert(ScreenOrder._worked_out == last)
	# Looked at in the very frame it moved, before the pointer could meet it there.
	for case in [[0.0, true], [60.0, false]]:
		await process_frame
		_put(1, case[0], 10.2)
		_in_front(over)
		for i in 4:
			await physics_frame
			await process_frame
			_in_front(over)
		assert(_in_front(over) == case[1], "Settled: %s" % [case])
	# By the workspace's centre: from one side only the head sees past the main screen.
	var stability := WorkspaceStability.new(owner)
	stability.centre = Transform3D.IDENTITY
	owner.workspace_stability = stability
	_put(1, 0.0, 13.0, Vector2(18, 10.1))
	await _moved()
	assert(_in_front(over))
	owner.xr_camera.global_position = Vector3(6, 0, -3)
	_put(1, 0.0, 13.0, Vector2(18.0, 10.12))
	await _moved()
	assert(_in_front(over), "Wherever the head is")
	owner.xr_camera.global_position = Vector3.ZERO
	owner.workspace_stability = null
	# Of two others the smaller, but not one that would only hide the other.
	_two_others()
	var front := _put(0, 0.0, 10.0)
	var behind := _put(1, 0.0, 10.2, Vector2(6, 3.4))
	await _moved()
	assert(_in_front(behind))
	_put(1, 0.0, 10.2)
	await _moved()
	assert(_in_front(front))
	owner.primary_screen = owner.screens[0]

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
	_two_others()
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
	owner.primary_screen = owner.screens[0]

## The menu open above a screen is over the one behind it all over, also between the
## buttons, whichever surface is met first; closed, it leaves that one alone.
func _test_open_menu() -> void:
	var front := _put(0, 0.0, 10.0)
	for away in [9.7, 9.95, 10.05, 10.3]:
		var above := _put(1, 0.0, away, Vector2(14.17, 7.97), 7.97)
		await _moved()
		var roles := {}
		for x in 24:
			for y in [-0.12, -0.09, -0.05, -0.02]:
				var at := _at(front, (x + 0.5) / 24.0 - 0.5, y)
				_aim(at)
				owner.screen_shortcuts.reveal_browser(front)
				for i in 2: _frame()
				for i in 2: await physics_frame
				owner.screen_shortcuts.reveal_browser(front)
				var hit := _frame()
				assert(hit.screen == front and hit.role in [&"screen_tab", &"grab_bar"], "%s %s %s %s" % [away, x, y, hit.role])
				roles[hit.action] = true
		assert(roles.has(&"hover") and roles.size() > 2, "Its buttons are still there: %s" % [roles.keys()])
		if away < 9.9:
			await _moved()
			assert((await _hit(_at(front, 0.3, -0.05))).screen == above)
	# Closed, it comes up over what sticks out above of a covered screen, whichever is met
	# first; the other's own menu further up. As on a Quest 3, that one tipped and nearer.
	front = _put(0, 0.0, 9.45, Vector2(15.5, 8.72))
	var tipped := _put(1, 0.0, 9.04, Vector2(15.5, 8.72), 0.5)
	tipped.rotate_x(deg_to_rad(9.3))
	await _moved()
	assert(_in_front(front))
	for x in [-0.4, 0.0, 0.35]:
		for y in [-0.01, -0.05, -0.1]:
			await _moved()
			assert((await _settle(_at(front, x, y))).screen == front and owner.screen_shortcuts.browser_screen == front, "Its menu comes up: %s %s" % [x, y])
		await _moved()
		assert((await _settle(_at(front, x, -0.16))).screen == tipped and owner.screen_shortcuts.browser_screen == tipped, "And the other's: %s" % x)
	# From there down to its bar, which is where the front one's strip is: it can be got out.
	await _moved()
	await _settle(_at(front, 0.0, -0.16))
	var its_bar := await _hit(_at(tipped, 0.0, -ScreenTabStrip.BAR_ABOVE))
	assert(its_bar.screen == tipped and its_bar.role == &"grab_bar", "%s" % [its_bar])
	# One that stands above by itself keeps its picture, down to its lower edge.
	var alone := _put(1, 0.0, 9.2, Vector2(15.5, 8.72), 8.75)
	await _moved()
	assert((await _settle(_at(front, 0.3, -0.05))).screen == alone and owner.screen_shortcuts.browser_screen == null)
	front = _put(0, 0.0, 10.0)
	# Between the two menus' surfaces and its own picture nothing changes.
	assert((await _hit(_local(front, 0.1, 0.1))).screen == front)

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
	_two_others()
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
	owner.primary_screen = owner.screens[0]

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
	# The main screen in front of both: one comes out, and with that moved off so does the next.
	assert(not _hidden(middle) and _hidden(third))
	_put(1, -100.0, 10.0)
	await _moved()
	assert(not _hidden(middle) and not _hidden(third) and _hidden(owner.screens[0]))
