extends "res://test/test_top_grab_bar.gd"
## The grab bars beside a screen: only while the strip there is pointed at, only
## where nothing else is, and that they do what the lower one does.

const MIDDLE := SideGrabBars.BAR_OFFSET
var bars: SideGrabBars

## A point beside a screen: widths from its middle, and metres up.
func _beside(screen: VRScreen, x: float, y := 0.0) -> Vector3:
	return screen.to_global(SideGrabBars.surface_point(screen, x * screen.mesh_size.x, y))

func _pose(screen: VRScreen, turn: float, distance := 7.0, up := 0.0) -> void:
	var basis := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, up)
	screen.global_transform = Transform3D(basis, basis * Vector3(0, 0, -distance))
	screen.own_turn = Quaternion.IDENTITY

func _rest() -> void:
	_aim(Vector3(0, 30, 1))
	for i in 60: _frame()
	for i in 2: await physics_frame
	assert(bars.side == 0)

func _shows(screen: VRScreen, side: int) -> bool:
	for i in 2: await physics_frame
	var hit := await _settle(_beside(screen, side * MIDDLE))
	var shown: bool = hit.action == SideGrabBars.ACTION and hit.screen == screen and bars.side == side
	assert(shown or bars.side == 0)
	await _rest()
	return shown

func _run() -> void:
	await _set_up()
	bars = owner.screen_shortcuts.side_bars
	await _test_empty_space()
	await _test_strip()
	await _test_not_during_a_press()
	await _test_side_drag()
	await _test_curved()
	owner.free()
	print("All side grab bar tests passed")
	quit()

func _test_empty_space() -> void:
	var one: VRScreen = owner.screens[0]
	var two: VRScreen = owner.screens[1]
	# Well apart, touching, overlapping in front, overlapping behind.
	for case in [[-1.6, 7.0, true], [-1.045, 7.0, false], [-0.9, 6.0, false], [-0.7, 12.0, false]]:
		_pose(one, 0.0)
		_pose(two, case[0], case[1])
		assert(await _shows(one, 1) == case[2], "Right of it: %s" % [case])
		assert(await _shows(one, -1), "The other side is free: %s" % [case])
	# Where the controls above another screen open counts as taken.
	_pose(two, -0.9, 7.0, -0.5)
	assert(not await _shows(one, 1))
	# Clear for the hand but not for the eyes, and the other way round.
	_pose(one, 0.0)
	_pose(two, -1.6)
	owner.xr_camera.position = Vector3(0, 0, 0)
	assert(await _shows(one, 1))
	var small := two.mesh_size
	_pose(two, 0.0)
	two.scale = Vector3.ONE * 0.02
	two.global_position = Vector3(1, 0, 0) + (_beside(one, MIDDLE) - Vector3(1, 0, 0)) * 0.5
	assert(await _shows(one, 1), "Out of the way of both")
	owner.xr_camera.position = Vector3(1, 0, 0)
	assert(not await _shows(one, 1), "In the way of the eyes")
	owner.xr_camera.position = Vector3(3, 0, 0)
	two.global_position = _beside(one, MIDDLE, 0.45) * 0.5
	assert(not await _shows(one, 1), "In the way of the hand")
	owner.xr_camera.position = Vector3.ZERO
	two.scale = Vector3.ONE
	assert(small == two.mesh_size)
	# Something coming in the way takes a bar on show away.
	_pose(two, -1.6)
	for i in 2: await physics_frame
	await _settle(_beside(one, MIDDLE))
	assert(bars.side == 1)
	_pose(two, -0.7, 12.0)
	for i in 2: await physics_frame
	for i in SideGrabBars.ROWS * SideGrabBars.RECHECK_FRAMES: _frame()
	assert(bars.side == 0)
	_pose(two, -1.6)
	await _rest()

func _test_strip() -> void:
	var one: VRScreen = owner.screens[0]
	var width := one.mesh_size.x
	# Not on the picture or further out, and only after resting there a moment.
	for x in [0.45, 0.57, -0.57]:
		await _settle(_beside(one, x))
		assert(bars.side == 0, str(x))
	_aim(_beside(one, MIDDLE))
	for i in 4: _frame()
	assert(bars.side == 0, "Passing over it shows nothing")
	# Anywhere along the edge brings it up, in the middle, and keeps it.
	await _settle(_beside(one, MIDDLE, 1.2))
	assert(bars.side == 1 and one == bars.screen)
	var alpha := func() -> float: return bars._panel.get_theme_stylebox("panel").bg_color.a
	assert(is_equal_approx(alpha.call(), 0.05))
	for i in 100:
		_frame()
		assert(bars.side == 1)
	assert((await _settle(_beside(one, MIDDLE), 1)).role == &"grab_bar" and is_equal_approx(alpha.call(), 0.15))
	for i in 100:
		_frame()
		assert(bars.side == 1)
	# Drawn upright where it takes hold, inside the atlas and past the picture.
	var panel: Rect2 = bars._panel.get_rect()
	var px := 1536.0 / (width * 1.054)
	assert(is_equal_approx(panel.get_center().x, (width * 0.527 + width * MIDDLE) * px))
	assert(panel.end.x <= 1536.0 and panel.position.x > (width * 1.027) * px)
	assert(panel.size.is_equal_approx(Vector2(ScreenShortcutBar.BAR_HEIGHT_RATIO, ScreenShortcutBar.BAR_WIDTH_RATIO) * width * px))
	assert(is_equal_approx(panel.get_center().y, (width * ScreenTabStrip.TOP_MARGIN_RATIO + one.mesh_size.y * 0.5) * px))
	# Hard by the picture nothing takes hold, nor on it.
	for x in [0.503, 0.49]:
		assert((await _settle(_beside(one, x), 1)).role != &"grab_bar", str(x))
	for y in [-0.5, 0.5]:
		assert((await _settle(_beside(one, SideGrabBars.HIT_RIGHT - 0.002, y), 1)).role == &"grab_bar")
	assert(not owner.screen_shortcuts.controls_are_revealed(one), "It brings up nothing else")
	await _rest()
	# Lock Screens and the welcome desktop window.
	owner.settings.secondary_screens_locked = true
	assert(not await _shows(owner.screens[1], -1) and await _shows(one, 1))
	owner.settings.secondary_screens_locked = false
	assert(await _shows(owner.screens[1], -1))

func _test_not_during_a_press() -> void:
	var one: VRScreen = owner.screens[0]
	for buttons in [[true, false], [false, true]]:
		_aim(_beside(one, MIDDLE))
		for i in 20:
			_frame(buttons[0], buttons[1])
			assert(bars.side == 0 and owner.grabbed_node == null)
		_let_go()
		await _rest()

func _test_side_drag() -> void:
	for screen: VRScreen in owner.screens:
		var other: VRScreen = owner.screens[1 - owner.screens.find(screen)]
		for side: int in [-1, 1]:
			for grip in [false, true]:
				_pose(owner.screens[0], 0.0)
				_pose(owner.screens[1], -1.6)
				for i in 2: await physics_frame
				var hit := await _settle(_beside(screen, side * MIDDLE))
				assert(hit.role == &"grab_bar" and hit.action == SideGrabBars.ACTION)
				var before := screen.global_transform
				var start_other := other.global_transform
				for i in 2: _frame(not grip, grip)
				assert(owner.grabbed_node == screen and hands._screen_grab.free == grip)
				assert(screen.global_transform.is_equal_approx(before), "A press alone moves nothing")
				assert(hands.tab_drag_point().distance_to(_beside(screen, side * MIDDLE)) < 0.05)
				var hand := owner.hand_raycast.global_transform
				# Carried past the other screen, it stays in hand.
				var way := -1.0 if screen == owner.screens[0] else 1.0
				for step in 140:
					owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, way * step * 0.01), Vector3.ZERO) * hand
					_frame(not grip, grip)
					assert(bars.side == side and bars.screen == screen)
				assert(is_equal_approx(bars._panel.get_theme_stylebox("panel").bg_color.a, 0.4))
				assert(screen.global_position.distance_to(before.origin) > 2.0)
				var carries: bool = screen == owner.primary_screen and not grip
				assert(other.global_transform.is_equal_approx(start_other) != carries)
				assert(owner.stream_backend.clicks.is_empty())
				_let_go()
				await _rest()

func _test_curved() -> void:
	var one: VRScreen = owner.screens[0]
	_pose(one, 0.0)
	_pose(owner.screens[1], 2.6)
	owner.settings.grid_mode_enabled = true
	for surface in ["cylinder", "sphere", "sphere above"]:
		if surface == "cylinder":
			one._comp_cyl_radius = 7.0
		else:
			one.curvature = 2
			one.surface = ScreenPlacementGrid.Shape.SPHERE
			one.surface_on_cap = true
			one.placement_radius = 7.0
			one.surface_y = 4.0 if surface == "sphere above" else 0.0
			one.surface_lat = one.band_mid()
			one.apply_curvature()
			assert(one.on_sphere())
		if one.on_sphere():
			for i in 4:
				var corner := SideGrabBars.surface_point(one, (-0.5 if i in [0, 2] else 0.5) * one.mesh_size.x, (0.5 if i < 2 else -0.5) * one.mesh_size.y)
				assert(corner.distance_to(one.corner_surface_point(i)) < 0.01, "It goes on from the picture's own edge")
		for i in 2: await physics_frame
		for side in [-1, 1]:
			for at in [[MIDDLE, 0.0], [SideGrabBars.HIT_LEFT + 0.002, 0.45], [SideGrabBars.HIT_RIGHT - 0.002, -0.45]]:
				var point := _beside(one, side * at[0], at[1])
				assert((await _settle(point)).action == SideGrabBars.ACTION, "%s %s %s" % [surface, side, at])
				assert(owner.hand_raycast.get_collision_point().distance_to(point) < 0.05)
			await _rest()
