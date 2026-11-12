class_name PatrolEnemy
extends RefCounted
## Standard Patrol Enemy AI State Machine (1x1 Logical Grid — *Invisible, Inc.* Baseline):
## States: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)` -> `PINNING` -> `INCAPACITATED`.
## Enforces Zero Knockback on Peak (incapacitates only the 1 enemy currently pinning the heroine).

enum State {
	PATROL = 0,
	SCENT_DRIFT = 1, ## `~` purple fog ping; drifts at half-speed (`200 Energy/tile`) toward scent origin
	SUSPICIOUS = 2, ## `?` 1-tick freeze grace window upon spotting target in 5-tile 145° cone
	ALERT = 3, ## `!` full chase (`80 Energy/tile`) and alerts allies within 8 tiles
	PINNING_HEROINE = 4, ## Actively pinning heroine in `OBSERVATION_LOOP`
	PINNING_PROTAGONIST = 5, ## Actively restraining protagonist in `RESCUE_AUTO_TICK`
	INCAPACITATED = 6, ## Overloaded by heroine Peak or defeated by `[F]` Dash-Assassination / melee
	HARD_FIGHT = 7, ## Locked in a multi-tick Hard Fight with the heroine after she self-unpinned
}

var enemy_id: StringName = &"enemy_01"
var cell: Vector2i = Vector2i(10, 7)
var facing: Vector2 = Vector2.LEFT
var state: State = State.PATROL

var patrol_waypoints: Array[Vector2i] = []
var current_waypoint_index: int = 0
var investigate_target_cell: Vector2i = Vector2i(-1, -1)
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


func is_active() -> bool:
	return state != State.INCAPACITATED


func is_alerted() -> bool:
	return (
		state == State.ALERT
		or state == State.PINNING_HEROINE
		or state == State.PINNING_PROTAGONIST
		or state == State.HARD_FIGHT
	)


## Returns the Action Energy cost per tile for `TickManager` based on current state.
func get_action_energy_cost(balance: BalanceConfig) -> int:
	if balance == null:
		return 100
	match state:
		State.SCENT_DRIFT:
			return balance.enemy_scent_drift_energy_cost # 200 Energy/tile (0.5x speed)
		State.ALERT:
			return balance.enemy_alert_chase_energy_cost # 80 Energy/tile (1.25x speed)
		_:
			return balance.enemy_patrol_energy_cost # 100 Energy/tile (1.0x speed)


## Returns the status badge text rendered above the graybox token (`""`, `"~"`, `"?"`, `"!"`, `"PIN"`, `"KO"`).
func get_status_badge() -> String:
	match state:
		State.SCENT_DRIFT:
			return "~"
		State.SUSPICIOUS:
			return "?"
		State.ALERT:
			return "!"
		State.PINNING_HEROINE, State.PINNING_PROTAGONIST:
			return "PIN"
		State.HARD_FIGHT:
			return "VS"
		State.INCAPACITATED:
			return "KO"
		_:
			return ""


## Computes the 3-tick floor patrol intention arrow path (`Array[Vector2i]`, starting with `cell`).
func get_intent_preview_cells(grid: TacticalGrid, steps: int = 3) -> Array[Vector2i]:
	var preview: Array[Vector2i] = [cell]
	if (
		not is_active()
		or state == State.SUSPICIOUS
		or state == State.PINNING_HEROINE
		or state == State.PINNING_PROTAGONIST
		or state == State.HARD_FIGHT
	):
		return preview

	var goal: Vector2i = cell
	if state == State.PATROL and not patrol_waypoints.is_empty():
		goal = patrol_waypoints[current_waypoint_index % patrol_waypoints.size()]
		if goal == cell and patrol_waypoints.size() > 1:
			goal = patrol_waypoints[(current_waypoint_index + 1) % patrol_waypoints.size()]
	elif investigate_target_cell.x >= 0:
		goal = investigate_target_cell

	var path: Array[Vector2i] = grid.get_grid_path(cell, goal, true)
	for i in range(1, mini(path.size(), steps + 1)):
		preview.append(path[i])
	return preview


## Scent Detection: Mana Scent Drift (`~` Icon).
## Called every 3 ticks when the heroine's cyan scent ring pulses.
## Unalerted enemies within `aura_scent_radius` switch to `SCENT_DRIFT` and emit a purple fog ping.
func receive_mana_scent_pulse(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	aura_radius_tiles: float
) -> bool:
	if not is_active() or is_alerted() or state == State.SUSPICIOUS:
		return false
	if aura_radius_tiles <= 0.01:
		if state == State.SCENT_DRIFT:
			state = State.PATROL
		return false

	var dist: float = grid.grid_distance(cell, heroine_cell)
	if dist <= aura_radius_tiles + 0.01:
		state = State.SCENT_DRIFT
		investigate_target_cell = heroine_cell
		grid.add_fog_echo_ping(cell, Color("#D500F9"), "~", 2)
		return true
	return false


## Sight Detection: Visual Sight Lock (`?` 1-tick freeze grace window -> `!` Full Alert).
## Note: In `PASSIVE_FOLLOW`, enemy vision cones check the lead protagonist cell (or heroine if closer/exposed).
func evaluate_vision(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	units_are_crouching: bool,
	vision_range_tiles: float = 5.0,
	cone_angle_deg: float = 145.0
) -> Dictionary:
	if (
		not is_active()
		or state == State.PINNING_HEROINE
		or state == State.PINNING_PROTAGONIST
		or state == State.HARD_FIGHT
	):
		return {"spotted": false, "transitioned_to_alert": false}

	var sees_protagonist: bool = grid.is_cell_in_vision_cone(
		cell, facing, protagonist_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)
	var sees_heroine: bool = grid.is_cell_in_vision_cone(
		cell, facing, heroine_cell, vision_range_tiles, cone_angle_deg, false, units_are_crouching
	)

	var seen_cell: Vector2i = Vector2i(-1, -1)
	if sees_heroine:
		seen_cell = heroine_cell
	elif sees_protagonist:
		seen_cell = protagonist_cell

	if seen_cell.x >= 0:
		investigate_target_cell = seen_cell
		facing = _snap_cardinal(Vector2(seen_cell - cell))
		if state == State.SUSPICIOUS:
			# Remained in sight after the 1-tick `?` grace window -> Escalate to `!` ALERT!
			state = State.ALERT
			return {"spotted": true, "transitioned_to_alert": true, "target_cell": seen_cell}
		elif state != State.ALERT:
			# First tick entering cone -> 1-tick `?` freeze grace window!
			state = State.SUSPICIOUS
			suspicious_grace_ticks = 1
			return {"spotted": true, "transitioned_to_alert": false, "target_cell": seen_cell}
		return {"spotted": true, "transitioned_to_alert": false, "target_cell": seen_cell}
	else:
		if state == State.SUSPICIOUS:
			# Target stepped behind a pillar/low-cover within the 1-tick grace window!
			# Downgrade to quiet single-cell check (`SCENT_DRIFT` toward last seen cell) instead of `!` alarm.
			state = State.SCENT_DRIFT
			suspicious_grace_ticks = 0
		return {"spotted": false, "transitioned_to_alert": false}


## Executes 1 movement/combat action when `TickManager` grants sufficient energy.
func execute_tick_action(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	aura_is_suppressed: bool
) -> void:
	if not is_active():
		return

	if state == State.SUSPICIOUS or state == State.HARD_FIGHT:
		# Freezes in place during the 1-tick `?` window, or while locked in a Hard Fight
		return

	if state == State.PINNING_HEROINE:
		if cell == heroine_cell:
			return
		# Safety guard: if no longer on heroine's cell, resume ALERT chase!
		state = State.ALERT

	if state == State.PINNING_PROTAGONIST:
		if cell == protagonist_cell:
			return
		state = State.ALERT

	if state == State.SCENT_DRIFT and aura_is_suppressed:
		# When player holds `[Hold Her Close / Suppress Aura]` (`aura_scent_radius == 0`),
		# enemy loses the scent trail and returns to routine patrol!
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
			# Alerted enemies pursue the heroine (the mana source)
			goal_cell = heroine_cell
			investigate_target_cell = goal_cell

	var blocked_for_enemy: Dictionary = {}
	if protagonist_cell != cell and protagonist_cell != goal_cell:
		blocked_for_enemy[protagonist_cell] = true
	var path: Array[Vector2i] = grid.get_grid_path_avoiding(cell, goal_cell, blocked_for_enemy, {}, 1.0, true)
	if path.size() >= 2:
		var next_cell: Vector2i = path[1]
		if next_cell != protagonist_cell:
			var step_dir := Vector2(next_cell - cell)
			if step_dir.length_squared() > 0.01:
				facing = _snap_cardinal(step_dir)
			cell = next_cell

	# Check arrival at waypoint or investigation cell
	if state == State.PATROL and not patrol_waypoints.is_empty() and cell == goal_cell:
		if patrol_waypoints.size() > 1:
			current_waypoint_index = (current_waypoint_index + 1) % patrol_waypoints.size()
			var next_wp: Vector2i = patrol_waypoints[current_waypoint_index]
			if next_wp != cell:
				facing = _snap_cardinal(Vector2(next_wp - cell))
	elif state == State.SCENT_DRIFT and cell == goal_cell:
		state = State.PATROL
		investigate_target_cell = Vector2i(-1, -1)


func incapacitate() -> void:
	state = State.INCAPACITATED


func _snap_cardinal(dir: Vector2) -> Vector2:
	if absf(dir.x) >= absf(dir.y):
		return Vector2.RIGHT if dir.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if dir.y >= 0.0 else Vector2.UP
