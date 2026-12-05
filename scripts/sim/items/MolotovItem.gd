@tool
class_name MolotovItem
extends Item
## Molotov: a `size_tiles` square of fire around the target for `duration_ticks`, thrown within `throw_range_tiles`.
## The fire carries this item's numbers; what fire does is in `FireSystem`.

@export var throw_range_tiles: float = 6.0
@export var size_tiles: int = 3 ## A 3x3 area (1 tile around the impact)
@export var duration_ticks: int = 8
@export var noise_radius_tiles: float = 5.0 ## The impact (stealth.md, Noise)
@export var fire_damage_per_tick: float = 8.0 ## To each enemy on a burning tile, every tick
@export var heroine_shield_mana_cost: float = 15.0 ## spend_mana when the impact reaches her
@export var heroine_burn_mana_per_tick: float = 4.0 ## spend_mana each tick she stands on a burning tile


func is_aimed_at_tile() -> bool:
	return true


## Any tile within `throw_range_tiles` that is not a wall or a pillar (a full-height prop is one), with none of
## them in the way, unless the fire would cover his own tile. It flies over low cover and needs no light: the path
## is the sight geometry (`Sight.has_line_of_sight`), in which only walls and pillars block.
func can_target(sim: CombatSim, cell: Vector2i) -> bool:
	var him: Protagonist = sim.protagonist
	if not sim.map.is_in_bounds(cell):
		return false
	if sim.map.get_tile_type(cell) in [SimGridMap.TileType.WALL, SimGridMap.TileType.PILLAR]:
		return false
	if not Grid.within(him.cell, cell, throw_range_tiles):
		return false
	if not Sight.has_line_of_sight(sim.map, him.cell, cell, sim.balance.vision.vision_tile_min_coverage):
		return false
	return not get_area(sim, cell).has(him.cell) # He will not burn himself


func can_use(sim: CombatSim, _actor: Protagonist, target_cell: Vector2i) -> bool:
	return can_target(sim, target_cell)


func use(sim: CombatSim, _actor: Protagonist, target_cell: Vector2i) -> void:
	var zone := FireSystem.Zone.new(get_area(sim, target_cell), duration_ticks)
	zone.damage_per_tick = fire_damage_per_tick
	zone.heroine_impact_mana_cost = heroine_shield_mana_cost
	zone.heroine_burn_mana_per_tick = heroine_burn_mana_per_tick
	sim.fires.ignite(zone)
	sim.noise.emit(target_cell, noise_radius_tiles)


## Her uniform shields her while she is `TIER_1` or better; at `TIER_0` the fire injures her (combat.md).
func heroine_mark(sim: CombatSim, cell: Vector2i) -> HeroineMark:
	var area: Array[Vector2i] = get_area(sim, cell)
	for her_cell in sim.heroine.get_cells():
		if area.has(her_cell):
			if sim.body.outfit_integrity_tier == HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED:
				return HeroineMark.INJURED
			return HeroineMark.SHIELDED
	return HeroineMark.NONE


## On whoever holds her, if it can land there; else the nearest tile it can, the one he faces first.
func aim_start(sim: CombatSim) -> Vector2i:
	for holder in sim.pins.holders_of(sim.heroine):
		if can_target(sim, holder.cell):
			return holder.cell
	var him: Protagonist = sim.protagonist
	var best: Vector2i = Grid.NO_CELL
	var best_key := Vector2(INF, INF)
	var reach: int = ceili(throw_range_tiles)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var cell: Vector2i = him.cell + Vector2i(dx, dy)
			if not can_target(sim, cell):
				continue
			var key := Vector2(Vector2(dx, dy).length(), -him.facing.dot(Vector2(dx, dy).normalized()))
			if key.x < best_key.x - 0.001 or (absf(key.x - best_key.x) <= 0.001 and key.y < best_key.y):
				best_key = key
				best = cell
	return best


## Walkable cells a Molotov landing on `target_cell` would set on fire.
func get_area(sim: CombatSim, target_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var half: int = size_tiles / 2
	for dy in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c: Vector2i = target_cell + Vector2i(dx, dy)
			if sim.map.is_walkable(c):
				cells.append(c)
	return cells
