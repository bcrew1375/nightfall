class_name ScreenGrab
extends RefCounted
## Dragging a screen by its bar: the grabbed point stays under the pointer.
## Moving the hand towards or away from the screen pulls or pushes it. The
## screen turns to face the viewer and keeps the tilt it had towards them.

## Metres of screen travel per metre of hand travel, towards or away.
const PUSH := 12.0
## Turning the wrist shifts the hand a little: that much isn't a push.
const PUSH_SLACK := 0.03
const MIN_REACH := 0.5

## How far along the pointer the grabbed point is.
var reach := 1.0
var _point := Vector3.ZERO # The grabbed point, from the screen's centre and unrotated.
var _tilt := 0.0 # The screen's pitch beyond facing the viewer.
var _hand := Vector3.ZERO
var _forward := Vector3.FORWARD
var _pushed := 0.0

func _init(screen: Transform3D, point: Vector3, hand: Transform3D, viewer: Vector3) -> void:
	reach = maxf(point.distance_to(hand.origin), MIN_REACH)
	_point = screen.basis.orthonormalized().inverse() * (point - screen.origin)
	_tilt = screen.basis.get_euler().x - elevation(screen.origin, viewer)
	_hand = hand.origin
	_forward = -hand.basis.z.normalized()

static func elevation(position: Vector3, viewer: Vector3) -> float:
	var offset := position - viewer
	return atan2(offset.y, Vector2(offset.x, offset.z).length())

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
		var pitch := clampf(_tilt + elevation(result.origin, viewer), -1.4, 1.4)
		var yaw := atan2(viewer.x - result.origin.x, viewer.z - result.origin.z)
		result.basis = Basis.from_euler(Vector3(pitch, yaw, 0.0))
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
