class_name ActionEnergy
extends RefCounted
## The 100-point action energy accumulator for one actor.
## Every combat tick grants `base_tick_energy_threshold`; each action costs `cost`.
## An 80-cost actor therefore acts 1, 1, 1, 2 times over four ticks.
##
## `cost` is the pace the unit committed to at its last decision (`CombatSim` re-commits it at fixed
## points of the tick), not a live value: a state change mid-tick takes effect from the unit's next decision.

## Accumulated energy.
var value: int = 0
## Committed energy cost per action. Negative = not committed yet.
var cost: int = -1


func has_committed_cost() -> bool:
	return cost >= 0


## Grants one tick of energy and calls `act` once per affordable action.
## `cost` is read once for the whole turn; `act` may zero `value` to end the turn early.
func run_turn(grant: int, act: Callable) -> void:
	var action_cost: int = maxi(1, cost)
	value += grant
	while value >= action_cost:
		value -= action_cost
		act.call()


## How many actions the actor gets on the next tick.
func actions_after_grant(grant: int) -> int:
	return (value + grant) / maxi(1, cost)


func clear() -> void:
	value = 0
