extends SceneTree
## Grip on a screen's grab bar takes hold of the screen instead of
## right-clicking; anywhere else it right-clicks as before.

class Backend extends RefCounted:
	var clicks: Array = []
	func send_mouse_button_event(action: int, button: int): clicks.append([action, button])
	func stop_mouse_follow(): pass
	var scrolls := 0
	func send_scroll_event(_clicks): scrolls += 1

class Sources extends RefCounted:
	func cancel_browser_pointers_except(_screen = null): pass
	func placement_active(): return false
	func browser_for_screen(_screen): return null
	func is_browser_screen(_screen): return false
	func menu_for_screen(_screen): return null

class Pad extends RefCounted:
	var on := false
	func is_active(): return on
	func is_gamepad_mode(): return on
	func effective_primary_hand(): return ControllerMapper.PrimaryHand.RIGHT

class Pointers extends RefCounted:
	func hide_primary(): pass

class Controls extends RefCounted:
	func set_grab_bar_color(_screen, _color): pass
	func set_corner_alpha(_screen = null, _index = 0, _alpha = 0.0): pass

class Comp extends RefCounted:
	var in_use := false
	var updates := 0
	func update_cylinder_params(): updates += 1

class State extends RefCounted:
	var saves := 0
	func save_state(): saves += 1

class Owner extends Node3D:
	var settings := AppSettings.new()
	var is_xr_active := true
	var is_streaming := true
	var _is_using_hands := false
	var workspace_stability: RefCounted = null
	var ui_visible := false
	var screen_sources := Sources.new()
	var stream_backend := Backend.new()
	var controller_mapper := Pad.new()
	var composition_pointers := Pointers.new()
	var comp := Comp.new()
	var state_manager = State.new()
	var placement_grid: ScreenPlacementController
	var environment_manager = null
	var input_handler = null
	var virtual_keyboard = null
	var screen_shortcuts = null
	var pcvr_handover = null
	var composition_screen_controls := Controls.new()
	var contact_dot = null
	var pointer_cursor = null
	var ui_panel_3d = null
	var ui_viewport = null
	var left_hand = null
	var right_hand = null
	var left_hand_raycast = null
	var hand_raycast := RayCast3D.new()
	var xr_camera := Node3D.new()
	var primary_screen: VRScreen
	var screens: Array = []
	var current_host_id := 1
	var right_click_cooldown := 0.0
	var was_clicking := false
	var was_right_clicking := false
	var grabbed_node: Node3D
	var grabbed_bar: Node3D
	var grabbed_corner_idx := -1
	var grabbed_corner_screen: VRScreen
	var corner_anchor_world := Vector3.ZERO
	var grab_distance := 0.0
	var grab_offset := Vector3.ZERO
	var grab_start_hand_pos := Vector3.ZERO
	var grab_start_node_pos := Vector3.ZERO
	var grab_forward := Vector3.FORWARD
	var grab_start_hand_basis := Basis()
	var grab_start_node_basis := Basis()
	var grab_start_node_euler := Vector3.ZERO
	var grab_start_primary_transform := Transform3D()
	var grab_group_start_transforms := {}
	var grab_snap_candidate := Vector2i(-1, -1)
	func _log(_text): pass
	func set_comp_grab_bar_color(_viewport, _color): pass
	func hides_screen_cursor(_screen): return false
	func screen_cursor_mode(_screen): return 0
	func _get_steady_hit(point): return point

class Interaction extends XRInteraction:
	var trigger := false
	var grip := false
	func _is_now_clicking() -> bool: return trigger
	func _is_now_gripping() -> bool: return grip
	func _update_active_hand(): _active_hand = "right"
	func _update_on_screen_tracking(): pass
	func _process_auto_primary(_delta): pass
	func _active_pointer_tracked() -> bool: return true
	func _is_hand_on_ui(_hand) -> bool: return false

var owner: Owner
var hands: Interaction

func _init(): _run.call_deferred()

## One frame, as main._process() and process_pointer_frame() do it.
func _frame(trigger: bool, grip: bool) -> void:
	hands.trigger = trigger
	hands.grip = grip
	owner.right_click_cooldown = 0.0
	if hands._pointer_input_ready(true, trigger or grip): hands.handle_pointer_interaction()
	if owner.grabbed_node: hands.handle_grab()

func _aim(at: Vector3) -> void:
	owner.hand_raycast.global_transform = Transform3D(Basis.looking_at(at - Vector3(0.1, 0, 0)), Vector3(0.1, 0, 0))
	owner.hand_raycast.force_raycast_update()

func _let_go() -> void:
	_frame(false, false)
	_frame(false, false)
	assert(owner.grabbed_node == null)
	owner.stream_backend.clicks.clear()

## Dragged with the trigger, a primary the grip twisted carries the other screen exactly as
## a straight one does, from the press to letting go.
func _test_carry() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	var results := []
	for twist in [Basis(), Basis(Vector3.UP, 0.25) * Basis(Vector3.BACK, 0.6)]:
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
		other.global_transform = Transform3D(Basis(Vector3.UP, -0.8), Vector3(4, 0, -4))
		other.own_turn = Quaternion.IDENTITY
		# Taken by a point that is where it was however it is turned.
		primary.global_basis = twist
		primary.note_own_turn(Basis())
		for i in 2: await physics_frame
		_aim(primary.grab_bar.global_position)
		assert(PointerTarget.resolve(owner.hand_raycast.get_collider()).screen == primary)
		_frame(true, false)
		assert(owner.grabbed_node == primary and owner.grab_group_start_transforms.has(other))
		# The same move of the screen itself, whatever point it is held by.
		hands._screen_grab = ScreenGrab.new(primary.global_transform, primary.global_position,
			Transform3D(Basis(), Vector3.ZERO), Vector3.ZERO, primary.arranged_transform().basis)
		for step in 40:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, step * 0.01) * Basis(Vector3.RIGHT, step * 0.008), Vector3.ZERO)
			for i in 30: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
			_frame(true, false)
		results.append([primary.global_position, other.global_transform, ScreenGrab.roll_of(primary.global_basis)])
		_let_go()
	assert(results[0][0].distance_to(Vector3(0, 0, -4)) > 1.0, "It moved")
	assert(results[0][0].distance_to(results[1][0]) < 0.01)
	assert(results[0][1].origin.distance_to(results[1][1].origin) < 0.02 and results[0][1].basis.is_equal_approx(results[1][1].basis),
		"The other screen isn't swung round: %s" % [results])
	assert(absf(results[1][2] - results[0][2]) > 0.4, "The primary keeps its sideways twist")

## A screen that leaned on the grid is level like the main one once dragged with
## the trigger off it, from the press on.
func _test_lean_off_grid() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	owner.settings.grid_mode_enabled = false
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	primary.own_turn = Quaternion.IDENTITY
	primary.global_transform = Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, 1, -4))
	other.global_transform = Transform3D(Basis(Vector3.UP, -0.8) * Basis(Vector3.BACK, -0.18), Vector3(4, 0, -4))
	other.own_turn = Quaternion.IDENTITY
	other.grid_mode = false
	owner.placement_grid._leave_surface(other)
	for i in 2: await physics_frame
	_aim(other.grab_bar.global_position)
	var hand := owner.hand_raycast.global_transform
	_frame(true, false)
	assert(owner.grabbed_node == other)
	for step in 60:
		owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, step * 0.008), Vector3.ZERO) * hand
		for i in 30: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
		_frame(true, false)
	assert(not other.on_surface())
	assert(absf(ScreenGrab.roll_of(other.global_basis)) < 0.01, "Level: %s" % ScreenGrab.roll_of(other.global_basis))
	assert(other.global_basis.z.dot((owner.xr_camera.global_position - other.global_position).normalized()) > 0.999)
	_let_go()

## In Grid Mode, gripping the primary takes the screens on the grid along, from
## the press to letting go, and left ☰ straightens them as one piece.
func _test_grid_goes_along() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	owner.settings.grid_mode_enabled = true
	for case in [[0, true, false], [2, true, false], [2, false, false], [2, false, true]]:
		owner.settings.placement_grid_shape = case[0]
		var docked: bool = case[1]
		owner.settings.secondary_screens_locked = case[2]
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
		other.global_transform = Transform3D(Basis(Vector3.UP, -0.8), Vector3(4, 0, -4))
		for screen in [primary, other]:
			screen.own_turn = Quaternion.IDENTITY
			owner.placement_grid._leave_surface(screen)
		other.grid_mode = docked
		if docked and case[0] > 0: owner.placement_grid.drag(other, 0.016)
		owner.placement_grid.radius()
		for i in 2: await physics_frame
		_aim(primary.grab_bar.global_position)
		var starts := [primary.global_transform, other.global_transform]
		var on_surface := other.on_surface()
		assert(on_surface == (docked and case[0] > 0))
		var hand := owner.hand_raycast.global_transform
		_frame(false, true)
		assert(owner.grabbed_node == primary and hands._screen_grab.free)
		owner.hand_raycast.global_transform = hand * Transform3D(Basis(Vector3.UP, 0.1) * Basis(Vector3.BACK, 0.4), Vector3.ZERO)
		for step in 10:
			for i in 30: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
			_frame(false, true)
		_let_go()
		assert(primary.global_basis.x.angle_to(starts[0].basis.x) > 0.3, "Turned")
		var along: Transform3D = primary.global_transform * starts[0].affine_inverse() * starts[1]
		var taken: bool = docked or case[2]
		assert(other.global_transform.is_equal_approx(along if taken else starts[1]), str(case))
		assert(other.on_surface() == on_surface and other.grid_mode == docked)
		if taken:
			var group := ScreenPlacementController.group_pose(owner, primary)
			assert(group.is_equal_approx(primary.global_transform), "Straightening it turns them all back alike")
	owner.settings.secondary_screens_locked = false
	owner.settings.grid_mode_enabled = false

## A screen the grip took off the grid stays loose, until
## Grid Mode is turned on again or the shape changes: then it is back on it, and
## Grid Curve moves it. One that was never on it stays free.
func _test_back_on_grid() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	var grid := owner.placement_grid
	var shapes := [ScreenPlacementGrid.Shape.CYLINDER, ScreenPlacementGrid.Shape.SPHERE]
	for shape in shapes:
		for case in ["grip", "shape", "never"]:
			owner.settings.grid_mode_enabled = true
			owner.settings.placement_grid_shape = shape
			for screen in owner.screens:
				screen.own_turn = Quaternion.IDENTITY
				grid._leave_surface(screen)
				screen.remove_meta(&"placement_grid_owned")
			primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
			other.global_transform = Transform3D(Basis(Vector3.UP, -0.8), Vector3(4, 0, -4))
			grid.set_curve(0)
			grid.reshape()
			if case != "never":
				grid.adhere(other)
				assert(other.on_surface())
			grid.take_off_grid(other)
			assert(not other.on_surface() and not other.grid_mode)
			var loose := other.global_transform
			grid.set_curve(70)
			assert(other.global_transform.is_equal_approx(loose), "Taken off, it stays")
			grid.set_curve(0)
			if case == "shape":
				owner.settings.placement_grid_shape = shapes[1 - shapes.find(shape)]
				grid.reshape()
			else:
				owner.settings.grid_mode_enabled = false
				grid.reshape()
				assert(other.global_transform.is_equal_approx(loose), "Also with the grid turned off")
				owner.settings.grid_mode_enabled = true
				grid.reshape()
			assert(other.on_surface() == (case != "never"), case)
			var flat := other.global_transform
			grid.set_curve(70)
			assert((other.global_basis.z.angle_to(flat.basis.z) > 0.2) == (case != "never"), "The curve turns those on it")
	grid.set_curve(0)
	owner.settings.grid_mode_enabled = false

## With one screen on the grid and one loose, the grip turns the first two and
## leaves the loose one, which the trigger then carries as if nothing was turned.
func _test_loose_stays() -> void:
	var primary: VRScreen = owner.screens[0]
	var docked: VRScreen = owner.screens[1]
	var loose: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
	loose.main = owner
	loose.curvature = 0
	owner.add_child(loose)
	loose.create_corner_handles()
	owner.screens.append(loose)
	owner.settings.grid_mode_enabled = true
	# For Around You: test_attached_screens.gd.
	for shape in ScreenPlacementGrid.Shape.AROUND:
		owner.settings.placement_grid_shape = shape
		var results := []
		for turned in [false, true]:
			for screen in owner.screens:
				screen.own_turn = Quaternion.IDENTITY
				owner.placement_grid._leave_surface(screen)
			primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
			docked.global_transform = Transform3D(Basis(Vector3.UP, -0.8), Vector3(4, 0, -4))
			loose.global_transform = Transform3D(Basis(Vector3.UP, 1.2), Vector3(-5, 0, -1))
			docked.grid_mode = true
			loose.grid_mode = false
			if shape > 0: owner.placement_grid.drag(docked, 0.016)
			owner.placement_grid.radius()
			for i in 2: await physics_frame
			var start := primary.global_transform
			var left := loose.global_transform
			if turned:
				_aim(primary.grab_bar.global_position)
				var hand := owner.hand_raycast.global_transform
				_frame(false, true)
				for step in 10:
					owner.hand_raycast.global_transform = hand * Transform3D(Basis(Vector3.UP, 0.1) * Basis(Vector3.BACK, 0.4), Vector3.ZERO)
					for i in 30: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
					_frame(false, true)
				_let_go()
				assert(loose.global_transform.is_equal_approx(left), "The loose one stays")
				assert(primary.own_turn.get_angle() > 0.3, "and the turn it didn't make is known")
				# Only turned, for comparing: back where it was, with the grid.
				var back := Transform3D(start.basis * Basis(primary.own_turn), start.origin) * primary.global_transform.affine_inverse()
				for screen in [primary, docked]: screen.global_transform = back * screen.global_transform
				for i in 2: await physics_frame
			var together := primary.global_transform.affine_inverse() * docked.global_transform
			var arranged := primary.arranged_transform()
			_aim(primary.grab_bar.global_position)
			_frame(true, false)
			hands._screen_grab = ScreenGrab.new(primary.global_transform, primary.global_position,
				Transform3D(Basis(), Vector3.ZERO), Vector3.ZERO, arranged.basis)
			for step in 40:
				owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, step * 0.01), Vector3.ZERO)
				for i in 30: hands._screen_grab.steady(owner.hand_raycast.global_transform, 0.1)
				_frame(true, false)
			var now := primary.global_transform.affine_inverse() * docked.global_transform
			assert(now.origin.distance_to(together.origin) < 0.01 and now.basis.is_equal_approx(together.basis), "Grid %d: one piece" % shape)
			var moved := loose.global_transform * left.affine_inverse()
			var expected := primary.arranged_transform() * arranged.affine_inverse()
			assert(moved.origin.distance_to(expected.origin) < 0.02 and moved.basis.is_equal_approx(expected.basis), "Grid %d: carried by the arrangement" % shape)
			results.append(moved.basis.get_rotation_quaternion().get_angle())
			_let_go()
		assert(results[0] > 0.2 and absf(results[0] - results[1]) < 0.1, "Grid %d: the grip's turn doesn't swing it: %s" % [shape, results])
	owner.screens.erase(loose)
	loose.free()
	owner.settings.grid_mode_enabled = false

## Taken by the grip a screen leaves the grid once the hand moves, not for a click,
## and dragged with the trigger it goes back on it the same way.
func _test_off_and_on_grid() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	owner.settings.grid_mode_enabled = true
	for shape in [ScreenPlacementGrid.Shape.CYLINDER, ScreenPlacementGrid.Shape.SPHERE]:
		owner.settings.placement_grid_shape = shape
		for screen in owner.screens:
			screen.own_turn = Quaternion.IDENTITY
			owner.placement_grid._leave_surface(screen)
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
		other.global_transform = Transform3D(Basis(Vector3.UP, -0.8), Vector3(4, 0, -4))
		owner.placement_grid.adhere(other)
		other.grid_mode = true
		other.grid_pos = Vector2i(5, 1)
		for grip in [true, false]:
			for moving in [false, true]:
				for i in 2: await physics_frame
				_aim(other.grab_bar.global_position)
				var hand_was := owner.hand_raycast.global_transform
				var on_it := other.on_surface()
				assert(on_it == grip)
				for i in 3: _frame(not grip, grip)
				assert(owner.grabbed_node == other and other.on_surface() == on_it, "%s %s %s" % [shape, grip, moving])
				if moving:
					for step in 30:
						owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, step * 0.004), Vector3.ZERO) * hand_was
						var drawn: int = owner.comp.updates
						_frame(not grip, grip)
						assert(step < 5 or owner.comp.updates > drawn, "What the headset shows moves along")
				_let_go()
				var now_on: bool = on_it != moving
				assert(other.on_surface() == now_on and other.grid_mode == now_on, "%s %s %s" % [shape, grip, moving])
			if grip: assert(other.grid_pos == Vector2i(-1, -1))
		# With all of them along, a turn of its own is what it was.
		owner.settings.secondary_screens_locked = true
		primary.own_turn = Quaternion(Vector3.BACK, 0.2)
		for i in 2: await physics_frame
		_aim(primary.grab_bar.global_position)
		var hand_at := owner.hand_raycast.global_transform
		for step in 20:
			owner.hand_raycast.global_transform = hand_at * Transform3D(Basis(Vector3.BACK, step * 0.02), Vector3.ZERO)
			_frame(false, true)
		assert(owner.grabbed_node == primary)
		_let_go()
		assert(primary.own_turn.is_equal_approx(Quaternion(Vector3.BACK, 0.2)), str(primary.own_turn))
		owner.settings.secondary_screens_locked = false
		for screen in owner.screens: screen.sync_controls_lock() # As every frame does.
		# The group goes by the main screen as it is while one hangs on it, else as it is arranged.
		assert(ScreenPlacementController.group_pose(owner, primary).is_equal_approx(primary.global_transform))
		owner.placement_grid._leave_surface(other)
		other.grid_mode = false
		assert(ScreenPlacementController.group_pose(owner, primary).is_equal_approx(primary.arranged_transform()))
		assert(not primary.arranged_transform().is_equal_approx(primary.global_transform))
		primary.own_turn = Quaternion.IDENTITY
		# Alone on the grid and pushed off by the grip, the main screen has the grid centred on the viewer again.
		owner.placement_grid.radius()
		assert(primary.on_surface())
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -4))
		for i in 2: await physics_frame
		_aim(primary.grab_bar.global_position)
		hand_at = owner.hand_raycast.global_transform
		for step in 60:
			owner.hand_raycast.global_transform = hand_at.translated_local(Vector3(0, 0, -step * 0.003))
			_frame(false, true)
		assert(owner.grabbed_node == primary and primary.global_position.length() > 4.8, str(primary.global_position))
		_let_go()
		var r := primary.placement_radius
		owner.placement_grid.primary_released()
		assert(is_equal_approx(primary.placement_radius, r), "%s, not %s" % [r, primary.placement_radius])
	owner.settings.grid_mode_enabled = false

func _run() -> void:
	owner = Owner.new()
	root.add_child(owner)
	for node in [owner.hand_raycast, owner.xr_camera]: owner.add_child(node)
	var laser := Node3D.new()
	laser.name = "Laser"
	owner.add_child(laser)
	laser.owner = owner
	laser.unique_name_in_owner = true
	owner.hand_raycast.target_position = Vector3(0, 0, -40)
	owner.hand_raycast.collision_mask = 0xFFFFFFFF
	owner.hand_raycast.collide_with_areas = true
	owner.settings.grid_mode_enabled = false
	owner.settings.mouse_follows_pointer = false
	for i in 2:
		var screen: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
		screen.main = owner
		screen.curvature = 0
		owner.add_child(screen)
		screen.create_corner_handles()
		screen.global_position = Vector3(4 * i, 0, -4)
		owner.screens.append(screen)
	owner.primary_screen = owner.screens[0]
	owner.placement_grid = ScreenPlacementController.new(owner)
	hands = Interaction.new(owner)
	for i in 3: await physics_frame
	var held: VRScreen = owner.screens[1]
	var bar := held.grab_bar.global_position
	var space := Vector3(0, 30, -4)
	for chords in [0, 1]:
		owner.settings.double_click_mode = chords
		_aim(bar)
		assert(PointerTarget.resolve(owner.hand_raycast.get_collider()).role == &"grab_bar")
		_frame(false, false)
		_frame(false, true)
		assert(owner.grabbed_node == held and hands._screen_grab.free, "The grip takes hold of it")
		_frame(true, true)
		OS.delay_msec(100)
		_aim(bar + Vector3(0, 0.5, 0))
		for i in 3: _frame(true, true)
		assert(owner.grabbed_node == held)
		_frame(true, false)
		assert(owner.grabbed_node == null, "The grip lets go of it")
		_aim(bar)
		_frame(true, false)
		assert(owner.grabbed_node == null, "The trigger still held isn't a new press")
		assert(owner.stream_backend.clicks.is_empty(), "No click of either sort: %s" % [owner.stream_backend.clicks])
		_let_go()
		# Trigger first: that drag stays the trigger's, and gripping meanwhile or
		# holding it after isn't a right-click.
		_frame(true, false)
		assert(owner.grabbed_node == held and not hands._screen_grab.free)
		_frame(true, true)
		assert(owner.grabbed_node == held and not hands._screen_grab.free)
		OS.delay_msec(100)
		_frame(false, true)
		for i in 3: _frame(false, true)
		assert(owner.grabbed_node == null and owner.stream_backend.clicks.is_empty())
		_let_go()
		# A quick tap on the bar neither moves it nor clicks.
		var before := held.global_transform
		_frame(false, true)
		_frame(false, false)
		assert(owner.grabbed_node == null and held.global_transform == before and owner.stream_backend.clicks.is_empty())
		_let_go()
		# Nor is the trigger, pressed before that tap ends, a click.
		_frame(false, true)
		_frame(true, true)
		for i in 3: _frame(true, false)
		assert(owner.grabbed_node == null and owner.stream_backend.clicks.is_empty())
		_let_go()
		# Pointing at nothing it right-clicks as before.
		_aim(space)
		assert(not owner.hand_raycast.is_colliding())
		_frame(false, true)
		OS.delay_msec(100)
		_frame(false, true)
		_frame(false, false)
		assert(owner.stream_backend.clicks == [[7, 3], [8, 3]], str(owner.stream_backend.clicks))
		_let_go()
	# Not while the grips are a gamepad's bumpers, or the screen can't be moved.
	_aim(bar)
	owner.controller_mapper.on = true
	_frame(false, true)
	assert(owner.grabbed_node == null)
	_let_go()
	owner.controller_mapper.on = false
	owner.settings.secondary_screens_locked = true
	assert(not hands.can_grip_bar(held))
	# The primary takes locked screens along, so the grip can't move it alone.
	var main_before := owner.primary_screen.global_transform
	_aim(owner.primary_screen.grab_bar.global_position)
	_frame(false, true)
	OS.delay_msec(100)
	_frame(false, true)
	assert(owner.grabbed_node == null and owner.stream_backend.clicks.is_empty())
	assert(owner.primary_screen.global_transform == main_before)
	_let_go()
	owner.screens.pop_back()
	assert(hands.can_grip_bar(owner.primary_screen), "With nothing to take along it can")
	owner.screens.append(held)
	_aim(bar)
	owner.settings.secondary_screens_locked = false
	held.room_held = true
	assert(not hands.can_grip_bar(held))
	_frame(false, true)
	assert(owner.grabbed_node == null and owner.stream_backend.clicks.is_empty())
	_let_go()
	held.room_held = false
	await _test_carry()
	await _test_lean_off_grid()
	_test_back_on_grid()
	await _test_grid_goes_along()
	await _test_loose_stays()
	await _test_off_and_on_grid()
	owner.free()
	print("All grip bar routing tests passed")
	quit()
