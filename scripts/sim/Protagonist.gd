class_name Protagonist
extends Unit
## The player character. Moves only on player commands; whether he is held lives in `PinSystem`.

## Incapacitated after she freed him by fighting his attacker. He cannot move or use items until she
## reaches him and spends `protagonist_revive_mana_cost` to bring him back.
var is_downed: bool = false
## What he carries (`GameState.inventory` in the game, a fresh one in tests).
var inventory: Inventory


## Walking or crouching speed. He acts on the player's input (`CombatSim.perform`), not through `decide`.
func get_action_energy_cost(balance: BalanceConfig) -> int:
	return balance.protagonist_crouch_energy_cost if is_crouching else balance.protagonist_walk_energy_cost
