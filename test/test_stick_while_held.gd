extends "res://test/test_top_grab_bar.gd"
## While a screen is held, the thumbstick changes the number on its label by
## 0.1 m: the distance by a bar, the width by a corner.

class Hand extends Node3D:
	var stick := Vector2.ZERO
	func get_vector2(_name) -> Vector2: return stick
	func get_float(_name) -> float: return 0.0

class LayerComp extends Routing.Comp:
	func update_layer_size(): pass

class Stability extends RefCounted:
	var chosen_distance := 0.0

class StickOwner extends Owner:
	func _init() -> void: workspace_stability = Stability.new()

var hand: Hand

func _make_owner() -> Owner: return StickOwner.new()

func _steps() -> void:
	var stick := StickSteps.new()
	assert(stick.step(Vector2(0, 1), 0.01) == 0, "Already pushed: for something else")
	assert(stick.step(Vector2.ZERO, 0.01) == 0)
	assert(stick.step(Vector2(0, 0.4), 0.01) == 0 and stick.step(Vector2(0.9, 0.6), 0.01) == 0, "Not a slight or sideways push")
	assert(stick.step(Vector2(0, 0.9), 0.01) == 1)
	for i in 38: assert(stick.step(Vector2(0.95, 0.9), 0.01) == 0, "One for a flick")
	assert(stick.step(Vector2.ZERO, 0.01) == 0 and stick.step(Vector2(0, -0.9), 0.01) == -1)
	assert(stick.step(Vector2(0, 0.9), 0.01) == 1, "The other way at once")
	var totals := []
	for rate in [72.0, 120.0]:
		stick = StickSteps.new()
		stick.step(Vector2.ZERO, 0.01)
		var total := 0
		var by := []
		for i in int(3.0 * rate):
			total += stick.step(Vector2(0, 1), 1.0 / rate)
			if i in [int(rate), int(rate * 2) - 1]: by.append(total)
		assert(by[1] - by[0] > by[0] and total - by[1] > by[1] - by[0], "Faster while held")
		totals.append(total)
	assert(absi(totals[0] - totals[1]) <= 2, "The same at any frame rate: %s" % [totals])
	# The speed that was found right in the headset: 0.8 m in the first second, 7.3 m in three.
	stick = StickSteps.new()
	stick.step(Vector2.ZERO, 0.01)
	var moved := []
	var sum := 0
	for i in 300:
		sum += stick.step(Vector2(0, 1), 0.01)
		if i in [39, 99, 299]: moved.append(sum)
	assert(moved[0] == 1 and absi(moved[1] - 8) <= 1 and absi(moved[2] - 73) <= 1, str(moved))
	# Eased off a little it is still the same push; let go and pushed again, a new one, slow again.
	assert(stick.step(Vector2(0, 0.35), 0.0) == 0 and stick.step(Vector2(0, 0.9), 0.0) == 0)
	assert(stick.step(Vector2(0, 0.25), 0.01) == 0 and stick.step(Vector2(0, 0.9), 0.01) == 1)
	for i in 38: assert(stick.step(Vector2(0, 0.9), 0.01) == 0, "Waits again")
	for case in [[7.03, 1, 7.1], [7.07, 1, 7.2], [7.03, -1, 6.9], [9.95, 1, 10.0], [10.0, 1, 10.0], [0.32, -1, 0.3], [12.0, 1, 12.0], [12.0, -1, 11.9]]:
		assert(is_equal_approx(StickSteps.stepped(case[0], case[1], 0.3, 10.0), case[2]), str(case))

## Pushes the stick for one step and lets it back.
func _flick(up: float, corner := false, trigger := true) -> void:
	for y in [0.0, up, 0.0]:
		hand.stick.y = y
		_held_frame(corner, trigger)

## Until the arrow for that way goes dim, and once more.
func _flick_to_the_end(up: float, corner := false, trigger := true) -> void:
	for i in 400:
		if not hands.tab_drag_stick()[0 if up > 0.0 else 1]: break
		_flick(up, corner, trigger)
	_flick(up, corner, trigger)

func _held_frame(corner: bool, trigger := true) -> void:
	if not corner:
		_frame(trigger, not trigger)
		return
	hands.trigger = true
	hands.handle_corner_resize()

func _tremble(corner: bool, trigger: bool, start: Transform3D, metres := 0.002) -> void:
	for i in 60:
		owner.hand_raycast.global_transform = start * Transform3D(Basis(Vector3.UP, sin(i * 1.7) * 0.0015), Vector3(cos(i * 2.3), sin(i * 1.1), sin(i * 2.9)) * metres)
		_held_frame(corner, trigger)

func _run() -> void:
	_steps()
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	hand = Hand.new()
	owner.add_child(hand)
	owner.right_hand = hand
	await _test_distance()
	await _test_who()
	await _test_letting_go()
	await _test_room()
	_test_menu()
	await _test_corner()
	_test_scroll()
	await _test_limits()
	await _test_label()
	await _test_angle()
	owner.free()
	print("All stick while held tests passed")
	quit()

func _away(screen: VRScreen) -> float: return owner.placement_grid.distance(screen)

func _take(screen: VRScreen, trigger: bool) -> Transform3D:
	await _place()
	assert(hands.tab_drag_stick().is_empty())
	assert((await _settle(screen.grab_bar.global_position)).role == &"grab_bar")
	for i in 2: _frame(trigger, not trigger)
	assert(owner.grabbed_node == screen)
	return owner.hand_raycast.global_transform

func _test_distance() -> void:
	for screen: VRScreen in owner.screens:
		var other: VRScreen = owner.screens[1 - owner.screens.find(screen)]
		for trigger in [true, false]:
			var start := await _take(screen, trigger)
			var before := screen.global_transform
			var other_before := other.global_transform
			assert(hands.tab_drag_stick() == [true, true])
			owner.workspace_stability.chosen_distance = 0.0
			_flick(1.0, false, trigger)
			assert(is_equal_approx(_away(screen), 7.1), "Without moving the hand first: %s" % _away(screen))
			assert(screen.global_position.normalized().distance_to(before.origin.normalized()) < 0.01, "Straight away")
			assert(hands.tab_drag_title().begins_with("7.1 m\n"))
			for i in 3: _flick(-1.0, false, trigger)
			assert(is_equal_approx(_away(screen), 6.8))
			_tremble(false, trigger, start)
			assert(is_equal_approx(_away(screen), 6.8), "An unsteady hand leaves it: %s" % _away(screen))
			# Carried round it keeps it, to letting go.
			for i in 40:
				owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, i * 0.01), Vector3.ZERO) * start
				_frame(trigger, not trigger)
			assert(screen.global_position.distance_to(before.origin) > 1.0)
			_let_go()
			assert(absf(_away(screen) - 6.8) < 0.001)
			var main: bool = screen == owner.primary_screen
			assert(is_equal_approx(owner.workspace_stability.chosen_distance, 6.8 if main else 0.0), "Where Reset puts it")
			assert(other.global_transform.is_equal_approx(other_before) != (main and trigger), "The main one takes the others along")
	# Pushed on by hand after that, the main screen is meant to be where it was left:
	# Reset took one set to 3 m and then moved to 8 m for left behind, and fetched it.
	for trigger in [true, false]:
		for chosen in [3.0, 0.0]:
			var begin := await _take(owner.primary_screen, trigger)
			owner.workspace_stability.chosen_distance = chosen
			for i in 60:
				owner.hand_raycast.global_transform = begin.translated_local(Vector3(0, 0, -i * 0.003))
				_frame(trigger, not trigger)
			_let_go()
			var left_at := _away(owner.primary_screen)
			assert(left_at > 7.5)
			assert(is_equal_approx(owner.workspace_stability.chosen_distance, left_at if chosen > 0.0 else 0.0), "%s" % owner.workspace_stability.chosen_distance)
	# Only clicked, it keeps the number.
	await _take(owner.primary_screen, true)
	owner.workspace_stability.chosen_distance = 3.0
	_let_go()
	assert(owner.workspace_stability.chosen_distance == 3.0)
	owner.workspace_stability.chosen_distance = 0.0
	# A real push still pushes, from there and without a jump.
	var start := await _take(owner.screens[1], true)
	_flick(1.0)
	var last := _away(owner.screens[1])
	for i in 60:
		owner.hand_raycast.global_transform = start.translated_local(Vector3(0, 0, -i * 0.003))
		_frame(true)
		assert(_away(owner.screens[1]) - last < 0.1)
		last = _away(owner.screens[1])
	assert(last > 7.5)
	# Set after that push, it is exact again.
	var here := owner.hand_raycast.global_transform
	_flick(1.0)
	last = _away(owner.screens[1])
	assert(is_equal_approx(last, roundf(last * 10.0) / 10.0))
	_tremble(false, true, here, 0.006)
	assert(is_equal_approx(_away(owner.screens[1]), last), "%s" % _away(owner.screens[1]))
	# To the ends, where one arrow goes dim.
	while _away(owner.screens[1]) < 9.99: _flick(1.0)
	_flick(1.0)
	assert(is_equal_approx(_away(owner.screens[1]), 10.0) and hands.tab_drag_stick() == [false, true])
	_let_go()

## Not where the grid decides, nor without a stick to use.
func _test_who() -> void:
	for shape in ScreenPlacementGrid.Shape.values():
		owner.settings.placement_grid_shape = shape
		for case in [[0, true, true], [0, false, true], [1, false, true], [1, true, shape == ScreenPlacementGrid.Shape.AROUND]]:
			owner.settings.grid_mode_enabled = true
			await _take(owner.screens[case[0]], case[1])
			assert(hands.tab_drag_stick().is_empty() != case[2], "%s %s" % [shape, case])
			owner.settings.grid_mode_enabled = false
			_let_go()
			for screen in owner.screens:
				owner.placement_grid._leave_surface(screen)
				screen.grid_mode = false
	await _take(owner.screens[0], true)
	owner._is_using_hands = true
	assert(hands.tab_drag_stick().is_empty())
	owner._is_using_hands = false
	owner.controller_mapper.on = true
	assert(hands.tab_drag_stick().is_empty())
	owner.controller_mapper.on = false
	owner.screens[0].room_held = true
	assert(hands.tab_drag_stick().is_empty(), "A 3D room decides")
	owner.screens[0].room_held = false
	_let_go()

## Letting go saves the layout and puts the bar's colour back, by the trigger or the
## grip. A stick already pushed as a screen or a corner is taken does nothing yet.
func _test_letting_go() -> void:
	for screen: VRScreen in owner.screens:
		for trigger in [true, false]:
			var start := await _take(screen, trigger)
			var saves: int = owner.state_manager.saves
			var look: StandardMaterial3D = screen.grab_bar.material_override
			assert(owner.grabbed_bar == screen.grab_bar and is_equal_approx(look.albedo_color.a, 0.3))
			for i in 10:
				owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, i * 0.01), Vector3.ZERO) * start
				_frame(trigger, not trigger)
			assert(owner.state_manager.saves == saves, "Not on every frame")
			if not trigger:
				# The trigger pressed as the grip lets go isn't a click.
				_frame(true, false)
				assert(owner.grabbed_node == null and hands._pointer_rearm_required)
				_frame(true, false)
				assert(owner.grabbed_node == null and owner.stream_backend.clicks.is_empty())
			_let_go()
			assert(owner.state_manager.saves == saves + 1, str(owner.state_manager.saves - saves))
			assert(owner.grabbed_bar == null and look.albedo_color.a < 0.25, "Not lit as held: %s" % look.albedo_color.a)
	await _take(owner.screens[1], true)
	_flick(0.0)
	_let_go()
	hand.stick.y = 1.0
	await _take(owner.screens[1], true)
	for i in 60: _held_frame(false)
	assert(is_equal_approx(_away(owner.screens[1]), 7.0), "%s" % _away(owner.screens[1]))
	_let_go()
	var width: float = owner.screens[1].mesh_size.x
	for pushed in [0.0, 1.0]:
		hand.stick.y = pushed
		await _place()
		_aim(owner.screens[1].corner_handles[1].global_position)
		owner.grabbed_corner_screen = owner.screens[1]
		owner.grabbed_corner_idx = 1
		for i in 60: _held_frame(true)
		assert(absf(owner.screens[1].mesh_size.x - width) < 0.002, "%s" % owner.screens[1].mesh_size.x)
		var saves: int = owner.state_manager.saves
		hands.trigger = false
		hands.handle_corner_resize()
		assert(owner.state_manager.saves == saves + 1)
	hand.stick.y = 0.0

class Room extends RefCounted:
	var room = null
	var turned_to := []
	func turn_to(screen, point: Vector3) -> void: turned_to = [screen, point]

## In a 3D room that holds the screen, dragging turns the room instead.
func _test_room() -> void:
	var screen: VRScreen = owner.primary_screen
	var start := await _take(screen, true)
	var before := screen.global_transform
	var room := Room.new()
	owner.environment_manager = room
	screen.room_held = true
	owner.workspace_stability.chosen_distance = 3.0
	for i in 40:
		owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, i * 0.01), Vector3.ZERO) * start
		_frame(true)
	assert(screen.global_transform == before)
	assert(room.turned_to[0] == screen and room.turned_to[1].distance_to(before.origin) > 1.0)
	_let_go()
	assert(owner.workspace_stability.chosen_distance == 3.0, "The room's distance isn't the user's")
	owner.workspace_stability.chosen_distance = 0.0
	screen.room_held = false
	owner.environment_manager = null

## The menu moves by its own rule: further than the hand, facing the viewer, 5 m at most.
func _test_menu() -> void:
	var menu := Node3D.new()
	owner.add_child(menu)
	owner.hand_raycast.global_transform = Transform3D.IDENTITY
	owner.grabbed_node = menu
	owner.grab_start_hand_pos = Vector3.ZERO
	owner.grab_start_node_pos = Vector3(0, 0, -2)
	owner.grab_forward = Vector3.FORWARD
	hands.trigger = true
	owner.hand_raycast.global_position = Vector3(0.1, 0, -0.1)
	hands.handle_grab()
	assert(menu.global_position.is_equal_approx(Vector3(0.6, 0, -3.2)))
	assert(menu.global_basis.z.dot(-menu.global_position.normalized()) > 0.999)
	owner.hand_raycast.global_position = Vector3(0, 0, -0.5)
	hands.handle_grab()
	assert(is_equal_approx(menu.global_position.length(), ReachLimit.MAX_DISTANCE))
	owner.hand_raycast.global_position = Vector3(0, 0, -0.4)
	hands.handle_grab()
	assert(is_equal_approx(menu.global_position.length(), ReachLimit.MAX_DISTANCE - 1.2), "Pulled back, it answers at once")
	hands.trigger = false
	hands.handle_grab()
	assert(owner.grabbed_node == null)
	menu.free()

func _test_corner() -> void:
	var screen: VRScreen = owner.screens[1]
	for shape in [ScreenPlacementGrid.Shape.ORIGINAL, ScreenPlacementGrid.Shape.SPHERE]:
		owner.settings.grid_mode_enabled = shape != ScreenPlacementGrid.Shape.ORIGINAL
		owner.settings.placement_grid_shape = shape
		await _place()
		var corner: Vector3 = screen.corner_handles[1].global_position
		var pinned := screen.to_global(screen.corner_surface_point(2))
		_aim(corner)
		var start := owner.hand_raycast.global_transform
		owner.grabbed_corner_screen = screen
		owner.grabbed_corner_idx = 1
		for i in 3: _held_frame(true)
		assert(hands.tab_drag_stick() == [true, true])
		var from := roundf(screen.mesh_size.x * 10.0) / 10.0
		var aspect := screen.mesh_size.x / screen.mesh_size.y
		for i in 9: _flick(1.0, true)
		_held_frame(true)
		assert(is_equal_approx(screen.mesh_size.x, from + 0.9), "%s: %s" % [shape, screen.mesh_size.x])
		assert(hands.tab_drag_title() == "%.1f m wide" % (from + 0.9))
		assert(absf(screen.mesh_size.x / screen.mesh_size.y - aspect) < 0.001)
		var far := screen.to_global(screen.corner_surface_point(2))
		if owner.settings.grid_mode_enabled: assert(far.distance_to(pinned) < 0.02, "The far corner stays")
		else: assert(far.normalized().distance_to(pinned.normalized()) < 0.002, "The far corner stays where it is seen")
		_tremble(true, true, start)
		assert(is_equal_approx(screen.mesh_size.x, from + 0.9), "An unsteady hand leaves it, also on a grid")
		# Dragged on from there, without a jump.
		var last := screen.mesh_size.x
		for i in 60:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, -i * 0.002), Vector3.ZERO) * start
			_held_frame(true)
			assert(absf(screen.mesh_size.x - last) < 0.2)
			last = screen.mesh_size.x
		assert(last > from + 1.2)
		hands.trigger = false
		hands.handle_corner_resize()
		assert(owner.grabbed_corner_idx == -1 and hands.tab_drag_stick().is_empty())
	owner.settings.grid_mode_enabled = false

## As near, far, small and large as a screen can be, by the thumbstick and by hand.
func _test_limits() -> void:
	var screen: VRScreen = owner.screens[1]
	for trigger in [true, false]:
		for case in [[Vector2(8, 4.5), 2.0, 10.0], [Vector2(1, 0.5625), 1.0, 4.0]]:
			screen.mesh_size = case[0]
			var start := await _take(screen, trigger)
			# Off its limits at 7 m, the small one stays until it is brought nearer.
			_flick(1.0, false, trigger)
			assert(_away(screen) >= 6.99)
			assert(hands.tab_drag_stick() == [case[2] > 7.0, true])
			_flick_to_the_end(-1.0, false, trigger)
			assert(is_equal_approx(_away(screen), case[1]) and hands.tab_drag_stick() == [true, false], "%s" % _away(screen))
			for i in 60:
				owner.hand_raycast.global_transform = start.translated_local(Vector3(0, 0, i * 0.005))
				_frame(trigger, not trigger)
			assert(_away(screen) > case[1] - 0.001, "Nor by hand: %s" % _away(screen))
			_flick_to_the_end(1.0, false, trigger)
			assert(is_equal_approx(_away(screen), case[2]) and hands.tab_drag_stick() == [false, true], "%s" % _away(screen))
			_let_go()
	screen.mesh_size = Vector2(8, 4.5)
	for way in [-1.0, 1.0]:
		await _place()
		_aim(screen.corner_handles[1].global_position)
		var start := owner.hand_raycast.global_transform
		owner.grabbed_corner_screen = screen
		owner.grabbed_corner_idx = 1
		for i in 3: _held_frame(true)
		var limits := ReachLimit.width_limits(16.0 / 9.0, 7.0)
		var limit := limits.x if way < 0.0 else limits.y
		_flick_to_the_end(way, true)
		assert(absf(screen.mesh_size.x - limit) < 0.01, "%s, not %s" % [screen.mesh_size.x, limit])
		assert(hands.tab_drag_stick() == [way < 0.0, way > 0.0])
		for i in 60:
			owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, -way * i * 0.01), Vector3.ZERO) * start
			_held_frame(true)
		assert(screen.mesh_size.x > limits.x - 0.01 and screen.mesh_size.x < limits.y + 0.01, "Nor by hand: %s" % screen.mesh_size.x)
		hands.trigger = false
		hands.handle_corner_resize()
		assert(screen.corner_limits == Vector2.ZERO)
		screen.mesh_size = Vector2(8, 4.5)

## It doesn't also scroll what is behind, until it is back in the middle.
func _test_scroll() -> void:
	owner.stream_backend.scrolls = 0
	owner.grabbed_node = owner.screens[0]
	hand.stick.y = 1.0
	hands.handle_scroll()
	owner.grabbed_node = null
	hands.handle_scroll()
	assert(owner.stream_backend.scrolls == 0)
	hand.stick.y = 0.0
	hands.handle_scroll()
	hand.stick.y = 1.0
	hands.handle_scroll()
	assert(owner.stream_backend.scrolls == 1, "Then as before")
	hand.stick.y = 0.0

func _test_label() -> void:
	var pointers := CompositionPointerLayers.new()
	pointers.cursor_viewport = SubViewport.new()
	pointers.cursor_viewport.size = Vector2i(64, 64)
	root.add_child(pointers.cursor_viewport)
	pointers.cursor_layer = OpenXRCompositionLayerQuad.new()
	owner.add_child(pointers.cursor_layer)
	pointers._build_drag_art()
	assert(pointers.show_drag(Vector3(0, 1, -2), Vector3.UP, "7.0 m away", [true, false]))
	assert(pointers._drag_arrows.visible and pointers._drag_stick == [true, false])
	var panel: Rect2 = pointers._drag_label.get_parent().get_rect()
	assert(panel.encloses(pointers._drag_arrows.get_rect()))
	pointers.show_drag(Vector3(0, 1, -2), Vector3.UP, "A tab")
	assert(not pointers._drag_arrows.visible)
	# GLES flips clip rectangles in a layer's viewport: clipped text was invisible on the headset.
	for node: Control in pointers._drag_root.find_children("*", "Control", true, false):
		assert(not node.clip_contents and not (node is Label and node.clip_text), "%s is not clipped" % node.name)
	pointers.show_drag(Vector3(0, 1, -2), Vector3.UP, "A very long tab title ".repeat(8), [true, true])
	await process_frame
	assert(pointers._drag_label.get_parent().get_rect().is_equal_approx(panel), "A long title doesn't widen the label")
	pointers.cursor_viewport.free()

## A held screen's label lies along it, however it is turned; a tab's faces the viewer.
func _test_angle() -> void:
	var pointers := CompositionPointerLayers.new()
	pointers.cursor_viewport = SubViewport.new()
	root.add_child(pointers.cursor_viewport)
	pointers.cursor_layer = OpenXRCompositionLayerQuad.new()
	owner.add_child(pointers.cursor_layer)
	pointers._build_drag_art()
	var layer: Node3D = pointers.cursor_layer
	var viewer := Vector3.ZERO
	assert(hands.tab_drag_angle() == null)
	await _place()
	var screen: VRScreen = owner.screens[1]
	owner.grabbed_node = screen
	screen.global_basis = screen.global_basis * Basis.from_euler(Vector3(0.3, 0.4, 0.2))
	var point: Vector3 = hands.tab_drag_point()
	assert(pointers.show_drag(point, viewer, "x", [], hands.tab_drag_angle()))
	assert(layer.global_basis.orthonormalized().is_equal_approx(screen.global_basis.orthonormalized()), "Parallel to the screen")
	var above: float = (CompositionPointerLayers.DRAG_SIZE.y - CompositionPointerLayers.DRAG_DOT_PX) * 0.5 \
		* layer.get_quad_size().x / CompositionPointerLayers.DRAG_SIZE.x
	assert((layer.global_position + layer.global_basis.y.normalized() * above).distance_to(point) < 0.003, "The dot stays on the bar")
	# From behind it would not be seen: it faces the viewer instead.
	var behind := point - screen.global_basis.z.normalized() * 2.0
	pointers.show_drag(point, behind, "x", [], hands.tab_drag_angle())
	assert(layer.global_basis.z.normalized().dot((behind - point).normalized()) > 0.99)
	owner.grabbed_node = null
	# On a sphere a corner's label follows the curve there.
	await _place()
	screen.curvature = 2
	screen.surface = ScreenPlacementGrid.Shape.SPHERE
	screen.placement_radius = 7.0
	screen.surface_on_cap = true
	assert(screen.on_sphere())
	owner.grabbed_corner_screen = screen
	owner.grabbed_corner_idx = 1
	var angle: Basis = hands.tab_drag_angle()
	var centre := screen.to_global(Vector3(0, 0, screen.sphere_r()))
	assert(angle.is_equal_approx(angle.orthonormalized()) and angle.determinant() > 0.0)
	assert(angle.z.dot((centre - hands.tab_drag_point()).normalized()) > 0.999)
	owner.grabbed_corner_idx = -1
	owner.grabbed_corner_screen = null
	pointers.cursor_viewport.free()
