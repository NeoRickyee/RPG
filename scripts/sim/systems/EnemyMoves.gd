class_name EnemyMoves
extends RefCounted
## The enemies' part of a tick (`CombatSim` step 3), in rounds: round 1 is every enemy's first action, round 2 the
## second action of those that have one. In a round every enemy looks first (stealth.md, Tracking), then each
## decides from the positions at the start of the round, and the walkers' steps (`WalkAction`) are resolved
## together: closest to its goal first, then by id, each takes its best step that is free at that moment
## (`DistanceMap`), and nobody swaps places. Whoever is left tries once more with the units now in its way as
## walls, so it takes another route if there is one, and otherwise waits with its action spent. No outcome depends
## on the order of the enemy list.
##
## The same rounds run on paper for the chase preview (`cells_reached_next_tick`) and an enemy's own plan
## (`planned_path`); those change nothing.

## The combat it belongs to, held weakly (the combat owns this object).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef
## The maps built this round, by goals and walls, so enemies after the same goal share one.
var _maps: Dictionary[String, DistanceMap] = {}


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


# ==============================================================================
# The enemy pass
# ==============================================================================

## Every enemy's turn for this tick, each granted `grant` energy. Returns the enemies that started it in fire (they
## spend the tick getting out and grab nobody).
func run(grant: int) -> Array[Enemy]:
	var world: WorldView = sim.world
	var in_fire: Array[Enemy] = []
	for enemy in sim.enemies:
		if world.is_in_fire(enemy):
			in_fire.append(enemy)
	# A look before its turn may put an investigator on `!`, which sets its pace for the tick.
	for enemy in sim.enemies:
		var spotted: Unit = enemy.look_before_turn(world)
		if spotted != null:
			sim.detection.broadcast_alert(enemy, spotted, spotted.cell)
	var costs: Dictionary[Enemy, int] = {}
	for enemy in sim.enemies:
		if enemy.energy.grant(grant):
			costs[enemy] = maxi(1, enemy.get_action_energy_cost(world))
	var looked: Dictionary[Enemy, bool] = {}
	var moved: Dictionary[Enemy, bool] = {}
	var blocked: Dictionary[Enemy, bool] = {}
	while true:
		var acting: Array[Enemy] = []
		for enemy: Enemy in costs:
			if enemy.energy.try_spend(costs[enemy]):
				acting.append(enemy)
		if acting.is_empty():
			break
		acting = _look(acting, costs, looked)
		var walkers: Dictionary[Enemy, WalkAction] = {}
		for enemy in acting:
			var action: Action = sim.decide_for(enemy)
			if action is WalkAction:
				walkers[enemy] = action as WalkAction
			elif action != null:
				action.apply(sim, enemy)
				if action.ends_turn:
					enemy.energy.clear()
		_resolve(walkers, moved, blocked)
	for enemy: Enemy in costs:
		enemy.note_blocked(world, blocked.has(enemy) and not moved.has(enemy))
	return in_fire


## A round with one walker: an action applied on its own.
func walk_alone(enemy: Enemy, walk: WalkAction) -> void:
	var walkers: Dictionary[Enemy, WalkAction] = {enemy: walk}
	_resolve(walkers, {}, {})


## The looks before this round's actions (`Enemy.look_mid_turn`). One that newly raises `!` alerts its allies; one
## whose look stops its turn drops out. Returns those still acting.
func _look(acting: Array[Enemy], costs: Dictionary[Enemy, int], looked: Dictionary[Enemy, bool]) -> Array[Enemy]:
	var world: WorldView = sim.world
	var still: Array[Enemy] = []
	for enemy in acting:
		var steps_left: int = 1 + enemy.energy.value / costs[enemy]
		var was_alerted: bool = enemy.is_alerted()
		var stops: bool = enemy.look_mid_turn(world, steps_left, not looked.has(enemy))
		looked[enemy] = true
		if not was_alerted and enemy.is_alerted():
			var target: Unit = enemy.select_chase_target(world)
			if target != null:
				sim.detection.broadcast_alert(enemy, target, enemy.last_seen_cell(target))
		if stops:
			enemy.energy.clear()
		else:
			still.append(enemy)
	return still


## Moves this round's walkers for real (see the class comment).
func _resolve(walkers: Dictionary[Enemy, WalkAction], moved: Dictionary, blocked: Dictionary) -> void:
	_maps.clear()
	var place: Dictionary[Unit, Vector2i] = {}
	for enemy: Enemy in walkers:
		if walkers[enemy].out_of_fire:
			sim.fights.leave(enemy)
	var left: Array[Enemy] = []
	for enemy in _in_order(walkers, place):
		var choices: Array[Vector2i] = _choices(enemy, walkers[enemy], walkers, place, false)
		if choices.is_empty():
			_idle(enemy) # Already where it is going, or no way there
		elif _step(enemy, choices):
			moved[enemy] = true
		else:
			left.append(enemy)
	for enemy in left:
		var around: Array[Vector2i] = _choices(enemy, walkers[enemy], walkers, place, true)
		if not around.is_empty() and _step(enemy, around):
			moved[enemy] = true
		else:
			blocked[enemy] = true
			_idle(enemy)


## Its first choice that is free now. A chaser of her stepping onto him shoves him aside (`CombatSim.move_unit`).
func _step(enemy: Enemy, choices: Array[Vector2i]) -> bool:
	for to_cell in choices:
		if sim.move_unit(enemy, to_cell):
			return true
	return false


## What it does when it does not step: a free turn, when it has one (`Enemy.idle_action`).
func _idle(enemy: Enemy) -> void:
	var action: Action = enemy.idle_action(sim.world)
	if action != null and action.can_apply(sim, enemy):
		action.apply(sim, enemy)


# ==============================================================================
# Choosing a step
# ==============================================================================

## The walkers closest to their goal first, then by id.
func _in_order(walkers: Dictionary[Enemy, WalkAction], place: Dictionary[Unit, Vector2i]) -> Array[Enemy]:
	var distance: Dictionary[Enemy, int] = {}
	for enemy: Enemy in walkers:
		distance[enemy] = _map(enemy, walkers[enemy], walkers, place, false).steps_from(_at(enemy, place))
	var order: Array[Enemy] = []
	order.assign(walkers.keys())
	order.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		if distance[a] != distance[b]:
			return distance[a] < distance[b]
		return String(a.id) < String(b.id)
	)
	return order


## Its steps that bring it one closer, best first: of equal steps, those after which `watch_cell` is in its cone.
## With `around_blockers`, every unit standing in its way now is a wall (a head-on block: another route).
func _choices(
	enemy: Enemy, walk: WalkAction, walkers: Dictionary, place: Dictionary[Unit, Vector2i], around_blockers: bool
) -> Array[Vector2i]:
	var map: DistanceMap = _map(enemy, walk, walkers, place, around_blockers)
	var from_cell: Vector2i = _at(enemy, place)
	var here: int = map.steps_from(from_cell)
	if here == 0 or here >= DistanceMap.UNREACHABLE:
		return []
	var keeps: Array[Vector2i] = []
	var others: Array[Vector2i] = []
	for d: Vector2i in Grid.CARDINALS:
		var to_cell: Vector2i = from_cell + d
		if map.steps_from(to_cell) != here - 1 or not sim.map.can_move_between(from_cell, to_cell):
			continue
		if walk.watch_cell != Grid.NO_CELL and _sees_after(enemy, from_cell, to_cell, walk.watch_cell):
			keeps.append(to_cell)
		else:
			others.append(to_cell)
	return keeps + others


func _sees_after(enemy: Enemy, from_cell: Vector2i, to_cell: Vector2i, cell: Vector2i) -> bool:
	return Sight.sees(sim.map, enemy.get_viewer(sim.world).at(to_cell, Vector2(to_cell - from_cell)), cell, sim.balance.vision.vision_tile_min_coverage)


## Its distance map this round. Walls: fire (unless it is running out of it) and every unit that is not walking
## this round, except him for a chaser of her; with `around_blockers`, every unit at all.
func _map(
	enemy: Enemy, walk: WalkAction, walkers: Dictionary, place: Dictionary[Unit, Vector2i], around_blockers: bool
) -> DistanceMap:
	var world: WorldView = sim.world
	var walls: Dictionary[Vector2i, bool] = {}
	if not walk.out_of_fire:
		walls = world.get_burning_cells().duplicate()
	var stander_on_target: Unit = null
	for unit in world.units:
		if unit == enemy or not unit.blocks_its_tile():
			continue
		if walk.passes_him and unit == world.protagonist:
			continue
		var cells: Array[Vector2i] = _cells(unit, place)
		var walking: bool = unit is Enemy and walkers.has(unit)
		if not walking and cells.has(walk.target):
			stander_on_target = unit
		if around_blockers or not walking:
			for cell in cells:
				walls[cell] = true
	var goals: Array[Vector2i] = _goals(enemy, walk, stander_on_target, place)
	var keys: Array = walls.keys()
	keys.sort()
	var key: String = var_to_str([goals, keys])
	if not _maps.has(key):
		_maps[key] = DistanceMap.new(sim.map, goals, walls)
	return _maps[key]


## Where it wants to be: every tile that does not burn, out of fire; next to the unit standing on its target, when
## one does; otherwise its target.
func _goals(enemy: Enemy, walk: WalkAction, stander: Unit, place: Dictionary[Unit, Vector2i]) -> Array[Vector2i]:
	var goals: Array[Vector2i] = []
	if walk.out_of_fire:
		var burning: Dictionary[Vector2i, bool] = sim.world.get_burning_cells()
		for cell in sim.map.get_all_cells():
			if sim.map.is_walkable(cell) and not burning.has(cell):
				goals.append(cell)
		return goals
	if stander == null:
		return [walk.target] as Array[Vector2i]
	var cells: Array[Vector2i] = _cells(stander, place)
	for cell in cells:
		for d: Vector2i in Grid.CARDINALS:
			var side: Vector2i = cell + d
			if not cells.has(side) and not goals.has(side):
				goals.append(side)
	goals.sort()
	return goals


func _at(unit: Unit, place: Dictionary[Unit, Vector2i]) -> Vector2i:
	return place.get(unit, unit.cell)


## The tiles `unit` covers, standing on `place[unit]` when the plan has moved it.
func _cells(unit: Unit, place: Dictionary[Unit, Vector2i]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = unit.get_cells()
	if not place.has(unit):
		return cells
	var shift: Vector2i = place[unit] - unit.cell
	var moved_cells: Array[Vector2i] = []
	for cell in cells:
		moved_cells.append(cell + shift)
	return moved_cells


# ==============================================================================
# On paper
# ==============================================================================

## The tiles `enemy` walks through on its next tick, starting with its own: the same rounds as `run`, every enemy
## keeping the goal it has now, with him and her standing still and no looks. `moved` puts units on other tiles first
## (her planned step), so the enemies walk around them there. Changes nothing.
func cells_reached_next_tick(enemy: Enemy, moved: Dictionary[Unit, Vector2i] = {}) -> Array[Vector2i]:
	var world: WorldView = sim.world
	var grant: int = sim.balance.pace.base_tick_energy_threshold
	var walks: Dictionary[Enemy, WalkAction] = {}
	var actions: Dictionary[Enemy, int] = {}
	for other in sim.enemies:
		var action: Action = other.decide(world)
		if action is WalkAction:
			walks[other] = action as WalkAction
			actions[other] = other.energy.actions_after_grant(grant, other.get_action_energy_cost(world))
	var place: Dictionary[Unit, Vector2i] = moved.duplicate()
	var path: Array[Vector2i] = [enemy.cell]
	var round_index: int = 0
	while true:
		var walkers: Dictionary[Enemy, WalkAction] = {}
		for other: Enemy in walks:
			if actions[other] > round_index:
				walkers[other] = walks[other]
		if walkers.is_empty():
			break
		_resolve_on_paper(walkers, place)
		if walkers.has(enemy) and _at(enemy, place) != path[path.size() - 1]:
			path.append(_at(enemy, place))
		round_index += 1
	return path


## Its own next `steps` tiles toward where it is going (starting with its own), every other unit standing still.
## What its intent arrow shows, and what a chaser asks of the rest of its turn. Changes nothing.
func planned_path(enemy: Enemy, steps: int) -> Array[Vector2i]:
	var action: Action = enemy.decide(sim.world)
	var path: Array[Vector2i] = [enemy.cell]
	if not action is WalkAction:
		return path
	var walkers: Dictionary[Enemy, WalkAction] = {enemy: action as WalkAction}
	var place: Dictionary[Unit, Vector2i] = {}
	for _i in range(steps):
		_resolve_on_paper(walkers, place)
		var at: Vector2i = _at(enemy, place)
		if at == path[path.size() - 1]:
			break
		path.append(at)
	return path


## `_resolve` without moving anyone: the plan's positions are in `place`.
func _resolve_on_paper(walkers: Dictionary[Enemy, WalkAction], place: Dictionary[Unit, Vector2i]) -> void:
	_maps.clear()
	var left: Array[Enemy] = []
	for enemy in _in_order(walkers, place):
		var choices: Array[Vector2i] = _choices(enemy, walkers[enemy], walkers, place, false)
		if not choices.is_empty() and not _step_on_paper(enemy, walkers[enemy], choices, place):
			left.append(enemy)
	for enemy in left:
		_step_on_paper(enemy, walkers[enemy], _choices(enemy, walkers[enemy], walkers, place, true), place)


func _step_on_paper(enemy: Enemy, walk: WalkAction, choices: Array[Vector2i], place: Dictionary[Unit, Vector2i]) -> bool:
	for to_cell in choices:
		if not _is_taken_on_paper(enemy, walk, to_cell, place):
			place[enemy] = to_cell
			return true
	return false


## Another unit that blocks its tile is on `cell` in the plan; he is not in the way of a chaser of her.
func _is_taken_on_paper(enemy: Enemy, walk: WalkAction, cell: Vector2i, place: Dictionary[Unit, Vector2i]) -> bool:
	for unit in sim.units:
		if unit == enemy or not unit.blocks_its_tile() or (walk.passes_him and unit == sim.protagonist):
			continue
		if _cells(unit, place).has(cell):
			return true
	return false
