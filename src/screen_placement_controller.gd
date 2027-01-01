class_name ScreenPlacementController
extends RefCounted

var main: Node3D
var _owner: VRScreen
var _snap := ScreenPlacementGrid.SlowSnap.new()
var _radius := 4.0
var _guide: MultiMeshInstance3D
var _guide_centre := Vector3(INF, INF, INF)
var _guide_shape := -1
var _guide_step := Vector3.ZERO
var _guide_offset := Vector3.ZERO
var _snap_corner := 0
## The snapped corner's offset at drag start, with the screen's own radius. Snapping
## changes placement_radius, which moves a curved screen's real corner; sampling that
## would read as fast motion and release the snap every other frame.
var _corner_local := Vector3.ZERO
var _guide_radius := 0.0

var _radius_key: Array = []

func _init(owner: Node3D):
	main = owner

func shape() -> int:
	return main.settings.placement_grid_shape if main.settings.lays_out_grid() else ScreenPlacementGrid.Shape.ORIGINAL

## The surface's radius as a multiple of the primary's distance. Grid Curve
## 0% matches a "Slightly Curved" screen (VRScreen.get_cylinder_radius());
## 100% bends tighter than a surface centred on the viewer.
const LOOSEST_CURVE := 3.0
const TIGHTEST_CURVE := 0.76

## The surface radius per metre of viewing distance for a Grid Curve percentage.
## Curvature (1 / radius) changes evenly along the slider.
static func curve_factor(percent: float) -> float:
	return 1.0 / lerpf(1.0 / LOOSEST_CURVE, 1.0 / TIGHTEST_CURVE, clampf(percent / 100.0, 0.0, 1.0))

## Cylinder and sphere grids are one surface around the viewer, sized by the
## primary's distance (tighter with Grid Curve).
func radius() -> float:
	var primary: VRScreen = main.primary_screen
	if primary == null: return 4.0
	var current := shape()
	var key := [primary.get_instance_id(), primary.curvature, current]
	if key == _radius_key: return _radius
	_radius_key = key
	if ScreenPlacementGrid.single_surface(current):
		if primary.surface == current and primary.placement_radius > 0.0:
			_radius = primary.placement_radius # Keep the arrangement's own sphere.
		elif is_instance_valid(main.xr_camera):
			var away := distance(primary)
			_radius = clampf(away * curve_factor(main.settings.placement_grid_curve), 0.5, ReachLimit.max_surface_radius(away))
		else:
			_radius = 2.0
		if primary.surface != current:
			_set_surface(primary, current, _radius, _band_state(0.0, primary.mesh_size.y, _radius, current))
			# The primary's panel stays where it is; the surface lies behind it.
			primary.surface_inset = primary.panel_inset_now()
	else:
		if primary.on_surface(): _leave_surface(primary)
		_radius = primary.get_cylinder_radius() if primary.curvature > 0 else (maxf(distance(primary), 1.0) if is_instance_valid(main.xr_camera) else 4.0)
	return _radius

## Half-height of the capsule's straight section: the primary's own height on
## a cylinder grid, so its row is a plain cylinder and the rows above and below
## lie on the caps. A sphere grid has none.
func straight() -> float:
	if main.settings.placement_grid_shape != ScreenPlacementGrid.Shape.CYLINDER or main.primary_screen == null: return 0.0
	return main.primary_screen.mesh_size.y * 0.5

## Surface coordinates of a point in the anchor frame, and back.
func to_grid(local: Vector3) -> Vector3:
	return ScreenPlacementGrid.coordinates(local, shape(), radius(), straight())

func from_grid(point: Vector3) -> Transform3D:
	return ScreenPlacementGrid.point_transform(point, shape(), radius(), straight())

## The grid's origin frame: the primary's place at height 0. A primary resized
## on the surface may sit off the middle; the surface itself does not move.
func anchor() -> Transform3D:
	var primary: VRScreen = main.primary_screen
	if not primary.on_surface():
		return primary.global_transform
	var pose := primary.surface_pose()
	var basis := pose.basis.orthonormalized()
	if primary.on_cap():
		var frame := ScreenPlacementGrid.sphere_frame(pose, primary.surface_lat, primary.sphere_r())
		return Transform3D(frame.basis, frame.origin - frame.basis.z * primary.placement_radius)
	return Transform3D(basis, pose.origin - basis.y * primary.surface_y)

## Surface coordinates of a screen's centre. A sphere screen's node sits at its
## patch's middle latitude, which is not quite its middle grid height.
func screen_centre(screen: VRScreen) -> Vector3:
	return _centre_at(screen, screen.surface_pose().origin)

## The point of the surface a panel in front of it is at, whichever way the panel faces:
## straight out from the middle of the sphere its row is on, or from the axis.
func _surface_behind(screen: VRScreen) -> Vector3:
	if screen.surface_inset == 0.0: return screen.global_position
	var middle := Vector3(0, 0, radius())
	var offset := anchor().affine_inverse() * screen.global_position - middle
	if screen.on_cap():
		offset = offset.normalized() * ScreenPlacementGrid.sphere_radius(radius(), straight())
	else:
		var out := Vector2(offset.x, offset.z).normalized() * radius()
		offset = Vector3(out.x, offset.y, out.y)
	return anchor() * (middle + offset)

func _centre_at(screen: VRScreen, at: Vector3) -> Vector3:
	var centre := to_grid(anchor().affine_inverse() * at)
	if screen.on_cap():
		centre.y += screen.surface_y - ScreenPlacementGrid.cap_y(screen.surface_lat,
			ScreenPlacementGrid.side_of(screen.surface_y), screen.placement_radius, screen.surface_straight)
	centre.z = 0.0
	return centre

## The surface coordinates for a screen that isn't on the surface, where it is. For
## one that was, its node is at its patch's middle latitude, as in screen_centre():
## taken as its middle height, it came back lower each time the grid was turned on.
func _centre_from_pose(screen: VRScreen) -> Vector3:
	var local := anchor().affine_inverse() * screen.global_position
	var centre := to_grid(local)
	var r := radius()
	if screen.has_meta(&"placement_grid_owned") and not ScreenPlacementGrid.in_straight(centre.y, straight()):
		var offset := local - Vector3(0, 0, r)
		centre.y = ScreenPlacementGrid.band_centre_y(asin(clampf(offset.y / maxf(offset.length(), 0.001), -1.0, 1.0)), screen.mesh_size.y, r, straight())
	return centre

## The lattice runs through the primary's corners, with a whole number of steps
## across its width and height, so all four corners lie on grid points.
func lattice() -> Dictionary:
	var primary: VRScreen = main.primary_screen
	var current := shape()
	var r := radius()
	var inverse := anchor().affine_inverse() * primary.surface_pose()
	var corner := primary.grid_corner_point if primary.on_surface() else primary.corner_surface_point
	var top_right := ScreenPlacementGrid.coordinates(inverse * corner.call(1), current, r, straight())
	var bottom_left := ScreenPlacementGrid.coordinates(inverse * corner.call(2), current, r, straight())
	var nominal: float = main.settings.placement_grid_spacing
	var span := (top_right - bottom_left).abs()
	var nx := maxi(1, roundi(span.x / nominal))
	var ny := maxi(1, roundi(span.y / nominal))
	var steps := Vector3(maxf(span.x / nx, 0.001), maxf(span.y / ny, 0.001), nominal)
	var offset := Vector3(top_right.x, top_right.y, 0.0 if ScreenPlacementGrid.single_surface(current) else top_right.z)
	return {"steps": steps, "offset": offset}

static func corner_signs(index: int) -> Vector2:
	return Vector2(-1.0 if index in [0, 2] else 1.0, 1.0 if index < 2 else -1.0)

## Where a screen of this height centred at grid height y lies on the surface.
func _band_state(y: float, height: float, r: float, current: int) -> Dictionary:
	var h := straight() if current == ScreenPlacementGrid.Shape.CYLINDER else 0.0
	var info := ScreenPlacementGrid.band(y, height, r, h)
	return {"y": y, "on_cap": info.on_cap, "straight": h, "lat": info.lat, "info": info}

func _set_surface(screen: VRScreen, surface_shape: int, r: float, state: Dictionary) -> void:
	var changed: bool = screen.surface != surface_shape or absf(screen.placement_radius - r) > 0.0001 \
		or absf(screen.surface_lat - state.lat) > 0.0002 or screen.surface_on_cap != state.on_cap \
		or absf(screen.surface_y - state.y) > 0.0002 or absf(screen.surface_straight - state.straight) > 0.0002
	screen.surface = surface_shape
	screen.placement_radius = r
	screen.surface_lat = state.lat
	screen.surface_y = state.y
	screen.surface_straight = state.straight
	screen.surface_on_cap = state.on_cap
	if surface_shape == ScreenPlacementGrid.Shape.ORIGINAL: screen.surface_inset = 0.0
	if changed:
		screen.apply_curvature()

func _leave_surface(screen: VRScreen) -> void:
	_set_surface(screen, ScreenPlacementGrid.Shape.ORIGINAL, 0.0, {"y": 0.0, "on_cap": false, "straight": 0.0, "lat": 0.0})

## The furthest from the centre a screen on this surface may be. The rows above and
## below a tall primary on a cylinder grid lie on a slightly larger sphere. The surface is
## centred as high up as the primary, and ahead of the viewer if that is a far panel with
## the surface behind it: that much further away it gets above, below and in front.
## `frame`: the grid's (anchor()).
func _furthest(r: float, straight_height: float, frame: Transform3D) -> float:
	var middle := frame * Vector3(0, 0, r) - WorkspaceStability.centre_of(main).origin
	var off := Vector2(middle.dot(frame.basis.y.normalized()), maxf(-middle.dot(frame.basis.z.normalized()), 0.0)).length()
	return maxf(ReachLimit.MAX_SCREEN_DISTANCE, ScreenPlacementGrid.sphere_radius(r, straight_height) + off) + ReachLimit.SLACK

## `centre`, brought along the surface towards the primary as far as it takes to be within
## reach: the surface may go round behind the viewer further away than screens may be.
func _within_reach(centre: Vector3, height: float, r: float, current: int, frame: Transform3D) -> Vector3:
	var middle := WorkspaceStability.centre_of(main).origin
	var state := _band_state(centre.y, height, r, current)
	var most := _furthest(r, state.straight, frame)
	var away := func(point: Vector3) -> float:
		var at := _band_state(point.y, height, r, current)
		return middle.distance_to(frame * ScreenPlacementGrid.band_transform(point.x, point.y, at.info, r, at.straight).origin)
	if away.call(centre) <= most: return centre
	centre.x = _arc_delta(centre.x, r)
	var near := 0.0
	var far := 1.0
	for i in 24:
		var share := (near + far) * 0.5
		if away.call(centre * share) <= most: near = share
		else: far = share
	return centre * near

## Put a screen's centre at surface coordinates of the grid.
func _place(screen: VRScreen, centre: Vector3, current: int, r: float, frame := Transform3D()) -> void:
	centre.y = ScreenPlacementGrid.clamp_sphere_centre_y(centre.y, screen.mesh_size.y * 0.5, r,
		straight() if current == ScreenPlacementGrid.Shape.CYLINDER else 0.0)
	# The primary is laid in the grid frame it defined before the change.
	if frame == Transform3D(): frame = anchor()
	if screen != main.primary_screen: centre = _within_reach(centre, screen.mesh_size.y, r, current, frame)
	var state := _band_state(centre.y, screen.mesh_size.y, r, current)
	var pose := frame * ScreenPlacementGrid.band_transform(centre.x, centre.y, state.info, r, state.straight)
	_set_surface(screen, current, r, state)
	screen.surface_inset = screen.panel_inset_now()
	screen.global_transform = pose * Transform3D(Basis.IDENTITY, Vector3(0, 0, screen.surface_inset))
	screen.own_turn = Quaternion.IDENTITY

## Where a new screen of this size, put at `world` (a grid_cell_transform()),
## would appear once laid on the grid: its pose, and the composition layer
## shape that draws it there. Used for the tab-drop outline.
func preview(world: Transform3D, size: Vector2, curvature: int) -> Dictionary:
	var current := shape()
	if not ScreenPlacementGrid.single_surface(current):
		var view_distance := 2.0
		if is_instance_valid(main.xr_camera):
			view_distance = maxf(world.origin.distance_to(main.xr_camera.global_position), 0.5)
		var curve_radius: float = view_distance * ([100.0, 3.0, 2.0][clampi(curvature, 0, 2)])
		if main.settings.snaps_around():
			curve_radius = ScreenSnap.bend_radius(curvature, world.origin.distance_to(WorkspaceStability.centre_of(main).origin))
		return {"kind": &"cylinder", "screen": world, "size": size, "radius": curve_radius}
	return surface_preview(to_grid(anchor().affine_inverse() * world.origin), size, curvature)

## As preview(), for a screen centred at surface coordinates `centre`.
func surface_preview(centre: Vector3, size: Vector2, curvature := -1) -> Dictionary:
	var current := shape()
	var r := radius()
	var h := straight() if current == ScreenPlacementGrid.Shape.CYLINDER else 0.0
	if curvature < 0: curvature = main.primary_screen.curvature if main.primary_screen else 2
	centre.y = ScreenPlacementGrid.clamp_sphere_centre_y(centre.y, size.y * 0.5, r, h)
	centre = _within_reach(centre, size.y, r, current, anchor())
	var state := _band_state(centre.y, size.y, r, current)
	var pose := anchor() * ScreenPlacementGrid.band_transform(centre.x, centre.y, state.info, r, state.straight)
	if curvature < 2:
		# A Flat or Slight Curve panel in front of its place (see _place()).
		var inset := ScreenPlacementGrid.panel_inset(curvature, size, r, state.straight, state.info)
		var panel_r := ScreenPlacementGrid.panel_radius(curvature, r)
		return {"kind": &"cylinder", "screen": pose * Transform3D(Basis.IDENTITY, Vector3(0, 0, inset)), "size": size,
			"radius": r * 100.0 if is_inf(panel_r) else panel_r}
	if not state.on_cap:
		return {"kind": &"cylinder", "screen": pose, "size": size, "radius": r}
	var sphere := ScreenPlacementGrid.sphere_radius(r, state.straight)
	var side := ScreenPlacementGrid.side_of(centre.y)
	return {"kind": &"sphere", "screen": pose, "size": size, "radius": sphere,
		"frame": ScreenPlacementGrid.sphere_frame(pose, state.lat, sphere), "horizontal": size.x / r,
		"upper": ScreenPlacementGrid.cap_lat(centre.y + size.y * 0.5, side, r, state.straight),
		"lower": ScreenPlacementGrid.cap_lat(centre.y - size.y * 0.5, side, r, state.straight)}

## Where the ray from `from` through `point` meets the grid surface, in
## surface coordinates; null if it doesn't (or the grid isn't a surface).
func ray_grid_point(from: Vector3, point: Vector3) -> Variant:
	var current := shape()
	if not ScreenPlacementGrid.single_surface(current) or main.primary_screen == null: return null
	var direction := point - from
	if direction.length() < 0.0001: return null
	direction = direction.normalized()
	var r := radius()
	var h := straight()
	var inverse := anchor().affine_inverse()
	# Depth in front of the surface falls along a ray leaving the viewer.
	var near := 0.0
	var far := r * 4.0
	if ScreenPlacementGrid.coordinates(inverse * from, current, r, h).z <= 0.0: return null
	if ScreenPlacementGrid.coordinates(inverse * (from + direction * far), current, r, h).z > 0.0: return null
	for i in range(40):
		var middle := (near + far) * 0.5
		if ScreenPlacementGrid.coordinates(inverse * (from + direction * middle), current, r, h).z > 0.0:
			near = middle
		else:
			far = middle
	var hit := ScreenPlacementGrid.coordinates(inverse * (from + direction * far), current, r, h)
	hit.z = 0.0
	return hit

## Where a new screen of this size dropped along the pointer ray goes on the
## surface (its centre, in surface coordinates): centred on the pointer, its
## corner nearest the primary on the lattice, as a dragged screen snaps. If
## that overlaps a screen, the nearest spot edge to edge with one instead.
## null if the ray misses the surface or no candidate fits.
func drop_centre(from: Vector3, point: Vector3, size: Vector2, exclude: VRScreen = null) -> Variant:
	var hit = ray_grid_point(from, point)
	if hit == null: return null
	var grid := lattice()
	var steps: Vector3 = grid.steps
	var offset: Vector3 = grid.offset
	var primary_centre := screen_centre(main.primary_screen)
	var half := Vector3(size.x * 0.5, size.y * 0.5, 0.0)
	var signs := Vector2(signf(primary_centre.x - hit.x), signf(primary_centre.y - hit.y))
	if signs.x == 0.0: signs.x = 1.0
	if signs.y == 0.0: signs.y = 1.0
	var corner := Vector3(hit.x + signs.x * half.x, hit.y + signs.y * half.y, 0.0)
	corner = Vector3(offset.x + roundf((corner.x - offset.x) / steps.x) * steps.x,
		offset.y + roundf((corner.y - offset.y) / steps.y) * steps.y, 0.0)
	var base := corner - Vector3(signs.x * half.x, signs.y * half.y, 0.0)
	var r := radius()
	var h := straight()
	base.y = ScreenPlacementGrid.clamp_sphere_centre_y(base.y, half.y, r, h)
	var others: Array = []
	for screen in main.screens:
		if screen == exclude or not is_instance_valid(screen) or not screen.visible: continue
		if screen != main.primary_screen and not screen.on_surface(): continue
		others.append({"centre": screen_centre(screen), "half": Vector2(screen.mesh_size) * 0.5})
	if _drop_free(base, half, others, r): return base
	var candidates: Array = []
	for other in others:
		var c: Vector3 = other.centre
		var oh: Vector2 = other.half
		# Beside it at the snapped row, or above/below it at the snapped column.
		candidates.append(Vector3(c.x + oh.x + half.x, base.y, 0))
		candidates.append(Vector3(c.x - oh.x - half.x, base.y, 0))
		candidates.append(Vector3(base.x, c.y + oh.y + half.y, 0))
		candidates.append(Vector3(base.x, c.y - oh.y - half.y, 0))
		# Its neighbours' slots: straight beside, above or below it.
		candidates.append(Vector3(c.x + oh.x + half.x, c.y, 0))
		candidates.append(Vector3(c.x - oh.x - half.x, c.y, 0))
		candidates.append(Vector3(c.x, c.y + oh.y + half.y, 0))
		candidates.append(Vector3(c.x, c.y - oh.y - half.y, 0))
	var best = null
	var best_distance := INF
	for candidate: Vector3 in candidates:
		candidate.y = ScreenPlacementGrid.clamp_sphere_centre_y(candidate.y, half.y, r, h)
		var distance := Vector2(_arc_delta(candidate.x - hit.x, r), candidate.y - hit.y).length_squared()
		if distance < best_distance and _drop_free(candidate, half, others, r):
			best = candidate
			best_distance = distance
	return best

## Grid x is arc length, so the two ends of the map meet behind the viewer.
static func _arc_delta(dx: float, r: float) -> float:
	return wrapf(dx, -PI * r, PI * r)

static func _drop_free(centre: Vector3, half: Vector3, others: Array, r: float) -> bool:
	const EDGE := 0.005 # Screens meeting edge to edge don't overlap.
	for other in others:
		var c: Vector3 = other.centre
		var oh: Vector2 = other.half
		if absf(_arc_delta(centre.x - c.x, r)) < half.x + oh.x - EDGE and absf(centre.y - c.y) < half.y + oh.y - EDGE:
			return false
	return true

## Lay a dropped screen on the surface, centred at surface coordinates.
func place_dropped(screen: VRScreen, centre: Vector3) -> void:
	_place(screen, centre, shape(), radius())
	screen.set_meta(&"placement_grid_owned", true)
	screen.grid_pos = Vector2i(-1, -1)

var _keeping := false

## Run `change` (a resize, a curvature switch) without anything leaving the
## grid: every screen's grid position is noted first and the screens are laid
## back there on the surface afterwards. A cylinder grid's middle row follows
## the primary's height, so a resize anywhere can move the surface itself.
## The primary is laid back too unless `change` placed it (a pinned resize).
func keep_grid(change: Callable, place_primary := true) -> void:
	var current := shape()
	var primary: VRScreen = main.primary_screen
	if _keeping or primary == null or not ScreenPlacementGrid.single_surface(current) or primary.surface != current:
		change.call()
		return
	_keeping = true
	var r := primary.placement_radius
	var frame := anchor()
	var centres := {}
	for screen in main.screens:
		if is_instance_valid(screen) and screen.surface == current: centres[screen] = screen_centre(screen)
	change.call()
	_radius_key = []
	if place_primary and centres.has(primary):
		_place(primary, centres[primary], current, r, frame)
		primary.apply_curvature()
	for screen in centres:
		if screen != primary and is_instance_valid(screen) and main.screens.has(screen): _place(screen, centres[screen], current, r)
	_keeping = false
	if main.comp and main.comp.in_use: main.comp.update_cylinder_params()

## Grid Curve changed: the surface bends tighter or looser around the primary,
## which stays where it is. Every screen keeps its grid position (arc metres).
func set_curve(percent: int) -> void:
	var old: int = main.settings.placement_grid_curve
	main.settings.placement_grid_curve = clampi(percent, 0, 100)
	var current := shape()
	var primary: VRScreen = main.primary_screen
	if primary == null or not ScreenPlacementGrid.single_surface(current) or primary.surface != current: return
	finish()
	var from := primary.placement_radius
	var away := distance(primary)
	if from >= ReachLimit.MAX_SCREEN_DISTANCE - 0.001 and away > 0.0:
		# At the limit it isn't what the slider asked for: bend it from what that was.
		var loosest := minf(away * LOOSEST_CURVE, ReachLimit.uncapped_surface_radius(away))
		from = maxf(from, loosest * curve_factor(old) / LOOSEST_CURVE)
	var widest := minf(maxf(primary.placement_radius, ReachLimit.max_surface_radius(away)), ReachLimit.MAX_SCREEN_DISTANCE)
	_bend(clampf(from * curve_factor(main.settings.placement_grid_curve) / curve_factor(old), 0.5, widest))

## A layout saved when the surface could be wider than screens may be far away
## is laid on the widest one there is now.
func limit_radius() -> void:
	var primary: VRScreen = main.primary_screen
	if primary == null or not ScreenPlacementGrid.single_surface(shape()) or primary.surface != shape(): return
	if primary.placement_radius > ReachLimit.MAX_SCREEN_DISTANCE: _bend(ReachLimit.MAX_SCREEN_DISTANCE)

func _bend(new_radius: float) -> void:
	var primary: VRScreen = main.primary_screen
	var current := shape()
	var centres := {}
	_radius_key = []
	for screen in main.screens:
		if screen != primary and is_instance_valid(screen) and screen.surface == current: centres[screen] = screen_centre(screen)
	primary.placement_radius = new_radius
	_radius_key = []
	var r := radius()
	primary.surface_inset = primary.panel_inset_now()
	primary.apply_curvature()
	for screen in centres: _place(screen, centres[screen], current, r)
	if main.comp and main.comp.in_use: main.comp.update_cylinder_params()

## A screen restored from a surface of another radius: it keeps its grid position
## on the present one.
func refit(screen: VRScreen) -> void:
	var primary: VRScreen = main.primary_screen
	var current := shape()
	if screen == primary or primary == null or not screen.on_surface() or screen.surface != current: return
	var r := radius()
	if absf(screen.placement_radius - r) < 0.001: return
	var was := primary.placement_radius
	primary.placement_radius = screen.placement_radius
	_radius_key = []
	var centre := screen_centre(screen)
	primary.placement_radius = was
	_radius_key = []
	_place(screen, centre, current, r)

## Brings a screen on the surface that is out of reach back along it. False: it isn't on it.
func keep_in_reach(screen: VRScreen) -> bool:
	if screen == main.primary_screen or main.primary_screen == null: return false
	if not screen.on_surface() or screen.surface != shape() or main.primary_screen.surface != shape(): return false
	if distance(screen) > _furthest(radius(), straight(), anchor()): _place(screen, screen_centre(screen), shape(), radius())
	return true

## How near and far the primary can be for the screens on the surface, which go
## with it as one piece, to stay within reach. `starts`: where they were with it at `held`.
func carry_limits(held: Transform3D, starts: Dictionary) -> Vector2:
	var limits := Vector2(0.0, INF)
	if not ScreenPlacementGrid.single_surface(shape()): return limits
	var most := _furthest(radius(), straight(), anchor())
	for screen in starts:
		if not is_instance_valid(screen) or not screen.on_surface(): continue
		var from: Vector3 = held.orthonormalized().affine_inverse() * starts[screen].origin
		var room := sqrt(maxf(most * most - from.x * from.x - from.y * from.y, 0.0))
		limits = Vector2(maxf(limits.x, from.z - room), minf(limits.y, from.z + room))
	return limits if limits.x <= limits.y else Vector2(0.0, INF)

## The move that brings the screens held together by the grip within reach, as one piece.
## One above or below the primary may have been further away (_furthest()): as far is fine.
func group_correction(held: Array) -> Vector3:
	var middle := WorkspaceStability.centre_of(main).origin
	var on_surface := ScreenPlacementGrid.single_surface(shape())
	var most := maxf(ReachLimit.MAX_SCREEN_DISTANCE, ScreenPlacementGrid.sphere_radius(radius(), straight())) + ReachLimit.SLACK if on_surface \
			else (ReachLimit.MAX_SCREEN_DISTANCE if main.settings.snaps_around() else ReachLimit.MAX_NEIGHBOUR_DISTANCE)
	if on_surface:
		for screen in main.grab_group_start_transforms:
			if is_instance_valid(screen) and screen.on_surface():
				most = maxf(most, main.grab_group_start_transforms[screen].origin.distance_to(middle) + 0.001)
	var moved := Vector3.ZERO
	for i in 40:
		var worst := Vector3.ZERO
		for screen: VRScreen in held:
			var offset := screen.global_position + moved - middle
			if offset.length() > maxf(worst.length(), most): worst = offset
		if worst == Vector3.ZERO: break
		moved -= worst.normalized() * (worst.length() - most + 0.001)
	return moved

## Put a screen onto the current grid surface where it already is, or take it
## off a surface it no longer belongs to.
func adhere(screen: VRScreen) -> void:
	if main.primary_screen == null: return
	var current := shape()
	var r := radius()
	if screen == main.primary_screen: return
	if not ScreenPlacementGrid.single_surface(current):
		if screen.on_surface(): _leave_surface(screen)
		if main.settings.snaps_around(): _belongs_around(screen)
		return
	_place(screen, screen_centre(screen) if screen.surface == current else _centre_from_pose(screen), current, r)

## The grid shape or grid mode changed: move every grid screen onto the new surface.
func reshape() -> void:
	finish()
	_radius_key = []
	if main.primary_screen == null: return
	radius()
	for screen in main.screens:
		if screen != main.primary_screen and (screen.has_meta(&"placement_grid_owned") or screen.on_surface()):
			adhere(screen)
	if main.settings.snaps_around(): _stand_up()
	# Off a surface a screen bends by its own distance, which Around You differs.
	for screen in main.screens:
		if screen.needs_reshape(): screen.apply_curvature()
	if main.comp and main.comp.in_use: main.comp.update_cylinder_params()

## The primary was moved. With nothing else on the surface yet, re-centre the
## surface on the viewer at the primary's new distance.
func primary_released() -> void:
	var primary: VRScreen = main.primary_screen
	if primary == null or not primary.on_surface(): return
	for screen in main.screens:
		if screen != primary and screen.on_surface(): return
	var keep := primary.surface
	primary.surface = ScreenPlacementGrid.Shape.ORIGINAL
	primary.placement_radius = 0.0
	primary.surface_lat = 0.0
	primary.surface_y = 0.0
	primary.surface_straight = 0.0
	primary.surface_on_cap = false
	_radius_key = []
	radius()
	if primary.surface != keep: primary.apply_curvature()

## A screen's own distance in metres, from the centre of the workspace.
func distance(screen: VRScreen) -> float:
	if not is_instance_valid(main.xr_camera): return 0.0
	return screen.global_position.distance_to(WorkspaceStability.centre_of(main).origin)

## The user took hold of `screen` with the grip: it leaves the grid until it is
## dragged with the trigger again. The primary never does: the grid is laid out
## from it, and goes along with it (see goes_along()).
func take_off_grid(screen: VRScreen) -> void:
	finish()
	if screen == main.primary_screen: return
	if not main.settings.lays_out_grid() and not screen.on_surface():
		screen.grid_mode = false
	else:
		_free(screen)
		screen.apply_curvature()

## Around You: a screen placed there stays where it is put, by its own numbers and not
## a grid slot, and is laid on a surface when another shape is chosen.
func _belongs_around(screen: VRScreen) -> void:
	screen.set_meta(&"placement_grid_owned", true)
	screen.grid_mode = true
	screen.grid_pos = Vector2i(-1, -1)

## Around You: where the pointer from `from` through `point` is as far away as the main screen.
func pointed_around(from: Vector3, point: Vector3) -> Vector3:
	if from == Vector3.INF or from.distance_to(point) < 0.001: return point
	var centre := WorkspaceStability.centre_of(main).origin
	var direction := (point - from).normalized()
	var reach := ReachLimit.reach_to(from - centre, direction, distance(main.primary_screen), from.distance_to(point))
	return point if is_nan(reach) else from + direction * reach

## Where a screen of this size goes that is wanted in the direction of `point`: as far away
## as the main screen, in line with the others and not over one. `size`: with its frame.
func pose_around(point: Vector3, size: Vector2, curvature: int, exclude: VRScreen = null) -> Transform3D:
	var centre := WorkspaceStability.centre_of(main).origin
	var at := ScreenSnap.place_of(point - centre)
	at.y = clampf(at.y, -ScreenGrab.MAX_ELEVATION, ScreenGrab.MAX_ELEVATION)
	var limits := ReachLimit.distance_limits(size)
	at.z = clampf(distance(main.primary_screen), limits.x, limits.y)
	return Transform3D(Basis(), centre) * ScreenSnap.new(size, curvature, limits).free_place(at, ScreenSnap.others_of(main.screens, exclude, centre))

func place_around(screen: VRScreen, point: Vector3) -> void:
	if screen.on_surface(): _leave_surface(screen)
	var pose := pose_around(point, screen.framed_size(), screen.curvature, screen)
	# The next one along a row of wide screens would be behind the viewer. If it can't be
	# where it is wanted either, it goes where one is looked for.
	var centre := WorkspaceStability.centre_of(main).origin
	if is_behind(pose.origin) or (point - centre).angle_to(pose.origin - centre) > ScreenSnap.MOST_CATCH * ScreenSnap.HOLD: pose = _pose_in_view(screen, pose)
	screen.global_transform = pose
	screen.own_turn = Quaternion.IDENTITY
	_belongs_around(screen)

## With its middle further round than this from the main screen's a screen is behind the
## viewer: they face that one, and recentring brings all of them round together.
const BEHIND := deg_to_rad(120.0)

func is_behind(at: Vector3) -> bool:
	if main.primary_screen == null: return false
	var centre := WorkspaceStability.centre_of(main).origin
	return (main.primary_screen.global_position - centre).angle_to(at - centre) > BEHIND

## The first free place that isn't behind the viewer: right, left or above the main screen,
## then the same by the others, and below them last. `otherwise` if there is none.
func _pose_in_view(screen: VRScreen, otherwise: Transform3D) -> Transform3D:
	var centre := WorkspaceStability.centre_of(main).origin
	var size := screen.framed_size()
	var limits := ReachLimit.distance_limits(size)
	var away := clampf(distance(main.primary_screen), limits.x, limits.y)
	var others := ScreenSnap.others_of(main.screens, screen, centre)
	others.sort_custom(func(a, b): return a.id == main.primary_screen.get_instance_id() and b.id != a.id)
	var snap := ScreenSnap.new(size, screen.curvature, limits)
	for kinds in [[[ScreenSnap.BEFORE, ScreenSnap.MIDDLE], [ScreenSnap.AFTER, ScreenSnap.MIDDLE], [ScreenSnap.MIDDLE, ScreenSnap.AFTER]],
			[[ScreenSnap.MIDDLE, ScreenSnap.BEFORE]]]:
		for other in others:
			for kind in kinds:
				var pose := Transform3D(Basis(), centre) * snap.spot(other, kind[0], kind[1], away)
				if is_behind(pose.origin) or absf(ScreenSnap.place_of(pose.origin - centre).y) > ScreenGrab.MAX_ELEVATION: continue
				if not snap._covers_any(Transform3D(pose.basis, pose.origin - centre), others): return pose
	return otherwise

## Brings every screen that is behind the viewer to a free place that isn't. How many.
func bring_into_view() -> int:
	var primary: VRScreen = main.primary_screen
	if primary == null: return 0
	finish()
	var brought := 0
	for screen: VRScreen in main.screens:
		if screen == primary or screen.room_held or not is_behind(screen.global_position): continue
		var current := shape()
		if ScreenPlacementGrid.single_surface(current):
			var centre = drop_centre(WorkspaceStability.centre_of(main).origin, primary.global_position, screen.mesh_size, screen)
			if centre == null: continue
			place_dropped(screen, centre)
			screen.grid_mode = true
		elif main.settings.lays_out_grid():
			if primary.grid_pos == Vector2i(-1, -1): primary.grid_pos = Vector2i(3, 1)
			var taken := [primary.grid_pos]
			for other: VRScreen in main.screens:
				if other != screen and other != primary and other.grid_mode and other.grid_pos.x >= 0: taken.append(other.grid_pos)
			var cell: Vector2i = main.nearest_free_grid_cell(primary.global_position, taken, primary.grid_pos.x, primary.grid_pos.y)
			if cell.x < 0: continue
			screen.grid_mode = true
			screen.grid_pos = cell
			screen.global_transform = main.grid_cell_transform(cell.x, cell.y, primary.grid_pos.x, primary.grid_pos.y)
			screen.own_turn = Quaternion.IDENTITY
			adhere(screen)
		else:
			var pose := _pose_in_view(screen, screen.global_transform)
			if is_behind(pose.origin): continue
			if screen.on_surface(): _leave_surface(screen)
			screen.global_transform = pose
			screen.own_turn = Quaternion.IDENTITY
			if main.settings.snaps_around(): _belongs_around(screen)
		screen.apply_curvature()
		brought += 1
	if brought > 0 and main.comp and main.comp.in_use: main.comp.update_cylinder_params()
	return brought

## Around You: a preset's slot, `across` to the right of the main screen and `up` from it, in screens.
func slot_around(across: float, up: float) -> Transform3D:
	var primary: VRScreen = main.primary_screen
	var centre := WorkspaceStability.centre_of(main).origin
	var pose := primary.global_transform.orthonormalized()
	var size := primary.framed_size()
	var other := ScreenSnap.neighbour(0, Transform3D(pose.basis, pose.origin - centre), size, primary.curvature)
	for i in roundi(absf(up)):
		var snap := ScreenSnap.new(size, primary.curvature, ReachLimit.distance_limits(size))
		other.place = snap._at_height(ScreenSnap.AFTER if up > 0.0 else ScreenSnap.BEFORE, other, other.place, false)
		other.tip = ScreenSnap.tip(other.place.y)
	other.place.x -= across * 2.0 * ScreenSnap.half_round(size, primary.curvature, other.place)
	return Transform3D(pose.basis, centre) * ScreenSnap.transform_at(other.place)

## Around You: screens that face the viewer come to stand upright where they are, unless
## the grip turned the whole arrangement. Those in line with the main screen, as upright as
## that one is, come along with it as one piece: each by itself, they ended up in steps.
## A turn of one too slight to be meant goes too.
const SLIGHT_TURN := deg_to_rad(3.0)
const IN_LINE := deg_to_rad(2.0)
func _stand_up() -> void:
	var centre := WorkspaceStability.centre_of(main).origin
	var arrangement: Transform3D = main.primary_screen.arranged_transform()
	if absf(ScreenGrab.roll_of(arrangement.basis)) > ScreenSnap.FACING or absf(ScreenSnap.place_of(arrangement.origin - centre).y) > ScreenSnap.TIPPED: return
	for screen: VRScreen in main.screens:
		if screen.own_turn.get_angle() < SLIGHT_TURN or TAU - screen.own_turn.get_angle() < SLIGHT_TURN: screen.own_turn = Quaternion.IDENTITY
	var in_line: Array[VRScreen] = []
	var upright := Transform3D(ScreenSnap.transform_at(ScreenSnap.place_of(arrangement.origin - centre)).basis * Basis(main.primary_screen.own_turn), arrangement.origin)
	var together: Transform3D = upright * main.primary_screen.global_transform.orthonormalized().affine_inverse()
	for screen: VRScreen in main.screens:
		if screen.room_held: continue
		if screen != main.primary_screen and screen.global_basis.y.angle_to(main.primary_screen.global_basis.y) < IN_LINE:
			in_line.append(screen)
	for screen: VRScreen in in_line:
		screen.global_transform = together * screen.global_transform
		# What little it was off by goes too.
		if main.primary_screen.own_turn == Quaternion.IDENTITY: screen.global_basis = Basis(Quaternion(screen.global_basis.y.normalized(), upright.basis.y)) * screen.global_basis
	for screen: VRScreen in main.screens:
		if screen.room_held or screen in in_line: continue
		var place := ScreenSnap.place_of(screen.global_position - centre)
		var basis := ScreenSnap.transform_at(place).basis
		if screen.arranged_transform().basis.z.angle_to(basis.z) > ScreenSnap.TIPPED: continue
		screen.global_basis = basis * Basis(screen.own_turn)

## Around You: the screens attached to the primary, edge to edge with it or with another one
## that is. One the grip moved by itself isn't, until it is dragged with the trigger.
static func attached(owner: Node3D) -> Array:
	var primary: VRScreen = owner.primary_screen
	if not owner.settings.snaps_around() or primary == null or not primary.is_inside_tree(): return []
	var middle := WorkspaceStability.centre_of(owner).origin
	var as_seen := func(screen: VRScreen) -> Dictionary:
		var pose := screen.global_transform.orthonormalized()
		return ScreenSnap.neighbour(0, Transform3D(pose.basis, pose.origin - middle), screen.framed_size(), screen.curvature)
	var rest := {}
	for screen: VRScreen in owner.screens:
		if screen != primary and is_instance_valid(screen) and screen.is_inside_tree() and screen.grid_mode and not screen.room_held:
			rest[screen] = as_seen.call(screen)
	var found := []
	var ends := [as_seen.call(primary)]
	while not ends.is_empty():
		var end: Dictionary = ends.pop_back()
		for screen in rest.keys():
			if not ScreenSnap.touching(end, rest[screen]): continue
			found.append(screen)
			ends.append(rest[screen])
			rest.erase(screen)
	return found

## The screens that keep their place by the primary as it is, however it is turned.
static func hanging(owner: Node3D) -> Array:
	if owner.settings.snaps_around(): return attached(owner)
	return owner.screens.filter(func(screen): return hangs_on_primary(owner, screen))

## The screens a drag of the primary takes along. The trigger takes all of them, but in
## Around You, where each has its own place, only the attached ones, as the grip does.
func taken_along(by_grip: bool) -> Array:
	var others: Array = main.screens.filter(func(screen): return screen != main.primary_screen)
	if main.settings.snaps_around() and not main.settings.secondary_screens_locked: return attached(main)
	return others.filter(goes_along) if by_grip else others

## Whether the grip takes `screen` along with the primary: with Grid Mode on, the
## screens on the grid move and turn as one piece. Locked ones can't be moved
## themselves, so they aren't left behind either.
func goes_along(screen: VRScreen) -> bool:
	if screen == main.primary_screen or not main.settings.grid_mode_enabled: return false
	if main.settings.secondary_screens_locked: return true
	if main.settings.snaps_around(): return screen in attached(main)
	return screen.on_surface() if ScreenPlacementGrid.single_surface(shape()) else screen.grid_mode

## Whether `screen` hangs on the primary as it is: laid on its grid. The others,
## loose, go by where the primary is without the turn the grip gave it.
static func hangs_on_primary(owner: Node3D, screen: VRScreen) -> bool:
	if screen == owner.primary_screen or not is_instance_valid(screen): return false
	if screen.on_surface(): return true
	return owner.settings.lays_out_grid() and screen.grid_mode \
			and not ScreenPlacementGrid.single_surface(owner.settings.placement_grid_shape)

## The pose the primary is brought into view or centred by: as it is when others
## hang on it, or else as arranged. Loose screens then need loose_delta().
static func group_pose(owner: Node3D, primary: VRScreen) -> Transform3D:
	return primary.arranged_transform() if hanging(owner).is_empty() else primary.global_transform.orthonormalized()

## The move for the loose screens when `delta` moves group_pose(): one the grip
## turned the grid by isn't undone on screens that never made it.
static func loose_delta(owner: Node3D, primary: VRScreen, delta: Transform3D) -> Transform3D:
	return delta * group_pose(owner, primary) * primary.arranged_transform().affine_inverse()

## Takes it off the grid for now. It still belongs there: reshape() lays it back.
func _free(screen: VRScreen) -> void:
	if screen.on_surface():
		_leave_surface(screen)
		screen.set_meta(&"placement_grid_owned", true)
	screen.grid_mode = false
	screen.grid_pos = Vector2i(-1, -1)

## Resizing on a surface: keep the pinned corner at its surface coordinates.
func place_pinned(screen: VRScreen, pinned_corner: int, pinned_world: Vector3) -> void:
	var current := screen.surface
	var r := screen.placement_radius
	var signs := corner_signs(pinned_corner)
	var corner := to_grid(anchor().affine_inverse() * pinned_world)
	var centre := corner - Vector3(signs.x * screen.mesh_size.x * 0.5, signs.y * screen.mesh_size.y * 0.5, 0)
	centre.z = 0.0
	# The primary defines the anchor, but _place reads it before moving the primary.
	_place(screen, centre, current, r)
	screen.apply_curvature()

func drag(screen: VRScreen, delta: float) -> void:
	if screen == main.primary_screen:
		finish()
		return
	if not ScreenPlacementGrid.single_surface(shape()):
		# Original layout, or grid mode off: XRInteraction places the screen
		# (slot snapping or free placement); it keeps its own curvature.
		if screen.on_surface(): _leave_surface(screen)
		finish()
		return
	_drag_on_surface(screen, delta)

## Cylinder/sphere: the screen slides over the one surface. Its corner nearest
## the primary snaps to the lattice in surface coordinates (arc metres), so
## same-sized screens meet edge to edge, row above row.
func _drag_on_surface(screen: VRScreen, delta: float) -> void:
	var current := shape()
	var r := radius()
	var frame := anchor()
	# In the hand a Flat or Slight Curve panel faces the viewer, not the surface's centre,
	# so its surface_pose() is off to one side.
	var centre := _centre_at(screen, _surface_behind(screen)) if screen.surface == current else to_grid(frame.affine_inverse() * screen.global_position)
	centre.z = 0.0
	if screen != _owner:
		_owner = screen
		_snap = ScreenPlacementGrid.SlowSnap.new()
		var primary_centre := screen_centre(main.primary_screen)
		var nearest := INF
		for index in range(4):
			var signs := corner_signs(index)
			var corner := centre + Vector3(signs.x * screen.mesh_size.x * 0.5, signs.y * screen.mesh_size.y * 0.5, 0)
			var distance := Vector2(corner.x - primary_centre.x, corner.y - primary_centre.y).length_squared()
			if distance < nearest:
				nearest = distance
				_snap_corner = index
	var signs := corner_signs(_snap_corner)
	var half := Vector3(signs.x * screen.mesh_size.x * 0.5, signs.y * screen.mesh_size.y * 0.5, 0)
	var raw := centre + half
	var grid := lattice()
	var point := _snap.sample_grid(raw, delta, Vector3(grid.steps.x, grid.steps.y, 1.0), grid.offset)
	_place(screen, (point if _snap.engaged else raw) - half, current, r)
	screen.set_meta(&"placement_grid_owned", true)
	screen.grid_pos = Vector2i(-1, -1)
	show_guide(raw, screen)

func show_guide(point: Vector3, screen: VRScreen = null) -> void:
	_guide_screen = screen if screen != null else main.primary_screen
	if not ScreenPlacementGrid.single_surface(shape()): return
	if not is_instance_valid(_guide):
		_guide = MultiMeshInstance3D.new()
		_guide.name = "ScreenPlacementGuide"
		_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var dots := MultiMesh.new()
		dots.transform_format = MultiMesh.TRANSFORM_3D
		var dot := SphereMesh.new()
		dot.radius = 0.003
		dot.height = 0.006
		dot.radial_segments = 4
		dot.rings = 2
		dots.mesh = dot
		dots.instance_count = 15 * 11 * 3
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.35, 0.7, 1.0, 0.45)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_guide.material_override = material
		_guide.multimesh = dots
		main.add_child(_guide)
	_guide.global_transform = anchor()
	_guide.visible = true
	var current: int = main.settings.placement_grid_shape
	var grid := lattice()
	var centre := ScreenPlacementGrid.snap_point(point, grid.steps, grid.offset)
	var r := radius()
	if centre == _guide_centre and current == _guide_shape and grid.steps == _guide_step and grid.offset == _guide_offset and r == _guide_radius: return
	_guide_centre = centre
	_guide_shape = current
	_guide_step = grid.steps
	_guide_offset = grid.offset
	_guide_radius = r
	var i := 0
	# One surface has one layer of points; flat grids also show the depth shells.
	var shells := [0] if ScreenPlacementGrid.single_surface(current) else [-1, 0, 1]
	for z in shells:
		for y in range(-5, 6):
			for x in range(-7, 8):
				var t := ScreenPlacementGrid.point_transform(centre + Vector3(x, y, z) * _guide_step, current, r, straight())
				_guide.multimesh.set_instance_transform(i, t)
				i += 1
	_guide.multimesh.visible_instance_count = i

func finish() -> void:
	_owner = null
	_guide_screen = null
	if is_instance_valid(_guide): _guide.hide()
	for canvas in _composition_guides.values():
		if is_instance_valid(canvas): canvas.hide()

## Projectionless Quest rendering reuses the existing screen-controls atlas.
## The dots are a surface-projected guide; placement itself remains fully 3D.
class GuideCanvas extends Control:
	var points := PackedVector2Array()
	var snapped := false
	func _draw() -> void:
		var color := Color(0.3, 0.9, 0.65, 0.65) if snapped else Color(0.4, 0.7, 1.0, 0.45)
		for point in points:
			draw_circle(point, 2.0, color)

var _guide_screen: VRScreen
var _composition_guides := {}

func update_composition_guide(screen: VRScreen, surface_size: Vector2) -> void:
	var id := screen.get_instance_id()
	var canvas: GuideCanvas = _composition_guides.get(id)
	if screen != _guide_screen or not is_instance_valid(_guide) or not _guide.visible:
		if is_instance_valid(canvas): canvas.hide()
		return
	if not screen.comp_corner_viewport: return
	if not is_instance_valid(canvas):
		canvas = GuideCanvas.new()
		canvas.name = "PlacementGridGuide"
		canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		canvas.z_index = -1
		canvas.clip_contents = true
		screen.comp_corner_viewport.add_child(canvas)
		_composition_guides[id] = canvas
	canvas.size = screen.comp_corner_viewport.size
	canvas.show()
	var pixels := float(screen.comp_corner_viewport.size.x) / surface_size.x
	var anchor_to_screen: Transform3D = screen.global_transform.affine_inverse() * anchor()
	var points := PackedVector2Array()
	# The middle radial shell keeps the on-screen aid readable. The 3D scene
	# guide additionally shows the neighbouring shells where scene rendering exists.
	for y in range(-5, 6):
		for x in range(-7, 8):
			var point := _guide_centre + Vector3(x, y, 0) * _guide_step
			var local: Vector3 = anchor_to_screen * ScreenPlacementGrid.point_transform(point, _guide_shape, _guide_radius, straight()).origin
			var u: float = local.x
			var v: float = local.y
			if screen.on_sphere():
				var angles := ScreenPlacementGrid.sphere_angles(local, screen.surface_lat, screen.placement_radius)
				u = angles.x * screen.placement_radius
				v = (angles.y - screen.band_mid()) / screen.lat_scale()
			elif not screen.is_flat():
				var r := screen.get_cylinder_radius()
				u = atan2(local.x, r - local.z) * r
			points.append(canvas.size * 0.5 + Vector2(u, -v) * pixels)
	canvas.points = points
	canvas.snapped = _snap.engaged if _owner == screen else screen._corner_snap.engaged
	canvas.queue_redraw()
