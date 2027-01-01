extends "res://test/test_fixed_centre.gd"
## The Around You grid shape: screens stay where they are put, each by its own numbers,
## and one that is dragged lines up with those near it (ScreenSnap).

func _run() -> void:
	_test_meet()
	_test_above_clear()
	_test_catch()
	_test_all_or_nothing()
	_test_free_places()
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	owner.add_child(owner.xr_origin)
	hand = Hand.new()
	owner.add_child(hand)
	owner.right_hand = hand
	stability = WorkspaceStability.new(owner)
	owner.workspace_stability = stability
	await _test_resizing()
	await _test_curve_and_shapes()
	await _test_dragged()
	await _test_dragged_up_high()
	await _test_follows_the_pointer()
	await _test_stays_upright()
	await _test_taken_askew()
	await _test_row_stands_up()
	await _test_distance()
	await _test_new_ones()
	owner.free()
	print("All screen around tests passed")
	quit()

static func _other(at: Vector3, size: Vector2, curvature: int, id := 1, turn := Basis()) -> Dictionary:
	return ScreenSnap.neighbour(id, Transform3D(turn, Vector3.ZERO) * ScreenSnap.transform_at(at), size, curvature)

static func _pose_of(other: Dictionary) -> Transform3D: return Transform3D(other.frame, other.origin)

## A corner (-1 or 1 across and up), or the middle of an edge (0), worked out from its shape.
static func _corner(pose: Transform3D, size: Vector2, curvature: int, x: int, y: int) -> Vector3:
	var radius := ScreenSnap.bend_radius(curvature, pose.origin.length())
	var angle := x * size.x * 0.5 / radius
	return pose * Vector3(sin(angle) * radius, y * size.y * 0.5, radius * (1.0 - cos(angle)))

## Where a screen goes that is held `off` (round, up) from beside (`way`) `other`.
static func _beside(other: Dictionary, size: Vector2, curvature: int, way: Vector2i, off: Vector2, away: float) -> Variant:
	var snap := ScreenSnap.new(size, curvature)
	var at := snap.spot(other, ScreenSnap.BEFORE if way.x < 0 else ScreenSnap.AFTER, ScreenSnap.MIDDLE, away) if way.x else \
		snap.spot(other, ScreenSnap.MIDDLE, ScreenSnap.AFTER if way.y > 0 else ScreenSnap.BEFORE, away)
	var place := ScreenSnap.place_of(at.origin)
	return ScreenSnap.new(size, curvature).line_up(place + Vector3(off.x, off.y, 0.3), [other])

## Side by side the whole edges meet, wherever the neighbour is and however it is turned.
func _test_meet() -> void:
	for at in [Vector3(0, 0, 3), Vector3(2.5, 1.2, 10), Vector3(-3, -0.7, 5)]:
		assert(ScreenSnap.place_of(ScreenSnap.transform_at(at).origin).distance_to(at) < 0.0001)
	var turns := [Basis(), Basis(Vector3.RIGHT, 0.14), Basis(Vector3.BACK, 0.2), Basis(Vector3(1, 2, 3).normalized(), 0.7)]
	for curvature in 3:
		for size in [Vector2(4, 2.25), Vector2(15.6, 8.8)]:
			for height in [0.0, 0.137, -0.2]:
				for turn: Basis in turns:
					var other := _other(Vector3(0.4, height, 10), size, curvature, 1, turn)
					var its := _pose_of(other)
					for way: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0)]:
						var found = _beside(other, size, curvature, way, Vector2(0.03, -0.03), 10.0)
						assert(found != null, "Caught at %s, turned %s" % [height, turn.get_euler()])
						if found == null: continue
						# Turning further round is to the left.
						for end in [-1, 1]:
							var gap := _corner(found, size, curvature, way.x, end).distance_to(_corner(its, size, curvature, -way.x, end))
							assert(gap < 0.01, "Corners meet: %s; %s %d %s" % [gap, height, curvature, size])
						assert(found.basis.y.is_equal_approx(its.basis.y), "As upright as its neighbour")
						if turn == Basis(): assert(absf(found.basis.x.y) < 0.0001, "Nothing leans")
						# A smaller one: level with its top or bottom.
						var small: Vector2 = size * 0.6
						for end in [-1, 1]:
							var off: float = end * (atan2(size.y - small.y, 20.0) + 0.01)
							found = _beside(other, small, curvature, way, Vector2(0.02, off), 10.0)
							if turn == Basis():
								var gap := _corner(found, small, curvature, way.x, end).angle_to(_corner(its, size, curvature, -way.x, end))
								assert(gap < (0.01 if curvature == 2 else 0.06), "Tops or bottoms in line: %s; %s %s %s" % [gap, height, curvature, size])
					for way: Vector2i in [Vector2i(0, -1), Vector2i(0, 1)]:
						if curvature or size.x > 5.0 and height: continue
						var found = _beside(other, size, curvature, way, Vector2(0.02, 0.02), 10.0)
						for end in [-1, 1]:
							var a := _corner(found, size, curvature, end, -way.y).normalized()
							var b := _corner(its, size, curvature, end, way.y).normalized()
							assert(a.angle_to(b) < 0.004, "One above the other: %s; %s %s" % [a.angle_to(b), height, size])
	# Upright about level, facing the centre further up, and nothing sudden between.
	assert(ScreenSnap.tip(deg_to_rad(14)) == 0.0 and is_equal_approx(ScreenSnap.tip(-0.8), -0.8))
	for i in 160: assert(absf(ScreenSnap.tip(i * 0.01) - ScreenSnap.tip(i * 0.01 - 0.01)) < 0.035)

## `count` points along the top (1) or bottom (-1) edge, as (round, up) from the centre.
static func _seen_edge(pose: Transform3D, size: Vector2, curvature: int, edge: int, count := 200) -> Array:
	var radius := ScreenSnap.bend_radius(curvature, pose.origin.length())
	return range(count + 1).map(func(i):
		var angle: float = (i - count * 0.5) / count * size.x / radius
		var point := pose * Vector3(sin(angle) * radius, edge * size.y * 0.5, radius * (1.0 - cos(angle)))
		return Vector2(atan2(point.x, -point.z), asin(point.y / point.length())))

## The least height between the two edges where one is over the other.
static func _least_between(upper: Array, lower: Array) -> float:
	var least := INF
	for point: Vector2 in upper:
		for i in lower.size() - 1:
			if point.x >= lower[i].x and point.x <= lower[i + 1].x:
				least = minf(least, point.y - lower[i].y)
				break
	return least

## Above and below another nothing is covered, corners included, and they are no further
## apart than that takes; also with sizes, curves and distances that differ.
func _test_above_clear() -> void:
	var main_size := Vector2(15.6, 8.8)
	for curvature in 3:
		for size in [main_size, Vector2(8, 4.5), Vector2(4, 2.25)]:
			for height in [0.066, -0.1]:
				var other := _other(Vector3(0.4, height, 9.38), main_size, curvature)
				# Straight ahead, so that azimuths don't wrap.
				var ahead := Transform3D(Basis(Vector3.UP, -0.4), Vector3.ZERO)
				for way in [1, -1]:
					for across in [ScreenSnap.LOW, ScreenSnap.MIDDLE, ScreenSnap.HIGH]:
						for away in [9.38, 6.0]:
							var found := ScreenSnap.new(size, curvature).spot(other, across, ScreenSnap.AFTER if way > 0 else ScreenSnap.BEFORE, away)
							var mine := _seen_edge(ahead * found, size, curvature, -way)
							var its := _seen_edge(ahead * _pose_of(other), main_size, curvature, way)
							var least := _least_between(mine, its) if way > 0 else _least_between(its, mine)
							if size == main_size and away < 9.0 and curvature:
								# No room even from overhead: the middles meet, or it is clear.
								if least < -0.02:
									assert(absf(mine[100].y - its[100].y) < 0.01 or across != ScreenSnap.MIDDLE, "The middles meet")
									assert(absf(ScreenSnap.place_of(found.origin).y) < deg_to_rad(70), "Not overhead")
								continue
							assert(absf(least) < deg_to_rad(0.8), "Above or below, just clear: %.2f deg; %s %s %s %s %s %s" % [rad_to_deg(least), curvature, size, height, way, across, away])
	# The same place whatever distance it came by, also after there was no room.
	var side := _other(Vector3(0, 0.066, 9.38), main_size, 2)
	var brought := ScreenSnap.new(main_size, 2)
	for i in 40: brought.spot(side, ScreenSnap.MIDDLE, ScreenSnap.AFTER, 5.0 + i * 0.1, true)
	assert(absf(ScreenSnap.place_of(ScreenSnap.new(main_size, 2).spot(side, ScreenSnap.MIDDLE, ScreenSnap.AFTER, 5.0, true).origin).y) < deg_to_rad(75), "No room")
	var straight := ScreenSnap.new(main_size, 2).spot(side, ScreenSnap.MIDDLE, ScreenSnap.AFTER, 8.9, true)
	assert(brought.spot(side, ScreenSnap.MIDDLE, ScreenSnap.AFTER, 8.9, true).origin.distance_to(straight.origin) < 0.05, "There is room again")
	# As in the headset: 9 degrees higher than where the middles meet, still the same distance.
	var other := _other(Vector3(0, deg_to_rad(3.8), 9.38), main_size, 1)
	var up := ScreenSnap.place_of(ScreenSnap.new(main_size, 1).spot(other, ScreenSnap.MIDDLE, ScreenSnap.AFTER, 9.38).origin)
	print("Above: %.2f deg up, %.2f m" % [rad_to_deg(up.y), up.z])
	assert(rad_to_deg(up.y) > 57.0 and rad_to_deg(up.y) < 63.0 and absf(up.z - 9.38) < 0.01)

func _test_catch() -> void:
	var size := Vector2(4, 2.25)
	var other := _other(Vector3(0, 0, 7), size, 0)
	var beside := ScreenSnap.half_round(size, 0, other.place) * 2.0
	var snap := ScreenSnap.new(size, 0)
	var at := func(off: float, up := 0.0, away := 7.0) -> Vector3: return Vector3(beside + deg_to_rad(off), deg_to_rad(up), away)
	var there := ScreenSnap.transform_at(at.call(0.0))
	assert(snap.line_up(at.call(4.3), [other]) == null and not snap.engaged(), "Left alone further off")
	assert(snap.line_up(at.call(3.0, 3.0), [other]) == null, "Also where each way by itself is near enough")
	for off in [[3.8, 0.0], [-3.8, 0.0], [0.0, 5.0], [3.0, -3.5], [0.0, 0.0]]:
		assert(there.is_equal_approx(snap.line_up(at.call(off[0], off[1]), [other])), "Caught, and held: %s" % [off])
	assert(snap.line_up(at.call(5.6), [other]) == null, "Let go")
	# The larger, the sooner, up to a limit.
	var large := Vector2(15.6, 8.8)
	var big := _other(Vector3(0, 0, 10), large, 1)
	var wide := ScreenSnap.half_round(large, 1, big.place) * 2.0
	assert(ScreenSnap.new(large, 1).line_up(Vector3(wide + deg_to_rad(7), deg_to_rad(6.5), 10), [big]) != null)
	assert(ScreenSnap.new(large, 1).line_up(Vector3(wide + deg_to_rad(8), deg_to_rad(8), 10), [big]) == null)
	var wall := Vector2(26, 9)
	var widest := _other(Vector3(0, 0, 10), wall, 2)
	assert(ScreenSnap.new(wall, 2).line_up(Vector3(ScreenSnap.half_round(wall, 2, widest.place) * 2.0 + deg_to_rad(12), 0, 10), [widest]) == null)
	# Its own distance, if that is much different or was set.
	var away := func(metres: float, keep := false, limits := Vector2(0, INF)) -> float:
		var place := Vector3(beside * 0.5 + ScreenSnap.half_round(size, 0, Vector3(0, 0, metres)), 0, metres)
		return ScreenSnap.new(size, 0, limits).line_up(place, [other], keep).origin.length()
	assert(absf(away.call(8.0) - 7.0) < 0.001)
	assert(absf(away.call(8.0, true) - 8.0) < 0.001)
	assert(absf(away.call(9.5) - 9.5) < 0.001)
	assert(absf(away.call(6.0, false, Vector2(1, 6)) - 6.0) < 0.001, "Within its own limits")
	# In front of it, it isn't drawn to its middle.
	assert(ScreenSnap.new(size, 0).line_up(Vector3(0.01, 0.01, 6.9), [other]) == null)
	assert(ScreenSnap.new(size, 0).line_up(Vector3(2, 0, 7), []) == null)
	# The far side of the half turn.
	var behind := _other(Vector3(PI - 0.1, 0, 7), size, 0)
	var across: Transform3D = ScreenSnap.new(size, 0).line_up(Vector3(-PI - 0.1 + beside + 0.01, 0, 7), [behind])
	assert(absf(wrapf(ScreenSnap.place_of(across.origin).x - (PI - 0.1 + beside), -PI, PI)) < 0.0001)
	# A place that is taken only if there is no free one near.
	var post := Vector2(0.24, 1.0)
	var between := _other(Vector3(beside * 0.5 + deg_to_rad(1), 0, 7), post, 0, 2)
	assert(ScreenSnap.new(size, 0).line_up(at.call(0.0), [other]).is_equal_approx(there))
	assert(ScreenSnap.place_of(ScreenSnap.new(size, 0).line_up(at.call(0.0), [other, between]).origin).x > beside + 0.03)
	# Halfway between two that lean differently it goes by one of them, and stays with that.
	var gap := deg_to_rad(1.0)
	for lean in [0.2, 0.03]:
		var two := [other, _other(Vector3((beside + gap) * 2.0, 0, 7), size, 0, 2)]
		two[1].frame = two[1].frame * Basis(Vector3.BACK, lean)
		two[1].place = ScreenSnap.place_of(two[1].frame.inverse() * two[1].origin)
		var held := ScreenSnap.new(size, 0)
		var first: Transform3D = held.line_up(Vector3(beside + gap * 0.5, 0, 7), two)
		assert(first.is_equal_approx(there), "All by the one whose turn it takes: %s" % first)
		for i in 40: assert(held.line_up(Vector3(beside + gap + sin(i) * 0.016, sin(i) * 0.02, 7), two).is_equal_approx(first), "No flickering: %s" % lean)

## As recorded on a Quest 3, three 15.5 m wide ones 9.4 m away: it is either right in a
## place or right in the hand, never level but halfway over the main one, and nowhere
## does it come and go while the hand barely moves.
func _test_all_or_nothing() -> void:
	var size := Vector2(15.605, 8.82)
	var row := [_other(Vector3(0, 0.1, 9.38), size, 1), _other(Vector3(-3.103, 0.1, 9.38), size, 1, 2)]
	var beside := -ScreenSnap.half_round(size, 1, row[0].place) * 2.0
	for up in [5.7, 7.1, 9.0, 12.0, 15.6, 22.0, 30.0, 36.4, 45.0]:
		var snap := ScreenSnap.new(size, 1)
		var changes := 0
		var was := false
		for i in 900:
			# Slowly past, with a tremor.
			var at := Vector3(deg_to_rad(-60.0 - i * 0.06 + sin(i * 1.7) * 0.15), deg_to_rad(up + sin(i * 2.3) * 0.15), 9.38)
			var pose: Variant = snap.line_up(at, row)
			if (pose != null) != was: changes += 1
			was = pose != null
			if pose == null: continue
			var off := ScreenSnap.direction(at.x, at.y).angle_to(pose.origin)
			assert(off < ScreenSnap.MOST_CATCH * ScreenSnap.HOLD + 0.001, "Never far from the hand: %s" % rad_to_deg(off))
			var place := ScreenSnap.place_of(pose.origin)
			var in_row: bool = absf(place.y - 0.1) < 0.001 and (absf(place.x - beside) < 0.01 or absf(place.x + 3.103 + beside) < 0.01)
			var over: bool = place.y > 0.8
			assert(in_row or over, "Halfway: %s" % place)
		assert(changes <= 4, "It came and went %d times at %s" % [changes, up])

## New ones never land on one another.
func _test_free_places() -> void:
	for curvature in 3:
		for size in [Vector2(4, 2.25), Vector2(13.9, 7.8)]:
			for height in [0.0, 0.14]:
				var others := [_other(Vector3(0, height, 10), size, curvature, 0)]
				for i in 4:
					var snap := ScreenSnap.new(size, curvature)
					var pose := snap.free_place(Vector3(-0.1 * i, 0.05, 10), others)
					assert(not snap._covers_any(pose, others), "%d of %s: %s" % [i, size, pose])
					assert(absf(pose.origin.length() - 10.0) < 0.5)
					others.append(ScreenSnap.neighbour(i + 1, pose, size, curvature))
				var far := Vector3(2.0, 1.0, 10)
				if size.x < 5.0: assert(ScreenSnap.new(size, curvature).free_place(far, others).is_equal_approx(ScreenSnap.transform_at(far)), "Where it was pointed at, if free")

func _around() -> void:
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.AROUND
	owner.placement_grid.reshape()

## What went wrong on the other grids: the main screen 10 m away, a corner dragged outwards.
func _test_resizing() -> void:
	for curvature in 3:
		for corner in 4:
			await _fresh(Vector2(13.8, 13.8 * 9.0 / 16.0))
			for screen in owner.screens:
				screen.curvature = curvature
				screen.global_position = screen.global_position.normalized() * 10.0
			_around()
			var primary: VRScreen = owner.screens[0]
			var other: VRScreen = owner.screens[1]
			for screen in [primary, other]:
				var still: VRScreen = other if screen == primary else primary
				var before := still.global_transform
				var size := still.mesh_size
				var from := Vector3(0.1, -0.2, 0)
				var ray: Vector3 = (screen.to_global(screen.corner_surface_point(corner)) - from).normalized()
				var pinned: Vector3 = screen.to_global(screen.corner_surface_point(3 - corner)).normalized()
				var outwards: Vector3 = screen.global_position.cross(ray).normalized()
				screen.begin_corner_resize()
				owner.grabbed_corner_idx = corner
				owner.grabbed_corner_screen = screen
				screen.corner_limits = hands._number_limits()
				assert(absf(screen.corner_limits.y - (PI if curvature == 2 else 4.0) * 10.0) < 0.01, "Not on round behind: %s" % screen.corner_limits)
				for step in 60: screen.apply_corner_resize(from, ray.rotated(outwards, step * 0.02), corner, 16.0 / 9.0)
				screen.end_corner_resize()
				owner.grabbed_corner_idx = -1
				owner.grabbed_corner_screen = null
				assert(screen.mesh_size.x > 20.0, "It grew: %s" % screen.mesh_size)
				assert(still.global_transform == before and still.mesh_size == size, "The other one stays")
				assert(absf(_from_centre(screen).x - 10.0) < 0.001, "And it is as far away: %s" % _from_centre(screen))
				assert(screen.to_global(screen.corner_surface_point(3 - corner)).normalized().angle_to(pinned) < 0.005, "By the other corner")
				assert(screen.mesh_size.x <= (PI if curvature == 2 else 4.0) * 10.0 + 0.01)

## It bends as it did on the other grids, wherever the head is, and changing the shape
## moves nothing.
func _test_curve_and_shapes() -> void:
	for curvature in [1, 2]:
		for shape in [ScreenPlacementGrid.Shape.SPHERE, ScreenPlacementGrid.Shape.CYLINDER]:
			await _fresh(Vector2(6, 3.4))
			for screen in owner.screens:
				screen.curvature = curvature
				screen.global_position = screen.global_position.normalized() * 10.0
			owner.settings.grid_mode_enabled = true
			owner.settings.placement_grid_shape = shape
			owner.screens[1].set_meta(&"placement_grid_owned", true)
			owner.placement_grid.reshape()
			var on_grid: Array = owner.screens.map(func(s): return s.get_cylinder_radius())
			assert(owner.screens[1].on_surface())
			var places: Array = owner.screens.map(func(s): return s.global_position)
			_around()
			for i in 2:
				var screen: VRScreen = owner.screens[i]
				assert(not screen.on_surface() and screen.global_position.distance_to(places[i]) < 0.0001)
				assert(absf(screen.get_cylinder_radius() / on_grid[i] - 1.0) < 0.02, "Bent alike: %s, %s" % [screen.get_cylinder_radius(), on_grid[i]])
				assert(absf(screen.built_radius / screen.get_cylinder_radius() - 1.0) < 0.011, "And drawn so")
				var bend := screen.get_cylinder_radius()
				owner.xr_camera.global_position = Vector3(1, 0.3, -3)
				assert(is_equal_approx(screen.get_cylinder_radius(), bend), "Not by where the head is")
				owner.xr_camera.global_position = Vector3.ZERO
			# And back onto the surface.
			owner.settings.placement_grid_shape = shape
			owner.placement_grid.reshape()
			assert(owner.screens[1].on_surface() and owner.screens[1].global_position.distance_to(places[1]) < 0.3, "%s, was %s" % [owner.screens[1].global_position, places[1]])

	# Straight from Grid Mode off, too.
	await _fresh()
	for screen in owner.screens:
		screen.curvature = 1
		screen.apply_curvature()
	var loose: float = owner.screens[1].built_radius
	_around()
	for screen in owner.screens: assert(is_equal_approx(screen.built_radius, 14.0), "%s, was %s" % [screen.built_radius, loose])

## Half of how far round it reaches, with its frame.
static func _half(screen: VRScreen, away := 7.0) -> float:
	return ScreenSnap.half_round(screen.framed_size(), screen.curvature, Vector3(0, 0, away))

## Between the outer corners of the frames of two side by side, at the top and the bottom.
static func _gaps(left: VRScreen, right: VRScreen) -> Array:
	return [1, -1].map(func(y): return _corner(left.global_transform, left.framed_size(), left.curvature, 1, y).distance_to(
		_corner(right.global_transform, right.framed_size(), right.curvature, -1, y)))

## Holds still until the screen has caught up with the hand, whatever the clock says: the
## frames here take no time, and the hand is smoothed by how long they really took.
func _hold_still(trigger: bool) -> void:
	for i in 60: _frame(trigger, not trigger)
	for i in 10: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
	for i in 2: _frame(trigger, not trigger)

## By hand: beside the main screen it lines up, and stays there.
func _test_dragged() -> void:
	for curvature in 3:
		await _fresh()
		for screen in owner.screens: screen.curvature = curvature
		_around()
		var primary: VRScreen = owner.screens[0]
		var other: VRScreen = owner.screens[1]
		var half := _half(other)
		var start := await _take_from(Vector3.ZERO, other)
		var from := ScreenSnap.place_of(other.global_position)
		# A degree short of touching, and a degree too high.
		var turn := -half * 2.0 - deg_to_rad(1.0) - from.x
		for i in 40:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, turn * (i + 1) / 40.0), Vector3.ZERO) * start
			_frame(true)
		_hold_still(true)
		var before := primary.global_transform
		_let_go()
		var at := ScreenSnap.place_of(other.global_position)
		assert(absf(at.x + half * 2.0) < 0.0005 and absf(at.y) < 0.0005 and absf(at.z - 7.0) < 0.001, "%s, half %s" % [at, half])
		assert(_gaps(primary, other).max() < 0.01, "Frame to frame: %s" % [_gaps(primary, other)])
		var pictures := other.to_global(other.corner_surface_point(0)).distance_to(primary.to_global(primary.corner_surface_point(1)))
		var frame: float = other.framed_size().x - other.mesh_size.x
		assert(frame > 0.0 and absf(pictures - frame) < 0.01, "Neither frame over the other's picture: %s, %s" % [pictures, frame])
		assert(primary.global_transform == before)
		assert(other.has_meta(&"placement_grid_owned") and other.grid_pos == Vector2i(-1, -1))
		# The grip takes it anywhere.
		start = await _take_from(Vector3.ZERO, other, false)
		var held := other.global_transform
		for i in 30:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, -0.0005 * i), Vector3.ZERO) * start
			_frame(false, true)
		_hold_still(false)
		assert(other.global_position.distance_to(held.origin) > 0.05, "By the grip it isn't held in line")
		_let_go()

## Above eye level, by the main screen as the trigger, the grip or an older layout left it.
func _test_dragged_up_high() -> void:
	for case in [[0, 0.0, false], [1, 0.0, false], [2, 0.0, false], [0, 0.3, false], [1, 0.0, true]]:
		var curvature: int = case[0]
		await _fresh()
		_around()
		var primary: VRScreen = owner.screens[0]
		var other: VRScreen = owner.screens[1]
		for screen in owner.screens: screen.curvature = curvature
		var turn := Quaternion(Vector3.BACK, case[1])
		primary.global_transform = ScreenSnap.transform_at(Vector3(0, 0.14, 7)) * Transform3D(Basis(turn), Vector3.ZERO)
		primary.own_turn = turn
		if case[2]:
			# Facing the viewer, a little aslant: put right when the shape is chosen.
			primary.global_basis = Basis(Vector3.RIGHT, 0.14) * Basis(Vector3.BACK, 0.025)
			primary.own_turn = Quaternion(Vector3.BACK, 0.025)
			owner.placement_grid.reshape()
			assert(primary.global_basis.is_equal_approx(Basis()) and primary.own_turn == Quaternion.IDENTITY)
		var pose := primary.global_transform
		var beside: Transform3D = Transform3D(pose.basis, Vector3.ZERO) * ScreenSnap.transform_at(ScreenSnap.place_of(pose.basis.inverse() * pose.origin) + Vector3(-_half(other) * 2.0 - 0.03, 0.03, 0))
		other.global_transform = ScreenSnap.transform_at(ScreenSnap.place_of(beside.origin))
		for screen in owner.screens: screen.apply_curvature()
		for i in 2: await physics_frame
		var start := await _take_from(Vector3.ZERO, other)
		for i in 60:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, sin(i * 0.2) * 0.01), Vector3.ZERO) * start
			_frame(true)
		_let_go()
		assert(_gaps(primary, other).max() < (0.1 if case[1] else 0.02), "Corner to corner: %s, %s" % [_gaps(primary, other), case])
		if case[1] == 0.0: assert(absf(other.global_basis.x.y) < 0.001 and absf(other.global_basis.z.y) < 0.001, "Upright: %s" % other.global_basis)
		assert(absf(other.own_turn.get_angle() - case[1]) < 0.1, "Only the grip's turn can be undone: %s" % other.own_turn.get_angle())

## Above eye level it is as upright after it was resized, and after recentring.
func _test_stays_upright() -> void:
	await _fresh()
	_around()
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	primary.global_transform = ScreenSnap.transform_at(Vector3(0, 0.14, 7))
	var corner := 3
	var from := Vector3(0.1, -0.2, 0)
	var ray: Vector3 = (primary.to_global(primary.corner_surface_point(corner)) - from).normalized()
	var pinned: Vector3 = primary.to_global(primary.corner_surface_point(0)).normalized()
	var outwards: Vector3 = primary.global_position.cross(ray).normalized()
	primary.begin_corner_resize()
	for step in 20: primary.apply_corner_resize(from, ray.rotated(outwards, step * 0.005), corner, 16.0 / 9.0)
	primary.end_corner_resize()
	assert(primary.mesh_size.x > 4.2 and absf(primary.global_basis.z.y) < 0.001, "%s %s" % [primary.mesh_size, primary.global_basis])
	assert(primary.to_global(primary.corner_surface_point(0)).normalized().angle_to(pinned) < 0.005)
	other.global_transform = owner.placement_grid.slot_around(1, 0)
	other.mesh_size = primary.mesh_size
	other.global_transform = owner.placement_grid.slot_around(1, 0)
	owner.state_manager = null
	stability._recentre(Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, 0.12), Vector3(0.1, 1.2, 0)))
	assert(primary.global_position.y > 1.5)
	for screen in owner.screens: assert(absf(screen.global_basis.z.y) < 0.001 and absf(screen.global_basis.x.y) < 0.001, "Upright, looking up or not: %s" % screen.global_basis)
	assert(_gaps(primary, other).max() < 0.02, "And edge to edge")

## A row that was lined up with a tipped main screen is put upright as one piece.
func _test_row_stands_up() -> void:
	for tipped in [[0.108, 0.0], [0.13, 0.02], [0.0, 0.0]]:
		await _fresh()
		_around()
		var primary: VRScreen = owner.screens[0]
		var other: VRScreen = owner.screens[1]
		var basis := Basis(Vector3.RIGHT, tipped[0]) * Basis(Vector3.BACK, tipped[1])
		primary.global_transform = Transform3D(basis, -Basis(Vector3.RIGHT, tipped[0]).z * 7.0)
		primary.own_turn = Quaternion(Vector3.BACK, tipped[1])
		other.global_transform = owner.placement_grid.slot_around(1, 0)
		assert(_gaps(primary, other).max() < 0.02)
		if tipped[1] != 0.0: other.global_basis = other.global_basis * Basis(Vector3.BACK, 0.014) # As an older version left them.
		var at := primary.global_position
		for i in 2:
			owner.settings.grid_mode_enabled = false
			owner.placement_grid.reshape()
			owner.settings.grid_mode_enabled = true
			owner.placement_grid.reshape()
			assert(_gaps(primary, other).max() < 0.02, "Still edge to edge: %s, %s" % [_gaps(primary, other), tipped])
			for screen in owner.screens: assert(absf(screen.global_basis.z.y) < 0.002 and absf(screen.global_basis.x.y) < 0.002, "Upright: %s" % screen.global_basis)
			assert(absf(other.global_position.y - at.y) < 0.01 and primary.global_position.is_equal_approx(at), "As high as the main one")
	# One by itself, not in line with it, stays where it is.
	await _fresh()
	_around()
	var alone: VRScreen = owner.screens[1]
	owner.screens[0].global_transform = Transform3D(Basis(Vector3.RIGHT, 0.13), -Basis(Vector3.RIGHT, 0.13).z * 7.0)
	alone.global_transform = ScreenSnap.transform_at(Vector3(-2.0, 0.0, 6))
	var before := alone.global_transform
	owner.placement_grid.reshape()
	assert(alone.global_transform.is_equal_approx(before))

## One that was askew when taken hold of lines up exactly, though the hand hardly turned:
## out of line the rest of that goes bit by bit.
func _test_taken_askew() -> void:
	for turn in [Basis(), Basis(Vector3.RIGHT, 0.09) * Basis(Vector3.BACK, 0.1)]:
		for askew in [Basis(Vector3.BACK, 0.12), Basis(Vector3(1, 1, 0).normalized(), 0.15)]:
			await _fresh()
			_around()
			var primary: VRScreen = owner.screens[0]
			var other: VRScreen = owner.screens[1]
			primary.global_transform = Transform3D(turn, turn * Vector3(0, 0.6, -7))
			other.global_transform = owner.placement_grid.slot_around(1, 0)
			other.global_basis = other.global_basis * askew
			for i in 2: await physics_frame
			var start := await _take_from(Vector3.ZERO, other)
			for i in 12:
				owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, minf(i * 0.003, 0.02)), Vector3.ZERO) * start
				_frame(true)
			_let_go()
			assert(other.global_basis.y.angle_to(primary.global_basis.y) < 0.0005, "Parallel: %s" % rad_to_deg(other.global_basis.y.angle_to(primary.global_basis.y)))
			assert(other.own_turn == Quaternion.IDENTITY, "%s" % other.own_turn)

## The bar stays with the pointer on the way up, as the screen comes to tip.
func _test_follows_the_pointer() -> void:
	await _fresh()
	_around()
	var other: VRScreen = owner.screens[1]
	owner.screens[0].global_position = Vector3(0, 0, 7) # Out of the way.
	var start := await _take_from(Vector3.ZERO, other)
	var bar: Vector3 = other.global_transform.affine_inverse() * other.grab_bar.global_position
	var apart: float = (other.to_global(bar)).angle_to(-start.basis.z)
	var last := other.global_transform
	for i in 100:
		owner.hand_raycast.global_transform = Transform3D(Basis(start.basis.x, i * 0.01), Vector3.ZERO) * start
		for settle in 10: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
		_frame(true)
		assert((other.to_global(bar)).angle_to(-owner.hand_raycast.global_basis.z) < apart + 0.01, "%d: %s" % [i, (other.to_global(bar)).angle_to(-owner.hand_raycast.global_basis.z)])
		assert(absf(other.global_position.length() - 7.0) < 0.01)
		if i > 5: assert(last.basis.z.angle_to(other.global_basis.z) < 0.05)
		last = other.global_transform
	_let_go()
	assert(other.global_basis.z.angle_to(-other.global_position) < 0.01, "Up there it faces the viewer")

## The thumbstick sets its distance also where it is in line, until the hand pushes or pulls.
func _test_distance() -> void:
	await _fresh()
	_around()
	var other: VRScreen = owner.screens[1]
	other.global_transform = ScreenSnap.transform_at(Vector3(-_half(other) * 2.0 - 0.01, 0, 7.4))
	for i in 2: await physics_frame
	var start := await _take_from(Vector3.ZERO, other)
	for i in 30:
		owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, sin(i * 0.2) * 0.01), Vector3.ZERO) * start
		_frame(true)
	assert(absf(_from_centre(other).x - 7.0) < 0.001, "As far away as its neighbour: %s" % _from_centre(other))
	for i in 3: _flick(1.0)
	assert(absf(_from_centre(other).x - 7.3) < 0.001, "%s" % _from_centre(other))
	_let_go()
	assert(absf(_from_centre(other).x - 7.3) < 0.001, "And there it stays")
	for i in 2: await physics_frame
	start = await _take_from(Vector3.ZERO, other)
	_flick(1.0)
	assert(absf(_from_centre(other).x - 7.4) < 0.001)
	for i in 60:
		owner.hand_raycast.global_transform = start.translated_local(Vector3(0, 0, -minf(i * 0.01, 0.08)))
		for settle in 10: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1) # Whatever the clock says.
		_frame(true)
	assert(absf(_from_centre(other).x - 7.0) < 0.001, "Pushed by hand, it takes its neighbour's again: %s" % _from_centre(other))
	_let_go()

func _test_new_ones() -> void:
	await _fresh()
	_around()
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	var grid := owner.placement_grid
	grid.place_around(other, primary.global_position + Vector3(2.5, 0, 0))
	var at := ScreenSnap.place_of(other.global_position)
	assert(at.distance_to(Vector3(-_half(other) * 2.0, 0, 7)) < 0.001, "Beside it, not over it: %s" % at)
	assert(grid.slot_around(1, 0).is_equal_approx(other.global_transform), "As a preset has it")
	# With the main screen up high, next to it and above it.
	var before := primary.global_transform
	primary.global_transform = ScreenSnap.transform_at(Vector3(0.2, 0.14, 7))
	other.global_transform = grid.slot_around(1, 0)
	assert(_gaps(primary, other).max() < 0.02, "Slot beside: %s" % [_gaps(primary, other)])
	other.global_transform = grid.slot_around(0, 1)
	for x in [-1, 1]:
		var seen := _corner(other.global_transform, other.framed_size(), 0, x, -1).angle_to(_corner(primary.global_transform, primary.framed_size(), 0, x, 1))
		assert(seen < 0.01, "Slot above: %s" % seen)
	primary.global_transform = before
	# Pointed at from beside the centre, it goes where the pointer is.
	var from := Vector3(0.5, -0.3, 0.2)
	var pointed := grid.pointed_around(from, from + Vector3(0, 0.6, -0.4))
	assert(is_equal_approx(pointed.length(), 7.0) and (pointed - from).normalized().is_equal_approx(Vector3(0, 0.6, -0.4).normalized()))
	# Settings: saved, and the others untouched.
	assert(ScreenPlacementGrid.LABELS.size() == 4 and not ScreenPlacementGrid.single_surface(ScreenPlacementGrid.Shape.AROUND))
	owner.settings.grid_mode_enabled = false
	assert(not owner.settings.snaps_around() and not owner.settings.lays_out_grid())
	owner.settings.grid_mode_enabled = true
	for shape in 3:
		owner.settings.placement_grid_shape = shape
		assert(owner.settings.lays_out_grid() and not owner.settings.snaps_around())
