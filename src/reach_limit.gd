class_name ReachLimit
extends RefCounted

## How far a screen or panel may be from the viewer. The controller rays reach
## RAY_LENGTH (main.tscn), so anything within these can always be grabbed and
## pulled back. The menu and keyboard keep their size, so they stay closer.

const MAX_DISTANCE := 5.0
const MAX_SCREEN_DISTANCE := 10.0
## A screen beside a wide one 10 m away has its own middle further off than that.
const MAX_NEIGHBOUR_DISTANCE := 20.0
## Only keeps a screen out of the viewer's head.
const MIN_SCREEN_DISTANCE := 0.3
const RAY_LENGTH := 40.0

static func limit_for(node: Node3D) -> float:
	return MAX_SCREEN_DISTANCE if node is VRScreen else MAX_DISTANCE

## The widest radius for a grid surface around a primary this far away: 5 m for
## screens up to about 4 m away, then growing so a far screen isn't bent tighter.
static func max_surface_radius(distance: float) -> float:
	return maxf(5.0, (distance - 3.0) * 4.0)

## Closer screens are composited in front, down to 10 cm apart. Above the
## ambient light (0) and below the controls (from 997).
static func layer_order(distance: float) -> int:
	return clampi(int((50.0 - distance) * 10.0), 1, 500)

## `position`, moved straight towards `viewer` if it's further than `max_distance`.
static func clamp_position(position: Vector3, viewer: Vector3, max_distance: float = MAX_DISTANCE) -> Vector3:
	var offset := position - viewer
	if offset.length() <= max_distance:
		return position
	return viewer + offset.normalized() * max_distance

## Pulls `node` back within reach of `viewer`. True when it had to move.
static func pull_in(node: Node3D, viewer: Vector3, max_distance: float = MAX_DISTANCE) -> bool:
	var clamped := clamp_position(node.global_position, viewer, max_distance)
	if clamped.is_equal_approx(node.global_position):
		return false
	node.global_position = clamped
	return true
