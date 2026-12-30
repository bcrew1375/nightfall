class_name ScreenOrder
extends RefCounted
## Which screens are drawn in front where they overlap. The headset draws one whole
## screen over another, so which it is may not hang on small movements of the head:
## two about as far away kept changing places. Nearer the workspace's centre goes in
## front; about as near, the main screen, then the others from left to right as on the
## desktop, then browser windows. The same layout always comes out the same.

## Screens this much further away than the nearest of them count as about as near.
const ABOUT_AS_NEAR := 0.5
## Above the ambient light (0) and below the controls (from 997). A screen can take
## more than one place (NightfallXrRenderer._get_composition_layer_order()).
const FRONT := 500
const STEP := 10

static var _frame := -1
static var _owner := 0
static var _orders := {}

## The place of `screen`'s layers. Worked out once a frame.
static func order_of(main: Node, screen: VRScreen) -> int:
	var frame := Engine.get_process_frames()
	if frame != _frame or _owner != main.get_instance_id() or not _orders.has(screen.get_instance_id()):
		_frame = frame
		_owner = main.get_instance_id()
		_orders = orders(main)
	return _orders.get(screen.get_instance_id(), 1)

## Of every screen, by instance id: higher is in front.
static func orders(main: Node) -> Dictionary:
	var middle: Vector3 = WorkspaceStability.centre_of(main).origin
	var left: Array = []
	for screen: VRScreen in main.screens:
		left.append({"id": screen.get_instance_id(), "away": screen.global_position.distance_to(middle), "place": place_in_list(main, screen)})
	left.sort_custom(func(a, b): return a.away < b.away if a.away != b.away else a.place < b.place)
	var result := {}
	var next := FRONT
	while not left.is_empty():
		var nearest: float = left[0].away
		var as_near := left.filter(func(entry): return entry.away - nearest < ABOUT_AS_NEAR)
		as_near.sort_custom(func(a, b): return a.place < b.place)
		for entry in as_near:
			result[entry.id] = maxi(next, 1)
			next -= STEP
		left = left.slice(as_near.size())
	return result

## Comparable: the main screen, monitors from left to right, and the rest by name.
static func place_in_list(main: Node, screen: VRScreen) -> Array:
	var id := String(screen.monitor_id)
	if screen == main.primary_screen: return [0, 0.0, 0.0, id]
	var layout = main.get("layout")
	if layout != null:
		for monitor in layout.monitors:
			if monitor.id == screen.monitor_id:
				return [1, float(monitor.desktop_rect.position.x), float(monitor.desktop_rect.position.y), id]
	return [2, 0.0, 0.0, id]

## Whether from `from` the picture of a screen in front of `screen` lies over `at`.
static func is_behind(main: Node, screen: VRScreen, from: Vector3, at: Vector3) -> bool:
	if main.screens.size() < 2 or from.is_equal_approx(at): return false
	var order := order_of(main, screen)
	if not main.screens.any(func(other): return order_of(main, other) > order): return false
	var excluded: Array[RID] = []
	var space := screen.get_world_3d().direct_space_state
	for attempt in MOST_HITS:
		var query := PhysicsRayQueryParameters3D.create(from, from + (at - from).normalized() * ReachLimit.RAY_LENGTH, 2, excluded)
		query.collide_with_areas = true
		var hit := space.intersect_ray(query)
		if hit.is_empty(): return false
		excluded.append(hit.rid)
		var target := PointerTarget.resolve(hit.collider)
		if target.role == &"screen" and target.screen != screen and main.screens.has(target.screen) \
				and order_of(main, target.screen) > order and faces(target.screen, from): return true
	return false

const MOST_HITS := 12

static func faces(screen: VRScreen, from: Vector3) -> bool:
	return screen.global_basis.z.dot(from - screen.global_position) > 0.0

## The part of the picture a control at `at`, on or just outside it, goes with: a little in
## from that edge. A screen above another, its edge just behind that one's, keeps the bar
## that hangs over it; a screen covered by another doesn't.
const EDGE_IN := 0.1 # Of the picture's height.
static func edge_by(screen: VRScreen, at: Vector3, at_top := false) -> Vector3:
	var local := screen.to_local(at)
	var half := screen.mesh_size * 0.5 - Vector2.ONE * screen.mesh_size.y * EDGE_IN
	return screen.to_global(SideGrabBars.surface_point(screen, clampf(local.x, -half.x, half.x),
		half.y if at_top else clampf(local.y, -half.y, half.y)))

## Whether a control of `screen` at `at` goes with a part the viewer can't see for a screen
## in front. It is out of use then, also where it would stick out past that one.
static func control_hidden(main: Node, screen: VRScreen, at: Vector3, at_top := false) -> bool:
	return is_behind(main, screen, main.xr_camera.global_position, edge_by(screen, at, at_top))
