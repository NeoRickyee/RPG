class_name WorldView
extends RefCounted
## What a brain reads to decide (`Unit.decide`): the map, the units and the questions every AI asks about them.
## It only answers; nothing here changes the combat. `CombatSim` owns the state and builds one view over it.

var map: SimGridMap
var balance: BalanceConfig
var body: HeroineBody
var condition: CombatCondition
var pins: PinSystem
var fights: FightSystem
var fires: FireSystem
var light: LightSystem
var protagonist: Protagonist
var heroine: Heroine
## The sim's own lists (never copies), so the view is always current.
var units: Array[Unit]
var enemies: Array[Enemy]
var _moves: EnemyMoves
## What the player sees (`PlayerSight`), for the enemies he has detected.
var player_sight: PlayerSight
var _log: CombatLog

## The last answer of `get_enemy_vision_cells` and what the enemies looked like when it was computed.
var _vision_cells: Dictionary[Vector2i, bool] = {}
var _vision_key: Array = []


func _init(sim: CombatSim) -> void:
	map = sim.map
	balance = sim.balance
	body = sim.body
	condition = sim.condition
	pins = sim.pins
	fights = sim.fights
	protagonist = sim.protagonist
	heroine = sim.heroine
	units = sim.units
	enemies = sim.enemies
	fires = sim.fires
	light = sim.light
	_moves = sim.enemy_moves
	_log = sim.log


## The tick the combat is on (0 before the first).
func tick() -> int:
	return _log.tick


# ==============================================================================
# Occupancy
# ==============================================================================

## Cells `unit` cannot path through: those of every other unit that blocks its tile (`Unit.blocks_its_tile`)
## and, unless `include_fire` is false (a unit running out of fire), every burning cell. This is the one rule for
## "what is in my way"; a caller that may pass something (he swaps with her, a chaser shoves him aside) erases
## that cell and says why.
func blockers_for(unit: Unit, include_fire: bool = true) -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	if include_fire:
		cells = get_burning_cells().duplicate()
	for other in units:
		if other != unit and other.blocks_its_tile():
			for other_cell in other.get_cells():
				cells[other_cell] = true
	return cells


## True when a unit other than `unit` that blocks its tile stands on `cell`.
func is_occupied(cell: Vector2i, unit: Unit) -> bool:
	for other in units:
		if other != unit and other.blocks_its_tile() and other.get_cells().has(cell):
			return true
	return false


## The tiles that count as `unit` for anything aimed at it: its own, and those of the unit it holds, so the
## enemy holding him is struck from any tile next to either of them. Everything that reaches a target (her
## rescue, a strike) and anything drawn toward one reads this, so a target's size is written once.
func footprint_of(unit: Unit) -> Array[Vector2i]:
	var cells: Array[Vector2i] = unit.get_cells().duplicate()
	for hold in pins.held_by(unit):
		cells.append_array(hold.held.get_cells())
	return cells


## True when `cell` shares an edge with a tile of `unit`'s footprint (`footprint_of`), so `unit` can be struck
## from there.
func is_next_to_footprint(cell: Vector2i, unit: Unit) -> bool:
	return footprint_tile_next_to(cell, unit) != Grid.NO_CELL


## The tile of `unit`'s footprint that shares an edge with `cell`: where a strike from `cell` lands, and what the
## striker faces. Its own tile first when there are several. `Grid.NO_CELL` when none does, or `cell` is in it.
func footprint_tile_next_to(cell: Vector2i, unit: Unit) -> Vector2i:
	var footprint: Array[Vector2i] = footprint_of(unit)
	if footprint.has(cell):
		return Grid.NO_CELL
	for tile in footprint:
		if Grid.is_next_to(cell, tile):
			return tile
	return Grid.NO_CELL


func get_active_enemy_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for enemy in enemies:
		if enemy.is_active():
			cells[enemy.cell] = true
	return cells


# ==============================================================================
# Fire and light
# ==============================================================================

func get_burning_cells() -> Dictionary[Vector2i, bool]:
	return fires.get_burning_cells()


func is_burning(cell: Vector2i) -> bool:
	return fires.is_burning(cell)


## True when any tile of `unit` burns.
func is_in_fire(unit: Unit) -> bool:
	for unit_cell in unit.get_cells():
		if fires.is_burning(unit_cell):
			return true
	return false


## Some light lights it (`LightSystem`).
func is_cell_lit(cell: Vector2i) -> bool:
	return light.is_lit(cell)


# ==============================================================================
# Sight
# ==============================================================================

## Union of what every watching enemy (`Enemy.is_watching`) sees, an enemy holding him all around; a fighter of hers
## and her holder add nothing. Kept until a
## watcher's eyes change or it stops watching, so asking again costs nothing. Read it, do not change it.
func get_enemy_vision_cells() -> Dictionary[Vector2i, bool]:
	var viewers: Array[Viewer] = []
	var key: Array = []
	for enemy in enemies:
		if enemy.is_watching(self):
			var eyes: Viewer = enemy.get_viewer(self)
			viewers.append(eyes)
			key.append_array(eyes.key())
	if key == _vision_key:
		return _vision_cells
	_vision_key = key
	_vision_cells = {}
	for eyes in viewers:
		for c in Sight.cells(map, eyes, balance.vision.vision_tile_min_coverage):
			_vision_cells[c] = true
	return _vision_cells


# ==============================================================================
# Who is busy with whom
# ==============================================================================

## The tiles `enemy` walks through on its next tick (starting with its own), every enemy moving as the real tick
## would move it, with him and her standing still, on the tiles `moved` gives them if any
## (`EnemyMoves.cells_reached_next_tick`).
func cells_reached_next_tick(enemy: Enemy, moved: Dictionary[Unit, Vector2i] = {}) -> Array[Vector2i]:
	return _moves.cells_reached_next_tick(enemy, moved)


## Its own next `steps` tiles toward where it is going (starting with its own), others standing still.
func planned_path(enemy: Enemy, steps: int) -> Array[Vector2i]:
	return _moves.planned_path(enemy, steps)


## Holding someone or fighting her: not free to move, look around or react to alerts.
func is_engaged(enemy: Enemy) -> bool:
	return pins.is_holding(enemy) or fights.has(enemy)


# ==============================================================================
# The heroine's situation
# ==============================================================================

## Free and standing (not pinned, not collapsed).
func heroine_can_act() -> bool:
	return not pins.is_held(heroine) and not condition.is_down


## Everyone fighting her, in the sim's enemy order.
func get_fighting_enemies() -> Array[Enemy]:
	return fights.get_fighters()


func is_heroine_fighting() -> bool:
	return not get_fighting_enemies().is_empty()


## Pinned or fighting: she cannot move with the protagonist.
func is_heroine_anchored() -> bool:
	return pins.is_held(heroine) or is_heroine_fighting()
