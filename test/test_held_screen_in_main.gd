extends SceneTree
## What main.gd itself does for held and placed screens: the rest is tested with
## stand-ins for it.

class Hands extends XRInteraction:
	var title := ""
	func tab_drag_title() -> String: return title
	func tab_drag_stick() -> Array: return [true, false]
	func tab_drag_angle() -> Variant: return Basis(Vector3.UP, 0.5)
	func tab_drag_point() -> Vector3: return Vector3(1, 2, -3)
	func set_application_suspended(_on: bool) -> void: pass

class Pointers extends CompositionPointerLayers:
	var shown := []
	var ended := 0
	func show_drag(point: Vector3, camera: Vector3, title: String, stick: Array = [], angle: Variant = null) -> bool:
		shown = [point, camera, title, stick, angle]
		return true
	func end_drag() -> void: ended += 1

class Controls extends CompositionScreenControls:
	var beside: SideGrabBars
	func update(_screens: Array, _active: bool, _bars: bool, _corners: bool, _revealed: VRScreen, _pointed: VRScreen = null,
			_browser: VRScreen = null, _primary: VRScreen = null, _keys: Dictionary = {}, side_bars: SideGrabBars = null) -> void:
		beside = side_bars

class Stability extends WorkspaceStability:
	var saved_by := 0
	func log_primary(_reason: String) -> void: pass
	func save_if_due(now: int) -> void: saved_by = now

func _init() -> void: _run.call_deferred()

func _run() -> void:
	var app = load("res://main.gd").new()
	var camera := Node3D.new()
	root.add_child(camera)
	camera.position = Vector3(0.1, 1.6, 0.2)
	app.xr_camera = camera
	app.is_xr_active = true
	app.comp = CompositionLayerManager.new(app)
	app.comp.in_use = true
	var hands := Hands.new(app)
	app.xr_interaction = hands
	var pointers := Pointers.new()
	app.composition_pointers = pointers

	# A held screen's label: its number, the arrows and the angle.
	hands.title = "7.0 m away"
	app._update_cursor_layer()
	assert(pointers.shown == [Vector3(1, 2, -3), camera.global_position, "7.0 m away", [true, false], Basis(Vector3.UP, 0.5)], str(pointers.shown))
	assert(pointers.ended == 0)

	# The bar beside a screen is drawn with its other controls.
	var controls := Controls.new()
	app.composition_screen_controls = controls
	app.screen_shortcuts = ScreenShortcutBar.new(app)
	app._update_grab_bar_layers()
	assert(controls.beside != null and controls.beside == app.screen_shortcuts.side_bars)

	# Placed afresh, the main screen goes where Reset puts it, without the grip's turn.
	var screen: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
	screen.main = app
	screen.curvature = 0
	root.add_child(screen)
	screen.create_corner_handles()
	app.screen_mesh = screen
	var stability := Stability.new(app)
	app.workspace_stability = stability
	stability.chosen_distance = 6.0
	screen.own_turn = Quaternion(Vector3.UP, 0.4)
	app._reposition_screen_and_ui()
	assert(is_equal_approx(screen.global_position.distance_to(camera.global_position), 6.0), str(screen.global_position))
	assert(screen.own_turn == Quaternion.IDENTITY)
	assert(stability.centre.is_equal_approx(WorkspaceStability.level_viewer(camera.global_transform)), "Measured from here")

	# Taking the headset off saves a layout that was waiting to be, at once.
	app._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert(stability.saved_by >= Time.get_ticks_msec() - 1000 + WorkspaceStability.SAVE_DELAY_MSEC)

	screen.free()
	camera.free()
	app.free()
	print("All held screen in main tests passed")
	quit()
