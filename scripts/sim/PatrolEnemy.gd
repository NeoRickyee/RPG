class_name PatrolEnemy
extends Enemy
## Standard patrol enemy: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)`.
## Pinning, Hard Fights and incapacitation are applied by `CombatSim` / `PinSystem`.


## Result of one sight check.
class VisionResult:
	var spotted: bool = false
	var transitioned_to_alert: bool = false
	var target_cell: Vector2i = Vector2i(-1, -1)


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


## The 3-tick patrol intention path (starting with `cell`), shown under camera light.
func get_intent_preview_cells(map: SimGridMap, steps: int) -> Array[Vector2i]:
	var preview: Array[Vector2i] = [cell]
	if not is_active() or state == State.SUSPICIOUS or is_pinning() or state == State.HARD_FIGHT:
		return preview

	var goal: Vector2i = cell
	if state == State.PATROL and not patrol_waypoints.is_empty():
		goal = patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]
		if goal == cell and patrol_waypoints.size() > 1:
			goal = patrol_waypoints[(current_waypoint_index + 1) % patrol_waypoints.size()]
	elif investigate_target_cell.x >= 0:
		goal = investigate_target_cell

	var path: Array[Vector2i] = map.get_grid_path(cell, goal, true)
	for i in range(1, mini(path.size(), steps + 1)):
		preview.append(path[i])
	return preview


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
func evaluate_vision(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	units_are_crouching: bool,
	vision_range_tiles: float,
	cone_angle_deg: float
) -> VisionResult:
	var result := VisionResult.new()
	if not is_active() or is_pinning() or state == State.HARD_FIGHT:
		return result

	var sees_protagonist: bool = map.is_cell_in_vision_cone(
		cell, facing, protagonist_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)
	var sees_heroine: bool = map.is_cell_in_vision_cone(
		cell, facing, heroine_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)

	var seen_cell: Vector2i = Vector2i(-1, -1)
	if sees_heroine:
		seen_cell = heroine_cell
	elif sees_protagonist:
		seen_cell = protagonist_cell

	if seen_cell.x >= 0:
		result.spotted = true
		result.target_cell = seen_cell
		investigate_target_cell = seen_cell
		facing = snap_cardinal(Vector2(seen_cell - cell))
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
	return result


## One movement action, granted by the energy accumulator.
func execute_tick_action(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	aura_is_suppressed: bool
) -> void:
	if not is_active():
		return
	if state == State.SUSPICIOUS or state == State.HARD_FIGHT:
		return # Frozen during the `?` grace tick or while locked in a Hard Fight

	if state == State.PINNING_HEROINE:
		if cell == heroine_cell:
			return
		state = State.ALERT # No longer on her cell: resume the chase
	if state == State.PINNING_PROTAGONIST:
		if cell == protagonist_cell:
			return
		state = State.ALERT

	if state == State.SCENT_DRIFT and aura_is_suppressed:
		# Aura at 0 (`[Hold Close]`): the trail is lost.
		state = State.PATROL
		investigate_target_cell = Vector2i(-1, -1)

	var goal_cell: Vector2i = cell
	match state:
		State.PATROL:
			if not patrol_waypoints.is_empty():
				goal_cell = patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]
				if cell == goal_cell and patrol_waypoints.size() > 1:
					current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
					goal_cell = patrol_waypoints[current_waypoint_index]
		State.SCENT_DRIFT:
			goal_cell = investigate_target_cell if investigate_target_cell.x >= 0 else cell
		State.ALERT:
			goal_cell = heroine_cell # Alerted enemies chase the mana source
			investigate_target_cell = goal_cell

	var blocked_for_enemy: Dictionary = {}
	if protagonist_cell != cell and protagonist_cell != goal_cell:
		blocked_for_enemy[protagonist_cell] = true
	var path: Array[Vector2i] = map.get_grid_path_avoiding(cell, goal_cell, blocked_for_enemy, {}, 1.0, true)
	if path.size() >= 2:
		var next_cell: Vector2i = path[1]
		if next_cell != protagonist_cell:
			var step_dir := Vector2(next_cell - cell)
			if step_dir.length_squared() > 0.01:
				facing = snap_cardinal(step_dir)
			cell = next_cell

	if state == State.PATROL and not patrol_waypoints.is_empty() and cell == goal_cell:
		if patrol_waypoints.size() > 1:
			current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
			var next_wp: Vector2i = patrol_waypoints[current_waypoint_index]
			if next_wp != cell:
				facing = snap_cardinal(Vector2(next_wp - cell))
	elif state == State.SCENT_DRIFT and cell == goal_cell:
		state = State.PATROL
		investigate_target_cell = Vector2i(-1, -1)
