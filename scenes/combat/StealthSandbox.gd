class_name StealthSandbox
extends CombatScene
## The graybox sandbox: the combat scene opened with a test room, and a loadout of its own.

## Charge of the Resonance Crystal he carries in (`[1]` hands or throws it to the heroine).
@export var start_crystal_charge: float = 100.0
## Molotovs he carries in (`[2]` throws one on whoever holds one of them).
@export var start_molotovs: int = 1


## The crystal first (`[1]`), then the Molotovs (`[2]`).
func _pack_loadout(inventory: Inventory) -> void:
	inventory.clear()
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(start_crystal_charge)
	inventory.add(Items.MOLOTOV, start_molotovs)
