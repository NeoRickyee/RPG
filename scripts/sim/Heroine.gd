class_name Heroine
extends Unit
## The companion on the grid. Her mana model lives in `HeroineBody`, what lasts one fight in `CombatCondition`, her
## pin state in `PinSystem` and her decisions in her brain (`CompanionController`). This class holds her position,
## facing and stance.

enum Stance {
	PASSIVE_FOLLOW = 0,
	HOLD_COVER = 1,
}

## Set by `[Q]` (`StanceOrder`).
var stance: Stance = Stance.PASSIVE_FOLLOW

## Steps she has taken this tick (`StepAction`): a follow step she cannot take ends her turn only after one.
var steps_this_tick: int = 0

## The player's `[F]` used her next turn up front (`DashStrikeOrder`): on it she does nothing.
var turn_spent: bool = false
## She has Dashed this tick (`DashAction`): her moves are over, and `dash_strike` is the enemy she strikes next.
var dashed_this_tick: bool = false
var dash_strike: Enemy = null

## Set by the combat once it has made it (`CombatSim`).
var condition: CombatCondition


func _init(p_brain: Brain) -> void:
	id = &"heroine"
	brain = p_brain
	senses = HeroineSenses.new()


## What she knows of `enemy` (her record, `HeroineSenses`), or null when she has never seen or heard it.
func known(enemy: Enemy) -> KnownEnemy:
	return awareness.get(enemy) as KnownEnemy


## Her record of enemies: every enemy she has seen or heard (heroine.md, What she knows). Her brain reads this, never
## the enemy list.
func known_enemies() -> Array[KnownEnemy]:
	var record: Array[KnownEnemy] = []
	for entry: Awareness in awareness.values():
		if entry is KnownEnemy:
			record.append(entry as KnownEnemy)
	return record


## She looks through her cone and updates her record (`HeroineSenses.look`).
func look(world: WorldView, at_tick_end: bool = false) -> void:
	if at_tick_end:
		senses.look(self, world)
	else:
		senses.look_before_turn(self, world)


func is_standing() -> bool:
	return not condition.is_down


## Collapsed, she still blocks her tile.
func blocks_its_tile() -> bool:
	return true


## On her way to free him, or following him in `PASSIVE_FOLLOW` while not next to him.
func is_running(world: WorldView) -> bool:
	if world.pins.is_held(world.protagonist):
		return true
	return (
		stance == Stance.PASSIVE_FOLLOW
		and world.map.manhattan_distance(cell, world.protagonist.cell) > world.balance.heroine.companion_leash_tiles
	)


