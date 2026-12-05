class_name Items
extends RefCounted
## The items code names by hand: the crystal, which `Inventory` keeps the charge of, and the ones the sandbox and the
## tests pack. Every item, these included, is in `Catalog.items()`. Treat these as constants.

static var RESONANCE_CRYSTAL: Item = Catalog.items().find(&"ITEM_RESONANCE_CRYSTAL") as Item
static var MOLOTOV: Item = Catalog.items().find(&"ITEM_MOLOTOV") as Item
