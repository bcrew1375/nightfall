extends "res://test/test_top_grab_bar.gd"
## A screen's distance and direction are measured from where the viewer last recentred,
## so the same numbers put it in the same place, wherever they are meanwhile.

const Centre = preload("res://src/workspace_stability.gd")

class Hand extends Node3D:
	var stick := Vector2.ZERO
	func get_vector2(_name) -> Vector2: return stick
	func get_float(_name) -> float: return 0.0

class LayerComp extends Routing.Comp:
	func update_layer_size(): pass

class Saving extends StateManager:
	var saves := 0
	func save_state() -> void: saves += 1

class Toast extends RefCounted:
	func show(_text, _camera, _seconds): pass

class CentreOwner extends Owner:
	var _startup_reposition := -1
	var _ui_has_saved_offset := false
	var screen_mesh: VRScreen
	var xr_origin := Node3D.new()
	var workspace_follow = null
	var xr_interaction = null
	var composition_toast := Toast.new()
	func _sync_composition_panels(): pass
	func _set_ui_position(): pass

var hand: Hand
var stability: WorkspaceStability

func _make_owner() -> Owner: return CentreOwner.new()

func _run() -> void:
	_test_words()
	await _set_up()
	owner.comp = LayerComp.new()
	owner.comp.in_use = true
	owner.add_child(owner.xr_origin)
	hand = Hand.new()
	owner.add_child(hand)
	owner.right_hand = hand
	owner.state_manager = null
	stability = WorkspaceStability.new(owner)
	owner.workspace_stability = stability
	await _test_leaning()
	await _test_walked_past()
	await _test_moments()
	await _test_whole_workspace_moves()
	_test_saved()
	_test_old_layout()
	await _test_carried()
	await _test_gripped()
	_test_new_beside()
	_test_curve()
	owner.free()
	print("All fixed centre tests passed")
	quit()

## The label: metres, then which way, leaving out what is zero.
func _test_words() -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.5), Vector3(1, 1.2, 2))
	for case in [[Vector3(0, 0, -7), "7.0 m\nstraight ahead"], [Vector3(7, 0, -7), "9.9 m\n45° right"], [Vector3(-7, 0, -7), "9.9 m\n45° left"],
			[Vector3(0, 1, -1), "1.4 m\n45° up"], [Vector3(0, -1, -1), "1.4 m\n45° down"], [Vector3(0, 0, 3), "3.0 m\n180° right"],
			[Vector3(0.001, 0, -7), "7.0 m\nstraight ahead"], [Basis(Vector3.UP, deg_to_rad(-35)) * Basis(Vector3.RIGHT, deg_to_rad(5)) * Vector3(0, 0, -7), "7.0 m\n35° right · 5° up"]]:
		assert(XRInteraction.place_label(Centre.direction_from(at, at * case[0])) == case[1], "%s: %s" % [case, XRInteraction.place_label(Centre.direction_from(at, at * case[0]))])
	assert(Centre.direction_from(at, at.origin) == Vector3.ZERO)
	# The longest there is fits the label, arrows and all.
	var pointers := CompositionPointerLayers.new()
	pointers.cursor_viewport = SubViewport.new()
	root.add_child(pointers.cursor_viewport)
	pointers.cursor_layer = OpenXRCompositionLayerQuad.new()
	root.add_child(pointers.cursor_layer)
	pointers._build_drag_art()
	var title := "10.0 m\n135° right · 45° down"
	pointers.show_drag(Vector3(0, 1, -2), Vector3.UP, title, [true, true])
	var label := pointers._drag_label
	var panel := label.get_parent() as PanelContainer
	panel.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var font := label.get_theme_font("font")
	var needs := font.get_multiline_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size"))
	assert(needs.x <= label.size.x and label.get_minimum_size().y <= label.size.y, "%s in %s" % [needs, label.size])
	assert(panel.size.is_equal_approx(Vector2(CompositionPointerLayers.DRAG_SIZE.x - 32, CompositionPointerLayers.DRAG_SIZE.y - CompositionPointerLayers.DRAG_DOT_PX - 20)), "Nor does it grow: %s" % panel.size)
	assert(pointers._drag_arrows.position.x >= CompositionPointerLayers.DRAG_MARGIN)
	for letter in "°·": assert(font.has_char(letter.unicode_at(0)), "The headset can draw %s" % letter)
	pointers.show_drag(Vector3(0, 1, -2), Vector3.UP, "A tab")
	assert(label.get_theme_font_size("font_size") == 40)
	pointers.cursor_viewport.free()
	pointers.cursor_layer.free()

func _from_centre(screen: VRScreen) -> Vector3: return Centre.direction_from(Centre.centre_of(owner), screen.global_position)

func _fresh(size := Vector2(4, 2.25)) -> void:
	stability.centre = null
	stability.chosen_distance = 0.0
	owner.xr_camera.global_transform = Transform3D.IDENTITY
	owner.settings.grid_mode_enabled = false
	owner.state_manager = Routing.State.new()
	for screen: VRScreen in owner.screens:
		owner.placement_grid._leave_surface(screen)
		screen.remove_meta(&"placement_grid_owned")
		screen.grid_mode = false
		screen.curvature = 0
		screen.mesh_size = size
		screen.apply_curvature()
	await _place()
	stability.set_centre(owner.xr_camera.global_transform)

func _aim_from(from: Vector3, at: Vector3) -> void:
	owner.hand_raycast.global_transform = Transform3D(Basis.looking_at(at - from), from)

## Takes `screen` by its bar with the hand at `from`.
func _take_from(from: Vector3, screen: VRScreen, trigger := true) -> Transform3D:
	_aim_from(from, screen.grab_bar.global_position)
	for i in 20: _frame()
	for i in 2: await physics_frame
	for i in 2: _frame(trigger, not trigger)
	assert(owner.grabbed_node == screen)
	return owner.hand_raycast.global_transform

func _flick(up: float, trigger := true) -> void:
	for y in [0.0, up, 0.0]:
		hand.stick.y = y
		_frame(trigger, not trigger)

## Leaning, or standing up and walking about, changes neither the number nor where the
## thumbstick and the hand put the screen.
func _test_leaning() -> void:
	for screen: VRScreen in owner.screens:
		for trigger in [true, false]:
			var ended := []
			for viewer in [Vector3.ZERO, Vector3(0.4, -0.2, 0.3), Vector3(-2, 0.5, -3), Vector3(3, 0, 4)]:
				await _fresh()
				owner.xr_camera.global_transform = Transform3D(Basis(Vector3.UP, 1.3), viewer)
				var start := await _take_from(Vector3.ZERO, screen, trigger)
				var title := hands.tab_drag_title()
				assert(title.begins_with("7.0 m\n"), title)
				owner.xr_camera.global_position += Vector3(0.5, 0.1, 0.2)
				assert(hands.tab_drag_title() == title, "The same after leaning")
				for i in 8: _flick(-1.0, trigger)
				assert(is_equal_approx(_from_centre(screen).x, 6.2) and hands.tab_drag_title().begins_with("6.2 m\n"), hands.tab_drag_title())
				for i in 30:
					owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, i * 0.01), Vector3.ZERO) * start
					_frame(trigger, not trigger)
				_let_go()
				assert(absf(_from_centre(screen).x - 6.2) < 0.001)
				ended.append(screen.global_transform)
			for pose: Transform3D in ended: assert(pose.origin.distance_to(ended[0].origin) < 0.02, "%s" % [ended])
	# A corner makes it larger round the centre, too.
	for viewer in [Vector3.ZERO, Vector3(-2, 0.5, -3)]:
		await _fresh()
		var screen: VRScreen = owner.screens[1]
		owner.xr_camera.global_position = viewer
		var at := screen.to_global(screen.corner_surface_point(1))
		screen.begin_corner_resize()
		for i in 30: screen.apply_corner_resize(Vector3.ZERO, (Basis(Vector3.UP, -i * 0.005) * at).normalized(), 1, 16.0 / 9.0)
		screen.end_corner_resize()
		assert(screen.mesh_size.x > 4.5 and absf(_from_centre(screen).x - 7.0) < 0.001, "%s" % _from_centre(screen))
		assert(screen.global_basis.z.normalized().dot(-screen.global_position.normalized()) > 0.9999, "Facing the centre")

## Having walked past a screen, behind it, or out beyond how far away it is, taking hold of it
## doesn't throw it to the other side.
func _test_walked_past() -> void:
	var taken := []
	for from in [Vector3(0, 0, -5), Vector3(6, 0, -7), Vector3(9, 0.5, -2), Vector3(0.5, 0, 9), Vector3(-5, 0.3, -6), Vector3(-3, 0, 8), Vector3(0.5, 0.2, -11), Vector3(9, 0, -6)]:
		for screen: VRScreen in owner.screens:
			await _fresh()
			var before := screen.global_transform
			if absf(screen.global_basis.z.dot(from - screen.global_position)) < 1.0: continue
			owner.xr_camera.global_position = from
			_aim_from(from, screen.grab_bar.global_position)
			owner.hand_raycast.force_raycast_update()
			if PointerTarget.resolve(owner.hand_raycast.get_collider()).screen != screen: continue # Behind the other.
			taken.append(from)
			var start := await _take_from(from, screen)
			var last := screen.global_position
			assert(last.distance_to(before.origin) < 0.05, "From %s: %s, was %s" % [from, last, before.origin])
			for i in 20:
				owner.hand_raycast.global_transform = start * Transform3D(Basis(Vector3.UP, i * 0.002), Vector3.ZERO)
				_frame(true)
				assert(screen.global_position.distance_to(last) < 1.0, "From %s: a jump of %s" % [from, screen.global_position.distance_to(last)])
				last = screen.global_position
			assert(absf(_from_centre(screen).x - 7.0) < 0.001)
			_let_go()
	assert(taken.size() >= 7 and Vector3(0.5, 0.2, -11) in taken, "%s" % [taken])
	# Nor does taking its corner from behind.
	await _fresh()
	var held: VRScreen = owner.screens[0]
	var corner := held.to_global(held.corner_surface_point(1))
	var behind := Vector3(0.5, 0.2, -11)
	held.begin_corner_resize()
	for i in 20:
		held.apply_corner_resize(behind, (corner + Vector3(i * 0.02, 0, 0) - behind).normalized(), 1, 16.0 / 9.0)
		assert(held.mesh_size.x > 3.99 and held.mesh_size.x < 5.0, "%s" % held.mesh_size.x)
	assert(held.mesh_size.x > 4.2)
	held.end_corner_resize()

## Set to the same number from different places, screens are on one sphere.
func _test_moments() -> void:
	await _fresh()
	for i in 2:
		owner.xr_camera.global_position = [Vector3(1, 0.3, 1), Vector3(-1.5, 0, 0.7)][i]
		var screen: VRScreen = owner.screens[1 - i]
		await _take_from(Vector3.ZERO, screen)
		while _from_centre(screen).x > 5.001: _flick(-1.0)
		_let_go()
	# The main one, set last, carried the other in from 5 m. Set again, it is the same.
	owner.xr_camera.global_position = Vector3(0, 1, -1)
	await _take_from(Vector3.ZERO, owner.screens[1])
	while _from_centre(owner.screens[1]).x < 4.999: _flick(1.0)
	_let_go()
	for screen in owner.screens: assert(absf(_from_centre(screen).x - 5.0) < 0.001, "%s" % _from_centre(screen))

## Recentring, Reset, Pin and the headset's own corrections keep every number; the
## first two put the main screen straight ahead.
func _test_whole_workspace_moves() -> void:
	for grid in [false, true]:
		for how in ["recentre", "reset", "pin", "origin"]:
			await _fresh()
			owner.state_manager = Saving.new(owner)
			var primary: VRScreen = owner.screens[0]
			var other: VRScreen = owner.screens[1]
			for i in 2:
				var turn := Basis(Vector3.UP, 0.3 - 0.8 * i) * Basis(Vector3.RIGHT, 0.0 if grid else 0.1)
				owner.screens[i].global_transform = Transform3D(turn, turn * Vector3(0, 0, -6.0 - 2.0 * i))
			if grid:
				owner.settings.grid_mode_enabled = true
				owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
				owner.placement_grid.reshape()
				owner.placement_grid.drag(other, 0.016)
				other.grid_mode = true
			var before := [_from_centre(primary), _from_centre(other)]
			# Having walked off and turned round.
			var viewer := Transform3D(Basis(Vector3.UP, 2.0), Vector3(1.5, 1.4, -2.0))
			owner.xr_camera.global_transform = viewer
			match how:
				"recentre": stability._recentre(Transform3D.IDENTITY, viewer, Transform3D(Basis(), Vector3(0, 1.4, 0)))
				"reset": stability.reset_to_viewer()
				"origin": stability.move_workspace(Transform3D(Basis(Vector3.UP, 0.7), Vector3(1, 0.2, 3)), "test")
				"pin": WorkspaceFollow.new(owner)._move(Transform3D(Basis(Vector3.UP, 0.7), Vector3(1, 0, 3)))
			var after := [_from_centre(primary), _from_centre(other)]
			for i in 2: assert(absf(after[i].x - before[i].x) < 0.002, "%s, grid %s, screen %d: %s, was %s" % [how, grid, i, after[i], before[i]])
			assert(absf(wrapf(after[1].y - after[0].y - before[1].y + before[0].y, -180, 180)) < 0.6, "%s: %s, was %s" % [how, after, before])
			if how in ["recentre", "reset"]:
				assert(absf(after[0].y) < 0.01, "The main one is straight ahead: %s" % after[0])
				var eyes: Vector3 = Vector3(0, 1.4, 0) if how == "recentre" else viewer.origin
				assert(stability.centre.origin.is_equal_approx(eyes), "From here on")
			else:
				for i in 2: assert(after[i].is_equal_approx(before[i]), "%s: %s, was %s" % [how, after, before])
	# With a screen in hand nothing moves, nor does the centre.
	var centre: Transform3D = stability.centre
	owner.grabbed_node = owner.screens[0]
	stability._recentre(Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D(Basis(), Vector3(0, 1, 0)))
	assert(stability.centre == centre)
	owner.grabbed_node = null

## The centre is saved with the layout. An older layout has none: it was laid out round
## whoever its main screen faces.
func _test_saved() -> void:
	var at := Centre.level_viewer(Transform3D(Basis(Vector3.UP, 1.1) * Basis(Vector3.RIGHT, 0.4), Vector3(0.3, 1.3, -0.8)))
	stability.centre = at
	var file := ConfigFile.new()
	file.set_value("pc", "screen_centre", stability.save_centre())
	var loaded := ConfigFile.new()
	assert(loaded.parse(file.encode_to_text()) == OK)
	var next := WorkspaceStability.new(owner)
	assert(next.save_centre() == [])
	next.restore_centre(loaded.get_value("pc", "screen_centre"))
	assert(next.centre.is_equal_approx(at), str(next.centre))
	owner.primary_screen.global_transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(-3, 1, -9))
	owner.primary_screen.own_turn = Quaternion.IDENTITY
	stability.centre = Transform3D.IDENTITY
	for saved in [[], null, "x", [1, 2], ["a", 0, 0, 0, 0, 0, 1], [NAN, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0], [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]]:
		stability.centre = Transform3D.IDENTITY
		stability.restore_centre(saved)
		var from := _from_centre(owner.primary_screen)
		assert(absf(from.x - Vector3(-3, 1, -9).length()) < 0.001 and absf(from.y) < 0.01 and absf(from.z) < 0.01, "%s: %s" % [saved, from])
	owner.primary_screen.global_position = Vector3(0, 0, -30)
	stability.centre = Transform3D.IDENTITY
	stability.restore_centre([])
	assert(is_equal_approx(_from_centre(owner.primary_screen).x, 10.0))

## As read from a headset on 2026-12-29: a 14 m main screen 10 m away on a sphere
## of 27.9 m, with another 12.3 m away on it. It comes back within 10 m, on a 10 m sphere,
## as far along the grid as it was.
func _test_old_layout() -> void:
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	var grid := owner.placement_grid
	for way in ["load", "add"]:
		owner.settings.grid_mode_enabled = true
		owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
		owner.settings.placement_grid_curve = 0
		stability.centre = Transform3D.IDENTITY
		for screen: VRScreen in owner.screens: grid._leave_surface(screen)
		primary.mesh_size = Vector2(14.17, 7.97)
		other.mesh_size = Vector2(8.0, 4.5)
		for screen: VRScreen in owner.screens:
			screen.curvature = 2
			screen.own_turn = Quaternion.IDENTITY
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -10))
		primary.surface = ScreenPlacementGrid.Shape.SPHERE
		primary.surface_on_cap = true
		primary.placement_radius = 27.93
		grid._radius_key = []
		# Laid there as the older version did, with no limit.
		var spot := Vector3(11.5, 0.6, 0)
		var info := ScreenPlacementGrid.band(spot.y, 4.5, 27.93, 0.0)
		grid._set_surface(other, ScreenPlacementGrid.Shape.SPHERE, 27.93, grid._band_state(spot.y, 4.5, 27.93, ScreenPlacementGrid.Shape.SPHERE))
		other.global_transform = grid.anchor() * ScreenPlacementGrid.band_transform(spot.x, spot.y, info, 27.93, 0.0)
		other.set_meta(&"placement_grid_owned", true)
		assert(grid.distance(other) > 12.0 and grid.screen_centre(other).distance_to(spot) < 0.01)
		var state := Saving.new(owner)
		if way == "load":
			grid.limit_radius()
		else:
			primary.placement_radius = 10.0
			grid._radius_key = []
			grid.refit(other)
		for screen: VRScreen in owner.screens: state.keep_in_reach(screen)
		assert(primary.global_position.is_equal_approx(Vector3(0, 0, -10)) and is_equal_approx(primary.placement_radius, 10.0))
		assert(is_equal_approx(other.placement_radius, 10.0) and grid.screen_centre(other).distance_to(spot) < 0.01, "%s: %s" % [way, grid.screen_centre(other)])
		assert(absf(grid.distance(other) - 10.0) < 0.05, "%s: %s" % [way, grid.distance(other)])
		assert(roundf(_from_centre(other).x * 10.0) == 100.0)
	# One laid out of reach on the same surface comes back along it.
	var out := grid._band_state(0.0, 4.5, 10.0, ScreenPlacementGrid.Shape.SPHERE)
	primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -7))
	grid._set_surface(other, ScreenPlacementGrid.Shape.SPHERE, 10.0, out)
	other.global_transform = grid.anchor() * ScreenPlacementGrid.band_transform(28.0, 0.0, out.info, 10.0, 0.0)
	assert(grid.distance(other) > 11.0)
	Saving.new(owner).keep_in_reach(other)
	assert(absf(grid.distance(other) - 10.05) < 0.01 and absf(grid.screen_centre(other).y) < 0.01 and other.on_surface(), str(grid.distance(other)))
	# Nothing slides, drops or shows further off either, all the way round behind.
	primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -7))
	for step in 40:
		var along := Vector3(-31.0 + step * 1.6, 0.4 * (step % 5), 0)
		grid._place(other, along, ScreenPlacementGrid.Shape.SPHERE, 10.0)
		assert(grid.distance(other) < 10.05, "%s: %s" % [along, grid.distance(other)])
		assert(grid.surface_preview(along, other.mesh_size, 2).screen.is_equal_approx(other.global_transform), "The outline shows where")
	for screen: VRScreen in owner.screens: grid._leave_surface(screen)

## Carried along by the main screen: a loose one stops at 10 m. One on the grid stays in
## its place on it, so there the main one stops, and its arrow goes dim.
func _test_carried() -> void:
	await _fresh()
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	var turn := Basis(Vector3.UP, -0.9)
	other.global_transform = Transform3D(turn, turn * Vector3(0, 0, -9.5))
	for i in 2: await physics_frame
	await _take_from(Vector3.ZERO, primary)
	assert(hands.tab_drag_stick() == [true, true])
	for i in 100: _flick(1.0)
	assert(is_equal_approx(_from_centre(primary).x, 10.0) and hands.tab_drag_stick() == [false, true])
	assert(is_equal_approx(_from_centre(other).x, 10.0), "%s" % _from_centre(other))
	_let_go()

	await _fresh()
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	owner.placement_grid.reshape()
	var r: float = owner.placement_grid.radius()
	assert(r == 10.0)
	owner.placement_grid._place(other, Vector3(13.0, 0, 0), ScreenPlacementGrid.Shape.SPHERE, r)
	other.set_meta(&"placement_grid_owned", true)
	other.grid_mode = true
	var spot: Vector3 = owner.placement_grid.screen_centre(other)
	for i in 2: await physics_frame
	await _take_from(Vector3.ZERO, primary)
	var ends := []
	for way in [-1.0, 1.0]:
		for i in 100: _flick(way)
		assert(_from_centre(other).x < 10.05, "%s" % _from_centre(other))
		assert(owner.placement_grid.screen_centre(other).distance_to(spot) < 0.01, "Still in its place on the grid")
		assert(hands.tab_drag_stick()[1 if way < 0.0 else 0] == false)
		ends.append(_from_centre(primary).x)
	assert(ends[0] > 3.0 and ends[0] < 6.9 and ends[1] > 9.99, str(ends))
	_let_go()

## The grip turns the main screen and its grid as one piece, which is brought nearer
## when a part of it would be too far away.
func _test_gripped() -> void:
	await _fresh()
	var primary: VRScreen = owner.screens[0]
	var other: VRScreen = owner.screens[1]
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	owner.placement_grid.reshape()
	owner.placement_grid._place(other, Vector3(7.0, 0, 0), ScreenPlacementGrid.Shape.SPHERE, 10.0)
	other.set_meta(&"placement_grid_owned", true)
	other.grid_mode = true
	for i in 2: await physics_frame
	var together := primary.global_transform.affine_inverse() * other.global_transform
	# From close by, so that turning the hand swings the far one out.
	var start := await _take_from(Vector3(0, -1, -5), primary, false)
	var free := 0.0
	for i in 40:
		owner.hand_raycast.global_transform = start * Transform3D(Basis(Vector3.UP, i * 0.02), Vector3.ZERO)
		_frame(false, true)
		free = maxf(free, _from_centre(other).x)
		for screen in owner.screens: assert(_from_centre(screen).x < 10.05, "%s" % _from_centre(screen))
		assert((primary.global_transform.affine_inverse() * other.global_transform).is_equal_approx(together), "One piece")
	assert(free > 9.9, "It would have gone further: %s" % free)
	_let_go()

## A new or dropped screen beside a wide one 10 m away, with Grid Mode off.
func _test_new_beside() -> void:
	owner.settings.grid_mode_enabled = false
	stability.centre = Transform3D.IDENTITY
	var state := Saving.new(owner)
	var other: VRScreen = owner.screens[1]
	owner.placement_grid._leave_surface(other)
	other.global_position = Vector3(12, 0, -6)
	other.grid_mode = true
	state.keep_in_reach(other)
	assert(other.global_position.is_equal_approx(Vector3(12, 0, -6).normalized() * 10.0))
	# The Original grid's slots are where they are.
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.ORIGINAL
	other.global_position = Vector3(12, 0, -6)
	state.keep_in_reach(other)
	assert(other.global_position == Vector3(12, 0, -6))
	owner.settings.grid_mode_enabled = false

## Grid Curve bends the surface as it did before it stopped at 10 m, both ways.
func _test_curve() -> void:
	var primary: VRScreen = owner.screens[0]
	var grid := owner.placement_grid
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	for case in [[4.0, 5.0], [5.0, 8.0], [10.0, 28.0]]:
		owner.settings.placement_grid_curve = 0
		grid._leave_surface(primary)
		primary.global_transform = Transform3D(Basis(), Vector3(0, 0, -case[0]))
		grid._radius_key = []
		assert(is_equal_approx(grid.radius(), minf(case[1], 10.0)))
		for percent in [0, 30, 100, 60, 10, 0, 100, 0]:
			grid.set_curve(percent)
			var asked: float = case[1] * ScreenPlacementController.curve_factor(percent) / ScreenPlacementController.LOOSEST_CURVE
			assert(absf(primary.placement_radius - minf(asked, 10.0)) < 0.01, "%s at %d%%: %s, not %s" % [case, percent, primary.placement_radius, asked])
	grid._leave_surface(primary)
