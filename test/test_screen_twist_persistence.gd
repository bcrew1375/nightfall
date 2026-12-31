extends SceneTree
## The angle the grip gave a screen survives saving, reloading and another
## monitor becoming the primary.

const HOST := "test-screen-twist"

class Comp extends RefCounted:
	var available := false
	var in_use := false
	func get_shader_mats(_screen): return []
	func update_cylinder_params(): pass

class Presentation extends RefCounted:
	func can_render_native(): return true

class Ui extends RefCounted:
	func update_monitor_tab(): pass
	func update_stereo_shader(): pass
	func update_option_btn(_button, _text): pass
	func update_codec_btn(): pass

## The host's other settings aren't what is tested.
class QuietSettings extends SettingsController:
	func normalize_ai_3d_model_for_type(): pass
	func enforce_ai3d_platform_lock(_a := false): pass
	func refresh_pcvr_timing_ui(): pass
	func refresh_resolution_btn_label(): pass
	func normalize_desktop_encoding(): pass
	func bitrate_label(): return ""
	func apply_stereo(): pass
	func apply_screen_layout(_layout): pass

class PlainPicture extends SettingsController:
	func apply_stereo(): pass

class Fixture extends Node3D:
	var video_presentation := Presentation.new()
	var settings := AppSettings.new()
	var stream_viewport := SubViewport.new()
	var stream_target := ColorRect.new()
	var primary_screen: VRScreen
	var screens: Array[VRScreen] = []
	var screen_sources: ScreenSources
	var session_lifecycle := SessionLifecycle.new()
	var is_streaming := true
	var is_xr_active := true
	var layout := ScreenLayout.single(Vector2i(1920, 1080))
	var comp := Comp.new()
	var comp_layer = null
	var screen_manager: ScreenManager
	var settings_controller: SettingsController
	var ui_controller := Ui.new()
	var environment_manager = null
	var workspace_stability = null
	var depth_estimator = null
	var browser_prototype = null
	var screen_tab_strip = null
	var welcome_screen = null
	var xr_camera := Node3D.new()
	var placement_grid: ScreenPlacementController = null
	var _startup_reposition := -1
	var grabbed_node = null
	var resolutions := [Vector2i(1920, 1080)]
	var resolution_scale_options := [100]
	var host_resolution := Vector2i(1920, 1080)
	var _ui_fps_btn = null
	var _ui_grip_scroll_btn = null
	var _ui_button_guide_btn = null
	var _ui_controller_models_btn = null
	var _ui_extended_bitrate_btn = null
	var _ui_bitrate_btn = null
	func compute_requested_resolution(_a = null, _b = null, _c = null): return host_resolution
	func _log(_message): pass
	func get_blur_scale(_screen): return 1.0
	func set_primary_screen(screen): primary_screen = screen
	func add_screen(id, _x = 0, _primary = false) -> VRScreen:
		var screen: VRScreen = load("res://src/vr_screen.tscn").instantiate()
		add_child(screen)
		screen.setup(self, id)
		screen.create_corner_handles()
		screens.append(screen)
		return screen
	func remove_screen(id):
		for screen in screens.duplicate():
			if screen.monitor_id == id:
				assert(screen != primary_screen)
				screens.erase(screen)
				screen.queue_free()

func _init(): _run.call_deferred()

func _make() -> Fixture:
	var owner := Fixture.new()
	root.add_child(owner)
	for node in [owner.stream_viewport, owner.stream_target, owner.xr_camera]: owner.add_child(node)
	var address := LineEdit.new()
	address.name = "IPInput"
	address.text = HOST
	owner.add_child(address)
	address.owner = owner
	address.unique_name_in_owner = true
	owner.screen_sources = ScreenSources.new(owner, "Android")
	owner.screen_manager = ScreenManager.new(owner)
	owner.settings.grid_mode_enabled = false
	return owner

func _twist(screen: VRScreen, position: Vector3, twist: Basis) -> void:
	screen.global_transform = Transform3D(Basis(Vector3.UP, 0.3), position)
	var straight := screen.global_basis
	screen.global_basis = straight * twist
	screen.note_own_turn(straight)
	screen.grid_mode = false

func _run():
	_test_save_and_load()
	_test_whole_placement()
	_test_centre()
	_test_new_primary()
	print("All screen twist persistence tests passed")
	quit()

class Stability extends RefCounted:
	var chosen_distance := 0.0
	var usual := 0.0
	var restored := []
	var centre: Variant = null
	func save_centre() -> Array: return [1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 1.0]
	func restore_centre(saved: Variant) -> void: restored.append(saved)
	func usual_distance() -> float: return usual
	func bring_restored_into_view(usual_then := 0.0, chosen := 0.0) -> void: restored += [usual_then, chosen]

const SAVED := [&"position", &"rotation", &"mesh_size", &"curvature", &"grid_mode", &"placement_radius", &"surface",
	&"surface_lat", &"surface_y", &"surface_straight", &"surface_on_cap", &"surface_inset"]

## Where a screen is, its size, shape and place on the grid all come back, whether
## it is there from the start or added later, and so does the distance set by hand.
func _test_whole_placement() -> void:
	var saving := _make()
	saving.workspace_stability = Stability.new()
	saving.workspace_stability.chosen_distance = 7.1
	saving.workspace_stability.usual = 6.4
	var kept := []
	for i in 3:
		var screen := saving.add_screen(StringName("monitor-%d" % i))
		screen.position = Vector3(2 * i - 2, 1.2 + 0.1 * i, -4)
		screen.rotation = Vector3(0.05 * i, 0.3 - 0.3 * i, 0)
		screen.mesh_size = Vector2(3.1 + i, 1.7 + 0.5 * i)
		screen.curvature = i
		if i > 0:
			screen.grid_mode = true
			screen.set_meta(&"placement_grid_owned", true)
			screen.surface = i
			screen.placement_radius = 5.0 + 0.5 * i
			screen.surface_lat = 0.12 * i
			screen.surface_y = 0.7 * i
			screen.surface_straight = 0.9 * i
			screen.surface_on_cap = i == 2
			screen.surface_inset = 0.06 * i
		kept.append(SAVED.map(func(key): return screen.get(key)))
	saving.primary_screen = saving.screens[0]
	StateManager.new(saving).save_host_state()
	saving.free()

	var loading := _make()
	loading.settings_controller = QuietSettings.new(loading)
	loading.workspace_stability = Stability.new()
	for i in 2: loading.add_screen(StringName("monitor-%d" % i))
	loading.primary_screen = loading.screens[0]
	var state := StateManager.new(loading)
	state.load_host_state(HOST)
	assert(loading.workspace_stability.restored == [[1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 1.0], 6.4, 7.1], str(loading.workspace_stability.restored))
	assert(state.restore_placement(loading.add_screen(&"monitor-2")), "One added later")
	assert(not state.restore_placement(loading.add_screen(&"monitor-9")), "Never seen before")
	for i in 3:
		for k in SAVED.size():
			var now = loading.screens[i].get(SAVED[k])
			var same: bool = now.is_equal_approx(kept[i][k]) if now is Vector3 or now is Vector2 else is_equal_approx(float(now), float(kept[i][k]))
			assert(same, "%s of screen %d: %s, was %s" % [SAVED[k], i, now, kept[i][k]])
		assert(loading.screens[i].has_meta(&"placement_grid_owned") == (i > 0))
	loading.free()

## The centre comes back with the screens, so each is as far away and in the same
## direction from it. One saved on a wider sphere than there is now, or without a
## centre, comes back on a 10 m one, within reach, at its place on the grid.
func _test_centre() -> void:
	for old in [false, true]:
		var middle := Transform3D(Basis(Vector3.UP, 0.6), Vector3(0.4, 1.3, -0.7))
		var saving := _make()
		saving.settings.grid_mode_enabled = true
		saving.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
		saving.placement_grid = ScreenPlacementController.new(saving)
		saving.workspace_stability = WorkspaceStability.new(saving)
		saving.workspace_stability.centre = middle
		for i in 3:
			var screen := saving.add_screen(StringName("monitor-%d" % i))
			screen.curvature = 2
			screen.mesh_size = Vector2(14.2, 8.0) if i == 0 else Vector2(8.0, 4.5)
		saving.primary_screen = saving.screens[0]
		saving.primary_screen.global_transform = middle * Transform3D(Basis(), Vector3(0, 0, -10))
		var grid: ScreenPlacementController = saving.placement_grid
		var r := 27.93 if old else 10.0
		grid._set_surface(saving.primary_screen, ScreenPlacementGrid.Shape.SPHERE, r, grid._band_state(0.0, 8.0, r, ScreenPlacementGrid.Shape.SPHERE))
		var spots := [Vector3.ZERO]
		var from := [WorkspaceStability.direction_from(middle, saving.primary_screen.global_position)]
		for i in [1, 2]:
			var screen: VRScreen = saving.screens[i]
			var spot := Vector3(11.5 if i == 1 else -11.5, 0.5, 0)
			var state := grid._band_state(spot.y, 4.5, r, ScreenPlacementGrid.Shape.SPHERE)
			grid._set_surface(screen, ScreenPlacementGrid.Shape.SPHERE, r, state)
			screen.global_transform = grid.anchor() * ScreenPlacementGrid.band_transform(spot.x, spot.y, state.info, r, 0.0)
			screen.set_meta(&"placement_grid_owned", true)
			spots.append(spot)
			from.append(WorkspaceStability.direction_from(middle, screen.global_position))
		StateManager.new(saving).save_host_state()
		if old:
			assert(from[1].x > 12.0)
			var file := ConfigFile.new()
			file.load("user://host_state.cfg")
			file.erase_section_key(HOST, "screen_centre")
			file.save("user://host_state.cfg")
		saving.free()

		var loading := _make()
		loading.settings.grid_mode_enabled = true
		loading.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
		loading.settings_controller = QuietSettings.new(loading)
		loading.placement_grid = ScreenPlacementController.new(loading)
		loading.workspace_stability = WorkspaceStability.new(loading)
		loading.is_xr_active = false # Where it is, however the viewer is turned.
		loading.workspace_stability.centre = Transform3D(Basis(), Vector3(0.2, 1.4, 0.1))
		for i in 2: loading.add_screen(StringName("monitor-%d" % i))
		loading.primary_screen = loading.screens[0]
		var state := StateManager.new(loading)
		state.load_host_state(HOST)
		loading.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
		assert(state.restore_placement(loading.add_screen(&"monitor-2")))
		var centre := WorkspaceStability.centre_of(loading)
		if not old: assert(centre.is_equal_approx(middle), str(centre))
		for i in 3:
			var screen: VRScreen = loading.screens[i]
			var now := WorkspaceStability.direction_from(centre, screen.global_position)
			assert(is_equal_approx(screen.placement_radius, 10.0) and now.x < 10.05, "%s %d: %s" % [old, i, now])
			if i > 0: assert(loading.placement_grid.screen_centre(screen).distance_to(spots[i]) < 0.02, "%s %d: %s" % [old, i, loading.placement_grid.screen_centre(screen)])
			if not old: assert(now.distance_to(from[i]) < 0.02, "%d: %s, was %s" % [i, now, from[i]])
		loading.free()

func _test_save_and_load() -> void:
	var twists := [Basis(Vector3.BACK, 0.5), Basis(Vector3.UP, 0.2) * Basis(Vector3.BACK, -0.7)]
	var poses := []
	var turns := []
	var saving := _make()
	for i in 2:
		var screen := saving.add_screen(StringName("monitor-%d" % i))
		_twist(screen, Vector3(3 * i, 1.2, -4), twists[i])
		poses.append(screen.global_transform)
		turns.append(screen.own_turn)
	saving.primary_screen = saving.screens[0]
	StateManager.new(saving).save_host_state()
	saving.free()

	# The next start, with the same monitors there from the beginning.
	var loading := _make()
	loading.settings_controller = QuietSettings.new(loading)
	for i in 2: loading.add_screen(StringName("monitor-%d" % i))
	loading.primary_screen = loading.screens[0]
	var state := StateManager.new(loading)
	state.load_host_state(HOST)
	for i in 2:
		assert(loading.screens[i].global_transform.is_equal_approx(poses[i]), "At the angle it was left: %s" % i)
		assert(loading.screens[i].own_turn.is_equal_approx(turns[i]), "and known to be the grip's")
	# One that only comes up later is put back the same way.
	loading.remove_screen(&"monitor-1")
	var late := loading.add_screen(&"monitor-1")
	assert(state.restore_placement(late))
	assert(late.global_transform.is_equal_approx(poses[1]) and late.own_turn.is_equal_approx(turns[1]))
	# Nothing of the test stays in the settings.
	var save := ConfigFile.new()
	assert(save.load("user://host_state.cfg") == OK and save.has_section(HOST))
	save.erase_section(HOST)
	save.save("user://host_state.cfg")
	loading.free()

## The primary's monitor goes: the one taking over takes its place and its
## twist, whether it had a screen already or gets one now.
func _test_new_primary() -> void:
	for had_screen in [false, true]:
		var owner := _make()
		var next := ScreenLayout.single(Vector2i(1920, 1080))
		var id: StringName = next.get_primary().id
		var old := owner.add_screen(&"gone")
		owner.primary_screen = old
		_twist(old, Vector3(0, 1.2, -4), Basis(Vector3.BACK, 0.5))
		var pose := old.global_transform
		var turn := old.own_turn
		if had_screen: _twist(owner.add_screen(id), Vector3(3, 1.2, -4), Basis(Vector3.BACK, -0.9))
		PlainPicture.new(owner).apply_screen_layout(next)
		assert(owner.primary_screen.monitor_id == id and owner.primary_screen != old)
		assert(owner.primary_screen.global_transform.is_equal_approx(pose))
		assert(owner.primary_screen.own_turn.is_equal_approx(turn), "The twist goes with the angle")
		owner.free()
