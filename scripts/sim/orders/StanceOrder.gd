class_name StanceOrder
extends Order
## `[Q]`: switches her between `PASSIVE_FOLLOW` and `HOLD_COVER`. Only while she is free and standing and her cone
## could reach him from where she stands (heroine.md, Stances).


## Her cone could reach him from where she stands, whichever way she faces: a full circle of her vision range covers
## enough of his tile (`vision_tile_min_coverage`).
static func she_could_see_him(world: WorldView) -> bool:
	return Sight.sees(world.map, world.heroine.get_viewer(world).all_round(), world.protagonist.cell, world.balance.vision.vision_tile_min_coverage)


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return sim.world.heroine_can_act() and she_could_see_him(sim.world)


func apply(sim: CombatSim, _actor: Unit) -> void:
	var heroine: Heroine = sim.heroine
	if heroine.stance == Heroine.Stance.PASSIVE_FOLLOW:
		heroine.stance = Heroine.Stance.HOLD_COVER
	else:
		heroine.stance = Heroine.Stance.PASSIVE_FOLLOW
	sim.log.add(CombatEvents.StanceChanged.new(heroine.stance))
