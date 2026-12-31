class_name WorkspaceStability
extends RefCounted

var main: Node3D

## Origin changes waiting to be checked against where the head turns out to be,
## combined into one (previous-from-new, tracking space, unscaled).
var _pending := Transform3D.IDENTITY
## The same if the runtime reports each change the other way round, as Horizon
## OS does: its pose is the old origin seen from the new one, not what OpenXR
## says. Following that as written moved the screens twice as far off.
var _pending_reversed := Transform3D.IDENTITY
var _reports_reversed := true
var _has_pending := false
var _pending_since := 0
## The head's last tracked pose before the pending change.
var _head_before := Transform3D.IDENTITY
var _has_head_before := false
## Time for the runtime to give poses in its new origin.
const SETTLE_MSEC := 250
## How much better "nothing moved" must fit before a change is ignored, metres.
const FALSE_CHANGE_MARGIN := 0.5
## Waking can also move the origin with no event at all: the Quest re-centres
## its boundary on the headset as it's put back on (#121). Tracking resumes
## about two seconds after the app does, so look then.
const WAKE_CHECK_MSEC := 3000
var _wake_check_at := 0
var _wake_check_reason := ""
## Losing tracking, or the headset re-finding itself in the room, can also
## leave the screens far off or behind (tracking lost in the dark, then put on).
## Check again once tracking has been back this long.
const RELOCATE_CHECK_MSEC := 1000
## A head move this big between two frames is the headset relocating, not you.
const HEAD_JUMP_METRES := 1.0
## How the primary sat in front of the viewer while in use, taken every
## SNAPSHOT_MSEC, so a check knows how far away to put it back.
const SNAPSHOT_MSEC := 20000
var _snapshot_distance := 0.0
var _snapshot_at := 0
var _head_lost := false
var _last_head := Transform3D.IDENTITY
var _has_last_head := false

func _init(owner: Node3D):
	main = owner

## OpenXR gives the NEW natural origin in the OLD coordinate system.
## Convert scene poses in the opposite direction, preserving their physical location.
static func correction(previous_from_new: Transform3D, world_from_tracking: Transform3D) -> Transform3D:
	return world_from_tracking * previous_from_new.affine_inverse() * world_from_tracking.affine_inverse()

## Whether the runtime's origin really moved. Waking the headset can report a
## jump of metres after which tracking carries on in the old origin (#121);
## following it throws the screens away. A real change makes the head jump by
## the same amount, so compare where each case puts the head with where it is.
static func origin_change_is_real(previous_from_new: Transform3D, before: Transform3D, after: Transform3D) -> bool:
	var if_moved := _pose_gap(previous_from_new.affine_inverse() * before, after)
	var if_not := _pose_gap(before, after)
	return if_not + FALSE_CHANGE_MARGIN >= if_moved

## Which way round the runtime reported a change, judged by which one takes the
## head from where it was to where it is. `known` when the poses can't tell:
## the head's "before" pose is sometimes already in the new origin.
static func is_reversed(as_written: Transform3D, reversed: Transform3D, before: Transform3D, after: Transform3D, known: bool) -> bool:
	var written_gap := _pose_gap(as_written.affine_inverse() * before, after)
	var reversed_gap := _pose_gap(reversed.affine_inverse() * before, after)
	if minf(written_gap, reversed_gap) > 0.05 or absf(written_gap - reversed_gap) < 0.05: return known
	return reversed_gap < written_gap

## Holding the Meta button puts the origin exactly at the head, facing the way
## it faces. The headset's own corrections land anywhere.
const RECENTRE_METRES := 0.05
const RECENTRE_ANGLE := deg_to_rad(4.0)

static func is_at_origin(head: Transform3D) -> bool:
	return Vector2(head.origin.x, head.origin.z).length() < RECENTRE_METRES \
			and absf(atan2(head.basis.z.x, head.basis.z.z)) < RECENTRE_ANGLE

## Only the floor height was corrected.
static func is_floor_change(change: Transform3D) -> bool:
	return Vector2(change.origin.x, change.origin.z).length() < 0.001 and absf(change.basis.get_euler().y) < 0.002

## Holding the button while looking well up or down tilts the whole space, so
## that what was up there is straight ahead. Nothing else does.
static func is_tilted(change: Transform3D) -> bool:
	return change.basis.y.normalized().dot(Vector3.UP) < 0.999

## Which way is really up, in tracking space: not +Y while the space is tilted.
var _up := Vector3.UP

## `up` seen from the new origin. A recentre that leaves the head pitched has a
## level origin: a tilted one has the head looking straight along it.
static func up_after(up: Vector3, change: Transform3D, head: Transform3D) -> Vector3:
	if is_at_origin(head) and absf(head.basis.z.normalized().y) > 0.02: return Vector3.UP
	var now := (change.basis.orthonormalized().inverse() * up).normalized()
	return Vector3.UP if now.dot(Vector3.UP) > 0.999 else now

## The level frame at `viewer`, facing the way they face, whatever the tilt of
## their head. Looking straight up, the top of the head points behind them;
## straight down, ahead.
static func level_viewer(viewer: Transform3D, up := Vector3.UP) -> Transform3D:
	var back := viewer.basis.z.normalized().slide(up)
	if back.length() < 0.1: back = (viewer.basis.y.normalized() * -signf(viewer.basis.z.dot(up))).slide(up)
	back = back.normalized()
	return Transform3D(Basis(up.cross(back), up, back), viewer.origin)

## Where a screen goes to be centred on what `viewer` looks at, up or down
## included, `distance` metres away: facing them, never rolled.
const MAX_GAZE_PITCH := deg_to_rad(80.0)

static func gaze_pose(viewer: Transform3D, distance: float) -> Transform3D:
	var forward := -viewer.basis.z.normalized()
	var yaw := atan2(-forward.x, -forward.z) if Vector2(forward.x, forward.z).length() > 0.01 else 0.0
	var pitch := clampf(asin(clampf(forward.y, -1.0, 1.0)), -MAX_GAZE_PITCH, MAX_GAZE_PITCH)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return Transform3D(basis, viewer.origin - basis.z * distance)

## The middle of the workspace: where the viewer's eyes were, and which way is straight
## ahead, when they last recentred it. All screens are measured from here, so a size and a
## distance put a screen in the same place however the viewer leans or walks meanwhile.
## Everything that moves the whole workspace takes it along. null: not placed yet.
var centre: Variant = null

## `owner`'s centre, or before there is one the viewer.
static func centre_of(owner: Node3D) -> Transform3D:
	var stability = owner.get("workspace_stability")
	var at = stability.get("centre") if stability != null else null
	if at is Transform3D: return at
	var camera = owner.get("xr_camera")
	return level_viewer(camera.global_transform) if is_instance_valid(camera) and camera.is_inside_tree() else Transform3D.IDENTITY

func set_centre(viewer: Transform3D, up := Vector3.UP) -> void:
	centre = level_viewer(viewer, up)

## Which way `position` is from the centre: metres, and degrees right and up.
static func direction_from(middle: Transform3D, position: Vector3) -> Vector3:
	var local := middle.orthonormalized().affine_inverse() * position
	var metres := local.length()
	if metres < 0.001: return Vector3.ZERO
	return Vector3(metres, rad_to_deg(atan2(local.x, -local.z)), rad_to_deg(asin(clampf(local.y / metres, -1.0, 1.0))))

func save_centre() -> Array:
	if not centre is Transform3D: return []
	var at: Transform3D = main.global_transform.affine_inverse() * centre
	var turn := at.basis.get_rotation_quaternion()
	return [at.origin.x, at.origin.y, at.origin.z, turn.x, turn.y, turn.z, turn.w]

## The centre saved with a layout. One saved without is taken to have been laid out
## round whoever its main screen faces.
func restore_centre(saved: Variant) -> void:
	if saved is Array and saved.size() == 7 and saved.all(func(n): return n is float or n is int):
		var turn := Quaternion(saved[3], saved[4], saved[5], saved[6])
		var at := Vector3(saved[0], saved[1], saved[2])
		if at.is_finite() and turn.is_finite() and turn.length() > 0.5:
			centre = main.global_transform * Transform3D(Basis(turn.normalized()), at)
			return
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null: return
	var pose := primary.arranged_transform()
	var away := clampf(pose.origin.distance_to(centre_of(main).origin), ReachLimit.HEAD_CLEARANCE, ReachLimit.MAX_SCREEN_DISTANCE)
	centre = level_viewer(Transform3D(pose.basis, pose.origin + pose.basis.z * away))

## The level frame at `viewer` facing `screen`, for the menu and keyboard, which
## go round with the screens but stay upright.
static func level_frame(viewer: Vector3, screen: Transform3D) -> Transform3D:
	var back := viewer - screen.origin
	if Vector2(back.x, back.z).length() < 0.5: back = screen.basis.z
	return Transform3D(Basis(Vector3.UP, atan2(back.x, back.z)), viewer)

## Distance plus half a metre per radian of turn.
static func _pose_gap(a: Transform3D, b: Transform3D) -> float:
	var turn := absf(wrapf(a.basis.get_euler().y - b.basis.get_euler().y, -PI, PI))
	return a.origin.distance_to(b.origin) + 0.5 * turn

## The head's raw pose in tracking space, or null while it isn't tracked.
func _head_pose() -> Variant:
	var head := XRServer.get_tracker(&"head") as XRPositionalTracker
	var pose: XRPose = head.get_pose(&"default") if head else null
	if pose == null or not pose.has_tracking_data:
		return null
	return pose.transform

## Saving takes a millisecond or more, so it waits until the move has been shown.
const SAVE_DELAY_MSEC := 500
var _save_at := 0

func save_if_due(now: int) -> void:
	if _save_at == 0 or now < _save_at: return
	_save_at = 0
	if main.state_manager: main.state_manager.save_state()

func process() -> void:
	save_if_due(Time.get_ticks_msec())
	if not main.is_xr_active or not main.native_xr_renderer:
		return
	var renderer = main.native_xr_renderer.renderer
	if renderer == null or not renderer.has_method("consume_reference_space_changes"):
		return
	var interface = XRServer.find_interface("OpenXR")
	var mode: int = interface.get_play_area_mode() if interface else -1
	var space := "stage" if mode == XRInterface.XR_PLAY_AREA_STAGE else "local" if mode == XRInterface.XR_PLAY_AREA_SITTING else "local_floor"
	for change in renderer.consume_reference_space_changes():
		if main._startup_reposition >= 0: continue
		if change.get("space", "") != space:
			continue
		if not change.get("valid", false):
			main._log("[PLACEMENT] Runtime lost the old tracking origin; exact room placement cannot be restored (space=%s)" % space)
			continue
		var previous_from_new: Transform3D = change["previous_from_new"]
		if not previous_from_new.is_finite():
			main._log("[PLACEMENT] Ignored non-finite runtime origin change")
			continue
		_pending = _pending * previous_from_new
		_pending_reversed = _pending_reversed * previous_from_new.affine_inverse()
		_has_pending = true
		_pending_since = Time.get_ticks_msec()
		main._log("[PLACEMENT] Runtime reports a tracking-origin change, %d frames ahead: %s" % [change.get("held_frames", 0), previous_from_new])
	var head = _head_pose()
	if _notice_recentre(head, Time.get_ticks_usec()): return
	_watch_tracking(head)
	if _wake_check_at > 0 and Time.get_ticks_msec() >= _wake_check_at and head != null \
			and not _has_pending and main.get("grabbed_node") == null:
		_wake_check_at = 0
		bring_into_view(_wake_check_reason, "The screens were out of view, far off or turned away after %s; brought them back in front of the viewer" % _wake_check_reason, true, true)
	elif head != null and _wake_check_at == 0 and not _has_pending:
		_take_snapshot()
	if _has_pending:
		# Until the pose updates it's the one from before the headset slept.
		if head != null and (recentred_now(head) or (Time.get_ticks_msec() - _pending_since >= SETTLE_MSEC \
				and not (_has_head_before and head == _head_before))):
			_settle_pending(head)
	elif head != null:
		_head_before = head
		_has_head_before = true

## The Quest doesn't report every recentre: some only show in the head, which from one frame
## to the next is exactly at the origin, facing straight ahead.
const LANDED_METRES := 0.004
const LANDED_ANGLE := deg_to_rad(0.25)
## The least that counts as such a jump, and what a head can speed up by (a second, squared).
const LANDING_JUMP_METRES := 0.005
const LANDING_JUMP_ANGLE := deg_to_rad(0.5)
const HEAD_ACCELERATION := 20.0
const HEAD_TURN_ACCELERATION := deg_to_rad(3000.0)
## The head's last two tracked poses and when they were, in microseconds.
var _heads: Array[Transform3D] = []
var _head_times: Array[int] = []

static func _yaw_of(head: Transform3D) -> float:
	return atan2(head.basis.z.x, head.basis.z.z)

static func _flat_distance(a: Transform3D, b: Transform3D) -> float:
	return Vector2(a.origin.x - b.origin.x, a.origin.z - b.origin.z).length()

## Whether the head got from `before` to `after` by the origin being put where it is, not by
## moving: it was almost still, and is there sooner than a head can be. `step` and
## `last_step` are the seconds since `before`, and from `earlier` to `before`.
static func landed_on_origin(earlier: Transform3D, before: Transform3D, after: Transform3D, last_step: float, step: float) -> bool:
	if last_step <= 0.0 or step <= 0.0: return false
	if Vector2(after.origin.x, after.origin.z).length() > LANDED_METRES or absf(_yaw_of(after)) > LANDED_ANGLE: return false
	var turned := absf(angle_difference(_yaw_of(before), _yaw_of(after)))
	var moved := _flat_distance(before, after)
	var was_turning := absf(angle_difference(_yaw_of(earlier), _yaw_of(before))) * step / last_step
	var was_moving := _flat_distance(earlier, before) * step / last_step
	return (turned > maxf(LANDING_JUMP_ANGLE, HEAD_TURN_ACCELERATION * step * step) and was_turning < turned * 0.25) \
			or (moved > maxf(LANDING_JUMP_METRES, HEAD_ACCELERATION * step * step) and was_moving < moved * 0.25)

## The new origin in the old one, from the same head seen from both.
static func change_from_heads(before: Transform3D, after: Transform3D) -> Transform3D:
	var change := before.orthonormalized() * after.orthonormalized().affine_inverse()
	if is_tilted(change): return change
	var turn := Basis(Vector3.UP, angle_difference(_yaw_of(after), _yaw_of(before)))
	var at := before.origin - turn * after.origin
	return Transform3D(turn, Vector3(at.x, 0, at.z))

## Recentres when the headset did without saying so. After waking or losing tracking it also
## centres itself: the check for that handles it.
func _notice_recentre(head: Variant, now: int) -> bool:
	if head == null or _has_pending or _wake_check_at > 0 or main._startup_reposition >= 0:
		_heads.clear()
		_head_times.clear()
		return false
	if not _heads.is_empty() and head == _heads.back(): # Not a new pose.
		_head_times[-1] = now
		return false
	_heads.append(head)
	_head_times.append(now)
	if _heads.size() < 3: return false
	if _heads.size() > 3:
		_heads.pop_front()
		_head_times.pop_front()
	if not landed_on_origin(_heads[0], _heads[1], _heads[2], (_head_times[1] - _head_times[0]) / 1000000.0, (_head_times[2] - _head_times[1]) / 1000000.0):
		return false
	var change := change_from_heads(_heads[1], _heads[2])
	main._log("[PLACEMENT] The headset recentred without reporting it: the head went from %s to %s" % [_heads[1], head])
	_up = up_after(_up, change, head)
	change.origin *= XRServer.world_scale
	_recentre(main.xr_origin.global_transform * XRServer.get_reference_frame(), change, head)
	_heads.clear()
	_head_times.clear()
	_head_before = head
	_has_head_before = true
	_last_head = head
	_has_last_head = true
	return true

## Whether a pending change is plainly the Meta button, with the head already in
## the new origin. Waiting to settle would show the screens moving twice.
func recentred_now(head: Transform3D) -> bool:
	return _has_pending and _wake_check_at == 0 and is_at_origin(head) and not is_floor_change(_pending)

func _settle_pending(head: Transform3D) -> void:
	var as_written := _pending
	var reversed := _pending_reversed
	_pending = Transform3D.IDENTITY
	_pending_reversed = Transform3D.IDENTITY
	_has_pending = false
	var before := _head_before
	var known := _has_head_before
	_head_before = head
	_has_head_before = true
	if known: _reports_reversed = is_reversed(as_written, reversed, before, head, _reports_reversed)
	var change := reversed if _reports_reversed else as_written
	# Right after waking the headset centres itself too; the wake check handles that.
	var recentred := is_tilted(change) or (_wake_check_at == 0 and not is_floor_change(change) and (is_at_origin(head) \
			or (known and (is_at_origin(before) or is_at_origin(change.affine_inverse() * before)))))
	if known and not recentred and not origin_change_is_real(change, before, head):
		main._log("[PLACEMENT] Ignored the origin change: the head went from %s to %s" % [before, head])
		return
	_up = up_after(_up, change, head)
	change.origin *= XRServer.world_scale
	var frame: Transform3D = main.xr_origin.global_transform * XRServer.get_reference_frame()
	if recentred:
		_recentre(frame, change, head)
		return
	move_workspace(correction(change, frame), "tracking origin changed")
	if main.workspace_follow: main.workspace_follow.rebase()
	main._log("[PLACEMENT] Preserved workspace across the origin change: the head went from %s to %s" % [before, head])

## How far away Reset puts a primary screen of ordinary size, as at startup.
const RESET_DISTANCE := 2.16

## The distance last set for the primary with the thumbstick on this PC (0: none), where the menu's
## default positions button puts it.
var chosen_distance := 0.0

func reset_target() -> float:
	if chosen_distance > 0.0: return chosen_distance
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	return reset_distance(primary.mesh_size.x) if primary else RESET_DISTANCE

## Far enough back that a screen this wide doesn't fill the view.
static func reset_distance(width: float) -> float:
	return clampf(width * 0.65, RESET_DISTANCE, ReachLimit.MAX_SCREEN_DISTANCE)

## The move that puts `primary` straight ahead of `camera`, `distance` metres away
## and `height` above eye level, leaning towards them by `pitch` and sideways by
## `roll`. The other screens go with it, so the arrangement is kept.
static func reset_delta(primary: Transform3D, camera: Transform3D, distance := RESET_DISTANCE, height := 0.0, pitch := 0.0, roll := 0.0) -> Transform3D:
	return level_viewer(camera) * Transform3D(Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll), Vector3(0, height, -distance)) * primary.orthonormalized().affine_inverse()

## A restored layout further round than this from where the viewer looks is
## turned to face them.
const RESTORE_MAX_ANGLE := deg_to_rad(70.0)

## A screen turned further than this from the viewer is turned back to face them.
const FACING_MAX_ANGLE := deg_to_rad(75.0)

## Whether the primary sits `flat` metres away when it was last `usual` metres
## away (0: not known), far enough off to have been left behind.
static func too_far(flat: float, usual: float) -> bool:
	if usual <= 0.0:
		return false
	return flat > maxf(usual * 1.5, usual + 1.0)

## The move that brings a restored `primary` round to straight ahead of
## `camera`, facing it, keeping its height and tilt, and its distance unless
## `usual` (its distance while in use, 0 if unknown) says it is far too far.
## With `check_facing`, a screen turned away from the viewer counts too.
## Identity when it already is roughly ahead, or is overhead or underfoot.
static func restore_delta(primary: Transform3D, camera: Transform3D, usual := 0.0, check_facing := false) -> Transform3D:
	var forward := -camera.basis.z
	forward.y = 0.0
	var flat := primary.origin - camera.origin
	flat.y = 0.0
	if forward.length_squared() < 0.0001 or flat.length() < 0.5:
		return Transform3D.IDENTITY
	forward = forward.normalized()
	var distance := flat.length()
	var far := too_far(distance, usual)
	var facing := primary.basis.z
	facing.y = 0.0
	# A screen faces the viewer along its +Z (see reset_delta).
	var turned_away := check_facing and facing.length_squared() > 0.0001 \
			and facing.angle_to(-flat) > FACING_MAX_ANGLE
	if forward.angle_to(flat) <= RESTORE_MAX_ANGLE and not far and not turned_away:
		return Transform3D.IDENTITY
	if far:
		distance = usual
	var ahead := camera.origin + forward * maxf(distance, 1.0)
	ahead.y = primary.origin.y
	var target := Transform3D(Basis(Vector3.UP, atan2(-forward.x, -forward.z)), ahead)
	var current := Transform3D(Basis(Vector3.UP, primary.basis.get_euler().y), primary.origin)
	return target * current.affine_inverse()

## The user held the Meta button: the screens come to where they look. `change`
## is the new origin in the old one; `head` is in the new one.
func _recentre(frame: Transform3D, change: Transform3D, head: Transform3D) -> void:
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null or main.get("grabbed_node") != null: return
	if main.environment_manager and main.environment_manager.is_holding_screen():
		main.environment_manager.recenter()
		# The screens it doesn't hold stay, but are measured and moved from here now.
		centre = Transform3D(frame.basis.orthonormalized(), frame * Vector3(0, head.origin.y, 0))
	else:
		# Straight ahead is where they faced when they pressed it, not now.
		var eyes := Vector3(0, head.origin.y, 0)
		var viewer := frame * Transform3D(Basis(Vector3.RIGHT, asin(clampf(-head.basis.z.normalized().y, -1.0, 1.0))), eyes)
		# The screens' coordinates are still those of the old origin.
		var screen := ScreenPlacementController.group_pose(main, primary)
		var old_viewer := frame * (change * eyes)
		var middle: Vector3 = centre.origin if centre is Transform3D else old_viewer
		var distance := clampf(screen.origin.distance_to(middle), ReachLimit.HEAD_CLEARANCE, ReachLimit.MAX_SCREEN_DISTANCE)
		var target := gaze_pose(viewer, distance)
		if main.settings.snaps_around(): target.basis = ScreenSnap.transform_at(ScreenSnap.place_of(target.origin - viewer.origin)).basis
		var delta := target * screen.affine_inverse()
		move_workspace(delta, "recentred", true,
			level_frame(viewer.origin, target) * level_frame(middle, screen).affine_inverse(),
			ScreenPlacementController.loose_delta(main, primary, delta))
		# The primary faces the viewer, however the grip had turned it.
		primary.global_basis = target.basis
		primary.own_turn = Quaternion.IDENTITY
		if main.comp.in_use: main.comp.update_cylinder_params()
		centre = Transform3D(frame.basis.orthonormalized(), viewer.origin)
	if main.workspace_follow: main.workspace_follow.rebase()
	log_primary("Recentred on the viewer")

## Saved placements are in room coordinates, so starting the app while facing
## another way put the screens behind the viewer (#121).
## Called when the app resumes.
func note_resumed() -> void:
	_schedule_check("waking", WAKE_CHECK_MSEC)

func _schedule_check(reason: String, delay_msec: int) -> void:
	var at := Time.get_ticks_msec() + delay_msec
	# A later reason pushes the check back: wait for tracking to settle.
	if _wake_check_at == 0 or at > _wake_check_at:
		_wake_check_at = at
		_wake_check_reason = reason

## Tracking coming back after being lost, or the head jumping a metre in one
## frame, means the headset re-found itself in the room: check the screens.
func _watch_tracking(head: Variant) -> void:
	if head == null:
		_head_lost = true
		return
	var pose: Transform3D = head
	if _head_lost:
		_head_lost = false
		_schedule_check("tracking returned", RELOCATE_CHECK_MSEC)
	elif _has_last_head and pose.origin.distance_to(_last_head.origin) > HEAD_JUMP_METRES:
		main._log("[PLACEMENT] The head jumped %.1f m in one frame; the headset relocated" % pose.origin.distance_to(_last_head.origin))
		_schedule_check("relocating", RELOCATE_CHECK_MSEC)
	_last_head = pose
	_has_last_head = true

## Every SNAPSHOT_MSEC while the screens are in use and in view, remember how
## far away the primary is, so a check can put it back there.
func _take_snapshot() -> void:
	var now := Time.get_ticks_msec()
	if _snapshot_at > 0 and now - _snapshot_at < SNAPSHOT_MSEC:
		return
	_snapshot_at = now
	if not main.is_xr_active or main.get("grabbed_node") != null or not is_instance_valid(main.xr_camera):
		return
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null:
		return
	var camera: Transform3D = main.xr_camera.global_transform
	# Only a primary in view and facing the viewer. Not judged on distance: a
	# screen pushed further away on purpose is the new usual.
	if restore_delta(ScreenPlacementController.group_pose(main, primary), camera, 0.0, true) != Transform3D.IDENTITY:
		return
	var flat := primary.global_position - camera.origin
	flat.y = 0.0
	if flat.length() >= 0.5:
		_snapshot_distance = flat.length()

## The primary's distance while in use, brought up to date unless the screens
## may be out of place. Saved with the layout.
func usual_distance() -> float:
	if _wake_check_at == 0 and not _has_pending:
		_snapshot_at = 0
		_take_snapshot()
	return _snapshot_distance

## `usual` is the saved usual_distance(), 0 in layouts saved without one. It
## replaces the distance of the screen shown before the layout loaded, or a
## layout further away than that would be pulled in as left behind.
func bring_restored_into_view(usual := 0.0, chosen := 0.0) -> void:
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	chosen_distance = clampf(chosen, ReachLimit.HEAD_CLEARANCE, ReachLimit.MAX_SCREEN_DISTANCE) if chosen > 0.0 else 0.0
	if usual > 0.0:
		_snapshot_distance = usual
	elif primary:
		_snapshot_distance = reset_distance(primary.mesh_size.x)
	_fetch_restored(primary)
	# Not saved: the rest of the layout is still loading.
	bring_into_view("layout restored", "The saved layout was out of view; turned it to face the viewer", false)

## A layout saved where the viewer is nowhere near now, as when the headset has moved its
## origin by metres since, comes to them whole: that far off it could hardly be used.
func _fetch_restored(primary: VRScreen) -> void:
	if primary == null or not centre is Transform3D: return
	if not main.is_xr_active or main._startup_reposition >= 0 or not is_instance_valid(main.xr_camera): return
	var eyes: Vector3 = main.xr_camera.global_position
	if primary.global_position.distance_to(eyes) <= ReachLimit.MAX_NEIGHBOUR_DISTANCE: return
	move_workspace(Transform3D(Basis(), eyes - centre.origin), "layout restored", false)
	main._log("[PLACEMENT] The saved layout was out of reach; brought it to the viewer")

static func _level_pose(pose: Transform3D) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, pose.basis.get_euler().y), pose.origin)

func bring_into_view(reason: String, message: String, save := true, thorough := false) -> void:
	if not main.is_xr_active or main._startup_reposition >= 0 or not is_instance_valid(main.xr_camera):
		return
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null:
		return
	var delta := restore_delta(ScreenPlacementController.group_pose(main, primary), main.xr_camera.global_transform,
			_snapshot_distance if thorough else 0.0, thorough)
	if delta == Transform3D.IDENTITY:
		return
	# Only ever round and nearer: the primary's own tilt isn't the loose screens'.
	var loose := _level_pose(delta * ScreenPlacementController.group_pose(main, primary)) * _level_pose(primary.arranged_transform()).affine_inverse()
	move_workspace(delta, reason, save, loose, loose)
	main._log("[PLACEMENT] " + message)
	if thorough and main.get("composition_toast"):
		main.composition_toast.show("Screens brought back", main.xr_camera, 1.5)

## How far the head leans sideways, for the screens to lean with it: level ones
## look crooked to someone lying on their side. A slight lean is not meant.
const MIN_HEAD_ROLL := deg_to_rad(3.0)

static func head_roll(viewer: Transform3D, up := Vector3.UP) -> float:
	var axis := viewer.basis.z.normalized()
	var roll := level_viewer(viewer, up).basis.x.signed_angle_to(viewer.basis.x.normalized(), axis)
	return roll if absf(roll) >= MIN_HEAD_ROLL else 0.0

## Where a reset puts the screen: x metres ahead, y above eye level, leaning
## towards the viewer by the angle z. All as it is already from the centre, so a
## screen in front of the viewer only stops facing aside. One in the viewer's head,
## or left far off, comes back upright to its own distance at eye level.
func _reset_place(primary: VRScreen, viewer: Vector3, up: Vector3) -> Vector3:
	var offset: Vector3 = primary.global_position - (centre.origin if centre is Transform3D else viewer)
	if offset.length() < ReachLimit.HEAD_CLEARANCE or (not centre is Transform3D and too_far(offset.length(), reset_target())):
		return Vector3(reset_target(), 0.0, 0.0)
	var pitch := -asin(clampf(primary.global_basis.z.normalized().dot(up), -1.0, 1.0))
	var height := offset.dot(up)
	var distance := minf(offset.length(), ReachLimit.MAX_SCREEN_DISTANCE)
	return Vector3(sqrt(maxf(distance * distance - height * height, pow(minf(distance, 1.0), 2.0))), height, pitch)

## Hold left ☰ (#121): the screens straight ahead, leaning sideways as the head
## does, at the height and up/down angle they are, as arranged and within reach,
## with the menu and keyboard at their usual places by them.
func reset_to_viewer() -> void:
	if not main.is_xr_active or not is_instance_valid(main.xr_camera):
		return
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null:
		return
	var camera: Transform3D = main.xr_camera.global_transform
	var up: Vector3 = ((main.xr_origin.global_basis * XRServer.get_reference_frame().basis).orthonormalized() * _up).normalized()
	var place := _reset_place(primary, camera.origin, up)
	straighten(primary, camera, place, head_roll(camera, up), up)
	set_centre(camera)
	if main.state_manager:
		for screen in main.screens:
			main.state_manager.keep_in_reach(screen)
			screen.apply_curvature()
		main.state_manager.save_state()
	main._ui_has_saved_offset = false
	main._set_ui_position()
	if is_instance_valid(main.virtual_keyboard):
		main.virtual_keyboard.reset_position()
		if main.virtual_keyboard.visible:
			main.virtual_keyboard._place_default()
			main.virtual_keyboard._save_offset()
	# All of that is level in the headset's space; when that is tilted, turn it.
	if up.dot(Vector3.UP) < 0.999:
		move_workspace(level_viewer(camera, up) * level_viewer(camera).affine_inverse(), "workspace levelled")
	main._sync_composition_panels()
	main._log("[PLACEMENT] Workspace reset in front of the viewer")
	main.composition_toast.show("Screens reset", main.xr_camera, 1.5)

## Brings the screens round so the primary is at `place` (_reset_place()), all
## leaning sideways by `roll`. The group goes by where the primary is, not by
## how the grip turned it; a screen turned sideways by the grip is levelled.
func straighten(primary: VRScreen, camera: Transform3D, place: Vector3, roll: float, up := Vector3.UP) -> void:
	# The loose screens' group. Those on the grid hang on the primary as it is.
	var group := primary.arranged_transform()
	var hanging := reset_delta(primary.global_transform, camera, place.x, place.y, place.z, roll)
	var pitch := place.z
	if place.y != 0.0 or place.z != 0.0:
		pitch += asin(clampf(primary.global_basis.z.normalized().dot(up), -1.0, 1.0)) - asin(clampf(group.basis.z.dot(up), -1.0, 1.0))
	# What is up for the group: it leans as a whole.
	var group_up := up
	if absf(group.basis.z.dot(up)) < 0.999:
		var level := up.cross(group.basis.z).normalized()
		group_up = Basis(group.basis.z, level.signed_angle_to(group.basis.x, group.basis.z)) * up
	var hang := ScreenPlacementController.hanging(main)
	for screen in main.screens:
		if screen == primary or not is_instance_valid(screen) or screen in hang: continue
		if main.settings.lays_out_grid() and screen.grid_mode: continue
		var back: Vector3 = screen.global_basis.z.normalized()
		if absf(back.dot(group_up)) > 0.999: continue
		var right := group_up.cross(back).normalized()
		var arranged: Basis = screen.arranged_transform().basis
		screen.global_basis = Basis(right, back.cross(right), back)
		screen.note_own_turn(arranged)
	var loose := reset_delta(group, camera, place.x, place.y, pitch, roll)
	move_workspace(hanging, "workspace reset", true, loose, loose)
	var frame := level_viewer(camera).basis
	primary.global_basis = frame * Basis(Vector3.RIGHT, place.z) * Basis(Vector3.BACK, roll)
	primary.note_own_turn(frame * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll))
	if main.comp.in_use: main.comp.update_cylinder_params()

## Where the primary screen is from the viewer, for logs: on waking, so a
## screen that moved while the headset slept shows up (#121).
func log_primary(reason: String) -> void:
	var primary: VRScreen = main.primary_screen if main.primary_screen else main.screen_mesh
	if primary == null or not is_instance_valid(main.xr_camera):
		return
	var offset: Vector3 = primary.global_position - main.xr_camera.global_position
	main._log("[PLACEMENT] %s: primary %.2f m from the viewer at %s, yaw %.0f deg" % [
		reason, offset.length(), str(primary.global_position), rad_to_deg(primary.global_rotation.y)])

## Moves every screen, the centre, the menu, the keyboard and the remembered
## placements of absent monitors by `delta` (world space), keeping them where they are to each
## other.
## The menu and keyboard move by `panels` instead when it is given, and the
## screens that don't hang on the primary by `loose`.
func move_workspace(delta: Transform3D, reason: String, save := true, panels: Variant = null, loose: Variant = null) -> void:
	# Not main.screens.duplicate(): that array is typed, and refuses the panels.
	var nodes: Array = []
	nodes.append_array(main.screens)
	for panel in [main.ui_panel_3d, main.virtual_keyboard]:
		if is_instance_valid(panel): nodes.append(panel)
	# Skip descendants of moved nodes: they inherit the same correction.
	var primary: VRScreen = main.primary_screen
	var hang := ScreenPlacementController.hanging(main) if loose != null else []
	for node in nodes:
		if not is_instance_valid(node): continue
		var inherited := false
		for other in nodes:
			if other != node and is_instance_valid(other) and other.is_ancestor_of(node):
				inherited = true
		if inherited: continue
		var move: Variant = delta
		if node not in main.screens:
			if panels != null: move = panels
		elif loose != null and node != primary and node not in hang:
			move = loose
		node.global_transform = move * node.global_transform
	if centre is Transform3D: centre = delta * centre
	# A late frame here shows the old picture once more from the new origin: a jump.
	for screen in main.screens:
		if screen.needs_reshape(): screen.apply_curvature()
	if main.comp.in_use: main.comp.update_cylinder_params()
	# Placements for temporarily absent monitors use the same scene frame.
	if main.state_manager:
		for placement in main.state_manager.remembered_placements.values():
			var on_grid: bool = int(placement.get("surface", 0)) != ScreenPlacementGrid.Shape.ORIGINAL and float(placement.get("placement_radius", 0.0)) > 0.0
			var move: Transform3D = loose if loose != null and not on_grid else delta
			var local_delta: Transform3D = main.global_transform.affine_inverse() * move * main.global_transform
			var p: Array = placement.get("pos", [0, 0, 0])
			var r: Array = placement.get("rot", [0, 0, 0])
			var t := local_delta * Transform3D(Basis.from_euler(Vector3(r[0], r[1], r[2])), Vector3(p[0], p[1], p[2]))
			placement["pos"] = [t.origin.x, t.origin.y, t.origin.z]
			var angles := t.basis.get_euler()
			placement["rot"] = [angles.x, angles.y, angles.z]
		if save: _save_at = Time.get_ticks_msec() + SAVE_DELAY_MSEC
	if main.xr_interaction: main.xr_interaction.cancel_transient_interactions(reason)
	main._sync_composition_panels()
