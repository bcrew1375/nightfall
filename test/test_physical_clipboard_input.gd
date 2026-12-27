extends SceneTree
class Browser extends RefCounted:
	var active := true
	var edits: Array = []
	var keys: Array = []
	func _edit_raw(operation): edits.append(operation)
	func physical_key(event): keys.append([event.keycode,event.pressed])
class Sources extends RefCounted:
	var browser: RefCounted
	func focused_browser(): return browser
class Sharing extends RefCounted:
	var operations: Array = []
	var pending: Callable
	func perform(operation, send):
		operations.append(operation)
		pending = send
class Backend extends RefCounted:
	var keys: Array = []
	var mouse_buttons: Array = []
	var moves: Array = []
	func send_mouse_move_event(x, y): moves.append([x,y])
	var scroll: Array = []
	func send_keyboard_event(code, action, _modifiers): keys.append([code,action])
	func send_mouse_button_event(action, button): mouse_buttons.append([action,button])
	func send_high_res_scroll_event(amount): scroll.append(["vertical",amount])
	func send_high_res_hscroll_event(amount): scroll.append(["horizontal",amount])
class Owner extends Node3D:
	var pcvr_handover = null
	var is_xr_active := false
	var ui_visible := false
	var is_streaming := true
	var mouse_captured_by_stream := false
	var suppress_input_frames := 0
	var ui_viewport := SubViewport.new()
	var screen_sources := Sources.new()
	var clipboard_sharing := Sharing.new()
	var stream_backend := Backend.new()
func event(code, pressed := true, ctrl := false):
	var value := InputEventKey.new()
	value.keycode = code
	value.pressed = pressed
	value.ctrl_pressed = ctrl
	return value
func mouse_event(button: int, pressed: bool, factor := 1.0) -> InputEventMouseButton:
	var value := InputEventMouseButton.new()
	value.button_index = button
	value.pressed = pressed
	value.factor = factor
	return value
func _init(): call_deferred("run")
func run():
	var owner := Owner.new()
	root.add_child(owner)
	owner.add_child(owner.ui_viewport)
	var handler := InputHandler.new(owner)
	# A delayed host paste must synthesize Ctrl after the physical key releases.
	handler.handle_input(event(KEY_CTRL))
	handler.handle_input(event(KEY_V,true,true))
	handler.handle_input(event(KEY_V,false,true))
	handler.handle_input(event(KEY_CTRL,false))
	assert(owner.clipboard_sharing.operations == ["paste"])
	owner.clipboard_sharing.pending.call()
	assert(owner.stream_backend.keys == [[KEY_CTRL,3],[KEY_CTRL,4],[KEY_CTRL,3],[KEY_V,3],[KEY_V,4],[KEY_CTRL,4]])
	# Within the existing mouse capture mode, translate Godot indices to wire
	# buttons and use scroll packets instead of fake button press/releases.
	owner.mouse_captured_by_stream = true
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
		handler.handle_input(mouse_event(button, true))
		handler.handle_input(mouse_event(button, false))
	assert(owner.stream_backend.mouse_buttons == [[7,1],[8,1],[7,2],[8,2],[7,3],[8,3],[7,4],[8,4],[7,5],[8,5]])
	owner.stream_backend.mouse_buttons.clear()
	for button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		handler.handle_input(mouse_event(button, true, 0.5))
		handler.handle_input(mouse_event(button, false, 0.5))
	assert(owner.stream_backend.scroll == [["vertical",60],["vertical",-60],["horizontal",-60],["horizontal",60]])
	assert(owner.stream_backend.mouse_buttons.is_empty())
	assert(handler._forwarded_mouse_buttons.is_empty())
	# Cleanup sends the translated wire button, not the original Godot index.
	handler.handle_input(mouse_event(MOUSE_BUTTON_RIGHT, true))
	handler.release_host_inputs()
	assert(owner.stream_backend.mouse_buttons == [[7,3],[8,3]])
	owner.mouse_captured_by_stream = false
	owner.is_xr_active = true
	owner.stream_backend.mouse_buttons.clear()
	owner.stream_backend.scroll.clear()
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(0.5, -0.5)
	handler.handle_input(motion)
	handler.handle_input(motion)
	assert(owner.stream_backend.moves == [[1,-1]])
	handler.handle_input(mouse_event(MOUSE_BUTTON_WHEEL_DOWN, true, 0.5))
	assert(owner.stream_backend.scroll == [["vertical",-60]])
	var touch := mouse_event(MOUSE_BUTTON_LEFT, true)
	touch.device = InputEvent.DEVICE_ID_EMULATION
	handler.handle_input(touch)
	# A controller can change focus mid-drag without another mouse event.
	handler.handle_input(mouse_event(MOUSE_BUTTON_RIGHT, true))
	owner.ui_visible = true
	handler.check_xr_mouse_focus()
	assert(owner.stream_backend.mouse_buttons == [[7,3],[8,3]])
	handler.handle_input(mouse_event(MOUSE_BUTTON_LEFT, true))
	owner.ui_visible = false
	handler.handle_input(mouse_event(MOUSE_BUTTON_RIGHT, false))
	owner.screen_sources.browser = Browser.new()
	motion.relative = Vector2(4, 5)
	handler.handle_input(motion)
	handler.handle_input(mouse_event(MOUSE_BUTTON_LEFT, true))
	owner.screen_sources.browser = null
	owner.is_streaming = false
	handler.handle_input(motion)
	assert(owner.stream_backend.mouse_buttons == [[7,3],[8,3]])
	assert(owner.stream_backend.moves == [[1,-1]])
	assert(not owner.mouse_captured_by_stream)
	owner.is_xr_active = false

	# Browser typing works without a desktop connection; copy uses shared routing.
	owner.is_streaming = false
	var browser := Browser.new()
	owner.screen_sources.browser = browser
	handler.handle_input(event(KEY_A))
	handler.handle_input(event(KEY_A,false))
	handler.handle_input(event(KEY_C,true,true))
	handler.handle_input(event(KEY_C,false,true))
	owner.clipboard_sharing.pending.call()
	assert(browser.keys == [[KEY_A,true],[KEY_A,false]])
	assert(browser.edits == ["copy"])
	owner.free()
	print("Physical clipboard input tests passed")
	quit()
