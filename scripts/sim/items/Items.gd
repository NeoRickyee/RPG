class_name Items
extends RefCounted
## Every item in the game, by name. Saves store `Item.item_id` and find the item again here.
## The files are loaded when this class is first used, not preloaded: an item's script names `CombatSim`, which
## names `Inventory`, which names this class, and a preload would close that circle while it compiles. Treat
## these as constants.

static var RESONANCE_CRYSTAL: Item = load("res://data/items/resonance_crystal.tres") as Item
static var MOLOTOV: Item = load("res://data/items/molotov.tres") as Item

static var ALL: Array[Item] = [RESONANCE_CRYSTAL, MOLOTOV]


## The item with this id, or null.
static func by_id(item_id: StringName) -> Item:
	for item in ALL:
		if item.item_id == item_id:
			return item
	return null
