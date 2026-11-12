class_name CompanionController
extends RefCounted
## Anti-Ashley Companion Leash (`PASSIVE_FOLLOW`), AStar Follow & Regroup AI,
## Periodic Line-of-Sight Glance & Visual Mode Switching (`[Q]`: `PASSIVE_FOLLOW` <-> `HOLD_COVER`),
## Synchronized Crouch (`[Ctrl / C]`), Close-Contact Aura Suppression (`[Hold Close]`),
## and Illuminated Dash-Assassination (`[F]`).

var _injected_game_state: GameStateBus = null

## Stored watch direction when the heroine is holding position (`HOLD_COVER`) or operating separately.
var heroine_watch_facing: Vector2 = Vector2.RIGHT
## True on ticks when the separated heroine shifts her vision cone to glance at the protagonist.
var is_glancing_at_protagonist: bool = false
## UI/telemetry feedback string for the most recent `[Q]` mode switch attempt.
var last_mode_feedback: String = "FOLLOWING"


func set_game_state_override(gs: GameStateBus) -> void:
	_injected_game_state = gs


func _gs() -> GameStateBus:
	if _injected_game_state != null:
		return _injected_game_state
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var node: Node = tree.root.get_node_or_null("GameState")
		if node is GameStateBus:
			return node as GameStateBus
	return null


## Synchronized Crouch Rule (Section 5.2 & 5.3):
## Pressing `[Ctrl / C]` toggles `is_crouching` for the protagonist (and synchronized heroine).
## Note: Crouching and standing use the same `aura_scent_radius` values.
func toggle_synchronized_crouch() -> bool:
	var gs: GameStateBus = _gs()
	if gs == null:
		return false
	gs.is_crouching = not gs.is_crouching
	gs._recalculate_invariant_and_telemetry()
	return gs.is_crouching


## Heroine movement cost for the 100-point accumulator:
## `PASSIVE_FOLLOW` regroups at `heroine_move_energy_cost` (1.25 tiles/tick);
## operating alone (`HOLD_COVER` / `AUTONOMOUS_PURGE`) she walks at `heroine_solo_energy_cost` (1.0 tile/tick).
## While weakened after a Peak, either cost is multiplied by `weakened_move_cost_multiplier`.
func get_heroine_move_energy_cost() -> int:
	var gs: GameStateBus = _gs()
	if gs == null:
		return 80
	var base: int = (
		gs.balance.heroine_move_energy_cost
		if gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW
		else gs.balance.heroine_solo_energy_cost
	)
	return int(roundf(float(base) * gs.get_heroine_move_cost_multiplier()))


## Returns the heroine's current vision cone range in logical tiles (`6.0` standing, `3.5` crouching).
func get_heroine_vision_range() -> float:
	var gs: GameStateBus = _gs()
	if gs == null:
		return 6.0
	return (
		gs.balance.player_vision_crouching_tiles
		if gs.is_crouching
		else gs.balance.player_vision_standing_tiles
	)


## Checks whether the heroine can currently see the protagonist (either adjacent `<= 1.5 tiles`
## or inside her active `145°` vision cone with unobstructed Line of Sight).
func can_heroine_see_protagonist(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	heroine_facing: Vector2
) -> bool:
	if grid == null:
		return false
	if grid.grid_distance(protagonist_cell, heroine_cell) <= 1.5:
		return true
	var gs: GameStateBus = _gs()
	var is_crouching: bool = gs.is_crouching if gs != null else false
	var v_range: float = get_heroine_vision_range()
	var cone_deg: float = gs.balance.vision_cone_angle_deg if gs != null else 145.0
	return grid.is_cell_in_vision_cone(
		heroine_cell,
		heroine_facing,
		protagonist_cell,
		v_range,
		cone_deg,
		is_crouching,
		is_crouching
	)


## Line-of-Sight Mode Switch Rule:
## The player can only change the heroine's mode (`PASSIVE_FOLLOW` <-> `HOLD_COVER`) if:
## 1. She is not pinned (`not is_heroine_pinned`) and not in `recovery_cooldown`, AND
## 2. The heroine can currently see the protagonist (`can_heroine_see_protagonist`).
func try_toggle_heroine_mode(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	heroine_facing: Vector2,
	is_heroine_pinned: bool = false
) -> Dictionary:
	var gs: GameStateBus = _gs()
	if gs == null:
		return {"changed": false, "reason": "NO_STATE"}
	if is_heroine_pinned or gs.recovery_cooldown > 0:
		last_mode_feedback = "BLOCKED (HEROINE PINNED/DEPLETED)"
		return {"changed": false, "reason": "HEROINE_IMMOBILIZED"}

	if not can_heroine_see_protagonist(grid, protagonist_cell, heroine_cell, heroine_facing):
		last_mode_feedback = "BLOCKED (OUT OF HEROINE SIGHT)"
		return {"changed": false, "reason": "OUT_OF_HEROINE_SIGHT"}

	if gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW:
		gs.heroine_stance = GameStateBus.HeroineStance.HOLD_COVER
		heroine_watch_facing = heroine_facing.normalized() if heroine_facing.length_squared() > 0.01 else Vector2.RIGHT
		is_glancing_at_protagonist = false
		last_mode_feedback = "HOLD_COVER (SEPARATE)"
	else:
		gs.heroine_stance = GameStateBus.HeroineStance.PASSIVE_FOLLOW
		is_glancing_at_protagonist = false
		last_mode_feedback = "PASSIVE_FOLLOW (REGROUPING)"

	return {"changed": true, "stance": gs.heroine_stance}


## Periodic Line-of-Sight Glance when Operating Separately:
## When the heroine is operating separately (`HOLD_COVER` or separated by `> 1.5 tiles`),
## every `heroine_glance_interval_ticks` (default 3 ticks), if the protagonist is within her
## vision range and has unobstructed Line of Sight (`grid.has_line_of_sight`), she shifts her
## vision cone toward the protagonist for that tick so the player can signal a mode change.
func evaluate_periodic_glance_facing(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	current_heroine_facing: Vector2,
	tick_index: int,
	is_heroine_pinned: bool = false
) -> Vector2:
	var gs: GameStateBus = _gs()
	if grid == null or is_heroine_pinned or (gs != null and gs.recovery_cooldown > 0):
		is_glancing_at_protagonist = false
		return current_heroine_facing

	var is_separate: bool = (
		(gs != null and gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW)
		or grid.grid_distance(protagonist_cell, heroine_cell) > 1.5
	)
	if not is_separate:
		is_glancing_at_protagonist = false
		heroine_watch_facing = current_heroine_facing
		return current_heroine_facing

	var interval: int = gs.balance.heroine_glance_interval_ticks if gs != null else 3
	var is_crouching: bool = gs.is_crouching if gs != null else false
	var v_range: float = get_heroine_vision_range()

	if interval > 0 and tick_index > 0 and (tick_index % interval == 0):
		var dist: float = grid.grid_distance(heroine_cell, protagonist_cell)
		if dist <= v_range + 0.01 and grid.has_line_of_sight(heroine_cell, protagonist_cell, is_crouching, is_crouching):
			var dir_to_player := Vector2(protagonist_cell - heroine_cell)
			if dir_to_player.length_squared() > 0.01:
				is_glancing_at_protagonist = true
				return dir_to_player.normalized()

	is_glancing_at_protagonist = false
	if gs != null and gs.heroine_stance == GameStateBus.HeroineStance.HOLD_COVER:
		return heroine_watch_facing
	return current_heroine_facing


## Evaluates whether the protagonist and heroine are positioned to execute `[Hold Close / Suppress Aura]`:
## Must be on the same or cardinal-adjacent cell (`distance <= 1.5 tiles`) and at least one unit is adjacent to cover.
func can_hold_close(grid: TacticalGrid, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	if grid == null:
		return false
	if grid.grid_distance(protagonist_cell, heroine_cell) > 1.5:
		return false
	return grid.is_adjacent_to_cover(protagonist_cell) or grid.is_adjacent_to_cover(heroine_cell)


## Toggles `[Hold Her Close / Suppress Aura]` (`[E]`):
## Drops `aura_scent_radius` to `0.0` immediately while raising `instability_gauge` by `+2.5/tick`
## and returning the `12px` sub-tile embrace offset vector toward the heroine.
func set_hold_close(
	enabled: bool,
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i
) -> Vector2:
	var gs: GameStateBus = _gs()
	if gs == null:
		return Vector2.ZERO

	if enabled and not can_hold_close(grid, protagonist_cell, heroine_cell):
		gs.is_holding_close = false
		gs._recalculate_invariant_and_telemetry()
		return Vector2.ZERO

	gs.is_holding_close = enabled
	gs._recalculate_invariant_and_telemetry()
	if not enabled:
		return Vector2.ZERO

	var dir: Vector2 = Vector2(heroine_cell - protagonist_cell)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	return dir.normalized() * 12.0


## Resolves a protagonist cardinal step (`move_delta`) with Anti-Ashley doorway cell-swapping
## and smooth 1-tile `PASSIVE_FOLLOW` stepping (never teleports across multiple tiles!):
## - When already adjacent (`manhattan_distance == 1`) in `PASSIVE_FOLLOW`, the heroine steps 1 tile
##   into `protagonist_cell` on every step so she never falls behind or teleports.
## - When separated (`manhattan_distance > 1`) in `PASSIVE_FOLLOW`, `step_heroine_follow_ai` moves her
##   1 tile per tick along `AStarGrid2D` toward the protagonist.
func resolve_protagonist_step(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	move_delta: Vector2i,
	blocked_enemy_cells: Dictionary = {},
	is_heroine_pinned: bool = false
) -> Dictionary:
	var target_cell: Vector2i = protagonist_cell + move_delta
	if not grid.can_move_between(protagonist_cell, target_cell) or blocked_enemy_cells.has(target_cell):
		return {
			"moved": false,
			"protagonist_cell": protagonist_cell,
			"heroine_cell": heroine_cell,
			"swapped": false,
			"heroine_stepped_with_player": false,
		}

	var gs: GameStateBus = _gs()
	if gs != null and gs.is_holding_close:
		gs.is_holding_close = false

	var heroine_can_move: bool = (not is_heroine_pinned) and (gs == null or gs.recovery_cooldown <= 0)

	# Rule 1: Zero doorway blocking — stepping onto an unpinned heroine's cell automatically swaps cells!
	if target_cell == heroine_cell:
		if not heroine_can_move or not grid.can_move_between(heroine_cell, protagonist_cell):
			return {
				"moved": false,
				"protagonist_cell": protagonist_cell,
				"heroine_cell": heroine_cell,
				"swapped": false,
				"heroine_stepped_with_player": false,
			}
		return {
			"moved": true,
			"protagonist_cell": target_cell,
			"heroine_cell": protagonist_cell,
			"swapped": true,
			"heroine_stepped_with_player": true,
		}

	var new_heroine_cell: Vector2i = heroine_cell
	var stepped_with_player: bool = false

	# Rule 2: Smooth 1-tile follow when already adjacent (`manhattan_distance == 1`) in `PASSIVE_FOLLOW`.
	# Never teleports if separated (`manhattan_distance > 1`) — separated regrouping uses `step_heroine_follow_ai`!
	if heroine_can_move and (gs == null or gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW):
		var old_manhattan: int = grid.manhattan_distance(protagonist_cell, heroine_cell)
		var new_dist: float = grid.grid_distance(target_cell, heroine_cell)
		if old_manhattan == 1 and new_dist > 1.05 and grid.can_move_between(heroine_cell, protagonist_cell):
			new_heroine_cell = protagonist_cell
			stepped_with_player = true

	if gs != null:
		gs.grid_distance_to_heroine = maxf(1.0, grid.grid_distance(target_cell, new_heroine_cell))
		gs.is_in_camera_light = grid.is_cell_camera_lit(new_heroine_cell)
		gs._recalculate_invariant_and_telemetry()

	return {
		"moved": true,
		"protagonist_cell": target_cell,
		"heroine_cell": new_heroine_cell,
		"swapped": false,
		"heroine_stepped_with_player": stepped_with_player,
	}


## Moves the heroine 1 single cardinal tile along `AStarGrid2D` toward `protagonist_cell`
## whenever she is separated (`distance > 1.05`) in `PASSIVE_FOLLOW` (or after switching mode to `PASSIVE_FOLLOW`).
## - Routes around active enemy 1-tile grab zones (`blocked_enemy_cells` + cardinal neighbors) and
##   enemy vision cones (`danger_vision_cells`).
## - Anti-Stumble Vision Cone Brake on 2-Step Turns (`step_index_in_tick >= 1`):
##   When taking a 2nd step in the same combat tick (`80 Energy/tile` catch-up step), if she already
##   stepped into an enemy vision cone on Step 1 OR if Step 2 would step into an enemy vision cone,
##   she brakes immediately after Step 1 so she never stumbles 2 tiles deep into enemy sight in a single turn!
func step_heroine_follow_ai(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary = {},
	is_heroine_pinned: bool = false,
	danger_vision_cells: Dictionary = {},
	step_index_in_tick: int = 0,
	update_game_state: bool = true
) -> Vector2i:
	if grid == null or is_heroine_pinned:
		return heroine_cell
	var gs: GameStateBus = _gs()
	if gs != null:
		if gs.recovery_cooldown > 0 or gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW:
			return heroine_cell

	if grid.manhattan_distance(heroine_cell, protagonist_cell) <= 1:
		return heroine_cell

	# Anti-Stumble Brake Rule 1: If this is the 2nd step of a 2-tile turn (`step_index_in_tick >= 1`)
	# and Step 1 already landed inside an enemy vision cone, brake immediately!
	if step_index_in_tick >= 1 and danger_vision_cells.has(heroine_cell):
		return heroine_cell

	var avoid_cells: Dictionary = danger_vision_cells.duplicate()
	var safe_solid_cells: Dictionary = blocked_enemy_cells.duplicate()
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for raw_ec in blocked_enemy_cells.keys():
		var ec: Vector2i = raw_ec as Vector2i
		for d in dirs:
			var adj: Vector2i = ec + d
			avoid_cells[adj] = true
			if adj != heroine_cell and adj != protagonist_cell:
				safe_solid_cells[adj] = true

	var path: Array[Vector2i] = grid.get_grid_path_avoiding(
		heroine_cell, protagonist_cell, safe_solid_cells, danger_vision_cells, 25.0, false
	)
	if path.size() < 2:
		path = grid.get_grid_path_avoiding(
			heroine_cell, protagonist_cell, blocked_enemy_cells, avoid_cells, 25.0, true
		)
	if path.size() >= 2:
		var next_cell: Vector2i = path[1]
		if next_cell != protagonist_cell and not blocked_enemy_cells.has(next_cell):
			# Anti-Stumble Brake Rule 2: On the 2nd step of a 2-tile turn (`step_index_in_tick >= 1`),
			# never use the bonus 2nd step to cross into an enemy vision cone — brake at the cone edge!
			if step_index_in_tick >= 1 and danger_vision_cells.has(next_cell):
				return heroine_cell
			if update_game_state and gs != null:
				gs.grid_distance_to_heroine = maxf(1.0, grid.grid_distance(protagonist_cell, next_cell))
				gs.is_in_camera_light = grid.is_cell_camera_lit(next_cell)
				gs._recalculate_invariant_and_telemetry()
			return next_cell
	return heroine_cell


## Computes the exact 1-tile or 2-tile floor intent path (`[heroine_cell, step1]` or `[heroine_cell, step1, step2]`)
## that the separated heroine will walk on the next combat tick, including her 2nd-step vision-cone brake.
func get_heroine_next_turn_preview_cells(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary,
	danger_vision_cells: Dictionary,
	actions_next_tick: int,
	is_heroine_pinned: bool = false
) -> Array[Vector2i]:
	var preview: Array[Vector2i] = []
	if grid == null or is_heroine_pinned or actions_next_tick <= 0:
		return preview
	var gs: GameStateBus = _gs()
	if gs != null and (gs.recovery_cooldown > 0 or gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW):
		return preview
	if grid.manhattan_distance(heroine_cell, protagonist_cell) <= 1:
		return preview

	preview.append(heroine_cell)
	var sim_cell: Vector2i = heroine_cell
	for step_idx in range(actions_next_tick):
		var next_c: Vector2i = step_heroine_follow_ai(
			grid,
			sim_cell,
			protagonist_cell,
			blocked_enemy_cells,
			is_heroine_pinned,
			danger_vision_cells,
			step_idx,
			false
		)
		if next_c == sim_cell:
			break
		preview.append(next_c)
		sim_cell = next_c
		if grid.manhattan_distance(sim_cell, protagonist_cell) <= 1:
			break
	if preview.size() < 2:
		preview.clear()
	return preview


## Advances the heroine 1 step along `AStarGrid2D` toward `protagonist_cell` during `RESCUE_AUTO_TICK`.
## Returns the new heroine cell.
func step_heroine_rescue_toward_protagonist(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i
) -> Vector2i:
	var gs: GameStateBus = _gs()
	if gs != null and gs.recovery_cooldown > 0:
		return heroine_cell
	var path: Array[Vector2i] = grid.get_grid_path(heroine_cell, protagonist_cell, true)
	if path.size() >= 2:
		return path[1]
	return heroine_cell


## Checks whether the heroine can execute a `6-tile` Illuminated Dash-Assassination (`[F]`) on `enemy`:
func can_execute_dash_strike(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool,
	is_heroine_pinned: bool = false
) -> bool:
	if enemy_is_incapacitated or enemy_is_alerted or is_heroine_pinned:
		return false
	var gs: GameStateBus = _gs()
	if gs == null:
		return false
	if gs.heroine_dash_cd > 0 or gs.recovery_cooldown > 0:
		return false
	if gs.mana_current < gs.balance.heroine_dash_mana_cost:
		return false
	if not grid.is_cell_camera_lit(enemy_cell):
		return false
	var dist: float = grid.grid_distance(heroine_cell, enemy_cell)
	return dist <= gs.balance.heroine_dash_range_tiles + 0.01


## Executes the `6-tile` Illuminated Dash-Assassination (`[F]`):
func execute_dash_strike(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool,
	is_heroine_pinned: bool = false
) -> bool:
	if not can_execute_dash_strike(grid, heroine_cell, enemy_cell, enemy_is_alerted, enemy_is_incapacitated, is_heroine_pinned):
		return false
	var gs: GameStateBus = _gs()
	gs.spend_mana(gs.balance.heroine_dash_mana_cost)
	gs.heroine_dash_cd = gs.balance.heroine_dash_cooldown_ticks
	gs.is_in_camera_light = grid.is_cell_camera_lit(enemy_cell)
	gs._recalculate_invariant_and_telemetry()
	return true
