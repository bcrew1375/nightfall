class_name XRInteraction
extends RefCounted

var _browser_right_click := false

var main: Node3D
var pointer_on_ui: bool = false
var _tab_ray_exclusions: Array[CollisionObject3D] = []
var _tab_priority_ray: RayCast3D

var _active_hand: String = "right"
var _pinch_start_time: float = 0.0
var _pinch_start_pos: Vector2 = Vector2.ZERO
var _pinch_start_screen: VRScreen = null
var _click_pending_release: bool = false
var _trigger_was_pressed: bool = false
var _grip_was_pressed: bool = false
var _trigger_press_msec: int = -1
var _grip_press_msec: int = -1
var _double_click_chord_active: bool = false
var _corner_resize_started: bool = false
var _auto_primary: String = ""
var _auto_reset_timer: float = 0.0
var _right_on_screen: bool = false
var _left_on_screen: bool = false
var _other_hand_clicking: bool = false
var _secondary_press_viewport: SubViewport = null
var _secondary_press_was_keyboard: bool = false
var _right_inactive_time: float = 0.0
var _left_inactive_time: float = 0.0
var _last_known_right_pos: Vector3 = Vector3.ZERO
var _last_known_left_pos: Vector3 = Vector3.ZERO
var _last_known_right_rot: Vector3 = Vector3.ZERO
var _last_known_left_rot: Vector3 = Vector3.ZERO

var _primary_ui_pixel: Vector2 = Vector2(-1, -1)
var _secondary_ui_pixel: Vector2 = Vector2(-1, -1)
var _ui_button_states: Array = []
var _last_ui_style: Dictionary = {}
var _screen_shortcut_press_active: bool = false
var _browser_press_owner: RefCounted
var _last_pointer_screen: VRScreen
var _last_hand_input_state: String = ""
var _tab_drag = preload("res://src/tab_drag_state.gd").new()
var _tab_preview: TabDragPreview
var _tab_drag_title := ""
var _tab_drag_point := Vector3.ZERO

## The label by the pointer: the dragged tab's, a screen's width while its
## corner is dragged or how far and which way it is while it is moved, else "".
func tab_drag_title() -> String:
	if _corner_dragged(): return width_label(main.grabbed_corner_screen.mesh_size.x)
	if _screen_dragged(): return place_label(WorkspaceStability.direction_from(WorkspaceStability.centre_of(main), main.grabbed_node.global_position))
	return _tab_drag_title

## Whether the thumbstick can take the number on that label up, and down; empty
## when it does nothing to it.
func tab_drag_stick() -> Array:
	if not _stick_sets_number(): return []
	var limits := _number_limits()
	var value := _held_number()
	return [value < limits.y - 0.001, value > limits.x + 0.001]

var _stick := StickSteps.new()
## A stick pushed while a screen is held doesn't scroll, nor once let go until it is back.
var _stick_was_for_screen := false

## Held by a corner the thumbstick sets a screen's width, by a bar its distance,
## unless the grid decides that.
func _stick_sets_number() -> bool:
	if not main.is_xr_active or main._is_using_hands: return false
	if main.controller_mapper and main.controller_mapper.is_active(): return false
	if main.virtual_keyboard and main.virtual_keyboard.trackpad_active: return false
	if _corner_dragged(): return true
	if not _screen_dragged() or _screen_grab == null: return false
	return _screen_grab.free or main.grabbed_node == main.primary_screen or not main.settings.lays_out_grid()

func _held_number() -> float:
	return main.grabbed_corner_screen.mesh_size.x if _corner_dragged() else main.placement_grid.distance(main.grabbed_node)

## The least and most it goes to.
func _number_limits() -> Vector2:
	if not _corner_dragged(): return _distance_limits()
	var screen: VRScreen = main.grabbed_corner_screen
	if screen.corner_limits != Vector2.ZERO: return screen.corner_limits
	return ReachLimit.width_limits(screen.mesh_size.x / maxf(screen.mesh_size.y, 0.01), main.placement_grid.distance(screen), _most_share(screen))

## How many times as wide as it is far away a screen may be.
func _most_share(screen: VRScreen) -> float:
	return ScreenSnap.MOST_ROUND if screen.curvature >= 2 and main.settings.snaps_around() else ReachLimit.MOST_SHARE

## How near and far the held screen can be.
func _distance_limits() -> Vector2:
	var limits := ReachLimit.distance_limits(main.grabbed_node.mesh_size, _most_share(main.grabbed_node))
	if main.grabbed_node != main.primary_screen or _screen_grab == null or _screen_grab.free: return limits
	var carried: Vector2 = main.placement_grid.carry_limits(main.grab_start_primary_transform, main.grab_group_start_transforms)
	var both := Vector2(maxf(limits.x, carried.x), minf(limits.y, carried.y))
	return both if both.x <= both.y else limits

func _held_stick() -> Vector2:
	var hand = main.left_hand if _active_hand == "left" else main.right_hand
	return hand.get_vector2("primary") if hand else Vector2.ZERO

## The number the thumbstick asks for this frame, or 0.
func _stick_number() -> float:
	if not _stick_sets_number(): return 0.0
	var steps := _stick.step(_held_stick(), main.get_process_delta_time())
	if steps == 0: return 0.0
	var limits := _number_limits()
	return StickSteps.stepped(_held_number(), steps, limits.x, limits.y)

func tab_drag_point() -> Vector3:
	if _corner_dragged(): return main.grabbed_corner_screen.corner_handles[main.grabbed_corner_idx].global_position
	if _screen_dragged():
		if _held_bar == ScreenTabStrip.BAR_ACTION: return main.screen_sources.menu_for_screen(main.grabbed_node).bar_position()
		if _held_bar == SideGrabBars.ACTION and main.screen_shortcuts.side_bars.side != 0: return main.screen_shortcuts.side_bars.position()
		return main.grabbed_node.grab_bar.global_position
	return _tab_drag_point

## How the label is turned: a held screen's lies along it, also where it curves.
## Null for a tab, whose label faces the viewer.
func tab_drag_angle() -> Variant:
	var screen: VRScreen = null
	if _corner_dragged(): screen = main.grabbed_corner_screen
	elif _screen_dragged(): screen = main.grabbed_node
	if screen == null: return null
	var front := -screen.get_cylinder_normal_at(tab_drag_point()).normalized()
	var right := screen.global_basis.y.cross(front).normalized()
	return Basis(right, front.cross(right), front)

func _corner_dragged() -> bool:
	return main.grabbed_corner_idx >= 0 and is_instance_valid(main.grabbed_corner_screen)

func _screen_dragged() -> bool:
	return is_instance_valid(main.grabbed_node) and main.grabbed_node is VRScreen and not main.grabbed_node.room_held \
		and main.placement_grid != null

static func width_label(metres: float) -> String:
	return "%.1f m wide" % metres

## `from`: WorkspaceStability.direction_from(). With the width, all it takes to put a
## screen back in the same place.
static func place_label(from: Vector3) -> String:
	var ways: PackedStringArray = []
	var aside := roundi(from.y)
	var up := roundi(from.z)
	if aside != 0: ways.append("%d° %s" % [absi(aside), "right" if aside > 0 else "left"])
	if up != 0: ways.append("%d° %s" % [absi(up), "up" if up > 0 else "down"])
	return "%.1f m\n%s" % [from.x, " · ".join(ways) if not ways.is_empty() else "straight ahead"]

var _drag_scroll := ControllerDragScroll.new()
var _drag_scroll_screen: VRScreen
var _drag_scroll_browser: RefCounted
var _drag_scroll_uv := Vector2.ZERO
var _drag_scroll_token: Array = []
var _pointer_suspended := false
var _pointer_rearm_required := false

func set_application_suspended(suspended: bool) -> void:
	_pointer_suspended = suspended
	cancel_transient_interactions("application paused" if suspended else "application resumed")
	if not suspended and not main._is_using_hands:
		# Hand aiming uses top-level rays. Never reuse its last world-space
		# transform when physical controllers regain ownership after standby.
		for ray in [main.hand_raycast, main.left_hand_raycast]:
			if ray:
				ray.top_level = false
				ray.transform = Transform3D.IDENTITY

static func controller_pose_valid(hand: XRController3D) -> bool:
	if not hand or not hand.get_is_active() or not hand.get_has_tracking_data(): return false
	var pose := hand.get_pose()
	return pose != null and pose.has_tracking_data and pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE

func _pointer_input_ready(tracked: bool, pressed: bool) -> bool:
	if _pointer_suspended or not tracked:
		_pointer_rearm_required = true
		return false
	if _pointer_rearm_required:
		if pressed: return false
		_pointer_rearm_required = false
	return true

func _active_pointer_tracked() -> bool:
	if not main.is_xr_active: return true
	if main._is_using_hands:
		if hand_aim_available(): return hand_aim_valid(_active_hand)
		var tracker = XRServer.get_tracker("/user/hand_tracker/" + _active_hand)
		return tracker != null and tracker.get_has_tracking_data()
	return controller_pose_valid(main.left_hand if _active_hand == "left" else main.right_hand)

func _pointer_controls_held() -> bool:
	if _is_now_clicking() or _is_now_gripping(): return true
	if main.is_xr_active and not main._is_using_hands:
		for hand in [main.left_hand, main.right_hand]:
			if hand and (hand.get_float("trigger") > 0.1 or hand.get_float("grip") > 0.1): return true
	return false

# Chord mode waits this long before committing a grip to right-click, giving a
# near-simultaneous trigger press time to turn the pair into an explicit
# double-click. This stays below the existing 150 ms tap-vs-drag threshold.
const DOUBLE_CLICK_CHORD_MSEC := 80

func populate_ui_buttons(buttons: Array):
	_ui_button_states = buttons

func cancel_transient_interactions(reason: String = "") -> void:
	_hide_tab_preview()
	if main.get("placement_grid") != null: main.placement_grid.finish()
	var ui = main.get("ui_controller")
	if ui != null and ui.has_method("close_settings_popup"):
		ui.close_settings_popup()
	_tab_drag.cancel()
	if main.screen_sources:
		main.screen_sources.dragged_tab_source = null
		main.screen_sources.dragged_tab_id = &""
	_drag_scroll.cancel()
	_drag_scroll_screen = null
	_drag_scroll_browser = null
	_drag_scroll_token.clear()
	_pointer_rearm_required = true
	if main.screen_sources:
		main.screen_sources.cancel_browser_pointers_except()
	# Tracking poses are discontinuous across headset removal or app pause.
	# A saved drag baseline would move a screen when the next pose arrives.
	if main.is_streaming and main.stream_backend:
		if main.was_clicking and _pinch_start_screen != null:
			main.stream_backend.send_mouse_button_event(8, 1)
		if main.was_right_clicking and not _browser_right_click:
			main.stream_backend.send_mouse_button_event(8, 3)
	if _other_hand_clicking:
		_end_secondary_press(_secondary_ui_pixel)
	var moved_screen = main.grabbed_node is VRScreen or main.grabbed_corner_screen != null
	if is_instance_valid(main.grabbed_bar) and is_instance_valid(main.grabbed_node):
		_set_grab_bar_color(main.grabbed_bar, _bar_base_color(main.grabbed_node), 0.01)
	if is_instance_valid(main.grabbed_corner_screen):
		if main.grabbed_corner_idx >= 0 and main.grabbed_corner_idx < main.grabbed_corner_screen.corner_handles.size():
			_set_corner_color(main.grabbed_corner_screen.corner_handles[main.grabbed_corner_idx], Color.WHITE, 0.05)
		if _corner_resize_started:
			main.grabbed_corner_screen.end_corner_resize()
	main.grabbed_node = null
	main.grabbed_bar = null
	main.grabbed_corner_idx = -1
	main.grabbed_corner_screen = null
	main.grab_start_hand_basis = Basis()
	main.grab_start_node_basis = Basis()
	main.grab_start_node_euler = Vector3.ZERO
	main.grab_group_start_transforms.clear()
	main.grab_snap_candidate = Vector2i(-1, -1)
	main.was_clicking = false
	main.was_right_clicking = false
	_pinch_start_screen = null
	_pinch_start_time = 0.0
	_pinch_start_pos = Vector2.ZERO
	_click_pending_release = false
	_trigger_was_pressed = false
	_grip_was_pressed = false
	_trigger_press_msec = -1
	_grip_press_msec = -1
	_double_click_chord_active = false
	_corner_resize_started = false
	_screen_shortcut_press_active = false
	_browser_press_owner = null
	_secondary_press_viewport = null
	_secondary_press_was_keyboard = false
	pointer_on_ui = false
	if moved_screen and main.state_manager:
		main.state_manager.save_state()
	if not reason.is_empty():
		main._log("[INPUT] Cancelled transient interactions: %s" % reason)

func _init(owner: Node3D):
	main = owner

func get_active_raycast() -> RayCast3D:
	if not main.is_xr_active:
		return main.mouse_raycast
	if _active_hand == "left" and main.left_hand_raycast:
		return main.left_hand_raycast
	return main.hand_raycast

func _get_hand_raycast(hand: String) -> RayCast3D:
	if hand == "left" and main.left_hand_raycast:
		return main.left_hand_raycast
	return main.hand_raycast

func hand_aim_available() -> bool:
	return XRServer.get_tracker("/user/fbhandaim/left") != null or XRServer.get_tracker("/user/fbhandaim/right") != null

func hand_aim_valid(hand: String) -> bool:
	var tracker = XRServer.get_tracker("/user/fbhandaim/" + hand)
	if not tracker:
		return false
	var pose = tracker.get_pose("default")
	# The vendor plugin publishes system_gesture only on right and
	# menu_gesture only on left. bool(null) is an invalid constructor call.
	var gesture_name := "menu_gesture" if hand == "left" else "system_gesture"
	return pose != null and pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE and tracker.get_input(gesture_name) != true

func _get_hand_pinch_strength(tracker_name: String) -> float:
	var hand := "left" if tracker_name.ends_with("left") else "right"
	var aim = XRServer.get_tracker("/user/fbhandaim/" + hand)
	var runtime_strength := 0.0
	if aim:
		if not hand_aim_valid(hand):
			return 0.0
		runtime_strength = float(aim.get_input("index_pinch_strength"))
	var tracker = XRServer.get_tracker(tracker_name)
	if not tracker:
		return runtime_strength
	var thumb_flags = tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_THUMB_TIP)
	var index_flags = tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP)
	if (thumb_flags & 8) == 0 or (index_flags & 8) == 0:
		return runtime_strength
	var thumb_tip = tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_THUMB_TIP).origin
	var index_tip = tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
	var dist = (index_tip - thumb_tip).length()
	return maxf(runtime_strength, clampf(1.0 - (dist - 0.015) / (0.045 - 0.015), 0.0, 1.0))

func _get_hand_grasp_strength(tracker_name: String) -> float:
	var hand := "left" if tracker_name.ends_with("left") else "right"
	var aim = XRServer.get_tracker("/user/fbhandaim/" + hand)
	if aim:
		return float(aim.get_input("middle_pinch_strength")) if hand_aim_valid(hand) and not bool(aim.get_input("index_pinch")) else 0.0
	var tracker = XRServer.get_tracker(tracker_name)
	if not tracker:
		return 0.0
	# Prevent right-click if left-click is fully active
	if _get_hand_pinch_strength(tracker_name) > 0.85:
		return 0.0
	var thumb_flags = tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_THUMB_TIP)
	var middle_flags = tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP)
	if (thumb_flags & 8) == 0 or (middle_flags & 8) == 0:
		return 0.0
	var thumb_tip = tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_THUMB_TIP).origin
	var middle_tip = tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP).origin
	var dist = (middle_tip - thumb_tip).length()
	return clampf(1.0 - (dist - 0.015) / (0.045 - 0.015), 0.0, 1.0)

func _update_active_hand():
	if not main.is_xr_active:
		return
	if main._is_using_hands:
		# A press owns its hand until release, even when the other hand pinches.
		if main.was_clicking or main.was_right_clicking or main.grabbed_node or main.grabbed_corner_idx >= 0 or _trigger_was_pressed or _grip_was_pressed:
			return
		var right_has_data = false
		var left_has_data = false
		var right_tracker = XRServer.get_tracker("/user/hand_tracker/right")
		var left_tracker = XRServer.get_tracker("/user/hand_tracker/left")
		if right_tracker and right_tracker is XRHandTracker and right_tracker.get_has_tracking_data():
			right_has_data = true
		if left_tracker and left_tracker is XRHandTracker and left_tracker.get_has_tracking_data():
			left_has_data = true
		if hand_aim_available():
			right_has_data = hand_aim_valid("right")
			left_has_data = hand_aim_valid("left")
		var primary: int = main.controller_mapper.effective_primary_hand() if main.controller_mapper else ControllerMapper.PrimaryHand.RIGHT
		_active_hand = _select_tracked_hand(primary, right_has_data, left_has_data,
			_get_hand_pinch_strength("/user/hand_tracker/right"),
			_get_hand_pinch_strength("/user/hand_tracker/left"),
			_is_hand_on_screen("right"), _is_hand_on_screen("left"))
		return
	var primary = main.controller_mapper.effective_primary_hand() if main.controller_mapper else 0
	match primary:
		ControllerMapper.PrimaryHand.RIGHT:
			_active_hand = "right"
		ControllerMapper.PrimaryHand.LEFT:
			_active_hand = "left"
		_:
			_active_hand = _get_auto_primary()

func _select_tracked_hand(primary: int, right_valid: bool, left_valid: bool,
		right_pinch: float, left_pinch: float, right_target: bool, left_target: bool) -> String:
	# Explicit preference must not silently become the other hand. Invalid
	# runtime poses suppress input separately until the preferred hand returns.
	if primary == ControllerMapper.PrimaryHand.RIGHT:
		return "right"
	if primary == ControllerMapper.PrimaryHand.LEFT:
		return "left"
	if right_valid and left_valid:
		if left_pinch > 0.5 and right_pinch <= 0.5:
			return "left"
		if right_pinch > 0.5 and left_pinch <= 0.5:
			return "right"
		if right_target != left_target:
			return "right" if right_target else "left"
	elif right_valid:
		return "right"
	elif left_valid:
		return "left"
	return _active_hand

func _get_auto_primary() -> String:
	# A cached primary must not hold ownership after it has been put down.
	if main.right_hand_resting != main.left_hand_resting:
		_auto_primary = "left" if main.right_hand_resting else "right"
		return _auto_primary
	if _auto_primary != "":
		return _auto_primary
	if _right_on_screen and not _left_on_screen:
		_auto_primary = "right"
		_auto_reset_timer = 0.2
	elif _left_on_screen and not _right_on_screen:
		_auto_primary = "left"
		_auto_reset_timer = 0.2
	return _active_hand if _active_hand != "" else "right"

func _process_auto_primary(delta: float):
	if not _right_on_screen and not _left_on_screen:
		_auto_reset_timer -= delta
		if _auto_reset_timer <= 0.0:
			_auto_primary = ""
			_auto_reset_timer = 0.0
	else:
		_auto_reset_timer = 0.2

func _is_now_clicking() -> bool:
	if not main.is_xr_active:
		return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if main._is_using_hands:
		var aim = XRServer.get_tracker("/user/fbhandaim/" + _active_hand)
		if aim:
			return hand_aim_valid(_active_hand) and (bool(aim.get_input("index_pinch")) or _get_hand_pinch_strength("/user/hand_tracker/" + _active_hand) > 0.85)
		var tracker_name = "/user/hand_tracker/left" if _active_hand == "left" else "/user/hand_tracker/right"
		return _get_hand_pinch_strength(tracker_name) > 0.85
	else:
		var hand = main.left_hand if _active_hand == "left" else main.right_hand
		if hand:
			return hand.get_float("trigger") > 0.5
		return false

func _is_now_gripping() -> bool:
	if not main.is_xr_active:
		return false
	if main._is_using_hands:
		var aim = XRServer.get_tracker("/user/fbhandaim/" + _active_hand)
		if aim:
			return hand_aim_valid(_active_hand) and bool(aim.get_input("middle_pinch")) and not bool(aim.get_input("index_pinch"))
		var tracker_name = "/user/hand_tracker/left" if _active_hand == "left" else "/user/hand_tracker/right"
		return _get_hand_grasp_strength(tracker_name) > 0.85
	var hand = main.left_hand if _active_hand == "left" else main.right_hand
	if not hand:
		return false
	if hand.is_button_pressed("grip_click"):
		return true
	if hand.is_button_pressed("grip"):
		return true
	if hand.get_float("grip") > 0.2:
		return true
	return false

func _position_stream_pointer(active_raycast: RayCast3D) -> bool:
	var host_pt = _stream_host_point(active_raycast)
	if host_pt == null:
		return false
	var ref = main.layout.host_ref()
	main.stream_backend.send_mouse_position_event(host_pt.x, host_pt.y, ref.x, ref.y)
	return true

# The host pixel under the pointer, or null when it isn't on a stream screen.
func _stream_host_point(active_raycast: RayCast3D) -> Variant:
	if not active_raycast or not active_raycast.is_colliding():
		return null
	var col = active_raycast.get_collider()
	var target = PointerTarget.resolve(col) if col else {"role": &""}
	if target.role != &"screen":
		return null
	if main.screen_sources.is_browser_screen(target.screen):
		return null
	var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
	var uv = target.screen.display_content_uv(target.screen.hit_point_to_uv(hit_pos))
	var uv_x = uv.x
	uv_x = _stereo_click_uv_x(target.screen, uv_x)
	return main.layout.uv_to_host_point(target.screen.monitor, Vector2(uv_x, uv.y))

var _mouse_following := false

# Mouse Follows Pointer (#61): RTS games preview placement under the cursor
# before a click, so move the host cursor with the pointer, not only on
# trigger or grip. Every frame's sample goes to the native side, which skips
# unchanged pixels and fills in between frames at 250 Hz.
func _follow_pointer_with_mouse(active_raycast: RayCast3D, blocked: bool) -> void:
	var host_pt = null
	if not blocked and main.settings.mouse_follows_pointer and main.is_streaming:
		host_pt = _stream_host_point(active_raycast)
	if host_pt == null:
		if _mouse_following:
			_mouse_following = false
			main.stream_backend.stop_mouse_follow()
		return
	_mouse_following = true
	var ref = main.layout.host_ref()
	main.stream_backend.follow_mouse_position_event(host_pt.x, host_pt.y, ref.x, ref.y)

func _send_double_click_chord(active_raycast: RayCast3D) -> bool:
	if not _position_stream_pointer(active_raycast):
		return false
	for _click in range(2):
		main.stream_backend.send_mouse_button_event(7, 1)
		main.stream_backend.send_mouse_button_event(8, 1)
	return true

func handle_pointer_interaction():
	if main.screen_sources != null and main.screen_sources.get("switching_tab") == true:
		pointer_on_ui = false
		return
	_update_active_hand()
	_update_on_screen_tracking()
	_process_auto_primary(main.get_process_delta_time())
	var active_raycast = get_active_raycast()
	var hands_ui_only: bool = main.settings.tracking_mode == 3 or (main.input_handler and main.input_handler.hand_desktop_suspended())
	if main._is_using_hands and hands_ui_only and active_raycast and active_raycast.is_colliding():
		var target := PointerTarget.resolve(active_raycast.get_collider())
		if target.role == &"screen" and main.is_streaming:
			cancel_transient_interactions()
			main.composition_pointers.hide_primary()
			if main.pointer_cursor:
				main.pointer_cursor.visible = false
			return
	pointer_on_ui = false

	_primary_ui_pixel = Vector2(-1, -1)

	var raw_clicking = _is_now_clicking()
	var is_gripping = _is_now_gripping()
	var scrolling := _process_grip_scroll(active_raycast, raw_clicking, is_gripping)
	if scrolling:
		raw_clicking = false
		is_gripping = false
	var input_state := "%s %s click=%s grip=%s" % ["hands" if main._is_using_hands else "controllers", _active_hand, raw_clicking, is_gripping]
	if input_state != _last_hand_input_state:
		_last_hand_input_state = input_state
		main._log("[INPUT] Pointer %s right_trigger=%.2f left_trigger=%.2f" % [input_state,
			main.right_hand.get_float("trigger") if main.right_hand else 0.0,
			main.left_hand.get_float("trigger") if main.left_hand else 0.0])
		if main._is_using_hands:
			for hand in ["right", "left"]:
				var aim = XRServer.get_tracker("/user/fbhandaim/" + hand)
				if aim:
					main._log("[HAND] %s valid=%s pinch=%s strength=%s system=%s menu=%s" % [hand,
						hand_aim_valid(hand), aim.get_input("index_pinch"), aim.get_input("index_pinch_strength"),
						aim.get_input("system_gesture"), aim.get_input("menu_gesture")])
	var now_msec = Time.get_ticks_msec()
	var trigger_pressed_edge = raw_clicking and not _trigger_was_pressed
	var grip_pressed_edge = is_gripping and not _grip_was_pressed
	var grip_released_edge = not is_gripping and _grip_was_pressed
	if trigger_pressed_edge:
		_trigger_press_msec = now_msec
	if grip_pressed_edge:
		_grip_press_msec = now_msec

	var pad_blocking = main.controller_mapper and main.controller_mapper.is_active() and main.controller_mapper.is_gamepad_mode()
	var tp_blocking = main.virtual_keyboard and main.virtual_keyboard.trackpad_active
	_follow_pointer_with_mouse(active_raycast, pad_blocking or tp_blocking \
		or main.grabbed_node != null or main.grabbed_corner_idx >= 0 or scrolling)
	var chord_enabled = main.settings.double_click_mode == 1 and not main._is_using_hands \
		and main.is_streaming and not pad_blocking and not tp_blocking
	if chord_enabled and not _double_click_chord_active and raw_clicking and is_gripping \
	and _trigger_press_msec >= 0 and _grip_press_msec >= 0 \
	and absi(_trigger_press_msec - _grip_press_msec) <= DOUBLE_CLICK_CHORD_MSEC \
	and not main.was_clicking and not main.was_right_clicking and main.grabbed_node == null and main.grabbed_corner_idx < 0:
		if _send_double_click_chord(active_raycast):
			_double_click_chord_active = true
			_click_pending_release = false
			_pinch_start_screen = null
	var chord_completed_this_frame = _double_click_chord_active and not raw_clicking and not is_gripping
	if chord_completed_this_frame:
		_double_click_chord_active = false

	# Store the physical edges before any of the target-specific branches below
	# can return. While a chord is active, suppress the ordinary trigger path
	# until both controls have been released.
	_trigger_was_pressed = raw_clicking
	_grip_was_pressed = is_gripping
	var is_now_clicking = raw_clicking and not _double_click_chord_active
	var shortcut_target = PointerTarget.resolve(active_raycast.get_collider()) if active_raycast.is_colliding() else {"role": &"", "screen": null, "action": &""}
	if main.screen_sources:
		main.screen_sources.cancel_browser_pointers_except(shortcut_target.screen if shortcut_target.role == &"screen" else null)
	if main.screen_sources and main.screen_sources.placement_active() and not _tab_drag.active:
		# Placing a screen from the + Add menu: its outline follows the
		# pointer; the trigger places it, grip cancels.
		pointer_on_ui = true
		var from: Vector3 = active_raycast.global_position
		var aim: Vector3 = (active_raycast.to_global(active_raycast.target_position) - from).normalized()
		var at: Vector3 = active_raycast.get_collision_point() if active_raycast.is_colliding() else from + aim * 2.0
		main.was_clicking = raw_clicking
		if grip_pressed_edge:
			main.screen_sources.cancel_screen_placement()
			_hide_tab_preview()
		elif trigger_pressed_edge:
			_hide_tab_preview()
			main.screen_sources.commit_screen_placement(at, from)
		else:
			if _tab_preview == null: _tab_preview = TabDragPreview.new(main)
			_tab_drag_title = str(main.screen_sources.placement.get("title", "Screen"))
			_tab_drag_point = at
			_tab_preview.update(_tab_drag_title, at, main.screen_sources.placement_preview(at, from))
		return
	elif _tab_drag_title != "" and not _tab_drag.active:
		_hide_tab_preview()
	if _tab_drag.active:
		pointer_on_ui = true
		var origin: Vector3 = active_raycast.global_position
		var direction: Vector3 = (active_raycast.to_global(active_raycast.target_position) - origin).normalized()
		var point: Vector3 = active_raycast.get_collision_point() if active_raycast.is_colliding() else origin + direction * maxf(0.5,origin.distance_to(_tab_drag.origin))
		var source: VRScreen = _tab_drag.source
		var tab_id: StringName = _tab_drag.tab_id
		var command: StringName = _tab_drag.action
		var event: StringName = _tab_drag.step(raw_clicking,point,_active_hand)
		main.was_clicking = raw_clicking
		if _tab_drag.dragging:
			main.screen_sources.dragged_tab_source = source
			main.screen_sources.dragged_tab_id = tab_id
			if event == &"":
				_update_tab_preview(source, tab_id, point, origin, shortcut_target)
		if event != &"":
			_hide_tab_preview()
			main.screen_sources.dragged_tab_source = null
			main.screen_sources.dragged_tab_id = &""
			_screen_shortcut_press_active = false
			main.was_clicking = false
			_click_pending_release = false
			_pinch_start_screen = null
			if event == &"click" and is_instance_valid(source): main.screen_sources.menu_for_screen(source).invoke(command)
			elif event == &"drop" and (not active_raycast.is_colliding() or shortcut_target.role in [&"", &"screen", &"screen_tab"]):
				var destination: VRScreen = shortcut_target.screen if shortcut_target.role in [&"screen", &"screen_tab"] else null
				main.screen_sources.move_content_tab(source,tab_id,destination,point,origin)
		return
	if main.screen_sources.get("moving_tab") == true:
		pointer_on_ui = true
		main.was_clicking = raw_clicking
		return
	var on_primary_shortcut = shortcut_target.role == &"screen_shortcut" and shortcut_target.screen == main.primary_screen
	var tab_menu = main.screen_sources.menu_for_screen(shortcut_target.screen) if shortcut_target.role == &"screen_tab" else null
	var on_primary_tab = tab_menu != null
	if grip_pressed_edge:
		# On a grab bar or a corner the grip takes hold of the screen. Neither that press nor
		# one during a drag is a right-click, wherever the pointer goes next.
		_grip_claimed = main.grabbed_node != null or main.grabbed_corner_idx >= 0 or shortcut_target.role in [&"grab_bar", &"corner"]
		if shortcut_target.role == &"corner" and can_grip_corner(shortcut_target.screen) and not raw_clicking and not pad_blocking and not tp_blocking:
			_grab_corner(shortcut_target, true)
		elif shortcut_target.role == &"grab_bar" and can_grip_bar(shortcut_target.screen) and not raw_clicking and not pad_blocking and not tp_blocking:
			_grab_screen(shortcut_target, active_raycast)
			_screen_grab.free = true
			if main.grabbed_node == main.primary_screen:
				main.grab_start_primary_transform = main.primary_screen.global_transform
				_take_along(true)
	# A drag started on the grab bar/corner owns this press until release.
	# The ray can pass over a shortcut as the screen moves underneath it, and
	# was_clicking may be cleared by another target branch during that motion.
	# Never interpret such a held press as a new shortcut click.
	if main.grabbed_node or main.grabbed_corner_idx >= 0:
		if main.screen_shortcuts:
			main.screen_shortcuts.set_hover(&"")
		if not is_now_clicking:
			main.was_clicking = false
			_click_pending_release = false
		return
	if _screen_shortcut_press_active:
		pointer_on_ui = true
		if on_primary_shortcut:
			main.screen_shortcuts.set_hover(shortcut_target.action)
		elif on_primary_tab:
			tab_menu.set_hover(shortcut_target.action)
		if not is_now_clicking:
			_screen_shortcut_press_active = false
			main.was_clicking = false
		else:
			return
	if on_primary_tab:
		pointer_on_ui = true
		tab_menu.set_hover(shortcut_target.action)
		if is_now_clicking and not main.was_clicking:
			var tab_id: StringName = tab_menu.draggable_tab(shortcut_target.action)
			if tab_id != &"" and not main.screen_sources.get("moving_tab"):
				_tab_drag.begin(shortcut_target.screen,tab_id,shortcut_target.action,active_raycast.get_collision_point(),_active_hand)
				main.was_clicking = true
				return
			_screen_shortcut_press_active = true
			main.was_clicking = true
			tab_menu.invoke(shortcut_target.action)
		elif not is_now_clicking:
			main.was_clicking = false
		return
	if on_primary_shortcut:
		# Hidden shortcut hitboxes only request a reveal, never activate a button.
		if not main.screen_shortcuts.controls_are_revealed(shortcut_target.screen):
			main.was_clicking = is_now_clicking
			return
		pointer_on_ui = true
		main.screen_shortcuts.set_hover(shortcut_target.action)
		if is_now_clicking and not main.was_clicking:
			_screen_shortcut_press_active = true
			main.was_clicking = true
			main.screen_shortcuts.log_hit(shortcut_target.screen, shortcut_target.action, active_raycast.get_collision_point())
			main.screen_shortcuts.invoke(shortcut_target.action)
		elif not is_now_clicking:
			main.was_clicking = false
		return
	if is_now_clicking and not main.was_clicking and not _click_pending_release:
		_pinch_start_time = now_msec
		var col = active_raycast.get_collider() if active_raycast.is_colliding() else null
		var t0 = PointerTarget.resolve(col) if col else {"role": &""}
		if t0.role == &"screen" and main.is_streaming and not main.screen_sources.is_browser_screen(t0.screen):
			var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
			var uv = t0.screen.display_content_uv(t0.screen.hit_point_to_uv(hit_pos))
			var uv_x = uv.x
			uv_x = _stereo_click_uv_x(t0.screen, uv_x)
			_pinch_start_pos = Vector2(main.layout.uv_to_host_point(t0.screen.monitor, Vector2(uv_x, uv.y)))
			_pinch_start_screen = t0.screen
			_click_pending_release = true

	if main.is_xr_active:
		var right_click_ready = is_gripping and not _grip_claimed and not _double_click_chord_active
		if chord_enabled:
			# Give a newly pressed grip 80 ms to become a chord. Also avoid
			# starting a right-click while trigger is held outside the window;
			# it can begin normally if grip remains held after trigger releases.
			right_click_ready = right_click_ready and not raw_clicking \
				and now_msec - _grip_press_msec > DOUBLE_CLICK_CHORD_MSEC
		if not pad_blocking and not tp_blocking and right_click_ready and not main.was_right_clicking and main.right_click_cooldown <= 0.0:
			var col = active_raycast.get_collider() if active_raycast.is_colliding() else null
			var t1 = PointerTarget.resolve(col) if col else {"role": &""}
			_browser_right_click = t1.role == &"screen" and main.screen_sources.is_browser_screen(t1.screen)
			if _browser_right_click:
				var browser = main.screen_sources.browser_for_screen(t1.screen)
				if browser != null:
					browser.context_menu(t1.screen.display_content_uv(t1.screen.hit_point_to_uv(active_raycast.get_collision_point())))
			elif not main.is_streaming:
				return
			if t1.role == &"screen" and not _browser_right_click:
				var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
				var uv = t1.screen.display_content_uv(t1.screen.hit_point_to_uv(hit_pos))
				var uv_x = uv.x
				var uv_y = uv.y
				uv_x = _stereo_click_uv_x(t1.screen, uv_x)
				var host_pt = main.layout.uv_to_host_point(t1.screen.monitor, Vector2(uv_x, uv_y))
				var ref = main.layout.host_ref()
				main.stream_backend.send_mouse_position_event(host_pt.x, host_pt.y, ref.x, ref.y)
			if not _browser_right_click: main.stream_backend.send_mouse_button_event(7, 3)
			main.was_right_clicking = true
			main.right_click_cooldown = 0.5
		elif not is_gripping and main.was_right_clicking:
			if not _browser_right_click: main.stream_backend.send_mouse_button_event(8, 3)
			_browser_right_click = false
			main.was_right_clicking = false
		elif chord_enabled and grip_released_edge and not _grip_claimed and not chord_completed_this_frame \
		and not _double_click_chord_active \
		and not raw_clicking and now_msec - _grip_press_msec <= DOUBLE_CLICK_CHORD_MSEC \
		and main.right_click_cooldown <= 0.0:
			# Preserve very quick standalone grip taps that release during the
			# detection window: emit a complete right-click on release.
			var quick_col = active_raycast.get_collider() if active_raycast.is_colliding() else null
			var quick_target = PointerTarget.resolve(quick_col) if quick_col else {"role": &""}
			if quick_target.role == &"screen" and main.screen_sources.is_browser_screen(quick_target.screen):
				var browser = main.screen_sources.browser_for_screen(quick_target.screen)
				if browser != null:
					browser.context_menu(quick_target.screen.display_content_uv(quick_target.screen.hit_point_to_uv(active_raycast.get_collision_point())))
			elif main.is_streaming and _position_stream_pointer(active_raycast):
				main.stream_backend.send_mouse_button_event(7, 3)
				main.stream_backend.send_mouse_button_event(8, 3)
			main.right_click_cooldown = 0.5

	for s in main.screens:
		s.sync_controls_lock()
		var locked: bool = s.controls_locked()
		s.grab_bar.visible = not locked and (main.screen_shortcuts == null or s == main.screen_shortcuts.pointed_screen \
			or s == main.screen_shortcuts.revealed_screen)
		# A room-held screen can only turn the room: no resizing corners.
		var controls_revealed: bool = not s.move_locked() and main.screen_shortcuts != null \
			and main.screen_shortcuts.controls_are_revealed(s)
		for ch in s.corner_handles:
			ch.visible = controls_revealed
			var ch_area = ch.get_node_or_null("Area3D")
			if ch_area:
				ch_area.monitoring = false
				ch_area.monitorable = false

	if main.grabbed_corner_idx >= 0 and main.grabbed_corner_screen:
		var gh = main.grabbed_corner_screen.corner_handles[main.grabbed_corner_idx]
		gh.visible = true
		var gh_area = gh.get_node_or_null("Area3D")
		if gh_area:
			gh_area.monitoring = true
			gh_area.monitorable = true

	if not main.grabbed_node and main.grabbed_corner_idx < 0:
		for s in main.screens:
			_set_grab_bar_color(s.grab_bar, _bar_base_color(s), 0.05)
		main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.08))
		if main.virtual_keyboard and main.virtual_keyboard.visible:
			main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.08))
		for s in main.screens:
			for ch in s.corner_handles:
				_set_corner_color(ch, Color.WHITE, 0.05)
	elif main.grabbed_node and main.grabbed_bar:
		_set_grab_bar_color(main.grabbed_bar, _bar_base_color(main.grabbed_node), 0.4)
	elif main.grabbed_node == main.ui_panel_3d:
		main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.8))
	elif main.grabbed_node == main.virtual_keyboard:
		main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.8))
	elif main.grabbed_corner_idx >= 0 and main.grabbed_corner_screen:
		_set_corner_color(main.grabbed_corner_screen.corner_handles[main.grabbed_corner_idx], Color.WHITE, 0.4)

	var right_laser = main.get_node("%Laser")
	var left_laser = null
	if main.left_hand_raycast:
		left_laser = main.left_hand_raycast.get_node_or_null("Laser")
	if main.is_xr_active:
		var right_hit = main.hand_raycast and main.hand_raycast.is_colliding()
		var left_hit = main.left_hand_raycast and main.left_hand_raycast.is_colliding()
		var right_on_ui = _is_hand_on_ui("right")
		var left_on_ui = _is_hand_on_ui("left")
		if main._is_using_hands:
			var has_data = main.get_hand_tracking_has_data()
			if right_laser:
				right_laser.visible = has_data and _active_hand == "right" and right_hit
			if left_laser:
				left_laser.visible = has_data and _active_hand == "left" and left_hit
		else:
			if right_laser:
				right_laser.visible = (_active_hand == "right" and right_hit) or (_active_hand != "right" and right_on_ui)
			if left_laser:
				left_laser.visible = (_active_hand == "left" and left_hit) or (_active_hand != "left" and left_on_ui)
	else:
		if right_laser:
			right_laser.visible = false
		if left_laser:
			left_laser.visible = false
	var on_screen = false
	var tp_capturing = main.virtual_keyboard and main.virtual_keyboard.trackpad_active
	var pad_mode_active = main.controller_mapper and main.controller_mapper.is_active() and main.controller_mapper.is_gamepad_mode()
	if tp_capturing:
		if main.contact_dot:
			main.contact_dot.visible = false
		if main.pointer_cursor:
			main.pointer_cursor.visible = false
		main.composition_pointers.hide_primary()
		right_laser.visible = false
		if left_laser:
			left_laser.visible = false
	if not tp_capturing and active_raycast.is_colliding():
		var raw_hit = active_raycast.get_collision_point()
		var _col = active_raycast.get_collider()
		var t_hover = PointerTarget.resolve(_col) if _col else {"role": &""}
		on_screen = (t_hover.role == &"screen")
		var hide_on_screen = on_screen and (pad_mode_active or main.hides_screen_cursor(t_hover.screen))
		var hit_point = main._get_steady_hit(raw_hit) if on_screen else raw_hit
		var col_normal = active_raycast.get_collision_normal()
		var dot_offset = col_normal * 0.025 if col_normal != Vector3() else (main.xr_camera.global_position - hit_point).normalized() * 0.025
		if main.screen_cursor_mode(t_hover.screen if on_screen else null) == 0 or not on_screen or hide_on_screen:
			if main.contact_dot:
				main.contact_dot.global_position = hit_point + dot_offset
				main.contact_dot.visible = not hide_on_screen
			if main.pointer_cursor:
				main.pointer_cursor.visible = false
			if hide_on_screen:
				main.composition_pointers.hide_primary()
		else:
			if main.pointer_cursor:
				main.pointer_cursor.global_position = hit_point
				var surface_normal: Vector3 = t_hover.screen.get_cylinder_normal_at(hit_point) \
					if t_hover.screen else (main.xr_camera.global_position - hit_point).normalized()
				main.pointer_cursor.look_at(main.pointer_cursor.global_position + surface_normal, Vector3.UP)
				main.pointer_cursor.rotate_object_local(Vector3.UP, PI)
				var face = -main.pointer_cursor.global_transform.basis.z
				var right = main.pointer_cursor.global_transform.basis.x
				var up = main.pointer_cursor.global_transform.basis.y
				main.pointer_cursor.global_position = hit_point + face * 0.002 + right * 0.03 - up * 0.04
				main.pointer_cursor.visible = true
			if main.contact_dot:
				main.contact_dot.visible = false
	else:
		if main.contact_dot:
			main.contact_dot.visible = false
		if main.pointer_cursor:
			main.pointer_cursor.visible = false

	if active_raycast.is_colliding():
		var collider = active_raycast.get_collider()
		var parent = collider.get_parent()
		var t = PointerTarget.resolve(collider)
		pointer_on_ui = false
		if t.role == &"panel" and parent == main.ui_panel_3d:
			pointer_on_ui = true
		if t.role == &"grab_bar" and main.ui_visible:
			pointer_on_ui = true
		if main.virtual_keyboard and main.virtual_keyboard.visible and t.role == &"panel" and parent == main.virtual_keyboard.mesh_instance:
			pointer_on_ui = true

		if t.role == &"grab_bar" and t.action == ScreenTabStrip.BAR_ACTION:
			main.screen_sources.menu_for_screen(t.screen).set_hover(t.action)
		elif t.role == &"grab_bar" and t.action != SideGrabBars.ACTION and parent != main.grabbed_bar:
			_set_grab_bar_color(parent, _bar_base_color(parent.get_parent()), 0.15)

		is_now_clicking = false if scrolling else _is_now_clicking()

		var hit_ui = false
		if main.ui_visible and main.ui_panel_3d and main.ui_panel_3d.visible:
			var area = main.ui_panel_3d.get_node_or_null("Area3D")
			if area and area.monitoring and t.role == &"panel" and parent == main.ui_panel_3d:
				hit_ui = true

		if (t.role == &"panel" and parent == main.ui_panel_3d) or hit_ui:
			var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
			var local_pos = main.ui_panel_3d.to_local(hit_pos)
			var half_w = main._ui_mesh_size.x / 2.0
			var half_h = main._ui_mesh_size.y / 2.0
			var nx = clampf((local_pos.x / half_w + 1.0) / 2.0, 0.0, 1.0)
			var ny = clampf(1.0 - (local_pos.y / half_h + 1.0) / 2.0, 0.0, 1.0)
			var pixel_pos = Vector2(nx * main._ui_viewport_size.x,
				ny * main._ui_viewport_size.y + main.UI_TOOLTIP_STRIP_PX)
			_primary_ui_pixel = pixel_pos

			var is_grab_bar = _is_ui_grab_bar(pixel_pos)
			if main.grabbed_node == main.ui_panel_3d:
				main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.8))
			elif is_grab_bar and main.grabbed_corner_idx < 0:
				main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.25))
				if is_now_clicking and not main.was_clicking:
					main.grabbed_node = main.ui_panel_3d
					main.grabbed_bar = null
					var grab_point = active_raycast.get_collision_point()
					main.grab_distance = (grab_point - active_raycast.global_position).length()
					main.grab_offset = main.grabbed_node.global_position - grab_point
					main.grab_start_hand_pos = active_raycast.global_position
					main.grab_start_node_pos = main.grabbed_node.global_position
					main.grab_forward = -active_raycast.global_transform.basis.z
					if main.is_xr_active:
						main.grab_start_hand_basis = active_raycast.global_transform.basis
						main.grab_start_node_basis = main.grabbed_node.global_transform.basis
						main.grab_start_node_euler = main.grabbed_node.rotation
					main.was_clicking = true
					return
			else:
				main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.08))

			if not is_grab_bar:
				var motion = InputEventMouseMotion.new()
				motion.position = pixel_pos
				motion.global_position = pixel_pos
				motion.button_mask = MOUSE_BUTTON_MASK_LEFT if is_now_clicking else 0
				main.ui_viewport.push_input(motion)

				if is_now_clicking and not main.was_clicking:
					_push_ui_click(pixel_pos, true)
					main.was_clicking = true
				elif not is_now_clicking and main.was_clicking:
					_push_ui_click(pixel_pos, false)
					main.was_clicking = false
			return

		if main.virtual_keyboard and main.virtual_keyboard.visible and t.role == &"panel" and parent == main.virtual_keyboard.mesh_instance:
			var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
			var local_pos = main.virtual_keyboard.mesh_instance.to_local(hit_pos)
			var half_w = main.virtual_keyboard.mesh_size.x / 2.0
			var half_h = main.virtual_keyboard.mesh_size.y / 2.0
			var nx = (local_pos.x / half_w + 1.0) / 2.0
			var ny = 1.0 - (local_pos.y / half_h + 1.0) / 2.0
			var pixel_pos = Vector2(nx * main.virtual_keyboard.viewport_size.x, ny * main.virtual_keyboard.viewport_size.y)

			var is_kb_grab = _is_kb_grab_bar(pixel_pos)
			if main.grabbed_node == main.virtual_keyboard:
				main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.8))
			elif is_kb_grab and main.grabbed_corner_idx < 0:
				main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.25))
				if is_now_clicking and not main.was_clicking:
					main.grabbed_node = main.virtual_keyboard
					main.grabbed_bar = null
					main.grab_distance = (hit_pos - active_raycast.global_position).length()
					main.grab_offset = main.grabbed_node.global_position - hit_pos
					main.grab_start_hand_pos = active_raycast.global_position
					main.grab_start_node_pos = main.grabbed_node.global_position
					main.grab_forward = -active_raycast.global_transform.basis.z
					if main.is_xr_active:
						main.grab_start_hand_basis = active_raycast.global_transform.basis
						main.grab_start_node_basis = main.grabbed_node.global_transform.basis
						main.grab_start_node_euler = main.grabbed_node.rotation
					main.was_clicking = true
					return
			else:
				main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.08))

			if not is_kb_grab:
				var active_hand_node = main.left_hand if _active_hand == "left" else main.right_hand
				main.virtual_keyboard.handle_pointer(pixel_pos, is_now_clicking, main.was_clicking, active_hand_node)
				if is_now_clicking:
					main.was_clicking = true
				else:
					main.was_clicking = false
			return

		elif t.role == &"screen" and (main.grabbed_node or main.grabbed_corner_idx >= 0):
			# A grab-bar or corner-handle drag is in progress and the ray just
			# happens to be sweeping over some screen's surface en route (easy
			# to hit now that grid mode can place screens close together) -
			# don't forward that as a click/cursor-move to whatever's playing
			# on that screen. The drag itself is driven by handle_grab()/
			# handle_corner_resize() elsewhere, not by this hit-test.
			return

		elif t.role == &"screen" and (not main.is_streaming or main.screen_sources.is_browser_screen(t.screen)):
			var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
			var uv = t.screen.display_content_uv(t.screen.hit_point_to_uv(hit_pos))
			var browser = main.screen_sources.browser_for_screen(t.screen)
			if browser and browser.active:
				if is_now_clicking and not main.was_clicking:
					_browser_press_owner = browser
					main.screen_sources.focus_browser(browser)
				if is_now_clicking and _browser_press_owner != browser:
					return # A held press must not become a new click on another screen.
				browser.pointer(uv, is_now_clicking)
				if not is_now_clicking: _browser_press_owner = null
				main.was_clicking = is_now_clicking
				return
			var wv = main.welcome_viewport
			var pixel_pos = Vector2(uv.x * wv.size.x, uv.y * wv.size.y)

			var motion = InputEventMouseMotion.new()
			motion.position = pixel_pos
			motion.global_position = pixel_pos
			motion.button_mask = MOUSE_BUTTON_MASK_LEFT if is_now_clicking else 0
			wv.push_input(motion)

			if is_now_clicking and not main.was_clicking:
				var ev = InputEventMouseButton.new()
				ev.position = pixel_pos
				ev.global_position = pixel_pos
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				wv.push_input(ev)
				main.was_clicking = true
			elif not is_now_clicking and main.was_clicking:
				var ev = InputEventMouseButton.new()
				ev.position = pixel_pos
				ev.global_position = pixel_pos
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = false
				wv.push_input(ev)
				main.was_clicking = false
			return

		elif t.role == &"screen" and main.is_streaming:
			if is_now_clicking and not main.was_clicking:
				main.screen_sources.focus_browser(null)
			if main.virtual_keyboard and main.virtual_keyboard.trackpad_active:
				return
			if main.controller_mapper and main.controller_mapper.is_active() and main.controller_mapper.is_gamepad_mode():
				return
			var hit_pos = main._get_steady_hit(active_raycast.get_collision_point())
			var uv = t.screen.display_content_uv(t.screen.hit_point_to_uv(hit_pos))
			var uv_x = uv.x
			var uv_y = uv.y
			uv_x = _stereo_click_uv_x(t.screen, uv_x)
			var host_pt = main.layout.uv_to_host_point(t.screen.monitor, Vector2(uv_x, uv_y))
			var ref = main.layout.host_ref()

			if main.is_xr_active:
				if is_now_clicking:
					var hold_time = Time.get_ticks_msec() - _pinch_start_time
					var dist = Vector2(host_pt).distance_to(_pinch_start_pos)
					if hold_time > 150 or dist > 15:
						main.stream_backend.send_mouse_position_event(host_pt.x, host_pt.y, ref.x, ref.y)
						if not main.was_clicking:
							main.stream_backend.send_mouse_button_event(7, 1)
							main.was_clicking = true
				elif main.was_clicking:
					main.stream_backend.send_mouse_button_event(8, 1)
					main.was_clicking = false
					_click_pending_release = false
				elif _click_pending_release:
					if _pinch_start_screen == t.screen:
						main.stream_backend.send_mouse_position_event(int(_pinch_start_pos.x), int(_pinch_start_pos.y), ref.x, ref.y)
						main.stream_backend.send_mouse_button_event(7, 1)
						main.stream_backend.send_mouse_button_event(8, 1)
					_click_pending_release = false
			else:
				if is_now_clicking and not main.was_clicking:
					main.stream_backend.send_mouse_position_event(host_pt.x, host_pt.y, ref.x, ref.y)
					main.suppress_input_frames = 3
					main.input_handler.capture_stream_mouse()
					main.was_clicking = true
			return

		# A stream-content drag already in flight (e.g. dragging a window/icon
		# toward another screen, kept alive across the gap by the fallback
		# below) must not be hijacked into a corner-resize or grab-bar-move just
		# because the ray happens to sweep over one of those hitboxes en route -
		# the user is still holding the SAME click that started on a screen.
		# Require a release (which clears _pinch_start_screen) before either
		# gesture can start.
		var mid_content_drag = main.was_clicking and _pinch_start_screen != null and not main.grabbed_node and main.grabbed_corner_idx < 0

		if t.role == &"corner":
			var corner_idx = t.corner_idx
			parent.visible = true
			var p_area = parent.get_node_or_null("Area3D")
			if p_area:
				p_area.monitoring = true
				p_area.monitorable = true
			if is_now_clicking and main.grabbed_corner_idx < 0 and not main.grabbed_node and not mid_content_drag:
				_grab_corner(t, false)
				main.was_clicking = true
			elif main.grabbed_corner_idx < 0 and corner_idx != main.grabbed_corner_idx:
				_set_corner_color(parent, Color.WHITE, 0.15)
			return

		elif t.role == &"grab_bar":
			if is_now_clicking and not main.grabbed_node and main.grabbed_corner_idx < 0 and not mid_content_drag:
				_grab_screen(t, active_raycast)
				if main.grabbed_node == main.primary_screen:
					main.grab_start_primary_transform = main.primary_screen.global_transform
					_take_along(false)
				main.was_clicking = true
			return

	elif main.was_clicking:
		# The raycast hit nothing at all this frame - could be the physical trigger/
		# pinch actually releasing, or just the ray passing through the gap between
		# two adjacent screens (or off the edge into empty space) mid-drag. Only treat
		# it as a real release when the physical input itself let go; otherwise keep
		# the click held server-side and simply skip sending a position update this
		# frame. Once the ray lands on a screen again (this one or another), the
		# t.role == &"screen" branch above resumes sending positions from wherever it
		# is now - which is exactly "drag onto another screen" for free, since it maps
		# through whichever screen is currently hit, not just the one the drag started on.
		var mid_screen_drag = _pinch_start_screen != null and main.grabbed_node == null and main.grabbed_corner_idx < 0
		if is_now_clicking and mid_screen_drag and main.is_streaming:
			pass
		else:
			if main.is_streaming:
				main.stream_backend.send_mouse_button_event(8, 1)
			main.was_clicking = false
			_click_pending_release = false
			_pinch_start_screen = null

func _update_on_screen_tracking():
	_right_on_screen = _is_hand_on_screen("right")
	_left_on_screen = _is_hand_on_screen("left")

func process_pointer_frame(delta: float):
	if main.screen_sources:
		main.screen_sources.begin_pointer_frame()
	if main.screen_shortcuts:
		main.screen_shortcuts.begin_pointer_frame(delta)
	_update_active_hand()
	# The controller-mode toggle runs every frame, before the pointer: in
	# controller mode handle_pointer_interaction() doesn't run, and the toggle
	# used to live there, so it could switch the mode on but never off.
	if main.is_xr_active and main.is_streaming and main.controller_mapper:
		main.controller_mapper.check_toggle()
	# Controller mode makes the controllers a gamepad: no pointing, hovering,
	# clicking or grabbing while you move them around (which used to steal
	# focus and zero the right trigger over UI), except in Nightfall's own
	# menu or keyboard.
	# Only while streaming: the welcome/connect screens always need the pointer,
	# even if controller mode is still on from the last stream.
	var pad_mode: bool = main.pad_hides_pointer()
	if pad_mode or not _pointer_input_ready(_active_pointer_tracked(), _pointer_controls_held()):
		if _drag_scroll.active or main.was_clicking or main.was_right_clicking or main.grabbed_node or _other_hand_clicking:
			cancel_transient_interactions("pointer tracking unavailable or awaiting release")
		pointer_on_ui = false
		_primary_ui_pixel = Vector2(-1, -1)
		_secondary_ui_pixel = Vector2(-1, -1)
		if main.screen_shortcuts: main.screen_shortcuts.set_hover(&"")
		if main.pointer_cursor: main.pointer_cursor.visible = false
		if main.composition_pointers: main.composition_pointers.hide_primary()
		_hide_other_hand_ui()
		_apply_ui_hover_states()
		return
	_update_on_screen_tracking()
	_process_auto_primary(delta)
	_prioritize_tab_overlay()
	var pointer_ray := get_active_raycast()
	var pointer_screen: VRScreen = null
	if pointer_ray and pointer_ray.is_colliding():
		pointer_screen = PointerTarget.resolve(pointer_ray.get_collider()).screen
	if pointer_screen != _last_pointer_screen:
		main._reset_steady_filter()
		_last_pointer_screen = pointer_screen
	_reveal_contextual_screen_controls()
	if not main.mouse_captured_by_stream:
		handle_pointer_interaction()
	_process_other_hand_ui()
	_apply_ui_hover_states()
	if main.screen_shortcuts:
		for screen in main.screens:
			main.screen_shortcuts.refresh_visuals(screen)

## How much nearer the pointer may meet another screen than a bar that hangs over it.
const BAR_BEHIND := 0.5
const SCREEN_ROLES: Array[StringName] = [&"screen", &"screen_tab", &"grab_bar", &"corner", &"screen_shortcut"]

## Points at what is seen: the screen drawn in front (ScreenOrder), not the surface the
## pointer meets first, and any control drawn over that.
func _prioritize_tab_overlay() -> void:
	if is_instance_valid(_tab_priority_ray):
		for collider in _tab_ray_exclusions:
			if is_instance_valid(collider): _tab_priority_ray.remove_exception(collider)
	_tab_ray_exclusions.clear()
	_tab_priority_ray = get_active_raycast()
	var ray := _tab_priority_ray
	if not ray or not ray.is_inside_tree(): return
	ray.force_raycast_update()
	if not ray.is_colliding(): return
	var hits := _screen_hits(ray)
	var chosen := _seen_hit(hits)
	if chosen == 0 or hits.is_empty(): return
	var skipped: Array[CollisionObject3D] = []
	for hit in hits if chosen < 0 else hits.slice(0, chosen): skipped.append(hit.collider)
	_use_overlay_exclusions(ray, skipped)

## Everything of the screens the pointer goes through, nearest first, up to anything else:
## the menu, the keyboard and other targets keep their priority.
func _screen_hits(ray: RayCast3D) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var excluded: Array[RID] = []
	var collider: CollisionObject3D = ray.get_collider()
	var at := ray.get_collision_point()
	for attempt in ScreenOrder.MOST_HITS:
		var target := PointerTarget.resolve(collider)
		if target.screen == null or target.role not in SCREEN_ROLES: break
		# From behind there is nothing of it to see.
		if hits.is_empty() or ScreenOrder.faces(target.screen, ray.global_position):
			hits.append({"collider": collider, "at": at, "role": target.role, "screen": target.screen,
				"hover": target.role == &"screen_tab" and target.action == &"hover",
				"top": target.role == &"screen_tab" or target.action == ScreenTabStrip.BAR_ACTION,
				"order": ScreenOrder.order_of(main, target.screen)})
		excluded.append(collider.get_rid())
		var query := PhysicsRayQueryParameters3D.create(ray.global_position,
			ray.to_global(ray.target_position), ray.collision_mask, excluded)
		query.collide_with_areas = ray.collide_with_areas
		query.collide_with_bodies = ray.collide_with_bodies
		var hit := ray.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty(): break
		collider = hit.collider
		at = hit.position
	return hits

## Which of them is seen there, or -1: only controls of covered screens.
func _seen_hit(hits: Array[Dictionary]) -> int:
	if hits.is_empty(): return -1
	var picture := -1
	for i in hits.size():
		if hits[i].role == &"screen" and (picture < 0 or hits[i].order > hits[picture].order): picture = i
	var front := maxi(picture, 0)
	var control := -1
	for i in hits.size():
		# An open menu is one piece: between its buttons the pointer doesn't go through it.
		if hits[i].role == &"screen" or (hits[i].hover and not _menu_open(hits[i].screen)): continue
		if (control < 0 or hits[i].order > hits[control].order or (hits[i].order == hits[control].order and hits[control].hover)) \
				and _shows_over(hits[i], hits, front): control = i
	if control >= 0: return control
	# The strip that brings up a screen's menu: over its own picture, or met first but for
	# a covered screen, also where that one sticks out above. Of two, that of the one in front.
	var on_rim: bool = picture >= 0 and ScreenOrder.control_hidden(main, hits[picture].screen, hits[picture].at)
	var strip := -1
	for i in hits.size():
		if not hits[i].hover or (strip >= 0 and hits[i].order <= hits[strip].order): continue
		if (picture >= 0 and hits[i].screen == hits[picture].screen) or ((i == 0 or picture < 0 or on_rim \
				or ScreenOrder.sticks_out(main, hits[picture].screen, hits[i].screen, hits[i].at)) and _shows_over(hits[i], hits, front)): strip = i
	return strip if strip >= 0 else picture

func _menu_open(screen: VRScreen) -> bool:
	var shortcuts = main.get("screen_shortcuts")
	return shortcuts != null and shortcuts.browser_is_revealed(screen)

## Whether a control is seen over what is in front there.
func _shows_over(hit: Dictionary, hits: Array[Dictionary], front: int) -> bool:
	# The menu's buttons are only there while it is shown.
	if hit.order < hits[front].order and hit.role != &"screen_tab" and hits[0].at.distance_to(hit.at) > BAR_BEHIND: return false
	return not ScreenOrder.control_hidden(main, hit.screen, hit.at, hit.top)

func _use_overlay_exclusions(ray: RayCast3D, colliders: Array[CollisionObject3D]) -> void:
	_tab_ray_exclusions.assign(colliders)
	for collider in colliders: ray.add_exception(collider)
	ray.force_raycast_update()

func _reveal_contextual_screen_controls() -> void:
	if not main.screen_shortcuts:
		return
	var browser = main.screen_sources.focused_browser()
	if browser and browser.active and browser.navigation.get("editing", false):
		main.screen_shortcuts.reveal_browser(browser.screen)
	if main.grabbed_corner_idx >= 0 and main.grabbed_corner_screen:
		main.screen_shortcuts.reveal_controls(main.grabbed_corner_screen)
		return
	if main.grabbed_node is VRScreen:
		main.screen_shortcuts.reveal_controls(main.grabbed_node)
		# The bar in hand is part of the controls above the screen.
		if _held_bar == ScreenTabStrip.BAR_ACTION: main.screen_shortcuts.reveal_browser(main.grabbed_node)
		elif _held_bar == SideGrabBars.ACTION: main.screen_shortcuts.side_bars.hold()
		return
	var raycast := get_active_raycast()
	if not raycast: return
	main.screen_shortcuts.side_bars.point(raycast, _nothing_pressed())
	if not raycast.is_colliding():
		return
	var target := PointerTarget.resolve(raycast.get_collider())
	if target.action == SideGrabBars.ACTION: return
	if target.role == &"screen_tab" or target.action == ScreenTabStrip.BAR_ACTION:
		main.screen_shortcuts.hover_browser(target.screen)
	elif target.role in [&"grab_bar", &"corner", &"screen_shortcut"]:
		main.screen_shortcuts.hover_controls(target.screen)
	elif target.role == &"screen":
		# Shows the screen's grab bar while pointing at it, without its corner handles.
		main.screen_shortcuts.hover_grab(target.screen)

## No press, drag or placing is under way, which a bar coming up could get in the way of.
func _nothing_pressed() -> bool:
	return not (_is_now_clicking() or _is_now_gripping() or main.was_clicking or main.was_right_clicking \
		or _tab_drag.active or _drag_scroll.active or main.screen_sources.placement_active())

func _is_hand_on_screen(hand: String) -> bool:
	var rc = main.hand_raycast if hand == "right" else main.left_hand_raycast
	if not rc or not rc.is_colliding():
		return false
	var t = PointerTarget.resolve(rc.get_collider())
	if t.role == &"screen":
		return true
	return t.role == &"panel"

func _is_hand_on_ui(hnd: String) -> bool:
	var rc = main.hand_raycast if hnd == "right" else main.left_hand_raycast
	if not rc or not rc.is_colliding():
		return false
	return PointerTarget.resolve(rc.get_collider()).role == &"panel"

func _process_other_hand_ui():
	if not main.is_xr_active or main._is_using_hands:
		_hide_other_hand_ui()
		return
	var other = "left" if _active_hand == "right" else "right"
	if not controller_pose_valid(main.left_hand if other == "left" else main.right_hand):
		_hide_other_hand_ui()
		return
	var rc = _get_hand_raycast(other)
	if not rc or not rc.is_colliding():
		_hide_other_hand_ui()
		return
	var col = rc.get_collider()
	if not col:
		_hide_other_hand_ui()
		return
	var parent = col.get_parent()
	var t_other = PointerTarget.resolve(col)
	if t_other.role != &"panel":
		_hide_other_hand_ui()
		return
	var panel = parent
	var wv = main.ui_viewport if panel == main.ui_panel_3d else (main.virtual_keyboard.viewport if main.virtual_keyboard else null)
	if not wv:
		return
	var hit_pos = rc.get_collision_point()
	var local_pos = panel.to_local(hit_pos)
	var half_w = main._ui_mesh_size.x / 2.0 if panel == main.ui_panel_3d else (main.virtual_keyboard.mesh_size.x / 2.0 if main.virtual_keyboard else 1.0)
	var half_h = main._ui_mesh_size.y / 2.0 if panel == main.ui_panel_3d else (main.virtual_keyboard.mesh_size.y / 2.0 if main.virtual_keyboard else 1.0)
	var nx = clampf((local_pos.x / half_w + 1.0) / 2.0, 0.0, 1.0)
	var ny = clampf(1.0 - (local_pos.y / half_h + 1.0) / 2.0, 0.0, 1.0)
	var vp_size = main._ui_viewport_size if panel == main.ui_panel_3d else (main.virtual_keyboard.viewport_size if main.virtual_keyboard else Vector2i(800, 400))
	var pixel_pos = Vector2(nx * vp_size.x, ny * vp_size.y)
	if panel == main.ui_panel_3d:
		pixel_pos.y += main.UI_TOOLTIP_STRIP_PX

	if panel == main.ui_panel_3d:
		_secondary_ui_pixel = pixel_pos
		if main.grabbed_node != main.ui_panel_3d:
			var primary_on_grab = _primary_ui_pixel.x >= 0 and _is_ui_grab_bar(_primary_ui_pixel)
			if not primary_on_grab:
				var is_sec_grab_bar = _is_ui_grab_bar(pixel_pos)
				main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.25) if (is_sec_grab_bar and main.grabbed_corner_idx < 0) else Color(1, 1, 1, 0.08))
	else:
		_secondary_ui_pixel = Vector2(-1, -1)
	var col_normal = rc.get_collision_normal()
	var dot_offset = col_normal * 0.025 if col_normal != Vector3() else (main.xr_camera.global_position - hit_pos).normalized() * 0.025
	if main.left_contact_dot:
		main.left_contact_dot.visible = false
	if main.comp.in_use and main.composition_pointers.has_secondary():
		main.composition_pointers.show_secondary(hit_pos, main.xr_camera.global_position)
		if main.left_comp_cursor:
			main.left_comp_cursor.visible = false
	elif main.left_comp_cursor:
		var to_cam = (main.xr_camera.global_position - hit_pos).normalized()
		main.left_comp_cursor.global_position = hit_pos + to_cam * 0.002
		main.left_comp_cursor.look_at(main.left_comp_cursor.global_position + to_cam, Vector3.UP)
		main.left_comp_cursor.rotate_object_local(Vector3.UP, PI)
		main.left_comp_cursor.visible = true
	if panel != main.ui_panel_3d and main.virtual_keyboard:
		main.virtual_keyboard.handle_secondary_pointer(pixel_pos)
	var hand = main.left_hand if other == "left" else main.right_hand
	if panel == main.ui_panel_3d and hand:
		var motion = InputEventMouseMotion.new()
		motion.position = pixel_pos
		motion.global_position = pixel_pos
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT if (hand and hand.get_float("trigger") > 0.5) else 0
		wv.push_input(motion)
	if hand and hand.get_float("trigger") > 0.5:
		if not _other_hand_clicking:
			_other_hand_clicking = true
			_secondary_press_viewport = wv
			_secondary_press_was_keyboard = (main.virtual_keyboard and parent == main.virtual_keyboard.mesh_instance)
			var btn = InputEventMouseButton.new()
			btn.position = pixel_pos
			btn.global_position = pixel_pos
			btn.button_index = MOUSE_BUTTON_LEFT
			btn.pressed = true
			wv.push_input(btn)
			if _secondary_press_was_keyboard:
				main.virtual_keyboard.handle_secondary_key(pixel_pos, true)
	elif _other_hand_clicking:
		_end_secondary_press(pixel_pos)

func _end_secondary_press(pixel_pos := Vector2.ZERO):
	if not _other_hand_clicking:
		return
	_other_hand_clicking = false
	var btn = InputEventMouseButton.new()
	btn.position = pixel_pos
	btn.global_position = pixel_pos
	btn.button_index = MOUSE_BUTTON_LEFT
	btn.pressed = false
	if is_instance_valid(_secondary_press_viewport):
		_secondary_press_viewport.push_input(btn)
	if _secondary_press_was_keyboard and main.virtual_keyboard:
		main.virtual_keyboard.handle_secondary_key(pixel_pos, false)
	_secondary_press_viewport = null
	_secondary_press_was_keyboard = false

func _hide_other_hand_ui():
	_secondary_ui_pixel = Vector2(-1, -1)
	if _other_hand_clicking:
		_end_secondary_press()
	if main.virtual_keyboard:
		main.virtual_keyboard.handle_secondary_pointer(Vector2(-1, -1))
	if main.left_contact_dot:
		main.left_contact_dot.visible = false
	if main.left_comp_cursor:
		main.left_comp_cursor.visible = false
	main.composition_pointers.hide_secondary()

func _apply_ui_hover_states():
	if not main.ui_visible:
		if main.ui_controller:
			main.ui_controller.clear_tooltip()
		return
	var primary_tooltip_target: Button = null
	var secondary_tooltip_target: Button = null
	for entry in _ui_button_states:
		# _ui_button_states is only refreshed by explicit populate_ui_buttons()
		# calls (UI init, tab rebuilds); it's not kept in sync with every place
		# that frees a Button (e.g. the monitor tab rebuilding its per-monitor
		# buttons on add/remove), so a stale entry pointing at an already-freed
		# Button is expected here, not a bug to chase at the population site -
		# guard against it directly instead of crashing every frame on it.
		if not is_instance_valid(entry["btn"]):
			continue
		var btn: Button = entry["btn"]
		if not btn.is_visible_in_tree():
			continue
		var primary_hovered := _point_in_ui_rect(_primary_ui_pixel, btn)
		var secondary_hovered := _point_in_ui_rect(_secondary_ui_pixel, btn)
		var hovered := primary_hovered or secondary_hovered
		if primary_hovered and primary_tooltip_target == null:
			primary_tooltip_target = btn
		elif secondary_hovered and secondary_tooltip_target == null:
			secondary_tooltip_target = btn
		var use_style = entry["hover"] if hovered else entry["norm"]
		if _last_ui_style.get(btn) != use_style:
			_last_ui_style[btn] = use_style
			btn.add_theme_stylebox_override("normal", use_style)
	if main.ui_controller:
		main.ui_controller.set_hovered_tooltip(
			primary_tooltip_target if primary_tooltip_target != null else secondary_tooltip_target
		)

func _point_in_ui_rect(p: Vector2, btn: Button) -> bool:
	if main.ui_controller.settings_popup_open() and not main.ui_controller._settings_popup.is_ancestor_of(btn):
		return false
	if p.x < 0 or p.y < 0:
		return false
	# Buttons on the scrolling Settings page only count where they are
	# visible inside the scroll area (see UIController._make_scroll_friendly()).
	var clip = btn.get_meta(&"nightfall_clip") if btn.has_meta(&"nightfall_clip") else null
	if clip is Control and is_instance_valid(clip) and not clip.get_global_rect().has_point(p):
		return false
	# Hidden by UIController._cull_settings_page() while partly out of view.
	if clip != null and btn.modulate.a <= 0.0:
		return false
	var gp = btn.global_position
	return p.x >= gp.x and p.x <= gp.x + btn.size.x \
		and p.y >= gp.y and p.y <= gp.y + btn.size.y

## The screen being dragged by its bar (see ScreenGrab).
var _screen_grab: ScreenGrab
## The grip press now held isn't a right-click.
var _grip_claimed := false

## Whether the grip can take hold of this screen by its bar. In a 3D room that
## holds it, it can't be moved. Lock Screens hides the others' bars, and the
## primary only moves with them then: with the grip, only in Grid Mode.
func can_grip_bar(screen: VRScreen) -> bool:
	if main.settings.secondary_screens_locked and main.screens.size() > 1 and not main.settings.grid_mode_enabled: return false
	return main.is_xr_active and screen != null and not screen.move_locked() and not main.was_clicking \
		and not main.was_right_clicking and main.grabbed_node == null and main.grabbed_corner_idx < 0

## Whether the grip can resize this screen by a corner, as the trigger does.
func can_grip_corner(screen: VRScreen) -> bool:
	return main.is_xr_active and screen != null and not screen.move_locked() and not screen.controls_locked() \
		and not main.was_clicking and not main.was_right_clicking and main.grabbed_node == null and main.grabbed_corner_idx < 0

## Whether the held corner was taken with the grip, which then holds it.
var _corner_by_grip := false

func _grab_corner(target: Dictionary, by_grip: bool) -> void:
	_corner_by_grip = by_grip
	main.grabbed_corner_idx = target.corner_idx
	main.grabbed_corner_screen = target.screen
	main.corner_anchor_world = target.screen.corner_handles[3 - target.corner_idx].global_position
	_set_corner_color(target.node, Color.WHITE, 0.4)

## The held screen as arranged, and the turn the grip had given it, when taken.
var _grab_start_arranged := Transform3D.IDENTITY
var _grab_start_own_turn := Quaternion.IDENTITY

## Which bar the held screen was taken by: the action of the one above or beside it, or "".
var _held_bar: StringName = &""

## Takes hold of the pointed-at bar's screen, where the pointer meets the bar.
func _grab_screen(target: Dictionary, active_raycast: RayCast3D) -> void:
	var bar: MeshInstance3D = target.screen.grab_bar
	_held_bar = target.action
	_stick = StickSteps.new()
	main.grabbed_node = target.screen
	main.grabbed_bar = bar
	var grab_point = active_raycast.get_collision_point()
	main.grab_distance = (grab_point - active_raycast.global_position).length()
	main.grab_offset = main.grabbed_node.global_position - grab_point
	main.grab_start_hand_pos = active_raycast.global_position
	main.grab_start_node_pos = main.grabbed_node.global_position
	main.grab_forward = -active_raycast.global_transform.basis.z
	if main.is_xr_active:
		main.grab_start_hand_basis = active_raycast.global_transform.basis
		main.grab_start_node_basis = main.grabbed_node.global_transform.basis
		main.grab_start_node_euler = main.grabbed_node.rotation
	main.grab_group_start_transforms.clear()
	var arranged: Transform3D = main.grabbed_node.arranged_transform()
	_grab_start_arranged = arranged
	_grab_start_own_turn = main.grabbed_node.own_turn
	_screen_grab = ScreenGrab.new(main.grabbed_node.global_transform, grab_point,
		active_raycast.global_transform, _held_round(), arranged.basis,
		main.grabbed_node is VRScreen and main.settings.snaps_around() and not main.grabbed_node.room_held)
	var primary: VRScreen = main.primary_screen
	if primary != null and main.grabbed_node != primary and main.grabbed_node is VRScreen:
		_screen_grab.lean_with(primary.global_basis, primary.arranged_transform().basis)
	_set_grab_bar_color(bar, _bar_base_color(main.grabbed_node), 0.3)

## Around You: the screens attached to the primary when it was taken hold of.
var _attached := []

func _take_along(by_grip: bool) -> void:
	for other in main.placement_grid.taken_along(by_grip):
		main.grab_group_start_transforms[other] = other.global_transform
	_attached = ScreenPlacementController.attached(main)

## What the held screen goes round: the centre, or in a 3D room that holds it the viewer.
func _held_round() -> Vector3:
	return main.xr_camera.global_position if main.grabbed_node.room_held else WorkspaceStability.centre_of(main).origin

func _is_still_holding() -> bool:
	return _is_now_gripping() if main.grabbed_node is VRScreen and _screen_grab != null and _screen_grab.free else _is_now_clicking()

func handle_grab():
	if not main.grabbed_node:
		return
	var active_raycast = get_active_raycast()
	var hand_pos = active_raycast.global_position
	var hand_delta = hand_pos - main.grab_start_hand_pos
	var depth = hand_delta.dot(main.grab_forward) * main.grab_forward
	var lateral = hand_delta - depth
	var moved: Vector3 = lateral * 6.0 + depth * 12.0
	var cam_pos = main.xr_camera.global_position
	var target: Vector3 = main.grab_start_node_pos + moved
	var pointed: bool = main.grabbed_node is VRScreen and _screen_grab != null
	var on_surface_grid: bool = main.placement_grid != null and ScreenPlacementGrid.single_surface(main.placement_grid.shape())
	var secondary: bool = main.grabbed_node is VRScreen and main.grabbed_node != main.primary_screen
	var held_hand := Transform3D.IDENTITY
	if pointed:
		var had_started := _screen_grab.started
		var asked := _stick_number()
		if asked > 0.0:
			_screen_grab.set_away(asked)
			if not secondary and main.workspace_stability: main.workspace_stability.chosen_distance = asked
		if not _screen_grab.start(active_raycast.global_transform):
			# Only a click so far: nothing moves, and nothing leaves the grid.
			if not _is_still_holding():
				if _screen_grab.free and _is_now_clicking(): _pointer_rearm_required = true
				_end_grab()
			return
		if not had_started and _screen_grab.free:
			main.placement_grid.take_off_grid(main.grabbed_node)
		elif not had_started and secondary:
			main.grabbed_node.grid_mode = main.settings.grid_mode_enabled # Back on it after the grip.
			if main.settings.snaps_around() and not main.grabbed_node.room_held:
				var snap := ScreenSnap.new(main.grabbed_node.framed_size(), main.grabbed_node.curvature, _distance_limits())
				var others := ScreenSnap.others_of(main.screens, main.grabbed_node, _held_round())
				_screen_grab.line_up = func(at: Vector3, distance_set: bool) -> Variant:
					var pose: Variant = snap.line_up(at, others, distance_set)
					return null if pose == null else [pose, snap.turned]
		_screen_grab.on_grid = secondary and on_surface_grid and not _screen_grab.free
		held_hand = _screen_grab.steady(active_raycast.global_transform, main.get_process_delta_time())
		# On a surface the grid decides how far away it is.
		var limits := Vector2(ReachLimit.MIN_SCREEN_DISTANCE, ReachLimit.MAX_NEIGHBOUR_DISTANCE) if _screen_grab.on_grid \
			else _distance_limits()
		var pose := _screen_grab.pose(held_hand, _held_round(), limits.x, limits.y)
		if main.grabbed_node.room_held and main.environment_manager:
			_turn_room(pose.origin)
			return
		main.grabbed_node.global_position = pose.origin
		main.grabbed_node.rotation = pose.basis.get_euler()
		main.grabbed_node.note_own_turn(_screen_grab.arranged)
		if _screen_grab.free:
			if not secondary and not main.grab_group_start_transforms.is_empty():
				var with_it: Transform3D = main.grabbed_node.global_transform * main.grab_start_primary_transform.affine_inverse()
				for other in main.grab_group_start_transforms:
					other.global_transform = with_it * main.grab_group_start_transforms[other]
				var back: Vector3 = main.placement_grid.group_correction(main.grab_group_start_transforms.keys() + [main.grabbed_node])
				if back != Vector3.ZERO:
					for held in main.grab_group_start_transforms.keys() + [main.grabbed_node]: held.global_position += back
				# With all of them along, the whole arrangement is turned, not this
				# screen within it. Any left behind go by where it was.
				if main.grab_group_start_transforms.size() == main.screens.size() - 1:
					main.grabbed_node.own_turn = _grab_start_own_turn
			main.comp.update_cylinder_params()
			if not _is_still_holding():
				if not secondary: main.placement_grid.primary_released()
				_end_grab()
				# The trigger pressed meanwhile isn't a click now.
				if _is_now_clicking(): _pointer_rearm_required = true
			return
	else:
		var reachable := ReachLimit.clamp_position(target, cam_pos, ReachLimit.limit_for(main.grabbed_node))
		if not reachable.is_equal_approx(target):
			# Held at the limit: move the start so pulling back answers at once.
			main.grab_start_node_pos = reachable - moved
		main.grabbed_node.global_position = reachable
		main.grabbed_node.rotation.y = atan2(cam_pos.x - main.grabbed_node.global_position.x, cam_pos.z - main.grabbed_node.global_position.z)

	if main.grabbed_node is VRScreen:
		main.comp.update_cylinder_params()

	# The menu and keyboard tilt with the hand; ScreenGrab turns screens to the viewer.
	if main.is_xr_active and main.grab_start_hand_basis != Basis() and not pointed:
		var hand_fwd = -active_raycast.global_transform.basis.z
		var hand_pitch = atan2(-hand_fwd.y, Vector2(hand_fwd.x, hand_fwd.z).length())
		var start_fwd = -main.grab_start_hand_basis.z
		var start_pitch = atan2(-start_fwd.y, Vector2(start_fwd.x, start_fwd.z).length())
		var pitch_delta = start_pitch - hand_pitch
		var euler = main.grabbed_node.rotation
		euler.x = main.grab_start_node_euler.x + pitch_delta * 0.66
		euler.z = 0.0
		if absf(euler.x) < 0.052:
			euler.x = 0.0
		main.grabbed_node.rotation = euler


	if main.grabbed_node == main.primary_screen and not main.grab_group_start_transforms.is_empty():
		var moved_to: Transform3D = Transform3D(_screen_grab.arranged, main.grabbed_node.global_position) if pointed else main.grabbed_node.global_transform
		var loose: Transform3D = moved_to * _grab_start_arranged.affine_inverse()
		var hanging: Transform3D = main.grabbed_node.global_transform * main.grab_start_primary_transform.affine_inverse()
		for other in main.grab_group_start_transforms:
			var hangs: bool = other in _attached if main.settings.snaps_around() else ScreenPlacementController.hangs_on_primary(main, other)
			other.global_transform = (hanging if hangs else loose) * main.grab_group_start_transforms[other]
			if pointed and (not hangs or main.settings.snaps_around()): ReachLimit.pull_in(other, _held_round(), ReachLimit.MAX_SCREEN_DISTANCE)

	if main.grabbed_node is VRScreen:
		main.placement_grid.drag(main.grabbed_node, main.get_process_delta_time())
		if pointed and secondary and on_surface_grid:
			_screen_grab.settle(main.grabbed_node.global_transform, held_hand)
	# Original layout: secondaries snap live, every frame, to the nearest free
	# grid slot (the primary always moves freely and carries the rest along).
	if secondary and not on_surface_grid and main.settings.lays_out_grid() and main.grabbed_node.grid_mode:
		_apply_live_grid_snap(main.grabbed_node)

	if main.grabbed_node is VRScreen:
		main.comp.update_cylinder_params()

	var still_clicking = _is_now_clicking()
	if not still_clicking:
		main.placement_grid.finish()
		if main.grabbed_node == main.primary_screen:
			main.placement_grid.primary_released()
		if main.grabbed_node is VRScreen and main.grabbed_node != main.primary_screen:
			main.grabbed_node.grid_mode = main.settings.grid_mode_enabled
			if main.settings.snaps_around(): main.placement_grid.adhere(main.grabbed_node)
			elif main.settings.grid_mode_enabled and main.grab_snap_candidate.x >= 0:
				main.grabbed_node.grid_pos = main.grab_snap_candidate
			main.grab_snap_candidate = Vector2i(-1, -1)
		_end_grab()

## Lets go of whatever is grabbed.
func _end_grab() -> void:
	if main.grabbed_node == main.primary_screen and _screen_dragged() and _screen_grab != null and _screen_grab.started and main.workspace_stability:
		# Moved on by hand, the distance once set for it isn't where it belongs any more.
		var away: float = main.placement_grid.distance(main.primary_screen)
		if main.workspace_stability.chosen_distance > 0.0 and absf(away - main.workspace_stability.chosen_distance) > 0.05:
			main.workspace_stability.chosen_distance = away
	if main.grabbed_bar:
		_set_grab_bar_color(main.grabbed_bar, _bar_base_color(main.grabbed_node), 0.01)
		main.grabbed_bar = null
	if main.grabbed_node == main.ui_panel_3d:
		main.set_comp_grab_bar_color(main.ui_viewport, Color(1, 1, 1, 0.08))
	if main.grabbed_node == main.virtual_keyboard:
		main.set_comp_grab_bar_color(main.virtual_keyboard.viewport, Color(1, 1, 1, 0.08))
	main.grabbed_node = null
	main.grab_start_hand_basis = Basis()
	main.grab_start_node_basis = Basis()
	main.grab_start_node_euler = Vector3.ZERO
	main.grab_group_start_transforms.clear()
	main.state_manager.save_state()

# Dragging a screen a 3D room holds turns the whole room left or right around
# the viewer, so it can be faced another way; nothing moves nearer or higher.
func _turn_room(target: Vector3) -> void:
	main.environment_manager.turn_to(main.grabbed_node, target)
	main.comp.update_cylinder_params()
	if _is_now_clicking():
		return
	if main.grabbed_bar:
		_set_grab_bar_color(main.grabbed_bar, _bar_base_color(main.grabbed_node), 0.01)
		main.grabbed_bar = null
	main.grabbed_node = null
	main.grab_start_hand_basis = Basis()
	main.grab_start_node_basis = Basis()
	main.grab_start_node_euler = Vector3.ZERO
	main.grab_group_start_transforms.clear()

## A dragged tab: its label follows the pointer, and over empty space an
## outline shows where the screen will appear when it is dropped.
func _update_tab_preview(source: VRScreen, tab_id: StringName, point: Vector3, from: Vector3, target: Dictionary) -> void:
	if _tab_preview == null: _tab_preview = TabDragPreview.new(main)
	var placement := {}
	if target.role == &"":
		placement = main.screen_sources.drop_preview(source, tab_id, point, from)
	_tab_drag_title = main.screen_sources.content_tab_title(source, tab_id)
	_tab_drag_point = point
	# The label rides on the cursor layer (main._update_cursor_layer()); the
	# preview draws it itself only where composition layers are not in use.
	_tab_preview.update(_tab_drag_title, point, placement)

func _hide_tab_preview() -> void:
	_tab_drag_title = ""
	if _tab_preview != null: _tab_preview.hide()

func _apply_live_grid_snap(s: VRScreen):
	var primary: VRScreen = main.primary_screen
	if not primary:
		return
	var occupied: Array = []
	for other in main.screens:
		if other != s and other.grid_mode:
			occupied.append(other.grid_pos)
	var cand = main.nearest_free_grid_cell(s.global_position, occupied, primary.grid_pos.x, primary.grid_pos.y)
	if cand.x < 0:
		return
	main.grab_snap_candidate = cand
	s.own_turn = Quaternion.IDENTITY
	s.global_transform = main.grid_cell_transform(cand.x, cand.y, primary.grid_pos.x, primary.grid_pos.y)

func handle_corner_resize():
	if main.grabbed_corner_idx < 0 or not main.grabbed_corner_screen:
		return
	var s = main.grabbed_corner_screen
	var active_raycast = get_active_raycast()
	var ray_origin = active_raycast.global_position
	var ray_dir = -active_raycast.global_transform.basis.z
	var tile_aspect: float = s.mesh_size.x / maxf(s.mesh_size.y, 0.01)

	if not _corner_resize_started:
		s.begin_corner_resize()
		# Fixed for this hold: its middle moves as it is resized.
		s.corner_limits = _number_limits()
		_corner_resize_started = true
		_stick = StickSteps.new()
	var asked := _stick_number()
	if asked > 0.0: s.set_corner_width(asked)
	s.apply_corner_resize(ray_origin, ray_dir, main.grabbed_corner_idx, tile_aspect)
	if main.settings.lays_out_grid():
		main.placement_grid.show_guide(main.placement_grid.to_grid(main.placement_grid.anchor().affine_inverse() * s.global_position), s)

	main.comp.update_layer_size()

	if not (_is_now_gripping() if _corner_by_grip else _is_now_clicking()):
		# The trigger pressed meanwhile isn't a click now.
		if _corner_by_grip and _is_now_clicking(): _pointer_rearm_required = true
		var handle = s.corner_handles[main.grabbed_corner_idx]
		_set_corner_color(handle, Color.WHITE, 0.05)
		main.grabbed_corner_idx = -1
		main.grabbed_corner_screen = null
		_corner_resize_started = false
		s.end_corner_resize()
		main.placement_grid.finish()
		main.state_manager.save_state()



func _push_ui_click(pos: Vector2, pressed: bool):
	var event = InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	main.ui_viewport.push_input(event)

const PRIMARY_BAR_COLOR := Color(0.55, 0.78, 1.0)

# Light blue for the primary screen's grab bar, white for every other screen -
# a quick visual cue for which screen is primary (drag it and the whole
# constellation moves; drag anything else and only that screen moves/snaps).
func _bar_base_color(screen: VRScreen) -> Color:
	return PRIMARY_BAR_COLOR if screen == main.primary_screen else Color.WHITE

func _set_grab_bar_color(bar: MeshInstance3D, color: Color, alpha: float = 1.0):
	var desired_color = Color(color.r, color.g, color.b, alpha)
	if bar.material_override.albedo_color != desired_color:
		bar.material_override.albedo_color = desired_color
	# Mirror onto the composition-space equivalent (2026-08-24) - same
	# pattern as _set_corner_color(). grab_bar is a %-unique-named node
	# from VRScreen's own packed scene, not necessarily a direct child, so
	# walk up to find the owning VRScreen rather than assuming get_parent().
	var screen = bar.get_parent()
	while screen and not (screen is VRScreen):
		screen = screen.get_parent()
	if screen is VRScreen:
		main.composition_screen_controls.set_grab_bar_color(screen, desired_color)

func _set_corner_color(handle: MeshInstance3D, color: Color, alpha: float = 1.0):
	var c = Color(color.r, color.g, color.b, alpha)
	if handle.material_override:
		handle.material_override.albedo_color = c
	for child in handle.get_children():
		if child is MeshInstance3D:
			child.material_override.albedo_color = c
	# Mirror onto the composition-space equivalent. CompositionScreenControls
	# applies modulate.a to the viewport's corner TextureRect. Changing a child
	# inside an already-visible viewport is the same
	# safe category as the per-screen stream cursors (not the composition
	# layer's own `visible` toggling that caused the earlier crash).
	var screen = handle.get_parent()
	if screen is VRScreen and handle.has_meta(&"nf_corner_idx"):
		var idx: int = handle.get_meta(&"nf_corner_idx")
		main.composition_screen_controls.set_corner_alpha(screen, idx, alpha)

# AI-3D draws only the primary screen in depth, so only clicks there are
# shifted to meet the image. Secondary screens are flat: shifting them put
# every click to the right of the pointer, untouched by the cursor setting.
func _stereo_click_uv_x(screen: VRScreen, uv_x: float) -> float:
	if screen != main.primary_screen or main.settings_controller.get_stereo_mode() < 3:
		return uv_x
	return clampf(uv_x + _compute_parallax_shift(uv_x) + 0.0075, 0.0, 1.0)

func _compute_parallax_shift(uv_x: float) -> float:
	if not main.depth_estimator or not main.depth_estimator.depth_texture:
		return 0.0
	var mat = main.screen_mesh.material_override
	if not mat or not mat is ShaderMaterial:
		return 0.0
	var tex = main.depth_estimator.depth_texture
	var img = tex.get_image()
	if not img or img.is_empty():
		return 0.0
	var parallax = 0.042
	var half_parallax = parallax * 0.5
	var convergence = mat.get_shader_parameter("convergence")
	if convergence == null:
		convergence = 0.5
	var balance_shift = mat.get_shader_parameter("balance_shift")
	if balance_shift == null:
		balance_shift = 0.5
	var depth_x = int(clampf(uv_x - half_parallax, 0.0, 1.0) * (img.get_width() - 1))
	var depth_y = int(img.get_height() * 0.5)
	depth_x = clampi(depth_x, 0, img.get_width() - 1)
	depth_y = clampi(depth_y, 0, img.get_height() - 1)
	var depth = img.get_pixel(depth_x, depth_y).r
	var depth_diff = clampf(depth - convergence, -convergence, 1.0 - convergence)
	var dist_from_convergence = absf(depth - convergence)
	var zone_radius = 0.70
	var fade_multiplier = smoothstep(0.0, zone_radius, dist_from_convergence)
	depth_diff *= fade_multiplier
	var shift = parallax * depth_diff
	if (depth - convergence) < 0.0:
		shift *= (1.0 - balance_shift)
	else:
		shift *= balance_shift
	var h_dist = absf(uv_x - 0.5) * 2.0
	var vignette_start = 0.7
	var vignette = 1.0 - smoothstep(vignette_start, 1.0, pow(h_dist, 1.5))
	shift *= vignette
	return shift

var _scroll_cooldown: float = 0.0

func _process_grip_scroll(ray: RayCast3D, trigger: bool, grip: bool) -> bool:
	if not grip and not _drag_scroll.consuming:
		_drag_scroll.step(false, 0.0, null, false, Time.get_ticks_msec())
		return false
	var permitted: bool = main.settings.grip_scroll_enabled and not main._is_using_hands \
		and not main.ui_visible and not _pointer_suspended and _active_pointer_tracked() \
		and main.grabbed_node == null and main.grabbed_corner_idx < 0 \
		and not main.was_clicking and not main.was_right_clicking and not _click_pending_release
	if main.controller_mapper and main.controller_mapper.is_active(): permitted = false
	if main.virtual_keyboard and main.virtual_keyboard.trackpad_active: permitted = false
	if main.pcvr_handover and main.pcvr_handover.blocks_workspace(): permitted = false
	if not ray: permitted = false
	if not _drag_scroll.active and (not ray or not ray.is_colliding() or trigger): permitted = false
	if not _drag_scroll.active and permitted and not trigger and ray.is_colliding():
		var target := PointerTarget.resolve(ray.get_collider())
		if target.role == &"screen":
			_drag_scroll_screen = target.screen
			_drag_scroll_browser = main.screen_sources.browser_for_screen(target.screen)
			_drag_scroll_uv = target.screen.display_content_uv(target.screen.hit_point_to_uv(ray.get_collision_point()))
			_drag_scroll_token = [target.screen, target.screen.content_tabs.selected_id, main.current_host_id, _active_hand, _drag_scroll_browser]
			if _drag_scroll.is_new_press(grip) and _drag_scroll_browser == null and main.is_streaming: _position_stream_pointer(ray)
		else: permitted = false
	if not is_instance_valid(_drag_scroll_screen): permitted = false
	var token: Array = []
	var coordinate := NAN
	if permitted:
		var screen := _drag_scroll_screen
		token = [screen, screen.content_tabs.selected_id, main.current_host_id, _active_hand, main.screen_sources.browser_for_screen(screen)]
		if _drag_scroll.active and token != _drag_scroll_token: permitted = false
		if _drag_scroll_browser != null:
			if not _drag_scroll_browser.active: permitted = false
		elif not main.is_streaming: permitted = false
		# A stable plane allows dragging beyond the captured screen's edges.
		var plane := Plane(screen.global_basis.z.normalized(), screen.global_position)
		var hit: Variant = plane.intersects_ray(ray.global_position, -ray.global_basis.z.normalized())
		if hit != null: coordinate = screen.to_local(hit).y / maxf(screen.mesh_size.y, 0.01)
	var suppress_trigger_release: bool = trigger and _drag_scroll.consuming
	if suppress_trigger_release and not grip:
		_pointer_rearm_required = true
	var amount := _drag_scroll.step(grip, coordinate, token if not token.is_empty() else null, permitted and (not trigger or _drag_scroll.active), Time.get_ticks_msec())
	if amount != 0:
		if _drag_scroll_browser != null: _drag_scroll_browser.scroll_high_res(amount, _drag_scroll_uv)
		else: main.stream_backend.send_high_res_scroll_event(amount)
	if not _drag_scroll.consuming:
		_drag_scroll_screen = null
		_drag_scroll_browser = null
		_drag_scroll_token.clear()
	return _drag_scroll.consuming or suppress_trigger_release

func handle_scroll():
	if _drag_scroll.consuming: return
	if main.grabbed_node is VRScreen or main.grabbed_corner_idx >= 0:
		_stick_was_for_screen = true
		return
	if _stick_was_for_screen:
		if main.right_hand and main.right_hand.get_vector2("primary").length() > StickSteps.LET_GO: return
		_stick_was_for_screen = false
	var browser = main.screen_sources.focused_browser()
	var ray := get_active_raycast()
	if ray and ray.is_colliding():
		var target := PointerTarget.resolve(ray.get_collider())
		if target.role == &"screen":
			browser = main.screen_sources.browser_for_screen(target.screen)
	var browser_active: bool = browser != null and browser.active
	if not main.is_xr_active or (not main.is_streaming and not browser_active):
		return
	if browser_active and main.ui_visible:
		return
	if main.controller_mapper and main.controller_mapper.is_active():
		if main.controller_mapper.ctrl_type != ControllerMapper.CtrlType.KBMOUSE:
			return
	if main.virtual_keyboard and main.virtual_keyboard.trackpad_active:
		return
	var now = Time.get_ticks_msec() / 1000.0
	if _scroll_cooldown > now:
		return
	# Only the Quest controller's stick scrolls. A gamepad's right stick is
	# already forwarded to the host (or the page) as a gamepad; also scrolling
	# with it changes weapons in shooters (#60).
	var right_stick: Vector2 = main.right_hand.get_vector2("primary") if main.right_hand else Vector2.ZERO
	# In a 3D room, a mostly sideways push turns the room (EnvironmentManager)
	# rather than scrolling.
	var rooms = main.get("environment_manager")
	var turning: bool = rooms != null and rooms.room != &"" and absf(right_stick.x) > absf(right_stick.y)
	var clicks := 0 if turning else scroll_clicks(right_stick.y)
	if clicks != 0:
		if browser_active:
			browser.scroll(clicks)
		else:
			main.stream_backend.send_scroll_event(clicks)
		_scroll_cooldown = now + 0.15

static func scroll_clicks(stick_y: float) -> int:
	if absf(stick_y) <= 0.5:
		return 0
	return 1 if stick_y > 0 else -1

func _is_ui_grab_bar(pixel_pos: Vector2) -> bool:
	if main.ui_controller.settings_popup_open():
		return false
	var bar = main.ui_viewport.find_child("CompGrabBar", true, false)
	# Hidden on the Advanced Settings page, where its old rect is page content.
	if not bar or not bar is Control or not bar.is_visible_in_tree():
		return false
	var bar_rect = bar.get_global_rect()
	return pixel_pos.x >= bar_rect.position.x and pixel_pos.x <= bar_rect.end.x and pixel_pos.y >= bar_rect.position.y and pixel_pos.y <= bar_rect.end.y

func _is_kb_grab_bar(pixel_pos: Vector2) -> bool:
	if not main.virtual_keyboard or not main.virtual_keyboard.viewport:
		return false
	var bar = main.virtual_keyboard.viewport.find_child("CompGrabBar", true, false)
	if not bar or not bar is Control:
		return false
	var bar_rect = bar.get_global_rect()
	return pixel_pos.x >= bar_rect.position.x and pixel_pos.x <= bar_rect.end.x and pixel_pos.y >= bar_rect.position.y and pixel_pos.y <= bar_rect.end.y
