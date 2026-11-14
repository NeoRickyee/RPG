class_name ActionEnergy
extends RefCounted
## The 100-point action energy accumulator for one actor.
## Every combat tick grants `base_tick_energy_threshold`; each action costs the actor's current energy cost,
## derived from its state at the start of its turn. An 80-cost actor therefore acts 1, 1, 1, 2 times over four ticks.

## Accumulated energy.
var value: int = 0


## Grants one tick of energy and calls `act` once per affordable action.
## `cost` is fixed for the whole turn; `act` may zero `value` to end the turn early.
func run_turn(grant: int, cost: int, act: Callable) -> void:
	var action_cost: int = maxi(1, cost)
	value += grant
	while value >= action_cost:
		value -= action_cost
		act.call()


## How many actions the actor gets on the next tick at `cost`.
func actions_after_grant(grant: int, cost: int) -> int:
	return (value + grant) / maxi(1, cost)


## One tick of energy for a unit that acts on the player's input between ticks: it cannot bank more than one
## tick's worth, however long the player waits.
func grant_capped(grant: int) -> void:
	value = mini(value + grant, grant)


## This actor acted as part of `other`'s action: it gets no turn of its own until `other` can act again.
func wait_for(other: ActionEnergy, grant: int) -> void:
	value = other.value - grant


func clear() -> void:
	value = 0
