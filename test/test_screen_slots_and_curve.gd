extends SceneTree
## The grids with main.gd's own slots: screens snapping to them, resizing on a
## surface with a corner staying put, and changing Curve with several screens up.

class Hands extends XRInteraction:
	func get_active_raycast() -> RayCast3D: return null

class QuietApp extends "res://main.gd":
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

class State extends StateManager:
	var saves := 0
	func save_state() -> void: saves += 1

var app
var state: State

func _init() -> void: _run.call_deferred()

func _start(shape: int, made = null) -> Array:
	app = made if made != null else load("res://main.gd").new()
	app.xr_camera = Node3D.new()
	root.add_child(app.xr_camera)
	app.xr_camera.position = Vector3(0, 1.5, 0)
	app.comp = CompositionLayerManager.new(app)
	app.settings.grid_mode_enabled = shape >= 0
	app.settings.placement_grid_shape = maxi(shape, 0)
	app.settings_controller = SettingsController.new(app)
	app.ui_controller = UIController.new(app)
	state = State.new(app)
	app.state_manager = state
	app.placement_grid = ScreenPlacementController.new(app)
	app.screen_sources = ScreenSources.new(app, "Android")
	app.curvature = 2
	for i in 3:
		var screen: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
		screen.main = app
		screen.monitor_id = StringName("monitor-%d" % i)
		root.add_child(screen)
		screen.mesh_size = Vector2(3.2, 1.8)
		screen.curvature = 2
		screen.create_corner_handles()
		if i > 0: app.screen_registry.add(screen)
		if i == 0:
			app.screen_mesh = screen
			app.screen_registry.initialize(screen)
			screen.grid_pos = Vector2i(3, 1)
			screen.global_position = Vector3(0, 1.5, -4)
		else:
			screen.grid_pos = Vector2i(3 + (MonitorGrid.SPAN if i == 1 else -MonitorGrid.SPAN), 1)
			screen.global_transform = app.grid_cell_transform(screen.grid_pos.x, 1, 3, 1)
			app.placement_grid.adhere(screen)
		screen.grid_mode = shape >= 0
		screen.apply_curvature()
	return app.screens.duplicate()

func _end(screens: Array) -> void:
	for screen in screens: screen.free()
	app.xr_camera.free()
	app.free()

func _run() -> void:
	_test_slots()
	_test_resize_on_slots()
	_test_new_within_reach()
	for shape in [ScreenPlacementGrid.Shape.CYLINDER, ScreenPlacementGrid.Shape.SPHERE]:
		for which in 2: _test_resize_on_surface(shape, which)
	for shape in [-1, 0, 1, 2]: _test_curve(shape)
	print("All screen slot and curve tests passed")
	quit()

## The Original grid: a screen snaps to the free slot nearest to it, facing the viewer again.
func _test_slots() -> void:
	var screens := _start(ScreenPlacementGrid.Shape.ORIGINAL)
	var hands := Hands.new(app)
	var moved: VRScreen = screens[1]
	var right: Vector2i = moved.grid_pos
	var home := moved.global_transform
	moved.own_turn = Quaternion(Vector3.UP, 0.3)
	moved.global_transform = Transform3D(Basis(Vector3.UP, 1.0), home.origin + Vector3(0.1, 0.15, 0))
	hands._apply_live_grid_snap(moved)
	assert(moved.global_transform.is_equal_approx(home) and moved.own_turn == Quaternion.IDENTITY)
	# Two slot numbers can mean the same place.
	assert(app.grab_snap_candidate.x == right.x and absi(app.grab_snap_candidate.y - right.y) < MonitorGrid.SPAN, str(app.grab_snap_candidate))
	# Over another screen: not on it, but in a slot that is free.
	moved.global_position = screens[2].global_position
	hands._apply_live_grid_snap(moved)
	assert(app.grab_snap_candidate.x >= 0)
	for other in [screens[0], screens[2]]:
		assert(not MonitorGrid.cells_overlap(app.grab_snap_candidate, other.grid_pos), str(app.grab_snap_candidate))
	# A tab dropped where a screen is goes beside it too; its own screen's slot counts as free.
	var cell: Vector2i = app.screen_sources._drop_cell(screens[2].global_position)
	assert(not MonitorGrid.cells_overlap(cell, screens[2].grid_pos))
	cell = app.screen_sources._drop_cell(screens[2].global_position, screens[2])
	assert(app.grid_cell_transform(cell.x, cell.y, 3, 1).is_equal_approx(screens[2].global_transform), str(cell))
	_end(screens)

## On a surface grid a screen grows from the corner held, and the opposite one stays put.
func _test_resize_on_surface(shape: int, which: int) -> void:
	for corner in 4:
		var screens := _start(shape)
		var screen: VRScreen = screens[which]
		assert(screen.on_surface())
		var eye: Vector3 = app.xr_camera.global_position
		var opposite := screen.surface_pose() * screen.grid_corner_point(3 - corner)
		var at := screen.to_global(screen.corner_surface_point(corner))
		var out := (at - screen.global_position) * 0.3
		var aspect := screen.mesh_size.x / screen.mesh_size.y
		for step in 41: screen.apply_corner_resize(eye, (at + out * step / 40.0 - eye).normalized(), corner, aspect)
		var case := "shape %d, screen %d, corner %d" % [shape, which, corner]
		assert(screen.mesh_size.x > 3.5 and is_equal_approx(screen.mesh_size.x / screen.mesh_size.y, aspect), case)
		var now := screen.surface_pose() * screen.grid_corner_point(3 - corner)
		assert(now.distance_to(opposite) < 0.02, "%s: moved %.3f" % [case, now.distance_to(opposite)])
		assert(screen.on_surface() and screen.surface == shape, case)
		# By hand no further than the limits it was taken with.
		screen.begin_corner_resize()
		screen.corner_limits = Vector2(3.0, 5.0)
		at = screen.to_global(screen.corner_surface_point(corner))
		for step in 41: screen.apply_corner_resize(eye, (at + out * 3.0 * step / 40.0 - eye).normalized(), corner, aspect)
		assert(absf(screen.mesh_size.x - 5.0) < 0.01, "%s: %s" % [case, screen.mesh_size.x])
		screen.end_corner_resize()
		_end(screens)

## With Grid Mode off, a screen added or dropped beside a wide one far away is within 10 m.
func _test_new_within_reach() -> void:
	var screens := _start(-1, QuietApp.new())
	var kept := [app.xr_camera, app.screen_mesh]
	root.add_child(app) # Which looks these up again in its own scene.
	app.xr_camera = kept[0]
	app.screen_mesh = kept[1]
	app.comp.available = false
	app.screen_manager = ScreenManager.new(app)
	app.screen_shortcuts = ScreenShortcutBar.new(app)
	app.workspace_stability = WorkspaceStability.new(app)
	app.workspace_stability.set_centre(app.xr_camera.global_transform)
	screens[0].mesh_size = Vector2(14, 7.9)
	screens[0].global_position = Vector3(0, 1.5, -10)
	var added: VRScreen = app.add_screen(&"new")
	assert(added != null)
	var away: float = app.placement_grid.distance(added)
	assert(is_equal_approx(away, 10.0), "%s" % away)
	app.screen_sources._place_dropped_screen(added, {"cell": Vector2i(5, 1)})
	away = app.placement_grid.distance(added)
	assert(is_equal_approx(away, 10.0), "%s" % away)
	_end(screens)

## With the Original grid on it grows in its own plane, the opposite corner put.
func _test_resize_on_slots() -> void:
	for curve in [0, 2]:
		var screens := _start(ScreenPlacementGrid.Shape.ORIGINAL)
		var screen: VRScreen = screens[1]
		screen.curvature = curve
		screen.apply_curvature()
		var opposite := screen.to_global(screen.corner_surface_point(2))
		var at := screen.to_global(screen.corner_surface_point(1))
		var eye: Vector3 = app.xr_camera.global_position
		for step in 41: screen.apply_corner_resize(eye, (at + (at - screen.global_position) * 0.3 * step / 40.0 - eye).normalized(), 1, 16.0 / 9.0)
		assert(screen.mesh_size.x > 3.5 and screen.to_global(screen.corner_surface_point(2)).distance_to(opposite) < 0.001)
		var drawn := screen.get_aabb().size.y
		assert(absf(drawn - screen.mesh_size.y) < 0.01, "Drawn at that size: %s, %s" % [drawn, screen.mesh_size.y])
		_end(screens)

## Curve reshapes every screen and leaves it where it was, and is saved.
func _test_curve(shape: int) -> void:
	var screens := _start(shape)
	var manager := ScreenManager.new(app)
	var surface := shape > 0
	var before := screens.map(func(s): return app.placement_grid.screen_centre(s) if surface else s.global_position)
	for value in [0, 1, 2]:
		manager.cycle_curvature()
		assert(app.curvature == value and state.saves == value + 1)
		for i in 3:
			var screen: VRScreen = screens[i]
			assert(screen.curvature == value)
			var now: Vector3 = app.placement_grid.screen_centre(screen) if surface else screen.global_position
			# The Original grid's slots move up to what a flatter screen's edges leave.
			if shape == 0 and i > 0: before[i] = app.grid_cell_transform(screen.grid_pos.x, 1, 3, 1).origin
			assert(now.distance_to(before[i]) < 0.01, "Grid %d, Curve %d, screen %d: %s, was %s" % [shape, value, i, now, before[i]])
			assert(screen.on_surface() == surface)
			# On a surface, a flatter screen is a panel moved off it to fit between the others.
			if surface: assert((absf(screen.surface_inset) > 0.01) == (value != 2) and is_equal_approx(screen.surface_inset, screen.panel_inset_now()))
	manager.set_curvature(2)
	manager.set_curvature(9)
	assert(app.curvature == 2 and state.saves == 3, "Nothing to change")
	_end(screens)
