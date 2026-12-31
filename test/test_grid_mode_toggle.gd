extends SceneTree
# Turning Grid Mode off and on again and again leaves the screens where they are.

class Comp extends RefCounted:
	var in_use := true
	func update_cylinder_params() -> void: pass

class Owner extends Node3D:
	var settings := AppSettings.new()
	var comp := Comp.new()
	var xr_camera := Node3D.new()
	var primary_screen: VRScreen
	var screens: Array = []
	var placement_grid: ScreenPlacementController

class Screen extends VRScreen:
	func _ready() -> void: pass
	func update_corner_positions() -> void: pass
	func update_bezel_size() -> void: pass
	func apply_curvature() -> void: pass

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	for radius in [3.0, 8.0]:
		for straight in [0.0, 1.5]:
			for y in [-5.0, -2.3, 2.3, 5.0]:
				var info := ScreenPlacementGrid.band(y, 2.0, radius, straight)
				assert(absf(ScreenPlacementGrid.band_centre_y(info.lat, 2.0, radius, straight) - y) < 0.001)
	for shape in [ScreenPlacementGrid.Shape.CYLINDER, ScreenPlacementGrid.Shape.SPHERE]:
		for curvature in 3:
			for curve in [0, 40, 100]:
				_toggle(shape, curvature, curve)
	print("All Grid Mode toggle tests passed")
	quit()

func _toggle(shape: int, curvature: int, curve: int) -> void:
	var owner := Owner.new()
	root.add_child(owner)
	owner.add_child(owner.xr_camera)
	owner.settings.placement_grid_shape = shape
	owner.settings.placement_grid_curve = curve
	for i in 5:
		var screen := Screen.new()
		screen.main = owner
		screen.mesh = QuadMesh.new()
		screen.mesh_size = Vector2(8, 4.5)
		screen.curvature = curvature
		owner.add_child(screen)
		owner.screens.append(screen)
	owner.primary_screen = owner.screens[0]
	owner.primary_screen.transform = Transform3D(Basis(Vector3.UP, 0.2) * Basis(Vector3.RIGHT, -0.1), Vector3(-1.4, -0.7, -6.8))
	var grid := ScreenPlacementController.new(owner)
	owner.placement_grid = grid
	var places := [Vector3.ZERO, Vector3(0, 4.5, 0), Vector3(8, 0, 0), Vector3(-8, 4.5, 0), Vector3(0, -4.5, 0)]
	for i in range(1, 5): grid.place_dropped(owner.screens[i], places[i])
	var before: Array = owner.screens.map(func(s): return s.global_transform)
	for again in 5:
		owner.settings.grid_mode_enabled = false
		grid.reshape()
		for i in 5: assert(owner.screens[i].global_transform.is_equal_approx(before[i]), "Off: left in place")
		owner.settings.grid_mode_enabled = true
		grid.reshape()
		for i in 5:
			var screen: VRScreen = owner.screens[i]
			assert(screen.on_surface())
			assert(screen.global_position.distance_to(before[i].origin) < 0.01 and screen.global_basis.is_equal_approx(before[i].basis),
				"On %d: shape %d, curvature %d, curve %d, screen %d: %s, was %s" % [again, shape, curvature, curve, i, screen.global_position, before[i].origin])
	owner.free()
