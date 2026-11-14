class_name WorldView
extends RefCounted
## What a brain reads to decide (`Unit.decide`): the map, the units and the questions every AI asks about them.
## It only answers; nothing here changes the combat. `CombatSim` owns the state and builds one view over it.

var map: SimGridMap
var balance: BalanceConfig
var body: HeroineBody
var pins: PinSystem
var fights: FightSystem
var fires: FireSystem
var protagonist: Protagonist
var heroine: Heroine
## The sim's own list (never a copy), so the view is always current.
var enemies: Array[Enemy]

## The last answer of `get_enemy_vision_cells` and what the enemies looked like when it was computed.
var _vision_cells: Dictionary[Vector2i, bool] = {}
var _vision_key: Array = []


func _init(sim: CombatSim) -> void:
	map = sim.map
	balance = sim.balance
	body = sim.body
	pins = sim.pins
	fights = sim.fights
	protagonist = sim.protagonist
	heroine = sim.heroine
	enemies = sim.enemies
	fires = sim.fires


# ==============================================================================
# Occupancy
# ==============================================================================

## Cells `unit` cannot path through: every other standing unit and, unless `include_fire` is false (a unit
## running out of fire), every burning cell. This is the one rule for "what is in my way"; a caller that may
## pass something (he swaps with her, a chaser shoves him aside) erases that cell and says why.
func blockers_for(unit: Unit, include_fire: bool = true) -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	if include_fire:
		cells = get_burning_cells().duplicate()
	if unit != protagonist:
		cells[protagonist.cell] = true
	if unit != heroine:
		cells[heroine.cell] = true
	for enemy in enemies:
		if enemy != unit and enemy.is_active():
			cells[enemy.cell] = true
	return cells


## True when a standing unit other than `unit` is on `cell`.
func is_occupied(cell: Vector2i, unit: Unit) -> bool:
	if (unit != protagonist and protagonist.cell == cell) or (unit != heroine and heroine.cell == cell):
		return true
	for enemy in enemies:
		if enemy != unit and enemy.is_active() and enemy.cell == cell:
			return true
	return false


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


## Lit by a wall camera or by fire.
func is_cell_lit(cell: Vector2i) -> bool:
	return map.is_cell_camera_lit(cell) or is_burning(cell)


# ==============================================================================
# Sight
# ==============================================================================

## Union of the vision cones of every active enemy that is not holding someone. Kept until a watcher moves,
## turns or stops watching, so asking again costs nothing. Read it, do not change it.
func get_enemy_vision_cells() -> Dictionary[Vector2i, bool]:
	var watchers: Array[Enemy] = []
	var key: Array = []
	for enemy in enemies:
		if enemy.is_active() and not pins.is_pinner(enemy):
			watchers.append(enemy)
			key.append_array([enemy, enemy.cell, enemy.facing])
	if key == _vision_key:
		return _vision_cells
	_vision_key = key
	_vision_cells = {}
	for enemy in watchers:
		for c in map.compute_cone_cells(enemy.cell, enemy.facing, enemy.type.vision_tiles, balance.vision_cone_angle_deg, false):
			_vision_cells[c] = true
	return _vision_cells


## True when `cell` is inside her vision cone (with line of sight).
func heroine_sees(cell: Vector2i) -> bool:
	return map.is_cell_in_vision_cone(
		heroine.cell, heroine.facing, cell, heroine.get_vision_range(balance), balance.vision_cone_angle_deg, heroine.is_crouching, false
	)


# ==============================================================================
# Who is busy with whom
# ==============================================================================

## Holding someone or fighting her: not free to move, look around or react to alerts.
func is_engaged(enemy: Enemy) -> bool:
	return pins.is_pinner(enemy) or fights.has(enemy)


# ==============================================================================
# The heroine's situation
# ==============================================================================

## Free and standing (not pinned, not collapsed).
func heroine_can_act() -> bool:
	return not pins.is_heroine_pinned() and not body.is_heroine_collapsed()


## Everyone fighting her, in the sim's enemy order.
func get_fighting_enemies() -> Array[Enemy]:
	var result: Array[Enemy] = []
	for enemy in enemies:
		if fights.has(enemy):
			result.append(enemy)
	return result


func is_heroine_fighting() -> bool:
	return not get_fighting_enemies().is_empty()


## Pinned or fighting: she cannot move with the protagonist.
func is_heroine_anchored() -> bool:
	return pins.is_heroine_pinned() or is_heroine_fighting()
