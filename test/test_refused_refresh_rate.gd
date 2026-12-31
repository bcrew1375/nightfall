extends SceneTree
## A headset that refuses the picked rate (165 Hz on some Quest 3 versions) must
## get a stream at the rate it really runs at, with the pick still saved.
const Settings = preload("res://src/settings_controller.gd")
const Streams = preload("res://src/stream_manager.gd")

class Headset extends XRInterfaceExtension:
	var reported: Array = [72.0, 80.0, 90.0, 120.0]
	var accepts: Array = [72.0, 80.0, 90.0, 120.0, 144.0, 207.0]
	var hz := 120.0
	func _get_name() -> StringName: return &"OpenXR"
	func get_available_display_refresh_rates() -> Array: return reported.duplicate()
	func get_display_refresh_rate() -> float: return hz
	func set_display_refresh_rate(rate: float) -> void:
		if accepts.has(rate): hz = rate

class UI extends RefCounted:
	func update_option_btn(button: Button, text: String) -> void: button.text = text

class Toast extends RefCounted:
	var shown: Array[String] = []
	func show(text: String, _camera: Node3D, _seconds: float) -> void: shown.append(text)

class Mapper extends RefCounted:
	var _guide_waiting := false

class Owner extends Node3D:
	var settings := AppSettings.new()
	var settings_controller
	var ui_controller := UI.new()
	var composition_toast := Toast.new()
	var controller_mapper := Mapper.new()
	var xr_camera: Node3D
	var _ui_fps_btn := Button.new()
	var is_xr_active := true
	var is_streaming := true
	var device_is_quest3 := true
	var display_refresh_rate := 72.0
	func _log(_text: String) -> void: pass
	# Or a refused rate would be stored in this PC's real SteamVR settings.
	func _xr_runtime_is_steamvr() -> bool: return false

func _init() -> void:
	_run()

func _run() -> void:
	await process_frame
	var limit := Settings.refused_fps_limit
	assert(limit.call(165, [72.0, 90.0, 120.0], 120.0) == 120)
	assert(limit.call(144, [72.0, 90.0, 120.0], 144.0) == 0, "Accepted, though not listed")
	assert(limit.call(60, [72.0, 90.0, 120.0], 120.0) == 0, "60 fps runs at a multiple")
	assert(limit.call(90, [72.0, 90.0, 120.0], 72.0) == 0, "Listed, only reported late")
	assert(limit.call(90, [72.0], 72.0) == 72)
	assert(limit.call(165, [72.0], 0.0) == 0, "Unknown rate")

	var real := XRServer.find_interface("OpenXR")
	if real: XRServer.remove_interface(real)
	var headset := Headset.new()
	XRServer.add_interface(headset)
	var owner := Owner.new()
	root.add_child(owner)
	var settings = Settings.new(owner)
	owner.settings_controller = settings
	var streams = Streams.new(owner)
	var host = owner.settings.host

	host.stream_fps = 120
	assert(await settings.apply_display_refresh_rate())
	var bitrate_120: int = streams._auto_bitrate(1280, 720)
	await settings.notify_refused_fps()
	assert(owner.composition_toast.shown.is_empty())

	host.stream_fps = 165
	assert(await settings.apply_display_refresh_rate())
	assert(owner.display_refresh_rate == 120.0)
	assert(streams.effective_stream_fps() == 120, "Stream at the rate the headset runs at")
	assert(Engine.max_fps == 120)
	assert(streams._auto_bitrate(1280, 720) == bitrate_120)
	assert(host.stream_fps == 165, "The pick stays saved")
	settings.refresh_pcvr_timing_ui()
	assert(owner._ui_fps_btn.text == "165")

	# The controller mode guide keeps its place; the next stream start says it.
	owner.controller_mapper._guide_waiting = true
	await settings.notify_refused_fps()
	assert(owner.composition_toast.shown.is_empty())
	owner.controller_mapper._guide_waiting = false
	await settings.notify_refused_fps()
	assert(await settings.apply_display_refresh_rate())
	await settings.notify_refused_fps()
	assert(owner.composition_toast.shown.size() == 1, "Said once")
	assert(owner.composition_toast.shown[0] == "165 Hz isn't available. Using 120 Hz.")

	# PCVR keeps its own rate, and leaves the limit alone.
	assert(settings.pcvr_timing.begin(60, 120))
	assert(await settings.apply_display_refresh_rate())
	assert(streams.effective_stream_fps() == 60)
	settings.pcvr_timing.end()
	assert(streams.effective_stream_fps() == 120)

	# Another pick is used as it is, even before the headset is asked.
	host.stream_fps = 144
	assert(streams.effective_stream_fps() == 144)
	assert(await settings.apply_display_refresh_rate())
	assert(streams.effective_stream_fps() == 144 and Engine.max_fps == 144)

	# A headset update that allows 165 takes effect by itself.
	host.stream_fps = 165
	headset.accepts.append(165.0)
	assert(await settings.apply_display_refresh_rate())
	assert(streams.effective_stream_fps() == 165 and Engine.max_fps == 165)

	Engine.max_fps = 0
	XRServer.remove_interface(headset)
	if real: XRServer.add_interface(real) # Godot removes it itself on exit.
	owner._ui_fps_btn.free()
	owner.queue_free()
	print("All refused_refresh_rate tests passed")
	quit()
