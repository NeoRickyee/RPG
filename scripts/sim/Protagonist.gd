class_name Protagonist
extends Unit
## The player character. Acts only on the player's input (`CombatSim.perform`), one tick per key press, so his
## `energy` is unused. Whether he is held lives in `PinSystem`.

## Incapacitated after she freed him by fighting his attacker. He cannot move or use items until she
## reaches him and spends `protagonist_revive_mana_cost` to bring him back.
var is_downed: bool = false
## What he carries (`GameState.inventory` in the game, a fresh one in tests).
var inventory: Inventory


func _init() -> void:
	id = &"protagonist"


## Down, he lies on his tile: anyone may step over him or stop on it, and nobody shoves him aside.
func is_standing() -> bool:
	return not is_downed
