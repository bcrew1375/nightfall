extends SceneTree

## Which pad events reach the host as a pad plugged in or out.

class Backend extends RefCounted:
	var arrivals := []
	var events := []
	func send_controller_arrival(slot, mask, _type, _flags, _capabilities): arrivals.append([slot, mask])
	func send_multi_controller_event(slot, mask, buttons, _lt, _rt, _lx, _ly, _rx, _ry): events.append([slot, mask, buttons])
	func send_keyboard_event(_code, _action, _modifiers): pass

class FakeMain extends Node3D:
	var is_streaming := true
	var stream_backend = Backend.new()
	var browser_prototype = null
	var is_xr_active := false
	var ui_controller = null
	var input_handler
	var state_manager := State.new()
	func _log(_message): pass

class State extends RefCounted:
	var saves := 0
	func save_state(): saves += 1

class Handler extends InputHandler:
	var pads := []
	func _android_pads() -> Array: return pads
	func desktop_input_blocked() -> bool: return false

const AXES := [{"id": 0, "min": -1.0}, {"id": 1, "min": -1.0}]

var owner: FakeMain
var handler: Handler
var sent: Backend

func _pad(id: int) -> Dictionary:
	# Godot knows no pad here, so its name is empty; so are these.
	return {"name": "", "id": id, "vendor": 0x054c, "product": 0x09cc, "axes": AXES}

func _start(ids: Array) -> void:
	if owner: owner.free()
	owner = FakeMain.new()
	handler = Handler.new(owner)
	owner.input_handler = handler
	sent = owner.stream_backend
	for i in ids.size():
		handler.pads.append(_pad(ids[i]))
		handler.on_joy_connection_changed(i, true)

func _press(device: int, buttons := 0x1000) -> void:
	handler.send_pad_state(device, 2, buttons, 0, 0, 0, 0, 0, 0)

func _init():
	# Changed, still there: the host keeps the pad, with nothing held.
	_start([10])
	_press(0)
	handler.on_joy_connection_changed(0, false)
	assert(sent.events[-1] == [0, 1, 0])
	handler.on_joy_connection_changed(0, true)
	_press(0)
	assert(sent.arrivals.size() == 1 and sent.events[-1] == [0, 1, 0x1000])
	assert(handler._changed_pads.is_empty())

	# Really gone: off the host at once; back again, it is a new pad in slot 0.
	handler.pads.clear()
	handler.on_joy_connection_changed(0, false)
	assert(sent.events[-1] == [0, 0, 0] and not handler.gamepads.has(0))
	handler.pads.append(_pad(11))
	handler.on_joy_connection_changed(0, true)
	_press(0)
	assert(sent.arrivals.size() == 2 and sent.arrivals[-1] == [0, 1])

	# Dropped and already back under a new Android ID: a real reconnection.
	handler.pads = [_pad(12)]
	handler.on_joy_connection_changed(0, false)
	assert(sent.events[-1] == [0, 0, 0])

	# Two pads of one model, the first unplugged, the second then renumbered by
	# Godot: it keeps host slot 1 and doesn't appear twice.
	_start([20, 21])
	assert(handler._layouts[0].android_id == 20 and handler._layouts[1].android_id == 21)
	_press(0)
	_press(1)
	handler.pads.remove_at(0)
	handler.on_joy_connection_changed(0, false)
	assert(sent.events[-1] == [0, 0b10, 0])
	handler.on_joy_connection_changed(1, false)
	handler.on_joy_connection_changed(0, true)
	_press(0)
	assert(sent.arrivals.size() == 2 and sent.events[-1] == [1, 0b10, 0x1000])

	# Both changed at once, as when the headset refreshes its input devices.
	_start([30, 31])
	_press(1)
	for device in [0, 1]:
		handler.on_joy_connection_changed(device, false)
		handler.on_joy_connection_changed(device, true)
	_press(1)
	assert(sent.arrivals.size() == 1 and sent.events.all(func(event): return event[1] == 1))

	# Turning controller mode off lets go of the Quest pad's buttons but leaves it
	# plugged in; on again, it is the same pad.
	_start([40])
	var mapper := ControllerMapper.new(owner)
	mapper.active = true
	_press(GamepadSlots.QUEST_PAD)
	mapper._deactivate()
	assert(sent.events[-1] == [0, 1, 0], "Still plugged in, nothing held")
	mapper.active = true
	_press(GamepadSlots.QUEST_PAD)
	assert(sent.arrivals.size() == 1 and sent.events[-1] == [0, 1, 0x1000])
	# A physical pad used while it is on gets the next place.
	_press(0)
	assert(sent.arrivals[-1] == [1, 0b11])

	# Used while it is off, the physical pad takes its place as the host's first.
	_start([41])
	mapper.main = owner
	mapper.active = true
	_press(GamepadSlots.QUEST_PAD)
	mapper._deactivate()
	_press(0)
	assert(sent.events[-2] == [0, 0, 0] and sent.arrivals[-1] == [0, 1] and sent.events[-1] == [0, 1, 0x1000])
	_press(0)
	assert(sent.arrivals.size() == 2)
	var count := sent.events.size()
	mapper._deactivate() # Not there: nothing to say.
	assert(sent.events.size() == count)

	# Set not to stay connected, the Quest pad is unplugged each time, and is back as the first on its
	# next input; also when the controllers become a keyboard and mouse instead.
	_start([42])
	mapper.main = owner
	mapper.toggle_keep_pad_when_off()
	assert(owner.state_manager.saves == 1 and sent.events.is_empty())
	for way in ["off", "kbm"]:
		mapper.active = true
		_press(GamepadSlots.QUEST_PAD)
		assert(sent.arrivals[-1] == [0, 1] and sent.events[-1] == [0, 1, 0x1000])
		if way == "off": mapper._deactivate()
		else: mapper.set_type(ControllerMapper.CtrlType.KBMOUSE)
		assert(sent.events[-1] == [0, 0, 0] and not handler.gamepads.has(GamepadSlots.QUEST_PAD), way)
	mapper.set_type(ControllerMapper.CtrlType.GAMEPAD)
	assert(sent.arrivals.size() == 2)
	# A change between the two gamepad layouts keeps it. A physical one stays where it is.
	_press(GamepadSlots.QUEST_PAD)
	mapper.set_type(ControllerMapper.CtrlType.PAD_ABXY)
	assert(sent.events[-1] == [0, 1, 0])
	_press(0)
	mapper._deactivate()
	assert(sent.events[-1] == [0, 0b10, 0])
	_press(0)
	assert(sent.events[-1] == [1, 0b10, 0x1000])
	# Turned off while mapping is off, one left plugged in goes at once; while it is on, it stays.
	for on in [false, true]:
		_start([43])
		mapper.main = owner
		mapper.keep_pad_when_off = true
		mapper.active = true
		_press(GamepadSlots.QUEST_PAD)
		if not on: mapper._deactivate()
		mapper.toggle_keep_pad_when_off()
		assert(handler.gamepads.has(GamepadSlots.QUEST_PAD) == on)
	mapper.free()
	owner.free()
	print("All gamepad connection tests passed")
	quit()
