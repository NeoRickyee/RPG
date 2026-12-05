class_name UseItemAction
extends Action
## He uses an item he carries, on `target_cell` when the item needs one. The item says whether it can be used
## and what it does (`Item.can_use`, `Item.use`). Not while he is held or down.

var item: Item
var target_cell: Vector2i


func _init(p_item: Item, p_target_cell: Vector2i = Grid.NO_CELL) -> void:
	item = p_item
	target_cell = p_target_cell


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	var user := actor as Protagonist
	if user == null or item == null or user.is_downed or sim.pins.is_held(user) or user.inventory.count(item) <= 0:
		return false
	return item.can_use(sim, user, target_cell)


func apply(sim: CombatSim, actor: Unit) -> void:
	var user := actor as Protagonist
	if item.consumed_on_use:
		user.inventory.remove(item)
	sim.log.add(CombatEvents.ItemUsed.new(item, target_cell))
	item.use(sim, user, target_cell)
