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
	_test_new_primary()
	print("All screen twist persistence tests passed")
	quit()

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
