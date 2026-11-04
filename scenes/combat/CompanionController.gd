class_name CompanionController
extends RefCounted
## Anti-Ashley Companion Leash (`PASSIVE_FOLLOW`), Synchronized Crouch,
## Close-Contact Aura Suppression (`[Hold Close]`), and Illuminated Dash-Assassination (`[F]`).

var _injected_game_state: GameStateBus = null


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
## Pressing `[Ctrl / C]` toggles `is_crouching` for both protagonist and heroine simultaneously
## when in `PASSIVE_FOLLOW`.
func toggle_synchronized_crouch() -> bool:
	var gs: GameStateBus = _gs()
	if gs == null:
		return false
	gs.is_crouching = not gs.is_crouching
	gs._recalculate_invariant_and_telemetry()
	return gs.is_crouching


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

	# Compute 12px sub-tile embrace offset from protagonist toward heroine
	var dir: Vector2 = Vector2(heroine_cell - protagonist_cell)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	return dir.normalized() * 12.0


## Resolves a protagonist cardinal step (`move_delta`) with Anti-Ashley doorway cell-swapping
## and `PASSIVE_FOLLOW` 2-tile leash rules:
## Returns `{ "moved": bool, "protagonist_cell": Vector2i, "heroine_cell": Vector2i, "swapped": bool }`.
func resolve_protagonist_step(
	grid: TacticalGrid,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	move_delta: Vector2i,
	blocked_enemy_cells: Dictionary = {}
) -> Dictionary:
	var target_cell: Vector2i = protagonist_cell + move_delta
	if not grid.is_walkable(target_cell) or blocked_enemy_cells.has(target_cell):
		return {
			"moved": false,
			"protagonist_cell": protagonist_cell,
			"heroine_cell": heroine_cell,
			"swapped": false,
		}

	var gs: GameStateBus = _gs()
	if gs != null and gs.is_holding_close:
		gs.is_holding_close = false

	# Rule 1: Zero doorway blocking — stepping onto the heroine's cell automatically swaps cells!
	if target_cell == heroine_cell:
		return {
			"moved": true,
			"protagonist_cell": target_cell,
			"heroine_cell": protagonist_cell,
			"swapped": true,
		}

	var new_heroine_cell: Vector2i = heroine_cell
	var max_leash: float = gs.balance.companion_leash_tiles if gs != null else 2.0

	# Rule 2: In PASSIVE_FOLLOW, if the new distance exceeds the 2-tile leash, heroine steps into protagonist's previous cell
	if (gs == null or gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW):
		if gs == null or gs.recovery_cooldown <= 0:
			if grid.grid_distance(target_cell, heroine_cell) > max_leash + 0.01:
				new_heroine_cell = protagonist_cell

	if gs != null:
		gs.grid_distance_to_heroine = maxf(1.0, grid.grid_distance(target_cell, new_heroine_cell))
		gs.is_in_camera_light = grid.is_cell_camera_lit(new_heroine_cell)
		gs._recalculate_invariant_and_telemetry()

	return {
		"moved": true,
		"protagonist_cell": target_cell,
		"heroine_cell": new_heroine_cell,
		"swapped": false,
	}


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
## Requirements:
## 1. `heroine_dash_cd == 0` and `recovery_cooldown == 0` and `mana_current >= 5.0`
## 2. Enemy is alive/active and NOT in `ALERT` state (unalerted target)
## 3. Enemy cell is illuminated by a Camera (`grid.is_cell_camera_lit(enemy.cell)`)
## 4. `grid.grid_distance(heroine_cell, enemy.cell) <= 6.0` (default `heroine_dash_range_tiles`)
func can_execute_dash_strike(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool
) -> bool:
	if enemy_is_incapacitated or enemy_is_alerted:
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
## Spends `5.0` mana, sets `heroine_dash_cd = 8 ticks`, moves heroine to `enemy_cell`,
## and returns `true` on success.
func execute_dash_strike(
	grid: TacticalGrid,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool
) -> bool:
	if not can_execute_dash_strike(grid, heroine_cell, enemy_cell, enemy_is_alerted, enemy_is_incapacitated):
		return false
	var gs: GameStateBus = _gs()
	gs.spend_mana(gs.balance.heroine_dash_mana_cost)
	gs.heroine_dash_cd = gs.balance.heroine_dash_cooldown_ticks
	gs.is_in_camera_light = grid.is_cell_camera_lit(enemy_cell)
	gs._recalculate_invariant_and_telemetry()
	return true

