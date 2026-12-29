extends SceneTree
## Dragging a screen by its bar: it stays under the pointer, on a sphere around
## the viewer.

const VIEWER := Vector3(0, 1.2, 0)
const SHOULDER := VIEWER + Vector3(0.18, -0.2, 0)

func _aim(position: Vector3, point: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(point - position), position)

## A straight arm turned from pointing at `at`: the hand moves with it.
func _arm(at: Vector3, yaw: float, pitch: float) -> Transform3D:
	var aim := Basis(Vector3.UP, yaw) * Basis.looking_at(at - SHOULDER) * Basis(Vector3.RIGHT, pitch)
	return Transform3D(aim, SHOULDER - aim.z * 0.5)

func _init() -> void:
	# A tall screen held by the bar below it, near and far, round and up over the
	# viewer's head: never nearer or further, always squarely facing them, never
	# upside down and never flipping.
	for distance in [2.0, 9.0]:
		var screen := Transform3D(Basis.IDENTITY, VIEWER + Vector3(0, 0, -distance))
		var bar := Vector3(0.1, -distance * 0.45, 0)
		var at := screen * bar
		var grab := ScreenGrab.new(screen, at, _arm(at, 0, 0), VIEWER)
		var last := grab.pose(_arm(at, 0, 0), VIEWER, 1.0, 10.0)
		assert(last.is_equal_approx(screen), "Picking it up doesn't move it")
		var quickest := 0.0
		for path in [Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, -0.6), Vector2(0, 1.2), Vector2(0.3, 1.9), Vector2(-0.8, 2.3), Vector2(0, 2.0), Vector2(1.0, 0.5)]:
			for step in 361:
				var part := sin(PI * step / 360.0)
				var hand := _arm(at, path.x * part, path.y * part)
				var pose := grab.pose(hand, VIEWER, 1.0, 10.0)
				assert(absf(pose.origin.distance_to(VIEWER) - distance) < 0.001 * distance, "As far away wherever it is")
				assert(pose.basis.z.dot((VIEWER - pose.origin).normalized()) > 0.99999, "Squarely facing the viewer")
				assert(pose.basis.y.y > 0.0 and absf(pose.basis.x.y) < 0.001, "Upright, never upside down")
				if path.y < 1.0: assert((pose * bar - hand.origin).cross(-hand.basis.z).length() < 0.002 * distance, "The grabbed point stays under the pointer")
				quickest = maxf(quickest, pose.basis.get_rotation_quaternion().angle_to(last.basis.get_rotation_quaternion()))
				last = pose
			assert(last.origin.distance_to(screen.origin) < 0.01 * distance, "Back where it was: %s %s" % [path, last.origin])
		print("Most the screen turned for a hand turn of 1 degree or so: %.1f degrees" % rad_to_deg(quickest))
		assert(quickest < deg_to_rad(6.0), "No flip overhead")

	# At the limit, sweeping a bent arm to the side and back: the hand comes in on
	# the way out and wanders on the way back. That isn't a pull.
	var far := Transform3D(Basis.IDENTITY, VIEWER + Vector3(0, 0, -10.0))
	var sweep := func(t: float) -> Transform3D:
		var yaw := -1.0 * sin(PI * t)
		var aim := Basis(Vector3.UP, yaw) * Basis.looking_at(far.origin - SHOULDER)
		var forearm := aim * Basis(Vector3.UP, 0.35)
		return Transform3D(aim, SHOULDER - forearm.z * (0.45 - 0.06 * sin(PI * t) - 0.04 * sin(TAU * t)))
	var swept := ScreenGrab.new(far, far.origin, sweep.call(0.0), VIEWER)
	var nearest := 100.0
	for pass_ in 3:
		for step in 181: nearest = minf(nearest, swept.pose(sweep.call(step / 180.0), VIEWER, 1.0, 10.0).origin.distance_to(VIEWER))
	print("Swept three times from 10 m: %.2f m at the nearest" % nearest)
	assert(nearest > 9.8, "Sweeping isn't pulling")
	# A real pull still is one.
	for step in 41: nearest = swept.pose(sweep.call(0.0).translated(Vector3(0, 0, 0.2 * step / 40.0)), VIEWER, 1.0, 10.0).origin.distance_to(VIEWER)
	assert(nearest < 9.0, "Pulled in to %.2f" % nearest)

	# One that was turned aside comes round as it is moved, without a jump.
	var hand_at := Vector3(0.2, 1.0, -0.3)
	var aside := Transform3D(Basis.from_euler(Vector3(0.3, 0.4, 0)), Vector3(0, 1.2, -4))
	var on_aside := _aim(hand_at, aside.origin)
	var turning := ScreenGrab.new(aside, aside.origin, on_aside, VIEWER)
	assert(turning.pose(on_aside, VIEWER, 1.0, 10.0).is_equal_approx(aside))
	var was := aside
	for step in 61:
		var now := turning.pose(Transform3D(Basis(Vector3.UP, step * 0.01) * on_aside.basis, hand_at), VIEWER, 1.0, 10.0)
		assert(now.basis.get_rotation_quaternion().angle_to(was.basis.get_rotation_quaternion()) < 0.06)
		was = now
	assert(was.basis.z.dot((VIEWER - was.origin).normalized()) > 0.999)
	assert(absf(ScreenGrab.roll_of(was.basis)) < 0.02, "and gets no lean from it")

	# The sideways lean left ☰ gave it survives a drag.
	var leaning := Transform3D(Basis.from_euler(Vector3(0, 0, 0.5)), Vector3(0, 1.2, -4))
	var on_leaning := _aim(hand_at, leaning.origin)
	var leaned := ScreenGrab.new(leaning, leaning.origin, on_leaning, VIEWER)
	for step in 61:
		was = leaned.pose(Transform3D(Basis(Vector3.UP, step * 0.01) * on_leaning.basis, hand_at), VIEWER, 1.0, 10.0)
		assert(absf(ScreenGrab.roll_of(was.basis) - 0.5) < 0.001)

	# Another screen comes to lean as the main one does, whatever the grid or the
	# grip had left it with, and without a jump.
	for main_lean in [0.0, 0.3]:
		var crooked := Transform3D(Basis.from_euler(Vector3(0.17, -0.9, 0)) * Basis(Vector3.BACK, -0.18), Vector3(4, 1.2, -1))
		var on_crooked := _aim(hand_at, crooked.origin)
		var beside := ScreenGrab.new(crooked, crooked.origin, on_crooked, VIEWER)
		var main_screen := Basis(Vector3.RIGHT, -0.1) * Basis(Vector3.BACK, main_lean)
		beside.lean_with(main_screen, main_screen)
		was = crooked
		for step in 121:
			var now := beside.pose(Transform3D(Basis(Vector3.UP, step * 0.01) * on_crooked.basis, hand_at), VIEWER, 0.3, 10.0)
			assert(now.basis.get_rotation_quaternion().angle_to(was.basis.get_rotation_quaternion()) < 0.1)
			was = now
		assert(was.basis.z.dot((VIEWER - was.origin).normalized()) > 0.999)
		assert(absf(was.origin.x) < 1.5, "In front, about where the main screen is")
		assert(absf(ScreenGrab.roll_of(was.basis) - main_lean) < 0.03, "Leans like it: %s" % ScreenGrab.roll_of(was.basis))
		assert(was.basis.is_equal_approx(beside.arranged), "With no turn of its own left")

	# A screen closer than the limit stays there, and can only be pushed away.
	for held_by_grip in [false, true]:
		var near := Transform3D(Basis(), Vector3(0, 1.2, -0.6))
		var on_near := _aim(Vector3(0.05, 1.1, -0.3), near.origin)
		var close := ScreenGrab.new(near, near.origin, on_near, VIEWER)
		close.free = held_by_grip
		was = close.pose(on_near, VIEWER, ReachLimit.MIN_SCREEN_DISTANCE, 10.0)
		assert(was.is_equal_approx(near), "Taking hold of it doesn't push it away")
		for step in 30: was = close.pose(on_near.translated(on_near.basis.z * step * 0.002), VIEWER, ReachLimit.MIN_SCREEN_DISTANCE, 10.0)
		assert(absf(was.origin.distance_to(VIEWER) - 0.6) < 0.001, "No closer: %s" % was.origin.distance_to(VIEWER))
		for step in 90: was = close.pose(on_near.translated(-on_near.basis.z * step * 0.002), VIEWER, ReachLimit.MIN_SCREEN_DISTANCE, 10.0)
		assert(was.origin.distance_to(VIEWER) > 0.7, "Away it goes: %s" % was.origin.distance_to(VIEWER))

	# So does one picked up high above the viewer, where only a screen facing
	# straight down has no telling.
	var high := WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(75.0)), VIEWER), 5.0)
	high.basis *= Basis(Vector3.BACK, 0.4)
	var on_high := _aim(hand_at, high.origin)
	var lifted := ScreenGrab.new(high, high.origin, on_high, VIEWER)
	for step in 41:
		was = lifted.pose(Transform3D(Basis(Vector3.UP, step * 0.01) * on_high.basis, hand_at), VIEWER, 1.0, 10.0)
		assert(absf(ScreenGrab.roll_of(was.basis) - 0.4) < 0.001)

	# Held by the grip it is one piece with the hand, twist included, and stays so.
	var bar_at := Vector3(0.3, -1.2, 0)
	var on_bar := _aim(hand_at, aside * bar_at)
	var gripped := ScreenGrab.new(aside, aside * bar_at, on_bar, VIEWER)
	gripped.free = true
	assert(gripped.pose(on_bar, VIEWER, 1.0, 10.0).is_equal_approx(aside), "Picking it up doesn't move it")
	for step in 61:
		var by := Basis(Vector3.UP, step * 0.004) * Basis(on_bar.basis.z, step * 0.01) * Basis(Vector3.RIGHT, step * 0.003)
		var hand := Transform3D(by * on_bar.basis, hand_at)
		was = gripped.pose(hand, VIEWER, 1.0, 10.0)
		assert(was.basis.is_equal_approx(by * aside.basis), "Turns as the hand does")
		assert((was * bar_at - hand_at).cross(-hand.basis.z).length() < 0.001, "The grabbed point stays under the pointer")
	# Without the grip's turn it would face the viewer there, as level as before.
	assert(gripped.arranged.z.dot((VIEWER - was.origin).normalized()) > 0.9999)
	assert(absf(ScreenGrab.roll_of(gripped.arranged) - ScreenGrab.roll_of(aside.basis)) < 0.001)
	# Dragged with the trigger afterwards it faces the viewer again but keeps the
	# sideways twist, and what the group goes by never has any.
	var twist := ScreenGrab.roll_of(was.basis)
	assert(absf(twist) > 0.4)
	var on_was := _aim(hand_at, was.origin)
	var again := ScreenGrab.new(was, was.origin, on_was, VIEWER, gripped.arranged)
	var level_lean := ScreenGrab.roll_of(gripped.arranged)
	for step in 101:
		was = again.pose(Transform3D(Basis(Vector3.UP, -step * 0.01) * on_was.basis, hand_at), VIEWER, 1.0, 10.0)
	assert(absf(ScreenGrab.roll_of(was.basis) - twist) < 0.02 and was.basis.z.dot((VIEWER - was.origin).normalized()) > 0.999)
	assert(absf(ScreenGrab.roll_of(again.arranged) - level_lean) < 0.02)
	# Pushed and pulled, and kept within reach however it is turned.
	var pushing := ScreenGrab.new(aside, aside.origin, on_aside, VIEWER)
	pushing.free = true
	for step in 200: was = pushing.pose(on_aside.translated(-on_aside.basis.z * step * 0.01), VIEWER, 1.0, 10.0)
	assert(absf(was.origin.distance_to(VIEWER) - 10.0) < 0.01)
	for step in 300: was = pushing.pose(on_aside.translated(on_aside.basis.z * (step * 0.01 - 2.0)), VIEWER, 1.0, 10.0)
	assert(absf(was.origin.distance_to(VIEWER) - 1.0) < 0.01)
	# Twisting alone starts it, not with the trigger; and the twist is smoothed.
	var twisted := on_aside * Transform3D(Basis(Vector3.BACK, 0.1), Vector3.ZERO)
	assert(not ScreenGrab.new(aside, aside.origin, on_aside, VIEWER).start(twisted))
	var twisting := ScreenGrab.new(aside, aside.origin, on_aside, VIEWER)
	twisting.free = true
	assert(twisting.start(twisted))
	seed(2)
	var shakes := [0.0, 0.0]
	var last_turns := [Quaternion(on_aside.basis), Quaternion(on_aside.basis)]
	for frame in 240:
		var shaken := on_aside * Transform3D(Basis(Vector3.BACK, 0.3 * frame / 120.0 + randfn(0.0, 0.002)), Vector3.ZERO)
		var turns := [Quaternion(shaken.basis), Quaternion(twisting.steady(shaken, 1.0 / 120.0).basis)]
		for i in 2:
			if frame > 60: shakes[i] += absf(turns[i].angle_to(last_turns[i]) - 0.3 / 120.0)
			last_turns[i] = turns[i]
		if frame > 60: assert(turns[1].angle_to(Quaternion(on_aside.basis) * Quaternion(Vector3.BACK, 0.3 * frame / 120.0)) < deg_to_rad(3.0), "Close behind")
	assert(shakes[1] < shakes[0] * 0.4, "Steadier than the hand: %s" % [shakes])

	# A click isn't a drag, and a drag stays one.
	var click := ScreenGrab.new(aside, aside.origin, on_aside, VIEWER)
	assert(not click.start(on_aside.translated(Vector3(0.005, 0, 0))))
	assert(not click.start(on_aside * Transform3D(Basis(Vector3.UP, deg_to_rad(0.3)), Vector3.ZERO)))
	assert(click.start(on_aside * Transform3D(Basis(Vector3.UP, deg_to_rad(1.0)), Vector3.ZERO)) and click.start(on_aside))

	# A hand's tremor hardly reaches the screen, at rest or moving, and a quick
	# move doesn't trail far behind the pointer.
	seed(1)
	for speed in [0.0, 0.3]:
		var wobble := [0.0, 0.0]
		var before := [[0.0, 0.0], [0.0, 0.0]]
		var held := ScreenGrab.new(aside, aside.origin, on_aside, VIEWER)
		for frame in 240:
			var angle: float = speed * frame / 120.0
			var shaken := Transform3D(Basis(Vector3.UP, angle + randfn(0.0, 0.001)) * on_aside.basis, hand_at)
			var smooth := held.steady(shaken, 1.0 / 120.0)
			for i in 2:
				var forward: Vector3 = -[shaken, smooth][i].basis.z
				var now := atan2(-forward.x, -forward.z)
				if frame > 60: wobble[i] += absf(now - 2.0 * before[i][0] + before[i][1])
				before[i] = [now, before[i][0]]
				if i == 1 and frame > 60: assert(absf(wrapf(now - angle - atan2(on_aside.basis.z.x, on_aside.basis.z.z), -PI, PI)) < deg_to_rad(2.0), "Close behind")
		assert(wobble[1] < wobble[0] * 0.35, "Steadier than the hand")

	# Pushing and pulling, a small shift that isn't one, and the limits.
	var ahead := Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -5))
	var level := _aim(Vector3(0, 1.2, 0), ahead.origin)
	var grab := ScreenGrab.new(ahead, ahead.origin, level, VIEWER)
	var shift := func(metres: float) -> float:
		return -grab.pose(level.translated(Vector3(0, 0, -metres)), VIEWER, 1.0, 20.0).origin.z
	assert(absf(shift.call(0.02) - 5.0) < 0.05)
	assert(absf(shift.call(0.13) - 6.2) < 0.01, "10 cm past the slack, twelve times")
	assert(shift.call(3.0) <= 20.001, "Never out of reach")
	assert(shift.call(2.9) < 19.0, "Pulling back from the limit answers at once")
	assert(shift.call(0.0) >= 0.999, "Never into the viewer")
	# One already further away than the limit isn't yanked in by picking it up.
	var beyond := Transform3D(Basis.IDENTITY, VIEWER + Vector3(0, 0, -15))
	var on_beyond := _aim(hand_at, beyond.origin)
	assert(ScreenGrab.new(beyond, beyond.origin, on_beyond, VIEWER).pose(on_beyond, VIEWER, 1.0, 10.0).is_equal_approx(beyond))

	# On a grid surface the depth is the surface's: sliding along a wall 10 m
	# ahead keeps up with the pointer instead of lagging behind it.
	var wall := Transform3D(Basis.IDENTITY, Vector3(0, 1.2, -10))
	var start := _aim(Vector3(0, 1.2, 0), wall.origin)
	var sliding := ScreenGrab.new(wall, wall.origin, start, VIEWER)
	sliding.on_grid = true
	var turned := Transform3D(Basis(Vector3.UP, deg_to_rad(-40.0)), Vector3(0, 1.2, 0))
	var x := 0.0
	for frame in 30:
		x = sliding.pose(turned, VIEWER, 1.0, 20.0).origin.x
		sliding.settle(Transform3D(Basis.IDENTITY, Vector3(x, 1.2, -10)), turned)
	assert(absf(x - 10.0 * tan(deg_to_rad(40.0))) < 0.1, "Under the pointer on the wall")

	print("All screen_grab tests passed")
	quit()
