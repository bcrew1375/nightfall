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
	var workspace_stability := Stability.new()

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
	for case in [[7.03, 1, 7.1], [7.07, 1, 7.2], [7.03, -1, 6.9], [9.95, 1, 10.0], [10.0, 1, 10.0], [0.32, -1, 0.3], [12.0, 1, 12.0], [12.0, -1, 11.9]]:
		assert(is_equal_approx(StickSteps.stepped(case[0], case[1], 0.3, 10.0), case[2]), str(case))

## Pushes the stick for one step and lets it back.
func _flick(up: float, corner := false, trigger := true) -> void:
	for y in [0.0, up, 0.0]:
		hand.stick.y = y
		_held_frame(corner, trigger)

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
	await _test_corner()
	_test_scroll()
	_test_label()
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
			assert(hands.tab_drag_title() == "7.1 m away")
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
		for case in [[0, true, true], [0, false, true], [1, false, true], [1, true, false]]:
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
		assert(screen.to_global(screen.corner_surface_point(2)).distance_to(pinned) < 0.02, "The far corner stays")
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
	pointers.cursor_viewport.free()
