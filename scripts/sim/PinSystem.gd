class_name PinSystem
extends RefCounted
## Single owner of pin state: who is held, by whom (an enemy or a room trap), and for how many ticks.
## Everything else (`HeroineBody`, `TickManager`, the views, events) asks this object.
##
## It only records state. What a pin does to mana lives in `HeroineBody.process_combat_tick()`;
## how pins start and end (contact by facing, Peak discharge, self-unpin, fire) lives in `CombatSim`.

## Emitted whenever any pin starts or ends.
signal changed()

## How an active pin on the heroine ended.
enum Resolution {
	PEAK = 0, ## She Peaked; the discharge incapacitated the pinning enemy
	SELF_UNPIN = 1, ## She spent mana to break free (TIER_3+); the attacker is now in a fight with her
	FIRE = 2, ## Molotov fire on the pinning enemy made it let go
}

var _heroine_pinned: bool = false
## Enemy holding the heroine. Null for a room trap or a scripted pin.
var heroine_pinner: Enemy = null
## Room trap holding the heroine (`&""` when an enemy or nothing holds her).
var heroine_trap_id: StringName = &""
## Combat ticks elapsed in the current heroine pin.
var heroine_pin_ticks: int = 0

var _protagonist_restrained: bool = false
## Enemy holding the protagonist, when known.
var protagonist_pinner: Enemy = null
## The enemy she freed him from while he is still down: she brings him back once it is out of it (combat.md, target
## priority 4), so a holder she struck from beside him does not find her kneeling.
var protagonist_freed_from: Enemy = null


func is_heroine_pinned() -> bool:
	return _heroine_pinned


func is_protagonist_restrained() -> bool:
	return _protagonist_restrained


## True while `enemy` is holding the heroine or the protagonist.
func is_pinner(enemy: Enemy) -> bool:
	return enemy != null and (enemy == heroine_pinner or enemy == protagonist_pinner)


func start_heroine_pin(attacker: Enemy, trap_id: StringName = &"") -> void:
	_heroine_pinned = true
	heroine_pinner = attacker
	heroine_trap_id = trap_id
	heroine_pin_ticks = 0
	changed.emit()


## Ends the heroine pin and returns the enemy that was holding her (null for a trap).
func end_heroine_pin() -> Enemy:
	var attacker: Enemy = heroine_pinner
	_heroine_pinned = false
	heroine_pinner = null
	heroine_trap_id = &""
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
