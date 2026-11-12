class_name CompanionController
extends RefCounted
## Heroine AI and the player's companion commands: 1-tile follow leash, AStar regroup with the
## 2nd-step vision-cone brake, periodic glance, `[Q]` mode switch, synchronized crouch,
## `[Hold Close]` and the `[F]` Dash-Strike. Headless: works on `SimGridMap` and the `Heroine` unit.


## Outcome of a protagonist step request.
class StepResult:
	var moved: bool = false
	var protagonist_cell: Vector2i
	var heroine_cell: Vector2i
	var swapped: bool = false
	var heroine_stepped_with_player: bool = false

	func _init(p_cell: Vector2i, h_cell: Vector2i) -> void:
		protagonist_cell = p_cell
		heroine_cell = h_cell


var heroine: Heroine
var gs: GameStateBus
var balance: BalanceConfig


func _init(p_heroine: Heroine, p_gs: GameStateBus, p_balance: BalanceConfig) -> void:
	heroine = p_heroine
	gs = p_gs
	balance = p_balance


## `[Ctrl / C]`: toggles crouch for both characters. Crouching keeps the standing aura radius.
func toggle_synchronized_crouch() -> bool:
	gs.set_crouching(not gs.is_crouching)
	return gs.is_crouching


## Heroine energy cost per step: `heroine_move_energy_cost` while following, `heroine_solo_energy_cost`
## when operating alone, multiplied by `weakened_move_cost_multiplier` while weakened.
func get_heroine_move_energy_cost() -> int:
	var base: int = (
		balance.heroine_move_energy_cost
		if gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW
		else balance.heroine_solo_energy_cost
	)
	return int(roundf(float(base) * gs.get_heroine_move_cost_multiplier()))


func get_heroine_vision_range() -> float:
	return balance.player_vision_crouching_tiles if gs.is_crouching else balance.player_vision_standing_tiles


## She sees him when adjacent (`<= 1.5` tiles) or when he is inside her cone with clear line of sight.
func can_heroine_see_protagonist(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	heroine_facing: Vector2
) -> bool:
	if map.grid_distance(protagonist_cell, heroine_cell) <= 1.5:
		return true
	return map.is_cell_in_vision_cone(
		heroine_cell,
		heroine_facing,
		protagonist_cell,
		get_heroine_vision_range(),
		balance.vision_cone_angle_deg,
		gs.is_crouching,
		gs.is_crouching
	)


## `[Q]` switches `PASSIVE_FOLLOW <-> HOLD_COVER` only while she is free, standing, and can see him.
func try_toggle_heroine_mode(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	heroine_facing: Vector2,
	is_heroine_pinned: bool
) -> bool:
	if is_heroine_pinned or gs.recovery_cooldown > 0:
		heroine.last_mode_feedback = "BLOCKED (HEROINE PINNED/DEPLETED)"
		return false
	if not can_heroine_see_protagonist(map, protagonist_cell, heroine_cell, heroine_facing):
		heroine.last_mode_feedback = "BLOCKED (OUT OF HEROINE SIGHT)"
		return false

	if gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW:
		gs.heroine_stance = GameStateBus.HeroineStance.HOLD_COVER
		heroine.watch_facing = heroine_facing.normalized() if heroine_facing.length_squared() > 0.01 else Vector2.RIGHT
		heroine.is_glancing_at_protagonist = false
		heroine.last_mode_feedback = "HOLD_COVER (SEPARATE)"
	else:
		gs.heroine_stance = GameStateBus.HeroineStance.PASSIVE_FOLLOW
		heroine.is_glancing_at_protagonist = false
		heroine.last_mode_feedback = "PASSIVE_FOLLOW (REGROUPING)"
	return true


## When separated (`HOLD_COVER` or more than 1.5 tiles apart), every `heroine_glance_interval_ticks` she turns
## toward the protagonist for one tick if he is in range with clear line of sight. Returns her new facing.
func evaluate_periodic_glance_facing(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	current_heroine_facing: Vector2,
	tick_index: int,
	is_heroine_pinned: bool
) -> Vector2:
	if is_heroine_pinned or gs.recovery_cooldown > 0:
		heroine.is_glancing_at_protagonist = false
		return current_heroine_facing

	var is_separate: bool = (
		gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW
		or map.grid_distance(protagonist_cell, heroine_cell) > 1.5
	)
	if not is_separate:
		heroine.is_glancing_at_protagonist = false
		heroine.watch_facing = current_heroine_facing
		return current_heroine_facing

	var interval: int = balance.heroine_glance_interval_ticks
	if interval > 0 and tick_index > 0 and (tick_index % interval == 0):
		var dist: float = map.grid_distance(heroine_cell, protagonist_cell)
		if dist <= get_heroine_vision_range() + 0.01 and map.has_line_of_sight(heroine_cell, protagonist_cell, gs.is_crouching, gs.is_crouching):
			var dir_to_player := Vector2(protagonist_cell - heroine_cell)
			if dir_to_player.length_squared() > 0.01:
				heroine.is_glancing_at_protagonist = true
				return dir_to_player.normalized()

	heroine.is_glancing_at_protagonist = false
	if gs.heroine_stance == GameStateBus.HeroineStance.HOLD_COVER:
		return heroine.watch_facing
	return current_heroine_facing


## `[Hold Close]` needs the pair within 1.5 tiles and at least one of them next to cover.
func can_hold_close(map: SimGridMap, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	if map.grid_distance(protagonist_cell, heroine_cell) > 1.5:
		return false
	return map.is_adjacent_to_cover(protagonist_cell) or map.is_adjacent_to_cover(heroine_cell)


## Turns `[Hold Close]` on or off. Returns whether it is active afterwards.
func set_hold_close(enabled: bool, map: SimGridMap, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	gs.set_holding_close(enabled and can_hold_close(map, protagonist_cell, heroine_cell))
	return gs.is_holding_close


## Resolves a protagonist step:
## - stepping onto a free heroine swaps cells (no doorway blocking);
## - when she is adjacent in `PASSIVE_FOLLOW` she steps into his old cell (never teleports);
## - when separated she regroups on her own turns (`step_heroine_follow_ai`).
func resolve_protagonist_step(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	move_delta: Vector2i,
	blocked_enemy_cells: Dictionary = {},
	is_heroine_anchored: bool = false
) -> StepResult:
	var result := StepResult.new(protagonist_cell, heroine_cell)
	var target_cell: Vector2i = protagonist_cell + move_delta
	if not map.can_move_between(protagonist_cell, target_cell) or blocked_enemy_cells.has(target_cell):
		return result

	if gs.is_holding_close:
		gs.is_holding_close = false

	var heroine_can_move: bool = (not is_heroine_anchored) and gs.recovery_cooldown <= 0

	if target_cell == heroine_cell:
		if not heroine_can_move or not map.can_move_between(heroine_cell, protagonist_cell):
			return result
		result.moved = true
		result.protagonist_cell = target_cell
		result.heroine_cell = protagonist_cell
		result.swapped = true
		result.heroine_stepped_with_player = true
		return result

	var new_heroine_cell: Vector2i = heroine_cell
	var stepped_with_player: bool = false
	if heroine_can_move and gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW:
		var old_manhattan: int = map.manhattan_distance(protagonist_cell, heroine_cell)
		var new_dist: float = map.grid_distance(target_cell, heroine_cell)
		if old_manhattan == 1 and new_dist > 1.05 and map.can_move_between(heroine_cell, protagonist_cell):
			new_heroine_cell = protagonist_cell
			stepped_with_player = true

	gs.set_heroine_position_telemetry(
		maxf(1.0, map.grid_distance(target_cell, new_heroine_cell)),
		map.is_cell_camera_lit(new_heroine_cell)
	)

	result.moved = true
	result.protagonist_cell = target_cell
	result.heroine_cell = new_heroine_cell
	result.heroine_stepped_with_player = stepped_with_player
	return result


## One regroup step toward `protagonist_cell` along AStar, around enemy grab zones and vision cones.
## On the 2nd step of a tick (`step_index_in_tick >= 1`) she brakes if step 1 ended inside a cone or
## step 2 would enter one, so she never stumbles two tiles into enemy sight in one tick.
func step_heroine_follow_ai(
	map: SimGridMap,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary = {},
	is_heroine_pinned: bool = false,
	danger_vision_cells: Dictionary = {},
	step_index_in_tick: int = 0,
	update_game_state: bool = true
) -> Vector2i:
	if is_heroine_pinned:
		return heroine_cell
	if gs.recovery_cooldown > 0 or gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW:
		return heroine_cell
	if map.manhattan_distance(heroine_cell, protagonist_cell) <= 1:
		return heroine_cell
	if step_index_in_tick >= 1 and danger_vision_cells.has(heroine_cell):
		return heroine_cell

	var avoid_cells: Dictionary = danger_vision_cells.duplicate()
	var safe_solid_cells: Dictionary = blocked_enemy_cells.duplicate()
	for raw_ec in blocked_enemy_cells.keys():
		var ec: Vector2i = raw_ec as Vector2i
		for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var adj: Vector2i = ec + d
			avoid_cells[adj] = true
			if adj != heroine_cell and adj != protagonist_cell:
				safe_solid_cells[adj] = true

	var path: Array[Vector2i] = map.get_grid_path_avoiding(
		heroine_cell, protagonist_cell, safe_solid_cells, danger_vision_cells, 25.0, false
	)
	if path.size() < 2:
		path = map.get_grid_path_avoiding(heroine_cell, protagonist_cell, blocked_enemy_cells, avoid_cells, 25.0, true)
	if path.size() >= 2:
		var next_cell: Vector2i = path[1]
		if next_cell != protagonist_cell and not blocked_enemy_cells.has(next_cell):
			if step_index_in_tick >= 1 and danger_vision_cells.has(next_cell):
				return heroine_cell
			if update_game_state:
				gs.set_heroine_position_telemetry(
					maxf(1.0, map.grid_distance(protagonist_cell, next_cell)),
					map.is_cell_camera_lit(next_cell)
				)
			return next_cell
	return heroine_cell


## The 1- or 2-tile floor intent path the separated heroine will walk next tick, including the brake.
func get_heroine_next_turn_preview_cells(
	map: SimGridMap,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary,
	danger_vision_cells: Dictionary,
	actions_next_tick: int,
	is_heroine_pinned: bool
) -> Array[Vector2i]:
	var preview: Array[Vector2i] = []
	if is_heroine_pinned or actions_next_tick <= 0:
		return preview
	if gs.recovery_cooldown > 0 or gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW:
		return preview
	if map.manhattan_distance(heroine_cell, protagonist_cell) <= 1:
		return preview

	preview.append(heroine_cell)
	var sim_cell: Vector2i = heroine_cell
	for step_idx in range(actions_next_tick):
		var next_c: Vector2i = step_heroine_follow_ai(
			map, sim_cell, protagonist_cell, blocked_enemy_cells, is_heroine_pinned, danger_vision_cells, step_idx, false
		)
		if next_c == sim_cell:
			break
		preview.append(next_c)
		sim_cell = next_c
		if map.manhattan_distance(sim_cell, protagonist_cell) <= 1:
			break
	if preview.size() < 2:
		preview.clear()
	return preview


## One step toward the protagonist during `RESCUE_AUTO_TICK`.
func step_heroine_rescue_toward_protagonist(map: SimGridMap, heroine_cell: Vector2i, protagonist_cell: Vector2i) -> Vector2i:
	if gs.recovery_cooldown > 0:
		return heroine_cell
	var path: Array[Vector2i] = map.get_grid_path(heroine_cell, protagonist_cell, true)
	if path.size() >= 2:
		return path[1]
	return heroine_cell


## `[F]` Dash-Strike needs an unalerted, camera-lit target within `heroine_dash_range_tiles`,
## enough usable mana, no cooldown, and a free, standing heroine.
func can_execute_dash_strike(
	map: SimGridMap,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool,
	is_heroine_pinned: bool
) -> bool:
	if enemy_is_incapacitated or enemy_is_alerted or is_heroine_pinned:
		return false
	if gs.heroine_dash_cd > 0 or gs.recovery_cooldown > 0:
		return false
	if gs.mana_current < balance.heroine_dash_mana_cost:
		return false
	if not map.is_cell_camera_lit(enemy_cell):
		return false
	return map.grid_distance(heroine_cell, enemy_cell) <= balance.heroine_dash_range_tiles + 0.01


## Pays for the Dash-Strike (mana and cooldown). Moving her and removing the target is done by `CombatSim`.
func execute_dash_strike(
	map: SimGridMap,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool,
	is_heroine_pinned: bool
) -> bool:
	if not can_execute_dash_strike(map, heroine_cell, enemy_cell, enemy_is_alerted, enemy_is_incapacitated, is_heroine_pinned):
		return false
	gs.spend_mana(balance.heroine_dash_mana_cost)
	gs.heroine_dash_cd = balance.heroine_dash_cooldown_ticks
	gs.is_in_camera_light = map.is_cell_camera_lit(enemy_cell)
	gs.refresh_telemetry()
	return true
