extends SceneTree

func _init():
	_test_single_identity()
	_test_mirrored_monitors()
	_test_split_h()
	_test_validate_catches_short_overflow()
	_test_round_trip()
	_test_rescale_preserves_capture_metadata()
	print("All screen_layout tests passed")
	quit()

func _test_single_identity():
	var l = ScreenLayout.single(Vector2i(1920, 1080))
	assert(l.validate(l.frame_size) == "")
	assert(l.monitors.size() == 1)
	assert(l.uv_region_for(l.monitors[0]) == Vector4(0, 0, 1, 1))

func _test_rescale_preserves_capture_metadata():
	var layout := ScreenLayout.single(Vector2i(1920,1080))
	layout.monitors[0].capturable = false
	layout.monitors[0].hint = {"color": {"hdr_enabled": true}, "source_kind": "physical"}
	var scaled := layout.rescale_to(Vector2i(960,540))
	assert(not scaled.monitors[0].capturable, "Rescaling must not make an unavailable output capturable")
	assert(scaled.monitors[0].hint.color.hdr_enabled)
	scaled.monitors[0].hint.color.hdr_enabled = false
	assert(layout.monitors[0].hint.color.hdr_enabled, "Rescaling must not alias host metadata")

## A KDE host's plan with two mirrored monitors and one virtual monitor: every
## monitor is listed, and the mirrored one can still be added.
func _test_mirrored_monitors():
	var monitor := func(id: String, name: String, enabled: bool, desktop: Array, frame: Array, hint := {}) -> Dictionary:
		return {"id": id, "label": name, "enabled": enabled, "capturable": true, "is_primary": id == "m0", "desktop_rect": desktop, "frame_rect": frame, "hint": hint}
	var layout := ScreenLayout.from_dict({"version": 1, "source": "host_manifest", "planned": true, "frame_size": [2560, 2880],
		"desktop_bounds": [0, 0, 5120, 1440], "any_selection": true, "virtual_modes_supported": true, "monitors": [
			monitor.call("m0", "DP-1", true, [0, 0, 2560, 1440], [0, 0, 2560, 1440]),
			monitor.call("m1", "HDMI-A-1", false, [0, 0, 2560, 1440], [0, 0, 0, 0]),
			monitor.call("v1", "Virtual-Nightfall-Virtual-1", true, [2560, 0, 2560, 1440], [0, 1440, 2560, 1440], {"virtual": true})]})
	assert(layout.validate(layout.frame_size) == "")
	assert(layout.monitors.size() == 3 and layout.enabled_monitors().size() == 2)
	assert(layout.monitors[1].capturable and not layout.monitors[1].enabled)

func _test_split_h():
	var l = ScreenLayout.split_h(Vector2i(3840, 1080), 2)
	assert(l.validate(l.frame_size) == "")
	assert(l.monitors.size() == 2)
	assert(l.monitors[0].frame_rect.size.x + l.monitors[1].frame_rect.size.x == 3840)

func _test_validate_catches_short_overflow():
	var l = ScreenLayout.single(Vector2i(1920, 1080))
	l.desktop_bounds.size = Vector2i(40000, 1080)
	assert(l.validate(l.frame_size) != "")

func _test_round_trip():
	var l = ScreenLayout.split_h(Vector2i(2560, 1080), 2)
	var d = l.to_dict()
	var json = JSON.stringify(d)
	var back = ScreenLayout.from_dict(JSON.parse_string(json))
	assert(back.monitors.size() == l.monitors.size())
	assert(back.monitors[0].frame_rect == l.monitors[0].frame_rect)
