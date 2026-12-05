class_name TacticalReadout
extends RefCounted
## What the player knows of a combat at one moment, worked out once (`build`) and read by every view: the room
## overlay, the pawns, the wall cutaway and the HUD. It follows the same rule as `PlayerSight`: nothing out of his
## sight is in it, except what the design shows without a direction (her scent ring pulling, fire, armed traps).
## Positions are cells and tile units; the views turn them into pixels and colours.

## How the `[F]` key looks.
enum DashKey {
	DARK, ## She is held or down: `[F]` does nothing
	DIM, ## The Dash is cooling down and no enemy stands where `[F]` could strike
	BRIGHT, ## `[F]` would act
}

## How many steps ahead the path of an enemy in light is shown.
const ENEMY_PATH_STEPS: int = 3


## The sight of an enemy he sees that is looking for someone: its cone (or circle), in tile units.
class EnemySight:
	var enemy: Enemy
	var shape: PackedVector2Array
	var state: Enemy.State


## Every unit he sees, him included, and her too while `heroine_debug` is on. Their pawns are drawn.
var shown: Dictionary[Unit, bool] = {}
## The tiles of everyone the player knows about: he, and every shown unit that is still active.
var known_cells: Array[Vector2i] = []
var protagonist_cell: Vector2i = Grid.NO_CELL
var enemy_sights: Array[EnemySight] = []
## Tiles inside an enemy sight.
var watched_cells: Dictionary[Vector2i, bool] = {}
## The next steps of each enemy standing in light, each path starting on the enemy's cell.
var enemy_paths: Array[Array] = []
## Her next-tick path, starting on her cell; empty while she is not shown.
var heroine_steps: Array[Vector2i] = []
## The sides of his tile that low cover hides him from.
var covered_sides: Array[Vector2i] = []
## Her cell, while she is shown.
var heroine_cell: Vector2i = Grid.NO_CELL
## Her scent ring while she is shown: its radius in tiles (0.0 for none) and the walkable tiles inside it.
var scent_radius: float = 0.0
var scent_cells: Array[Vector2i] = []
## Someone, seen or not, is drifting toward her on her scent. It has no direction, so it gives nobody away.
var scent_pulling: bool = false
var burning_cells: Array[Vector2i] = []
var armed_trap_cells: Array[Vector2i] = []
## Where `[F]` strikes, and the other enemies `[Tab]` could aim it at.
var dash_target: Enemy = null
var dash_others: Array[Enemy] = []
var dash_key: DashKey = DashKey.DARK
## Share of the Dash cooldown still to run (0..1).
var dash_cooldown_left: float = 0.0
## The item he is aiming at a tile (`CombatInput`'s aim mode), if any: the tile, what it would cover, whether it can
## land there, and what it would do to her tile. The mark is `NONE` while she is not shown, so the aim never gives
## her away.
var aim_cell: Vector2i = Grid.NO_CELL
var aim_area: Array[Vector2i] = []
var aim_valid: bool = false
var aim_heroine_mark: Item.HeroineMark = Item.HeroineMark.NONE
## Test mode for tuning her AI: she is shown through the fog and her own sight is filled in.
var heroine_debug: bool = false
var heroine_sight_shape := PackedVector2Array()
var heroine_seen_cells: Array[Vector2i] = []


## What the player knows of `sim` now, with `aim_item` aimed at `p_aim_cell` if he is aiming one. `heroine_debug`
## shows her through the fog with her sight (`F2`).
static func build(sim: CombatSim, p_heroine_debug: bool = false, aim_item: Item = null, p_aim_cell: Vector2i = Grid.NO_CELL) -> TacticalReadout:
	var r := TacticalReadout.new()
	r.heroine_debug = p_heroine_debug
	r._read_units(sim)
	r._read_enemies(sim)
	r._read_heroine(sim)
	r._read_dash(sim)
	if aim_item != null:
		r._read_aim(sim, aim_item, p_aim_cell)
	for side: Vector2i in Grid.CARDINALS:
		if sim.map.is_low_cover(sim.protagonist.cell + side):
			r.covered_sides.append(side)
	r.burning_cells.assign(sim.world.get_burning_cells().keys())
	for trap in sim.traps.room_traps:
		if trap.armed:
			r.armed_trap_cells.append(trap.cell)
	return r


func is_shown(unit: Unit) -> bool:
	return shown.has(unit)


## Every cell of an intent path that is drawn (hers while she is shown, the lit enemies'), for the wall cutaway.
func intent_waypoints() -> Array[Vector2i]:
	var cells: Array[Vector2i] = heroine_steps.duplicate()
	for path: Array[Vector2i] in enemy_paths:
		cells.append_array(path)
	return cells


func _read_units(sim: CombatSim) -> void:
	for unit in sim.units:
		var seen: bool = unit == sim.protagonist or sim.player_sight.sees(unit)
		if unit == sim.heroine and heroine_debug:
			seen = true
		if not seen:
			continue
		shown[unit] = true
		if unit is Enemy and not (unit as Enemy).is_active():
			continue
		for cell in unit.get_cells():
			if not known_cells.has(cell):
				known_cells.append(cell)
	protagonist_cell = sim.protagonist.cell


func _read_enemies(sim: CombatSim) -> void:
	var min_coverage: float = sim.balance.vision.vision_tile_min_coverage
	for enemy in sim.enemies:
		if not enemy.is_active():
			continue
		scent_pulling = scent_pulling or enemy.state == Enemy.State.SCENT_DRIFT
		if shown.has(enemy) and enemy.is_watching(sim.world):
			var eyes: Viewer = enemy.get_viewer(sim.world)
			var sight := EnemySight.new()
			sight.enemy = enemy
			sight.shape = Sight.shape(sim.map, eyes)
			sight.state = enemy.state
			enemy_sights.append(sight)
			for cell in Sight.cells(sim.map, eyes, min_coverage):
				watched_cells[cell] = true
		if sim.world.is_cell_lit(enemy.cell):
			var path: Array[Vector2i] = enemy.get_intent_preview_cells(sim.world, ENEMY_PATH_STEPS)
			if path.size() >= 2:
				enemy_paths.append(path)


func _read_heroine(sim: CombatSim) -> void:
	var heroine: Heroine = sim.heroine
	if heroine_debug:
		var her_eyes: Viewer = heroine.get_viewer(sim.world)
		heroine_sight_shape = Sight.shape(sim.map, her_eyes)
		heroine_seen_cells = Sight.cells(sim.map, her_eyes, sim.balance.vision.vision_tile_min_coverage)
	if not shown.has(heroine):
		return
	heroine_cell = heroine.cell
	heroine_steps = sim.companion.get_preview_cells(sim.world)
	if sim.condition.scent_radius() > 0.05:
		scent_radius = sim.condition.scent_radius()
		scent_cells = sim.map.compute_radius_cells(heroine.cell, scent_radius)


func _read_aim(sim: CombatSim, item: Item, cell: Vector2i) -> void:
	aim_cell = cell
	aim_area = item.get_area(sim, cell)
	aim_valid = item.can_target(sim, cell)
	if shown.has(sim.heroine):
		aim_heroine_mark = item.heroine_mark(sim, cell)


func _read_dash(sim: CombatSim) -> void:
	dash_target = sim.get_dash_target()
	for other in sim.dash_targets():
		if other != dash_target:
			dash_others.append(other)
	if not sim.world.heroine_can_act():
		dash_key = DashKey.DARK
	elif DashAction.is_ready(sim.world) or dash_target != null:
		dash_key = DashKey.BRIGHT
	else:
		dash_key = DashKey.DIM
	var total: int = maxi(sim.balance.heroine.heroine_dash_cooldown_ticks, 1)
	dash_cooldown_left = clampf(float(sim.condition.dash_cooldown) / float(total), 0.0, 1.0)
