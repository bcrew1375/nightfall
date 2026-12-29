class_name StickSteps
extends RefCounted
## The thumbstick, pushed up or down, changes a number in steps: one at once,
## then more and faster while it is held.

const PUSH := 0.5
const LET_GO := 0.3
const FIRST_WAIT := 0.4
const SLOWEST := 8.0 # Steps a second,
const FASTEST := 40.0 # and after this many seconds of repeating:
const SPEED_UP := 2.0
## Metres a step.
const STEP := 0.1

var _way := 0
var _held := 0.0
var _owed := 0.0
## A stick already pushed when this began was for something else: it has to come back first.
var _ready := false

## How many steps to take this frame, up positive.
func step(stick: Vector2, delta: float) -> int:
	if not _ready:
		_ready = stick.length() < LET_GO
		return 0
	var way := 0
	if _way != 0 and stick.y * _way > LET_GO: way = _way
	elif absf(stick.y) > PUSH and absf(stick.y) > absf(stick.x): way = 1 if stick.y > 0.0 else -1
	if way != _way:
		_way = way
		_held = 0.0
		_owed = 0.0
		return way
	if way == 0: return 0
	_held += delta
	if _held < FIRST_WAIT: return 0
	_owed += delta * lerpf(SLOWEST, FASTEST, clampf((_held - FIRST_WAIT) / SPEED_UP, 0.0, 1.0))
	var steps := int(_owed)
	_owed -= steps
	return way * steps

## `value` that many steps on, from the number it shows as. One already past a
## limit may stay there.
static func stepped(value: float, steps: int, least: float, most: float) -> float:
	return clampf((roundf(value / STEP) + steps) * STEP, minf(least, value), maxf(most, value))
