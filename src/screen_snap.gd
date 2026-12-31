class_name ScreenSnap
extends RefCounted
## The Around You grid shape: every screen has its own direction, distance and size
## from the centre of the workspace (WorkspaceStability.centre), as with Grid Mode off,
## and one that is dragged lines up with those near it. Nothing hangs on the main
## screen, so resizing or moving one screen never moves another by itself.
##
## A place is a Vector3: how far round the centre and how high (radians, as in
## ScreenGrab), and how far away (metres).
##
## About level with the centre screens stand upright, as on a round wall: were they to
## tip towards the viewer, two of them side by side would lean away from each other.
## Further up or down they come to face the centre (tip()).
##
## It goes to a whole place beside, above or below another one, or else stays in the hand.
## With the sides and the height each lining up by itself, it was left halfway, or jumped
## where one of them came and went.
##
## Lining up is worked out as seen by the neighbour, with that one upright: beside it a
## screen stands as it does, however the grip turned them all.

## How near a place beside another a screen has to be held to go there: this share of half
## the narrower one's width, as seen from the centre, within these limits; and how much
## further it can be dragged before it lets go.
const CATCH_SHARE := 0.25
const LEAST_CATCH := deg_to_rad(2.0)
const MOST_CATCH := deg_to_rad(10.0)
const HOLD := 1.3
## It takes the other's distance as well if its own differs by at most this share.
const SAME_DISTANCE := 0.2
## One turned further away from the centre than this has its edges elsewhere.
const FACING := deg_to_rad(10.0)
## Up to the first a screen stands upright, from the second on it faces the centre.
const UPRIGHT := deg_to_rad(15.0)
const TIPPED := deg_to_rad(35.0)
## As wide as half the way round: a screen curved round the viewer would go on behind them.
const MOST_ROUND := PI
## Along an edge, to tell whether two screens above one another overlap.
const EDGE_POINTS := 8

enum { MIDDLE, LOW, HIGH, BEFORE, AFTER }

## How a screen of this curvature bends, this far from the centre: as on the other
## grids, Curved goes round the viewer and Slight Curve bends half as much.
static func bend_radius(curvature: int, away: float) -> float:
	return maxf(away, 0.5) * [100.0, 2.0, 1.0][clampi(curvature, 0, 2)]

## 0 where screens stand upright, 1 where they face the centre.
static func tipped(elevation: float) -> float:
	return smoothstep(UPRIGHT, TIPPED, absf(elevation))

## How far a screen this high up or down tips towards the viewer.
static func tip(elevation: float) -> float:
	return elevation * tipped(elevation)

static func direction(round: float, elevation: float) -> Vector3:
	return Vector3(-sin(round) * cos(elevation), sin(elevation), -cos(round) * cos(elevation))

## Where a screen with its middle at `offset` from the centre is.
static func place_of(offset: Vector3) -> Vector3:
	var away := maxf(offset.length(), 0.01)
	return Vector3(atan2(-offset.x, -offset.z), asin(clampf(offset.y / away, -1.0, 1.0)), away)

## The pose there, from the centre.
static func transform_at(place: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, place.x) * Basis(Vector3.RIGHT, tip(place.y)), direction(place.x, place.y) * place.z)

## Half of how far round a screen reaches. `size`: with its frame.
static func half_round(size: Vector2, curvature: int, place: Vector3) -> float:
	var radius := bend_radius(curvature, place.z)
	var angle := size.x * 0.5 / radius
	var across := sin(angle) * radius
	var nearer := (1.0 - cos(angle)) * radius
	var facing := tipped(place.y)
	# Seen from right in front, and from there further round the higher it is.
	return atan2(across, place.z * cos(place.y) - nearer * lerpf(1.0, cos(place.y), facing))

## How high up the middle of its top (1) or bottom (-1) edge is, tipped by `tip_by`.
static func edge_height(height: float, place: Vector3, tip_by: float, edge: int) -> float:
	var up := edge * height * 0.5
	return atan2(place.z * sin(place.y) + up * cos(tip_by), place.z * cos(place.y) - up * sin(tip_by))

## The screens one can line up with. `place` and `tip`: as each is seen by itself.
static func others_of(screens: Array, held: VRScreen, centre: Vector3) -> Array:
	var found := []
	for screen: VRScreen in screens:
		if screen == held or not is_instance_valid(screen) or not screen.is_visible_in_tree(): continue
		var pose := screen.global_transform.orthonormalized()
		var other := neighbour(screen.get_instance_id(), Transform3D(pose.basis, pose.origin - centre), screen.framed_size(), screen.curvature)
		if absf(other.place.x) > FACING or absf(other.place.y) > TIPPED: continue
		other.turned = wrapf(ScreenGrab.roll_of(pose.basis) - ScreenGrab.roll_of(screen.arranged_transform().basis), -PI, PI)
		found.append(other)
	return found

## `pose`: from the centre. `turned`: how much of its roll the grip gave it.
static func neighbour(id: int, pose: Transform3D, size: Vector2, curvature: int) -> Dictionary:
	return {"id": id, "frame": pose.basis, "origin": pose.origin, "place": place_of(pose.basis.inverse() * pose.origin),
		"tip": 0.0, "size": size, "curvature": curvature, "turned": 0.0}

var _size := Vector2.ONE
var _curvature := 0
var _limits := Vector2(0.0, INF)
## How much of the roll of the one it lines up with was the grip's.
var turned := 0.0
## The place it is in now: [id, across, up], or empty.
var _held := []
## Worked out once for each distance: [[key, pose from the centre, whether another is there]].
var _places := {}
## How high up each above or below another was last. At nearly
## the same distance that is where to start from.
var _heights := {}
## How far away there was no room, by the same keys.
var _no_room := {}

## `size`: with its frame.
func _init(size: Vector2, curvature: int, limits := Vector2(0.0, INF)) -> void:
	_size = size
	_curvature = curvature
	_limits = limits

func engaged() -> bool: return not _held.is_empty()

## Where a screen held at `at` goes, from the centre, or null if it is near no place.
## `keep_distance`: it was set to this one.
func line_up(at: Vector3, others: Array, keep_distance := false) -> Variant:
	var held := direction(at.x, at.y)
	var best := []
	var least := INF
	for other in others:
		var catch := clampf(minf(half_round(_size, _curvature, Vector3(0, 0, at.z)), _half_round_of(other)) * CATCH_SHARE, LEAST_CATCH, MOST_CATCH)
		for place in _places_by(other, others, at.z, keep_distance, held, catch * HOLD):
			var was: bool = place[0] == _held
			var off := held.angle_to(place[1].origin)
			if off > (catch * HOLD if was else catch): continue
			# The one it is in goes first, and one that is free before one that isn't.
			if was: off -= 4.0
			if place[2]: off += 2.0
			if off < least:
				least = off
				best = place
				turned = other.turned
	_held = best[0] if not best.is_empty() else []
	return best[1] if engaged() else null

## The places by `other` that may be within `reach` of `held`: beside it as high up, or level
## with its top or bottom; above and below it in the middle, or level with a side.
func _places_by(other: Dictionary, others: Array, away: float, keep_distance: bool, held: Vector3, reach: float) -> Array:
	var its_own := keep_distance or not _about_as_far(away, other)
	var key := [other.id, away if its_own else 0.0]
	if not _places.has(key):
		if _places.size() > 32: _places.clear()
		var at := _as_far(Vector3(0, 0, away), other, keep_distance)
		var level := [MIDDLE]
		if absf(_size.y - other.size.y) * 0.5 / at.z > LEAST_CATCH: level += [LOW, HIGH]
		var middle := [MIDDLE]
		if absf(half_round(_size, _curvature, at) - _half_round_of(other)) > LEAST_CATCH: middle += [LOW, HIGH]
		var kinds := []
		for side in [BEFORE, AFTER]:
			for kind in level: kinds.append([side, kind])
			for kind in middle: kinds.append([kind, side])
		_places[key] = kinds.map(func(kind): return [[other.id] + kind, null, false])
	var from_it := place_of(other.frame.inverse() * held)
	return _places[key].filter(func(place):
		if place[1] == null:
			if _out_of_reach(place[0][1], place[0][2], other, from_it, reach): return false
			place[1] = spot(other, place[0][1], place[0][2], away, keep_distance)
			place[2] = _covers_any(place[1], others)
		return true)

## Whether a place above or below `other` is surely further than `reach` from `held`: those
## take the longest to work out, and while the distance changes that is every frame.
func _out_of_reach(across: int, upright: int, other: Dictionary, held: Vector3, reach: float) -> bool:
	if upright != BEFORE and upright != AFTER: return false
	var way := 1 if upright == AFTER else -1
	# Its middle is beyond the other's edge.
	if way * (edge_height(other.size.y, other.place, other.tip, way) - held.y) > reach: return true
	if across != MIDDLE: return false
	var off := absf(wrapf(held.x - other.place.x, -PI, PI))
	return off > PI * 0.5 or asin(cos(held.y) * sin(off)) > reach

static func _about_as_far(away: float, other: Dictionary) -> bool:
	return absf(away - other.place.z) <= SAME_DISTANCE * other.place.z

## `at`, as far away as `other` is: on the same upright wall round the centre, or where
## screens face the centre as far from that.
func _as_far(at: Vector3, other: Dictionary, keep: bool) -> Vector3:
	if keep or not _about_as_far(at.z, other): return at
	var wall: float = other.place.z * cos(other.place.y) / maxf(cos(at.y), 0.1)
	return Vector3(at.x, at.y, clampf(lerpf(wall, other.place.z, tipped(at.y)), minf(_limits.x, at.z), maxf(_limits.y, minf(at.z, other.place.z))))

static func _half_round_of(other: Dictionary) -> float:
	return half_round(other.size, other.curvature, other.place)

func _overlap_across(place: Vector3, other: Dictionary) -> float:
	return half_round(_size, _curvature, place) + _half_round_of(other) - absf(wrapf(place.x - other.place.x, -PI, PI))

func _overlap_upright(place: Vector3, other: Dictionary) -> float:
	var tip_by := tip(place.y)
	return minf(edge_height(_size.y, place, tip_by, 1), edge_height(other.size.y, other.place, other.tip, 1)) \
		- maxf(edge_height(_size.y, place, tip_by, -1), edge_height(other.size.y, other.place, other.tip, -1))

## How much higher it would have to be to line up.
func _off_height(kind: int, other: Dictionary, place: Vector3) -> float:
	if kind == MIDDLE: return other.place.y - place.y
	return edge_height(other.size.y, other.place, other.tip, 1 if kind in [HIGH, AFTER] else -1) \
		- edge_height(_size.y, place, tip(place.y), 1 if kind in [HIGH, BEFORE] else -1)

## The top (1) or bottom (-1) edge of a screen, as seen from the centre: how far round and up.
static func _edge(place: Vector3, tip_by: float, size: Vector2, curvature: int, edge: int) -> PackedVector2Array:
	var radius := bend_radius(curvature, place.z)
	var basis := Basis(Vector3.UP, place.x) * Basis(Vector3.RIGHT, tip_by)
	var middle := direction(place.x, place.y) * place.z
	var found := PackedVector2Array()
	for i in EDGE_POINTS + 1:
		var angle := (0.5 - float(i) / EDGE_POINTS) * size.x / radius
		var seen := place_of(middle + basis * Vector3(sin(angle) * radius, edge * size.y * 0.5, (1.0 - cos(angle)) * radius))
		found.append(Vector2(seen.x, seen.y))
	return found

## How far `points` are beyond `line` at the least, up (side 1) or down (-1), where they
## are over one another (INF: nowhere). Both go one way round.
static func _beyond(points: PackedVector2Array, line: PackedVector2Array, side: int) -> float:
	var least := INF
	var i := 0
	for point in points:
		if point.x < line[0].x: continue
		while i < line.size() - 2 and point.x > line[i + 1].x: i += 1
		if point.x > line[i + 1].x: break
		var height := lerpf(line[i].y, line[i + 1].y, inverse_lerp(line[i].x, line[i + 1].x, point.x))
		least = minf(least, side * (point.y - height))
	return least

## How far apart the two are at the least, at `place` above (AFTER) or below it.
## Negative: they overlap. The edges of large screens that tip differently bend apart,
## so with the middles meeting the corners would be over the other screen.
func _between(kind: int, other: Dictionary, place: Vector3) -> float:
	var from_it := Vector3(place.x - other.place.x, place.y, place.z)
	var side := 1 if kind == AFTER else -1
	var mine := _edge(from_it, tip(place.y), _size, _curvature, -side)
	var its := _edge(Vector3(0, other.place.y, other.place.z), other.tip, other.size, other.curvature, side)
	var least := minf(_beyond(mine, its, side), _beyond(its, mine, -side))
	return least if is_finite(least) else 0.0

## `at`, at the height where it does. A step up doesn't raise the edge by quite as much.
## `across`: where it is to go sideways, which counts above and below another. There
## nothing of either is covered, the corners included, if there is room for that.
func _at_height(kind: int, other: Dictionary, at: Vector3, keep: bool, across := MIDDLE) -> Vector3:
	if kind != BEFORE and kind != AFTER: return _meeting(kind, other, at, keep)
	var key := [other.id, across, kind]
	if absf(_no_room.get(key, INF) - at.z) < 0.1: return _meeting(kind, other, at, keep)
	var was: float = _heights.get(key, NAN)
	var clear := at
	if is_nan(was): clear = _meeting(kind, other, at, keep)
	else: clear.y = was
	var way := 1.0 if kind == AFTER else -1.0
	for step in 12:
		clear = _as_far(clear, other, keep)
		clear.x = _round(across, other, clear)
		var off := _between(kind, other, clear)
		if absf(off) < 0.001: break
		if off < 0.0 and absf(clear.y) > ScreenGrab.MAX_ELEVATION - 0.001:
			# So large and near that it would still be over it from overhead: the middles meet.
			_no_room[key] = at.z
			_heights.erase(key)
			return _meeting(kind, other, at, keep)
		clear.y = clampf(clear.y - way * off, -ScreenGrab.MAX_ELEVATION, ScreenGrab.MAX_ELEVATION)
	_heights[key] = clear.y
	return clear

## `at`, where the middles of the edges line up.
func _meeting(kind: int, other: Dictionary, at: Vector3, keep: bool) -> Vector3:
	for step in 12:
		at = _as_far(at, other, keep)
		var off := _off_height(kind, other, at)
		if absf(off) < 0.00001: break
		at.y = clampf(at.y + off, -ScreenGrab.MAX_ELEVATION, ScreenGrab.MAX_ELEVATION)
	return at

func _round(kind: int, other: Dictionary, place: Vector3) -> float:
	var mine := half_round(_size, _curvature, place)
	var its := _half_round_of(other)
	match kind:
		LOW: return other.place.x - its + mine
		HIGH: return other.place.x + its - mine
		BEFORE: return other.place.x - its - mine
		AFTER: return other.place.x + its + mine
	return other.place.x

## Whether at `pose` it would be over one of them.
func _covers_any(pose: Transform3D, others: Array) -> bool:
	return others.any(func(other):
		var place := place_of(other.frame.inverse() * pose.origin)
		return _overlap_across(place, other) > LEAST_CATCH * 0.5 and _overlap_upright(place, other) > LEAST_CATCH * 0.5)

## Whether an edge of one meets the facing edge of the other, as seen from the centre: beside,
## above or below it, however far away each is and however they are turned together. Not one
## that is over the other, nor one with a gap between.
static func touching(a: Dictionary, b: Dictionary) -> bool:
	var ahead: Vector3 = a.origin.normalized() + b.origin.normalized()
	if ahead.length() < 0.1: return false
	var up: Vector3 = a.frame.y
	if up.cross(ahead).length() < 0.05 * ahead.length(): return false
	var from_between := Basis.looking_at(ahead, up).inverse()
	for upright in [false, true]:
		for side in [-1, 1]:
			if _edges_meet(_seen_edge(a, from_between, side, upright), _seen_edge(b, from_between, -side, upright), side, upright): return true
	return false

## An edge as it really is, seen from the centre: the left (1) or right (-1), as (up, round)
## from the bottom, or if `flat` the top (1) or bottom (-1), as (round, up) from the right.
static func _seen_edge(screen: Dictionary, frame: Basis, side: int, flat: bool) -> PackedVector2Array:
	var radius := bend_radius(screen.curvature, screen.origin.length())
	var found := PackedVector2Array()
	for i in EDGE_POINTS + 1:
		var along := float(i) / EDGE_POINTS - 0.5
		var angle: float = -(along if flat else side * 0.5) * screen.size.x / radius
		var height: float = (side * 0.5 if flat else along) * screen.size.y
		var seen := place_of(frame * (screen.origin + screen.frame * Vector3(sin(angle) * radius, height, (1.0 - cos(angle)) * radius)))
		found.append(Vector2(seen.x, seen.y) if flat else Vector2(seen.y, seen.x))
	return found

## Whether `line`, which is to be on the `side` of `edge`, meets it in the middle. One above
## the other (`somewhere`), it may also touch it anywhere without going over it: the edges of
## large ones bend apart.
static func _edges_meet(edge: PackedVector2Array, line: PackedVector2Array, side: int, somewhere: bool) -> bool:
	var from := maxf(edge[0].x, line[0].x)
	var to := minf(edge[-1].x, line[-1].x)
	if to - from < LEAST_CATCH: return false
	var least := INF
	var middle := 0.0
	for i in EDGE_POINTS + 1:
		var at := lerpf(from, to, float(i) / EDGE_POINTS)
		var gap := side * wrapf(_value_at(line, at) - _value_at(edge, at), -PI, PI)
		least = minf(least, gap)
		if i * 2 == EDGE_POINTS: middle = gap
	return absf(middle) < LEAST_CATCH or somewhere and absf(least) < LEAST_CATCH

static func _value_at(line: PackedVector2Array, at: float) -> float:
	for i in line.size() - 1:
		if at <= line[i + 1].x or i == line.size() - 2:
			return lerpf(line[i].y, line[i + 1].y, clampf(inverse_lerp(line[i].x, line[i + 1].x, at), 0.0, 1.0))
	return line[-1].y

## Next to `other`, across and up by `across` and `upright`.
func spot(other: Dictionary, across: int, upright: int, away: float, keep_distance := false) -> Transform3D:
	var place := _at_height(upright, other, Vector3(other.place.x, other.place.y, away), keep_distance, across)
	place.x = _round(across, other, place)
	return Transform3D(other.frame, Vector3.ZERO) * transform_at(place)

## Where a new screen goes that is wanted at `at`: lined up there, or if another is in
## the way at the nearest place beside, above or below one of them. `at` if all are taken.
func free_place(at: Vector3, others: Array) -> Transform3D:
	var wanted := transform_at(at)
	var lined_up: Variant = line_up(at, others)
	if lined_up == null: lined_up = wanted
	if not _covers_any(lined_up, others): return lined_up
	var best := wanted
	var nearest := INF
	for other in others:
		for kinds in [[BEFORE, MIDDLE], [AFTER, MIDDLE], [MIDDLE, BEFORE], [MIDDLE, AFTER]]:
			var pose := spot(other, kinds[0], kinds[1], at.z)
			if absf(place_of(pose.origin).y) > ScreenGrab.MAX_ELEVATION or _covers_any(pose, others): continue
			var off := wanted.origin.angle_to(pose.origin)
			if off < nearest - 0.0001:
				nearest = off
				best = pose
	return best
