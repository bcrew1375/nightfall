extends "res://test/test_stick_while_held.gd"
## Resizing a screen by a corner off the grid: it goes round the viewer.

func _run() -> void:
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	await _test_goes_round()
	_test_from_the_largest()
	owner.free()
	print("All resize round viewer tests passed")
	quit()

## Off the grid a screen keeps its distance and its angle to the viewer as it is
## resized, by any corner, and the dragged corner stays under the pointer.
func _test_goes_round() -> void:
	var screen: VRScreen = owner.screens[1]
	var aside_most := 0.0
	var asides := [Basis(), Basis.from_euler(Vector3(0.1, 0.4, 0.2))]
	for aside: Basis in asides:
		for curve in [0, 1]:
			for index in 4:
				await _place()
				screen.curvature = curve
				screen.mesh_size = Vector2(4, 2.25)
				screen.global_position = Vector3(0, 0, -7)
				screen.global_basis = aside
				screen.note_own_turn(Basis())
				screen._rebuild_resized()
				var to_viewer := screen.global_basis.inverse() * screen.global_position.normalized()
				var turn := screen.own_turn
				var pinned := screen.to_global(screen.corner_surface_point(3 - index)).normalized()
				var corner := screen.to_global(screen.corner_surface_point(index))
				var hand_at := Vector3(0.2, -0.3, -0.3)
				var ray := (corner - hand_at).normalized()
				var axis := (screen.global_position - screen.to_global(screen.corner_surface_point(3 - index))).cross(-ray).normalized()
				screen.begin_corner_resize()
				screen.corner_limits = Vector2(1.75, 28)
				var last := screen.mesh_size.x
				var sizes := []
				for step in 121:
					# Out, and past where it can follow, then back in.
					var angle := sin(PI * step / 120.0) * 0.9
					var pointed := ray.rotated(axis, angle)
					screen.apply_corner_resize(hand_at, pointed, index, 16.0 / 9.0)
					assert(absf(screen.global_position.length() - 7.0) < 0.001, "As far away")
					assert((screen.global_basis.inverse() * screen.global_position.normalized()).distance_to(to_viewer) < 0.001, "At the same angle")
					assert(screen.own_turn.angle_to(turn) < 0.01)
					if curve == 0: assert(screen.mesh.size == screen.mesh_size, "Drawn at that size")
					var seen := screen.to_global(screen.corner_surface_point(3 - index)).normalized()
					assert(seen.distance_to(pinned) < 0.002, "The other corner is seen in the same place")
					assert(absf(screen.mesh_size.x - last) < 2.0, "No jump: %s to %s" % [last, screen.mesh_size.x])
					last = screen.mesh_size.x
					sizes.append(last)
					if curve == 0 and screen.mesh_size.x < 27.9:
						var dragged := (screen.to_global(screen.corner_surface_point(index)) - hand_at).normalized()
						aside_most = maxf(aside_most, dragged.angle_to(pointed))
				assert(sizes.max() > 8.0, "It grew: %s" % sizes.max())
				assert(absf(last - 4.0) < 0.05, "Back as it was: %s" % last)
				screen.end_corner_resize()
	print("Most the corner was from the pointer: %.1f degrees" % rad_to_deg(aside_most))
	assert(rad_to_deg(aside_most) < 10.0, "Under the pointer, as far as its shape allows")
	screen.curvature = 0
	screen.global_basis = Basis()
	screen.own_turn = Quaternion.IDENTITY
	screen.mesh_size = Vector2(8, 4.5)
	screen._rebuild_resized()

## Taken hold of at its largest, and with the pointer swept past that and back, it
## shrinks and grows evenly, and keeps still while the hand does.
func _test_from_the_largest() -> void:
	var screen: VRScreen = owner.screens[1]
	screen.own_turn = Quaternion.IDENTITY
	for curve in 3:
		for distance in [1.5, 3.1, 7.0]:
			for index in [1, 2]:
				for hand_at: Vector3 in [Vector3(0.25, -0.35, -0.35), Vector3(-0.2, -0.5, 0.0)]:
					screen.curvature = curve
					screen.global_transform = Transform3D(Basis(), Vector3(0, 0, -distance))
					var limits := ReachLimit.width_limits(16.0 / 9.0, distance)
					screen.mesh_size = Vector2(limits.y, limits.y * 9.0 / 16.0)
					screen._rebuild_resized()
					var corner := screen.to_global(screen.corner_surface_point(index))
					var ray := (corner - hand_at).normalized()
					var axis := (screen.global_position - corner).cross(ray).normalized()
					var said := "curve %s, %s m, corner %s, hand %s" % [curve, distance, index, hand_at]
					screen.begin_corner_resize()
					screen.corner_limits = limits
					var widths := []
					for step in 100:
						# Past it a little, then in, then held still.
						var angle := -0.1 * sin(PI * step / 20.0) if step < 20 else minf((step - 20) * 0.012, 0.8)
						screen.apply_corner_resize(hand_at, ray.rotated(axis, -angle), index, 16.0 / 9.0)
						widths.append(screen.mesh_size.x)
					screen.end_corner_resize()
					assert(widths[19] > limits.y * 0.95, "%s: still at its largest, not %s" % [said, widths[19]])
					for i in range(21, 100):
						assert(widths[i] <= widths[i - 1] + 0.002 * distance, "%s: it only shrinks: %s to %s" % [said, widths[i - 1], widths[i]])
						assert(widths[i - 1] - widths[i] < 0.2 * distance, "%s: no jump: %s to %s" % [said, widths[i - 1], widths[i]])
					assert(widths[99] < limits.y * 0.8 and widths[99] > limits.x * 1.5, "%s: %s" % [said, widths[99]])
					assert(absf(widths[99] - widths[92]) < 0.001 * distance, "%s: still while the hand is" % said)
	screen.curvature = 0
	screen.global_basis = Basis()
	screen.own_turn = Quaternion.IDENTITY
	screen.mesh_size = Vector2(8, 4.5)
	screen._rebuild_resized()
