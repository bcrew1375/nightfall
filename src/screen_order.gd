class_name ScreenOrder
extends RefCounted
## Which screens are drawn in front where they overlap. The headset draws one whole
## screen over another, so which it is may not hang on small movements of the head:
## two about as far away kept changing places. Nearer the workspace's centre goes in
## front; about as near, the main screen, then the others from left to right as on the
## desktop, then browser windows. One that is covered until none of its grab bars can be
## reached comes in front (_uncover()). The same layout always comes out the same.

## Screens this much further away than the nearest of them count as about as near.
const ABOUT_AS_NEAR := 0.5
## Above the ambient light (0) and below the controls (from 997). A screen can take
## more than one place (NightfallXrRenderer._get_composition_layer_order()).
const FRONT := 500
const STEP := 10

## While a screen is in hand it is worked out every this many frames.
const HELD_FRAMES := 4

static var _frame := -1
static var _owner := 0
static var _orders := {}
## What it was worked out from, in which frame, and until which physics frame what can be
## hit there may still be behind.
static var _key := []
static var _worked_out := 0
static var _settled := 0

## The place of `screen`'s layers. Looked at once a frame, worked out when something moved.
static func order_of(main: Node, screen: VRScreen) -> int:
	var frame := Engine.get_process_frames()
	var known: bool = _owner == main.get_instance_id() and _orders.has(screen.get_instance_id())
	if frame != _frame or not known:
		_frame = frame
		var held: bool = main.get("grabbed_node") is VRScreen or main.get("grabbed_corner_screen") != null
		if not known or not held or frame - _worked_out >= HELD_FRAMES:
			var key := _key_of(main)
			var moved := key != _key
			if moved: _settled = Engine.get_physics_frames() + 2
			if moved or not known or Engine.get_physics_frames() <= _settled:
				_key = key
				_owner = main.get_instance_id()
				_worked_out = frame
				_orders = orders(main)
	return _orders.get(screen.get_instance_id(), 1)

static func _key_of(main: Node) -> Array:
	var comp = main.get("comp")
	var key := [WorkspaceStability.centre_of(main).origin, main.primary_screen, comp != null and comp.in_use]
	for screen: VRScreen in main.screens:
		key.append_array([screen.get_instance_id(), screen.global_transform, SideGrabBars._shape_of(screen), place_in_list(main, screen)])
	return key

## Of every screen, by instance id: higher is in front.
static func orders(main: Node) -> Dictionary:
	var middle: Vector3 = WorkspaceStability.centre_of(main).origin
	var left: Array = []
	for screen: VRScreen in main.screens:
		left.append({"screen": screen, "away": screen.global_position.distance_to(middle), "place": place_in_list(main, screen)})
	left.sort_custom(func(a, b): return a.away < b.away if a.away != b.away else a.place < b.place)
	var sorted: Array = []
	while not left.is_empty():
		var nearest: float = left[0].away
		var as_near := left.filter(func(entry): return entry.away - nearest < ABOUT_AS_NEAR)
		as_near.sort_custom(func(a, b): return a.place < b.place)
		sorted.append_array(as_near.map(func(entry): return entry.screen))
		left = left.slice(as_near.size())
	var result := {}
	var next := FRONT
	for screen: VRScreen in _uncover(main, sorted, middle):
		result[screen.get_instance_id()] = maxi(next, 1)
		next -= STEP
	return result

## `sorted`, front to back, with every screen that has no grab bar left to reach moved just
## in front of what covers one. The main screen takes the others along, so one behind it
## could never be got out. Seen from the workspace's centre: it doesn't change with the head.
static func _uncover(main: Node, sorted: Array, middle: Vector3) -> Array:
	var result := sorted.duplicate()
	var bars := {}
	for screen: VRScreen in sorted:
		var at := result.find(screen)
		# What covers the main screen can be moved off it.
		if at == 0 or screen == main.primary_screen or _reachable(main, screen, result.slice(0, at), middle, bars): continue
		var to := 0
		for covering: Array in _bars_of(main, screen, middle, bars):
			for i in at:
				if covering.has(result[i]):
					to = maxi(to, i)
					break
		# Not if that only hides another instead: the one in front can be moved off this one.
		var hides := false
		for i in range(to, at):
			var passed: VRScreen = result[i]
			if passed == main.primary_screen: continue
			var ahead := result.slice(0, i)
			if _reachable(main, passed, ahead, middle, bars) and not _reachable(main, passed, ahead + [screen], middle, bars): hides = true
		if hides: continue
		result.remove_at(at)
		result.insert(to, screen)
	return result

static func _reachable(main: Node, screen: VRScreen, ahead: Array, middle: Vector3, bars: Dictionary) -> bool:
	return _bars_of(main, screen, middle, bars).any(func(covering): return not ahead.any(func(other): return covering.has(other)))

## For each grab bar of `screen` (below, above and, where there is room, beside it): the
## screens that cover it if they are in front.
static func _bars_of(main: Node, screen: VRScreen, middle: Vector3, bars: Dictionary) -> Array:
	var id := screen.get_instance_id()
	if bars.has(id): return bars[id]
	var found := []
	bars[id] = found
	var size := screen.mesh_size
	for top in [false, true]:
		var y := size.y * 0.5 + ScreenTabStrip.BAR_ABOVE * size.x if top else screen.grab_bar_surface_y
		for x in [0.0, -0.4, 0.4]:
			var at := screen.to_global(SideGrabBars.surface_point(screen, x * ScreenShortcutBar.BAR_WIDTH_RATIO * size.x, y))
			var covering := _over(main, screen, middle, edge_by(screen, at, top)).keys()
			# One well in front of the bar itself covers that too.
			var on_bar := _over(main, screen, middle, at)
			for other in on_bar:
				if absf(on_bar[other] - middle.distance_to(at)) > XRInteraction.BAR_BEHIND and not covering.has(other): covering.append(other)
			found.append(covering)
			if covering.is_empty(): return found
	var comp = main.get("comp")
	if comp == null or not comp.in_use: return found
	for side in [-1, 1]:
		var at := screen.to_global(SideGrabBars.surface_point(screen, side * SideGrabBars.BAR_OFFSET * size.x, 0.0))
		# It only comes up where there is nothing else.
		if _over(main, screen, middle, at).is_empty(): found.append(_over(main, screen, middle, edge_by(screen, at)).keys())
	return found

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
	return _over(main, screen, from, at).keys().any(func(other): return order_of(main, other) > order)

## The other screens whose picture is seen in the direction of `at`, in front of `screen` or
## behind it, and how far away.
static func _over(main: Node, screen: VRScreen, from: Vector3, at: Vector3) -> Dictionary:
	var found := {}
	if not screen.is_inside_tree() or from.is_equal_approx(at): return found
	var excluded: Array[RID] = []
	var space := screen.get_world_3d().direct_space_state
	for attempt in MOST_HITS:
		var query := PhysicsRayQueryParameters3D.create(from, from + (at - from).normalized() * ReachLimit.RAY_LENGTH, 2, excluded)
		query.collide_with_areas = true
		var hit := space.intersect_ray(query)
		if hit.is_empty(): break
		excluded.append(hit.rid)
		var target := PointerTarget.resolve(hit.collider)
		if target.role == &"screen" and target.screen != screen and main.screens.has(target.screen) \
				and faces(target.screen, from): found[target.screen] = from.distance_to(hit.position)
	return found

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

## Whether `behind` goes on behind `screen` where that one's top edge is nearest to `at`: what is
## seen of it above that is what sticks out, and not a screen that stands there by itself.
static func sticks_out(main: Node, behind: VRScreen, screen: VRScreen, at: Vector3) -> bool:
	return order_of(main, behind) < order_of(main, screen) \
		and _over(main, screen, main.xr_camera.global_position, edge_by(screen, at, true)).has(behind)

## Whether a control of `screen` at `at` goes with a part the viewer can't see for a screen
## in front. It is out of use then, also where it would stick out past that one.
static func control_hidden(main: Node, screen: VRScreen, at: Vector3, at_top := false) -> bool:
	return is_behind(main, screen, main.xr_camera.global_position, edge_by(screen, at, at_top))
