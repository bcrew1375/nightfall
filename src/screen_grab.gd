class_name ScreenGrab
extends RefCounted
## Dragging a screen by its bar: the grabbed point stays under the pointer.
## Moving the hand towards or away from the screen pulls or pushes it. The
## screen turns left and right to face the viewer, tilts up and down with the
## hand (lying down needs that), and keeps the sideways lean it had.

## Metres of screen travel per metre of hand travel, towards or away.
const PUSH := 12.0
## Turning the wrist shifts the hand a little: that much isn't a push.
const PUSH_SLACK := 0.03
const MIN_REACH := 0.5
## Radians of screen tilt per radian of hand tilt.
const HAND_TILT := 0.66
## Tilting this far either side of upright leaves the screen upright.
const LEVEL_TILT := 0.052
## Smoothing of the hand (One Euro): the slowest cutoff in Hz, which takes out
## its tremor, and how much it rises with speed, so a quick move doesn't trail.
const STEADY_HZ := 1.5
const STEADY_HZ_PER_RADIAN := 17.0 # per radian a second
const STEADY_HZ_PER_METRE := 40.0 # per metre a second
## A click on the bar shakes the hand less than this. It isn't a drag yet.
const START_ANGLE := deg_to_rad(0.5)
const START_TRAVEL := 0.02

## Whether the hand has moved enough to move the screen.
var started := false
## A grid surface sets the angle: face the viewer until then, not the hand.
var faces_viewer := false
## Off on a PC, where a mouse does the pointing.
var tilts := true

## How far along the pointer the grabbed point is.
var reach := 1.0
var _point := Vector3.ZERO # The grabbed point, from the screen's centre and unrotated.
var _pitch := 0.0 # The screen's own at the start.
var _raw_at := Vector3.ZERO
var _raw_forward := Vector3.FORWARD
var _steady_at := Vector3.ZERO
var _steady_forward := Vector3.FORWARD
var _speed := Vector3.ZERO
var _turn_speed := Vector3.ZERO
var _tilt := 0.0 # The same, beyond facing the viewer.
var _roll := 0.0
var _hand_pitch := 0.0
var _hand := Vector3.ZERO
var _forward := Vector3.FORWARD
var _pushed := 0.0

func _init(screen: Transform3D, point: Vector3, hand: Transform3D, viewer: Vector3) -> void:
	reach = maxf(point.distance_to(hand.origin), MIN_REACH)
	_point = screen.basis.orthonormalized().inverse() * (point - screen.origin)
	var angles := screen.basis.orthonormalized().get_euler()
	_pitch = angles.x
	_tilt = _pitch - elevation(screen.origin, viewer)
	_roll = angles.z
	_hand = hand.origin
	_forward = -hand.basis.z.normalized()
	_hand_pitch = pitch_of(_forward)
	_raw_at = _hand
	_raw_forward = _forward
	_steady_at = _hand
	_steady_forward = _forward

## Call every frame before pose(). True from when the hand really moves.
func start(hand: Transform3D) -> bool:
	if not started:
		started = _forward.angle_to(-hand.basis.z.normalized()) > START_ANGLE \
				or hand.origin.distance_to(_hand) > START_TRAVEL
	return started

## The hand without its tremor, for pose() and settle(). Call it once a frame.
func steady(hand: Transform3D, delta: float) -> Transform3D:
	delta = clampf(delta, 0.0001, 0.1)
	var forward := -hand.basis.z.normalized()
	# How fast it moves, itself smoothed (1 Hz), from the raw hand of last frame.
	_speed = _speed.lerp((hand.origin - _raw_at) / delta, _share(1.0, delta))
	_turn_speed = _turn_speed.lerp((forward - _raw_forward) / delta, _share(1.0, delta))
	_raw_at = hand.origin
	_raw_forward = forward
	_steady_at = _steady_at.lerp(hand.origin, _share(STEADY_HZ + STEADY_HZ_PER_METRE * _speed.length(), delta))
	_steady_forward = _steady_forward.lerp(forward, _share(STEADY_HZ + STEADY_HZ_PER_RADIAN * _turn_speed.length(), delta)).normalized()
	return Transform3D(Basis(Quaternion(forward, _steady_forward)) * hand.basis.orthonormalized(), _steady_at)

## How much of the way a low-pass filter goes in one frame.
static func _share(cutoff: float, delta: float) -> float:
	return 1.0 - exp(-TAU * cutoff * delta)

static func pitch_of(direction: Vector3) -> float:
	return atan2(direction.y, Vector2(direction.x, direction.z).length())

func _hand_tilted(forward: Vector3) -> float:
	if not tilts: return _pitch
	return levelled(unlevelled(_pitch) + (pitch_of(forward) - _hand_pitch) * HAND_TILT)

## Upright within LEVEL_TILT, then catching up by twice that. Without a step: a
## tall screen would hop back and forth at the edge.
static func levelled(tilt: float) -> float:
	return signf(tilt) * clampf((absf(tilt) - LEVEL_TILT) * 2.0, 0.0, absf(tilt))

## The tilt that levelled() turns into `pitch`.
static func unlevelled(pitch: float) -> float:
	if absf(pitch) < 0.002 or absf(pitch) >= LEVEL_TILT * 2.0: return pitch
	return pitch * 0.5 + signf(pitch) * LEVEL_TILT

static func elevation(position: Vector3, viewer: Vector3) -> float:
	return pitch_of(position - viewer)

## Where the screen goes for this pointer, `nearest` to `furthest` metres from the viewer.
func pose(hand: Transform3D, viewer: Vector3, nearest: float, furthest: float) -> Transform3D:
	var travel := (hand.origin - _hand).dot(_forward)
	var pushed := signf(travel) * maxf(absf(travel) - PUSH_SLACK, 0.0) * PUSH
	reach = maxf(reach + pushed - _pushed, MIN_REACH)
	_pushed = pushed
	var forward := -hand.basis.z.normalized()
	var result := Transform3D(Basis.IDENTITY, hand.origin + forward * reach)
	# Facing the viewer depends on where the centre is, which depends on the
	# facing: a few rounds settle it. Past a limit the reach itself gives way,
	# so pulling back answers at once.
	for round in 6:
		var pitch := clampf(_tilt + elevation(result.origin, viewer) if faces_viewer else _hand_tilted(forward), -1.4, 1.4)
		var yaw := atan2(viewer.x - result.origin.x, viewer.z - result.origin.z)
		result.basis = Basis.from_euler(Vector3(pitch, yaw, _roll))
		result.origin = hand.origin + forward * reach - result.basis * _point
		var distance := result.origin.distance_to(viewer)
		var excess := distance - clampf(distance, nearest, furthest)
		if not is_zero_approx(excess): reach = maxf(reach - excess, MIN_REACH)
	result.origin = ReachLimit.clamp_position(result.origin, viewer, furthest)
	return result

## A grid surface decided the depth: reach to where the grabbed point ended up,
## so the screen keeps up with the pointer along the surface.
func settle(screen: Transform3D, hand: Transform3D) -> void:
	var point := screen.origin + screen.basis.orthonormalized() * _point
	reach = clampf((point - hand.origin).dot(-hand.basis.z.normalized()), MIN_REACH, ReachLimit.RAY_LENGTH)
