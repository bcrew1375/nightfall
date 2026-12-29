extends SceneTree

class LatchBackend extends RefCounted:
	var owned := false
	func get_xr_owned_latch() -> bool: return owned

class VideoMain extends Node3D:
	var settings := AppSettings.new()
	var stream_backend := LatchBackend.new()
	var is_streaming := true
	var browser := false
	func browser_content_active() -> bool: return browser

class FakeMain:
	extends Node3D
	var layout: ScreenLayout = null
	var media := Vector2i.ZERO
	var screen_sources: RefCounted

	func primary_media_size() -> Vector2i:
		return media

class Transition extends RefCounted:
	var switching_tab := true
	var switching_primary := false
class RendererPolicy extends NativeXrRendererManager:
	var probes := 0
	var restore_legacy := true
	func _eligible() -> bool:
		probes += 1
		return false
	func deactivate(restore: bool) -> void:
		restore_legacy = restore
		active = false

func _init():
	# Live video may receive a render-thread frame after the main-thread flag.
	assert(NativeXrRendererManager.continuous_redraw_allowed(true, false, false, false))
	# Repeated writes must not advance retained colour history or turn idle
	# browser pages into a continuously redrawn video source.
	assert(not NativeXrRendererManager.continuous_redraw_allowed(true, false, true, false))
	assert(not NativeXrRendererManager.continuous_redraw_allowed(true, true, false, false))
	assert(not NativeXrRendererManager.continuous_redraw_allowed(false, false, false, false))
	assert(not NativeXrRendererManager.continuous_redraw_allowed(true, false, false, true))
	var video := VideoMain.new()
	video.settings.host.ai_3d_speed = 3
	var manager := NativeXrRendererManager.new(video)
	assert(not manager.continuous_video_redraw())
	video.stream_backend.owned = true
	assert(manager.continuous_video_redraw(), "Late-owned AI must redraw even when the early frame flag misses an update")
	video.settings.host.ai_3d_depth_sync = true
	assert(not manager.continuous_video_redraw())
	video.settings.host.ai_3d_depth_sync = false
	video.browser = true
	assert(not manager.continuous_video_redraw())
	video.free()
	_test_screen_part()
	await _test_smoothing()
	var owner := FakeMain.new()
	var transition := Transition.new()
	owner.screen_sources = transition
	var policy := RendererPolicy.new(owner)
	policy.active = true
	policy.refresh()
	assert(not policy.active and not policy.restore_legacy and policy.probes == 0)
	transition.switching_tab = false
	transition.switching_primary = true
	policy.refresh()
	assert(policy.probes == 0, "A source drain must never recreate native/legacy swapchains")
	transition.switching_primary = false
	policy.refresh()
	assert(policy.probes == 1, "Ordinary eligibility resumes after the switch")
	owner.free()
	print("All native_xr_screens tests passed")
	quit()

class Renderer extends RefCounted:
	var screens := []
	var wide := true
	func set_secondary_screens(list): screens = list
	func set_shrink_window(_window): pass
	func set_wide_averaging(on): wide = on

class DesktopMain extends Node3D:
	var settings := AppSettings.new()
	var xr_camera := Node3D.new()
	var device_is_quest3 := true
	var is_streaming := true
	var display_refresh_rate := 120.0
	var layout := ScreenLayout.single(Vector2i(2560, 2880))
	var screens: Array = []
	var primary_screen: VRScreen
	func _log(_message): pass

class Smoothing extends NativeXrRendererManager:
	func _browser_output(_screen) -> bool: return false
	func screen_part(_screen) -> Dictionary: return {"pixels": Vector2i(2560, 1440), "crop": PackedFloat32Array([0, 0.5, 1, 0.5])}
	func _layer_geometry(_screen) -> Dictionary: return {}

## Every streamed screen is told how large it is shown, not just the primary,
## and a still desktop is drawn again when that changes on any of them.
func _test_smoothing() -> void:
	var main := DesktopMain.new()
	root.add_child(main)
	main.add_child(main.xr_camera)
	for i in 3:
		var screen := _screen(Rect2i(0, 1440, 2560, 1440))
		screen.mesh_size = Vector2(4.2, 2.36)
		var bar := MeshInstance3D.new()
		bar.name = "ScreenGrabBar"
		screen.add_child(bar)
		bar.owner = screen
		bar.unique_name_in_owner = true
		main.add_child(screen)
		screen.position = Vector3(0, 0, -6 - i)
		main.screens.append(screen)
	main.primary_screen = main.screens[0]
	await process_frame # Positions are only known once in the tree.
	var manager := Smoothing.new(main)
	manager.renderer = Renderer.new()
	manager._sync_secondary_screens()
	var sent: Array = manager.renderer.screens
	assert(sent.size() == 2)
	for i in 2:
		assert(sent[i].shown.is_equal_approx(NativeXrRendererManager.panel_pixels(Vector2(4.2, 2.36), 7.0 + i, 25.0)))
		assert(sent[i].shown.x < sent[i].pixels.x, "This small it is shrunk, so it is averaged")
	manager._force_redraw = false
	manager._sync_secondary_screens()
	assert(not manager._force_redraw, "Nothing changed: a still desktop isn't drawn again")
	main.screens[2].position.z = -5.0
	manager._sync_secondary_screens()
	assert(manager._force_redraw, "Moved closer, it is averaged less")
	# Fast displays leave no time for the wide averaging.
	for case in [[72.0, true], [120.0, true], [144.0, false], [207.0, false], [90.0, true]]:
		var was: bool = manager.renderer.wide
		manager._force_redraw = false
		main.display_refresh_rate = case[0]
		manager._sync_averaging()
		assert(manager.renderer.wide == case[1], "Wide averaging at %d Hz" % case[0])
		assert(manager._force_redraw == (was != case[1]), "Only a change is drawn again")
	manager._force_redraw = false
	main.settings.text_smoothing = false
	manager._sync_secondary_screens()
	assert(manager._force_redraw and manager.renderer.screens.all(func(s): return s.shown == Vector2.ZERO), "Text Smoothing turns it off on all")
	main.free()

func _screen(rect: Rect2i) -> VRScreen:
	var screen := VRScreen.new()
	screen.monitor = ScreenLayout.MonitorSpec.new()
	screen.monitor.frame_rect = rect
	return screen

func _close(a: float, b: float) -> bool:
	return absf(a - b) < 0.00001

func _test_screen_part() -> void:
	var main := FakeMain.new()
	main.layout = ScreenLayout.new()
	main.layout.frame_size = Vector2i(5120, 2880)
	main.media = Vector2i(5120, 2880)
	var native := NativeXrRendererManager.new(main)

	# A screen that fills the frame needs no crop.
	main.layout.frame_size = Vector2i(2560, 1440)
	main.media = Vector2i(2560, 1440)
	var whole := _screen(Rect2i(0, 0, 2560, 1440))
	var part := native.screen_part(whole)
	assert(part.pixels == Vector2i(2560, 1440))
	assert((part.crop as PackedFloat32Array).is_empty(), "A lone screen draws the whole frame")

	# Four screens in a 2x2 grid: the bottom-right one is its quarter, half a texel inset.
	main.layout.frame_size = Vector2i(5120, 2880)
	main.media = Vector2i(5120, 2880)
	var corner := _screen(Rect2i(2560, 1440, 2560, 1440))
	part = native.screen_part(corner)
	assert(part.pixels == Vector2i(2560, 1440))
	var crop: PackedFloat32Array = part.crop
	assert(crop.size() == 4)
	for i in 4: assert(_close(crop[i], 0.5), "A 1:1 screen must sample its own pixels exactly")
	var depth: PackedFloat32Array = native.depth_capture_crop(crop, Vector2i(5120, 2880))
	assert(_close(depth[0], 0.5 + 0.5 / 5120.0))
	assert(_close(depth[1], 0.5 + 0.5 / 2880.0))
	assert(_close(depth[2], 0.5 - 1.0 / 5120.0))
	assert(_close(depth[3], 0.5 - 1.0 / 2880.0))
	assert(native.depth_capture_crop(PackedFloat32Array(), Vector2i(5120, 2880)).is_empty())

	# A 2.24 m screen 1.97 m away spans about 1630 of a Quest 3's pixels, so 2560 get averaged.
	var shown: Vector2 = native.panel_pixels(Vector2(2.24, 1.26), 1.97, 25.0)
	assert(absf(shown.x - 1629.0) < 2.0 and absf(shown.y - 916.0) < 2.0, str(shown))
	assert(is_equal_approx(native.panel_pixels(Vector2(2.24, 1.26), 0.985, 25.0).x, shown.x * 2.0), "Twice as near, twice the pixels")
	assert(native.steady_size(Vector2.ZERO, shown) == shown)
	assert(native.steady_size(shown, shown * 1.01) == shown, "A small head movement must not alter still text")
	assert(native.steady_size(shown, shown * 1.05) == shown * 1.05, "Really moving closer must")

	# A decoded frame smaller than the planned one scales each screen's pixels with it.
	main.media = Vector2i(2560, 1440)
	part = native.screen_part(corner)
	assert(part.pixels == Vector2i(1280, 720), "Pixels follow the decoded frame, not the plan")

	# A screen without a monitor (the welcome surface) falls back to the whole frame.
	var welcome := VRScreen.new()
	part = native.screen_part(welcome)
	assert((part.crop as PackedFloat32Array).is_empty())
	assert(native.screen_part(null).is_empty())
	# Reusing this screen for a browser must not reuse its packed-monitor crop.
	var browser_tab := ScreenContentTab.new()
	browser_tab.id = &"browser:page:1"
	browser_tab.kind = ScreenContentTab.BROWSER
	browser_tab.locator = {"url":"about:blank"}
	corner.content_tabs.add(browser_tab)
	main.media = Vector2i(1920,1080)
	part = native.screen_part(corner)
	assert(part.pixels == main.media and (part.crop as PackedFloat32Array).is_empty())
	for screen in [whole, corner, welcome]:
		screen.free()
	main.free()
