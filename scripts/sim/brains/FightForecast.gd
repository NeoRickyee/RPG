class_name FightForecast
extends RefCounted
## Her judgement of a fight (heroine.md, In a fight): the fight rolled forward tick by tick with the real combat
## numbers (`FightSystem.strike_damage` and `hit_cost`, `HeroineBody.mana_after_spend`), from a tile and a facing. It
## counts the enemies in her record (`Heroine.known_enemies`) that are after her or inside the noise of the fight
## (`enemy_attack_noise_radius_tiles`), each joining on the tick it can arrive. One arrives on the free tile next to
## her it reaches first, or on her back tile when its kind goes for it (`EnemyType.paths_to_her_back`); a kind a fight
## does not hold in place (`fight_holds_in_place`) walks round to her back a tick later. One she has only heard has the
## default enemy numbers times `unknown_enemy_caution_multiplier` and the fastest chase speed. Each tick she strikes
## the first of them, which turns her to it, then each of them hits her. It changes nothing, and it is run again each
## tick with what she knows then.

## How it ends, worst first, so a higher value ends better.
enum Result {
	BACK = 0, ## One of them reaches her back tile: it pins her
	RESERVE = 1, ## Her `mana_current` falls below `fight_mana_reserve`
	ALL_DOWN = 2, ## Every one of them is down
}

## The numbers an enemy she has only heard is taken to have, before the caution multiplier.
static var _unknown_kind: EnemyType = EnemyType.new()

var result: Result = Result.ALL_DOWN
## Ticks until it ends (0: on the first exchange, or with nobody to fight).
var ticks: int = 0
## Her `mana_current` when it ends.
var mana_left: float = 0.0
## The enemies it counted, and how many of them can reach a tile next to her at all.
var opponents: Array[KnownEnemy] = []
var reachers: int = 0
## One of them can reach her back tile.
var back_reachable: bool = false


## One enemy of the fight, on paper.
class Opponent:
	var id: String
	var hp: float
	var attack_mana_cost: float
	var tiles_per_tick: float
	var to_back: bool
	var holds_in_place: bool
	var steps: DistanceMap
	## Tick it arrives next to her, or -1 when it cannot.
	var arrives: int = -1
	var tile: Vector2i = Grid.NO_CELL
	var joined_on: int = -1


## Rolls the fight from `tile` facing `facing`. `maps` keeps one distance map per enemy across calls (her candidate
## tiles share them); pass the same dictionary for every tile of one decision.
func _init(world: WorldView, tile: Vector2i, facing: Vector2, maps: Dictionary = {}) -> void:
	var balance: BalanceConfig = world.balance
	var body: HeroineBody = world.body
	var neighbours: Array[Vector2i] = _free_tiles_next_to(world, tile)
	var back: Vector2i = tile - Vector2i(Unit.snap_cardinal(facing))
	var paper: Array[Opponent] = []
	for known in world.heroine.known_enemies():
		if not known.after_her and not Grid.within(known.last_cell, tile, balance.noise.enemy_attack_noise_radius_tiles):
			continue
		opponents.append(known)
		var foe := _opponent(world, known, maps)
		var best: int = DistanceMap.UNREACHABLE
		for cell in neighbours:
			best = mini(best, foe.steps.steps_from(cell))
		if best != DistanceMap.UNREACHABLE:
			reachers += 1
			foe.arrives = int(ceilf(float(best) / foe.tiles_per_tick))
			paper.append(foe)
		if neighbours.has(back) and foe.steps.steps_from(back) != DistanceMap.UNREACHABLE:
			back_reachable = true
	paper.sort_custom(func(a: Opponent, b: Opponent) -> bool: return a.arrives < b.arrives or (a.arrives == b.arrives and a.id < b.id))
	_roll(world, tile, facing, neighbours, paper, body.mana_total, body.mana_current, body.instability_gauge)


## True when this ends better than `other`: a better result; with every enemy down, more mana left; otherwise later.
func is_better_than(other: FightForecast) -> bool:
	if result != other.result:
		return result > other.result
	if result == Result.ALL_DOWN:
		return mana_left > other.mana_left + 0.001
	return ticks > other.ticks


func _roll(
	world: WorldView,
	tile: Vector2i,
	facing: Vector2,
	neighbours: Array[Vector2i],
	paper: Array[Opponent],
	total: float,
	current: float,
	instability: float
) -> void:
	var balance: BalanceConfig = world.balance
	var body: HeroineBody = world.body
	var ahead := Vector2i(Unit.snap_cardinal(facing))
	var strike: float = balance.fights.heroine_attack_damage * balance.fights.alerted_damage_multiplier * world.condition.damage_multiplier()
	var fighters: Array[Opponent] = []
	var waiting: Array[Opponent] = paper.duplicate()
	mana_left = current
	for t in range(balance.judgement.fight_forecast_max_ticks):
		ticks = t
		for foe in waiting.duplicate():
			if foe.arrives > t:
				break
			var taken: Array[Vector2i] = []
			for other in fighters:
				taken.append(other.tile)
			foe.tile = _arrival_tile(foe, tile - ahead, neighbours, taken)
			if foe.tile != Grid.NO_CELL:
				foe.joined_on = t
				fighters.append(foe)
				waiting.erase(foe)
		for foe in fighters:
			if not foe.holds_in_place and foe.joined_on < t and neighbours.has(tile - ahead):
				foe.tile = tile - ahead # It walks round to her back
		if fighters.is_empty():
			if waiting.is_empty():
				result = Result.ALL_DOWN
				return
			continue
		if _someone_on(tile - ahead, fighters):
			result = Result.BACK
			return
		# She strikes the first of them and turns to it; then each hits her.
		var struck: Opponent = fighters[0]
		ahead = struck.tile - tile
		struck.hp -= strike
		var spend: Array[float] = [balance.fights.heroine_attack_mana_cost]
		for foe in fighters:
			if foe.hp > 0.0:
				var front: bool = foe.tile == tile + ahead
				spend.append(foe.attack_mana_cost * (balance.fights.frontal_hit_mana_multiplier if front else 1.0))
		for amount in spend:
			if amount <= 0.0:
				continue
			var after: Vector2 = body.mana_after_spend(total, current, instability, amount)
			total = after.x
			current = after.y
			instability = 100.0 * (1.0 - current / total) if total > 0.0 else 100.0
		mana_left = current
		if current < balance.judgement.fight_mana_reserve:
			result = Result.RESERVE
			return
		if struck.hp <= 0.0:
			fighters.erase(struck)
		if _someone_on(tile - ahead, fighters):
			result = Result.BACK
			return
		if fighters.is_empty() and waiting.is_empty():
			result = Result.ALL_DOWN
			return
	result = Result.RESERVE # It drags on past what she looks ahead: it does not end well


## What she takes `known` to be: its own numbers if she has seen it, the cautious default if she has only heard it.
func _opponent(world: WorldView, known: KnownEnemy, maps: Dictionary) -> Opponent:
	var foe := Opponent.new()
	foe.id = String(known.enemy.id)
	var kind: EnemyType = known.type
	if kind == null:
		var caution: float = world.balance.judgement.unknown_enemy_caution_multiplier
		foe.hp = _unknown_kind.max_hp * caution
		foe.attack_mana_cost = _unknown_kind.attack_mana_cost * caution
		foe.tiles_per_tick = float(world.balance.pace.base_tick_energy_threshold) / float(EnemyType.ChaseSpeed.TWO_TILES)
		foe.to_back = _unknown_kind.paths_to_her_back
		foe.holds_in_place = _unknown_kind.fight_holds_in_place
	else:
		foe.hp = known.enemy.hp
		foe.attack_mana_cost = kind.attack_mana_cost
		foe.tiles_per_tick = float(world.balance.pace.base_tick_energy_threshold) / float(kind.chase_speed)
		foe.to_back = kind.paths_to_her_back
		foe.holds_in_place = kind.fight_holds_in_place
	var key: Array = [known.enemy, known.last_cell]
	if not maps.has(key):
		maps[key] = DistanceMap.new(world.map, [known.last_cell] as Array[Vector2i], {})
	foe.steps = maps[key]
	return foe


## Where `foe` stands when it arrives: her back tile for a kind that goes for it, else the free tile next to her it
## reaches first (her front and sides before her back on a tie). `Grid.NO_CELL` while every one is taken.
static func _arrival_tile(foe: Opponent, back: Vector2i, neighbours: Array[Vector2i], taken: Array[Vector2i]) -> Vector2i:
	if foe.to_back and neighbours.has(back) and not taken.has(back):
		return back
	var best: Vector2i = Grid.NO_CELL
	var best_steps: int = DistanceMap.UNREACHABLE
	for cell in neighbours:
		if taken.has(cell):
			continue
		var steps: int = foe.steps.steps_from(cell)
		if steps < best_steps or (steps == best_steps and best == back):
			best = cell
			best_steps = steps
	return best


static func _someone_on(cell: Vector2i, fighters: Array[Opponent]) -> bool:
	for foe in fighters:
		if foe.tile == cell:
			return true
	return false


## The floor tiles next to `tile` an enemy could stand on: walkable, reachable from `tile`, and no unit other than
## her and the enemies on them.
static func _free_tiles_next_to(world: WorldView, tile: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for d: Vector2i in Grid.CARDINALS:
		var cell: Vector2i = tile + d
		if not world.map.can_move_between(cell, tile):
			continue
		if world.protagonist.blocks_its_tile() and world.protagonist.get_cells().has(cell):
			continue
		cells.append(cell)
	return cells
