class_name Heroine
extends Unit
## The companion on the grid. Her mana model lives in `HeroineBody`; her pin state lives in `PinSystem`.
## This class holds her position, facing, stance and per-tick movement bookkeeping.

enum Stance {
	PASSIVE_FOLLOW = 0,
	HOLD_COVER = 1,
	AUTONOMOUS_PURGE = 2,
}

## Set by `[Q]` (`CompanionController.try_toggle_heroine_mode`).
var stance: Stance = Stance.PASSIVE_FOLLOW

## Facing she keeps while holding position (`HOLD_COVER`) or operating separately.
var watch_facing: Vector2 = Vector2.RIGHT
## True on ticks when, separated, she turns to glance at the protagonist.
var is_glancing_at_protagonist: bool = false
## Feedback from the latest `[Q]` mode switch attempt (telemetry).
var last_mode_feedback: String = "PASSIVE_FOLLOW"
## Follow steps taken in the current combat tick (drives the 2nd-step vision-cone brake).
var steps_this_tick: int = 0
## Set while the ticks of a player action run in which she already stepped with him (or dashed);
## her own follow turn is skipped for those ticks.
var moved_with_protagonist: bool = false


## Turns toward `target` and remembers it as her watch direction (no change when `target` is her cell).
func face_and_watch(target: Vector2i) -> void:
	var dir := Vector2(target - cell)
	if dir.length_squared() > 0.01:
		facing = dir.normalized()
		watch_facing = facing
