extends SceneTree

## Screens and panels stay within the controller rays' reach.

func _init():
	var viewer := Vector3(0, 1.6, 0)
	# Within reach: unchanged.
	var near := Vector3(0, 1.6, -3)
	assert(ReachLimit.clamp_position(near, viewer) == near)
	# Too far: pulled straight back along the same direction.
	var far := Vector3(30, 1.6, -40)
	var clamped := ReachLimit.clamp_position(far, viewer)
	assert(is_equal_approx(clamped.distance_to(viewer), ReachLimit.MAX_DISTANCE))
	assert((clamped - viewer).normalized().is_equal_approx((far - viewer).normalized()))
	# The rays (main.tscn) reach the corners of a screen that far away, even one
	# that fills the view.
	assert(ReachLimit.MAX_SCREEN_DISTANCE == 10.0)
	var furthest := ReachLimit.MAX_NEIGHBOUR_DISTANCE
	assert(Vector3(furthest, furthest * 0.6, furthest).length() < ReachLimit.RAY_LENGTH)
	assert(FileAccess.get_file_as_string("res://main.tscn").count("target_position = Vector3(0, 0, -%d)" % int(ReachLimit.RAY_LENGTH)) == 2)
	# Panels keep their size, so they stay closer than screens may go.
	var panel := Node3D.new()
	assert(ReachLimit.limit_for(panel) == ReachLimit.MAX_DISTANCE and ReachLimit.MAX_DISTANCE <= 5.0)
	panel.free()
	var screen := VRScreen.new()
	assert(ReachLimit.limit_for(screen) == ReachLimit.MAX_SCREEN_DISTANCE)
	screen.free()
	# How large a screen can be for its distance, and how far away for its size.
	var wide := 16.0 / 9.0
	assert(ReachLimit.width_limits(wide, 4.0).is_equal_approx(Vector2(1.0, 16.0)))
	assert(ReachLimit.width_limits(wide, 10.0).is_equal_approx(Vector2(2.5, 40.0)))
	assert(ReachLimit.width_limits(wide, 1.0).is_equal_approx(Vector2(VRScreen.min_width(wide), 4.0)))
	# An ultrawide isn't a thin strip, nor a portrait one a tower.
	assert(is_equal_approx(ReachLimit.width_limits(32.0 / 9.0, 4.0).x, 2.0))
	assert(is_equal_approx(ReachLimit.width_limits(9.0 / 16.0, 4.0).y, 9.0))
	assert(ReachLimit.distance_limits(Vector2(1.6, 0.9)).is_equal_approx(Vector2(1.0, 6.4)))
	assert(ReachLimit.distance_limits(Vector2(8.2, 8.2 / wide)).is_equal_approx(Vector2(2.05, 10.0)))
	for size in [Vector2(0.7, 0.4), Vector2(60, 34), Vector2(0.6, 6.0)]:
		var limits := ReachLimit.distance_limits(size)
		assert(limits.x >= 1.0 and limits.x <= limits.y and limits.y <= 10.0)
	# The two agree: at the furthest it can be, it is the smallest it can be there.
	for aspect in [9.0 / 16.0, 1.0, wide, 32.0 / 9.0]:
		var least := ReachLimit.width_limits(aspect, 6.0).x
		assert(is_equal_approx(ReachLimit.distance_limits(Vector2(least, least / aspect)).y, 6.0))
		var most := ReachLimit.width_limits(aspect, 6.0).y
		assert(is_equal_approx(ReachLimit.distance_limits(Vector2(most, most / aspect)).x, 6.0))
	# Near screens bend as before; a far one isn't bent tighter than its distance.
	assert(ReachLimit.max_surface_radius(2.0) == 5.0 and ReachLimit.max_surface_radius(4.0) == 5.0)
	# Nor is it wider than screens may be far away.
	assert(ReachLimit.max_surface_radius(5.0) == 8.0 and ReachLimit.max_surface_radius(8.0) == 10.0 and ReachLimit.max_surface_radius(10.0) == 10.0)
	assert(ReachLimit.uncapped_surface_radius(10.0) == 28.0 and ReachLimit.uncapped_surface_radius(2.0) == 5.0)
	# Where a pointer meets the sphere round the centre: from inside once, from outside twice.
	assert(is_equal_approx(ReachLimit.reach_to(Vector3(0, 0, -1), Vector3.FORWARD, 4.0, 0.1), 3.0))
	assert(is_equal_approx(ReachLimit.reach_to(Vector3(0, 0, 6), Vector3.FORWARD, 4.0, 2.5), 2.0))
	assert(is_equal_approx(ReachLimit.reach_to(Vector3(0, 0, 6), Vector3.FORWARD, 4.0, 9.0), 10.0))
	assert(is_nan(ReachLimit.reach_to(Vector3(0, 5, 6), Vector3.FORWARD, 4.0, 2.5)))

	# With no distance typed, a reset puts a huge screen further back.
	assert(WorkspaceStability.reset_distance(0.0) == WorkspaceStability.RESET_DISTANCE)
	assert(WorkspaceStability.reset_distance(3.3) == WorkspaceStability.RESET_DISTANCE)
	assert(WorkspaceStability.reset_distance(10.45) > 6.0)

	# Reset (#121): the primary lands 2.16 m in front of the viewer, facing them,
	# and the other screens keep where they are to it.
	var camera := Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(1, 1.6, 2))  # looking along -X
	var primary := Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(20, 3, -15))
	var beside := primary * Transform3D(Basis(), Vector3(2, 0, 0))
	var delta := WorkspaceStability.reset_delta(primary, camera)
	var moved := delta * primary
	assert(moved.origin.is_equal_approx(Vector3(1 - WorkspaceStability.RESET_DISTANCE, 1.6, 2)))
	assert(is_equal_approx(moved.basis.get_euler().y, deg_to_rad(90.0)))
	assert(is_equal_approx((delta * beside).origin.distance_to(moved.origin), 2.0))
	# A screen sized for 8 m goes back to 8 m, or it would fill the view.
	assert((WorkspaceStability.reset_delta(primary, camera, 8.0) * primary).origin.is_equal_approx(Vector3(-7, 1.6, 2)))
	# High up and tilted down towards the viewer: upright again after a reset.
	var tilted := Transform3D(Basis.from_euler(Vector3(deg_to_rad(50.0), deg_to_rad(30.0), deg_to_rad(5.0))).scaled(Vector3.ONE * 1.5), Vector3(0, 4, -2))
	var levelled := WorkspaceStability.reset_delta(tilted, camera) * tilted
	assert(levelled.origin.is_equal_approx(moved.origin))
	assert(levelled.basis.orthonormalized().is_equal_approx(Basis(Vector3.UP, deg_to_rad(90.0))))

	# Looking up and leaning the head changes nothing: still level at eye height.
	var gazing := camera * Transform3D(Basis.from_euler(Vector3(deg_to_rad(35.0), 0, deg_to_rad(10.0))), Vector3.ZERO)
	assert((WorkspaceStability.reset_delta(primary, gazing) * primary).is_equal_approx(moved))

	# A layout saved facing the other way, with a real launch's numbers: it comes
	# round to straight ahead, with its distance and height kept.
	var launch := Transform3D(Basis(Vector3.UP, deg_to_rad(165.0)), Vector3(1.650482, 1.249239, 0.121429))
	var saved := Transform3D(Basis.from_euler(Vector3(0.145816, 0.193272, 0.0)), Vector3(-0.32281, 1.307615, -1.790582))
	var seen := WorkspaceStability.restore_delta(saved, launch) * saved
	var away := seen.origin - launch.origin
	assert(is_equal_approx(seen.origin.y, saved.origin.y))
	assert(absf(wrapf(seen.basis.get_euler().y - deg_to_rad(165.0), -PI, PI)) < 0.001)
	assert(is_equal_approx(seen.basis.get_euler().x, 0.145816))
	assert(Vector2(away.x, away.z).angle_to(Vector2(-launch.basis.z.x, -launch.basis.z.z)) < 0.001)
	assert(is_equal_approx(Vector2(away.x, away.z).length(), Vector2(-0.32281 - 1.650482, -1.790582 - 0.121429).length()))
	# Roughly ahead, or overhead: left where it was saved.
	assert(WorkspaceStability.restore_delta(Transform3D(Basis(), Vector3(1.5, 1.6, -2)), Transform3D(Basis(), Vector3(0, 1.6, 0))) == Transform3D.IDENTITY)
	assert(WorkspaceStability.restore_delta(Transform3D(Basis(), Vector3(0, 3.5, 0.2)), Transform3D(Basis(), Vector3(0, 1.6, 0))) == Transform3D.IDENTITY)

	# An origin change is followed only if the head jumped with it. These are
	# the numbers from a headset woken in the same chair (#121).
	var jump := Transform3D(Basis(Vector3(-0.986274, 0.0, 0.165119), Vector3.UP, Vector3(-0.165119, 0.0, -0.986274)), Vector3(3.855288, 0.293345, -2.566745))
	var asleep := Transform3D(Basis(Vector3.UP, deg_to_rad(10.0)), Vector3(-0.4, 1.2, -0.2))
	var awake := Transform3D(Basis(Vector3.UP, deg_to_rad(21.6)), Vector3(-0.56, 0.6, -0.51))
	assert(not WorkspaceStability.origin_change_is_real(jump, asleep, awake))
	assert(WorkspaceStability.origin_change_is_real(jump, asleep, jump.affine_inverse() * awake))
	# Turning on the spot: the direction decides.
	var turn := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	assert(not WorkspaceStability.origin_change_is_real(turn, Transform3D.IDENTITY, Transform3D.IDENTITY))
	assert(WorkspaceStability.origin_change_is_real(turn, Transform3D.IDENTITY, turn))
	# Small corrections are always followed.
	assert(WorkspaceStability.origin_change_is_real(Transform3D(Basis(), Vector3(0.1, 0, 0)), asleep, asleep))

	print("All reach limit tests passed")
	quit()
