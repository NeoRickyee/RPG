class_name CompanionController
extends RefCounted
## Heroine AI and the player's companion commands: 1-tile follow leash, AStar regroup with the
## 2nd-step vision-cone brake, `[Q]` mode switch, `[Hold Close]` and the `[F]` Dash-Strike. Headless: works on `SimGridMap` and the `Heroine` unit.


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
var body: HeroineBody
var balance: BalanceConfig


func _init(p_heroine: Heroine, p_body: HeroineBody, p_balance: BalanceConfig) -> void:
	heroine = p_heroine
	body = p_body
	balance = p_balance


## Heroine energy cost per step: `heroine_move_energy_cost` while following, `heroine_solo_energy_cost`
## when operating alone, multiplied by `weakened_move_cost_multiplier` while weakened.
func get_heroine_move_energy_cost() -> int:
	var base: int = (
		balance.heroine_move_energy_cost
		if heroine.stance == Heroine.Stance.PASSIVE_FOLLOW
		else balance.heroine_solo_energy_cost
	)
	return int(roundf(float(base) * body.get_heroine_move_cost_multiplier()))


func get_heroine_vision_range() -> float:
	return balance.player_vision_crouching_tiles if heroine.is_crouching else balance.player_vision_standing_tiles


## Her cone could reach him from where she stands, whichever way she faces: a full circle of her vision range
## (`get_heroine_vision_range`) covers enough of his tile (`vision_tile_min_coverage`).
func can_heroine_see_protagonist(map: SimGridMap, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	return map.is_cell_in_vision_cone(
		heroine_cell, Vector2.ZERO, protagonist_cell, get_heroine_vision_range(), 360.0, heroine.is_crouching, heroine.is_crouching
	)


## `[Q]` switches `PASSIVE_FOLLOW <-> HOLD_COVER` only while she is free, standing, and her cone could
## reach him (`can_heroine_see_protagonist`). Returns whether the stance changed.
func try_toggle_heroine_mode(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	is_heroine_pinned: bool
) -> bool:
	if is_heroine_pinned or body.recovery_cooldown > 0:
		return false
	if not can_heroine_see_protagonist(map, protagonist_cell, heroine_cell):
		return false
	if heroine.stance == Heroine.Stance.PASSIVE_FOLLOW:
		heroine.stance = Heroine.Stance.HOLD_COVER
	else:
		heroine.stance = Heroine.Stance.PASSIVE_FOLLOW
	return true


## `[Hold Close]` needs the pair within 1.5 tiles and at least one of them next to cover.
func can_hold_close(map: SimGridMap, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	if map.grid_distance(protagonist_cell, heroine_cell) > 1.5:
		return false
	return map.is_adjacent_to_cover(protagonist_cell) or map.is_adjacent_to_cover(heroine_cell)


## Turns `[Hold Close]` on or off. Returns whether it is active afterwards.
func set_hold_close(enabled: bool, map: SimGridMap, protagonist_cell: Vector2i, heroine_cell: Vector2i) -> bool:
	body.set_holding_close(enabled and can_hold_close(map, protagonist_cell, heroine_cell))
	return body.is_holding_close


## Resolves a protagonist step:
## - stepping onto a free heroine swaps cells (no doorway blocking);
## - when she is adjacent in `PASSIVE_FOLLOW` she steps into his old cell (never teleports);
## - when separated she regroups on her own turns (`step_heroine_follow_ai`).
func resolve_protagonist_step(
	map: SimGridMap,
	protagonist_cell: Vector2i,
	heroine_cell: Vector2i,
	move_delta: Vector2i,
	blocked_enemy_cells: Dictionary[Vector2i, bool] = {},
	is_heroine_anchored: bool = false
) -> StepResult:
	var result := StepResult.new(protagonist_cell, heroine_cell)
	var target_cell: Vector2i = protagonist_cell + move_delta
	if not map.can_move_between(protagonist_cell, target_cell) or blocked_enemy_cells.has(target_cell):
		return result

	if body.is_holding_close:
		body.set_holding_close(false)

	var heroine_can_move: bool = (not is_heroine_anchored) and body.recovery_cooldown <= 0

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
	if heroine_can_move and heroine.stance == Heroine.Stance.PASSIVE_FOLLOW:
		var old_manhattan: int = map.manhattan_distance(protagonist_cell, heroine_cell)
		var new_dist: float = map.grid_distance(target_cell, heroine_cell)
		if old_manhattan == 1 and new_dist > 1.05 and map.can_move_between(heroine_cell, protagonist_cell):
			new_heroine_cell = protagonist_cell
			stepped_with_player = true

	body.set_heroine_position_telemetry(
		maxf(1.0, map.grid_distance(target_cell, new_heroine_cell)),
		map.is_cell_camera_lit(new_heroine_cell)
	)

	result.moved = true
	result.protagonist_cell = target_cell
	result.heroine_cell = new_heroine_cell
	result.heroine_stepped_with_player = stepped_with_player
	return result


## Regroup goal: the free cell next to the protagonist (cardinal) that is cheapest to reach.
## Free = walkable, not an enemy, not burning. Returns `Grid.NO_CELL` when every side is taken.
func choose_regroup_cell(
	map: SimGridMap,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary[Vector2i, bool],
	hazard_cells: Dictionary[Vector2i, bool]
) -> Vector2i:
	var best: Vector2i = Grid.NO_CELL
	var best_len: int = 1 << 30
	var solid: Dictionary[Vector2i, bool] = blocked_enemy_cells.duplicate()
	solid.merge(hazard_cells)
	solid[protagonist_cell] = true
	for d: Vector2i in Grid.CARDINALS:
		var cand: Vector2i = protagonist_cell + d
		if not map.can_move_between(cand, protagonist_cell) and not map.can_move_between(protagonist_cell, cand):
			continue
		if not map.is_walkable(cand) or solid.has(cand):
			continue
		if cand == heroine_cell:
			return cand
		var path: Array[Vector2i] = map.get_grid_path_avoiding(heroine_cell, cand, solid, {}, 1.0, false)
		if path.size() >= 2 and path.size() < best_len:
			best = cand
			best_len = path.size()
	return best


## One regroup step toward a free cell next to the protagonist, around enemy grab zones, fire and vision cones.
## On the 2nd step of a tick (`step_index_in_tick >= 1`) she brakes if step 1 ended inside a cone or
## step 2 would enter one, so she never stumbles two tiles into enemy sight in one tick.
func step_heroine_follow_ai(
	map: SimGridMap,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary[Vector2i, bool] = {},
	is_heroine_pinned: bool = false,
	danger_vision_cells: Dictionary[Vector2i, bool] = {},
	step_index_in_tick: int = 0,
	update_game_state: bool = true,
	hazard_cells: Dictionary[Vector2i, bool] = {}
) -> Vector2i:
	if is_heroine_pinned:
		return heroine_cell
	if body.recovery_cooldown > 0 or heroine.stance != Heroine.Stance.PASSIVE_FOLLOW:
		return heroine_cell
	if map.manhattan_distance(heroine_cell, protagonist_cell) <= balance.companion_leash_tiles:
		return heroine_cell
	if step_index_in_tick >= 1 and danger_vision_cells.has(heroine_cell):
		return heroine_cell

	var goal: Vector2i = choose_regroup_cell(map, heroine_cell, protagonist_cell, blocked_enemy_cells, hazard_cells)
	if goal == Grid.NO_CELL or goal == heroine_cell:
		return heroine_cell

	var avoid_cells: Dictionary[Vector2i, bool] = danger_vision_cells.duplicate()
	var hard_solid: Dictionary[Vector2i, bool] = blocked_enemy_cells.duplicate()
	hard_solid.merge(hazard_cells)
	hard_solid[protagonist_cell] = true
	var safe_solid_cells: Dictionary[Vector2i, bool] = hard_solid.duplicate()
	for ec: Vector2i in blocked_enemy_cells:
		for d: Vector2i in Grid.CARDINALS:
			var adj: Vector2i = ec + d
			avoid_cells[adj] = true
			if adj != heroine_cell and adj != goal:
				safe_solid_cells[adj] = true

	var path: Array[Vector2i] = map.get_grid_path_avoiding(heroine_cell, goal, safe_solid_cells, danger_vision_cells, 25.0, false)
	if path.size() < 2:
		path = map.get_grid_path_avoiding(heroine_cell, goal, hard_solid, avoid_cells, 25.0, true)
	if path.size() < 2:
		return heroine_cell
	var next_cell: Vector2i = path[1]
	if hard_solid.has(next_cell):
		return heroine_cell
	if step_index_in_tick >= 1 and danger_vision_cells.has(next_cell):
		return heroine_cell
	if update_game_state:
		body.set_heroine_position_telemetry(
			maxf(1.0, map.grid_distance(protagonist_cell, next_cell)),
			map.is_cell_camera_lit(next_cell)
		)
	return next_cell


## The 1- or 2-tile floor intent path the separated heroine will walk next tick, including the brake.
func get_heroine_next_turn_preview_cells(
	map: SimGridMap,
	heroine_cell: Vector2i,
	protagonist_cell: Vector2i,
	blocked_enemy_cells: Dictionary[Vector2i, bool],
	danger_vision_cells: Dictionary[Vector2i, bool],
	actions_next_tick: int,
	is_heroine_pinned: bool,
	hazard_cells: Dictionary[Vector2i, bool] = {}
) -> Array[Vector2i]:
	var preview: Array[Vector2i] = []
	if is_heroine_pinned or actions_next_tick <= 0:
		return preview
	if body.recovery_cooldown > 0 or heroine.stance != Heroine.Stance.PASSIVE_FOLLOW:
		return preview
	if map.manhattan_distance(heroine_cell, protagonist_cell) <= balance.companion_leash_tiles:
		return preview

	preview.append(heroine_cell)
	var sim_cell: Vector2i = heroine_cell
	for step_idx in range(actions_next_tick):
		var next_c: Vector2i = step_heroine_follow_ai(
			map, sim_cell, protagonist_cell, blocked_enemy_cells, is_heroine_pinned, danger_vision_cells, step_idx, false, hazard_cells
		)
		if next_c == sim_cell:
			break
		preview.append(next_c)
		sim_cell = next_c
		if map.manhattan_distance(sim_cell, protagonist_cell) <= balance.companion_leash_tiles:
			break
	if preview.size() < 2:
		preview.clear()
	return preview


## One step along the shortest path to a free cell next to `target_cell` (used to reach his attacker).
## Returns `heroine_cell` when she is already next to it or has no way there.
func step_toward_contact(map: SimGridMap, heroine_cell: Vector2i, target_cell: Vector2i, solid_cells: Dictionary[Vector2i, bool]) -> Vector2i:
	if map.manhattan_distance(heroine_cell, target_cell) <= 1:
		return heroine_cell
	var best_path: Array[Vector2i] = []
	for d: Vector2i in Grid.CARDINALS:
		var cand: Vector2i = target_cell + d
		if not map.is_walkable(cand) or solid_cells.has(cand):
			continue
		var path: Array[Vector2i] = map.get_grid_path_avoiding(heroine_cell, cand, solid_cells, {}, 1.0, false)
		if path.size() >= 2 and (best_path.is_empty() or path.size() < best_path.size()):
			best_path = path
	return best_path[1] if best_path.size() >= 2 else heroine_cell


## `[F]` Dash-Strike needs an unalerted, lit target (camera or fire light) within `heroine_dash_range_tiles`,
## enough usable mana, no cooldown, and a free, standing heroine.
func can_execute_dash_strike(
	map: SimGridMap,
	heroine_cell: Vector2i,
	enemy_cell: Vector2i,
	enemy_is_alerted: bool,
	enemy_is_incapacitated: bool,
	is_heroine_pinned: bool,
	target_is_lit: bool
) -> bool:
	if enemy_is_incapacitated or enemy_is_alerted or is_heroine_pinned or not target_is_lit:
		return false
	if not can_dash_now():
		return false
	return Grid.within(heroine_cell, enemy_cell, balance.heroine_dash_range_tiles)


## Dash is ready: no cooldown, standing, and enough usable mana.
func can_dash_now() -> bool:
	return body.heroine_dash_cd <= 0 and body.recovery_cooldown <= 0 and body.mana_current >= balance.heroine_dash_mana_cost


## Pays for a Dash (mana and cooldown). Moving her and hitting a target is done by `CombatSim`.
func pay_for_dash(lands_in_light: bool) -> void:
	body.spend_mana(balance.heroine_dash_mana_cost)
	body.start_dash_cooldown()
	body.set_in_camera_light(lands_in_light)
