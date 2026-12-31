extends SceneTree

class Lifecycle extends RefCounted:
	var phase := SessionLifecycle.Phase.CONNECTING
	func is_reconnecting() -> bool: return false
	func is_restarting() -> bool: return phase == SessionLifecycle.Phase.RESTARTING

class Settings extends RefCounted:
	var host := HostSettings.new()

class Controller extends RefCounted:
	var _last_applied_virtual_count := 0

class State extends RefCounted:
	var saves := 0
	func save_host_state() -> void: saves += 1

class Welcome extends RefCounted:
	var notice := ""
	func show_notice(message: String) -> void: notice = message

class Owner extends Node3D:
	var session_lifecycle := Lifecycle.new()
	var welcome_screen := Welcome.new()
	var _ui_status_label := Label.new()
	var restored := ""
	var settings := Settings.new()
	var settings_controller := Controller.new()
	var state_manager := State.new()
	func _log(_message: String) -> void: pass
	func restore_after_failed_connect(message: String) -> void: restored = message

func _init() -> void:
	var owner := Owner.new()
	var stream := StreamManager.new(owner)
	# No backend is supplied: deleting a host or starting pairing would fail.
	var missing := "Session URL not found in response. Game may be stuck."
	stream._on_v2_launch_response({"status": "error", "message": missing})
	assert(owner.restored == "Launch failed: " + missing)
	assert(owner.welcome_screen.notice == owner.restored)
	# A busy host must not receive an immediate second launch via bypass.
	stream._meteor = {"ports": {"https": 48984}}
	var busy := "Another stream operation is still running. Retry after it completes"
	stream._on_v2_launch_response({"status": "error", "message": busy})
	assert(owner.restored == "Launch failed: " + busy)
	assert(not stream._meteor.is_empty())
	for message in [missing, "Launch/Resume failed (-1): Timeout was reached"]:
		stream._on_v2_launch_response({"status": "error", "message": message})
		assert(owner.restored == "Launch failed: " + message)
		assert(not stream._meteor.is_empty())
	# A saved virtual monitor survives a failed first connection.
	owner.settings.host.virtual_display_count = 1
	stream._launched_virtual_count = 1
	stream._on_v2_launch_response({"status": "error", "message": missing})
	assert(owner.settings.host.virtual_display_count == 1 and owner.state_manager.saves == 0)
	# One added to a running stream is dropped when the host can't start it.
	owner.session_lifecycle.phase = SessionLifecycle.Phase.RESTARTING
	owner.settings_controller._last_applied_virtual_count = 1
	stream._on_v2_launch_response({"status": "error", "message": missing})
	assert(owner.settings.host.virtual_display_count == 0 and owner.state_manager.saves == 1)
	assert(owner.settings_controller._last_applied_virtual_count == 0)
	# A restart with the monitors that already worked keeps them.
	owner.settings.host.virtual_display_count = 1
	stream._streamed_virtual_count = 1
	stream._on_v2_launch_response({"status": "error", "message": missing})
	assert(owner.settings.host.virtual_display_count == 1 and owner.state_manager.saves == 1)
	owner._ui_status_label.free()
	owner.free()
	print("All stream_launch_failure tests passed")
	quit()
