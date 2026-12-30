class_name ScreenGrab
extends RefCounted
## Dragging a screen by its bar: the grabbed point stays under the pointer.
## The screen moves over a sphere around the viewer, up to right overhead: always
## as far away, upright, and squarely facing them. The viewer is where they sit
## (WorkspaceStability.centre), not where they lean or walk meanwhile. Moving the hand towards or away from the
## screen pulls or pushes it.
## Dragged with the grip instead (`free`), it turns with the hand as if held by
## it, and stays at whatever angle it is left. It keeps its distance likewise.

## Metres of screen travel per metre of hand travel, towards or away.
const PUSH := 12.0
## Turning the wrist shifts the hand a little: that much isn't a push.
const PUSH_SLACK := 0.03
## Only a hand that moves mostly along where it points pushes: from this share of
## its movement (squared) on, and wholly from the second. Sweeping an arm about
## has some of it too, which would add up. A radian of turning counts as moving
## TURN_METRES aside.
const PUSH_FROM := 0.5
const PUSH_WHOLLY := 0.8
const TURN_METRES := 0.3
const MIN_REACH := 0.1
## A screen that didn't face the viewer turns to as it is moved: two thirds of
## the way for each of these (radians) the pointer turns.
const FACING_TURN := 0.08
## The highest and lowest it goes. Over the top it would be upside down.
const MAX_ELEVATION := deg_to_rad(85.0)
## The most it goes round, in radians for each one the pointer turns. By the
## zenith a small move is a long way round, and past it, half a turn at once.
const MAX_ROUND := 2.5
## Smoothing of the hand (One Euro): the slowest cutoff in Hz, which takes out
## its tremor, and how much it rises with speed, so a quick move doesn't trail.
const STEADY_HZ := 1.5
const STEADY_HZ_PER_RADIAN := 17.0 # per radian a second
const STEADY_HZ_PER_METRE := 40.0 # per metre a second
## A click on the bar shakes the hand less than this. It isn't a drag yet.
const START_ANGLE := deg_to_rad(0.5)
const START_TRAVEL := 0.02
const START_TWIST := deg_to_rad(1.5)

## Whether the hand has moved enough to move the screen.
var started := false
## Sliding over a grid surface, which decides the depth and the angle.
var on_grid := false
## Held by the grip: turns with the hand.
var free := false
## Upright about level with the viewer, instead of tipped to face them (ScreenSnap.tip()).
var _stands := false
## Lines the screen up with others: takes a place (ScreenSnap) and whether its distance was set,
## and gives where it goes, from the viewer, and how much of its roll the grip gave the one it is
## lined up with, or null.
## Only what is shown: the hand goes on from where it would be without.
var line_up := Callable()

## How far along the pointer the grabbed point is.
var reach := 1.0
## How far the screen is from the viewer.
var _away := 1.0
var _round := 0.0 # Which way from the viewer the screen is, and how high.
var _elevation := 0.0
var _line := Vector3.FORWARD # From the viewer to the grabbed point.
var _askew := Quaternion.IDENTITY # What the screen was turned from that when grabbed.
var _turned := 0.0 # Radians the pointer has turned since.
var _lean := 0.0 # Sideways.
## The screen's basis without the turn the grip gave it (VRScreen.own_turn).
var arranged := Basis.IDENTITY
var _arranged_lean := 0.0
var _arranged_askew := Quaternion.IDENTITY
## Which way is up for the main screen as it is, and as arranged, when this is
## another one: it comes to lean as that one does. A lean left over from the
## grid, or from the grip, looks crooked beside it. null: it keeps its lean.
var _group_up: Variant = null
var _arranged_up: Variant = null
var _first_lean := 0.0
var _first_arranged_lean := 0.0
var _basis := Basis.IDENTITY # The screen's and the hand's when grabbed.
var _hand_basis := Basis.IDENTITY
var _point := Vector3.ZERO # The grabbed point, from the screen's centre and unrotated.
var _raw_at := Vector3.ZERO
var _raw_forward := Vector3.FORWARD
var _steady_at := Vector3.ZERO
var _steady_forward := Vector3.FORWARD
var _speed := Vector3.ZERO
var _turn_speed := Vector3.ZERO
var _raw_turn := Quaternion.IDENTITY
var _steady_turn := Quaternion.IDENTITY
var _spin := Vector3.ZERO
var _hand := Vector3.ZERO
var _forward := Vector3.FORWARD
var _pushed := 0.0
## Metres away it was set to with set_away(), kept until the hand pushes or pulls. 0: none.
var _fixed := 0.0
var _travel := 0.0 # Of the hand, along where it pointed at the time.
var _moving := Vector3.ZERO # The hand's movement a frame, over the last few.
var _turning := 0.0
var _delta := 1.0 / 90.0
var _last_hand := Vector3.ZERO
var _last_forward := Vector3.FORWARD

## `without_turn`: the screen's basis without the turn the grip gave it, if any.
func _init(screen: Transform3D, point: Vector3, hand: Transform3D, viewer: Vector3, without_turn: Variant = null, stands := false) -> void:
	_stands = stands
	reach = maxf(point.distance_to(hand.origin), MIN_REACH)
	var basis := screen.basis.orthonormalized()
	_point = basis.inverse() * (point - screen.origin)
	_away = maxf(screen.origin.distance_to(viewer), 0.01)
	var back := (viewer - screen.origin) / _away
	_round = atan2(back.x, back.z)
	_elevation = asin(clampf(-back.y, -1.0, 1.0))
	arranged = without_turn.orthonormalized() if without_turn != null else basis
	_lean = _lean_of(basis)
	_arranged_lean = _lean_of(arranged)
	_first_lean = _lean
	_first_arranged_lean = _arranged_lean
	_line = (point - viewer).normalized()
	_askew = (_facing(_lean).inverse() * basis).get_rotation_quaternion()
	_arranged_askew = (_facing(_arranged_lean).inverse() * arranged).get_rotation_quaternion()
	_basis = basis
	_hand_basis = hand.basis.orthonormalized()
	_raw_turn = _hand_basis.get_rotation_quaternion()
	_steady_turn = _raw_turn
	_hand = hand.origin
	_forward = -hand.basis.z.normalized()
	_last_hand = _hand
	_last_forward = _forward
	_raw_at = _hand
	_raw_forward = _forward
	_steady_at = _hand
	_steady_forward = _forward

## Call every frame before pose(). True from when the hand really moves.
func start(hand: Transform3D) -> bool:
	if not started:
		started = _forward.angle_to(-hand.basis.z.normalized()) > START_ANGLE \
				or hand.origin.distance_to(_hand) > START_TRAVEL \
				or (free and (hand.basis.orthonormalized() * _hand_basis.inverse()).get_rotation_quaternion().get_angle() > START_TWIST)
	return started

## Puts the screen this far from the viewer, from the next pose() on. It stays
## there until the hand has moved PUSH_SLACK towards or away again.
func set_away(metres: float) -> void:
	started = true
	_away = metres
	_fixed = metres
	_travel = 0.0
	_pushed = 0.0

## The hand without its tremor, for pose() and settle(). Call it once a frame.
func steady(hand: Transform3D, delta: float) -> Transform3D:
	delta = clampf(delta, 0.0001, 0.1)
	_delta = delta
	var forward := -hand.basis.z.normalized()
	# How fast it moves, itself smoothed (1 Hz), from the raw hand of last frame.
	_speed = _speed.lerp((hand.origin - _raw_at) / delta, _share(1.0, delta))
	_turn_speed = _turn_speed.lerp((forward - _raw_forward) / delta, _share(1.0, delta))
	_raw_at = hand.origin
	_raw_forward = forward
	_steady_at = _steady_at.lerp(hand.origin, _share(STEADY_HZ + STEADY_HZ_PER_METRE * _speed.length(), delta))
	_steady_forward = _steady_forward.lerp(forward, _share(STEADY_HZ + STEADY_HZ_PER_RADIAN * _turn_speed.length(), delta)).normalized()
	# The twist about that direction, likewise.
	var turn := hand.basis.get_rotation_quaternion()
	var step := turn * _raw_turn.inverse()
	if step.w < 0.0: step = -step
	_spin = _spin.lerp(step.get_axis() * step.get_angle() / delta if step.get_angle() > 0.00001 else Vector3.ZERO, _share(1.0, delta))
	_raw_turn = turn
	_steady_turn = _steady_turn.slerp(turn, _share(STEADY_HZ + STEADY_HZ_PER_RADIAN * _spin.length(), delta)).normalized()
	var smooth := Basis(_steady_turn)
	return Transform3D(Basis(Quaternion(-smooth.z, _steady_forward)) * smooth, _steady_at)

## How much of the way a low-pass filter goes in one frame.
static func _share(cutoff: float, delta: float) -> float:
	return 1.0 - exp(-TAU * cutoff * delta)

## The upright basis of a screen whose front points along `back`.
static func upright(back: Vector3) -> Basis:
	var right := Vector3.UP.cross(back)
	right = right.normalized() if right.length() > 0.0001 else Vector3.RIGHT
	return Basis(right, back.cross(right), back)

## How far a screen is turned sideways from upright, about its middle.
static func roll_of(basis: Basis) -> float:
	return upright(basis.z).x.signed_angle_to(basis.x, basis.z)

## The same, or none for one facing straight up or down: there is no telling a
## lean from which way round it is.
static func _lean_of(basis: Basis) -> float:
	return roll_of(basis) if absf(basis.z.y) < 0.999 else 0.0

## `main_screen`: the main screen's basis; `main_arranged`: without the grip's turn.
func lean_with(main_screen: Basis, main_arranged: Basis) -> void:
	_group_up = _up_of(main_screen.orthonormalized())
	_arranged_up = _up_of(main_arranged.orthonormalized())

## Which way is up for screens arranged around one with this basis.
static func _up_of(basis: Basis) -> Vector3:
	return Basis(basis.z, _lean_of(basis)) * Vector3.UP

## The lean that is upright by `up` for a screen here; `otherwise` if it faces along it.
func _lean_by(up: Vector3, otherwise: float) -> float:
	var back := _facing(0.0).z
	var right := up.cross(back)
	return upright(back).x.signed_angle_to(right.normalized(), back) if right.length() > 0.05 else otherwise

## Squarely facing the viewer, where the screen is.
func _facing(lean: float) -> Basis:
	return Basis(Vector3.UP, _round) * Basis(Vector3.RIGHT, _elevation - _untipped()) * Basis(Vector3.BACK, lean)

## By how much less than facing the viewer it is tipped.
func _untipped() -> float: return _elevation - ScreenSnap.tip(_elevation) if _stands else 0.0

## Takes the screen to where a point of it, `at` from its centre and unrotated, is in
## direction `line`: _move_to(), for one that needn't face the viewer.
func _bring(at: Vector3, line: Vector3, turned: float) -> void:
	for step in 12 if _stands else 1:
		var before := Vector2(_round, _elevation)
		var lean := Basis(Vector3.BACK, _lean)
		_move_to(lean.inverse() * Basis(Vector3.RIGHT, -_untipped()) * lean * at - Vector3(0, 0, _away), line, turned)
		if before.distance_to(Vector2(_round, _elevation)) < 0.00001 or _untipped() == 0.0: break

## Takes the screen round and up until the grabbed point (at `held` from the
## viewer, as the screen faces) is in direction `line`, the pointer having
## turned by `turned`.
func _move_to(held: Vector3, line: Vector3, turned: float) -> void:
	var point := (Basis(Vector3.BACK, _lean) * held).normalized()
	var above := atan2(point.y, -point.z)
	var highest := minf(MAX_ELEVATION, PI * 0.5 - above)
	var lowest := maxf(-MAX_ELEVATION, -PI * 0.5 - above)
	var up := asin(clampf(line.y / maxf(Vector2(point.y, point.z).length(), 0.01), -1.0, 1.0)) - above
	up = clampf(up, lowest, highest)
	var at := Basis(Vector3.RIGHT, up) * point
	var left := wrapf(atan2(-line.x, -line.z) - atan2(-at.x, -at.z) - _round, -PI, PI)
	var most := MAX_ROUND * turned
	_round += clampf(left, -most, most)
	left -= clampf(left, -most, most)
	# Not round there yet: it waits overhead instead of coming down on this side.
	_elevation = lerpf(up, highest if up > 0.0 else lowest, smoothstep(0.0, PI / 3.0, absf(left)))

## Where the screen goes for a point of it, `at` from its centre and unrotated, to be
## in the direction the grabbed point was: as far away and as much askew as it was.
func keep_in_line(at: Vector3, viewer: Vector3) -> Transform3D:
	var askew := Basis(_askew)
	_bring(askew * at, _line, TAU)
	arranged = _facing(_arranged_lean) * Basis(_arranged_askew)
	return Transform3D(_facing(_lean) * askew, viewer + ScreenSnap.direction(_round, _elevation) * _away)

## How much of the hand's movement is a push or pull.
func _push_share(moved: Vector3, turned: float, forward: Vector3) -> float:
	var share := 1.0 - exp(-_delta / 0.05)
	_moving = _moving.lerp(moved, share)
	_turning = lerpf(_turning, turned, share)
	var along := _moving.dot(forward)
	var all := _moving.length_squared() + pow(_turning * TURN_METRES, 2.0) + pow(0.02 * _delta, 2.0)
	return smoothstep(PUSH_FROM, PUSH_WHOLLY, along * along / all)

## Where the screen goes for this pointer, `nearest` to `furthest` metres from the viewer.
func pose(hand: Transform3D, viewer: Vector3, nearest: float, furthest: float) -> Transform3D:
	var forward := -hand.basis.z.normalized()
	# Along where it points now, halfway between two frames, or each step of a
	# swing adds a little push.
	var moved := hand.origin - _last_hand
	var turned := _last_forward.angle_to(forward)
	var ahead := (forward + _last_forward).normalized()
	_travel += moved.dot(ahead) * _push_share(moved, turned, ahead)
	_turned += turned
	_last_hand = hand.origin
	_last_forward = forward
	if free: return _free_pose(hand, viewer, nearest, furthest)
	if on_grid: return _grid_pose(hand.origin, forward, viewer, nearest, furthest)
	var pushed := signf(_travel) * maxf(absf(_travel) - PUSH_SLACK, 0.0) * PUSH
	# One already past a limit may stay there, but goes no further.
	_away = clampf(_away + pushed - _pushed, minf(nearest, _away), maxf(furthest, _away))
	_pushed = pushed
	if pushed != 0.0: _fixed = 0.0
	# Viewer and screen turn as one piece, so the grabbed point stays as far from
	# the viewer too: where the pointer meets that sphere is where it goes.
	var squared := 1.0 - exp(-_turned / FACING_TURN)
	if _group_up != null:
		_lean = lerp_angle(_first_lean, _lean_by(_group_up, _lean), squared)
		_arranged_lean = lerp_angle(_first_arranged_lean, _lean_by(_arranged_up, _arranged_lean), squared)
	var askew := Basis(_askew.slerp(Quaternion.IDENTITY, squared))
	var held := (_facing(_lean) * askew * _point + ScreenSnap.direction(_round, _elevation) * _away)
	var from := hand.origin - viewer
	var meets := ReachLimit.reach_to(from, forward, held.length(), reach)
	reach = maxf(meets if not is_nan(meets) else -from.dot(forward), MIN_REACH)
	var line := (from + forward * reach).normalized()
	_bring(askew * _point, line, _line.angle_to(line))
	_line = line
	if line_up.is_valid():
		var lined_up: Variant = line_up.call(Vector3(_round, _elevation, _away), _fixed > 0.0)
		if lined_up != null:
			# Exactly in line, whatever is left of how it was askew.
			var pose: Transform3D = lined_up[0]
			arranged = pose.basis * Basis(Vector3.BACK, -lined_up[1])
			return Transform3D(pose.basis, viewer + pose.origin)
	arranged = _facing(_arranged_lean) * Basis(_arranged_askew.slerp(Quaternion.IDENTITY, squared))
	return Transform3D(_facing(_lean) * askew, viewer + ScreenSnap.direction(_round, _elevation) * _away)

## Held by the grip it turns as the hand does, with the grabbed point under the pointer. It
## stays as far from the viewer as it was, though the hand isn't where they are, but for
## being pushed and pulled.
func _free_pose(hand: Transform3D, viewer: Vector3, nearest: float, furthest: float) -> Transform3D:
	var forward := -hand.basis.z.normalized()
	var pushed := signf(_travel) * maxf(absf(_travel) - PUSH_SLACK, 0.0) * PUSH
	# One already past a limit may stay there, but goes no further.
	_away = clampf(_away + pushed - _pushed, minf(nearest, _away), maxf(furthest, _away))
	_pushed = pushed
	var basis := (hand.basis.orthonormalized() * _hand_basis.inverse() * _basis).orthonormalized()
	var held := hand.origin - basis * _point
	for round in 6:
		reach = maxf(reach + _away - (held + forward * reach).distance_to(viewer), MIN_REACH)
	var offset := held + forward * reach - viewer
	if offset.length() < 0.01: offset = forward * 0.01
	offset = offset.normalized() * _away
	_round = atan2(-offset.x, -offset.z)
	_elevation = asin(clampf(offset.y / _away, -1.0, 1.0))
	arranged = _facing(_arranged_lean)
	return Transform3D(basis, viewer + offset)

## On a grid the surface sets the angle afterwards; until then, face the viewer.
func _grid_pose(from: Vector3, forward: Vector3, viewer: Vector3, nearest: float, furthest: float) -> Transform3D:
	nearest = minf(nearest, _away)
	var result := Transform3D(Basis.IDENTITY, from + forward * reach)
	# The facing depends on where the centre is and the other way round.
	for round in 6:
		result.basis = upright((viewer - result.origin).normalized())
		var centre := from - result.basis * _point
		var distance := (centre + forward * reach).distance_to(viewer)
		reach = maxf(reach + clampf(distance, nearest, furthest) - distance, MIN_REACH)
		result.origin = centre + forward * reach
	result.origin = ReachLimit.clamp_position(result.origin, viewer, furthest)
	return result

## A grid surface decided the depth: reach to where the grabbed point ended up,
## so the screen keeps up with the pointer along the surface.
func settle(screen: Transform3D, hand: Transform3D) -> void:
	var point := screen.origin + screen.basis.orthonormalized() * _point
	reach = clampf((point - hand.origin).dot(-hand.basis.z.normalized()), MIN_REACH, ReachLimit.RAY_LENGTH)
