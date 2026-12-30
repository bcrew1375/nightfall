class_name ReachLimit
extends RefCounted

## How far a screen or panel may be from the viewer. The controller rays reach
## RAY_LENGTH (main.tscn), so anything within these can always be grabbed and
## pulled back. The menu and keyboard keep their size, so they stay closer.

const MAX_DISTANCE := 5.0
const MAX_SCREEN_DISTANCE := 10.0
## On the Original grid the slots decide: one beside a wide screen 10 m away has
## its own middle further off than that.
const MAX_NEIGHBOUR_DISTANCE := 20.0
## Past the limit by less than this it still reads as 10.0 m.
const SLACK := 0.049
## Nearer than this a screen is hard to take in, and to take hold of.
const MIN_SCREEN_DISTANCE := 1.0
## A screen any nearer is in the viewer's head: a reset brings it back out.
const HEAD_CLEARANCE := 0.3
## A screen's shorter side is at least this much of its distance (a 16:9 one is
## then a quarter as wide as it is far away, 14 degrees), and its longer side at
## most this many times it: wider than the view, with the bars still in reach.
const LEAST_SHARE := 0.25 * 9.0 / 16.0
const MOST_SHARE := 4.0
const RAY_LENGTH := 40.0

static func limit_for(node: Node3D) -> float:
	return MAX_SCREEN_DISTANCE if node is VRScreen else MAX_DISTANCE

## The least and the most a screen of this shape can be wide, this far away.
static func width_limits(aspect: float, distance: float, most_share := MOST_SHARE) -> Vector2:
	aspect = maxf(aspect, 0.01)
	var least := maxf(VRScreen.min_width(aspect), LEAST_SHARE * distance * maxf(aspect, 1.0))
	return Vector2(least, maxf(least, minf(VRScreen.MAX_WIDTH, most_share * distance * minf(aspect, 1.0))))

## How near and how far a screen of this size can be.
static func distance_limits(size: Vector2, most_share := MOST_SHARE) -> Vector2:
	var nearest := clampf(maxf(size.x, size.y) / most_share, MIN_SCREEN_DISTANCE, MAX_SCREEN_DISTANCE)
	return Vector2(nearest, clampf(minf(size.x, size.y) / LEAST_SHARE, nearest, MAX_SCREEN_DISTANCE))

## The widest radius for a grid surface around a primary this far away: 5 m for
## screens up to about 4 m away, then growing so a far screen isn't bent tighter,
## up to as far away as a screen can be.
static func max_surface_radius(distance: float) -> float:
	return minf(uncapped_surface_radius(distance), MAX_SCREEN_DISTANCE)

## The same without that last limit, which Grid Curve bends it from.
static func uncapped_surface_radius(distance: float) -> float:
	return maxf(5.0, (distance - 3.0) * 4.0)

## How far along a pointer it is `radius` from the centre, `from` being the hand as seen
## from there. A hand outside that sphere meets it twice: the one closest to `now` counts.
## NAN when it passes it by.
static func reach_to(from: Vector3, direction: Vector3, radius: float, now: float) -> float:
	var along := from.dot(direction)
	var inside := along * along - from.length_squared() + radius * radius
	if inside < 0.0: return NAN
	var far := sqrt(inside) - along
	var near := -sqrt(inside) - along
	return near if near > 0.0 and absf(near - now) < absf(far - now) else far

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
