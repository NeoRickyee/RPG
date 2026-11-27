class_name PatrolEnemy
extends Enemy
## Standard patrol enemy: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)`.
## It decides where to step; `CombatSim` moves it (knock-aside, contact, fights and pins live there).

## The kind an enemy built without a type is (`EnemyTypes.PATROL`). Loaded when needed: the type file names this
## script as its behaviour, so the script cannot preload the file.
const DEFAULT_TYPE_PATH: String = "res://data/enemies/patrol.tres"

var patrol_waypoints: Array[Vector2i] = []
var current_waypoint_index: int = 0
var suspicious_grace_ticks: int = 0
## Where the step it last decided on is heading (`Grid.NO_CELL` while running out of fire).
var _goal: Vector2i = Grid.NO_CELL
## A look between its steps froze it on `?` this tick, so the look at the end of the tick does not also raise `!`.
var _froze_mid_tick: bool = false


func _init(
	p_id: StringName = &"enemy_01",
	p_start_cell: Vector2i = Vector2i(10, 7),
	p_facing: Vector2 = Vector2.LEFT,
	p_waypoints: Array[Vector2i] = [],
	p_type: EnemyType = null
) -> void:
	enemy_id = p_id
	type = p_type if p_type != null else load(DEFAULT_TYPE_PATH) as EnemyType
	cell = p_start_cell
	facing = p_facing.normalized() if p_facing.length_squared() > 0.01 else Vector2.LEFT
	patrol_waypoints = p_waypoints.duplicate()
	if patrol_waypoints.is_empty():
		patrol_waypoints.append(cell)


# ==============================================================================
# Deciding
# ==============================================================================

## One action: run out of fire, or take a step toward the current goal (patrol waypoint, scent origin or the
## last place it saw its target). Returns null when it stays where it is; `CombatSim` checks contact either way.
func decide(world: WorldView) -> Action:
	if not is_active():
		return null
	if world.is_burning(cell) and not world.pins.is_pinner(self):
		return _decide_fire_escape(world)
	if world.is_engaged(self):
		return WaitAction.new()
	if blackboard != null:
		blackboard.clear_post(enemy_id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	var heroine_is_pinned: bool = world.pins.is_heroine_pinned()
	_goal = decide_goal(heroine_is_pinned, world.body.aura_scent_radius <= 0.01)
	if _goal == Grid.NO_CELL:
		return null
	var chases_her: bool = state == State.ALERT and select_chase_target(heroine_is_pinned) == ChaseTarget.HEROINE
	var solid: Dictionary[Vector2i, bool] = _blockers(world, chases_her)
	var keep_in_view: bool = state == State.ALERT
	var next: Vector2i = _step_toward(world, cell, _goal, solid, keep_in_view)
	if next == cell or next == world.heroine.cell:
		return null
	if next == world.protagonist.cell and not chases_her:
		return null
	return StepAction.new(next)


## Picks this action's destination and applies the state changes that come with deciding.
## Returns `Grid.NO_CELL` when it should stay put (a frozen `?` enemy never moves).
func decide_goal(heroine_is_pinned: bool, aura_is_suppressed: bool) -> Vector2i:
	if not is_active() or state == State.SUSPICIOUS:
		return Grid.NO_CELL
	if state == State.SCENT_DRIFT and aura_is_suppressed:
		state = State.PATROL # Aura at 0 (`[Hold Close]`): the trail is lost
		investigate_target_cell = Grid.NO_CELL
	if state == State.PATROL and patrol_waypoints.size() > 1:
		if cell == patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]:
			current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
	var goal: Vector2i = _goal_without_side_effects(heroine_is_pinned)
	return goal if goal != cell else Grid.NO_CELL


func _goal_without_side_effects(heroine_is_pinned: bool) -> Vector2i:
	match state:
		State.PATROL:
			if patrol_waypoints.is_empty():
				return cell
			var goal: Vector2i = patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]
			if goal == cell and patrol_waypoints.size() > 1:
				goal = patrol_waypoints[(current_waypoint_index + 1) % patrol_waypoints.size()]
			return goal
		State.SCENT_DRIFT:
			return investigate_target_cell if investigate_target_cell != Grid.NO_CELL else cell
		State.ALERT:
			return get_chase_goal(heroine_is_pinned)
	return cell


## Standing in fire: it drops whatever it was doing (a fight included), picks the reachable non-burning cell
## with the shortest path, posts it on the squad blackboard (`KEY_FIRE_ESCAPE_TARGET`) and steps toward it;
## trapped, it stays where it is. Coordination between several burning enemies is reserved for later; they can
## read each other's posts.
func _decide_fire_escape(world: WorldView) -> Action:
	_goal = Grid.NO_CELL
	var path: Array[Vector2i] = world.map.find_path_out_of(cell, world.get_burning_cells(), world.blockers_for(self, false))
	if path.is_empty():
		return StepAction.new(cell, true)
	if blackboard != null:
		blackboard.post(enemy_id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, path[path.size() - 1])
	return StepAction.new(path[1], true)


## What blocks its steps: every other unit, except him when it goes for her (it shoves him aside) or for him (it
## walks up to him).
func _blockers(world: WorldView, chases_her: bool) -> Dictionary[Vector2i, bool]:
	var solid: Dictionary[Vector2i, bool] = world.blockers_for(self)
	if chases_her or _goal == world.protagonist.cell:
		solid.erase(world.protagonist.cell)
	return solid


## Next cell from `from_cell` along a cardinal path to `goal` that avoids `solid_cells` (`from_cell` when there is
## none). With `keep_in_view`, of the steps that bring it equally close, it takes one after which `goal` is inside
## the cone it then faces (a chaser keeping its target in sight, stealth.md), the shortest path's own step first.
func _step_toward(
	world: WorldView, from_cell: Vector2i, goal: Vector2i, solid_cells: Dictionary[Vector2i, bool], keep_in_view: bool
) -> Vector2i:
	var map: SimGridMap = world.map
	var path: Array[Vector2i] = map.get_grid_path(from_cell, goal, solid_cells, {}, 1.0, true)
	if path.size() < 2:
		return from_cell
	if not keep_in_view or _faces_into_view(world, from_cell, path[1], goal):
		return path[1]
	for d: Vector2i in Grid.CARDINALS:
		var option: Vector2i = from_cell + d
		if option == path[1] or solid_cells.has(option) or not map.can_move_between(from_cell, option):
			continue
		var rest: Array[Vector2i] = map.get_grid_path(option, goal, solid_cells, {}, 1.0, true)
		if rest.size() == path.size() - 1 and rest[rest.size() - 1] == path[path.size() - 1]:
			if _faces_into_view(world, from_cell, option, goal):
				return option
	return path[1]


## After a step from `from_cell` onto `to_cell` (facing the step), `target_cell` is inside its cone.
func _faces_into_view(world: WorldView, from_cell: Vector2i, to_cell: Vector2i, target_cell: Vector2i) -> bool:
	return Sight.is_cell_in_cone(
		world.map, to_cell, Vector2(to_cell - from_cell), target_cell, type.vision_tiles, world.balance.vision_cone_angle_deg
	)


## The step, then the arrival bookkeeping: a patrol turns to its next waypoint, a drift that reached the
## scent origin goes back to patrolling.
func step_to(to_cell: Vector2i) -> void:
	super(to_cell)
	if cell != _goal:
		return
	if state == State.PATROL and patrol_waypoints.size() > 1:
		current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
		var next_wp: Vector2i = patrol_waypoints[current_waypoint_index]
		if next_wp != cell:
			facing = snap_cardinal(Vector2(next_wp - cell))
	elif state == State.SCENT_DRIFT:
		state = State.PATROL
		investigate_target_cell = Grid.NO_CELL


## The patrol intention path (starting with `cell`), shown under light.
func get_intent_preview_cells(world: WorldView, steps: int) -> Array[Vector2i]:
	var preview: Array[Vector2i] = [cell]
	if not is_active() or state == State.SUSPICIOUS or world.is_engaged(self):
		return preview
	var goal: Vector2i = _goal_without_side_effects(world.pins.is_heroine_pinned())
	if goal == Grid.NO_CELL:
		return preview
	var path: Array[Vector2i] = world.map.get_grid_path(cell, goal)
	for i in range(1, mini(path.size(), steps + 1)):
		preview.append(path[i])
	return preview


# ==============================================================================
# Sensing
# ==============================================================================

## Unalerted enemies inside her aura radius start drifting toward her.
func receive_mana_scent_pulse(world: WorldView) -> bool:
	if not is_active() or is_alerted() or state == State.SUSPICIOUS:
		return false
	var aura_radius_tiles: float = world.body.aura_scent_radius
	if aura_radius_tiles <= 0.01:
		if state == State.SCENT_DRIFT:
			state = State.PATROL
		return false
	if Grid.within(cell, world.heroine.cell, aura_radius_tiles):
		state = State.SCENT_DRIFT
		investigate_target_cell = world.heroine.cell
		return true
	return false


## Sight check: first sighting freezes for one tick (`?`); still in sight next check -> `!` ALERT.
## Breaking sight during the grace tick downgrades to a quiet scent drift toward the last seen cell.
## Every sighting updates the enemy's memory; reaching a remembered cell and not seeing the target there
## forgets it, and an ALERT enemy with nothing left to chase returns to its patrol. A chaser that sees someone new
## freezes on `?` for them (`_new_target`).
func evaluate_vision(world: WorldView) -> VisionResult:
	var result := VisionResult.new()
	if not is_active() or world.is_engaged(self):
		return result

	var heroine_is_pinned: bool = world.pins.is_heroine_pinned()
	var chasing: ChaseTarget = select_chase_target(heroine_is_pinned) if state == State.ALERT else ChaseTarget.NONE
	var protagonist_cell: Vector2i = world.protagonist.cell
	var heroine_cell: Vector2i = world.heroine.cell
	var sees_protagonist: bool = _sees_unit_on(world, protagonist_cell)
	var sees_heroine: bool = _sees_unit_on(world, heroine_cell)
	if sees_heroine:
		last_seen_heroine_cell = heroine_cell
	else:
		last_seen_heroine_cell = _check_remembered_cell(world, last_seen_heroine_cell)
	if sees_protagonist:
		last_seen_protagonist_cell = protagonist_cell
	else:
		last_seen_protagonist_cell = _check_remembered_cell(world, last_seen_protagonist_cell)

	if _froze_mid_tick:
		_froze_mid_tick = false # The freeze it began during its turn holds through the next tick
		return result

	var lost: bool = not (sees_heroine if chasing == ChaseTarget.HEROINE else sees_protagonist)
	var noticed: ChaseTarget = _new_target(chasing, sees_heroine, sees_protagonist, heroine_is_pinned, lost)
	if noticed != ChaseTarget.NONE:
		_freeze_on(world, noticed)
		result.spotted = true
		result.target_is_heroine = noticed == ChaseTarget.HEROINE
		result.target_cell = heroine_cell if result.target_is_heroine else protagonist_cell
		facing = snap_cardinal(Vector2(result.target_cell - cell))
		return result

	if sees_heroine or sees_protagonist:
		result.spotted = true
		result.target_is_heroine = sees_heroine
		result.target_cell = heroine_cell if sees_heroine else protagonist_cell
		investigate_target_cell = result.target_cell
		facing = snap_cardinal(Vector2(result.target_cell - cell))
		if state == State.SUSPICIOUS:
			state = State.ALERT
			result.transitioned_to_alert = true
		elif state != State.ALERT:
			state = State.SUSPICIOUS
			suspicious_grace_ticks = 1
		return result

	if state == State.SUSPICIOUS:
		state = State.SCENT_DRIFT
		suspicious_grace_ticks = 0
	elif state == State.ALERT and last_seen_heroine_cell == Grid.NO_CELL and last_seen_protagonist_cell == Grid.NO_CELL:
		state = State.PATROL
		investigate_target_cell = Grid.NO_CELL
	return result


## A look for its target before one of its actions (`Enemy.look_mid_turn`). Seeing its target, it knows where the
## target stands. Not seeing it before its first action, it takes the last tile of the target's move it saw, plus
## one step in that move's direction (`_last_seen_on_move`). It freezes on `?` for someone new, dropping the rest of
## its turn: the free heroine while it is after him, or him once it has lost her, meaning it does not see her now
## and will not at the end of the steps it has left this turn.
func look_mid_turn(world: WorldView, steps_left: int, first: bool) -> bool:
	if not is_alerted() or world.is_engaged(self) or world.is_burning(cell):
		return false
	var heroine_is_pinned: bool = world.pins.is_heroine_pinned()
	var chasing: ChaseTarget = select_chase_target(heroine_is_pinned)
	if chasing == ChaseTarget.NONE:
		return false
	var chases_her: bool = chasing == ChaseTarget.HEROINE
	var chased: Unit = world.heroine if chases_her else world.protagonist
	var sees_heroine: bool = _sees_unit_on(world, world.heroine.cell)
	var sees_protagonist: bool = _sees_unit_on(world, world.protagonist.cell)
	var sees_chased: bool = sees_heroine if chases_her else sees_protagonist
	if sees_chased:
		remember_sighting(chased.cell, chases_her)
	elif first:
		var known: Vector2i = _last_seen_on_move(world, chased)
		if known != Grid.NO_CELL:
			remember_sighting(known, chases_her)
	var lost: bool = (
		not sees_chased
		and chases_her
		and sees_protagonist
		and not _would_see_after(world, chased.cell, steps_left, chases_her)
	)
	var noticed: ChaseTarget = _new_target(chasing, sees_heroine, sees_protagonist, heroine_is_pinned, lost)
	if noticed == ChaseTarget.NONE:
		return false
	_freeze_on(world, noticed)
	_froze_mid_tick = true
	return true


## Who a chaser freezes on `?` for (stealth.md, A new target): the free heroine when it is after him, since she
## takes priority; him when it has `lost` her.
static func _new_target(
	chasing: ChaseTarget, sees_heroine: bool, sees_protagonist: bool, heroine_is_pinned: bool, lost: bool
) -> ChaseTarget:
	if chasing == ChaseTarget.PROTAGONIST and sees_heroine and not heroine_is_pinned:
		return ChaseTarget.HEROINE
	if chasing == ChaseTarget.HEROINE and lost and sees_protagonist:
		return ChaseTarget.PROTAGONIST
	return ChaseTarget.NONE


## Freezes on `?` for `who`, remembering where they stand. Turning to him means it has given up on her.
func _freeze_on(world: WorldView, who: ChaseTarget) -> void:
	var on_heroine: bool = who == ChaseTarget.HEROINE
	var seen_cell: Vector2i = world.heroine.cell if on_heroine else world.protagonist.cell
	remember_sighting(seen_cell, on_heroine)
	if not on_heroine:
		last_seen_heroine_cell = Grid.NO_CELL
	investigate_target_cell = seen_cell
	state = State.SUSPICIOUS
	suspicious_grace_ticks = 1


## Where it should look for `unit`, which it no longer sees: the last tile of its move since the end of the last
## tick that it saw (`Unit.moved_through`, a Dash included), then one more tile in the direction of that move, when
## it can walk there. `Grid.NO_CELL` when it saw none of the move.
func _last_seen_on_move(world: WorldView, unit: Unit) -> Vector2i:
	var path: Array[Vector2i] = unit.get_moved_through()
	var last: int = path.size() - 1
	for i in range(last, -1, -1):
		if not _sees_unit_on(world, path[i]):
			continue
		if i == last:
			return path[i]
		var ahead := Vector2i(snap_cardinal(Vector2(path[last] - path[i])))
		var beyond: Vector2i = path[i] + ahead
		return beyond if world.map.can_move_between(path[i], beyond) else path[i]
	return Grid.NO_CELL


## Whether, after the `steps` it has left this turn toward its chase goal, it would see `target_cell`.
func _would_see_after(world: WorldView, target_cell: Vector2i, steps: int, chases_her: bool) -> bool:
	var goal: Vector2i = get_chase_goal(world.pins.is_heroine_pinned())
	var solid: Dictionary[Vector2i, bool] = _blockers(world, chases_her)
	var at: Vector2i = cell
	var looking: Vector2 = facing
	for _i in range(steps):
		var next: Vector2i = _step_toward(world, at, goal, solid, true)
		if next == at or next == world.heroine.cell:
			break
		looking = Vector2(next - at)
		at = next
	return (
		Sight.is_cell_in_cone(world.map, at, looking, target_cell, type.vision_tiles, world.balance.vision_cone_angle_deg)
		and not Sight.is_hidden_behind_low_cover(world.map, at, target_cell)
	)


## The tile is inside its cone.
func _sees(world: WorldView, target_cell: Vector2i) -> bool:
	return Sight.is_cell_in_cone(world.map, cell, facing, target_cell, type.vision_tiles, world.balance.vision_cone_angle_deg)


## It sees him or her standing on that tile: inside its cone and not hidden behind low cover.
func _sees_unit_on(world: WorldView, target_cell: Vector2i) -> bool:
	return _sees(world, target_cell) and not Sight.is_hidden_behind_low_cover(world.map, cell, target_cell)


## Next to a remembered cell where the target is not seen: if it can see that cell, the target is gone and the
## memory clears; if it is looking the other way, it turns toward the cell and checks again next tick.
func _check_remembered_cell(world: WorldView, remembered: Vector2i) -> Vector2i:
	if remembered == Grid.NO_CELL or (remembered != cell and not Grid.is_next_to(cell, remembered)):
		return remembered
	if remembered == cell or _sees(world, remembered):
		return Grid.NO_CELL
	face_toward_cell(remembered)
	return remembered
