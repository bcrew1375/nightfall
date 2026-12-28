extends SceneTree

# After waking or the headset relocating, the primary screen comes back in
# front of the viewer if it ended up out of view, far off or turned away.

class FakeComp:
	var in_use := false

class BareScreen extends VRScreen:
	func _ready() -> void: pass
	func apply_curvature() -> void: pass
	func update_corner_positions() -> void: pass
	func update_bezel_size() -> void: pass
	func update_shortcut_positions() -> void: pass

class FakeMain extends Node3D:
	var is_xr_active := true
	var _startup_reposition := -1.0
	var xr_camera: Camera3D
	var primary_screen: VRScreen
	var screens: Array[VRScreen] = []
	var ui_panel_3d = null
	var virtual_keyboard = null
	var state_manager = null
	var environment_manager = null
	var placement_grid = null
	var _ui_has_saved_offset := false
	var grabbed_node = null
	var xr_interaction = null
	var comp := FakeComp.new()
	func _log(_text: String) -> void: pass
	func _sync_composition_panels() -> void: pass

## Starts with the welcome screen 2.16 m away, loads a layout whose screen is
## `saved` metres away, then runs the check made after waking. Returns where
## the screen ends up.
func _wake_after_restore(saved: float, width: float, usual: float) -> float:
	var main := FakeMain.new()
	root.add_child(main)
	main.xr_camera = Camera3D.new()
	main.add_child(main.xr_camera)
	var screen := BareScreen.new()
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
	# A reset goes to the distance chosen on the slider, or a likely one.
	assert(is_equal_approx(stability.chosen_distance, WorkspaceStability.reset_distance(width)))
	stability.bring_restored_into_view(usual, 8.0)
	assert(stability.chosen_distance == 8.0)
	assert(stability.set_screen_distance(6.0) and stability.chosen_distance == 6.0)
	assert(is_equal_approx(screen.global_position.length(), 6.0))
	main.free()
	return distance

## A screen at `pos` facing the point `toward` (its +Z faces the viewer).
func _screen(pos: Vector3, toward: Vector3) -> Transform3D:
	var back := toward - pos
	return Transform3D(Basis(Vector3.UP, atan2(back.x, back.z)), pos)

func _init():
	_run.call_deferred()

func _run():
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
	print("All workspace_recover tests passed")
	quit()
