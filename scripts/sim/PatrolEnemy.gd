class_name PatrolEnemy
extends Enemy
## Standard patrol enemy: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)`.
## It decides where to go; `CombatSim` moves it (knock-aside, contact, fights and pins live there).


## Result of one sight check.
class VisionResult:
	var spotted: bool = false
	var transitioned_to_alert: bool = false
	var target_cell: Vector2i = Vector2i(-1, -1)
	var target_is_heroine: bool = false


var patrol_waypoints: Array[Vector2i] = []
var current_waypoint_index: int = 0
var suspicious_grace_ticks: int = 0


func _init(
	p_id: StringName = &"enemy_01",
	p_start_cell: Vector2i = Vector2i(10, 7),
	p_facing: Vector2 = Vector2.LEFT,
	p_waypoints: Array[Vector2i] = []
) -> void:
	enemy_id = p_id
	cell = p_start_cell
	facing = p_facing.normalized() if p_facing.length_squared() > 0.01 else Vector2.LEFT
	patrol_waypoints = p_waypoints.duplicate()
	if patrol_waypoints.is_empty():
		patrol_waypoints.append(cell)


func apply_type_stats(balance: BalanceConfig) -> void:
	max_hp = balance.patrol_enemy_hp
	hp = max_hp
	attack_mana_cost = balance.patrol_enemy_attack_mana_cost


## The patrol intention path (starting with `cell`), shown under light.
func get_intent_preview_cells(map: SimGridMap, steps: int, heroine_is_pinned: bool = false) -> Array[Vector2i]:
	var preview: Array[Vector2i] = [cell]
	if not is_active() or state == State.SUSPICIOUS or is_engaged():
		return preview
	var goal: Vector2i = _goal_without_side_effects(heroine_is_pinned)
	if goal == NO_CELL:
		return preview
	var path: Array[Vector2i] = map.get_grid_path(cell, goal, true)
	for i in range(1, mini(path.size(), steps + 1)):
		preview.append(path[i])
	return preview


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
			return investigate_target_cell if investigate_target_cell != NO_CELL else cell
		State.ALERT:
			return get_chase_goal(heroine_is_pinned)
	return cell


## Scent pulse from the heroine's aura. Unalerted enemies inside `aura_radius_tiles` start drifting toward her.
## Returns true when this pulse made the enemy pick up the scent (the sim then shows a fog ping).
func receive_mana_scent_pulse(map: SimGridMap, heroine_cell: Vector2i, aura_radius_tiles: float) -> bool:
	if not is_active() or is_alerted() or state == State.SUSPICIOUS:
		return false
	if aura_radius_tiles <= 0.01:
		if state == State.SCENT_DRIFT:
			state = State.PATROL
		return false
	if map.grid_distance(cell, heroine_cell) <= aura_radius_tiles + 0.01:
		state = State.SCENT_DRIFT
		investigate_target_cell = heroine_cell
		return true
	return false


## Sight check: first sighting freezes for one tick (`?`); still in sight next check -> `!` ALERT.
## Breaking sight during the grace tick downgrades to a quiet scent drift toward the last seen cell.
## Every sighting updates the enemy's memory; reaching a remembered cell and not seeing the target there
## forgets it, and an ALERT enemy with nothing left to chase returns to its patrol.
func evaluate_vision(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	units_are_crouching: bool,
	vision_range_tiles: float,
	cone_angle_deg: float
) -> VisionResult:
	var result := VisionResult.new()
	if not is_active() or is_engaged():
		return result

	var sees_protagonist: bool = map.is_cell_in_vision_cone(
		cell, facing, protagonist_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)
	var sees_heroine: bool = map.is_cell_in_vision_cone(
		cell, facing, heroine_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)
	if sees_heroine:
		last_seen_heroine_cell = heroine_cell
	else:
		last_seen_heroine_cell = _check_remembered_cell(map, last_seen_heroine_cell, vision_range_tiles, cone_angle_deg)
	if sees_protagonist:
		last_seen_protagonist_cell = protagonist_cell
	else:
		last_seen_protagonist_cell = _check_remembered_cell(map, last_seen_protagonist_cell, vision_range_tiles, cone_angle_deg)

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
	elif state == State.ALERT and last_seen_heroine_cell == NO_CELL and last_seen_protagonist_cell == NO_CELL:
		state = State.PATROL
		investigate_target_cell = NO_CELL
	return result


## Next to a remembered cell where the target is not seen: if it can see that cell, the target is gone and the
## memory clears; if it is looking the other way, it turns toward the cell and checks again next tick.
func _check_remembered_cell(map: SimGridMap, remembered: Vector2i, vision_range_tiles: float, cone_angle_deg: float) -> Vector2i:
	if remembered == NO_CELL or map.manhattan_distance(cell, remembered) > 1:
		return remembered
	if remembered == cell or map.is_cell_in_vision_cone(cell, facing, remembered, vision_range_tiles, cone_angle_deg, false, false):
		return NO_CELL
	face_toward_cell(remembered)
	return remembered


## Picks this action's destination and applies the state changes that come with deciding.
## Returns `NO_CELL` when it should stay put. Frozen and engaged enemies never move.
func decide_goal(heroine_is_pinned: bool, aura_is_suppressed: bool) -> Vector2i:
	if not is_active() or state == State.SUSPICIOUS or is_engaged():
		return NO_CELL
	if state == State.SCENT_DRIFT and aura_is_suppressed:
		state = State.PATROL # Aura at 0 (`[Hold Close]`): the trail is lost
		investigate_target_cell = NO_CELL
	if state == State.PATROL and patrol_waypoints.size() > 1:
		if cell == patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]:
			current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
	var goal: Vector2i = _goal_without_side_effects(heroine_is_pinned)
	return goal if goal != cell else NO_CELL


## Standing in fire: pick the reachable non-burning cell with the shortest path, post it on the squad
## blackboard (`KEY_FIRE_ESCAPE_TARGET`) and return the next step toward it (`cell` when trapped).
## Coordination between several burning enemies is reserved for later; they can read each other's posts.
func plan_fire_escape(map: SimGridMap, burning: Dictionary, solid_cells: Dictionary) -> Vector2i:
	var best_path: Array[Vector2i] = []
	var r: int = 1
	while best_path.is_empty() and r <= 4:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cand: Vector2i = cell + Vector2i(dx, dy)
				if burning.has(cand) or solid_cells.has(cand) or not map.is_walkable(cand):
					continue
				var path: Array[Vector2i] = map.get_grid_path_avoiding(cell, cand, solid_cells, {}, 1.0, false)
				if path.size() >= 2 and (best_path.is_empty() or path.size() < best_path.size()):
					best_path = path
		r += 1
	if best_path.is_empty():
		return cell
	if blackboard != null:
		blackboard.post(enemy_id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, best_path[best_path.size() - 1])
	return best_path[1]


## Next cell along a cardinal path to `goal` that avoids `solid_cells` (`cell` when there is none).
func next_step_toward(map: SimGridMap, goal: Vector2i, solid_cells: Dictionary) -> Vector2i:
	var path: Array[Vector2i] = map.get_grid_path_avoiding(cell, goal, solid_cells, {}, 1.0, true)
	return path[1] if path.size() >= 2 else cell


func move_to(next_cell: Vector2i) -> void:
	var step_dir := Vector2(next_cell - cell)
	if step_dir.length_squared() > 0.01:
		facing = snap_cardinal(step_dir)
	cell = next_cell


## Arrival bookkeeping after a move toward `goal`.
func after_move(goal: Vector2i) -> void:
	if state == State.PATROL and not patrol_waypoints.is_empty() and cell == goal:
		if patrol_waypoints.size() > 1:
			current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
			var next_wp: Vector2i = patrol_waypoints[current_waypoint_index]
			if next_wp != cell:
				facing = snap_cardinal(Vector2(next_wp - cell))
	elif state == State.SCENT_DRIFT and cell == goal:
		state = State.PATROL
		investigate_target_cell = NO_CELL
