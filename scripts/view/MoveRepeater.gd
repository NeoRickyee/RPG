class_name MoveRepeater
extends RefCounted
## Hold to move (stealth.md, Time): which direction key is held, and when the next repeat of its step is due. The
## first press steps at once, which is the key press itself and not this class. A key still down after `delay_sec`
## repeats, then every `interval_sec`. The key pressed last wins; releasing it falls back to an earlier key still
## down, in step with the walk. A long frame gives one step, never a burst. `cancel` stops the walk until a key is
## pressed again. It knows nothing about the sim.

var delay_sec: float
var interval_sec: float
## The direction keys down, the one pressed last at the end.
var _held: Array[Vector2i] = []
## Seconds until the next repeat.
var _timer: float = 0.0


func _init(p_delay_sec: float, p_interval_sec: float) -> void:
	delay_sec = p_delay_sec
	interval_sec = p_interval_sec


## A direction key went down (and stepped at once). Pressed while another is down, it keeps the walk's rhythm.
func press(direction: Vector2i) -> void:
	var walking: bool = not _held.is_empty()
	_held.erase(direction)
	_held.append(direction)
	_timer = interval_sec if walking else delay_sec


## A direction key came up. The walk goes on with the key pressed before it, if that one is still down.
func release(direction: Vector2i) -> void:
	var was_active: bool = not _held.is_empty() and _held[-1] == direction
	_held.erase(direction)
	if was_active and not _held.is_empty():
		_timer = interval_sec


## Stops the walk; keys still down do nothing until one is pressed again.
func cancel() -> void:
	_held.clear()


func is_walking() -> bool:
	return not _held.is_empty()


## The step due after `delta` more seconds, or zero.
func advance(delta: float) -> Vector2i:
	if _held.is_empty():
		return Vector2i.ZERO
	_timer -= delta
	if _timer > 0.0:
		return Vector2i.ZERO
	_timer = interval_sec
	return _held[-1]
