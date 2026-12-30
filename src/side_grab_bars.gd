class_name SideGrabBars
extends RefCounted
## A grab bar beside a screen, for when the ones above and below it are covered.
## It comes up while the strip just outside that edge is pointed at, and only
## where its whole place is empty: nothing of another screen in that direction,
## in front or behind, so it never takes what was meant for that one. The rim of
## one that is otherwise covered doesn't count: it came and went over that.
##
## Until then there is nothing in the physics world to point at. The strip is
## found by geometry, when the pointer meets nothing else.

const ACTION := &"side_bar"
## Across from the middle of the screen, in its widths, as the bar above it is up from the picture.
const BAR_OFFSET := 0.5 + 0.01525
const HIT_LEFT := 0.5 + ScreenTabStrip.BAR_CLEARANCE
const ROWS := 5
## While a bar shows, one of the rows is looked at again every this many frames.
const RECHECK_FRAMES := 4
const HIT_RIGHT := HIT_LEFT + ScreenTabStrip.BAR_REACH

var main: Node3D
## The screen with a bar now, and which side of it: -1 left, 1 right, 0 none.
var screen: VRScreen
var side := 0
var _hovered := false
var _time_left := 0.0
var _clock := 0.0
var _frame := 0
var _candidate := {}
var _area: Area3D
var _panel: Panel
var _geometry: Array = []
## The colliders of the screen with the bar.
var _own: Array[RID] = []
## By screen: the shape its strips were made for, and their triangles, left and right.
var _strips := {}

func _init(owner: Node3D) -> void: main = owner

func begin_frame(delta: float) -> void:
	_hovered = false
	_clock += maxf(delta, 0.0)
	_frame += 1
	_time_left -= maxf(delta, 0.0)
	if side != 0 and (not is_instance_valid(screen) or _time_left <= 0.0): hide()

## Keeps the bar in hand on show, whatever it is carried past.
func hold() -> void: _time_left = ScreenShortcutBar.HIDE_DELAY_SECONDS

func position() -> Vector3:
	return screen.to_global(surface_point(screen, side * BAR_OFFSET * screen.mesh_size.x, 0.0))

## What the pointer does this frame. `may_open` is false during any other press or drag.
func point(ray: RayCast3D, may_open: bool) -> void:
	if side != 0 and _frame % RECHECK_FRAMES == 0 and not _may_show(screen, side, ray, _own, [_frame / RECHECK_FRAMES % ROWS]):
		hide()
		ray.force_raycast_update()
	var found := {}
	if not ray.is_colliding() or _on_a_rim(ray): found = _strip_at(ray)
	elif side != 0 and ray.get_collider() == _area:
		_hovered = true
		found = {"screen": screen, "side": side}
	if found.is_empty(): return
	if found.screen == screen and found.side == side:
		hold()
		return
	if not may_open: return
	var key := [found.screen.get_instance_id(), found.side]
	if _candidate.get("key") != key or int(_candidate.frame) < _frame - 1:
		_candidate = {"key": key, "since": _clock}
	_candidate.frame = _frame
	if _clock - float(_candidate.since) + 0.000001 < ScreenShortcutBar.BROWSER_REVEAL_SECONDS: return
	var own: Array[RID] = []
	for node in found.screen.find_children("*", "CollisionObject3D", true, false): own.append(node.get_rid())
	if _may_show(found.screen, found.side, ray, own, range(ROWS)):
		_show(found.screen, found.side)
		_own = own
		_own.append(_area.get_rid())
	else: _candidate.since = _clock

## Whether the pointer meets only what sticks out of a covered screen.
func _on_a_rim(ray: RayCast3D) -> bool:
	if ray.get_collider() == _area: return false
	return is_rim(PointerTarget.resolve(ray.get_collider()), ray.get_collision_point())

func is_rim(target: Dictionary, at: Vector3) -> bool:
	return target.screen != null and target.role in XRInteraction.SCREEN_ROLES and ScreenOrder.control_hidden(main, target.screen, at)

func hide() -> void:
	side = 0
	screen = null
	if is_instance_valid(_area):
		_area.collision_layer = 0
		_area.queue_free()
	if is_instance_valid(_panel): _panel.queue_free()
	_area = null
	_panel = null

func _show(target: VRScreen, target_side: int) -> void:
	hide()
	screen = target
	side = target_side
	_area = Area3D.new()
	_area.name = "SideGrabBarArea"
	_area.collision_layer = 2
	_area.collision_mask = 0
	_area.monitoring = false
	_area.set_meta(&"nf_role", &"grab_bar")
	_area.set_meta(&"nf_action", ACTION)
	var collision := CollisionShape3D.new()
	collision.shape = ConcavePolygonShape3D.new()
	collision.shape.backface_collision = true
	_area.add_child(collision)
	screen.add_child(_area)
	_geometry = []
	_fit_area()
	hold()

static func _shape_of(target: VRScreen) -> Array:
	return [target.mesh_size, target._comp_cyl_radius, target.on_sphere(), target.surface_lat, target.surface_y,
		target.placement_radius, target.surface_straight]

func _strips_of(target: VRScreen) -> Array:
	var id := target.get_instance_id()
	var shape := _shape_of(target)
	if not _strips.has(id) or _strips[id][0] != shape:
		if _strips.size() > 8: _strips.clear()
		var width := target.mesh_size.x
		var made := [shape]
		for of_side: int in [-1, 1]:
			made.append(patch(target, of_side, 0.5 * width, HIT_RIGHT * width, target.mesh_size.y * 0.5))
		_strips[id] = made
	return _strips[id]

func _fit_area() -> void:
	var geometry := _shape_of(screen)
	if geometry == _geometry: return
	_geometry = geometry
	var width := screen.mesh_size.x
	var half := ScreenShortcutBar.BAR_WIDTH_RATIO * 0.5 * width
	_area.get_child(0).shape.set_faces(patch(screen, side, HIT_LEFT * width, HIT_RIGHT * width, half))

## Draws it in the screen's controls atlas, laid out as `surface_size` with `margin` above the picture.
func draw(viewport: SubViewport, surface_size: Vector2, margin: float) -> void:
	_fit_area()
	if not is_instance_valid(_panel):
		_panel = Panel.new()
		_panel.name = "SideGrabBar"
		_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.add_theme_stylebox_override("panel", StyleBoxFlat.new())
		viewport.add_child(_panel)
	var width := screen.mesh_size.x
	var scale_px := CompositionScreenControls.CORNER_ATLAS_WIDTH / surface_size.x
	_panel.size = Vector2(ScreenShortcutBar.BAR_HEIGHT_RATIO, ScreenShortcutBar.BAR_WIDTH_RATIO) * width * scale_px
	_panel.position = Vector2(surface_size.x * 0.5 + side * BAR_OFFSET * width, margin + screen.mesh_size.y * 0.5) * scale_px \
		- _panel.size * 0.5
	var held: bool = main.get("grabbed_node") == screen
	ScreenTabStrip.paint_bar(_panel, screen == main.primary_screen, held, _hovered, width * scale_px)

## A point of the screen's surface, carried on past its edges: `x` metres along
## it to the right of the middle and `y` up, in the screen's own space.
static func surface_point(target: VRScreen, x: float, y: float) -> Vector3:
	if target.on_sphere():
		return ScreenPlacementGrid.sphere_local_point(x / target.placement_radius,
			target.band_mid() + y * target.lat_scale(), target.surface_lat, target.sphere_r())
	var radius := maxf(target._comp_cyl_radius, 0.001)
	return Vector3(sin(x / radius) * radius, y, radius * (1.0 - cos(x / radius)))

## Triangles of the surface on one side, from `near` to `far` metres from the middle.
static func patch(target: VRScreen, target_side: int, near: float, far: float, half_height: float) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var rows := 8 if target.on_sphere() else 1
	for i in rows:
		var y0 := lerpf(-half_height, half_height, float(i) / rows)
		var y1 := lerpf(-half_height, half_height, float(i + 1) / rows)
		var a := surface_point(target, target_side * near, y0)
		var b := surface_point(target, target_side * far, y0)
		var c := surface_point(target, target_side * near, y1)
		var d := surface_point(target, target_side * far, y1)
		faces.append_array(PackedVector3Array([a, b, c, b, d, c]))
	return faces

## The screen edge whose strip the pointer goes through, if any: of the screen in front.
func _strip_at(ray: RayCast3D) -> Dictionary:
	var best := {}
	var nearest := INF
	var first := 0
	for candidate: VRScreen in main.screens:
		if not candidate.is_inside_tree() or candidate.controls_locked(): continue
		var to_local := candidate.global_transform.affine_inverse()
		var from := to_local * ray.global_position
		var aim := (to_local * ray.to_global(ray.target_position) - from).normalized()
		# Most are nowhere near: no part of a strip is further from the middle than this.
		var reach := candidate.mesh_size.length() * 0.5 + ScreenTabStrip.BAR_REACH * 2.0 * candidate.mesh_size.x
		if aim.z >= 0.0 or from.cross(aim).length_squared() > reach * reach: continue
		var strips := _strips_of(candidate)
		for candidate_side: int in [-1, 1]:
			var faces: PackedVector3Array = strips[1 if candidate_side < 0 else 2]
			for i in range(0, faces.size(), 3):
				var hit = Geometry3D.ray_intersects_triangle(from, aim, faces[i], faces[i + 1], faces[i + 2])
				if hit == null: continue
				var order := ScreenOrder.order_of(main, candidate)
				if order < first or (order == first and from.distance_to(hit) >= nearest): continue
				first = order
				nearest = from.distance_to(hit)
				best = {"screen": candidate, "side": candidate_side}
	return best

## Whether the bar's place is empty, from the eyes and from the pointer: neither
## may meet anything but the screen's own controls through any part of it.
func _may_show(target: VRScreen, target_side: int, ray: RayCast3D, own: Array[RID], rows: Array) -> bool:
	var comp = main.get("comp")
	if comp == null or not comp.in_use or target.controls_locked(): return false
	if ScreenOrder.control_hidden(main, target, target.to_global(surface_point(target, target_side * BAR_OFFSET * target.mesh_size.x, 0.0))): return false
	var space := ray.get_world_3d().direct_space_state
	var length := ray.target_position.length()
	var width := target.mesh_size.x
	for row: int in rows:
		var y := (float(row) / (ROWS - 1) - 0.5) * ScreenShortcutBar.BAR_WIDTH_RATIO * width
		for column in 3:
			var x := lerpf(HIT_LEFT, HIT_RIGHT, column * 0.5) * width
			var at := target.to_global(surface_point(target, target_side * x, y))
			for from: Vector3 in [main.xr_camera.global_position, ray.global_position]:
				var passed := own.duplicate()
				for attempt in ScreenOrder.MOST_HITS:
					var query := PhysicsRayQueryParameters3D.create(from, from + (at - from).normalized() * length, ray.collision_mask, passed)
					query.collide_with_areas = ray.collide_with_areas
					query.collide_with_bodies = ray.collide_with_bodies
					var hit := space.intersect_ray(query)
					if hit.is_empty(): break
					if not is_rim(PointerTarget.resolve(hit.collider), hit.position): return false
					passed.append(hit.rid)
	return true
