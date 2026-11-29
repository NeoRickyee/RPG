class_name ActionEnergy
extends RefCounted
## The action energy accumulator of one AI unit (the protagonist has none: every key press of his is one tick).
## Every combat tick grants `base_tick_energy_threshold` (120); each action costs the unit's current energy cost,
## derived from its state at the start of its turn. An 80-cost unit therefore acts 1, 2, 1, 2 times on successive
## ticks.

## Accumulated energy.
var value: int = 0
## Set when the unit acted as part of someone else's action: its next turn is skipped.
var _skips_next_turn: bool = false


## Grants one tick of energy and calls `act` once per affordable action.
## `cost` is fixed for the whole turn; `act` may zero `value` to end the turn early.
func run_turn(grant: int, cost: int, act: Callable) -> void:
	if not grant(grant):
		return
	while try_spend(cost):
		act.call()


## Grants one tick of energy. False, with nothing granted, when this turn is skipped (`skip_next_turn`).
func grant(amount: int) -> bool:
	if _skips_next_turn:
		_skips_next_turn = false
		value = 0
		return false
	value += amount
	return true


## Pays for one action at `cost`, when it can.
func try_spend(cost: int) -> bool:
	var action_cost: int = maxi(1, cost)
	if value < action_cost:
		return false
	value -= action_cost
	return true


## How many actions the unit gets on the next tick at `cost`.
func actions_after_grant(grant: int, cost: int) -> int:
	if _skips_next_turn:
		return 0
	return (value + grant) / maxi(1, cost)


## This unit acted as part of the protagonist's action (a follow step, a Dash-Strike): that action's tick is its
## turn, so it does nothing more on it and starts the tick after with no energy.
func skip_next_turn() -> void:
	_skips_next_turn = true


func clear() -> void:
	value = 0
	_skips_next_turn = false
