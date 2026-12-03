class_name HoldCloseAction
extends Action
## `[Hold Close]` on or off (heroine.md, Hold Close). Free. Turning it on needs the pair within 1.5 tiles of each other
## and at least one of them next to cover.

var enabled: bool


func _init(p_enabled: bool) -> void:
	enabled = p_enabled
	takes_a_tick = false


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	if sim.pins.is_held(sim.heroine) or sim.protagonist.is_downed:
		return false
	return not enabled or _pair_is_hidden_together(sim.world)


func apply(sim: CombatSim, _actor: Unit) -> void:
	sim.body.set_holding_close(enabled)


## The pair stand within 1.5 tiles of each other, and at least one of them is next to cover.
static func _pair_is_hidden_together(world: WorldView) -> bool:
	var his_cell: Vector2i = world.protagonist.cell
	var her_cell: Vector2i = world.heroine.cell
	if world.map.grid_distance(his_cell, her_cell) > 1.5:
		return false
	return world.map.is_adjacent_to_cover(his_cell) or world.map.is_adjacent_to_cover(her_cell)
