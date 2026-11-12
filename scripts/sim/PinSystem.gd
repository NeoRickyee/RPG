class_name PinSystem
extends RefCounted
## Single owner of pin state: who is held, by whom, and for how many ticks.
## Everything else (`GameState`, `TickManager`, the views) asks this object.
##
## It only records state. What a pin does to mana lives in `GameState.process_combat_tick()`;
## what happens when a pin ends (incapacitate, chain pin, Hard Fight) lives in `CombatSim`.
## Seam for the design to-do list: a pin during a collapse, pins on the protagonist and
## fight-or-pin by facing all change how pins start and end, which happens only here and in `CombatSim`.

## Emitted whenever any pin starts or ends.
signal changed()

## How an active pin on the heroine ended.
enum Resolution {
	PEAK = 0, ## Instability reached 100% and she Peaked
	SELF_UNPIN = 1, ## She spent mana to break free (TIER_3+)
}

var _heroine_pinned: bool = false
## Enemy holding the heroine. Can be null for a pin without a unit (tests, scripted events).
var heroine_pinner: Enemy = null
## Combat ticks elapsed in the current heroine pin.
var heroine_pin_ticks: int = 0

var _protagonist_restrained: bool = false
## Enemy holding the protagonist, when known.
var protagonist_pinner: Enemy = null


func is_heroine_pinned() -> bool:
	return _heroine_pinned


func is_protagonist_restrained() -> bool:
	return _protagonist_restrained


func start_heroine_pin(attacker: Enemy) -> void:
	_heroine_pinned = true
	heroine_pinner = attacker
	heroine_pin_ticks = 0
	changed.emit()


## Ends the heroine pin and returns the enemy that was holding her (may be null).
func end_heroine_pin() -> Enemy:
	var attacker: Enemy = heroine_pinner
	_heroine_pinned = false
	heroine_pinner = null
	heroine_pin_ticks = 0
	changed.emit()
	return attacker


## Counts one pinned combat tick. Returns the new tick count (0 when not pinned).
func count_pinned_tick() -> int:
	if not _heroine_pinned:
		return 0
	heroine_pin_ticks += 1
	return heroine_pin_ticks


func set_protagonist_restrained(restrained: bool, attacker: Enemy = null) -> void:
	_protagonist_restrained = restrained
	protagonist_pinner = attacker if restrained else null
	changed.emit()


func reset() -> void:
	_heroine_pinned = false
	heroine_pinner = null
	heroine_pin_ticks = 0
	_protagonist_restrained = false
	protagonist_pinner = null
	changed.emit()
