class_name CombatEvents
extends RefCounted
## Every kind of `CombatEvent`. Each holds what a listener needs to show or react to it, and prints as one log
## line. A new kind is a new class here, added to the log where the sim makes it happen.


# ==============================================================================
# Movement and senses
# ==============================================================================

## A unit changed cell. `is_step` is false when it was put there (a swap, a shove, a dash landing).
class UnitMoved extends CombatEvent:
	var unit: Unit
	var from_cell: Vector2i
	var to_cell: Vector2i
	var is_step: bool

	func _init(p_unit: Unit, p_from: Vector2i, p_to: Vector2i, p_is_step: bool) -> void:
		unit = p_unit
		from_cell = p_from
		to_cell = p_to
		is_step = p_is_step

	func _to_string() -> String:
		return "%s %s %s -> %s" % [unit_name(unit), "steps" if is_step else "is moved", from_cell, to_cell]


## A unit turned in place (`TurnAction`) from facing `from_facing` to `to_facing`.
class Turned extends CombatEvent:
	var unit: Unit
	var from_facing: Vector2
	var to_facing: Vector2

	func _init(p_unit: Unit, p_from: Vector2, p_to: Vector2) -> void:
		unit = p_unit
		from_facing = p_from
		to_facing = p_to

	func _to_string() -> String:
		return "%s turns to %s" % [unit_name(unit), to_facing]


## An enemy picked up her scent (it shows `~` while he sees it).
class ScentPicked extends CombatEvent:
	var enemy: Enemy

	func _init(p_enemy: Enemy) -> void:
		enemy = p_enemy

	func _to_string() -> String:
		return "%s picks up her scent" % unit_name(enemy)


## What an enemy knows changed: it noticed someone (`SUSPICIOUS`), raised the alarm (`ALERT`), or lost the trail.
class AwarenessChanged extends CombatEvent:
	var enemy: Enemy
	var from_state: Enemy.State
	var to_state: Enemy.State

	func _init(p_enemy: Enemy, p_from: Enemy.State, p_to: Enemy.State) -> void:
		enemy = p_enemy
		from_state = p_from
		to_state = p_to

	func _to_string() -> String:
		return "%s: %s -> %s" % [unit_name(enemy), Enemy.State.keys()[from_state], Enemy.State.keys()[to_state]]


# ==============================================================================
# Fights and damage
# ==============================================================================

class FightStarted extends CombatEvent:
	var enemy: Enemy

	func _init(p_enemy: Enemy) -> void:
		enemy = p_enemy

	func _to_string() -> String:
		return "%s fights her" % unit_name(enemy)


## The enemy stopped fighting her and chases again.
class FightEnded extends CombatEvent:
	var enemy: Enemy

	func _init(p_enemy: Enemy) -> void:
		enemy = p_enemy

	func _to_string() -> String:
		return "%s is no longer fighting her" % unit_name(enemy)


## `attacker` hit `target` (`attacker` is null for fire). `amount` is HP for an enemy and mana for her.
class Hit extends CombatEvent:
	var attacker: Unit
	var target: Unit
	var amount: float

	func _init(p_attacker: Unit, p_target: Unit, p_amount: float) -> void:
		attacker = p_attacker
		target = p_target
		amount = p_amount

	func _to_string() -> String:
		return "%s hits %s for %.1f" % ["fire" if attacker == null else unit_name(attacker), unit_name(target), amount]


## An enemy is out of the fight (HP 0, or a Peak discharge).
class EnemyDown extends CombatEvent:
	var enemy: Enemy

	func _init(p_enemy: Enemy) -> void:
		enemy = p_enemy

	func _to_string() -> String:
		return "%s is down" % unit_name(enemy)


# ==============================================================================
# Pins
# ==============================================================================

## She is held, by `attacker` or, when it is null, by the room trap `trap_id`.
class PinStarted extends CombatEvent:
	var attacker: Enemy
	var trap_id: StringName

	func _init(p_attacker: Enemy, p_trap_id: StringName = &"") -> void:
		attacker = p_attacker
		trap_id = p_trap_id

	func _to_string() -> String:
		return "she is pinned by %s" % (String(trap_id) if attacker == null else unit_name(attacker))


class PinEnded extends CombatEvent:
	var resolution: PinSystem.Resolution
	var attacker: Enemy

	func _init(p_resolution: PinSystem.Resolution, p_attacker: Enemy) -> void:
		resolution = p_resolution
		attacker = p_attacker

	func _to_string() -> String:
		return "her pin ends (%s)" % PinSystem.Resolution.keys()[resolution]


class ProtagonistHeld extends CombatEvent:
	var enemy: Enemy

	func _init(p_enemy: Enemy) -> void:
		enemy = p_enemy

	func _to_string() -> String:
		return "he is held by %s" % unit_name(enemy)


## `left_down`: she fought his attacker off, and he stays down until she revives him.
class ProtagonistReleased extends CombatEvent:
	var enemy: Enemy
	var left_down: bool

	func _init(p_enemy: Enemy, p_left_down: bool) -> void:
		enemy = p_enemy
		left_down = p_left_down

	func _to_string() -> String:
		return "he is let go%s" % (" and stays down" if left_down else "")


class ProtagonistRevived extends CombatEvent:
	func _to_string() -> String:
		return "she revives him"


# ==============================================================================
# Her body (written by `HeroineBody`)
# ==============================================================================

## `[Hold Close]` went on or off, by his order or because something ended it (his step, a grab, her Peak).
class HoldCloseChanged extends CombatEvent:
	var enabled: bool

	func _init(p_enabled: bool) -> void:
		enabled = p_enabled

	func _to_string() -> String:
		return "Hold Close %s" % ("on" if enabled else "off")


class Peak extends CombatEvent:
	var is_muffled_hold: bool
	var bloom_radius_tiles: float

	func _init(p_is_muffled_hold: bool, p_bloom_radius_tiles: float) -> void:
		is_muffled_hold = p_is_muffled_hold
		bloom_radius_tiles = p_bloom_radius_tiles

	func _to_string() -> String:
		return "she Peaks%s" % (" (muffled)" if is_muffled_hold else "")


## Her collapse ran its course and the Peak reset applied. She stays down while an enemy holds her at grab tier 0.
class CollapseEnded extends CombatEvent:
	func _to_string() -> String:
		return "her collapse ends"


## She is on her feet again, weakened after a collapse, or not after a clean crystal.
class StoodUp extends CombatEvent:
	func _to_string() -> String:
		return "she stands up"


## Fire reached her at `TIER_0_DEPLETED`: the Combat Game Over.
class GameOver extends CombatEvent:
	func _to_string() -> String:
		return "game over (fire on her at TIER_0)"


# ==============================================================================
# Orders
# ==============================================================================

## `[Q]` switched her stance.
class StanceChanged extends CombatEvent:
	var stance: Heroine.Stance

	func _init(p_stance: Heroine.Stance) -> void:
		stance = p_stance

	func _to_string() -> String:
		return "she switches to %s" % Heroine.Stance.keys()[stance]


# ==============================================================================
# Items and the room
# ==============================================================================

class ItemUsed extends CombatEvent:
	var item: Item
	var target_cell: Vector2i

	func _init(p_item: Item, p_target_cell: Vector2i) -> void:
		item = p_item
		target_cell = p_target_cell

	func _to_string() -> String:
		return "he uses %s" % item.item_id


class FireStarted extends CombatEvent:
	var cells: Array[Vector2i]
	var duration_ticks: int

	func _init(p_cells: Array[Vector2i], p_duration_ticks: int) -> void:
		cells = p_cells
		duration_ticks = p_duration_ticks

	func _to_string() -> String:
		return "fire on %d cells for %d ticks" % [cells.size(), duration_ticks]


class TrapSprung extends CombatEvent:
	var trap_id: StringName
	var cell: Vector2i

	func _init(p_trap_id: StringName, p_cell: Vector2i) -> void:
		trap_id = p_trap_id
		cell = p_cell

	func _to_string() -> String:
		return "trap %s springs at %s" % [trap_id, cell]


## A noise was made (stealth.md, Noise).
class NoiseMade extends CombatEvent:
	var cell: Vector2i
	var radius_tiles: float

	func _init(p_cell: Vector2i, p_radius_tiles: float) -> void:
		cell = p_cell
		radius_tiles = p_radius_tiles

	func _to_string() -> String:
		return "a noise at %s reaches %.1f tiles" % [cell, radius_tiles]
