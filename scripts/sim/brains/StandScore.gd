class_name StandScore
extends RefCounted
## How good a tile and a facing are for her to stand on (heroine.md, In a fight and Escape dash), higher is better:
## how the fight forecast from there ends (`FightForecast`), then how many enemies she knows can reach a tile next to
## her there, whether one of them can step onto her back tile, and whether the enemy she fights stands on her front
## tile (`Unit.side_of`). The weights are in `BalanceConfig`. Every Dash she chooses herself picks by it.

var tile: Vector2i
var facing: Vector2
var forecast: FightForecast
var value: float


## Scores `p_tile` facing `p_facing`. `maps` is shared by every candidate of one decision (`FightForecast`).
func _init(world: WorldView, p_tile: Vector2i, p_facing: Vector2, maps: Dictionary = {}) -> void:
	tile = p_tile
	facing = p_facing
	forecast = FightForecast.new(world, tile, facing, maps)
	var balance: BalanceConfig = world.balance
	value = float(forecast.result) * balance.judgement.stand_score_outcome_weight
	value += forecast.mana_left if forecast.result == FightForecast.Result.ALL_DOWN else float(forecast.ticks)
	value += balance.judgement.stand_score_per_reacher * float(forecast.reachers)
	if forecast.back_reachable:
		value += balance.judgement.stand_score_back_reachable
	var fighters: Array[Enemy] = world.get_fighting_enemies()
	if not fighters.is_empty() and fighters[0].cell == tile + Vector2i(Unit.snap_cardinal(facing)):
		value += balance.judgement.stand_score_fought_in_front


## The best of the four facings on `p_tile`.
static func best_on(world: WorldView, p_tile: Vector2i, maps: Dictionary) -> StandScore:
	var best: StandScore = null
	for d: Vector2i in Grid.CARDINALS:
		var score := StandScore.new(world, p_tile, Vector2(d), maps)
		if best == null or score.value > best.value:
			best = score
	return best


## The best tile and facing a Dash can land her on from where she stands (as `DashAction.can_land_on`), or null.
static func best_landing(world: WorldView, maps: Dictionary) -> StandScore:
	var her: Vector2i = world.heroine.cell
	var r: int = int(ceilf(world.balance.heroine.heroine_dash_range_tiles))
	var blocked: Dictionary[Vector2i, bool] = world.blockers_for(world.heroine)
	var best: StandScore = null
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cell: Vector2i = her + Vector2i(dx, dy)
			if cell == her or blocked.has(cell) or not world.map.is_walkable(cell) or not DashAction.reaches(world, her, cell):
				continue
			var score: StandScore = best_on(world, cell, maps)
			if best == null or score.value > best.value:
				best = score
	return best
