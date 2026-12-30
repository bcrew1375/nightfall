extends "res://test/test_screen_around.gd"
## Around You: dragging the main screen takes along those attached to it, edge to edge with
## it or with another one that is, and leaves the others where they are.

func _run() -> void:
	_test_touching()
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	owner.add_child(owner.xr_origin)
	hand = Hand.new()
	owner.add_child(hand)
	owner.right_hand = hand
	stability = WorkspaceStability.new(owner)
	owner.workspace_stability = stability
	for i in 2: _add_screen()
	await _test_which()
	await _test_dragging()
	await _test_brought_back()
	await _test_other_shapes()
	owner.free()
	print("All attached screen tests passed")
	quit()

func _add_screen() -> void:
	var screen: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
	screen.main = owner
	screen.curvature = 0
	owner.add_child(screen)
	screen.create_corner_handles()
	screen._comp_cyl_radius = 1000.0
	owner.screens.append(screen)
	var menu := ScreenTabStrip.new(owner, screen, Strip.FakeBrowser.new())
	var viewport := SubViewport.new()
	root.add_child(viewport)
	menu.attach(screen, viewport)
	owner.screen_sources.menus[screen] = menu

## Lined up in any way it touches, also once they are turned and moved as one piece; with a
## gap, or over the other one, it doesn't.
func _test_touching() -> void:
	var moved := Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.BACK, 0.4), Vector3(0.3, -0.4, -0.5))
	var seen := func(pose: Transform3D, size: Vector2, curvature: int) -> Dictionary: return ScreenSnap.neighbour(1, pose, size, curvature)
	for curvature in 3:
		for size in [Vector2(4, 2.25), Vector2(11.7, 6.6), Vector2(15.6, 8.8)]:
			for small: Vector2 in [size, size * 0.7]:
				for height in [0.0, 0.15, -0.3]:
					var other := _other(Vector3(0.4, height, 9.6), size, curvature)
					var snap := ScreenSnap.new(small, curvature)
					var middles := [[ScreenSnap.BEFORE, ScreenSnap.MIDDLE], [ScreenSnap.AFTER, ScreenSnap.MIDDLE], [ScreenSnap.BEFORE, ScreenSnap.LOW],
						[ScreenSnap.AFTER, ScreenSnap.HIGH], [ScreenSnap.MIDDLE, ScreenSnap.BEFORE], [ScreenSnap.MIDDLE, ScreenSnap.AFTER], [ScreenSnap.LOW, ScreenSnap.AFTER]]
					for kinds in middles:
						for away in [9.6, 7.0]:
							var pose := snap.spot(other, kinds[0], kinds[1], away, away == 7.0)
							# So large that it overlaps from overhead too, level with a side: that isn't one piece.
							if kinds[0] != ScreenSnap.MIDDLE and not snap._no_room.is_empty(): continue
							var what := "%s %s from %s, curved %d, %s up, %s m" % [kinds, small, size, curvature, height, away]
							var beside: Dictionary = seen.call(pose, small, curvature)
							assert(ScreenSnap.touching(other, beside) and ScreenSnap.touching(beside, other), what)
							if away == 9.6: assert(ScreenSnap.touching(seen.call(moved * _pose_of(other), size, curvature), seen.call(moved * pose, small, curvature)), "Moved: " + what)
							# Dragged clear of it, or a good way over it.
							var way := Vector2(0, 1 if kinds[1] == ScreenSnap.AFTER else -1) if kinds[1] in [ScreenSnap.BEFORE, ScreenSnap.AFTER] \
								else Vector2(1 if kinds[0] == ScreenSnap.AFTER else -1, 0)
							for off in [0.12, -0.12]:
								var place: Vector3 = ScreenSnap.place_of(pose.origin) + Vector3(way.x, way.y, 0) * (off + (0.17 * way.y * way.y if off > 0 else 0.0))
								if absf(place.y) > 1.2: continue
								if off < 0 and way.y != 0 and (curvature > 0 or size.x > 5.0): continue # Large ones may meet in the middle.
								assert(not ScreenSnap.touching(other, seen.call(ScreenSnap.transform_at(place), small, curvature)), "Not at %s: %s" % [off, what])
	# Behind the viewer, right over the other, or well away from it.
	var one := _other(Vector3(0, 0, 7), Vector2(4, 2.25), 0)
	for at in [Vector3(PI, 0, 7), Vector3(0, 0, 7), Vector3(0, 0, 8), Vector3(1.2, 0, 7), Vector3(0, 1.0, 7), Vector3(0.2, 0.1, 7)]:
		assert(not ScreenSnap.touching(one, _other(at, Vector2(4, 2.25), 0)), "%s" % at)

## The main screen, one attached to it on the right, a third to that one, and a loose one on the left.
func _lay_out(size := Vector2(4, 2.25), curvature := 0) -> void:
	await _fresh(size)
	for i in 4:
		owner.screens[i].curvature = curvature
		owner.screens[i].own_turn = Quaternion.IDENTITY
	owner.screens[3].global_transform = ScreenSnap.transform_at(Vector3(1.7, 0.1, 8))
	owner.screens[0].global_transform = ScreenSnap.transform_at(Vector3(0, 0.05, 7))
	_around()
	for i in [1, 2]:
		var others := ScreenSnap.others_of([owner.screens[i - 1]], null, Vector3.ZERO)
		var snap := ScreenSnap.new(owner.screens[i].framed_size(), curvature)
		owner.screens[i].global_transform = snap.spot(others[0], ScreenSnap.BEFORE, ScreenSnap.MIDDLE, 7.0)
	for screen in owner.screens:
		screen.grid_mode = true
		screen.apply_curvature()
	owner.settings.secondary_screens_locked = false
	for i in 2: await physics_frame

func _attached() -> Array: return ScreenPlacementController.attached(owner).map(func(screen): return owner.screens.find(screen))

func _test_which() -> void:
	for curvature in 3:
		await _lay_out(Vector2(4, 2.25), curvature)
		assert(_attached() == [1, 2], "%s" % [_attached()])
	# Taken away from between, the one beyond it isn't attached either.
	owner.screens[1].global_transform = ScreenSnap.transform_at(Vector3(-0.2, 1.0, 7))
	assert(_attached().is_empty())
	await _lay_out()
	owner.screens[1].grid_mode = false # As the grip leaves one, even if it happens to touch.
	assert(_attached().is_empty())
	await _lay_out()
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	assert(_attached().is_empty(), "Only in Around You")

## By either button, and whichever way it goes.
func _test_dragging() -> void:
	for trigger in [true, false]:
		for locked in [false, true]:
			await _lay_out()
			owner.settings.secondary_screens_locked = locked
			var primary: VRScreen = owner.screens[0]
			var together := owner.screens.map(func(screen): return primary.global_transform.affine_inverse() * screen.global_transform)
			var loose: Transform3D = owner.screens[3].global_transform
			var start := await _take_from(Vector3(0.2, -0.4, -0.1), primary, trigger)
			for i in 60:
				var turn := Basis(Vector3.UP, -i * 0.006) * Basis(Vector3.RIGHT, i * 0.003) * (Basis() if trigger else Basis(start.basis.z.normalized(), i * 0.006))
				owner.hand_raycast.global_transform = Transform3D(turn * start.basis, start.origin)
				_frame(trigger, not trigger)
			for i in 40: _frame(trigger, not trigger)
			_let_go()
			assert(primary.global_position.distance_to(Vector3(0, 0, -7)) > 1.0)
			assert(absf(_from_centre(primary).x - 7.0) < 0.001, "As far away: %s" % _from_centre(primary))
			for i in [1, 2]: assert((primary.global_transform.affine_inverse() * owner.screens[i].global_transform).is_equal_approx(together[i]), "As one piece: %d, trigger %s" % [i, trigger])
			if locked: assert(owner.screens[3].global_position.distance_to(loose.origin) > 1.0, "A locked one can't be left behind")
			else: assert(owner.screens[3].global_transform == loose, "This one stays")
			assert(_attached() == [1, 2], "Still: %s" % [_attached()])

## Turned by the grip with those attached to it, all are brought back: the group straight and
## in one piece, the loose one where it was beside the main screen before that turn.
func _test_brought_back() -> void:
	for how in ["recentre", "reset"]:
		var results := []
		for twist in [0.0, 0.4]:
			await _lay_out()
			owner.state_manager = Saving.new(owner)
			var primary: VRScreen = owner.screens[0]
			var together: Transform3D = primary.global_transform.affine_inverse() * owner.screens[2].global_transform
			if twist > 0.0:
				var at := primary.global_transform
				var start := await _take_from(Vector3.ZERO, primary, false)
				# About the middle of the screen, so that only the turn is left to undo.
				var about := Transform3D(Basis(), at.origin) * Transform3D(Basis(at.basis.z, twist), Vector3.ZERO) * Transform3D(Basis(), -at.origin)
				for i in 40:
					owner.hand_raycast.global_transform = about * start
					for settle in 3: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
					_frame(false, true)
				_let_go()
				assert(primary.global_basis.y.angle_to(Vector3.UP) > 0.3, "Twisted")
				assert(primary.own_turn != Quaternion.IDENTITY)
				primary.global_position = at.origin
				for i in [1, 2]: owner.screens[i].global_position += at.origin - primary.global_position
			var viewer := Transform3D(Basis(), Vector3.ZERO)
			owner.xr_camera.global_transform = viewer
			if how == "recentre": stability._recentre(Transform3D.IDENTITY, viewer, viewer)
			else: stability.reset_to_viewer()
			assert(ScreenGrab.roll_of(primary.global_basis) < 0.001, "Level again")
			assert((primary.global_transform.affine_inverse() * owner.screens[2].global_transform).origin.distance_to(together.origin) < 0.1, "%s: still one piece" % how)
			assert(_attached() == [1, 2], "%s: %s" % [how, _attached()])
			results.append(owner.screens[3].global_transform)
		assert(results[0].origin.distance_to(results[1].origin) < 0.35 and results[0].basis.y.angle_to(results[1].basis.y) < 0.05, "%s: %s" % [how, results])
	owner.state_manager = Routing.State.new()

## The other grid shapes, and Grid Mode off, are as they were: the trigger takes all of them.
func _test_other_shapes() -> void:
	for shape in ScreenPlacementGrid.Shape.AROUND + 1:
		await _lay_out()
		if shape == ScreenPlacementGrid.Shape.AROUND: owner.settings.grid_mode_enabled = false
		else: owner.settings.placement_grid_shape = shape
		for screen in owner.screens: screen.grid_mode = screen != owner.screens[3]
		assert(owner.placement_grid.taken_along(false) == owner.screens.slice(1), "Shape %d" % shape)
		var by_grip: Array = owner.placement_grid.taken_along(true)
		assert(owner.screens[3] not in by_grip and (shape != ScreenPlacementGrid.Shape.AROUND or by_grip.is_empty()))
