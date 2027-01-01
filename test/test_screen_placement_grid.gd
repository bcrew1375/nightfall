extends SceneTree

const Grid = preload("res://src/screen_placement_grid.gd")

class Comp extends RefCounted:
	var in_use := false
	func update_cylinder_params(): pass
	func update_layer_size(): pass

class Interaction extends XRInteraction:
	func get_active_raycast() -> RayCast3D: return main.ray
	var clicking := true
	func _is_now_clicking() -> bool: return clicking
	var gripping := true
	func _is_now_gripping() -> bool: return gripping

class State extends RefCounted:
	func save_state(): pass

class Owner extends Node3D:
	var _is_using_hands := true # No thumbstick.
	var is_xr_active := true
	var grabbed_node: Node3D
	var grabbed_bar: Node3D
	var ui_panel_3d: Node3D
	var virtual_keyboard: Node3D
	var grab_start_node_basis := Basis()
	var grab_snap_candidate := Vector2i(-1, -1)
	var state_manager := State.new()
	var ray := RayCast3D.new()
	var grab_start_hand_pos := Vector3.ZERO
	var grab_start_node_pos := Vector3.ZERO
	var grab_forward := Vector3.FORWARD
	var grab_start_hand_basis := Basis.IDENTITY
	var grab_start_node_euler := Vector3.ZERO
	var grab_group_start_transforms := {}
	var grab_start_primary_transform := Transform3D.IDENTITY
	var placement_grid: ScreenPlacementController
	func _debug_log_cyl(_label): pass
	var settings := AppSettings.new()
	var comp := Comp.new()
	var xr_camera := Node3D.new()
	var primary_screen: VRScreen
	var screens: Array = []
	var workspace_stability := WorkspaceStability.new(null)
	var grabbed_corner_idx := -1
	var grabbed_corner_screen: VRScreen

class Screen extends VRScreen:
	func _ready(): pass
	func update_corner_positions(): pass
	func update_bezel_size(): pass
	func apply_curvature(): pass

func _init():
	call_deferred("run")

func run():
	for shape in range(3):
		for point in [Vector3.ZERO, Vector3(1.3, 0.7, 0.2), Vector3(-2.1, -0.6, -0.4)]:
			var surface := Grid.point_transform(point, shape, 4.0)
			assert(Grid.coordinates(surface.origin, shape, 4.0).is_equal_approx(point), "All radial shells must round-trip")
			assert(is_equal_approx(surface.basis.determinant(), 1.0))
			var anchor := Transform3D(Basis.from_euler(Vector3(0.2, 2.5, 0.1)), Vector3(3, 2, -4))
			var world := anchor * surface
			assert(Grid.coordinates(anchor.affine_inverse() * world.origin, shape, 4.0).is_equal_approx(point))
	assert(Grid.point_transform(Vector3.ZERO, Grid.Shape.SPHERE, 4).is_equal_approx(Transform3D.IDENTITY))
	var sphere := Grid.point_transform(Vector3(0.8, 0.9, 0.2), Grid.Shape.SPHERE, 4)
	assert(sphere.basis.z.is_equal_approx((Vector3(0,0,4) - sphere.origin).normalized()), "Spherical panels follow the shell tangent")
	var cylinder := Grid.point_transform(Vector3(0.8, 0.9, 0.2), Grid.Shape.CYLINDER, 4)
	assert(cylinder.basis.y == Vector3.UP, "Cylindrical rows stay upright")
	for position in [Vector3(0,3,-2),Vector3(-4,0,-2),Vector3(3,-2,-1)]:
		for step in [0.0,0.05,0.1,0.2]:
			var basis := Grid.viewer_facing_basis(position,Vector3.ZERO,step,Basis.from_euler(Vector3(.2,1.1,0)))
			assert(basis.z.dot(-position.normalized()) > 0.998, "Raised/side panels must face the viewer, including snapped orientation")
			assert(is_equal_approx(basis.determinant(),1.0))
	var snap := Grid.SlowSnap.new()
	var raw := Vector3(0.13, 0.23, 0.31)
	assert(snap.sample(raw, 0.016, 0.1) == raw)
	for frame in range(8): snap.sample(raw, 0.016, 0.1)
	assert(snap.engaged and snap.cell.is_equal_approx(Vector3(0.1,0.2,0.3)))
	assert(snap.sample(Vector3(0.151,0.23,0.31), 0.1, 0.1).x == snap.cell.x)
	for frame in range(12): snap.sample(Vector3(0.151,0.23,0.31), 0.016, 0.1)
	var held := snap.cell
	assert(snap.sample(Vector3(0.154,0.23,0.31), 0.016, 0.1) == held, "Small jitter must not chatter between cells")
	var fast := Vector3(1.0, 2.0, 3.0)
	assert(snap.sample(fast, 0.016, 0.1) == fast and not snap.engaged, "Fast motion immediately escapes snapping")
	# Exact ratio wins over arbitrary independent x/y rounding.
	for aspect in [4.0/3.0, 16.0/9.0, 21.0/9.0]:
		var diagonal := Vector2(1, 1/aspect)
		var width := snappedf(2.37 * diagonal.length(), 0.1) / diagonal.length()
		assert(is_equal_approx(width / (width / aspect), aspect))
	var owner := Owner.new()
	root.add_child(owner)
	owner.add_child(owner.xr_camera)
	var screen := Screen.new()
	screen.main = owner
	screen.mesh = QuadMesh.new()
	var bar := MeshInstance3D.new()
	bar.name = "ScreenGrabBar"
	screen.add_child(bar)
	bar.owner = screen
	bar.unique_name_in_owner = true
	owner.add_child(screen)
	owner.primary_screen = screen
	for curve in range(3):
		screen.curvature = curve
		for corner in range(4):
			for aspect in [4.0/3, 16.0/9, 21.0/9]:
				screen.global_transform = Transform3D(Basis.from_euler(Vector3(0.2,1.1,0.1)), Vector3(2,1,-3))
				screen.mesh_size = Vector2(2.0,2.0/aspect)
				var pinned := screen.to_global(screen.corner_surface_point(corner))
				screen.set_pinned_size(2.7, aspect, corner, pinned)
				assert(screen.to_global(screen.corner_surface_point(corner)).distance_to(pinned) < 0.0001, "Opposite corner must stay pinned on flat AND curved surfaces")
				assert(is_equal_approx(screen.mesh_size.x/screen.mesh_size.y, aspect))
	owner.comp.in_use = true
	screen.curvature = 2
	var pinned := screen.to_global(screen.corner_surface_point(3))
	screen.set_pinned_size(3.1, 16.0/9, 3, pinned)
	assert(screen.to_global(screen.corner_surface_point(3)).distance_to(pinned) < 0.0001, "Pinned corner must account for distance-dependent cylinder radius")
	var config := ConfigFile.new()
	owner.settings.placement_grid_shape = 2
	owner.settings.placement_grid_spacing = 0.05
	SettingsPersistence.write_app(config, owner.settings)
	var restored := AppSettings.new()
	SettingsPersistence.read_app(config, restored, true, [0, 1, 2])
	assert(restored.placement_grid_shape == 2 and restored.placement_grid_spacing == 0.05)
	var secondary := Screen.new()
	secondary.main = owner
	var secondary_bar := MeshInstance3D.new()
	secondary_bar.name = "ScreenGrabBar"
	secondary.add_child(secondary_bar)
	secondary_bar.owner = secondary
	secondary_bar.unique_name_in_owner = true
	owner.add_child(secondary)
	secondary.curvature = 2
	var controller := ScreenPlacementController.new(owner)
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = 2
	var primary_before := screen.global_transform
	var raw_point := Vector3(1.13,0.23,-0.12)
	var raw_transform := screen.global_transform * Grid.point_transform(raw_point,2,controller.radius())
	for frame in range(10):
		secondary.global_transform = raw_transform
		controller.drag(secondary,0.016)
	var snapped_point := Grid.coordinates(controller.anchor().affine_inverse() * secondary.to_global(secondary.corner_surface_point(controller._snap_corner)),2,controller.radius())
	assert(controller._snap.engaged, "A held screen engages snapping")
	assert(snapped_point.distance_to(controller._snap.cell) < 0.001, "The real secondary corner must align with the grid, not just its centre")
	assert(absf(snapped_point.z) < 0.001, "Sphere screens lie on the one surface, not on nested shells")
	assert(screen.global_transform == primary_before, "Secondary editing must not move primary")
	var sphere_centre := controller.anchor() * Vector3(0, 0, controller.radius())
	for corner in range(4):
		assert(is_equal_approx(secondary.to_global(secondary.corner_surface_point(corner)).distance_to(sphere_centre), controller.radius()), "Every corner of a sphere screen lies on the sphere")
	assert(secondary.global_basis.z.dot((sphere_centre-secondary.global_position).normalized()) > .9999, "A sphere screen faces the sphere's centre")
	assert(secondary.has_meta(&"placement_grid_owned") and secondary.grid_pos == Vector2i(-1,-1))
	assert(secondary.on_sphere() and is_equal_approx(secondary.placement_radius,controller.radius()))
	assert(controller._guide.visible and controller._guide.multimesh.visible_instance_count == 165, "One surface shows one layer of guide points")
	secondary.comp_corner_viewport = SubViewport.new()
	owner.add_child(secondary.comp_corner_viewport)
	secondary.comp_corner_viewport.size = Vector2i(1536,900)
	controller.update_composition_guide(secondary,Vector2(3,2))
	var guide: Control = secondary.comp_corner_viewport.get_node("PlacementGridGuide")
	assert(guide.visible and guide.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	assert(guide.points.size() == 165, "Projectionless guide must reuse the controls viewport")
	controller.finish()
	assert(not guide.visible)
	assert(not controller._guide.visible)
	for curve in range(3):
		screen.curvature = curve
		screen.placement_radius = 0.0
		for shape in range(3):
			owner.settings.placement_grid_shape = shape
			var r := controller.radius()
			var grid := controller.lattice()
			for corner in range(4):
				var corner_point: Vector3 = screen.grid_corner_point(corner) if screen.on_surface() else screen.corner_surface_point(corner)
				var coordinate := Grid.coordinates(controller.anchor().affine_inverse() * (screen.surface_pose() * corner_point),shape,r)
				assert(Grid.snap_point(coordinate,grid.steps,grid.offset).distance_to(coordinate) < 0.0001, "All four primary corners must lie on lattice points for every shape/curvature")
	# Exercise the actual grab path: primary height is unconstrained and
	# raising it still tilts the whole workspace (lying-down use).
	owner.add_child(owner.ray)
	owner.placement_grid = controller
	owner.grabbed_node = screen
	owner.grab_start_hand_pos = Vector3.ZERO
	owner.grab_start_node_pos = screen.global_position
	owner.grab_start_node_euler = screen.rotation
	owner.grab_start_hand_basis = Basis.from_euler(Vector3(.2,.1,0))
	owner.ray.global_basis = Basis.from_euler(Vector3(.6,.1,0))
	owner.ray.global_position = Vector3(0,.1,0)
	owner.grab_start_primary_transform = screen.global_transform
	owner.grab_group_start_transforms[secondary] = secondary.global_transform
	var start_y := screen.global_position.y
	var initial_secondary := secondary.global_transform
	var grab := Interaction.new(owner)
	var held_hand := Transform3D(Basis.looking_at(screen.global_position), Vector3.ZERO)
	owner.ray.global_transform = held_hand * Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3.ZERO)
	grab._screen_grab = ScreenGrab.new(screen.global_transform, screen.global_position, held_hand, owner.xr_camera.global_position)
	var pitch_before := screen.rotation.x
	# No time passes between frames here: let the smoothing catch up first.
	for frame in 30: grab._screen_grab.steady(owner.ray.global_transform, 0.1)
	grab.handle_grab()
	assert(screen.global_position.y > start_y+.5, "Primary must still move up/down freely")
	assert(screen.rotation.x > pitch_before + 0.1 and screen.global_basis.z.dot((owner.xr_camera.global_position - screen.global_position).normalized()) > 0.97, "Raised, the primary tilts down to the viewer (lying-down use)")
	assert(secondary.global_transform.is_equal_approx(screen.global_transform*owner.grab_start_primary_transform.affine_inverse()*initial_secondary), "The grid/workspace must tilt and move with primary")
	primary_before = screen.global_transform
	var secondary_before := secondary.global_transform
	owner.primary_screen = secondary
	controller.radius()
	assert(screen.global_transform == primary_before and secondary.global_transform == secondary_before, "Changing anchor must preserve both poses")
	_test_dock_beside_far_primary()
	_test_same_places_as_before()
	_test_above_and_below_far_primary()
	_test_grip()
	_test_sphere_patches(owner, controller)
	owner.free()
	print("All screen placement grid tests passed")
	quit()

## A click on the primary's bar moves nothing. Dragging it takes the others along,
## still on the grid.
func _test_click_or_drag(owner: Owner, controller: ScreenPlacementController) -> void:
	var primary: VRScreen = owner.primary_screen
	var others: Array = owner.screens.filter(func(s): return s != primary)
	controller.reshape()
	for screen in others:
		screen.grid_mode = true
		screen.set_meta(&"placement_grid_owned", true)
	controller.reshape()
	assert(not others.is_empty() and others.all(func(s): return s.on_surface()))
	var placed := owner.screens.map(func(s): return s.global_transform)
	var hand := Transform3D(Basis.looking_at(primary.global_position - owner.xr_camera.global_position), owner.xr_camera.global_position)
	var press := func() -> Interaction:
		owner.grabbed_node = primary
		owner.grab_start_primary_transform = primary.global_transform
		for screen in others: owner.grab_group_start_transforms[screen] = screen.global_transform
		owner.ray.global_transform = hand
		var pressed := Interaction.new(owner)
		pressed._screen_grab = ScreenGrab.new(primary.global_transform, primary.global_position, hand, owner.xr_camera.global_position)
		return pressed
	var grab: Interaction = press.call()
	grab.handle_grab()
	owner.ray.global_transform = hand.translated(Vector3(0.004, 0, 0))
	grab.clicking = false
	grab.handle_grab()
	assert(owner.grabbed_node == null, "Let go")
	assert(owner.screens.map(func(s): return s.global_transform) == placed and others.all(func(s): return s.on_surface()), "A click changes nothing")
	grab = press.call()
	owner.ray.global_transform = hand * Transform3D(Basis(Vector3.UP, 0.2), Vector3.ZERO)
	for frame in 30: grab._screen_grab.steady(owner.ray.global_transform, 0.1)
	grab.handle_grab()
	owner.grabbed_node = null
	owner.grab_group_start_transforms.clear()
	var delta: Transform3D = primary.global_transform * placed[owner.screens.find(primary)].affine_inverse()
	assert(not delta.is_equal_approx(Transform3D.IDENTITY))
	for i in owner.screens.size():
		assert(owner.screens[i].global_transform.is_equal_approx(delta * placed[i]), "They move as one")
	assert(others.all(func(s): return s.on_surface()))
	for i in owner.screens.size(): owner.screens[i].global_transform = placed[i]

## The grip moves and turns one screen only, and takes it off the grid; the trigger puts it back. The primary takes the grid
## and the screens on it along.
func _test_grip() -> void:
	for shape in 3:
		for which in 2:
			var owner := Owner.new()
			root.add_child(owner)
			owner.add_child(owner.xr_camera)
			owner.add_child(owner.ray)
			owner.xr_camera.global_position = Vector3(0, 1.2, 0)
			owner.settings.grid_mode_enabled = shape > 0
			owner.settings.placement_grid_shape = shape
			for i in 2:
				var screen := Screen.new()
				screen.main = owner
				screen.mesh_size = Vector2(2, 1.125)
				screen.curvature = 2
				owner.add_child(screen)
				screen.global_position = Vector3(2.2 * i, 1.2, -4)
				owner.screens.append(screen)
			owner.primary_screen = owner.screens[0]
			var other: VRScreen = owner.screens[1]
			owner.placement_grid = ScreenPlacementController.new(owner)
			if shape > 0:
				owner.placement_grid.drag(other, 0.016)
				assert(other.on_surface())
			var held: VRScreen = owner.screens[which]
			var left: VRScreen = owner.screens[1 - which]
			var before := left.global_transform
			var centre: Vector3 = owner.placement_grid.screen_centre(left) if shape > 0 else Vector3.ZERO
			var drag := func(free: bool, turn: Basis) -> void:
				var hand := Transform3D(Basis.looking_at(held.global_position - Vector3(0.2, 1, -0.2)), Vector3(0.2, 1, -0.2))
				var grab := Interaction.new(owner)
				owner.grabbed_node = held
				owner.grab_group_start_transforms.clear()
				owner.grab_start_primary_transform = held.global_transform
				if held == owner.primary_screen:
					for screen in owner.screens:
						if owner.placement_grid.goes_along(screen): owner.grab_group_start_transforms[screen] = screen.global_transform
				grab._screen_grab = ScreenGrab.new(held.global_transform, held.global_position, hand, owner.xr_camera.global_position,
					ScreenPlacementController.group_pose(owner, held).basis if which == 0 else held.arranged_transform().basis)
				grab._screen_grab.free = free
				grab.clicking = not free
				grab.gripping = free
				for step in 31:
					owner.ray.global_transform = hand * Transform3D(Basis().slerp(turn, step / 30.0), Vector3.ZERO)
					for frame in 30: grab._screen_grab.steady(owner.ray.global_transform, 0.1)
					grab.handle_grab()
				grab.clicking = false
				grab.gripping = false
				grab.handle_grab()
				assert(owner.grabbed_node == null, "Let go")
			var twist := Basis(Vector3.UP, 0.2) * Basis(Vector3.BACK, 0.5)
			var start := held.global_transform
			drag.call(true, twist)
			assert(absf(held.global_basis.get_rotation_quaternion().angle_to(start.basis.get_rotation_quaternion()) - twist.get_rotation_quaternion().get_angle()) < 0.01, "Turned as the hand, and left so")
			assert(held.global_position.distance_to(start.origin) > 0.3)
			if which == 0 and shape > 0:
				assert(left.global_transform.is_equal_approx(held.global_transform * start.affine_inverse() * before), "The grid goes along as one piece")
				assert(left.on_surface() and left.grid_mode, "and the other screen is still on it")
				assert(owner.placement_grid.screen_centre(left).distance_to(centre) < 0.01, "at the same place")
				assert(held.own_turn == Quaternion.IDENTITY and ScreenPlacementController.group_pose(owner, held).is_equal_approx(held.global_transform))
				owner.free()
				continue
			assert(left.global_transform == before, "Only that screen")
			assert(not other.on_surface() and (shape == 0 or not other.grid_mode))
			assert(held.own_turn != Quaternion.IDENTITY)
			assert(held.arranged_transform().basis.z.dot((owner.xr_camera.global_position - held.global_position).normalized()) > 0.999)
			if which == 1:
				drag.call(false, Basis(Vector3.UP, 0.1))
				assert(other.on_surface() == (shape > 0), "Dragged with the trigger, it is back on the grid")
				if shape > 0: assert(other.own_turn == Quaternion.IDENTITY)
			# Saved and restored with the turn.
			var state := StateManager.new(owner)
			var turn := held.own_turn
			held.own_turn = Quaternion.IDENTITY
			state._restore_own_turn(held, {"own_turn": [turn.x, turn.y, turn.z, turn.w]})
			assert(held.own_turn.is_equal_approx(turn))
			state._restore_own_turn(held, {})
			assert(held.own_turn == Quaternion.IDENTITY)
			owner.free()

## A 14 m screen 10 m away: another as wide must still slide all the way to beside
## it, on either side, but no further than 10 m from the centre.
func _test_dock_beside_far_primary() -> void:
	for shape in [1, 2]:
		for side in [1.0, -1.0]:
			var owner := Owner.new()
			root.add_child(owner)
			owner.add_child(owner.xr_camera)
			owner.add_child(owner.ray)
			owner.xr_camera.global_position = Vector3(0, 1.2, 0)
			owner.settings.grid_mode_enabled = true
			owner.settings.placement_grid_shape = shape
			for i in 2:
				var screen := Screen.new()
				screen.main = owner
				screen.mesh_size = Vector2(14.342, 8.068)
				screen.curvature = 2
				owner.add_child(screen)
				screen.global_position = Vector3(0, 1.2, -9.8 + i)
				owner.screens.append(screen)
			owner.primary_screen = owner.screens[0]
			var other: VRScreen = owner.screens[1]
			owner.placement_grid = ScreenPlacementController.new(owner)
			owner.placement_grid.drag(other, 0.016)
			owner.grabbed_node = other
			var grab := Interaction.new(owner)
			var hand := Transform3D(Basis(), Vector3(0.2, 1.0, -0.2))
			grab._screen_grab = ScreenGrab.new(other.global_transform, other.global_position, Transform3D(Basis.looking_at(other.global_position - hand.origin), hand.origin), owner.xr_camera.global_position)
			var furthest := 0.0
			for step in 160:
				owner.ray.global_transform = Transform3D(Basis(Vector3.UP, -side * deg_to_rad(step * 0.8)), hand.origin)
				grab._screen_grab.steady(owner.ray.global_transform, 0.1)
				grab.handle_grab()
				furthest = maxf(furthest, owner.placement_grid.screen_centre(other).x * side)
				var most := 10.0 if shape == 2 else Vector2(10.0, 8.068 * 0.5).length()
				assert(owner.placement_grid.distance(other) < most + 0.05, str(owner.placement_grid.distance(other)))
			assert(furthest > 14.342 + 0.2, "Slides past the primary's edge: %.1f" % furthest)
			# Being laid out again or restored doesn't pull it back.
			var placed := other.global_position
			var state := StateManager.new(owner)
			state.keep_in_reach(other)
			assert(other.global_position.distance_to(placed) < 0.001)
			# Saved out of reach by an older version, it comes straight back into it.
			owner.placement_grid._leave_surface(other)
			var ahead := Vector3(0.6, 0, -0.8)
			other.global_position = owner.xr_camera.global_position + ahead * 35.0
			state.keep_in_reach(other)
			assert(other.global_position.distance_to(owner.xr_camera.global_position + ahead * 10.0) < 0.001)
			owner.remove_child(other)
			other.position = owner.xr_camera.global_position + ahead * 35.0
			state.keep_in_reach(other)
			assert(other.position.distance_to(owner.xr_camera.global_position + ahead * 10.0) < 0.001, "Before it is added, too")
			owner.add_child(other)
			owner.free()

## Where Nightfall 0.9.3 puts screens around a 3.2 x 1.8 m primary 4 m away, at eye level:
## grid shape, curvature, widths across, heights up, position. These grids stay as they were.
const PLACES_0_9_3 := [
	[2, 0, 0, 1, Vector3(0.000, 3.198, -4.472)],
	[2, 0, 0, -1, Vector3(0.000, -0.578, -4.472)],
	[2, 0, 1, 0, Vector3(2.994, 1.310, -3.008)],
	[2, 0, 1, 1, Vector3(3.276, 3.198, -3.386)],
	[2, 1, 0, 1, Vector3(0.000, 3.198, -4.472)],
	[2, 1, 0, -1, Vector3(0.000, -0.578, -4.472)],
	[2, 1, 1, 0, Vector3(2.994, 1.310, -3.008)],
	[2, 1, 1, 1, Vector3(3.276, 3.198, -3.386)],
	[2, 2, 0, 1, Vector3(0.000, 2.937, -3.728)],
	[2, 2, 0, -1, Vector3(0.000, -0.317, -3.728)],
	[2, 2, 1, 0, Vector3(2.986, 1.310, -3.010)],
	[2, 2, 1, 1, Vector3(2.823, 2.937, -2.792)],
	[1, 0, 0, 1, Vector3(0.000, 3.179, -4.538)],
	[1, 0, 0, -1, Vector3(0.000, -0.559, -4.538)],
	[1, 0, 1, 0, Vector3(2.883, 1.310, -3.044)],
	[1, 0, 1, 1, Vector3(3.205, 3.179, -3.476)],
	[1, 1, 0, 1, Vector3(0.000, 3.179, -4.431)],
	[1, 1, 0, -1, Vector3(0.000, -0.559, -4.431)],
	[1, 1, 1, 0, Vector3(2.947, 1.310, -3.023)],
	[1, 1, 1, 1, Vector3(3.205, 3.179, -3.369)],
	[1, 2, 0, 1, Vector3(0.000, 2.981, -3.798)],
	[1, 2, 0, -1, Vector3(0.000, -0.361, -3.798)],
	[1, 2, 1, 0, Vector3(2.986, 1.310, -3.010)],
	[1, 2, 1, 1, Vector3(2.865, 2.981, -2.848)],
]

func _test_same_places_as_before() -> void:
	for place in PLACES_0_9_3:
		var owner := Owner.new()
		root.add_child(owner)
		owner.add_child(owner.xr_camera)
		owner.xr_camera.global_position = Vector3(0, 1.31, 0)
		owner.settings.grid_mode_enabled = true
		owner.settings.placement_grid_shape = place[0]
		for i in 2:
			var screen := Screen.new()
			screen.main = owner
			screen.mesh_size = Vector2(3.2, 1.8)
			screen.curvature = place[1]
			owner.add_child(screen)
			screen.global_position = Vector3(0, 1.31, -4)
			owner.screens.append(screen)
		owner.primary_screen = owner.screens[0]
		var grid := ScreenPlacementController.new(owner)
		owner.placement_grid = grid
		grid._place(owner.screens[1], Vector3(place[2] * 3.2, place[3] * 1.8, 0), place[0], grid.radius())
		assert(owner.screens[1].global_position.distance_to(place[4]) < 0.002, "%s: %s" % [place, owner.screens[1].global_position])
		owner.free()

## Around a primary as far away as it can be and off eye level, another as large goes
## above and below it, edge to edge with whichever curve, and stays there when restored.
func _test_above_and_below_far_primary() -> void:
	for shape in [1, 2]:
		for curved in 3:
			for side in [1.0, -1.0]:
				for rise in [0.86, -0.86]:
					var owner := Owner.new()
					root.add_child(owner)
					owner.add_child(owner.xr_camera)
					owner.add_child(owner.ray)
					var eye := Vector3(0, 1.2, 0)
					owner.xr_camera.global_position = eye
					owner.settings.grid_mode_enabled = true
					owner.settings.placement_grid_shape = shape
					for i in 2:
						var screen := Screen.new()
						screen.main = owner
						screen.mesh_size = Vector2(11.68, 6.57)
						screen.curvature = curved
						owner.add_child(screen)
						screen.global_position = eye + Vector3(0, rise, -9.9)
						owner.screens.append(screen)
					owner.primary_screen = owner.screens[0]
					var other: VRScreen = owner.screens[1]
					var grid := ScreenPlacementController.new(owner)
					owner.placement_grid = grid
					grid._place(other, Vector3(0, side * 7.0, 0), shape, grid.radius())
					var hand := Vector3(0.2, 0.9, -0.2)
					var grab := Interaction.new(owner)
					owner.grabbed_node = other
					grab._screen_grab = ScreenGrab.new(other.global_transform, other.global_position, Transform3D(Basis.looking_at(other.global_position - hand), hand), eye)
					var first := (other.global_position - hand).normalized()
					var target := (grid.surface_preview(Vector3(0, side * 6.57, 0), other.mesh_size).screen.origin - hand as Vector3).normalized()
					for step in 60:
						owner.ray.global_transform = Transform3D(Basis.looking_at(first.slerp(target, minf(step / 30.0, 1.0))), hand)
						grab._screen_grab.steady(owner.ray.global_transform, 0.1)
						grab.handle_grab()
					var case := "shape %d, curve %d, side %d, %.2f up" % [shape, curved, side, rise]
					# The step this takes the snap to depends on the frame rate; the hand is within half of one.
					var at := grid.screen_centre(other)
					assert(absf(at.x) < 0.06 and absf(at.y - side * 6.57) < 0.06, "%s: %s" % [case, at])
					var placed := other.global_position
					StateManager.new(owner).keep_in_reach(other)
					assert(other.global_position.distance_to(placed) < 0.001, case)
					owner.grab_group_start_transforms = {other: other.global_transform}
					assert(grid.group_correction([other, owner.primary_screen]) == Vector3.ZERO, case + ": taken along by the grip, it stays as far away")
					owner.free()

func _test_sphere_patches(owner, controller: ScreenPlacementController) -> void:
	# The patch model: points lie on the sphere and the angles round-trip.
	for lat_c in [0.0, 0.4, -0.7]:
		for dlon in [-0.3, 0.0, 0.25]:
			for lat in [lat_c - 0.2, lat_c, lat_c + 0.15]:
				var local := Grid.sphere_local_point(dlon, lat, lat_c, 1.7)
				assert(is_equal_approx(local.distance_to(Vector3(0, 0, 1.7)), 1.7))
				assert(Grid.sphere_angles(local, lat_c, 1.7).is_equal_approx(Vector2(dlon, lat)))
		assert(Grid.sphere_local_point(0, lat_c, lat_c, 1.7).is_zero_approx())
	# Two screens one width apart in longitude, and one a height below, share edges exactly.
	owner.primary_screen.global_transform = Transform3D(Basis.from_euler(Vector3(0.3, -0.4, 0.05)), Vector3(0.5, 1.2, -2))
	owner.primary_screen.surface = Grid.Shape.ORIGINAL
	owner.primary_screen.placement_radius = 0.0
	owner.settings.placement_grid_shape = Grid.Shape.SPHERE
	controller._radius_key = []
	var r := controller.radius()
	assert(owner.primary_screen.on_sphere() and is_equal_approx(r, owner.primary_screen.placement_radius))
	var size := Vector2(0.9, 0.5)
	var screens := []
	for centre in [Vector3(0.9, 0.5, 0), Vector3(1.8, 0.5, 0), Vector3(0.9, 0.0, 0)]:
		var other := Screen.new()
		other.main = owner
		var bar := MeshInstance3D.new()
		bar.name = "ScreenGrabBar"
		other.add_child(bar)
		bar.owner = other
		bar.unique_name_in_owner = true
		owner.add_child(other)
		other.mesh_size = size
		controller._place(other, centre, Grid.Shape.SPHERE, r)
		screens.append(other)
	var corner := func(screen, index): return screen.to_global(screen.corner_surface_point(index))
	assert(corner.call(screens[0], 1).distance_to(corner.call(screens[1], 0)) < 0.0001, "Side by side: top corners meet")
	assert(corner.call(screens[0], 3).distance_to(corner.call(screens[1], 2)) < 0.0001, "Side by side: bottom corners meet")
	assert(corner.call(screens[0], 2).distance_to(corner.call(screens[2], 0)) < 0.0001, "Row below: left corners meet")
	assert(corner.call(screens[0], 3).distance_to(corner.call(screens[2], 1)) < 0.0001, "Row below: right corners meet")
	var top_width: float = corner.call(screens[0], 0).distance_to(corner.call(screens[0], 1))
	var bottom_width: float = corner.call(screens[0], 2).distance_to(corner.call(screens[0], 3))
	assert(top_width < bottom_width, "Above the equator a sphere screen narrows towards the top")
	# The pointer maps the sphere surface to the picture.
	var middle: VRScreen = screens[0]
	var hit := middle.to_global(Grid.sphere_local_point(size.x * 0.25 / r, middle.band_mid() - middle.band_half() * 0.5, middle.surface_lat, r))
	assert(middle.hit_point_to_uv(hit).is_equal_approx(Vector2(0.75, 0.75)))
	# The equirect pose: centred on the sphere, -Z through the screen's longitude.
	var frame := Grid.sphere_frame(middle.global_transform, middle.surface_lat, r)
	assert(frame.origin.is_equal_approx(controller.anchor() * Vector3(0, 0, r)))
	assert(frame.basis.is_equal_approx(controller.anchor().basis * Basis(Vector3.UP, -0.9 / r)))
	# Rows away from the middle are squashed a little, never stretched.
	controller._place(screens[2], Vector3(0.0, r * 0.9, 0), Grid.Shape.SPHERE, r)
	var high: VRScreen = screens[2]
	var mid_width: float = (corner.call(high, 0).distance_to(corner.call(high, 1)) + corner.call(high, 2).distance_to(corner.call(high, 3))) * 0.5
	var mid_height: float = (corner.call(high, 0).distance_to(corner.call(high, 2)) + corner.call(high, 1).distance_to(corner.call(high, 3))) * 0.5
	assert(mid_width / mid_height > size.x / size.y * 1.1, "High sphere screens are squashed vertically")
	assert(mid_width < size.x * 0.85, "High sphere screens also get smaller")
	assert(high.global_basis.z.dot((controller.anchor() * Vector3(0, 0, r) - high.global_position).normalized()) > 0.999, "Sphere screens face the viewer")
	# Round trips through the surface, including the rows above and below a cylinder grid.
	for straight in [0.0, 0.3]:
		for point in [Vector3(0.4, 0.1, 0), Vector3(-0.7, 0.9, 0), Vector3(0.2, -1.4, 0)]:
			var surface := Grid.point_transform(point, Grid.Shape.CYLINDER, 2.0, straight)
			assert(Grid.coordinates(surface.origin, Grid.Shape.CYLINDER, 2.0, straight).is_equal_approx(point))
	# A cylinder grid: the primary's row is a straight cylinder.
	owner.settings.placement_grid_shape = Grid.Shape.CYLINDER
	controller._radius_key = []
	r = controller.radius()
	var primary: VRScreen = owner.primary_screen
	assert(primary.on_surface() and not primary.on_sphere() and is_equal_approx(controller.straight(), primary.mesh_size.y * 0.5))
	var row := controller.screen_centre(primary)
	controller._place(screens[1], Vector3(1.0, row.y + 0.05, 0), Grid.Shape.CYLINDER, r)
	assert(screens[1].surface == Grid.Shape.CYLINDER and not screens[1].is_flat() and not screens[1].on_sphere())
	var axis := controller.anchor() * Vector3(0, 0, r)
	var offset: Vector3 = screens[1].global_position - axis
	var up := controller.anchor().basis.y.normalized()
	assert(is_equal_approx((offset - up * offset.dot(up)).length(), r), "Cylinder screens sit on the same cylinder")
	assert(screens[1].global_basis.y.is_equal_approx(up), "Cylinder screens in the middle row stay upright")
	# Rows above and below face the viewer, and meet the middle row's edge.
	var half_height := primary.mesh_size.y * 0.5
	for side in [1.0, -1.0]:
		controller._place(screens[1], Vector3(0.0, side * (half_height + size.y * 0.5), 0), Grid.Shape.CYLINDER, r)
		assert(screens[1].on_sphere() and is_equal_approx(screens[1].surface_straight, half_height))
		var to_viewer: Vector3 = (axis - screens[1].global_position).normalized()
		assert(screens[1].global_basis.z.dot(to_viewer) > 0.999, "Rows above and below tilt to face the viewer")
		var join := controller.anchor() * Grid.point_transform(Vector3(-size.x * 0.5, side * half_height, 0), Grid.Shape.CYLINDER, r, half_height).origin
		assert(corner.call(screens[1], 2 if side > 0 else 0).distance_to(join) < 0.0001, "The row meets the middle row's edge")
	assert(corner.call(primary, 0).distance_to(controller.anchor() * Grid.point_transform(Vector3(-primary.mesh_size.x * 0.5, half_height, 0), Grid.Shape.CYLINDER, r, half_height).origin) < 0.0001)
	# The tab-drop outline matches where adhere() puts a screen.
	owner.settings.placement_grid_shape = Grid.Shape.SPHERE
	controller._radius_key = []
	r = controller.radius()
	var drop_at := controller.anchor() * Transform3D(Basis.IDENTITY, Vector3(0.3, 0.8, 0.1))
	var outline := controller.preview(drop_at, size, 2)
	screens[1].global_transform = drop_at
	controller.adhere(screens[1])
	assert(outline.kind == &"sphere" and outline.screen.is_equal_approx(screens[1].global_transform))
	assert(is_equal_approx(outline.upper, screens[1].band_mid() + screens[1].band_half()) and is_equal_approx(outline.lower, screens[1].band_mid() - screens[1].band_half()))
	var drag_preview := TabDragPreview.new(owner)
	drag_preview.update("Desktop", drop_at.origin, outline)
	assert(drag_preview._outline_mesh.visible and drag_preview._label_mesh.visible and drag_preview._label.text == "Desktop")
	drag_preview.update("Desktop", drop_at.origin, {})
	assert(not drag_preview._outline_mesh.visible)
	drag_preview.hide()
	assert(not drag_preview._label_mesh.visible)
	# With composition layers the label rides on the cursor layer, dot on the point.
	var origin := Node3D.new()
	owner.add_child(origin)
	var pointers := CompositionPointerLayers.new()
	pointers.setup(owner, origin)
	var rest_size := pointers.cursor_viewport.size
	assert(pointers.show_drag(Vector3(0, 1, -2), Vector3(0, 1, 0), "Desktop"), "The drag label shows on every renderer, GLES included")
	assert(pointers.cursor_layer.visible and pointers._drag_label.text == "Desktop" and pointers._drag_root.visible)
	assert(pointers.cursor_viewport.size == CompositionPointerLayers.DRAG_SIZE)
	var dot_px := Vector2(CompositionPointerLayers.DRAG_SIZE.x * 0.5, CompositionPointerLayers.DRAG_DOT_PX * 0.5)
	var quad: Vector2 = pointers.cursor_layer.get_quad_size()
	var per_px := quad.x / CompositionPointerLayers.DRAG_SIZE.x
	var basis: Basis = pointers.cursor_layer.global_transform.basis.orthonormalized()
	var dot: Vector3 = pointers.cursor_layer.global_position + basis.y * (CompositionPointerLayers.DRAG_SIZE.y * 0.5 - dot_px.y) * per_px
	assert(dot.distance_to(Vector3(0, 1, -2)) < 0.003, "The dot sits on the drag point")
	# Text clipped to its box is invisible in the headset, where GLES flips the clip.
	assert(not pointers._drag_label.clip_text and not pointers._drag_label.clip_contents)
	# The thumbstick's arrows: only while it can be used, in the box, left of the text.
	assert(not pointers._drag_arrows.visible)
	pointers.show_drag(Vector3(0, 1, -2), Vector3(0, 1, 0), "7.0 m away", [true, false])
	var arrows: Control = pointers._drag_arrows
	assert(arrows.is_visible_in_tree() and arrows.size == CompositionPointerLayers.DRAG_ARROWS)
	assert(arrows.draw.is_connected(pointers._draw_drag_arrows) and pointers._drag_stick == [true, false])
	var panel: Container = pointers._drag_label.get_parent()
	panel.notification(Container.NOTIFICATION_SORT_CHILDREN) # Now, not next frame.
	var box := panel.get_rect()
	var text_width: float = pointers._drag_label.get_theme_font("font").get_string_size("7.0 m away", HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
	var text_middle: float = box.position.x + pointers._drag_label.get_rect().get_center().x
	assert(box.encloses(arrows.get_rect()), "%s %s" % [box, arrows.get_rect()])
	assert(arrows.get_rect().end.x < text_middle - text_width * 0.5, "Beside the text, not over it")
	assert(absf((arrows.position.x + text_middle + text_width * 0.5) * 0.5 - box.get_center().x) < 1.5, "Centred together")
	pointers.show_drag(Vector3(0.2, 1, -2), Vector3(0, 1, 0), "Desktop")
	assert(not arrows.visible)
	assert(pointers.cursor_viewport.size == CompositionPointerLayers.DRAG_SIZE)
	pointers.end_drag()
	assert(not pointers._drag_root.visible and pointers.cursor_viewport.size == rest_size, "The ordinary cursor returns after a drag")
	pointers.end_drag()
	assert(pointers.cursor_viewport.size == rest_size)
	# Dropping a tab on a surface grid: the pointer ray laid on the fine lattice.
	owner.screens = [primary] + screens
	var viewer := controller.anchor() * Vector3(0, 0, r)
	var aim := Vector3(-2.0, -0.35, 0) # Clear of the primary's left edge.
	var aim_world := controller.anchor() * Grid.point_transform(aim, Grid.Shape.SPHERE, r, 0.0).origin
	var on_surface = controller.ray_grid_point(viewer, viewer.lerp(aim_world, 0.4))
	assert(on_surface != null and on_surface.distance_to(aim) < 0.001, "The pointer ray meets the surface where it aims")
	var lat := controller.lattice()
	var dropped = controller.drop_centre(viewer, aim_world, size)
	assert(dropped != null and Vector2(dropped.x - aim.x, dropped.y - aim.y).length() <= Vector2(lat.steps.x, lat.steps.y).length())
	var near_corner: Vector3 = dropped + Vector3(size.x * 0.5, size.y * 0.5, 0) # Up and right, towards the primary.
	var on_lattice: Vector3 = (near_corner - lat.offset) / lat.steps
	assert(absf(on_lattice.x - roundf(on_lattice.x)) < 0.001 and absf(on_lattice.y - roundf(on_lattice.y)) < 0.001, "The corner nearest the primary is on the lattice")
	var primary_world := controller.anchor() * Grid.point_transform(controller.screen_centre(primary), Grid.Shape.SPHERE, r, 0.0).origin
	var beside = controller.drop_centre(viewer, primary_world, size)
	var others := []
	for screen in [primary] + screens:
		others.append({"centre": controller.screen_centre(screen), "half": Vector2(screen.mesh_size) * 0.5})
	assert(beside != null and ScreenPlacementController._drop_free(beside, Vector3(size.x, size.y, 0) * 0.5, others, r), "A drop on a screen goes beside it instead")
	var seam := [{"centre": Vector3(PI * r - 0.5, 0, 0), "half": Vector2(0.5, 0.5)}]
	var edge := Vector3(-PI * r + 0.5, 0, 0)
	assert(ScreenPlacementController._drop_free(edge, Vector3.ONE * 0.5, seam, r))
	assert(not ScreenPlacementController._drop_free(edge - Vector3.RIGHT * 0.01, Vector3.ONE * 0.5, seam, r))
	for side in [-1.0, 1.0]:
		var pole := Grid.cap_y(Grid.MAX_LATITUDE, 1.0, r, 0.0)
		var pole_world := controller.anchor() * controller.from_grid(Vector3(0, side * pole, 0)).origin
		var capped = controller.drop_centre(viewer, pole_world, size)
		assert(capped != null and is_equal_approx(capped.y, side * (pole - size.y * 0.5)))
	var drop_outline := controller.surface_preview(dropped, size)
	controller.place_dropped(screens[1], dropped)
	assert(drop_outline.screen.is_equal_approx(screens[1].global_transform), "The outline is where the drop puts the screen")
	assert(controller.screen_centre(screens[1]).distance_to(dropped) < 0.001)
	# Grid Curve bends the surface tighter round the primary, which stays put;
	# every screen keeps its grid position.
	owner.settings.placement_grid_shape = Grid.Shape.CYLINDER
	controller.reshape()
	assert(screens[0].surface == Grid.Shape.CYLINDER)
	var loose := controller.radius()
	var primary_pose: Transform3D = primary.global_transform
	var kept := controller.screen_centre(screens[0])
	controller.set_curve(100)
	var tight := controller.radius()
	assert(is_equal_approx(tight, loose * ScreenPlacementController.TIGHTEST_CURVE / ScreenPlacementController.LOOSEST_CURVE) and is_equal_approx(primary.placement_radius, tight))
	assert(primary.global_transform.origin.is_equal_approx(primary_pose.origin), "The primary stays where it is")
	assert(controller.screen_centre(screens[0]).distance_to(kept) < 0.001, "Screens keep their grid position: %s vs %s" % [controller.screen_centre(screens[0]), kept])
	assert(screens[0].placement_radius == tight)
	controller.set_curve(0)
	assert(is_equal_approx(controller.radius(), loose) and controller.screen_centre(screens[0]).distance_to(kept) < 0.001)
	# A resize keeps every screen on the one grid. On a cylinder grid the
	# primary's height is the middle row, so the rows above and below move
	# with it and still meet its edge.
	controller._place(screens[1], Vector3(0.0, primary.mesh_size.y * 0.5 + size.y * 0.5, 0), Grid.Shape.CYLINDER, controller.radius())
	var side_before := controller.screen_centre(screens[0])
	var above_before := controller.screen_centre(screens[1])
	primary.resize_to_aspect(1920, 1200) # Taller: 16:10.
	assert(is_equal_approx(controller.straight(), primary.mesh_size.y * 0.5))
	assert(controller.screen_centre(screens[0]).distance_to(side_before) < 0.001, "Screens keep their grid position through a primary resize")
	assert(controller.screen_centre(screens[1]).distance_to(above_before) < 0.001)
	assert(screens[1].on_sphere() and is_equal_approx(screens[1].surface_straight, controller.straight()), "The row above moves onto the new cap")
	assert(screens[1].placement_radius == primary.placement_radius, "One grid: one radius")
	screens[1].resize_to_aspect(2560, 1080)
	assert(controller.screen_centre(screens[1]).distance_to(above_before) < 0.001, "A secondary's own resize keeps its centre")
	# A curvature switch on a surface grid leaves the grid alone.
	var radius_before := primary.placement_radius
	controller.keep_grid(func():
		for screen in [primary] + screens: screen.curvature = 0)
	assert(primary.placement_radius == radius_before and screens[0].placement_radius == radius_before)
	assert(controller.screen_centre(screens[0]).distance_to(side_before) < 0.001)
	# Flat and Slight Curve screens are panels in front of the surface, angled
	# so side-by-side panels meet edge to edge on the same ray from its axis.
	owner.settings.placement_grid_shape = Grid.Shape.CYLINDER
	controller.reshape()
	for curve in [0, 1]:
		controller.keep_grid(func():
			for screen in [primary] + screens: screen.curvature = curve)
		var surface_r := controller.radius()
		var next_to := Vector3(primary.mesh_size.x * 0.5 + screens[0].mesh_size.x * 0.5, 0, 0)
		controller._place(screens[0], next_to, Grid.Shape.CYLINDER, surface_r)
		assert(controller.screen_centre(screens[0]).distance_to(next_to) < 0.001, "A panel keeps its place on the grid")
		assert(screens[0].surface_inset > 0.0 and primary.surface_inset > 0.0, "Panels sit in front of the surface")
		var inverse := controller.anchor().affine_inverse()
		var angle := func(local: Vector3) -> float: return atan2(local.x, surface_r - local.z)
		var primary_edge: Vector3 = inverse * primary.to_global(primary.corner_surface_point(1))
		var side_edge: Vector3 = inverse * screens[0].to_global(screens[0].corner_surface_point(0))
		assert(absf(angle.call(primary_edge) - angle.call(side_edge)) < 0.0005, "Curve %d: neighbouring panels meet edge to edge" % curve)
		assert(absf(angle.call(primary_edge) - primary.mesh_size.x * 0.5 / surface_r) < 0.0005, "A panel spans its footprint's angle")
		assert(not screens[0].on_sphere() and screens[0].is_flat() == (curve == 0))
	controller.keep_grid(func():
		for screen in [primary] + screens: screen.curvature = 2)
	assert(primary.surface_inset == 0.0, "Curved screens lie on the surface")
	_test_numbers_shown(owner, controller, primary, screens)
	# Lock Screens: only secondaries lose their controls.
	owner.settings.secondary_screens_locked = true
	assert(screens[1].controls_locked() and not primary.controls_locked())
	owner.settings.secondary_screens_locked = false
	assert(not screens[1].controls_locked())

## A click or a drag of the main screen, and the number shown while a screen is held.
func _test_numbers_shown(owner: Owner, controller: ScreenPlacementController, primary: VRScreen, screens: Array) -> void:
	owner.screens = [primary] + screens
	assert(primary.on_surface() and screens[0].on_surface())
	_test_click_or_drag(owner, controller)
	# The number shows while dragging: distance on the bar, width on a corner.
	owner.placement_grid = controller
	var interaction := Interaction.new(owner)
	owner.grabbed_node = null
	assert(interaction.tab_drag_title() == "")
	owner.grabbed_node = primary
	assert(interaction.tab_drag_title().begins_with("%.1f m\n" % controller.distance(primary)))
	owner.grabbed_node = null
	owner.grabbed_corner_idx = 1
	owner.grabbed_corner_screen = primary
	assert(interaction.tab_drag_title() == "%.1f m wide" % primary.mesh_size.x)
	owner.grabbed_corner_idx = -1
