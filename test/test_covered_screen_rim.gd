extends "res://test/test_pointer_follows_front.gd"

# What sticks out past the edge of a screen from another one it covers doesn't get in the
# way of its side bars and menu.

func _run() -> void:
	Engine.physics_ticks_per_second = 1000
	await _set_up()
	controls._scene_root = owner
	await _test_rim()
	owner.free()
	print("All covered_screen_rim tests passed")
	quit()

## As on a Quest 3: another screen almost wholly behind the main one, turned a little, sticks
## out by a rim. The main screen's side bars and menu come up and stay over that.
func _test_rim() -> void:
	_two_others() # Behind the main screen it would come in front.
	var front := _put(0, 0.1, 9.75, Vector2(14.17, 7.97), 1.2)
	var bars: SideGrabBars = owner.screen_shortcuts.side_bars
	for case in [[-0.4, 10.0, 1.6], [-1.8, 10.0, 1.6], [-2.5, 9.6, 0.0], [2.5, 9.9, -1.6], [0.1, 9.3, 0.0]]:
		var back := _put(1, case[0], case[1], Vector2(14.17, 7.97), 1.36)
		back.rotate_object_local(Vector3.BACK, deg_to_rad(case[2]))
		await _moved()
		for side: int in [-1, 1]:
			for across in [SideGrabBars.BAR_OFFSET, 0.53]:
				for up in [0.0, 0.02, -0.02]:
					var at := front.to_global(SideGrabBars.surface_point(front, side * across * front.mesh_size.x, up * front.mesh_size.x))
					await _settle(at)
					for i in 24:
						var hit := _frame()
						if i % 10 == 0: await physics_frame
						assert(bars.side == side and bars.screen == front, "%s %s %s %s" % [case, side, across, up])
						assert(hit.role == &"grab_bar" and hit.screen == front and hit.action == SideGrabBars.ACTION, "%s %s" % [case, hit.role])
			await _moved()
		# Above it, whichever surface is met first.
		var above := await _hit(front.to_global(Vector3(3.0, front.mesh_size.y * 0.5 + 0.1, 0)))
		assert(above.screen == front and above.role == &"screen_tab", "%s %s" % [case, above.role])
	# The covered one's own side bar stays away, though its strip sticks out furthest.
	var covered := _put(1, -1.8, 10.0, Vector2(14.17, 7.97), 1.2)
	await _moved()
	await _settle(covered.to_global(SideGrabBars.surface_point(covered, -0.54 * covered.mesh_size.x, 0.0)))
	assert(bars.side == 0 or bars.screen == front)
	# One above the main screen, a little nearer, isn't taken for the main one's menu.
	var above := _put(1, 0.0, 9.6, Vector2(14.17, 7.97), 1.2 + 7.9)
	await _moved()
	var low := await _hit(above.to_global(Vector3(3.0, -above.mesh_size.y * 0.5 + 0.1, 0)))
	assert(low.screen == above and low.role == &"screen", str(low.role))
	# A screen beside it that is only partly covered still keeps the bar away, and its clicks.
	for yaw in [-20.0, -45.0]:
		for away in [9.5, 10.0]:
			var beside := _put(1, yaw, away, Vector2(14.17, 7.97), 1.2)
			await _moved()
			var hit := await _settle(front.to_global(SideGrabBars.surface_point(front, -0.52 * front.mesh_size.x, 0.0)))
			assert(bars.side == 0 and hit.screen == beside and hit.role == &"screen", "%s %s" % [yaw, away])
