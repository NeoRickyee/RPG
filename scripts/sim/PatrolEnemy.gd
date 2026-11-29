class_name PatrolEnemy
extends Enemy
## Standard patrol enemy: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)`. What draws
## it more overrides scent, and the newest noise or sighting wins (stealth.md, Detection). A patrol or a drifter
## that sees someone freezes on `?` first; an investigator, already on `?`, goes straight to `!`.
## It decides where to step; `CombatSim` moves it (knock-aside, contact, fights and pins live there).

## The kind an enemy built without a type is (`EnemyTypes.PATROL`). Loaded when needed: the type file names this
## script as its behaviour, so the script cannot preload the file.
const DEFAULT_TYPE_PATH: String = "res://data/enemies/patrol.tres"

var patrol_waypoints: Array[Vector2i] = []
var current_waypoint_index: int = 0
var suspicious_grace_ticks: int = 0
## Which way it walks its route: +1 forward, -1 back (it turns back when blocked, `note_blocked`).
var _route_step: int = 1
## Ticks in a row it has been blocked.
var _blocked_ticks: int = 0
## A look between its steps froze it on `?` this tick, so the look at the end of the tick does not also raise `!`.
var _froze_mid_tick: bool = false


func _init(
	p_id: StringName = &"enemy_01",
	p_start_cell: Vector2i = Vector2i(10, 7),
	p_facing: Vector2 = Vector2.LEFT,
	p_waypoints: Array[Vector2i] = [],
	p_type: EnemyType = null
) -> void:
	id = p_id
	type = p_type if p_type != null else load(DEFAULT_TYPE_PATH) as EnemyType
	place(p_start_cell, p_facing.normalized() if p_facing.length_squared() > 0.01 else Vector2.LEFT)
	patrol_waypoints = p_waypoints.duplicate()
	if patrol_waypoints.is_empty():
		patrol_waypoints.append(cell)


# ==============================================================================
# Deciding
# ==============================================================================

## One action: run out of fire, or walk toward the current goal (patrol waypoint, scent origin or the last place it
## saw its target); which tile it steps onto is chosen with every other enemy's step (`EnemyMoves`). Deciding
## changes nothing, so a preview or a test may ask freely; what a step changes happens in `step_to`.
func decide(world: WorldView) -> Action:
	if not is_active():
		return null
	if world.is_in_fire(self) and not world.pins.is_holding(self):
		return WalkAction.out_of_the_fire() # It drops whatever it was doing, a fight included
	if world.is_engaged(self):
		return WaitAction.new()
	var goal: Vector2i = decide_goal(world)
	if goal == Grid.NO_CELL:
		return idle_action(world)
	var chases_her: bool = state == State.ALERT and select_chase_target(world) == world.heroine
	return WalkAction.new(goal, chases_her, goal if state == State.ALERT else Grid.NO_CELL)


## Not stepping: waiting by her, it looks where it last saw him; next to the tile it is after and looking away, it
## turns to it.
func idle_action(world: WorldView) -> Action:
	var his_tile: Vector2i = last_seen_cell(world.protagonist)
	if is_waiting_by_her(world) and his_tile != Grid.NO_CELL and not sees_cell(world, his_tile):
		return TurnAction.new(snap_cardinal(Vector2(his_tile - cell)))
	var goal: Vector2i = decide_goal(world)
	if state in [State.ALERT, State.INVESTIGATE] and goal != Grid.NO_CELL and Grid.is_next_to(cell, goal) and not sees_cell(world, goal):
		return TurnAction.new(Vector2(goal - cell))
	return null


## A patrol blocked for `patrol_blocked_ticks` ticks in a row (two patrols meeting head-on in a corridor) turns back
## to its previous waypoint and walks its route the other way.
func note_blocked(world: WorldView, was_blocked: bool) -> void:
	if not was_blocked:
		_blocked_ticks = 0
		return
	_blocked_ticks += 1
	if state != State.PATROL or patrol_waypoints.size() < 2 or _blocked_ticks < world.balance.patrol_blocked_ticks:
		return
	_blocked_ticks = 0
	var goal: int = _patrol_goal_index()
	_route_step = -_route_step
	current_waypoint_index = posmod(goal + _route_step, patrol_waypoints.size())


## The tile its next step heads for, or `Grid.NO_CELL` when it stays put (a frozen `?` enemy never moves, nor one
## already where it is going). Changes nothing.
func decide_goal(world: WorldView) -> Vector2i:
	if not is_active() or state == State.SUSPICIOUS:
		return Grid.NO_CELL
	var goal: Vector2i = cell
	match state:
		State.PATROL:
			if not patrol_waypoints.is_empty():
				goal = patrol_waypoints[_patrol_goal_index()]
		State.SCENT_DRIFT, State.INVESTIGATE:
			if investigate_target_cell != Grid.NO_CELL:
				goal = investigate_target_cell
		State.ALERT:
			goal = get_chase_goal(world)
	return goal if goal != cell else Grid.NO_CELL


## The waypoint it walks to: the current one, or the one after it while it stands on the current one.
func _patrol_goal_index() -> int:
	var count: int = patrol_waypoints.size()
	var index: int = posmod(current_waypoint_index, count)
	if count > 1 and cell == patrol_waypoints[index]:
		return posmod(index + _route_step, count)
	return index


## The step, then the arrival bookkeeping: a patrol heads for the waypoint it walked toward, and moves on to the next
## one once it reaches it;
## a drift that reached the scent origin goes back to patrolling.
func step_to(to_cell: Vector2i) -> void:
	var patrol_goal: int = _patrol_goal_index() if not patrol_waypoints.is_empty() else -1
	super(to_cell)
	if state == State.PATROL and patrol_waypoints.size() > 1:
		var arrived: bool = cell == patrol_waypoints[patrol_goal]
		current_waypoint_index = posmod(patrol_goal + _route_step, patrol_waypoints.size()) if arrived else patrol_goal
	elif state == State.SCENT_DRIFT and cell == investigate_target_cell:
		state = State.PATROL
		investigate_target_cell = Grid.NO_CELL


## The patrol intention path (starting with `cell`), shown under light.
func get_intent_preview_cells(world: WorldView, steps: int) -> Array[Vector2i]:
	var preview: Array[Vector2i] = [cell]
	if not is_active() or state == State.SUSPICIOUS or world.is_engaged(self):
		return preview
	return world.planned_path(self, steps)


# ==============================================================================
# Sensing
# ==============================================================================

## A noise reaches it (stealth.md, Noise): patrolling, drifting or already investigating, it goes to `INVESTIGATE`
## and heads for the source, the newest noise replacing the tile it was after (a lost sighting too). Frozen on `?`,
## on `!`, or fighting or holding someone, it ignores noise.
func hear(world: WorldView, noise_cell: Vector2i) -> void:
	if not is_active() or world.is_engaged(self):
		return
	if state in [State.PATROL, State.SCENT_DRIFT, State.INVESTIGATE]:
		state = State.INVESTIGATE
		investigate_target_cell = noise_cell


## Patrolling or drifting inside her ring, it drifts toward the tile she stands on now. Anything else it is doing
## (investigating, `?`, `!`, a fight or a hold) draws it more, and the scent is ignored. Outside the ring a drifter
## keeps going to the last tile it smelled her on.
func smell(world: WorldView) -> bool:
	if not is_active() or world.is_engaged(self) or not (state == State.PATROL or state == State.SCENT_DRIFT):
		return false
	var aura_radius_tiles: float = world.body.aura_scent_radius
	if aura_radius_tiles <= 0.01:
		if state == State.SCENT_DRIFT:
			state = State.PATROL
			investigate_target_cell = Grid.NO_CELL
		return false
	if not Grid.within(cell, world.heroine.cell, aura_radius_tiles):
		return false
	var picked_up: bool = state == State.PATROL
	state = State.SCENT_DRIFT
	investigate_target_cell = world.heroine.cell
	return picked_up


## Sight check: first sighting freezes for one tick (`?` toward who it saw); still in sight next check -> `!` ALERT
## on them. Breaking sight during the grace tick sends it to `INVESTIGATE`, at its walking pace and still on `?`: to
## the last tile of their move it saw, plus one step in that move's direction (`_last_seen_on_move`). An
## investigator that sees someone goes straight to `!`.
## Every sighting updates what it remembers of that unit (`Unit.awareness`); reaching a remembered cell and not
## seeing the target there forgets it, and an ALERT enemy with nothing left to chase returns to its patrol. A chaser
## that sees someone new freezes on `?` for them (`_new_target`).
func evaluate_vision(world: WorldView) -> VisionResult:
	var result := VisionResult.new()
	if not is_active() or world.is_engaged(self):
		return result

	var her: Heroine = world.heroine
	var him: Protagonist = world.protagonist
	var chasing: Unit = select_chase_target(world) if state == State.ALERT else null
	var sees_heroine: bool = sees_unit_on(world, her.cell)
	var sees_protagonist: bool = sees_unit_on(world, him.cell)
	_update_memory(world, her, sees_heroine)
	_update_memory(world, him, sees_protagonist)
	_look_for_him_while_waiting(world, sees_protagonist)

	if _froze_mid_tick:
		_froze_mid_tick = false # The freeze it began during its turn holds through the next tick
		return result

	var lost: bool = not (sees_heroine if chasing == her else sees_protagonist)
	var noticed: Unit = _new_target(world, chasing, sees_heroine, sees_protagonist, lost)
	if noticed != null:
		_freeze_on(world, noticed)
		result.spotted = true
		result.target = noticed
		result.target_cell = noticed.cell
		return result

	if sees_heroine or sees_protagonist:
		var seen: Unit = her if sees_heroine else him
		result.spotted = true
		result.target = seen
		result.target_cell = seen.cell
		investigate_target_cell = seen.cell
		if state == State.SUSPICIOUS or state == State.INVESTIGATE:
			state = State.ALERT
			set_awareness_level(seen, Awareness.Level.ALERT)
			result.transitioned_to_alert = true
		elif state != State.ALERT:
			state = State.SUSPICIOUS
			set_awareness_level(seen, Awareness.Level.SUSPICIOUS)
			suspicious_grace_ticks = 1
		return result

	if state == State.SUSPICIOUS:
		state = State.INVESTIGATE
		suspicious_grace_ticks = 0
		for unit: Unit in [her, him]:
			if awareness_level(unit) == Awareness.Level.SUSPICIOUS:
				var on_move: Vector2i = _last_seen_on_move(world, unit)
				if on_move != Grid.NO_CELL:
					investigate_target_cell = on_move
				set_awareness_level(unit, Awareness.Level.NONE) # It lost them during the grace tick
	elif state == State.ALERT and not knows_of(her) and not knows_of(him):
		state = State.PATROL
		investigate_target_cell = Grid.NO_CELL
	elif state == State.INVESTIGATE and _check_remembered_cell(world, investigate_target_cell) == Grid.NO_CELL:
		state = State.PATROL # It sees the tile and nothing is there
		investigate_target_cell = Grid.NO_CELL
	return result


## Seeing `unit`, it remembers the tile; not seeing it, it forgets it once it is next to the remembered tile and sees
## it empty (`_check_remembered_cell`).
func _update_memory(world: WorldView, unit: Unit, sees: bool) -> void:
	if sees:
		remember(unit, unit.cell)
	elif knows_of(unit) and _check_remembered_cell(world, last_seen_cell(unit)) == Grid.NO_CELL:
		forget(unit)


## A look for its target before one of its actions (`Enemy.look_mid_turn`). Seeing its target, it knows where the
## target stands. Not seeing it before its first action, it takes the last tile of the target's move it saw, plus
## one step in that move's direction (`_last_seen_on_move`). It freezes on `?` for someone new, dropping the rest of
## its turn: the free heroine while it is after him, or him once it has lost her, meaning it does not see her now
## and will not at the end of the steps it has left this turn.
func look_mid_turn(world: WorldView, steps_left: int, first: bool) -> bool:
	if state == State.INVESTIGATE and not world.is_engaged(self) and not world.is_in_fire(self):
		return _alert_on_sight(world) != null # It walked into view of someone: `!`, and it chases from the next tick
	if not is_alerted() or world.is_engaged(self) or world.is_in_fire(self):
		return false
	var chased: Unit = select_chase_target(world)
	if chased == null:
		return false
	var chases_her: bool = chased == world.heroine
	var sees_heroine: bool = sees_unit_on(world, world.heroine.cell)
	var sees_protagonist: bool = sees_unit_on(world, world.protagonist.cell)
	var sees_chased: bool = sees_heroine if chases_her else sees_protagonist
	_look_for_him_while_waiting(world, sees_protagonist)
	if sees_chased:
		remember(chased, chased.cell)
	elif first:
		var known: Vector2i = _last_seen_on_move(world, chased)
		if known != Grid.NO_CELL:
			remember(chased, known)
	var lost: bool = (
		not sees_chased
		and chases_her
		and sees_protagonist
		and not _would_see_after(world, chased.cell, steps_left)
	)
	var noticed: Unit = _new_target(world, chased, sees_heroine, sees_protagonist, lost)
	if noticed == null:
		return false
	_freeze_on(world, noticed)
	_froze_mid_tick = true
	return true


func look_before_turn(world: WorldView) -> Unit:
	if state != State.INVESTIGATE or not is_active() or world.is_engaged(self):
		return null
	return _alert_on_sight(world)


## An investigator that sees her or him (her first: she takes priority) raises `!` on them. Returns who, or null.
func _alert_on_sight(world: WorldView) -> Unit:
	for unit: Unit in [world.heroine, world.protagonist]:
		if sees_unit_on(world, unit.cell):
			alert_on(unit, unit.cell)
			return unit
	return null


## Waiting by her (`Enemy.is_waiting_by_her`): seeing him puts it on `!` for him, so it goes for him; seeing the tile
## where it last saw him empty, at any distance, it forgets him and stays with her.
func _look_for_him_while_waiting(world: WorldView, sees_protagonist: bool) -> void:
	if not is_waiting_by_her(world):
		return
	var him: Protagonist = world.protagonist
	if sees_protagonist:
		remember(him, him.cell, Awareness.Level.ALERT)
	elif knows_of(him) and sees_cell(world, last_seen_cell(him)):
		forget(him)


## Who a chaser (after `chasing`) freezes on `?` for (stealth.md, A new target): the free heroine when it is after
## him, since she takes priority; him when it has `lost` her. Null for nobody.
func _new_target(world: WorldView, chasing: Unit, sees_heroine: bool, sees_protagonist: bool, lost: bool) -> Unit:
	if chasing == world.protagonist and sees_heroine and not world.pins.is_held(world.heroine):
		return world.heroine
	if chasing == world.heroine and lost and sees_protagonist:
		return world.protagonist
	return null


## Freezes on `?` for `who`, remembering where they stand. Turning to him means it has given up on her.
func _freeze_on(world: WorldView, who: Unit) -> void:
	remember(who, who.cell)
	set_awareness_level(who, Awareness.Level.SUSPICIOUS)
	if who == world.protagonist:
		forget(world.heroine)
	investigate_target_cell = who.cell
	state = State.SUSPICIOUS
	suspicious_grace_ticks = 1


## Where it should look for `unit`, which it no longer sees: the last tile of its move since the end of the last
## tick that it saw (`Unit.moved_through`, a Dash included), then one more tile in the direction of that move, when
## it can walk there. `Grid.NO_CELL` when it saw none of the move.
func _last_seen_on_move(world: WorldView, unit: Unit) -> Vector2i:
	var path: Array[Vector2i] = unit.get_moved_through()
	var last: int = path.size() - 1
	for i in range(last, -1, -1):
		if not sees_unit_on(world, path[i]):
			continue
		if i == last:
			return path[i]
		var ahead := Vector2i(snap_cardinal(Vector2(path[last] - path[i])))
		var beyond: Vector2i = path[i] + ahead
		return beyond if world.map.can_move_between(path[i], beyond) else path[i]
	return Grid.NO_CELL


## Whether, after the `steps` it has left this turn toward its chase goal, it would see `target_cell`.
func _would_see_after(world: WorldView, target_cell: Vector2i, steps: int) -> bool:
	var path: Array[Vector2i] = world.planned_path(self, steps)
	var at: Vector2i = path[path.size() - 1]
	var looking: Vector2 = facing if path.size() < 2 else Vector2(at - path[path.size() - 2])
	return (
		Sight.sees(world.map, get_viewer(world).at(at, looking), target_cell)
		and not Sight.is_hidden_behind_low_cover(world.map, at, target_cell)
	)


## Next to a remembered cell where the target is not seen: if it can see that cell, the target is gone and the
## memory clears; if it is looking the other way, it keeps it, and its next turn is a turn toward the cell (`decide`).
func _check_remembered_cell(world: WorldView, remembered: Vector2i) -> Vector2i:
	if remembered == Grid.NO_CELL or (remembered != cell and not Grid.is_next_to(cell, remembered)):
		return remembered
	if remembered == cell or sees_cell(world, remembered):
		return Grid.NO_CELL
	return remembered
