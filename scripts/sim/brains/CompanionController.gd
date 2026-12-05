class_name CompanionController
extends Brain
## The heroine's brain: what she does with each action (`decide`), her pace, the path she will walk next tick and the
## Dashes she plans. It keeps no state of its own: it reads a `WorldView` and her record of enemies
## (`Heroine.known_enemies`), never the enemy list, and `CombatSim` checks and applies the `Action` it returns. The
## rules an action needs are in the action (`MoveAction`, `DashAction`, `AttackAction`) or the order (`StanceOrder`,
## `HoldCloseOrder`).
## The rules are in `docs/design/heroine.md`.


# ==============================================================================
# Her turn
# ==============================================================================

## Her next action, in priority order: nothing on a turn `[F]` used up, the strike after her Dash, the protective
## Dash-Strike, leave fire, a fight (stay, or Dash out of one she cannot win), go for the enemy holding him, bring him
## back when he is down, then her stance: in `HOLD_COVER` hold her tile, turned to a chaser she knows; in
## `PASSIVE_FOLLOW` regroup with him. Null means "no step, but the turn goes on".
func decide(_unit: Unit, world: WorldView) -> Action:
	var heroine: Heroine = world.heroine
	var map: SimGridMap = world.map
	if not world.heroine_can_act():
		return WaitAction.new()

	if heroine.turn_spent:
		return WaitAction.new()

	# Her Dash is her move for the tick: what follows it is the strike it was for, or nothing.
	if heroine.dashed_this_tick:
		var target: Enemy = heroine.dash_strike
		if target != null and not heroine.attacked_this_tick and target.is_active():
			return AttackAction.new(target)
		return WaitAction.new()

	var threat: Enemy = _chaser_about_to_grab_him(world)
	if threat != null:
		return plan_dash_strike(world, threat, true)

	# Standing in fire: get out first, even mid-fight (the fighters follow and re-engage).
	if world.is_burning(heroine.cell):
		var exit: Array[Vector2i] = map.find_path_out_of(heroine.cell, world.get_burning_cells(), world.blockers_for(heroine, false))
		if exit.size() >= 2:
			return StepAction.new(exit[1], true)

	# A fight holds her: she stays, unless staying ends badly and a Dash reaches a place that ends better.
	if world.is_heroine_fighting():
		var out: DashAction = plan_dash_out_of_fight(world)
		return out if out != null else WaitAction.new()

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

	if heroine.stance == Heroine.Stance.HOLD_COVER:
		var turn: TurnAction = _turn_to_chaser(world)
		return turn if turn != null else WaitAction.new()

	if not _is_regrouping(world, heroine.cell):
		return WaitAction.new() # The 1, 2, 1, 2 cadence starts cleanly when she separates

	var next: Vector2i = plan_follow_step(world, heroine.cell)
	if next == heroine.cell:
		return WaitAction.new() if heroine.steps_this_tick >= 1 else null # Waiting at a cone's edge after a step
	return StepAction.new(next, false, not _is_regrouping(world, next))


## `heroine_run_energy_cost` while she catches up with him or comes to free him (`is_running`),
## `heroine_walk_energy_cost` otherwise, multiplied by `weakened_move_cost_multiplier` while weakened.
func pace(_unit: Unit, world: WorldView) -> int:
	var balance: BalanceConfig = world.balance
	var base: int = balance.heroine.heroine_run_energy_cost if world.heroine.is_running(world) else balance.heroine.heroine_walk_energy_cost
	return int(roundf(float(base) * world.condition.move_cost_multiplier()))


## Separated from him in `PASSIVE_FOLLOW`: `from_cell` is farther than the leash.
func _is_regrouping(world: WorldView, from_cell: Vector2i) -> bool:
	return (
		world.heroine.stance == Heroine.Stance.PASSIVE_FOLLOW
		and world.map.manhattan_distance(from_cell, world.protagonist.cell) > world.balance.heroine.companion_leash_tiles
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


## In `HOLD_COVER`, the nearest chaser she knows of (seen or heard) when it is outside her cone: a free turn to face
## it. Null when there is none, or she already sees its tile.
func _turn_to_chaser(world: WorldView) -> TurnAction:
	var heroine: Heroine = world.heroine
	var nearest: KnownEnemy = null
	var nearest_dist: float = INF
	for known in heroine.known_enemies():
		if not known.after_her:
			continue
		var dist: float = Vector2(known.last_cell - heroine.cell).length()
		if dist < nearest_dist - 0.001 or (absf(dist - nearest_dist) <= 0.001 and String(known.enemy.id) < String(nearest.enemy.id)):
			nearest = known
			nearest_dist = dist
	if nearest == null or Sight.sees(world.map, heroine.get_viewer(world), nearest.last_cell, world.balance.vision.vision_tile_min_coverage):
		return null
	return TurnAction.new(Vector2(nearest.last_cell - heroine.cell))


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


## The regroup step she would take from `from_cell` (or `from_cell` when she stays): toward a free cell next to the
## protagonist, around the enemies she knows, fire and the cones she goes by (`KnownEnemy.cone_on`). She never steps
## onto a tile a hard-edged cone will cover (`_will_be_seen_on`): she waits at its edge until it has passed. Changes
## nothing, so the preview can ask too.
func plan_follow_step(world: WorldView, from_cell: Vector2i) -> Vector2i:
	if world.pins.is_held(world.heroine) or world.condition.is_down or not _is_regrouping(world, from_cell):
		return from_cell
	var goal: Vector2i = choose_regroup_cell(world, from_cell)
	if goal == Grid.NO_CELL or goal == from_cell:
		return from_cell
	var danger: Dictionary[Vector2i, bool] = {}
	for known in world.heroine.known_enemies():
		var cone: Viewer = known.cone_on(world.tick(), world.balance.judgement.cone_memory_ticks)
		if cone != null:
			for c in Sight.cells(world.map, cone, world.balance.vision.vision_tile_min_coverage):
				danger[c] = true

	# First try a path that stays out of every known enemy's reach; fall back to one that only avoids it.
	var hard_solid: Dictionary[Vector2i, bool] = world.blockers_for(world.heroine)
	var safe_solid: Dictionary[Vector2i, bool] = hard_solid.duplicate()
	var avoid: Dictionary[Vector2i, bool] = danger.duplicate()
	for known in world.heroine.known_enemies():
		for d: Vector2i in Grid.CARDINALS:
			var adj: Vector2i = known.last_cell + d
			avoid[adj] = true
			if adj != from_cell and adj != goal:
				safe_solid[adj] = true
	var path: Array[Vector2i] = world.map.get_grid_path(from_cell, goal, safe_solid, danger, 25.0, false)
	if path.size() < 2:
		path = world.map.get_grid_path(from_cell, goal, hard_solid, avoid, 25.0, true)
	if path.size() < 2:
		return from_cell
	var next: Vector2i = path[1]
	if hard_solid.has(next) or _will_be_seen_on(world, next):
		return from_cell
	return next


## A cone she never steps into (`KnownEnemy.is_hard_edge`) will cover `cell` once its enemy has moved, if she has
## stepped onto it. An enemy she sees now is judged from the last tile its next move takes it to, facing its last
## step; one she saw standing still from where she saw it. A remembered moving enemy's cone only bends her path.
func _will_be_seen_on(world: WorldView, cell: Vector2i) -> bool:
	var moved: Dictionary[Unit, Vector2i] = {world.heroine: cell}
	for known in world.heroine.known_enemies():
		if known.cone == null or not known.is_hard_edge():
			continue
		var eyes: Viewer = known.cone
		if known.in_sight:
			var path: Array[Vector2i] = world.cells_reached_next_tick(known.enemy, moved)
			var end: Vector2i = path[path.size() - 1]
			if path.size() >= 2:
				eyes = eyes.at(end, Vector2(end - path[path.size() - 2]))
		if Sight.sees(world.map, eyes, cell, world.balance.vision.vision_tile_min_coverage):
			return true
	return false


## The 1- or 2-tile path the separated heroine will walk next tick, stopping where she would wait (`[]` when she will
## not regroup).
func get_preview_cells(world: WorldView) -> Array[Vector2i]:
	var preview: Array[Vector2i] = []
	if world.is_heroine_fighting() or world.pins.is_held(world.protagonist) or world.protagonist.is_downed:
		return preview
	var heroine: Heroine = world.heroine
	var actions: int = heroine.energy.actions_after_grant(
		world.balance.pace.base_tick_energy_threshold, heroine.get_action_energy_cost(world)
	)
	if actions <= 0 or not _is_regrouping(world, heroine.cell):
		return preview
	preview.append(heroine.cell)
	var from_cell: Vector2i = heroine.cell
	for _i in range(actions):
		var next: Vector2i = plan_follow_step(world, from_cell)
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
# Dashes she plans
# ==============================================================================

## She could Dash-Strike `enemy` now (heroine.md, Dash and attack): the one check for the player's `[F]` and its mark
## (`for_player`) and for the Dash-Strikes she chooses herself. It is detected: the player sees it (`PlayerSight.sees`:
## he sees it, or it stands in light), or, for her own, it is in her cone. She is free and standing, and either she
## stands next to it already or a ready Dash lands her next to it (`dash_strike_landing`). Whether it is aware of her
## only sets the damage (`FightSystem.strike_damage`).
func can_dash_strike(world: WorldView, enemy: Enemy, for_player: bool) -> bool:
	if not enemy.is_active() or not world.heroine_can_act():
		return false
	var known: KnownEnemy = world.heroine.known(enemy)
	var in_her_cone: bool = known != null and known.in_sight
	if not world.player_sight.sees(enemy) and (for_player or not in_her_cone):
		return false
	var landing: Vector2i = dash_strike_landing(world, enemy)
	return landing == world.heroine.cell or (landing != Grid.NO_CELL and DashAction.is_ready(world))


## The Dash-Strike on `enemy`: a strike when she already stands next to it, else a Dash next to it and the strike.
## The landing is `dash_strike_landing`, or with `protective` the tile next to it that scores best (`StandScore`), so
## she faces the others with a wall behind her where she can.
func plan_dash_strike(world: WorldView, enemy: Enemy, protective: bool = false) -> Action:
	var heroine: Heroine = world.heroine
	if world.is_next_to_footprint(heroine.cell, enemy):
		return AttackAction.new(enemy)
	var landing: Vector2i = dash_strike_landing(world, enemy)
	var facing := Vector2(enemy.cell - landing)
	if protective:
		var maps: Dictionary = {}
		var best: StandScore = null
		for d: Vector2i in Grid.CARDINALS:
			var cell: Vector2i = enemy.cell + d
			if DashAction.can_land_on(world, cell):
				var score: StandScore = StandScore.best_on(world, cell, maps)
				if best == null or score.value > best.value:
					best = score
		if best != null:
			landing = best.tile
			facing = best.facing
	return DashAction.new(landing, facing, enemy)


## The protective Dash-Strike (heroine.md, Protecting him), in every stance: a chaser she knows of, after him, whose
## next tick takes it next to him (`WorldView.cells_reached_next_tick`), that she could Dash-Strike herself. The one
## that gets there in the fewest steps; null when there is none. She does not act earlier than that.
func _chaser_about_to_grab_him(world: WorldView) -> Enemy:
	var him: Protagonist = world.protagonist
	if world.pins.is_held(him) or him.is_downed:
		return null
	var best: Enemy = null
	var best_steps: int = 0
	for known in world.heroine.known_enemies():
		var enemy: Enemy = known.enemy
		if not enemy.is_alerted() or enemy.select_chase_target(world) != him:
			continue
		if not can_dash_strike(world, enemy, false):
			continue
		var path: Array[Vector2i] = world.cells_reached_next_tick(enemy)
		var end: Vector2i = path[path.size() - 1]
		if end != him.cell and not Grid.is_next_to(end, him.cell):
			continue
		if best == null or path.size() < best_steps or (path.size() == best_steps and String(enemy.id) < String(best.id)):
			best = enemy
			best_steps = path.size()
	return best


## Where a Dash-Strike on `enemy` lands: of the four tiles that share an edge with it, the free one closest to her
## that a Dash reaches (`DashAction.reaches`), so the range limits the landing, not the enemy. Her own tile counts
## when she already stands next to it. `Grid.NO_CELL` when there is none.
func dash_strike_landing(world: WorldView, enemy: Enemy) -> Vector2i:
	var heroine: Heroine = world.heroine
	var occupied: Dictionary[Vector2i, bool] = world.blockers_for(heroine)
	var best: Vector2i = Grid.NO_CELL
	var best_dist: float = INF
	for d: Vector2i in Grid.CARDINALS:
		var cell: Vector2i = enemy.cell + d
		if occupied.has(cell) or not world.map.is_walkable(cell) or not DashAction.reaches(world, heroine.cell, cell):
			continue
		var dist: float = Vector2(cell).distance_to(Vector2(heroine.cell))
		if dist < best_dist:
			best = cell
			best_dist = dist
	return best


## What she does on the tick nothing holds her any more, whatever freed her (`CombatSim.on_heroine_freed`): the
## escape dash if one is worth it, or else a turn to face the enemy that held her last, if it is still up and next to
## her, so it is not left on her back tile. Null when she needs neither.
func plan_when_freed(world: WorldView, last_holder: Enemy) -> Action:
	var dash: DashAction = plan_escape_dash(world)
	if dash != null:
		return dash
	if last_holder != null and last_holder.is_active() and last_holder.is_next_to(world.heroine):
		return TurnAction.new(Vector2(last_holder.cell_next_to(world.heroine) - world.heroine.cell))
	return null


## Escape dash, once she is freed (heroine.md, Escape dash): a normal Dash, when staying ends worse, whichever way she
## turns, than a tile and facing a Dash reaches (`_dash_if_better`). Null otherwise.
func plan_escape_dash(world: WorldView) -> DashAction:
	if not DashAction.is_ready(world):
		return null
	var maps: Dictionary = {}
	return _dash_if_better(world, StandScore.best_on(world, world.heroine.cell, maps), maps)


## The Dash out of a fight (heroine.md, In a fight): only when staying, as she stands, ends badly (`FightForecast`)
## and a Dash reaches a place that ends better (`_dash_if_better`). Null otherwise: she stays.
func plan_dash_out_of_fight(world: WorldView) -> DashAction:
	if not DashAction.is_ready(world):
		return null
	var maps: Dictionary = {}
	var stay := StandScore.new(world, world.heroine.cell, world.heroine.facing, maps)
	if stay.forecast.result == FightForecast.Result.ALL_DOWN:
		return null
	return _dash_if_better(world, stay, maps)


## A Dash to the best tile and facing in reach (`StandScore.best_landing`) when its fight ends better than `stay`'s and
## it scores better; null otherwise.
func _dash_if_better(world: WorldView, stay: StandScore, maps: Dictionary) -> DashAction:
	var best: StandScore = StandScore.best_landing(world, maps)
	if best == null or not best.forecast.is_better_than(stay.forecast) or best.value <= stay.value:
		return null
	return DashAction.new(best.tile, best.facing)
