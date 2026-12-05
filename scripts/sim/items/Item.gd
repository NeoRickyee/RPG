@tool
class_name Item
extends Resource
## One kind of thing the protagonist carries (`docs/design/items.md`), one `.tres` per kind in `data/items/`.
## The file says how it is carried; a subclass says what using it does. `UseItemAction` asks the item, so a new
## item is a new script and a new file, listed in `Items`. Its own numbers are `@export`s of its script, tuned in
## its file; `BalanceConfig` holds only the rules any source can trigger.

enum Slot {
	HEAVY, ## Each one carried takes a heavy slot (`Inventory.heavy_slots_max`)
	POCKET, ## Takes no slot; limited by `max_carried`
}

@export var item_id: StringName = &"ITEM"
## Translation key of its name.
@export var name_key: String = ""
@export var slot: Slot = Slot.POCKET
## Most he can carry at once (0 = no limit of its own).
@export var max_carried: int = 0
## Using it takes one out of the inventory.
@export var consumed_on_use: bool = true


## Whether `actor` can use it on `target_cell` right now. Items that need no target ignore the cell.
func can_use(_sim: CombatSim, _actor: Protagonist, _target_cell: Vector2i) -> bool:
	return false


func use(_sim: CombatSim, _actor: Protagonist, _target_cell: Vector2i) -> void:
	pass


## Where a hotkey press aims it until there is a targeting UI (`Grid.NO_CELL` = nowhere).
func default_target(_sim: CombatSim) -> Vector2i:
	return Grid.NO_CELL
