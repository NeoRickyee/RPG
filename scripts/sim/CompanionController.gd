class_name CompanionController
extends Brain
## The heroine's brain: what she does with each action (`decide`), the path she will walk next tick, when she
## joins the protagonist's step, and the checks behind `[Q]`, `[Hold Close]` and the Dash. It keeps no state of
## its own: every method reads a `WorldView`, and `CombatSim` applies the `Action` it returns.
## The rules are in `docs/design/heroine.md`.


# ==============================================================================
# Her turn
# ==============================================================================

## Her next action, in priority order: leave fire, keep fighting, go for the enemy holding him, bring him back
## when he is down, then regroup with him. Null means "no step, but the turn goes on".
func decide(_unit: Unit, world: WorldView) -> Action:
	var heroine: Heroine = world.heroine
	var map: SimGridMap = world.map
	if not world.heroine_can_act():
		return WaitAction.new()

	# Standing in fire: get out first, even mid-fight (the fighters follow and re-engage).
	if world.is_burning(heroine.cell):
		var exit: Array[Vector2i] = map.find_path_out_of(heroine.cell, world.get_burning_cells(), world.blockers_for(heroine, false))
		if exit.size() >= 2:
			return StepAction.new(exit[1], true)

	if world.is_heroine_fighting():
		return WaitAction.new()

	# He is held: she drops everything and goes for his attacker; reaching it turns it into a fight.
	var his_holders: Array[Enemy] = world.pins.holders_of(world.protagonist)
	if not his_holders.is_empty():
		return _step_toward(world, his_holders[0])

	# He is down: once the enemy she freed him from is out of it, she goes to him and brings him back, from his
	# tile or one next to it. Until then she holds her ground and lets it come to her.
	if world.protagonist.is_downed:
		var foe: Enemy = world.pins.protagonist_freed_from
		if foe != null and foe.is_alerted():
			return WaitAction.new()
		if world.protagonist.get_cells().has(heroine.cell) or heroine.is_next_to(world.protagonist):
			return ReviveAction.new()
		return _step_toward(world, world.protagonist)

	if not _is_regrouping(world, heroine.cell):
		return WaitAction.new() # The 1, 2, 1, 2 cadence starts cleanly when she separates

	var next: Vector2i = plan_follow_step(world, heroine.cell, heroine.steps_this_tick)
	if next == heroine.cell:
		return WaitAction.new() if heroine.steps_this_tick >= 1 else null # Braked before the 2nd step
	return StepAction.new(next, false, not _is_regrouping(world, next))


## `heroine_run_energy_cost` while she catches up with him or comes to free him (`is_running`),
## `heroine_walk_energy_cost` otherwise, multiplied by `weakened_move_cost_multiplier` while weakened.
func pace(_unit: Unit, world: WorldView) -> int:
	var balance: BalanceConfig = world.balance
	var base: int = balance.heroine_run_energy_cost if world.heroine.is_running(world) else balance.heroine_walk_energy_cost
	return int(roundf(float(base) * world.body.get_heroine_move_cost_multiplier()))


## Separated from him in `PASSIVE_FOLLOW`: `from_cell` is farther than the leash.
func _is_regrouping(world: WorldView, from_cell: Vector2i) -> bool:
	return (
		world.heroine.stance == Heroine.Stance.PASSIVE_FOLLOW
		and world.map.manhattan_distance(from_cell, world.protagonist.cell) > world.balance.companion_leash_tiles
	)


## One step toward a free cell next to `target`; ends her turn when she is there or has no way there.
func _step_toward(world: WorldView, target: Unit) -> Action:
	var next: Vector2i = step_toward_contact(world, target)
	return StepAction.new(next) if next != world.heroine.cell else WaitAction.new()


## One step along the shortest path to a free cell next to `target`'s footprint (`WorldView.footprint_of`: the
## enemy holding him counts with him, so she may come at it from beside him). Returns her own cell when she is
## already next to it or has no way there.
func step_toward_contact(world: WorldView, target: Unit) -> Vector2i:
	var map: SimGridMap = world.map
	var from_cell: Vector2i = world.heroine.cell
	if world.is_next_to_footprint(from_cell, target):
		return from_cell
	var footprint: Array[Vector2i] = world.footprint_of(target)
	var solid: Dictionary[Vector2i, bool] = world.blockers_for(world.heroine)
	var sides: Dictionary[Vector2i, bool] = {}
	for tile in footprint:
		for d: Vector2i in Grid.CARDINALS:
			if not footprint.has(tile + d):
				sides[tile + d] = true
	var path: Array[Vector2i] = map.find_path_to_nearest(from_cell, sides, solid)
	return path[1] if path.size() >= 2 else from_cell


# ==============================================================================
# Regrouping
# ==============================================================================

## Regroup goal from `from_cell`: the free cell next to the protagonist (cardinal) with the fewest steps to it.
## Free = walkable, no unit on it, not burning. Returns `Grid.NO_CELL` when no side can be reached.
func choose_regroup_cell(world: WorldView, from_cell: Vector2i) -> Vector2i:
	var map: SimGridMap = world.map
	var him: Vector2i = world.protagonist.cell
	var sides: Dictionary[Vector2i, bool] = {}
	for d: Vector2i in Grid.CARDINALS:
		if map.can_move_between(him + d, him):
			sides[him + d] = true
	var path: Array[Vector2i] = map.find_path_to_nearest(from_cell, sides, world.blockers_for(world.heroine))
	return path[path.size() - 1] if not path.is_empty() else Grid.NO_CELL


## The regroup step she would take from `from_cell` (or `from_cell` when she stays): toward a free cell next to
## the protagonist, around enemy grab zones, fire and vision cones. On the 2nd step of a tick
## (`step_index >= 1`) she brakes if step 1 ended inside a cone or step 2 would enter one, so she never
## stumbles two tiles into enemy sight in one tick. Changes nothing, so the preview can ask too.
func plan_follow_step(world: WorldView, from_cell: Vector2i, step_index: int) -> Vector2i:
	if world.pins.is_held(world.heroine) or world.body.is_heroine_collapsed() or not _is_regrouping(world, from_cell):
		return from_cell
	var danger: Dictionary[Vector2i, bool] = world.get_enemy_vision_cells()
	if step_index >= 1 and danger.has(from_cell):
		return from_cell
	var goal: Vector2i = choose_regroup_cell(world, from_cell)
	if goal == Grid.NO_CELL or goal == from_cell:
		return from_cell

	# First try a path that stays out of every enemy's reach; fall back to one that only avoids it.
	var hard_solid: Dictionary[Vector2i, bool] = world.blockers_for(world.heroine)
	var safe_solid: Dictionary[Vector2i, bool] = hard_solid.duplicate()
	var avoid: Dictionary[Vector2i, bool] = danger.duplicate()
	for enemy_cell: Vector2i in world.get_active_enemy_cells():
		for d: Vector2i in Grid.CARDINALS:
			var adj: Vector2i = enemy_cell + d
			avoid[adj] = true
			if adj != from_cell and adj != goal:
				safe_solid[adj] = true
	var path: Array[Vector2i] = world.map.get_grid_path(from_cell, goal, safe_solid, danger, 25.0, false)
	if path.size() < 2:
		path = world.map.get_grid_path(from_cell, goal, hard_solid, avoid, 25.0, true)
	if path.size() < 2:
		return from_cell
	var next: Vector2i = path[1]
	if hard_solid.has(next) or (step_index >= 1 and danger.has(next)):
		return from_cell
	return next


## The 1- or 2-tile path the separated heroine will walk next tick, including the brake (`[]` when she will
## not regroup).
func get_preview_cells(world: WorldView) -> Array[Vector2i]:
	var preview: Array[Vector2i] = []
	if world.is_heroine_fighting() or world.pins.is_held(world.protagonist) or world.protagonist.is_downed:
		return preview
	var heroine: Heroine = world.heroine
	var actions: int = heroine.energy.actions_after_grant(
		world.balance.base_tick_energy_threshold, heroine.get_action_energy_cost(world)
	)
	if actions <= 0 or not _is_regrouping(world, heroine.cell):
		return preview
	preview.append(heroine.cell)
	var from_cell: Vector2i = heroine.cell
	for step_index in range(actions):
		var next: Vector2i = plan_follow_step(world, from_cell, step_index)
		if next == from_cell:
			break
		preview.append(next)
		from_cell = next
		if not _is_regrouping(world, from_cell):
			break
	if preview.size() < 2:
		preview.clear()
	return preview


# ==============================================================================
# With the protagonist
# ==============================================================================

## Whether she steps into the cell he leaves when he steps to `his_target`: a swap when he steps onto her, or
## following when she is next to him in `PASSIVE_FOLLOW` and his step would separate them (she never teleports).
func joins_protagonist_step(world: WorldView, his_target: Vector2i) -> bool:
	var map: SimGridMap = world.map
	var his_cell: Vector2i = world.protagonist.cell
	var her_cell: Vector2i = world.heroine.cell
	if world.is_heroine_anchored() or world.body.is_heroine_collapsed() or not map.can_move_between(her_cell, his_cell):
		return false
	if his_target == her_cell:
		return true
	return (
		world.heroine.stance == Heroine.Stance.PASSIVE_FOLLOW
		and Grid.is_next_to(his_cell, her_cell)
		and map.grid_distance(his_target, her_cell) > 1.05
	)


## Her cone could reach him from where she stands, whichever way she faces: a full circle of her vision range
## covers enough of his tile (`vision_tile_min_coverage`).
func can_heroine_see_protagonist(world: WorldView) -> bool:
	var heroine: Heroine = world.heroine
	return Sight.sees(world.map, heroine.get_viewer(world).all_round(), world.protagonist.cell)


## `[Q]` works only while she is free, standing, and her cone could reach him.
func can_toggle_stance(world: WorldView) -> bool:
	return world.heroine_can_act() and can_heroine_see_protagonist(world)


## `[Hold Close]` needs the pair within 1.5 tiles and at least one of them next to cover.
func can_hold_close(world: WorldView) -> bool:
	var his_cell: Vector2i = world.protagonist.cell
	var her_cell: Vector2i = world.heroine.cell
	if world.map.grid_distance(his_cell, her_cell) > 1.5:
		return false
	return world.map.is_adjacent_to_cover(his_cell) or world.map.is_adjacent_to_cover(her_cell)


# ==============================================================================
# Dash
# ==============================================================================

## Dash is ready: no cooldown, standing, and enough usable mana.
func can_dash_now(world: WorldView) -> bool:
	var body: HeroineBody = world.body
	return body.heroine_dash_cd <= 0 and not body.is_heroine_collapsed() and body.mana_current >= world.balance.heroine_dash_mana_cost


## A Dash can take her from where she stands to `to_cell`: within `heroine_dash_range_tiles`, in a straight run
## that no wall or prop blocks.
func can_dash_to(world: WorldView, to_cell: Vector2i) -> bool:
	return (
		Grid.within(world.heroine.cell, to_cell, world.balance.heroine_dash_range_tiles)
		and world.map.has_clear_run(world.heroine.cell, to_cell)
	)


## `[F]` Dash-Strike needs an unalerted, lit target (camera or fire light) with a tile next to it she can Dash to
## (`dash_strike_landing`), enough usable mana, no cooldown, and a free, standing heroine.
func can_dash_strike(world: WorldView, enemy: Enemy) -> bool:
	if not enemy.is_active() or enemy.is_alerted() or world.pins.is_held(world.heroine) or not world.is_cell_lit(enemy.cell):
		return false
	return can_dash_now(world) and dash_strike_landing(world, enemy) != Grid.NO_CELL


## Where a Dash-Strike on `enemy` lands: of the four tiles that share an edge with it, the free one closest to her
## that a Dash reaches (`can_dash_to`), so the range limits the landing, not the enemy. Her own tile counts when
## she already stands next to it. `Grid.NO_CELL` when there is none.
func dash_strike_landing(world: WorldView, enemy: Enemy) -> Vector2i:
	var heroine: Heroine = world.heroine
	var occupied: Dictionary[Vector2i, bool] = world.blockers_for(heroine)
	var best: Vector2i = Grid.NO_CELL
	var best_dist: float = INF
	for d: Vector2i in Grid.CARDINALS:
		var cell: Vector2i = enemy.cell + d
		if occupied.has(cell) or not world.map.is_walkable(cell) or not can_dash_to(world, cell):
			continue
		var dist: float = Vector2(cell).distance_to(Vector2(heroine.cell))
		if dist < best_dist:
			best = cell
			best_dist = dist
	return best


## Pays for a Dash (mana and cooldown). Moving her and hitting a target is done by the action.
func pay_for_dash(world: WorldView) -> void:
	world.body.spend_mana(world.balance.heroine_dash_mana_cost)
	world.body.start_dash_cooldown()


## What she does on the tick nothing holds her any more, whatever freed her (`CombatSim.on_heroine_freed`): the
## escape dash if she needs one, or else a turn to face the enemy that held her last, if it is still up and next to
## her, so it is not left on her back tile. Null when she needs neither.
func plan_when_freed(world: WorldView, last_holder: Enemy) -> Action:
	var dash: Action = plan_escape_dash(world)
	if dash != null:
		return dash
	if last_holder != null and last_holder.is_active() and last_holder.is_next_to(world.heroine):
		return TurnAction.new(Vector2(last_holder.cell_next_to(world.heroine) - world.heroine.cell))
	return null


## Escape dash, once she is freed: if an engaged enemy is outside her front cone, she turns, or fires a
## normal Dash (mana, cooldown, range, a clear run) to the nearest free tile from which every engaged enemy is in front of
## her. Engaged = fighting her, or alerted and next to her. Null when there is nothing to do.
func plan_escape_dash(world: WorldView) -> Action:
	var heroine: Heroine = world.heroine
	var map: SimGridMap = world.map
	var engaged: Array[Vector2i] = []
	for enemy in world.enemies:
		if world.fights.has(enemy):
			engaged.append(enemy.cell)
		elif enemy.is_alerted() and not world.is_engaged(enemy) and enemy.is_next_to(heroine):
			engaged.append(enemy.cell)
	if engaged.size() < 2 or not can_dash_now(world):
		return null
	var facing_here: Vector2 = _facing_with_all_in_front(world, heroine.cell, engaged)
	if facing_here != Vector2.ZERO:
		return EscapeDashAction.new(heroine.cell, facing_here)

	var occupied: Dictionary[Vector2i, bool] = world.blockers_for(heroine)
	var best: Vector2i = Grid.NO_CELL
	var best_facing := Vector2.ZERO
	var best_dist: float = INF
	var r: int = int(ceilf(world.balance.heroine_dash_range_tiles))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cand: Vector2i = heroine.cell + Vector2i(dx, dy)
			var dist: float = map.grid_distance(cand, heroine.cell)
			if cand == heroine.cell or dist >= best_dist or occupied.has(cand) or not can_dash_to(world, cand):
				continue
			var facing: Vector2 = _facing_with_all_in_front(world, cand, engaged)
			if facing != Vector2.ZERO:
				best = cand
				best_facing = facing
				best_dist = dist
	return EscapeDashAction.new(best, best_facing) if best != Grid.NO_CELL else null


## Facing (toward the centroid) from `from_cell` that puts every cell in `targets` inside her cone,
## or `Vector2.ZERO` when no such facing exists.
func _facing_with_all_in_front(world: WorldView, from_cell: Vector2i, targets: Array[Vector2i]) -> Vector2:
	var centroid := Vector2.ZERO
	for t in targets:
		centroid += Vector2(t)
	var dir: Vector2 = centroid / float(targets.size()) - Vector2(from_cell)
	if dir.length_squared() < 0.01:
		return Vector2.ZERO
	var facing: Vector2 = dir.normalized()
	var eyes: Viewer = world.heroine.get_viewer(world).at(from_cell, facing)
	for t in targets:
		if not Sight.sees(world.map, eyes, t):
			return Vector2.ZERO
	return facing
