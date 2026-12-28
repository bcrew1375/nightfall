extends SceneTree
## Dragging a screen by its bar: it stays under the pointer.

const VIEWER := Vector3(0, 1.2, 0)

func _aim(position: Vector3, point: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(point - position), position)

## How far the grabbed point is from the pointer's line.
func _off_pointer(pose: Transform3D, local: Vector3, hand: Transform3D) -> float:
	var to := pose * local - hand.origin
	return to.cross(-hand.basis.z.normalized()).length()

func _init() -> void:
	var hand_at := Vector3(0.2, 1.0, -0.3)
	for distance in [2.0, 11.0]:
		var bar := Vector3(0.1, -distance * 0.35, 0)
		var screen := Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -distance))
		var hand := _aim(hand_at, screen * bar)
		var grab := ScreenGrab.new(screen, screen * bar, hand, VIEWER)
		# Grabbing alone moves nothing.
		var still := grab.pose(hand, VIEWER, 1.0, 20.0)
		assert(still.origin.distance_to(screen.origin) < 0.05 * distance, "Picking a screen up doesn't move it")
		# Turning the wrist, near or far: the grabbed point keeps to the pointer.
		for turn in [Vector2(0.5, 0), Vector2(-0.8, 0.2), Vector2(0, 0.6), Vector2(1.4, -0.1)]:
			var aimed := Transform3D(Basis(Vector3.UP, turn.x) * hand.basis * Basis(Vector3.RIGHT, turn.y), hand_at)
			var pose := grab.pose(aimed, VIEWER, 1.0, 20.0)
			assert(_off_pointer(pose, bar, aimed) < 0.02 * distance, "The grabbed point stays under the pointer")
			var away := pose.origin - VIEWER
			assert(absf(wrapf(pose.basis.get_euler().y - atan2(-away.x, -away.z), -PI, PI)) < 0.02, "It turns to face the viewer")
			assert(absf(pose.basis.get_euler().x - ScreenGrab.elevation(pose.origin, VIEWER)) < 0.02, "and tilts to")

	# A tilt set earlier is kept.
	var tilted := Transform3D(Basis.from_euler(Vector3(0.3, 0, 0)), Vector3(0, 1.2, -4))
	var on_tilted := _aim(hand_at, tilted.origin)
	assert(absf(ScreenGrab.new(tilted, tilted.origin, on_tilted, VIEWER).pose(on_tilted, VIEWER, 1.0, 20.0).basis.get_euler().x - 0.3) < 0.001)

	# Pushing and pulling, a small shift that isn't one, and the limits.
	var ahead := Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -5))
	var level := _aim(Vector3(0, 1.2, 0), ahead.origin)
	var grab := ScreenGrab.new(ahead, ahead.origin, level, VIEWER)
	var shift := func(metres: float) -> float:
		return -grab.pose(level.translated(Vector3(0, 0, -metres)), VIEWER, 1.0, 20.0).origin.z
	assert(absf(shift.call(0.02) - 5.0) < 0.05)
	assert(absf(shift.call(0.13) - 6.33) < 0.05)
	assert(shift.call(3.0) <= 20.001, "Never out of reach")
	assert(shift.call(2.9) < 19.0, "Pulling back from the limit answers at once")
	assert(shift.call(0.0) >= 0.999, "Never into the viewer")

	# On a grid surface the depth is the surface's: sliding along a wall 10 m
	# ahead keeps up with the pointer instead of lagging behind it.
	var wall := Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -10))
	var start := _aim(Vector3(0, 1.2, 0), wall.origin)
	var sliding := ScreenGrab.new(wall, wall.origin, start, VIEWER)
	var turned := Transform3D(Basis(Vector3.UP, deg_to_rad(-40.0)), Vector3(0, 1.2, 0))
	var x := 0.0
	for frame in 30:
		x = sliding.pose(turned, VIEWER, 1.0, 20.0).origin.x
		sliding.settle(Transform3D(Basis.IDENTITY, Vector3(x, 1.2, -10)), turned)
	assert(absf(x - 10.0 * tan(deg_to_rad(40.0))) < 0.1, "Under the pointer on the wall")

	# The choice is off until turned on, and remembered.
	var settings := AppSettings.new()
	assert(not settings.move_screens_together)
	settings.move_screens_together = true
	var config := ConfigFile.new()
	SettingsPersistence.write_app(config, settings)
	var restored := AppSettings.new()
	SettingsPersistence.read_app(config, restored, true, [0, 1, 2])
	assert(restored.move_screens_together)
	print("All screen_grab tests passed")
	quit()
