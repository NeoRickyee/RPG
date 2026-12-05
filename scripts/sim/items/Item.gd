@tool
class_name Item
extends Resource
## One kind of thing the protagonist carries (`docs/design/items.md`), one `.tres` per kind in `data/items/`.
## The file says how it is carried; a subclass says what using it does. `UseItemAction` asks the item, so a new
## item is a new script and a new file, listed in `Items`. Its own numbers are `@export`s of its script, tuned in
## its file; `BalanceConfig` holds only the rules any source can trigger.

## What using it on a tile would do to her, for the aim preview (items.md).
enum HeroineMark {
	NONE, ## It does not reach her tile, or does nothing to her
	SHIELDED, ## Her uniform takes it, for mana
	INJURED, ## Nothing shields her: the Combat Game Over
}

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


## True for an item he aims at a tile: its hotkey opens the aim mode (`CombatInput`) and he picks the tile. False
## for one that goes where it goes (the crystal, to her: `default_target`).
func is_aimed_at_tile() -> bool:
	return false


## Whether he can send it to `cell` right now, for an item aimed at a tile.
func can_target(_sim: CombatSim, _cell: Vector2i) -> bool:
	return false


## The tiles it covers landing on `cell`.
func get_area(_sim: CombatSim, _cell: Vector2i) -> Array[Vector2i]:
	return [] as Array[Vector2i]


## What landing on `cell` would do to her tile, worked out without using it.
func heroine_mark(_sim: CombatSim, _cell: Vector2i) -> HeroineMark:
	return HeroineMark.NONE


## Where the aim starts when its hotkey opens the aim mode (`Grid.NO_CELL` when it can land nowhere).
func aim_start(_sim: CombatSim) -> Vector2i:
	return Grid.NO_CELL


## For an item not aimed at a tile: where a hotkey press sends it (`Grid.NO_CELL` = nowhere).
func default_target(_sim: CombatSim) -> Vector2i:
	return Grid.NO_CELL
