extends "res://test/test_stick_while_held.gd"
## A corner is taken with the grip as with the trigger, and resizes the screen the same.

func _run() -> void:
	Engine.physics_ticks_per_second = 1000
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	hand = Hand.new()
	owner.add_child(hand)
	owner.right_hand = hand
	await _test_same_as_trigger()
	await _test_other_button()
	await _test_not_then()
	owner.free()
	print("All grip corner tests passed")
	quit()

func _step(trigger: bool, grip: bool) -> void:
	_frame(trigger, grip)
	if owner.grabbed_corner_idx >= 0: hands.handle_corner_resize()

## Of where the pointer can take it, which lies outside the drawn corner.
func _middle(screen: VRScreen, corner: int) -> Vector3:
	return screen.corner_handles[corner].find_children("*", "CollisionShape3D", true, false)[0].global_position

func _fresh(screen: VRScreen, corner: int) -> void:
	for i in 3: _step(false, false)
	assert(owner.grabbed_corner_idx == -1 and owner.grabbed_node == null)
	await _place()
	# Clear of each other: a covered corner can't be taken.
	owner.screens[1].global_transform = Transform3D(Basis(Vector3.UP, -2.0), Basis(Vector3.UP, -2.0) * Vector3(0, 0, -7))
	screen.mesh_size = Vector2(8, 4.5)
	screen.mesh.size = screen.mesh_size
	screen.set_collision_flat()
	screen.update_corner_positions()
	await process_frame
	for i in 2: await physics_frame
	owner.stream_backend.clicks.clear()
	assert((await _settle(_middle(screen, corner))).role == &"corner")

func _test_same_as_trigger() -> void:
	for screen: VRScreen in owner.screens:
		for corner in 4:
			var results := []
			for grip in [false, true]:
				await _fresh(screen, corner)
				for chord in [0, 1]: owner.settings.double_click_mode = chord
				_step(not grip, grip)
				assert(owner.grabbed_corner_idx == corner and owner.grabbed_corner_screen == screen, "%s %s" % [corner, grip])
				assert(owner.grabbed_node == null)
				var start := owner.hand_raycast.global_transform
				var outwards: Vector3 = screen.corner_handles[corner].global_position - screen.global_position
				var aim: Vector3 = screen.corner_handles[corner].global_position + outwards * 0.2
				for i in 20:
					owner.hand_raycast.global_transform = start.interpolate_with(Transform3D(Basis.looking_at(aim), Vector3.ZERO), i / 19.0)
					_step(not grip, grip)
					assert(owner.grabbed_corner_idx == corner, "Held on to")
				assert(hands.tab_drag_title() == XRInteraction.width_label(screen.mesh_size.x))
				hand.stick.y = 0.0
				_step(not grip, grip)
				hand.stick.y = 1.0
				var before := screen.mesh_size.x
				_step(not grip, grip)
				assert(screen.mesh_size.x > before, "The thumbstick too")
				hand.stick.y = 0.0
				results.append([screen.mesh_size, screen.global_transform])
				var saves: int = owner.state_manager.saves
				_step(false, false)
				assert(owner.grabbed_corner_idx == -1 and owner.grabbed_corner_screen == null and owner.state_manager.saves == saves + 1)
				assert(owner.stream_backend.clicks.is_empty())
			assert(results[0][0].x > 8.5 and results[0][0].is_equal_approx(results[1][0]), str(results))
			assert(results[0][1].is_equal_approx(results[1][1]))

## Each holds what it took: the other one neither lets go of it nor clicks.
func _test_other_button() -> void:
	var screen: VRScreen = owner.screens[1]
	for chord in [0, 1]:
		owner.settings.double_click_mode = chord
		for grip in [false, true]:
			await _fresh(screen, 3)
			_step(not grip, grip)
			for i in 3: _step(true, true)
			assert(owner.grabbed_corner_idx == 3)
			OS.delay_msec(90)
			_step(true, true)
			_aim(screen.global_position) # The other one is held on, over the picture.
			for i in 4: _step(grip, not grip)
			assert(owner.grabbed_corner_idx == -1 and owner.grabbed_node == null)
			# Nor does it take anything it comes to before it is let go.
			for at in [_middle(screen, 2), screen.grab_bar.global_position]:
				_aim(at)
				for i in 3:
					_step(grip, not grip)
					await physics_frame
				assert(PointerTarget.resolve(owner.hand_raycast.get_collider()).role in [&"corner", &"grab_bar"])
				assert(owner.grabbed_corner_idx == -1 and owner.grabbed_node == null)
			assert(owner.stream_backend.clicks.is_empty(), "%s %s %s" % [chord, grip, owner.stream_backend.clicks])
	owner.settings.double_click_mode = 0

func _test_not_then() -> void:
	var screen: VRScreen = owner.screens[1]
	await _fresh(screen, 3)
	for case in ["bumpers", "locked", "room", "dragging"]:
		if case == "bumpers": owner.controller_mapper.on = true
		if case == "locked": owner.settings.secondary_screens_locked = true
		if case == "room": screen.room_held = true
		if case == "dragging": owner.was_clicking = true
		if case != "bumpers": assert(not hands.can_grip_corner(screen), case)
		if case != "dragging":
			_step(false, true)
			assert(owner.grabbed_corner_idx == -1, case)
		owner.controller_mapper.on = false
		owner.settings.secondary_screens_locked = false
		screen.room_held = false
		owner.was_clicking = false
		for i in 3: _step(false, false)
		assert(owner.stream_backend.clicks.is_empty(), case)
	# Held as a right-click from elsewhere, it isn't taken in passing.
	_aim(Vector3(0, 30, -4))
	_step(false, true)
	_aim(_middle(screen, 3))
	for i in 3: _step(false, true)
	assert(owner.grabbed_corner_idx == -1)
