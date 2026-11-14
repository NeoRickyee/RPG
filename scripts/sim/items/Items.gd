class_name Items
extends RefCounted
## Every item in the game, by name. Saves store `Item.item_id` and find the item again here.

const RESONANCE_CRYSTAL: Item = preload("res://data/items/resonance_crystal.tres")
const MOLOTOV: Item = preload("res://data/items/molotov.tres")

const ALL: Array[Item] = [RESONANCE_CRYSTAL, MOLOTOV]


## The item with this id, or null.
static func by_id(item_id: StringName) -> Item:
	for item in ALL:
		if item.item_id == item_id:
			return item
	return null
