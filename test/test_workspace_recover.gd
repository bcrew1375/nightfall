extends SceneTree

# After waking or the headset relocating, the primary screen comes back in
# front of the viewer if it ended up out of view, far off or turned away.

class FakeComp:
	var in_use := false

class BareScreen extends VRScreen:
	func _ready() -> void: pass
	var reshaped := 0
	func apply_curvature() -> void: reshaped += 1
	func update_corner_positions() -> void: pass
	func update_bezel_size() -> void: pass
	func update_shortcut_positions() -> void: pass

class FakeState:
	var saves := 0
	var remembered_placements := {}
	func save_state() -> void: saves += 1

class FakeToast:
	var shown := ""
	func show(text: String, _camera, _seconds: float) -> void: shown = text

class FakePlacedState extends StateManager:
	var saves := 0
	func save_state() -> void: saves += 1

class FakeKeyboard extends Node3D:
	var resets := 0
	func reset_position() -> void: resets += 1
	func _place_default() -> void: resets += 1
	func _save_offset() -> void: resets += 1

class FakeMain extends Node3D:
	var is_xr_active := true
	var _startup_reposition := -1.0
	var xr_camera: Camera3D
	var primary_screen: VRScreen
	var screens: Array[VRScreen] = []
	var ui_panel_3d = null
	var virtual_keyboard = null
	var state_manager = null
	var workspace_follow = null
	var xr_origin: Node3D
	var environment_manager = null
	var placement_grid = null
	var _ui_has_saved_offset := false
	var grabbed_node = null
	var settings := AppSettings.new()
	var xr_interaction = null
	var comp := FakeComp.new()
	func _log(_text: String) -> void: pass
	func _sync_composition_panels() -> void: pass
	var composition_toast := FakeToast.new()
	var placed_ui := 0
	func _set_ui_position() -> void: placed_ui += 1

## Starts with the welcome screen 2.16 m away, loads a layout whose screen is
## `saved` metres away, then runs the check made after waking. Returns where
## the screen ends up.
func _wake_after_restore(saved: float, width: float, usual: float) -> float:
	var main := FakeMain.new()
	root.add_child(main)
	main.xr_camera = Camera3D.new()
	main.add_child(main.xr_camera)
	var screen := BareScreen.new()
	screen.main = main
	main.add_child(screen)
	main.primary_screen = screen
	main.screens.append(screen)
	screen.mesh_size = Vector2(2.24, 1.26)
	screen.global_position = Vector3(0, 0, -2.16)
	var stability := WorkspaceStability.new(main)
	assert(is_equal_approx(stability.usual_distance(), 2.16))
	stability.note_resumed()
	screen.mesh_size = Vector2(width, width * 9 / 16)
	screen.global_position = Vector3(0, 0, -saved)
	stability.bring_restored_into_view(usual)
	# Saving now must not take a distance that hasn't been checked yet.
	assert(is_equal_approx(stability.usual_distance(), usual if usual > 0.0 else WorkspaceStability.reset_distance(width)))
	stability.bring_into_view("waking", "", false, true)
	var distance := -screen.global_position.z
	# A reset goes to the distance typed for the screen, or one that suits its size.
	assert(is_equal_approx(stability.reset_target(), WorkspaceStability.reset_distance(width)))
	stability.bring_restored_into_view(usual, 8.0)
	assert(stability.reset_target() == 8.0)
	main.free()
	return distance

## A screen at `pos` facing the point `toward` (its +Z faces the viewer).
func _screen(pos: Vector3, toward: Vector3) -> Transform3D:
	var back := toward - pos
	return Transform3D(Basis(Vector3.UP, atan2(back.x, back.z)), pos)

func _init():
	_run.call_deferred()

## Moving the screens must be quick: a late frame shows them jump. A curve that
## still fits isn't rebuilt, and saving waits.
func _check_quick_move() -> void:
	var main := FakeMain.new()
	root.add_child(main)
	var state := FakeState.new()
	main.state_manager = state
	var screen := BareScreen.new()
	screen.main = main
	main.add_child(screen)
	main.screens.append(screen)
	screen.curvature = 1
	screen.placement_radius = 8.0
	screen.built_radius = screen.get_cylinder_radius()
	var stability := WorkspaceStability.new(main)
	stability.move_workspace(Transform3D(Basis(), Vector3(1, 0, 0)), "test")
	assert(is_equal_approx(screen.global_position.x, 1.0))
	assert(screen.reshaped == 0 and state.saves == 0)
	stability.save_if_due(Time.get_ticks_msec())
	assert(state.saves == 0)
	stability.save_if_due(Time.get_ticks_msec() + WorkspaceStability.SAVE_DELAY_MSEC)
	stability.save_if_due(Time.get_ticks_msec() + WorkspaceStability.SAVE_DELAY_MSEC)
	assert(state.saves == 1)
	screen.built_radius *= 0.5
	stability.move_workspace(Transform3D.IDENTITY, "test")
	assert(screen.reshaped == 1)
	main.free()

## Left ☰ goes by what is really level, also when the headset's own
## space is tilted from holding the Meta button while looking up.
func _check_level() -> void:
	for pitch in [-90.0, -89.0, -40.0, 0.0, 40.0, 89.0, 90.0]:
		var basis := Basis(Vector3.UP, deg_to_rad(70.0)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Basis(Vector3.BACK, deg_to_rad(8.0 if absf(pitch) < 80.0 else 0.0))
		var level := WorkspaceStability.level_viewer(Transform3D(basis, Vector3(1, 1.2, 2)))
		assert(level.is_equal_approx(Transform3D(Basis(Vector3.UP, deg_to_rad(70.0)), Vector3(1, 1.2, 2))), str(pitch))
	# The screen leans sideways with the head, so it looks straight to the viewer.
	for roll in [-90.0, -20.0, -2.0, 0.0, 2.0, 20.0, 90.0]:
		var wanted: float = deg_to_rad(roll) if absf(roll) > 3.0 else 0.0
		for pitch in [-40.0, 0.0, 40.0]:
			var viewer := Transform3D(Basis(Vector3.UP, 1.2) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) * Basis(Vector3.BACK, deg_to_rad(roll)), Vector3(1, 1.2, 2))
			assert(absf(WorkspaceStability.head_roll(viewer) - wanted) < 0.001, str([roll, pitch]))
			# The same in a tilted space.
			var tilted := Basis(Vector3.RIGHT, -0.7)
			assert(absf(WorkspaceStability.head_roll(Transform3D(tilted, Vector3.ZERO) * viewer, tilted * Vector3.UP) - wanted) < 0.001)
			if wanted == 0.0: continue
			var primary := WorkspaceStability.gaze_pose(viewer, 8.0)
			var moved := WorkspaceStability.reset_delta(primary, viewer, 8.0 * cos(deg_to_rad(pitch)), 8.0 * sin(deg_to_rad(pitch)), deg_to_rad(pitch), WorkspaceStability.head_roll(viewer)) * primary
			assert(moved.basis.is_equal_approx(viewer.basis) and moved.origin.is_equal_approx(primary.origin))
	# Two changes a Quest 3 reported, tilting the space and undoing it.
	var tilt := Transform3D(Basis(Vector3(0.661961, -0.327498, -0.674205), Vector3(-0.095445, 0.855341, -0.509198), Vector3(0.743437, 0.401419, 0.534944)), Vector3.ZERO).affine_inverse()
	var undo := Transform3D(Basis(Vector3(0.649021, -0.095445, 0.75476), Vector3(-0.334383, 0.855341, 0.395702), Vector3(-0.683345, -0.509198, 0.523219)), Vector3.ZERO).affine_inverse()
	var straight := _flat(0, 0, 1.2, 0)
	var up := WorkspaceStability.up_after(Vector3.UP, tilt, straight)
	assert(absf(up.length() - 1.0) < 0.001 and rad_to_deg(up.angle_to(Vector3.UP)) > 30.0)
	assert(WorkspaceStability.up_after(up, undo, straight) == Vector3.UP)
	# A head left pitched after a recentre means the space is level.
	assert(WorkspaceStability.up_after(up, _flat(20, 0, 0, 0), straight * Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3.ZERO)) == Vector3.UP)
	# In a space tilted by looking up 40 degrees, level is 40 degrees down.
	var tilted_up := Basis(Vector3.RIGHT, deg_to_rad(40.0)).inverse() * Vector3.UP
	var ahead := -WorkspaceStability.level_viewer(straight, tilted_up).basis.z
	assert(ahead.is_equal_approx(Vector3(0, -sin(deg_to_rad(40.0)), -cos(deg_to_rad(40.0)))))

func _run():
	_check_quick_move()
	_check_level()
	var camera := Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))  # looking down -Z
	var ahead := _screen(Vector3(0, 1.5, -2), camera.origin)
	# In view, facing, at its usual distance: left alone.
	assert(WorkspaceStability.restore_delta(ahead, camera, 2.0, true) == Transform3D.IDENTITY)
	# Without a usual distance, distance alone doesn't move it.
	var far := _screen(Vector3(0, 1.5, -5), camera.origin)
	assert(WorkspaceStability.restore_delta(far, camera, 0.0, true) == Transform3D.IDENTITY)
	# 5 m away when it was 2 m: back to 2 m, straight ahead, height kept.
	var moved := WorkspaceStability.restore_delta(far, camera, 2.0, true) * far
	assert(moved.origin.is_equal_approx(Vector3(0, 1.5, -2)))
	# A little further than usual is left alone.
	assert(not WorkspaceStability.too_far(2.8, 2.0))
	assert(WorkspaceStability.too_far(3.1, 2.0))
	assert(WorkspaceStability.too_far(4.6, 3.0) and not WorkspaceStability.too_far(4.4, 3.0))
	# Ahead but turned to face sideways: turned back only when facing is checked.
	var sideways := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, 1.5, -2))
	assert(WorkspaceStability.restore_delta(sideways, camera) == Transform3D.IDENTITY)
	var fixed := WorkspaceStability.restore_delta(sideways, camera, 2.0, true) * sideways
	assert(fixed.origin.is_equal_approx(Vector3(0, 1.5, -2)))
	assert(fixed.basis.z.is_equal_approx(Vector3(0, 0, 1)))
	# Behind the viewer: brought round in front, keeping its distance.
	var behind := _screen(Vector3(0, 1.5, 2), camera.origin)
	var round := WorkspaceStability.restore_delta(behind, camera) * behind
	assert(round.origin.is_equal_approx(Vector3(0, 1.5, -2)))
	assert(round.basis.z.is_equal_approx(Vector3(0, 0, 1)))
	# A far screen saved as such stays there, whatever was shown before it loaded.
	assert(is_equal_approx(_wake_after_restore(8.0, 9.4, 7.7), 8.0))
	assert(is_equal_approx(_wake_after_restore(8.0, 5.0, 8.0), 8.0))
	# Saved before the usual distance was: a big screen is meant to be far.
	assert(is_equal_approx(_wake_after_restore(8.0, 9.4, 0.0), 8.0))
	# One left far behind still comes back.
	assert(is_equal_approx(_wake_after_restore(8.0, 2.24, 2.0), 2.0))
	assert(is_equal_approx(_wake_after_restore(8.0, 2.24, 0.0), 2.16))
	_test_recentre()
	_test_own_turns()
	_test_loose_beside_grid()
	_test_hold_menu()
	print("All workspace_recover tests passed")
	quit()

func _flat(yaw_deg: float, x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))

## Holding the Meta button, with what a Quest 3 reported (2026-12-28).
func _test_recentre() -> void:
	# The head was turned -5.7 degrees; after the change it is at the origin.
	var reported := Transform3D(Basis(Vector3(0.99502, 0, -0.099675), Vector3.UP, Vector3(0.099675, 0, 0.99502)), Vector3(-0.009611, 0.006139, 0.00468))
	var before := _flat(-5.72, 0.010131, 1.213672, -0.003557)
	var after := _flat(0, 0, 1.22, 0)
	assert(WorkspaceStability.is_reversed(reported, reported.affine_inverse(), before, after, false), "Horizon OS reports the change the other way round")
	assert(not WorkspaceStability.is_reversed(reported.affine_inverse(), reported, before, after, true), "A runtime that follows OpenXR is taken at its word")
	assert(WorkspaceStability.is_reversed(reported, reported.affine_inverse(), after, after, true), "A pose already in the new origin tells nothing")
	assert(WorkspaceStability.is_at_origin(after) and not WorkspaceStability.is_at_origin(before))
	assert(not WorkspaceStability.is_at_origin(_flat(0, 0.068, 1.15, 0.01)))
	# Turned 40 degrees, then recentred: straight ahead, as far as before and
	# facing the viewer, wherever it was.
	var screen := _flat(0, 0, 3.3, -7.7) * Transform3D(Basis(Vector3.RIGHT, 0.23), Vector3.ZERO)
	var far := Vector3(0, 1.2, 0).distance_to(screen.origin)
	var moved := _recentre_from(_flat(40, 0.05, 1.2, 0.05), screen, false)
	assert(moved.origin.distance_to(Vector3(0, 1.2, -far)) < 0.001 and moved.basis.is_equal_approx(Basis.IDENTITY))
	# Again and again: it doesn't creep away.
	for i in 6: moved = _recentre_from(_flat(60, 0.08, 1.2, 0.05), moved, false)
	assert(absf(moved.origin.distance_to(Vector3(0, 1.2, 0)) - far) < 0.001)
	# Looking 20 degrees up: the screen is up there, tilted to face the viewer.
	var up := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(20.0)), Vector3.ZERO)
	moved = _recentre_from(_flat(40, 0.05, 1.2, 0.05), screen, false, up)
	assert(moved.is_equal_approx(WorkspaceStability.gaze_pose(Transform3D(up.basis, Vector3(0, 1.2, 0)), far)))
	assert(absf(moved.basis.get_euler().z) < 0.001 and absf(rad_to_deg(moved.basis.get_euler().x) - 20.0) < 0.01)
	# Looking further up the headset tilts the whole space (its numbers): the
	# screen is straight ahead in it and level with the eyes, not rolled.
	var tilted := Transform3D(Basis(Vector3(0.693454, -0.415806, -0.588411), Vector3(-0.030075, 0.799252, -0.600244), Vector3(0.719873, 0.433938, 0.541738)), Vector3(-0.040791, 0.165927, 0.686072)).orthonormalized().affine_inverse()
	assert(WorkspaceStability.is_tilted(tilted) and not WorkspaceStability.is_tilted(_flat(40, 0.2, 0.1, 0.1)))
	moved = _shifted(tilted, tilted * _flat(0, 0, 1.2, 0), screen)
	assert(absf(moved.origin.x) < 0.001 and is_equal_approx(moved.origin.y, 1.2) and moved.basis.is_equal_approx(Basis.IDENTITY))
	# A screen left rolled comes back upright.
	moved = _recentre_from(_flat(40, 0.05, 1.2, 0.05), screen * Transform3D(Basis(Vector3.BACK, -0.5), Vector3.ZERO), false)
	assert(moved.basis.is_equal_approx(Basis.IDENTITY))
	# It is placed at once, not after the headset has moved it.
	var stability := WorkspaceStability.new(null)
	assert(not stability.recentred_now(after), "Nothing pending")
	stability._pending = reported
	stability._has_pending = true
	assert(stability.recentred_now(after) and not stability.recentred_now(before))
	stability._pending = _flat(0, 0, 0.09, 0)
	assert(not stability.recentred_now(after))
	stability._pending = reported
	stability.note_resumed()
	assert(not stability.recentred_now(after), "The headset centres itself while waking")
	# Holding left ☰ keeps the distance too, unless the screen was left far off.
	var fake := FakeMain.new()
	root.add_child(fake)
	fake.xr_camera = Camera3D.new()
	fake.add_child(fake.xr_camera)
	var node := BareScreen.new()
	node.main = fake
	fake.add_child(node)
	fake.primary_screen = node
	fake.screens.append(node)
	stability = WorkspaceStability.new(fake)
	stability.chosen_distance = 8.0
	for case in [[8.4, 8.4], [5.0, 5.0], [15.0, 8.0], [0.2, 8.0]]:
		node.global_position = Vector3(0, 0, -case[0])
		assert(stability._reset_place(node, Vector3.ZERO, Vector3.UP).is_equal_approx(Vector3(case[1], 0, 0)))
	# High up, facing the viewer, but off to the side, turned away and leaning: it
	# comes round to face them, at the same height and up/down angle.
	var aimed := WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3.ZERO), 8.0)
	node.global_transform = Transform3D(Basis(Vector3.UP, 0.9), Vector3.ZERO) * aimed
	node.global_basis = Basis(Vector3.UP, 0.4) * node.global_basis * Basis(Vector3.BACK, 0.2)
	var looking := Transform3D(Basis(Vector3.RIGHT, -0.3) * Basis(Vector3.BACK, 0.1), Vector3.ZERO)
	var place := stability._reset_place(node, Vector3.ZERO, Vector3.UP)
	assert((WorkspaceStability.reset_delta(node.global_transform, looking, place.x, place.y, place.z) * node.global_transform).is_equal_approx(aimed))
	# The same in a tilted space: measured by the way that is really up.
	var lean := Basis(Vector3.RIGHT, -0.7)
	node.global_transform = Transform3D(lean, Vector3.ZERO) * node.global_transform
	assert(stability._reset_place(node, Vector3.ZERO, lean * Vector3.UP).is_equal_approx(place))
	# Straightened again and again with the head shifting, it doesn't creep away.
	node.global_transform = aimed
	stability._note_placed(node, 8.0)
	for i in 20:
		var viewer := Transform3D(Basis(Vector3.UP, 0.8 if i % 2 == 0 else -0.8), Vector3(0.07 if i % 2 == 0 else -0.07, 0, 0.05))
		var spot := stability._reset_place(node, viewer.origin, Vector3.UP)
		stability.move_workspace(WorkspaceStability.reset_delta(node.global_transform, viewer, spot.x, spot.y, spot.z), "test", false)
		assert(absf(node.global_position.distance_to(viewer.origin) - 8.0) < 0.01, str(node.global_position))
	# Moved by hand, or walked away from, it is measured afresh.
	assert(stability.held_distance(node, 9.0) == 9.0)
	node.global_position += Vector3(0, 0, -0.2)
	assert(stability.held_distance(node, 8.2) == 8.2)
	# Lost far overhead, it comes back upright at eye level.
	node.global_position = Vector3(0, 30, -1)
	assert(stability._reset_place(node, Vector3.ZERO, Vector3.UP).is_equal_approx(Vector3(8, 0, 0)))
	# One set closer than a metre stays that close.
	node.global_transform = Transform3D(Basis(), Vector3(0, 0, -0.6))
	assert(stability._reset_place(node, Vector3.ZERO, Vector3.UP).is_equal_approx(Vector3(0.6, 0, 0)))
	fake.free()
	# Having walked off, it is as far away as it was from there.
	assert(is_equal_approx(WorkspaceStability.recentre_distance(Vector3(0, 1.2, -8), Vector3(0, 1.2, 0), Vector3(0, 1.2, -3)), 5.0))
	# The headset's own correction: the screen stays where it is in the room.
	var head := _flat(30, 0.4, 1.2, 0.3)
	var shift := _flat(25, 0.5, 0, 0.2)
	assert(_shifted(shift, head, screen).is_equal_approx(shift.affine_inverse() * screen))
	# Nor does a floor correction centre anything, wherever the head is.
	assert(_shifted(_flat(0, 0, -0.087, 0), _flat(0, 0, 1.2, 0), screen * _flat(0, 2, 0, 0)).is_equal_approx(_flat(0, 0, 0.087, 0) * screen * _flat(0, 2, 0, 0)))
	# So does centring itself while waking.
	assert(_recentre_from(_flat(40, 0.2, 1.2, 0.1), screen, true).is_equal_approx(_flat(40, 0.2, 0, 0.1).affine_inverse() * screen))

## A screen the grip twisted doesn't swing the others round when the group is
## straightened or recentred.
func _test_own_turns() -> void:
	var eyes := Vector3(0, 1.2, 0)
	var facing := func(yaw: float, pitch: float) -> Transform3D:
		return WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), eyes), 5.0)
	var primary_at: Transform3D = facing.call(0.3, 0.2)
	var others := [facing.call(-0.6, 0.2), facing.call(0.3, -0.4)]
	var twist := Basis(Vector3.UP, 0.3) * Basis(Vector3.RIGHT, 0.2) * Basis(Vector3.BACK, 0.7)
	var askew := Basis(Vector3.BACK, 0.5)
	for up in [Vector3.UP, Basis(Vector3.RIGHT, -0.5) * Vector3.UP]:
		for head_lean in [0.0, 0.4]:
			var results := {}
			for button in ["straighten", "recentre"]:
				for twisted in [false, true]:
					var main := FakeMain.new()
					root.add_child(main)
					main.xr_origin = Node3D.new()
					main.add_child(main.xr_origin)
					main.xr_camera = Camera3D.new()
					main.add_child(main.xr_camera)
					var tip := Basis(Quaternion(Vector3.UP, up))
					var head := Transform3D(tip * Basis(Vector3.BACK, head_lean), eyes)
					main.xr_camera.global_transform = head
					for pose in [primary_at] + others:
						var screen := BareScreen.new()
						screen.main = main
						main.add_child(screen)
						# As arranged about the way that is really up.
						screen.global_transform = Transform3D(tip * pose.basis, eyes + tip * (pose.origin - eyes))
						main.screens.append(screen)
					var primary := main.screens[0]
					main.primary_screen = primary
					if twisted:
						for i in [0, 1]:
							var straight := main.screens[i].global_basis
							main.screens[i].global_basis = straight * (twist if i == 0 else askew)
							main.screens[i].note_own_turn(straight)
						assert(primary.arranged_transform().basis.is_equal_approx(tip * primary_at.basis))
					main.settings.grid_mode_enabled = false
					var stability := WorkspaceStability.new(main)
					stability.chosen_distance = 5.0
					if button == "recentre":
						stability._recentre(Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D(Basis(), eyes))
					else:
						for again in 2: # A second press changes nothing more.
							var place := stability._reset_place(primary, eyes, up)
							stability.straighten(primary, head, place, WorkspaceStability.head_roll(head, up), up)
							stability.move_workspace(WorkspaceStability.level_viewer(head, up) * WorkspaceStability.level_viewer(head).affine_inverse(), "level")
							for screen in main.screens:
								var lean := screen.global_basis.x.dot(up)
								if head_lean == 0.0: assert(absf(lean) < 0.001, "Level: %s" % [[lean, screen.get_index(), twisted, again, up]])
							var got := main.screens.map(func(s): return s.global_transform)
							if again == 0: results["first"] = got
							for i in 3: assert(got[i].is_equal_approx(results["first"][i]), "Pressing it again changes nothing")
						var own_pitch := asin(primary.global_basis.z.normalized().dot(up))
						var wanted := asin((primary_at.basis * (twist if twisted else Basis())).z.y)
						assert(absf(own_pitch - wanted) < 0.001, "The primary keeps its up/down angle")
						assert(absf(primary.global_position.distance_to(eyes) - 5.0) < 0.001)
					results[[button, twisted]] = main.screens.map(func(s): return s.global_transform)
					if button == "recentre":
						assert(primary.global_transform.is_equal_approx(facing.call(0.0, 0.0)), "The primary faces the viewer")
						assert(primary.own_turn == Quaternion.IDENTITY)
					main.free()
				var plain: Array = results[[button, false]]
				var turned: Array = results[[button, true]]
				for i in 3: assert(plain[i].origin.distance_to(turned[i].origin) < 0.002, "%s: the same places, twisted or not: %s %s" % [button, plain[i].origin, turned[i].origin])
				assert(plain[2].is_equal_approx(turned[2]))
				# The crooked one: levelled by the one, left as it was given by the other.
				var wanted_basis: Basis = plain[1].basis * (askew if button == "recentre" else Basis())
				assert(wanted_basis.is_equal_approx(turned[1].basis), button)

## The grip turned the primary and the screen on its grid; a loose one stayed. The
## first two are turned back as one piece, and the loose one goes where it goes
## when nothing was turned.
func _test_loose_beside_grid() -> void:
	var eyes := Vector3(0, 1.2, 0)
	for shape in ScreenPlacementGrid.Shape.values():
		for button in ["straighten", "recentre", "bring back"]:
			var results := []
			for twist in [Basis(), Basis(Vector3.UP, 0.6) * Basis(Vector3.RIGHT, 0.1)]:
				var main := FakeMain.new()
				root.add_child(main)
				main.xr_origin = Node3D.new()
				main.add_child(main.xr_origin)
				main.xr_camera = Camera3D.new()
				main.add_child(main.xr_camera)
				main.xr_camera.global_position = eyes
				# All to one side, so that every button has something to do.
				var side := 1.6 if button == "bring back" else 0.4
				for yaw in [side, side - 0.6, side + 0.9]:
					var screen := BareScreen.new()
					screen.main = main
					main.add_child(screen)
					screen.mesh_size = Vector2(2.24, 1.26)
					screen.global_transform = WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, yaw), eyes), 5.0)
					screen.grid_mode = false
					main.screens.append(screen)
				var primary := main.screens[0]
				var docked := main.screens[1]
				var loose := main.screens[2]
				main.primary_screen = primary
				main.settings.grid_mode_enabled = true
				main.settings.placement_grid_shape = shape
				docked.grid_mode = true
				docked.surface = shape
				docked.placement_radius = 5.0 if shape != ScreenPlacementGrid.Shape.ORIGINAL else 0.0
				assert(ScreenPlacementController.hangs_on_primary(main, docked) and not ScreenPlacementController.hangs_on_primary(main, loose))
				var straight := primary.global_transform
				primary.global_basis = straight.basis * twist
				primary.note_own_turn(straight.basis)
				docked.global_transform = primary.global_transform * straight.affine_inverse() * docked.global_transform
				var together := primary.global_transform.affine_inverse() * docked.global_transform
				var before := loose.global_transform
				var stability := WorkspaceStability.new(main)
				stability.chosen_distance = 5.0
				match button:
					"straighten":
						for again in 2: stability.straighten(primary, main.xr_camera.global_transform, stability._reset_place(primary, eyes, Vector3.UP), 0.0)
					"recentre": stability._recentre(Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D(Basis(), eyes))
					"bring back": stability.bring_into_view("waking", "")
				var now := primary.global_transform.affine_inverse() * docked.global_transform
				assert(now.is_equal_approx(together), "%s, grid %d: still one piece" % [button, shape])
				assert(loose.global_position.distance_to(before.origin) > 1.0, "It goes round with the rest")
				results.append(loose.global_transform)
				main.free()
			assert(results[0].origin.distance_to(results[1].origin) < 0.01 and results[0].basis.is_equal_approx(results[1].basis),
				"%s, grid %d: the loose screen isn't swung round: %s" % [button, shape, results])

## All that holding left ☰ does.
func _test_hold_menu() -> void:
	var main := FakeMain.new()
	root.add_child(main)
	main.xr_origin = Node3D.new()
	main.add_child(main.xr_origin)
	main.xr_camera = Camera3D.new()
	main.add_child(main.xr_camera)
	main.xr_camera.global_transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.2, 1.2, 0.1))
	var saved := FakePlacedState.new(main)
	main.state_manager = saved
	var keyboard := FakeKeyboard.new()
	main.add_child(keyboard)
	main.virtual_keyboard = keyboard
	main.settings.grid_mode_enabled = false
	var eyes := main.xr_camera.global_position
	for i in 2:
		var screen := BareScreen.new()
		screen.main = main
		main.add_child(screen)
		var straight := WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, -0.8 * i), eyes), 5.0)
		screen.global_transform = straight * Transform3D(Basis(Vector3.BACK, 0.6 - i), Vector3.ZERO)
		screen.note_own_turn(straight.basis)
		main.screens.append(screen)
	main.primary_screen = main.screens[0]
	main._ui_has_saved_offset = true
	var stability := WorkspaceStability.new(main)
	stability.chosen_distance = 5.0
	stability.reset_to_viewer()
	var ahead := WorkspaceStability.gaze_pose(main.xr_camera.global_transform, 5.0)
	assert(main.screens[0].global_transform.is_equal_approx(ahead), "Straight ahead, facing the viewer and level")
	var beside := WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, 0.7 - 0.8), eyes), 5.0)
	assert(main.screens[1].global_transform.is_equal_approx(beside), "Beside it as before, and level")
	for screen in main.screens: assert(screen.own_turn == Quaternion.IDENTITY)
	assert(saved.saves == 1 and main.placed_ui == 1 and not main._ui_has_saved_offset, "Saved, with the menu at its usual place")
	assert(keyboard.resets == 3 and main.composition_toast.shown == "Screens reset")
	assert(stability.held_distance(main.primary_screen, 5.2) == 5.0, "Its distance is remembered")
	# Without a headset nothing happens.
	main.is_xr_active = false
	stability.reset_to_viewer()
	assert(saved.saves == 1)
	main.free()

func _recentre_from(head: Transform3D, screen: Transform3D, waking: bool, gaze := Transform3D.IDENTITY) -> Transform3D:
	var origin := head
	origin.origin.y = 0.0
	return _shifted(origin, head * gaze, screen, waking)

## Where the screen ends up when the tracking origin moves to `origin` (in the
## old one) with the head at `head`, reported the way Horizon OS does.
func _shifted(origin: Transform3D, head: Transform3D, screen: Transform3D, waking := false) -> Transform3D:
	var main := FakeMain.new()
	root.add_child(main)
	main.xr_origin = Node3D.new()
	main.add_child(main.xr_origin)
	main.xr_camera = Camera3D.new()
	main.add_child(main.xr_camera)
	var node := BareScreen.new()
	node.main = main
	main.add_child(node)
	main.primary_screen = node
	main.screens.append(node)
	node.global_transform = screen
	var stability := WorkspaceStability.new(main)
	if waking: stability.note_resumed()
	var reported := origin.affine_inverse()
	stability._pending = reported
	stability._pending_reversed = reported.affine_inverse()
	stability._has_pending = true
	stability._head_before = head
	stability._has_head_before = true
	var now := origin.affine_inverse() * head
	main.xr_camera.transform = now
	# The state manager is absent, so nothing may ask to save.
	stability._settle_pending(now)
	var result := node.global_transform
	main.free()
	return result
