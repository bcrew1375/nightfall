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
	var native_xr_renderer = null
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
	# A reset leaves a close screen as near as it is, but brings one in the head back out.
	for case in [[0.4, 0.4], [0.2, 8.0]]:
		screen.global_transform = Transform3D(Basis(), Vector3(0, 0, -case[0]))
		assert(is_equal_approx(stability._reset_place(screen, Vector3.ZERO, Vector3.UP).x, case[1]), str(case))
	main.free()
	return distance

## Tracking that comes back, or a head that jumps, has the screens checked; moving about doesn't.
func _test_watch_tracking() -> void:
	var main := FakeMain.new()
	var near := Transform3D(Basis(), Vector3(0, 1.6, 0))
	for case in [[near, near.translated(Vector3(0.3, 0, 0)), ""], [near, near.translated(Vector3(0, 0, 1.4)), "relocating"], [null, near, "tracking returned"]]:
		var stability := WorkspaceStability.new(main)
		stability._watch_tracking(near)
		assert(stability._wake_check_at == 0)
		for head in [case[0], case[1]]: stability._watch_tracking(head)
		assert(stability._wake_check_reason == case[2] and (stability._wake_check_at > 0) == (case[2] != ""), str(case))
	main.free()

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
	_test_watch_tracking()
	_test_tilted_reset()
	_test_recentre_round_it()
	_test_restored_far_off()
	_test_process()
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
	await _test_unreported_recentre()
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
	for i in 20:
		var viewer := Transform3D(Basis(Vector3.UP, 0.8 if i % 2 == 0 else -0.8), Vector3(0.07 if i % 2 == 0 else -0.07, 0, 0.05))
		stability.centre = Transform3D(Basis(), viewer.origin) if i == 0 else stability.centre
		if i == 0: node.global_position = viewer.origin + aimed.origin
		var spot := stability._reset_place(node, viewer.origin, Vector3.UP)
		stability.move_workspace(WorkspaceStability.reset_delta(node.global_transform, viewer, spot.x, spot.y, spot.z), "test", false)
		stability.set_centre(viewer)
		assert(absf(node.global_position.distance_to(viewer.origin) - 8.0) < 0.001, str(node.global_position))
	stability.centre = null
	# Lost far overhead, it comes back upright at eye level.
	node.global_position = Vector3(0, 30, -1)
	assert(stability._reset_place(node, Vector3.ZERO, Vector3.UP).is_equal_approx(Vector3(8, 0, 0)))
	# One set closer than a metre stays that close.
	node.global_transform = Transform3D(Basis(), Vector3(0, 0, -0.6))
	assert(stability._reset_place(node, Vector3.ZERO, Vector3.UP).is_equal_approx(Vector3(0.6, 0, 0)))
	fake.free()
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
	# Around You has no surface to be on, nor slots.
	for shape in ScreenPlacementGrid.Shape.AROUND:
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
	assert(stability.centre.is_equal_approx(WorkspaceStability.level_viewer(main.xr_camera.global_transform)), "Measured from here now")
	# Without a headset nothing happens.
	main.is_xr_active = false
	stability.reset_to_viewer()
	assert(saved.saves == 1)
	main.free()

func _workspace() -> FakeMain:
	var main := FakeMain.new()
	root.add_child(main)
	main.xr_origin = Node3D.new()
	main.add_child(main.xr_origin)
	main.xr_camera = Camera3D.new()
	main.add_child(main.xr_camera)
	main.ui_panel_3d = Node3D.new()
	main.add_child(main.ui_panel_3d)
	main.settings.grid_mode_enabled = false
	for i in 2:
		var screen := BareScreen.new()
		screen.main = main
		main.add_child(screen)
		main.screens.append(screen)
	main.primary_screen = main.screens[0]
	return main

## With the headset's space tilted, Reset does what it does in a level one.
func _test_tilted_reset() -> void:
	var results := []
	for lean: Basis in [Basis(), Basis(Vector3.RIGHT, -0.5)]:
		var main := _workspace()
		var tilt := Transform3D(lean, Vector3.ZERO)
		var camera := Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.2, 1.2, 0.1))
		main.xr_camera.global_transform = tilt * camera
		for i in 2:
			main.screens[i].global_transform = tilt * WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, -0.8 * i), camera.origin), 5.0)
		main.ui_panel_3d.global_transform = tilt * Transform3D(Basis(), Vector3(0, 1, -1.5))
		var stability := WorkspaceStability.new(main)
		stability._up = lean * Vector3.UP
		stability.chosen_distance = 5.0
		stability.reset_to_viewer()
		results.append((main.screens + [main.ui_panel_3d]).map(func(node): return tilt.affine_inverse() * node.global_transform))
		main.free()
	assert(results[0][0].is_equal_approx(WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, 0.7), Vector3(0.2, 1.2, 0.1)), 5.0)))
	for i in 2: assert(results[0][i].is_equal_approx(results[1][i]), "Screen %d: %s, level: %s" % [i, results[1][i], results[0][i]])

## A layout saved far from where the viewer is now comes to them whole; one they are
## only some way from stays where it is in the room.
func _test_restored_far_off() -> void:
	for off in [0.0, 3.0, 15.0, 25.0, 60.0]:
		var main := _workspace()
		main.state_manager = FakePlacedState.new(main)
		var eyes := Vector3(0.2, 1.2, 0.1)
		main.xr_camera.global_position = eyes
		var middle := eyes + Vector3(0, 0, -off)
		var turn := Basis(Vector3.UP, -0.5)
		main.screens[0].global_transform = Transform3D(Basis(), middle + Vector3(0, 0, -8))
		main.screens[1].global_transform = Transform3D(turn, middle + turn * Vector3(0, 0, -6))
		var stability := WorkspaceStability.new(main)
		stability.restore_centre([middle.x, middle.y, middle.z, 0.0, 0.0, 0.0, 1.0])
		stability.bring_restored_into_view(8.0)
		for i in 2: assert(absf(main.screens[i].global_position.distance_to(stability.centre.origin) - 8.0 + 2.0 * i) < 0.001, "The numbers stay")
		assert(stability.centre.origin.distance_to(middle if off < 12.0 else eyes) < 0.001, "%s: %s" % [off, stability.centre])
		assert(main.screens[0].global_position.distance_to(eyes) <= 20.0)
		main.free()

class Room extends RefCounted:
	var holding := false
	var recentred := 0
	func is_holding_screen() -> bool: return holding
	func recenter() -> void: recentred += 1

class Follow extends RefCounted:
	var rebased := 0
	func rebase() -> void: rebased += 1

## Recentring looking up tilts the screens but not the menu, which only comes round.
## A 3D room that holds the screens recentres itself instead; a held screen is left alone.
func _test_recentre_round_it() -> void:
	for case in ["", "room", "held"]:
		var main := _workspace()
		main.environment_manager = Room.new()
		main.environment_manager.holding = case == "room"
		main.workspace_follow = Follow.new()
		if case == "held": main.grabbed_node = main.screens[1]
		var eyes := Vector3(0, 1.2, 0)
		for i in 2: main.screens[i].global_transform = WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.UP, -0.8 * i), eyes), 5.0)
		main.ui_panel_3d.global_transform = Transform3D(Basis(), Vector3(0, 1, -1.5))
		var before := (main.screens + [main.ui_panel_3d]).map(func(node): return node.global_transform)
		var stability := WorkspaceStability.new(main)
		var turned := _flat(40, 0, 0, 0)
		stability._recentre(Transform3D(), turned, Transform3D(Basis(Vector3.RIGHT, 0.4), eyes))
		var after := (main.screens + [main.ui_panel_3d]).map(func(node): return node.global_transform)
		if case == "":
			assert(after[0].is_equal_approx(WorkspaceStability.gaze_pose(Transform3D(Basis(Vector3.RIGHT, 0.4), eyes), 5.0)))
			assert(absf(after[1].origin.distance_to(eyes) - 5.0) < 0.001 and after[1].origin.y > 2.0, "The other goes up with it")
			assert(stability.centre.is_equal_approx(Transform3D(Basis(), eyes)), "Measured from here now")
			assert(after[2].basis.y.is_equal_approx(Vector3.UP), "The menu stays level: %s" % after[2])
			assert(is_equal_approx(after[2].origin.y, 1.0) and absf(Vector2(after[2].origin.x, after[2].origin.z).length() - 1.5) < 0.001)
		else: assert(after == before, case)
		if case == "room": assert(stability.centre.is_equal_approx(Transform3D(Basis(), eyes)), "What it doesn't hold is measured from here")
		if case == "held": assert(stability.centre == null)
		assert(main.environment_manager.recentred == int(case == "room"))
		assert(main.workspace_follow.rebased == int(case != "held"))
		main.free()

class Runtime extends RefCounted:
	var renderer = self
	var changes := []
	func consume_reference_space_changes() -> Array:
		var now := changes
		changes = []
		return now

## Every frame: a save that is due, and the changes of origin the runtime reports,
## one after another. What a tilted one did to up is known to the next Reset.
func _test_process() -> void:
	var main := _workspace()
	var saved := FakeState.new()
	main.state_manager = saved
	var stability := WorkspaceStability.new(main)
	stability._save_at = 1
	stability.process()
	stability.process()
	assert(saved.saves == 1)
	var runtime := Runtime.new()
	main.native_xr_renderer = runtime
	var one := _flat(20, 0.3, 0, 0.1)
	var two := _flat(-50, 0, 0, 0.4)
	runtime.changes = [{"space": "local_floor", "valid": true, "previous_from_new": one},
		{"space": "view", "valid": true, "previous_from_new": two}, {"space": "local_floor", "valid": false},
		{"space": "local_floor", "valid": true, "previous_from_new": two}]
	stability.process()
	assert(stability._has_pending and stability._pending.is_equal_approx(one * two))
	assert(stability._pending_reversed.is_equal_approx(one.affine_inverse() * two.affine_inverse()))
	var tilted := Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3(0, 0.1, 0.2))
	stability._pending = tilted.affine_inverse()
	stability._pending_reversed = tilted
	stability._head_before = tilted * _flat(0, 0, 1.2, 0)
	stability._has_head_before = true
	stability._settle_pending(_flat(0, 0, 1.2, 0))
	assert(stability._reports_reversed and stability._pending_reversed == Transform3D.IDENTITY)
	assert(stability._up.is_equal_approx(tilted.basis.inverse() * Vector3.UP), str(stability._up))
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
	stability.centre = Transform3D(Basis(), Vector3(0, 1.2, 0))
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

## Gives the head poses a test wants, as the headset would.
class Headed extends WorkspaceStability:
	var at: Variant = null
	func _head_pose() -> Variant: return at

func _head(yaw: float, x := 0.0, z := 0.0, pitch := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)), Vector3(x, 1.2, z))

## The Quest doesn't report every recentre. The head is then at the origin from one frame to
## the next; the main screen goes straight ahead all the same, wherever it had been put.
func _test_unreported_recentre() -> void:
	var landed := func(earlier: Transform3D, before: Transform3D, after: Transform3D, step := 0.0083) -> bool:
		return WorkspaceStability.landed_on_origin(earlier, before, after, 0.0083, step)
	var here := _head(0, 0.0001, 0.0002, 9)
	# As recorded on a Quest 3: from 27 degrees, 2.4 and half a degree off.
	assert(landed.call(_head(-26.8, 0.035, -0.004), _head(-26.79, 0.035, -0.004), _head(0.02, -0.0001, 0.0001)))
	assert(landed.call(_head(-2.35, 0.002, 0.002), _head(-2.35, 0.002, 0.002), here))
	assert(landed.call(_head(-0.53, 0.001, 0.001), _head(-0.53, 0.001, 0.001), here))
	assert(landed.call(_head(0, 0.3), _head(0, 0.3), here), "aside, facing the same way")
	# A head that moves there, or jumps elsewhere, or a frame that took long, isn't one.
	assert(not landed.call(here, here, here))
	assert(not landed.call(_head(6), _head(3), here), "turning through it")
	assert(not landed.call(_head(0, 0.04), _head(0, 0.02), here), "moving through it")
	assert(not landed.call(_head(0.21), _head(0.2), here), "too little")
	assert(not landed.call(_head(30), _head(30), _head(3)), "jumped, not onto it")
	assert(not landed.call(_head(30), _head(30), _head(0, 0.05)), "jumped beside it")
	assert(not landed.call(_head(10), _head(10), here, 0.1), "a head can turn that in a tenth of a second")
	assert(not WorkspaceStability.landed_on_origin(_head(30), _head(30), here, 0.0, 0.0083))
	for case in ["quiet", "late report", "tilted", "waking", "held"]:
		var main := _workspace()
		main.state_manager = FakeState.new()
		var runtime := Runtime.new()
		main.native_xr_renderer = runtime
		var stability := Headed.new(main)
		stability.centre = Transform3D(Basis(), Vector3(0, 1.2, 0))
		# Put 20 degrees to the left by the grip, 10 m away.
		var left := WorkspaceStability.gaze_pose(_head(20, 0, 0, 9), 10.0)
		main.primary_screen.global_transform = left
		main.primary_screen.own_turn = Quaternion(Vector3.UP, 0.01)
		main.screens[1].global_transform = WorkspaceStability.gaze_pose(_head(-77), 10.0)
		var apart: Transform3D = main.primary_screen.arranged_transform().affine_inverse() * main.screens[1].global_transform
		if case == "held": main.grabbed_node = main.primary_screen
		var before := _head(-25, 0.03, 0.0, 40.0 if case == "tilted" else 5.0)
		var after := _head(0, 0, 0, 0.0 if case == "tilted" else 5.0)
		for i in 4:
			stability.at = before * Transform3D(Basis(Vector3.UP, 0.00001 * i), Vector3.ZERO)
			if case == "waking" and i == 3: stability.note_resumed()
			stability.process()
			assert(main.primary_screen.global_transform == left)
			await process_frame
			OS.delay_usec(8000)
		stability.at = after
		if not stability._head_times.is_empty(): stability._head_times[-1] = Time.get_ticks_usec() - 8000
		stability.process()
		if case in ["waking", "held"]:
			assert(main.primary_screen.global_transform == left, case)
			main.free()
			continue
		if case == "late report":
			await process_frame
			stability.process()
			runtime.changes = [{"space": "local_floor", "valid": true, "previous_from_new": WorkspaceStability.change_from_heads(before, after).affine_inverse()}]
			stability.process()
			assert(not stability._has_pending)
		var expected := WorkspaceStability.gaze_pose(after, 10.0)
		assert(main.primary_screen.global_position.distance_to(expected.origin) < 0.01, "%s %s" % [case, main.primary_screen.global_position])
		assert(main.primary_screen.global_basis.is_equal_approx(expected.basis) and main.primary_screen.own_turn == Quaternion.IDENTITY)
		assert((main.primary_screen.global_transform.affine_inverse() * main.screens[1].global_transform).origin.distance_to(apart.origin) < 0.02, case)
		assert(stability.centre.is_equal_approx(Transform3D(Basis(), Vector3(0, 1.2, 0))))
		assert(WorkspaceStability.is_tilted(Transform3D(Basis(Quaternion(Vector3.UP, stability._up)), Vector3.ZERO)) == (case == "tilted"), case)
		# Once: the head goes on from there.
		var there: Transform3D = main.primary_screen.global_transform
		for i in 3:
			stability.at = _head(0.01 * i, 0, 0, 5)
			stability.process()
		assert(main.primary_screen.global_transform == there)
		main.free()
