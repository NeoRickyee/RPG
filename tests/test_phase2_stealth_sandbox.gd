@tool
extends McpTestSuite
## Automated Test Suite for Phase 2 ("The Graybox Stealth Sandbox"):
## Verifies `TacticalGrid` (`AStarGrid2D` 4-direction cardinal pathfinding, 145° sight cones,
## pillar occlusion & 45% opacity fade, Low_Cover standing vs. crouching line-of-sight),
## `CompanionController` (doorway cell-swapping, 2-tile leash, `[Hold Close]` 12px offset & 0 scent,
## `[F]` 6-tile Illuminated Dash-Assassination), and `PatrolEnemy` (`~` scent drift, `?` 1-tick grace,
## `!` alert chase, and Zero-Knockback Peak chain encounter).

var gs: GameStateBus
var tm: TickManagerBus
var sandbox: StealthSandboxController
var grid: TacticalGrid


func suite_name() -> String:
	return "phase2_stealth_sandbox"


func setup() -> void:
	gs = track(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()

	tm = track(TickManagerBus.new()) as TickManagerBus
	tm.set_game_state_override(gs)
	tm.reset_tick_manager()

	sandbox = track(StealthSandboxController.new()) as StealthSandboxController
	sandbox.set_system_overrides(gs, tm)
	sandbox._setup_sandbox()
	grid = sandbox.grid


func _assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])


func test_grid_astar_cardinal_pathfinding_and_pillar_fade() -> void:
	assert_eq(grid.grid_width, 21, "Default sandbox room width is 21 tiles")
	assert_eq(grid.grid_height, 15, "Default sandbox room height is 15 tiles")
	assert_eq(grid.astar.diagonal_mode, AStarGrid2D.DIAGONAL_MODE_NEVER, "AStarGrid2D must lock diagonal movement")

	var path: Array[Vector2i] = grid.get_grid_path(Vector2i(2, 4), Vector2i(7, 4), false)
	assert_gt(path.size(), 5, "Path around pillar at (5,4) must detour cardinally")
	for i in range(path.size() - 1):
		assert_eq(
			grid.manhattan_distance(path[i], path[i + 1]),
			1,
			"Every AStarGrid2D step must be strictly 1 cardinal tile"
		)

	# Place protagonist directly North ("behind" in 3/4 view) of pillar at (5, 4) -> (5, 3)
	grid.protagonist_cell = Vector2i(5, 3)
	sandbox.refresh_tactical_overlays()
	assert_true(
		grid.faded_pillar_cells.has(Vector2i(5, 4)),
		"Pillar at (5,4) must fade to 45% opacity when protagonist is behind it at (5,3)"
	)


func test_vision_cone_145_deg_and_low_cover_crouch_occlusion() -> void:
	# Pillar at (5, 4) blocks line of sight between (3, 4) and (7, 4)
	assert_false(
		grid.has_line_of_sight(Vector2i(3, 4), Vector2i(7, 4), false, false),
		"Tall pillar at (5,4) must block line-of-sight regardless of posture"
	)

	# Waist-high Low_Cover at (8, 7):
	# 1. Standing enemy at (10, 7) looking LEFT toward standing player at (7, 7) -> VISIBLE (looks over Low_Cover)
	assert_true(
		grid.is_cell_in_vision_cone(Vector2i(10, 7), Vector2.LEFT, Vector2i(7, 7), 5.0, 145.0, false, false),
		"Standing enemy sees standing player across waist-high Low_Cover"
	)
	# 2. Standing enemy at (10, 7) looking LEFT toward CROUCHING player at (7, 7) -> BLOCKED by Low_Cover!
	assert_false(
		grid.is_cell_in_vision_cone(Vector2i(10, 7), Vector2.LEFT, Vector2i(7, 7), 5.0, 145.0, false, true),
		"Waist-high Low_Cover must block enemy line-of-sight when player is crouching behind it"
	)
	# 3. On open floor (no Low_Cover between (10, 6) and (7, 6)), standing enemy spots crouching player equally!
	assert_true(
		grid.is_cell_in_vision_cone(Vector2i(10, 6), Vector2.LEFT, Vector2i(7, 6), 5.0, 145.0, false, true),
		"On open floor without Low_Cover, enemy 5-tile cone spots crouching units equally"
	)


func test_companion_leash_doorway_swap_and_synchronized_crouch() -> void:
	grid.protagonist_cell = Vector2i(3, 7)
	grid.heroine_cell = Vector2i(2, 7)

	# 1. Step LEFT onto heroine's cell (2, 7) -> Must auto-swap cells (0 doorway blocking!)
	var moved_swap: bool = sandbox.command_protagonist_move(Vector2i.LEFT)
	assert_true(moved_swap, "Stepping onto heroine cell must succeed via doorway swap")
	assert_eq(grid.protagonist_cell, Vector2i(2, 7), "Protagonist moved to (2,7)")
	assert_eq(grid.heroine_cell, Vector2i(3, 7), "Heroine swapped to (3,7)")

	# 2. Walk RIGHT 3 steps -> Heroine stays within 2-tile PASSIVE_FOLLOW leash
	sandbox.command_protagonist_move(Vector2i.RIGHT) # swaps back: P=(3,7), H=(2,7)
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(4,7), dist to (2,7) is 2.0 <= 2.0 -> H=(2,7)
	assert_eq(grid.protagonist_cell, Vector2i(4, 7), "Protagonist at (4,7)")
	assert_eq(grid.heroine_cell, Vector2i(2, 7), "Heroine within 2-tile leash at (2,7)")

	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(5,7), dist would be 3.0 > 2.0 -> H steps to (4,7)
	assert_eq(grid.protagonist_cell, Vector2i(5, 7), "Protagonist at (5,7)")
	assert_true(
		grid.grid_distance(grid.protagonist_cell, grid.heroine_cell) <= 2.01,
		"Heroine must follow within 2.0 tiles in PASSIVE_FOLLOW"
	)

	# 3. Synchronized Crouch shrinks friendly vision cone from 6.0 to 3.5 tiles and trims aura by 20%
	var standing_aura: float = gs.aura_scent_radius
	sandbox.companion.toggle_synchronized_crouch()
	assert_true(gs.is_crouching, "Crouch toggled on")
	_assert_approx(gs.aura_scent_radius, standing_aura * 0.80, "Crouching trims aura_scent_radius by 20%")


func test_enemy_scent_drift_hold_close_and_1_tick_suspicious_grace() -> void:
	sandbox.enemies.clear()
	var enemy := PatrolEnemy.new(&"guard_test", Vector2i(6, 7), Vector2.UP, [Vector2i(6, 7)])
	sandbox.enemies.append(enemy)

	# Place couple behind pillar at (5, 5): Protagonist at (4, 5), Heroine at (4, 6)
	grid.protagonist_cell = Vector2i(4, 5)
	grid.heroine_cell = Vector2i(4, 6)

	# 1. Trigger Mana Scent Pulse -> Enemy at (6, 7) is within 3.5 tiles of (4, 6) (`dist = 2.23`)
	var smelled: bool = enemy.receive_mana_scent_pulse(grid, grid.heroine_cell, gs.aura_scent_radius)
	assert_true(smelled, "Enemy within aura_scent_radius detects scent pulse")
	assert_eq(enemy.state, PatrolEnemy.State.SCENT_DRIFT, "Enemy enters SCENT_DRIFT (~) state")
	assert_eq(
		enemy.get_action_energy_cost(gs.balance),
		200,
		"SCENT_DRIFT moves at half-speed (200 Energy/tile)"
	)

	# 2. Player holds `[Hold Her Close / Suppress Aura]` (`[E]`) behind the pillar at (5, 5)
	var hold_ok: bool = sandbox.toggle_hold_close(true)
	assert_true(hold_ok, "Couple adjacent to pillar can engage [Hold Close]")
	_assert_approx(gs.aura_scent_radius, 0.0, "[Hold Close] immediately drops aura_scent_radius to 0.0")
	_assert_approx(grid.protagonist_subtile_offset.length(), 12.0, "[Hold Close] shifts sprite by 12px embrace offset")

	# Enemy takes a tick action while aura is suppressed -> returns to PATROL!
	enemy.execute_tick_action(grid, grid.protagonist_cell, grid.heroine_cell, gs.aura_scent_radius <= 0.01)
	assert_eq(enemy.state, PatrolEnemy.State.PATROL, "Enemy loses scent trail and returns to PATROL when aura is 0")

	# 3. Test 1-tick `?` SUSPICIOUS grace window vs `!` ALERT escalation:
	enemy.cell = Vector2i(8, 3)
	enemy.facing = Vector2.LEFT
	grid.protagonist_cell = Vector2i(5, 3) # Distance 3 tiles, inside 5-tile 145° cone
	grid.heroine_cell = Vector2i(2, 3)

	var v1: Dictionary = enemy.evaluate_vision(grid, grid.protagonist_cell, grid.heroine_cell, false, 5.0, 145.0)
	assert_true(bool(v1["spotted"]), "Protagonist spotted in 5-tile cone")
	assert_false(bool(v1["transitioned_to_alert"]), "First tick in cone must grant 1-tick `?` grace window")
	assert_eq(enemy.state, PatrolEnemy.State.SUSPICIOUS, "Enemy state is SUSPICIOUS (?)")

	# Protagonist steps behind pillar at (5, 4) -> moves to (4, 4) so pillar at (5, 4) or out-of-cone breaks sight
	grid.protagonist_cell = Vector2i(2, 3) # Distance 6 tiles (outside 5-tile cone)
	var v2: Dictionary = enemy.evaluate_vision(grid, grid.protagonist_cell, grid.heroine_cell, false, 5.0, 145.0)
	assert_false(bool(v2["spotted"]), "Stepping out of cone breaks sight")
	assert_eq(
		enemy.state,
		PatrolEnemy.State.SCENT_DRIFT,
		"Breaking sight during 1-tick `?` grace downgrades enemy to quiet check instead of `!` ALERT"
	)


func test_illuminated_dash_assassination_and_zero_knockback_double_enemy_chain() -> void:
	# 1. Test `[F]` 6-tile Illuminated Dash-Assassination inside East Wall Camera (at (14, 1), radius 7.0)
	sandbox.enemies.clear()
	var cam_enemy := PatrolEnemy.new(&"cam_guard", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5), Vector2i(14, 9)])
	sandbox.enemies.append(cam_enemy)

	grid.protagonist_cell = Vector2i(9, 5)
	grid.heroine_cell = Vector2i(10, 5) # 4 tiles away from (14, 5) <= 6-tile Dash range
	sandbox.refresh_tactical_overlays()

	assert_true(grid.is_cell_camera_lit(cam_enemy.cell), "Enemy at (14,5) is illuminated by Wall Camera")
	assert_gt(grid.intent_arrows.size(), 0, "Camera-lit enemy must reveal 3-tick floor patrol intention arrows")

	var dash_ok: bool = sandbox.try_dash_assassinate_visible_target()
	assert_true(dash_ok, "Heroine executes [F] 6-tile Dash-Assassination on camera-lit unalerted enemy")
	assert_false(cam_enemy.is_active(), "Target enemy is incapacitated in 1 tick")
	assert_eq(grid.heroine_cell, Vector2i(14, 5), "Heroine leaped onto enemy cell (14,5)")
	_assert_approx(gs.mana_total, 95.0, "Dash-Assassination costs 5.0 mana")
	assert_eq(gs.heroine_dash_cd, 7, "Dash cooldown is set to 8 ticks and ticked down 1 on step (7 remaining)")

	# 2. Test Zero-Knockback Peak with 2 adjacent enemies (Chain Encounter during recovery_cooldown):
	var pin_enemy_1 := PatrolEnemy.new(&"pin_1", Vector2i(14, 5), Vector2.LEFT)
	var pin_enemy_2 := PatrolEnemy.new(&"pin_2", Vector2i(14, 6), Vector2.UP) # Adjacent 2nd enemy!
	sandbox.enemies = [pin_enemy_1, pin_enemy_2]

	sandbox._check_enemy_pin_or_melee(pin_enemy_1)
	assert_eq(pin_enemy_1.state, PatrolEnemy.State.PINNING_HEROINE, "Enemy #1 pins heroine")
	assert_eq(tm.current_mode, TickManagerBus.TickMode.OBSERVATION_LOOP, "Enters OBSERVATION_LOOP")

	# Advance observation to Stage 3 (Peak)
	tm.advance_observation_stage() # Stage 2
	tm.advance_observation_stage() # Stage 3 -> Peak!

	# Verify Zero Knockback:
	# - Enemy #1 (pinning enemy) is incapacitated by her Peak discharge
	# - Enemy #2 (adjacent at (14,6)) suffered ZERO knockback and immediately chained a follow-up encounter
	#   on the helpless heroine during `recovery_cooldown` (`TIER_0_DEPLETED`)!
	assert_false(pin_enemy_1.is_active(), "Enemy #1 is incapacitated by Peak")
	assert_true(pin_enemy_2.is_active(), "Enemy #2 is NOT knocked back or incapacitated by Enemy #1's Peak")
	assert_eq(
		pin_enemy_2.state,
		PatrolEnemy.State.PINNING_HEROINE,
		"Adjacent Enemy #2 immediately initiates a follow-up encounter during recovery_cooldown (Zero Knockback)"
	)
	assert_eq(tm.current_mode, TickManagerBus.TickMode.OBSERVATION_LOOP, "OBSERVATION_LOOP continues for Enemy #2")

