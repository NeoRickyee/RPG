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
	var solid: Dictionary[Vector2i, bool] = world.blockers_for(self)
	if chases_her or _goal == world.protagonist.cell:
		solid.erase(world.protagonist.cell) # Going for her it shoves him aside; going for him it walks up to him
	var next: Vector2i = next_step_toward(world.map, _goal, solid)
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


## Next cell along a cardinal path to `goal` that avoids `solid_cells` (`cell` when there is none).
func next_step_toward(map: SimGridMap, goal: Vector2i, solid_cells: Dictionary[Vector2i, bool]) -> Vector2i:
	var path: Array[Vector2i] = map.get_grid_path(cell, goal, solid_cells, {}, 1.0, true)
	return path[1] if path.size() >= 2 else cell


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
## forgets it, and an ALERT enemy with nothing left to chase returns to its patrol.
func evaluate_vision(world: WorldView) -> VisionResult:
	var result := VisionResult.new()
	if not is_active() or world.is_engaged(self):
		return result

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


## The tile is inside its cone.
func _sees(world: WorldView, target_cell: Vector2i) -> bool:
	return Sight.is_cell_in_cone(world.map, cell, facing, target_cell, type.vision_tiles, world.balance.vision_cone_angle_deg)


## It sees him or her standing on that tile: inside its cone and not hidden behind low cover.
func _sees_unit_on(world: WorldView, target_cell: Vector2i) -> bool:
	return _sees(world, target_cell) and not Sight.is_hidden_behind_low_cover(world.map, cell, target_cell)


## Next to a remembered cell where the target is not seen: if it can see that cell, the target is gone and the
## memory clears; if it is looking the other way, it turns toward the cell and checks again next tick.
func _check_remembered_cell(world: WorldView, remembered: Vector2i) -> Vector2i:
	if remembered == Grid.NO_CELL or world.map.manhattan_distance(cell, remembered) > 1:
		return remembered
	if remembered == cell or _sees(world, remembered):
		return Grid.NO_CELL
	face_toward_cell(remembered)
	return remembered
