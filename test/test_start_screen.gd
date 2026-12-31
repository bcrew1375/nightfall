extends SceneTree
## Connection Settings: which screen a new connection starts on.
const Page = preload("res://src/connection_settings_page.gd")

func _init() -> void:
	_test_plan()
	_test_monitors_from_layout()
	_test_overlapping()
	_test_page_text()
	_test_stream_size()
	_test_persistence()
	print("All start_screen tests passed")
	quit()

const KNOWN := [
	{"label": "DP-1", "width": 2560, "height": 1440, "primary": true},
	{"label": "HDMI-1", "width": 3440, "height": 1440, "primary": false},
]

func _test_plan() -> void:
	assert(StartScreen.plan("", true, KNOWN).is_empty(), "As last time changes nothing")
	var v := StartScreen.plan("virtual", true, KNOWN)
	assert(v.virtual and not v.fell_back)
	var fallback := StartScreen.plan("virtual", false, KNOWN)
	assert(not fallback.virtual and fallback.fell_back and fallback.outputs == "DP-1", "No Meteor: the PC's main monitor")
	assert(StartScreen.plan("virtual", false, []).outputs == "", "Never connected: the host's choice")
	assert(StartScreen.plan("physical:HDMI-1", true, KNOWN).outputs == "HDMI-1")
	assert(StartScreen.plan("physical:DP-9", true, KNOWN).outputs == "DP-1", "A monitor that's gone: the main one")
	assert(StartScreen.plan("physical:", true, []).outputs == "")

func _monitor(id: String, label: String, position: Vector2i, size: Vector2i, virtual := false) -> ScreenLayout.MonitorSpec:
	var m := ScreenLayout.MonitorSpec.new()
	m.id = StringName(id)
	m.label = label
	m.desktop_rect = Rect2i(position, size)
	m.frame_rect = Rect2i(Vector2i.ZERO, size)
	if virtual: m.hint = {"virtual": true}
	return m

func _test_monitors_from_layout() -> void:
	var layout := ScreenLayout.new()
	var right := _monitor("m1", "HDMI-1", Vector2i(2560, 0), Vector2i(3440, 1440))
	right.is_primary = true # The stream's primary isn't the PC's main monitor.
	layout.monitors.append(right)
	layout.monitors.append(_monitor("m0", "DP-1", Vector2i.ZERO, Vector2i(2560, 1440)))
	layout.monitors.append(_monitor("v1", "", Vector2i(6000, 0), Vector2i(1920, 1080), true))
	var known := StartScreen.monitors_from_layout(layout)
	assert(known.size() == 2 and known[0].label == "DP-1" and known[0].primary and not known[1].primary, str(known))
	assert(known[1].width == 3440)
	var last := StartScreen.describe_primary(layout)
	assert(last.label == "HDMI-1" and not last.virtual and last.width == 3440)
	# Windows: uncaptured monitors all report the origin; their last known main flag stays.
	var unplaced := ScreenLayout.new()
	unplaced.monitors.append(_monitor("m0", "\\\\.\\DISPLAY1", Vector2i.ZERO, Vector2i(2560, 1440)))
	unplaced.monitors.append(_monitor("m1", "\\\\.\\DISPLAY2", Vector2i.ZERO, Vector2i(1920, 1080)))
	unplaced.monitors.append(_monitor("v1", "", Vector2i(4480, 0), Vector2i(2560, 1440), true))
	var before := [{"label": "\\\\.\\DISPLAY1", "primary": false}, {"label": "\\\\.\\DISPLAY2", "primary": true}]
	known = StartScreen.monitors_from_layout(unplaced, before)
	assert(known.size() == 2 and not known[0].primary and known[1].primary, str(known))
	known = StartScreen.monitors_from_layout(unplaced)
	assert(not known[0].primary and not known[1].primary, "Unknown positions name no main monitor")
	before[0].primary = true
	known = StartScreen.monitors_from_layout(unplaced, before)
	assert(not known[0].primary and not known[1].primary, "Two remembered main monitors are no answer either")
	assert(StartScreen.main_label(known) == "\\\\.\\DISPLAY1", "The host's first is still the fallback")

func _test_stream_size() -> void:
	var sizes := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440)]
	var host := HostSettings.new()
	assert(Page.picks_stream_size(host), "A PC that reports no monitors: the user picks")
	assert(Page.open_button_text(host, sizes).ends_with("1920 × 1080"), "The start page names the size")
	host.resolution_idx = 2
	assert(Page.open_button_text(host, sizes).ends_with("2560 × 1440"))
	host.start_screen = StartScreen.VIRTUAL
	assert(not Page.open_button_text(host, sizes).contains("×"), "A virtual monitor has its own size")
	host.start_screen = StartScreen.AS_LAST_TIME
	host.known_monitors = KNOWN
	assert(not Page.picks_stream_size(host) and not Page.open_button_text(host, sizes).contains("×"))
	host.known_monitors = []
	host.is_polaris_host = true
	assert(not Page.picks_stream_size(host), "A PC that reports its size sets its own")

func _test_page_text() -> void:
	var list := Page.choices([])
	assert(list.size() == 2 and list[0].id == "physical:" and list[1].id == "virtual", "Never connected: one PC monitor")
	assert(Page.shown_choice("", {}, list) == "physical:", "Before any stream, the PC monitor")
	list = Page.choices(KNOWN)
	assert(list.size() == 3 and list[0].text.contains("2560 × 1440") and list[0].text.contains("main"))
	var last_virtual := {"virtual": true, "label": "", "width": 1920, "height": 1080}
	var last_hdmi := {"virtual": false, "label": "HDMI-1", "width": 3440, "height": 1440}
	assert(Page.shown_choice("", last_virtual, list) == "virtual", "The last stream's screen is highlighted")
	assert(Page.shown_choice("", last_hdmi, list) == "physical:HDMI-1")
	assert(Page.shown_choice("physical:DP-1", last_virtual, list) == "physical:DP-1", "A pick wins")
	assert(Page.shown_choice("physical:DP-9", {"virtual": false, "label": "DP-9"}, list) == "physical:DP-1", "A monitor that's gone: the first")
	assert(Page.last_stream_text({}, KNOWN).contains("none"))
	assert(Page.last_stream_text({"virtual": false, "label": "HDMI-1", "width": 3440, "height": 1440}, KNOWN).contains("Monitor 2"))
	assert(Page.last_stream_text({"virtual": true, "label": "", "width": 1920, "height": 1080}, KNOWN).contains("Virtual"))

## Mirrored monitors: the host can't capture one of them alone by name.
func _test_overlapping() -> void:
	var size := Vector2i(2560, 1440)
	var layout := ScreenLayout.new()
	layout.monitors = [_monitor("m0", "DP-1", Vector2i.ZERO, size), _monitor("m1", "HDMI-A-1", Vector2i.ZERO, size),
		_monitor("m2", "DP-2", Vector2i(2560, 0), size)]
	layout.monitors[1].enabled = false
	layout.monitors[2].enabled = false
	var mirrored := StartScreen.overlapping(layout, true, [])
	assert(mirrored == ["DP-1", "HDMI-A-1"], "Side by side isn't covered")
	assert(StartScreen.overlapping(layout, false, mirrored).is_empty(), "A plain list for one monitor: no longer mirrored")
	layout.monitors.append(_monitor("v1", "virtual-1", Vector2i(5120, 0), size, true))
	assert(StartScreen.overlapping(layout, false, mirrored) == mirrored, "Several screens say nothing about it")
	assert(StartScreen.launch_outputs("DP-1", 0, mirrored) == "")
	assert(StartScreen.launch_outputs("DP-1", 1, mirrored) == "DP-1", "Packed with a virtual monitor: named")
	assert(StartScreen.launch_outputs("DP-1,HDMI-A-1", 0, mirrored) == "DP-1,HDMI-A-1")
	assert(StartScreen.launch_outputs("DP-2", 0, mirrored) == "DP-2")
	assert(StartScreen.launch_outputs("DP-1", 0, []) == "DP-1")

func _test_persistence() -> void:
	var host := HostSettings.new()
	host.start_screen = "physical:DP-1"
	host.start_virtual_size = Vector2i(2560, 1440)
	host.known_monitors = KNOWN.duplicate(true)
	host.overlapping_monitors = ["DP-1"]
	host.last_primary = {"virtual": true, "label": "", "width": 1920, "height": 1080}
	var config := ConfigFile.new()
	SettingsPersistence.write_host(config, "10.0.0.2", host)
	var text := config.encode_to_text()
	var back := ConfigFile.new()
	back.parse(text)
	assert(back.get_value("10.0.0.2", "start_screen") == "physical:DP-1")
	assert(back.get_value("10.0.0.2", "start_virtual_size") == [2560, 1440])
	assert(back.get_value("10.0.0.2", "known_monitors").size() == 2)
	assert(back.get_value("10.0.0.2", "overlapping_monitors") == ["DP-1"])
