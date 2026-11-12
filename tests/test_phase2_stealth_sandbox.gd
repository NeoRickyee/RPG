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
	for script_path in [
		"res://scenes/combat/props/RoomProp.gd",
		"res://scenes/combat/walls/WallPiece.gd",
		"res://scenes/combat/WallRenderer.gd",
		"res://scenes/combat/TacticalGrid.gd",
	]:
		var scr := load(script_path) as GDScript
		if scr != null:
			scr.source_code = FileAccess.get_file_as_string(script_path)
			scr.reload(true)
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
	assert_gt(
		grid.player_vision_poly.size(),
		10,
		"Layer 1 smooth 145-degree vision fan polygon must be generated for player sight"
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
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(3, 7)
	grid.heroine_cell = Vector2i(2, 7)

	# 1. Step LEFT onto heroine's cell (2, 7) -> Must auto-swap cells (0 doorway blocking!)
	var moved_swap: bool = sandbox.command_protagonist_move(Vector2i.LEFT)
	assert_true(moved_swap, "Stepping onto heroine cell must succeed via doorway swap")
	assert_eq(grid.protagonist_cell, Vector2i(2, 7), "Protagonist moved to (2,7)")
	assert_eq(grid.heroine_cell, Vector2i(3, 7), "Heroine swapped to (3,7)")

	# 2. Walk RIGHT 3 steps -> Heroine steps smoothly 1 tile per step (never falls behind or teleports 2 tiles!)
	sandbox.command_protagonist_move(Vector2i.RIGHT) # swaps back: P=(3,7), H=(2,7)
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(4,7), H steps 1 tile to (3,7)
	assert_eq(grid.protagonist_cell, Vector2i(4, 7), "Protagonist at (4,7)")
	assert_eq(grid.heroine_cell, Vector2i(3, 7), "Heroine smoothly steps 1 tile to (3,7) without falling behind")

	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(5,7), H steps 1 tile to (4,7)
	assert_eq(grid.protagonist_cell, Vector2i(5, 7), "Protagonist at (5,7)")
	assert_eq(grid.heroine_cell, Vector2i(4, 7), "Heroine smoothly steps 1 tile to (4,7)")

	# 3. Synchronized Crouch keeps aura_scent_radius identical to standing AND scales step ticks by x2 (2 ticks/step)
	var standing_aura: float = gs.aura_scent_radius
	var tick_before_crouch_step: int = tm.combat_tick_count
	sandbox.companion.toggle_synchronized_crouch()
	assert_true(gs.is_crouching, "Crouch toggled on")
	_assert_approx(gs.aura_scent_radius, standing_aura, "Crouching uses the exact same aura_scent_radius as standing")

	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(6,7), H=(5,7) while crouching
	assert_eq(
		tm.combat_tick_count - tick_before_crouch_step,
		2,
		"Crouched step must advance 2 combat ticks (0.5 tiles/tick)"
	)
	assert_eq(grid.heroine_cell, Vector2i(5, 7), "Heroine stays 1 tile behind protagonist while crouching without teleporting")


func test_separated_follow_ai_periodic_glance_los_mode_switch_and_pin_lock() -> void:
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(3, 7)
	grid.heroine_cell = Vector2i(2, 7)
	grid.heroine_facing = Vector2.RIGHT

	# 1. Switch to HOLD_COVER while adjacent (heroine can see protagonist)
	var mode_ok: bool = sandbox.toggle_heroine_mode()
	assert_true(mode_ok, "Mode switch succeeds when adjacent")
	assert_eq(gs.heroine_stance, GameStateBus.HeroineStance.HOLD_COVER, "Heroine is now in HOLD_COVER")

	# 2. Protagonist walks behind a pillar / out of heroine's vision cone to (2, 4) (above her right-facing cone)
	grid.protagonist_cell = Vector2i(2, 4)
	grid.heroine_facing = Vector2.DOWN # Facing away from (2, 4)
	sandbox.companion.heroine_watch_facing = Vector2.DOWN
	var blocked_switch: bool = sandbox.toggle_heroine_mode()
	assert_false(blocked_switch, "Mode switch must be blocked when protagonist is outside heroine's vision cone")
	assert_eq(gs.heroine_stance, GameStateBus.HeroineStance.HOLD_COVER, "Remains in HOLD_COVER")

	# 3. Periodic Glance: Heroine at (2, 7) has unobstructed LoS to protagonist at (2, 4) (3 tiles North).
	# On tick multiple of 3, she shifts her vision cone toward the protagonist!
	sandbox._on_combat_tick_completed(3)
	assert_true(sandbox.companion.is_glancing_at_protagonist, "Heroine glances toward protagonist in LoS on glance tick")
	assert_true(
		sandbox.companion.can_heroine_see_protagonist(grid, grid.protagonist_cell, grid.heroine_cell, grid.heroine_facing),
		"Protagonist is now inside heroine's shifted vision cone"
	)

	# 4. Now player can switch mode back to PASSIVE_FOLLOW while she is glancing at him:
	var mode_back: bool = sandbox.toggle_heroine_mode()
	assert_true(mode_back, "Mode switch succeeds while protagonist is in heroine's sight")
	assert_eq(gs.heroine_stance, GameStateBus.HeroineStance.PASSIVE_FOLLOW, "Switched back to PASSIVE_FOLLOW")

	# Verify that at `80 Energy/tile` (`1.25 tiles/tick`, `5 tiles per 4 ticks`), the separated heroine
	# catches up even while the protagonist walks (`100 Energy/tile = 1.0 tile/tick`)!
	grid.protagonist_cell = Vector2i(4, 2)
	grid.heroine_cell = Vector2i(1, 2) # 3 tiles behind (2 tiles separated from adjacent)
	# Walk protagonist East 8 steps (from (4,2) -> (12,2)) at 1.0 tile/tick:
	# Heroine at 1.25 tiles/tick gains +0.25 tiles/tick (1 extra tile every 4 ticks) and catches up to adjacent!
	for _walk_step in range(8):
		sandbox.command_protagonist_move(Vector2i.RIGHT)
	assert_eq(
		grid.manhattan_distance(grid.protagonist_cell, grid.heroine_cell),
		1,
		"Heroine (80 Energy/tile = 1.25x) catches up to walking protagonist (100 Energy/tile = 1.0x)"
	)

	# 5. Pin Lock Verification: When an ALERT enemy pins the heroine, she stays immobilized on her tile when player walks away
	grid.protagonist_cell = Vector2i(3, 4)
	grid.heroine_cell = Vector2i(2, 6)
	var pinner := PatrolEnemy.new(&"pinner", Vector2i(2, 6), Vector2.DOWN)
	pinner.state = PatrolEnemy.State.ALERT
	sandbox.enemies.append(pinner)
	gs.add_instability(55.0) # TIER_2: she cannot self-unpin, so the pin persists
	sandbox._check_enemy_pin_or_melee(pinner)
	assert_true(tm.is_heroine_pinned, "Heroine is pinned")

	sandbox.command_protagonist_move(Vector2i.RIGHT) # Protagonist moves to (4, 4)
	assert_eq(grid.heroine_cell, Vector2i(2, 6), "Pinned heroine must NOT move with protagonist")
	assert_true(tm.is_heroine_pinned, "Walking away must NOT cancel heroine pin state")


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
	pin_enemy_1.state = PatrolEnemy.State.ALERT
	var pin_enemy_2 := PatrolEnemy.new(&"pin_2", Vector2i(14, 6), Vector2.UP) # Adjacent 2nd enemy!
	pin_enemy_2.state = PatrolEnemy.State.ALERT
	sandbox.enemies = [pin_enemy_1, pin_enemy_2]

	gs.add_instability(55.0) # TIER_2: no self-unpin, rescue window = 3 ticks
	sandbox._check_enemy_pin_or_melee(pin_enemy_1)
	assert_eq(pin_enemy_1.state, PatrolEnemy.State.PINNING_HEROINE, "Enemy #1 pins heroine")
	assert_eq(tm.current_mode, TickManagerBus.TickMode.OBSERVATION_LOOP, "Enters OBSERVATION_LOOP")

	# Advance pinned ticks until instability reaches 100% (Peak)
	tm.advance_observation_tick() # 70
	tm.advance_observation_tick() # 85
	tm.advance_observation_tick() # 100 -> Peak!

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


func test_post_recovery_regroup_strictly_turn_based_and_never_kos_enemies() -> void:
	# Regression test for post-recovery real-time runaway / auto-KO bug:
	# Verifies that:
	# 1. When an ALERT enemy approaches the protagonist and heroine from the protagonist's side,
	#    `is_protagonist_restrained` / `RESCUE_AUTO_TICK` is NEVER triggered by standard patrol enemies.
	# 2. After the heroine Peaks (`recovery_cooldown = 6`) and finishes recovering (`recovery_cooldown == 0`),
	#    running real-time `_process(delta)` frames without player input moves her 0 tiles and advances 0 ticks.
	# 3. When the player advances turns (`Space` / `WASD`), the recovered heroine moves at most 1 cardinal
	#    tile per tick, routes around active enemies on the map, and NEVER KOs enemies along the way!
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(4, 3)
	grid.heroine_cell = Vector2i(3, 3)

	# Enemy #1 starts adjacent to PROTAGONIST (5, 3) and chases heroine (3, 3)
	var pinner := PatrolEnemy.new(&"pinner", Vector2i(5, 3), Vector2.LEFT, [Vector2i(5, 3)])
	pinner.state = PatrolEnemy.State.ALERT
	# Enemy #2 patrols far enough not to smell 40% aura at (3,3), positioned at (7, 3) later on her regroup route
	var blocker_enemy := PatrolEnemy.new(&"blocker", Vector2i(14, 11), Vector2.DOWN, [Vector2i(14, 11)])
	blocker_enemy.state = PatrolEnemy.State.PATROL
	sandbox.enemies = [pinner, blocker_enemy]
	tm.register_actor(pinner.enemy_id, 100)
	tm.register_actor(blocker_enemy.enemy_id, 100)

	gs.add_instability(55.0) # TIER_2: no self-unpin, so the pin resolves only via Peak

	# Step 1: Advance 1 tick so `pinner` at (5,3) routes around protagonist (4,3) -> (5,2) -> (4,2) -> (3,2) and pins heroine at (3,3)
	tm.request_player_step(false, 1) # pinner -> (5,2)
	assert_false(tm.is_protagonist_restrained, "Enemy adjacent to protagonist must NOT restrain protagonist")
	tm.request_player_step(false, 1) # pinner -> (4,2)
	tm.request_player_step(false, 1) # pinner -> (3,2), pins heroine at (3,3)!
	assert_true(tm.is_heroine_pinned, "Heroine is pinned at (3,3)")
	assert_false(tm.is_protagonist_restrained, "Protagonist must NOT be restrained")

	# 2. Protagonist walks East while heroine is pinned:
	#    Walking advances combat ticks (+15.0 instability/tick): 55 -> 70 -> 85.
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(5,3), +15% instability
	assert_eq(grid.heroine_cell, Vector2i(3, 3), "Heroine remains pinned at (3,3)")
	assert_true(tm.is_heroine_pinned, "Heroine is still pinned")
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(6,3), 85% instability, still pinned
	assert_true(tm.is_heroine_pinned, "Pin persists below 100% instability")

	# `Space` in OBSERVATION_LOOP advances 1 tick: 85 -> 100 -> Peak!
	tm.request_player_step(false, 1)

	assert_false(pinner.is_active(), "Pinning enemy #1 incapacitated by Peak")
	assert_true(blocker_enemy.is_active(), "Blocker enemy is still active")
	assert_false(tm.is_heroine_pinned, "Heroine is no longer pinned after Peak")
	assert_false(tm.is_protagonist_restrained, "Protagonist is NOT restrained after heroine Peak")
	assert_eq(tm.current_mode, TickManagerBus.TickMode.STEP_DRIVEN, "Mode must be strictly STEP_DRIVEN")
	assert_eq(gs.recovery_cooldown, 6, "Heroine enters 6-tick recovery_cooldown")

	# 3. Walk protagonist to (10, 3) while heroine ticks down recovery_cooldown (6 ticks)
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(7,3), recovery_cooldown = 5
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(8,3), recovery_cooldown = 4
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(9,3), recovery_cooldown = 3
	sandbox.command_protagonist_move(Vector2i.RIGHT) # P=(10,3), recovery_cooldown = 2
	tm.request_player_step(false, 1)                 # wait tick, recovery_cooldown = 1
	assert_eq(grid.heroine_cell, Vector2i(3, 3), "Heroine must stay collapsed at (3,3) while recovery_cooldown > 0")

	# 6th tick: recovery_cooldown ticks 1 -> 0!
	tm.request_player_step(false, 1)
	assert_eq(gs.recovery_cooldown, 0, "Heroine has now recovered (recovery_cooldown == 0)")
	assert_eq(tm.current_mode, TickManagerBus.TickMode.STEP_DRIVEN, "Mode must remain STEP_DRIVEN after recovery")

	# 4. Simulate 10 seconds of real-time `_process(delta)` with NO player input:
	#    Heroine must NOT move a single pixel/tile and tick count must NOT advance!
	var cell_after_recovery: Vector2i = grid.heroine_cell
	var tick_after_recovery: int = tm.combat_tick_count
	for _frame in range(40):
		tm._process(0.25)
		sandbox._process(0.25)
	assert_eq(tm.combat_tick_count, tick_after_recovery, "No ticks may advance in _process() without player input")
	assert_eq(grid.heroine_cell, cell_after_recovery, "Heroine must NOT travel in real-time disregarding game ticks")

	# 5. Place `blocker_enemy` directly on the straight-line corridor at (6, 3) facing away (DOWN)
	#    and advance player wait ticks (`Space`) so the heroine regroups from (4, 3) to adjacent to (10, 3)
	#    at her `80 Energy/tile` (`1.25 tiles/tick`, `1–2 tiles/tick`) speed, detouring via row y=1
	#    around `blocker_enemy` (and its 1-tile grab buffer). Verify:
	#    - Mode remains strictly `STEP_DRIVEN`
	#    - She moves at her `1.25 tiles/tick` energy accumulator pace (`step_dist <= 2`, never teleports across the room)
	#    - She never steps adjacent (`manhattan_distance <= 1`) to `blocker_enemy`
	#    - `blocker_enemy` is NEVER KO'd!
	var saved_pulse_interval: int = gs.balance.aura_pulse_interval_ticks
	gs.balance.aura_pulse_interval_ticks = 999
	blocker_enemy.cell = Vector2i(6, 3)
	blocker_enemy.patrol_waypoints = [Vector2i(6, 3)]
	blocker_enemy.facing = Vector2.DOWN
	blocker_enemy.state = PatrolEnemy.State.PATROL

	# Weakened after the Peak she regroups at half speed for `peak_weakened_ticks`, so allow extra ticks.
	for _step in range(18):
		var prev_h: Vector2i = grid.heroine_cell
		tm.request_player_step(false, 1)
		var step_dist: int = grid.manhattan_distance(prev_h, grid.heroine_cell)
		assert_eq(tm.current_mode, TickManagerBus.TickMode.STEP_DRIVEN, "Mode must stay STEP_DRIVEN during regroup")
		assert_true(step_dist <= 2, "Heroine moves at 80 Energy/tile (1.25 tiles/tick: 1 step on 3 ticks, 2 steps on 4th tick)")
		assert_true(
			grid.manhattan_distance(grid.heroine_cell, blocker_enemy.cell) > 1,
			"Heroine must route around active enemy's 1-tile grab zone while regrouping"
		)
		assert_true(blocker_enemy.is_active(), "Heroine must NEVER KO enemies along the way while regrouping")

	gs.balance.aura_pulse_interval_ticks = saved_pulse_interval
	assert_eq(
		grid.manhattan_distance(grid.heroine_cell, grid.protagonist_cell),
		1,
		"Heroine cleanly regroups to an adjacent cell to the protagonist"
	)


func test_fog_of_war_enemy_visibility_heroine_intent_preview_and_2nd_step_cone_brake() -> void:
	# 1. Verify enemies in unlit Fog of War are NOT visible to the player (`is_enemy_visible_to_player == false`)
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(2, 7)
	grid.protagonist_facing = Vector2.LEFT
	grid.heroine_cell = Vector2i(1, 7)
	grid.heroine_facing = Vector2.LEFT

	var fog_enemy := PatrolEnemy.new(&"fog_guard", Vector2i(8, 12), Vector2.UP, [Vector2i(8, 12)])
	var cam_enemy := PatrolEnemy.new(&"cam_guard", Vector2i(14, 3), Vector2.DOWN, [Vector2i(14, 3)])
	sandbox.enemies = [fog_enemy, cam_enemy]
	sandbox.refresh_tactical_overlays()

	assert_false(
		sandbox.is_enemy_visible_to_player(fog_enemy),
		"Enemy in unlit Fog of War (outside player/heroine sight and camera light) must NOT be displayed"
	)
	assert_true(
		sandbox.is_enemy_visible_to_player(cam_enemy),
		"Enemy inside Wall Camera light IS displayed"
	)

	# 2. Verify Heroine Next-Turn Step Preview (`grid.heroine_intent_cells`) distinguishes 1-tile vs. 2-tile turns:
	sandbox.enemies.clear()
	grid.heroine_cell = Vector2i(2, 2)
	grid.protagonist_cell = Vector2i(9, 2)
	tm.set_actor_energy(&"heroine", 0) # 0 + 100 = 100 -> 1 step (80 cost, 20 leftover)
	sandbox.refresh_tactical_overlays()
	assert_eq(
		grid.heroine_intent_cells.size() - 1,
		1,
		"At 0/80 energy, heroine floor intent preview shows a 1-tile move"
	)

	tm.set_actor_energy(&"heroine", 60) # 60 + 100 = 160 -> 2 steps (2 * 80 cost, 0 leftover)
	sandbox.refresh_tactical_overlays()
	assert_eq(
		grid.heroine_intent_cells.size() - 1,
		2,
		"At 60/80 energy (every 4th regroup tick), heroine floor intent preview shows a 2-tile move"
	)

	# 3. Verify 2nd-Step Vision Cone Brake:
	#    Create a 1-tile-wide corridor along y=2 (walling off y=1 and y=3 at x=3..4) where:
	#    - `cone_guard` is at (10, 2) facing LEFT (5.0-tile vision cone covers (9,2)..(5,2))
	#    - Heroine starts at (3, 2) (distance 7.0, outside cone) with 60/80 energy (scheduled for a 2-tile turn)
	#    - Step 1 tile (4, 2) is distance 6.0 (safe floor just outside the 5.0-tile vision cone)
	#    - Step 2 tile (5, 2) is distance 5.0 (inside `cone_guard`'s vision cone, with no detour)
	#    Verify she steps 1 tile onto (4, 2) and BRAKES before Step 2 so she does NOT stumble into (5, 2)!
	grid.set_tile_type(Vector2i(2, 2), TacticalGrid.TileType.PILLAR)
	grid.set_tile_type(Vector2i(3, 1), TacticalGrid.TileType.PILLAR)
	grid.set_tile_type(Vector2i(3, 3), TacticalGrid.TileType.PILLAR)
	grid.set_tile_type(Vector2i(4, 1), TacticalGrid.TileType.PILLAR)
	grid.set_tile_type(Vector2i(4, 3), TacticalGrid.TileType.PILLAR)
	grid.heroine_cell = Vector2i(3, 2)
	grid.protagonist_cell = Vector2i(12, 2)

	var cone_guard := PatrolEnemy.new(&"cone_guard", Vector2i(10, 2), Vector2.LEFT, [Vector2i(10, 2)])
	sandbox.enemies = [cone_guard]
	tm.register_actor(cone_guard.enemy_id, 100)
	tm.set_actor_energy(&"heroine", 60) # 2-step turn queued!
	sandbox.refresh_tactical_overlays()

	# Even though 2 actions are available, the preview and actual execution must brake at (4, 2) (1 tile)!
	assert_eq(
		grid.heroine_intent_cells,
		[Vector2i(3, 2), Vector2i(4, 2)],
		"Preview brakes after 1 tile at the vision cone boundary instead of showing a 2-tile stumble into the cone"
	)

	tm.request_player_step(false, 1)
	assert_eq(
		grid.heroine_cell,
		Vector2i(4, 2),
		"Heroine brakes at (4, 2) after Step 1 instead of using Step 2 to stumble into the enemy vision cone at (5, 2)"
	)
	assert_eq(
		cone_guard.state,
		PatrolEnemy.State.PATROL,
		"Guard remains unalerted because heroine braked before entering the vision cone on her 2nd step"
	)


func test_painted_room_layers_load_into_grid_with_tileset_art() -> void:
	# The room painted in StealthSandbox.tscn (GroundLayer + PropsLayer + Props) must reproduce the reference
	# code-built room: same tile types, same scene props, same decals.
	var fresh_tileset: TileSet = ResourceLoader.load(
		"res://assets/tilesets/stealth_room_tileset.tres",
		"TileSet",
		ResourceLoader.CACHE_MODE_REPLACE
	) as TileSet
	var walls_src := fresh_tileset.get_source(2) as TileSetAtlasSource
	if walls_src != null and walls_src.has_tile(Vector2i(6, 7)):
		var wall_td: TileData = walls_src.get_tile_data(Vector2i(6, 7), 0)
		if wall_td != null:
			wall_td.set_custom_data(TacticalGrid.DATA_TILE_TYPE, TacticalGrid.TileType.WALL)
			wall_td.texture_origin = Vector2i(0, 16)
	var packed: PackedScene = ResourceLoader.load(
		"res://scenes/combat/StealthSandbox.tscn",
		"PackedScene",
		ResourceLoader.CACHE_MODE_REPLACE
	) as PackedScene
	var scene_root: Node = track(packed.instantiate())
	var layers: Array[TileMapLayer] = []
	for layer_name in StealthSandboxController.ROOM_LAYER_NAMES:
		var l := scene_root.get_node(NodePath(layer_name)) as TileMapLayer
		l.tile_set = fresh_tileset
		layers.append(l)
	var props: Array[RoomProp] = []
	var prop_container := scene_root.get_node_or_null(NodePath(StealthSandboxController.PROP_CONTAINER_NAME)) as Node2D
	if prop_container != null:
		for child in prop_container.get_children():
			if child is RoomProp:
				props.append(child as RoomProp)
	var painted_grid := track(TacticalGrid.new()) as TacticalGrid
	assert_true(painted_grid.load_from_tile_map_layers(layers, props), "Painted layers and RoomProp nodes load successfully")

	var reference := track(TacticalGrid.new()) as TacticalGrid
	reference.build_default_sandbox_room()

	assert_eq(painted_grid.grid_width, reference.grid_width, "Painted room width matches the painted bounding box")
	assert_eq(painted_grid.grid_height, reference.grid_height, "Painted room height matches the painted bounding box")
	assert_eq(painted_grid.get_props().size(), reference.get_props().size(), "Scene prop count matches the reference room")

	var type_mismatches: int = 0
	var mismatch_sample: String = ""
	for y in range(reference.grid_height):
		for x in range(reference.grid_width):
			var cell := Vector2i(x, y)
			if painted_grid.get_tile_type(cell) != reference.get_tile_type(cell):
				type_mismatches += 1
				if mismatch_sample.is_empty():
					mismatch_sample = "cell=%s painted=%d ref=%d" % [str(cell), painted_grid.get_tile_type(cell), reference.get_tile_type(cell)]
	assert_eq(type_mismatches, 0, "Every painted/prop tile type matches the reference room (%s)" % mismatch_sample)
	assert_true(painted_grid._floor_decals.has(Vector2i(4, 8)), "Painted floor clutter decal is loaded")

	var no_layers: Array[TileMapLayer] = []
	assert_false(reference.load_from_tile_map_layers(no_layers), "Nothing painted -> loader reports false (fallback to default room)")


func _make_prop_grid() -> TacticalGrid:
	var g := track(TacticalGrid.new()) as TacticalGrid
	g.initialize_grid(16, 14)
	return g


func test_scene_prop_tall_1x3_fades_from_every_cell_behind_it() -> void:
	var g: TacticalGrid = _make_prop_grid()
	# 1x3 cabinet, 1x1 base at (3, 8); sprite covers (3, 6..8)
	g.register_prop(Vector2i(3, 8), RoomProp.DEFAULT_TEXTURE, Rect2(9, 0, 1, 3), TacticalGrid.TileType.PILLAR, 0, [Vector2i(0, 0)] as Array[Vector2i])
	assert_false(g.is_walkable(Vector2i(3, 8)), "1x3 cabinet base blocks movement")
	assert_true(g.is_walkable(Vector2i(3, 7)), "Cells covered only by the art stay walkable")
	assert_true(g.is_walkable(Vector2i(3, 6)), "Top art cell stays walkable")

	for behind_y in [7, 6]:
		g.update_pillar_occlusion([Vector2i(3, behind_y)] as Array[Vector2i])
		assert_true(g.faded_props.has(0), "Character at (3,%d) behind the 1x3 cabinet fades it" % behind_y)
	g.update_pillar_occlusion([Vector2i(3, 5)] as Array[Vector2i])
	assert_false(g.faded_props.has(0), "Character above the art does not fade it")
	g.update_pillar_occlusion([Vector2i(3, 9)] as Array[Vector2i])
	assert_false(g.faded_props.has(0), "Character in front (south) does not fade it")
	g.update_pillar_occlusion([] as Array[Vector2i])
	assert_false(g.faded_props.has(0), "Undetected characters (empty occupied list) never fade props")


func test_scene_prop_wide_and_sideways_footprints() -> void:
	var g: TacticalGrid = _make_prop_grid()
	# Wide 2x2 cabinet (2x1 base) at anchor (4, 5): art (4..5, 4..5)
	g.register_prop(Vector2i(4, 5), RoomProp.DEFAULT_TEXTURE, Rect2(0, 1, 2, 2), TacticalGrid.TileType.PILLAR, 0, [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i])
	for behind_x in [4, 5]:
		g.update_pillar_occlusion([Vector2i(behind_x, 4)] as Array[Vector2i])
		assert_true(g.faded_props.has(0), "Character behind either half of the wide cabinet fades the whole prop (x=%d)" % behind_x)
	g.update_pillar_occlusion([Vector2i(6, 4)] as Array[Vector2i])
	assert_false(g.faded_props.has(0), "Character beside the wide cabinet does not fade it")

	# Sideways 1x3 cabinet, 1x2 base, anchor (9, 9): base (9,9) + (9,8); art (9, 7..9)
	var side: int = g.register_prop(Vector2i(9, 9), RoomProp.DEFAULT_TEXTURE, Rect2(9, 5, 1, 3), TacticalGrid.TileType.PILLAR, 0, [Vector2i(0, 0), Vector2i(0, -1)] as Array[Vector2i])
	assert_false(g.is_walkable(Vector2i(9, 9)), "Sideways cabinet base cell 1 blocks")
	assert_false(g.is_walkable(Vector2i(9, 8)), "Sideways cabinet base cell 2 blocks")
	assert_true(g.is_walkable(Vector2i(9, 7)), "Sideways cabinet top art cell is walkable")
	g.update_pillar_occlusion([Vector2i(9, 7)] as Array[Vector2i])
	assert_true(g.faded_props.has(side), "Character behind the sideways cabinet fades it")
	g.update_pillar_occlusion([Vector2i(10, 8)] as Array[Vector2i])
	assert_false(g.faded_props.has(side), "Character beside the sideways cabinet does not fade it")


func test_scene_prop_low_table_open_corner_and_chair_rows() -> void:
	var g: TacticalGrid = _make_prop_grid()
	# Low 2x2 table with the bottom-left cell walkable, anchor (2, 3)
	g.register_prop(Vector2i(2, 3), RoomProp.DEFAULT_TEXTURE, Rect2(14, 12, 2, 2), TacticalGrid.TileType.LOW_COVER, 0, [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0)] as Array[Vector2i])
	assert_true(g.is_walkable(Vector2i(2, 3)), "Table open corner is walkable")
	assert_false(g.is_walkable(Vector2i(2, 2)), "Table top-left blocks")
	assert_false(g.is_walkable(Vector2i(3, 2)), "Table top-right blocks")
	assert_false(g.is_walkable(Vector2i(3, 3)), "Table bottom-right blocks")
	g.update_pillar_occlusion([Vector2i(2, 1)] as Array[Vector2i])
	assert_true(g.faded_props.is_empty(), "Low props never fade")

	# Horizontal chair row (2 cells) and vertical chair row (2 cells)
	g.register_prop(Vector2i(6, 8), RoomProp.DEFAULT_TEXTURE, Rect2(2, 10, 2, 2), TacticalGrid.TileType.LOW_COVER, TacticalGrid.PassAxis.HORIZONTAL, [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i])
	g.register_prop(Vector2i(10, 8), RoomProp.DEFAULT_TEXTURE, Rect2(6, 10, 1, 2), TacticalGrid.TileType.LOW_COVER, TacticalGrid.PassAxis.VERTICAL, [Vector2i(0, 0), Vector2i(0, -1)] as Array[Vector2i])
	assert_true(g.can_move_between(Vector2i(5, 8), Vector2i(6, 8)), "Horizontal chair row allows left/right entry")
	assert_false(g.can_move_between(Vector2i(6, 7), Vector2i(6, 8)), "Horizontal chair row blocks vertical entry")
	assert_true(g.can_move_between(Vector2i(10, 9), Vector2i(10, 8)), "Vertical chair row allows up/down entry")
	assert_false(g.can_move_between(Vector2i(9, 8), Vector2i(10, 8)), "Vertical chair row blocks sideways entry")

	var path: Array[Vector2i] = g.get_grid_path(Vector2i(9, 8), Vector2i(11, 8), false)
	assert_gt(path.size(), 3, "AStar2D detours around the vertical chair row instead of crossing it sideways")
	for i in range(path.size() - 1):
		assert_true(g.can_move_between(path[i], path[i + 1]), "Every path step respects directional chair row edges")


func test_room_props_load_through_tile_map_loader_and_share_bounds() -> void:
	var layer := track(TileMapLayer.new()) as TileMapLayer
	var tile_set: TileSet = ResourceLoader.load("res://assets/tilesets/stealth_room_tileset.tres", "TileSet", ResourceLoader.CACHE_MODE_REPLACE) as TileSet
	layer.tile_set = tile_set
	for y in range(8):
		for x in range(10):
			if x == 0 or y == 0 or x == 9 or y == 7:
				layer.set_cell(Vector2i(x, y), 2, Vector2i(6, 7))
	var prop := track(RoomProp.new()) as RoomProp
	prop.region = Rect2(9, 0, 1, 3)
	var footprint: Array[Vector2i] = [Vector2i(0, 0)]
	prop.footprint = footprint
	prop.position = Vector2(4 * 32, 5 * 32)
	var g := track(TacticalGrid.new()) as TacticalGrid
	var props: Array[RoomProp] = [prop]
	assert_true(g.load_from_tile_map_layers([layer], props), "Layers + props load")
	assert_eq(g.grid_width, 10, "Room width from layer bounds")
	assert_eq(g.get_props().size(), 1, "Prop registered")
	assert_false(g.is_walkable(Vector2i(4, 5)), "Prop footprint blocks at its authored cell")
	assert_true(g.is_cell_owned_by_prop(Vector2i(4, 5)), "Footprint cell is owned by the prop renderer")


func test_protagonist_step_respects_directional_chair_rows() -> void:
	var g: TacticalGrid = _make_prop_grid()
	g.register_prop(Vector2i(5, 5), RoomProp.DEFAULT_TEXTURE, Rect2(2, 10, 2, 2), TacticalGrid.TileType.LOW_COVER, TacticalGrid.PassAxis.HORIZONTAL, [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i])
	var blocked: Dictionary = sandbox.companion.resolve_protagonist_step(g, Vector2i(5, 4), Vector2i(1, 1), Vector2i.DOWN)
	assert_false(blocked["moved"], "Stepping into a horizontal chair row from the north is blocked")
	var allowed: Dictionary = sandbox.companion.resolve_protagonist_step(g, Vector2i(4, 5), Vector2i(1, 1), Vector2i.RIGHT)
	assert_true(allowed["moved"], "Stepping into a horizontal chair row from the side is allowed")


func test_wall_camera_mount_and_dither_fade_back_side_and_camera_without_front_trigger() -> void:
	var g: TacticalGrid = _make_prop_grid()
	# Build a 3-tile interior wall segment at (7, 6), (8, 6), (9, 6)
	for wx in [7, 8, 9]:
		g.set_tile_type(Vector2i(wx, 6), TacticalGrid.TileType.WALL)

	# 1. Mounting a camera directly on North wall cell (10, 0) places light origin 6px outside the wall inside (10, 1)
	var mount: Dictionary = g.add_wall_camera(Vector2i(10, 0), 6.0)
	assert_eq(mount["wall_cell"] as Vector2i, Vector2i(10, 0), "Camera mounts onto the wall cell (10,0)")
	assert_eq(mount["playable_cell"] as Vector2i, Vector2i(10, 1), "Camera projects into playable cell (10,1)")
	assert_eq(mount["facing"] as Vector2i, Vector2i.DOWN, "Camera on North wall faces DOWN into room")
	var edge_px: Vector2 = mount["mount_edge_px"] as Vector2
	var light_px: Vector2 = mount["light_origin_px"] as Vector2
	_assert_approx(edge_px.y, 32.0, "Wall border edge is at y=32px")
	_assert_approx(light_px.y, 38.0, "Camera light origin sits 6px outside the wall inside playable cell (10,1)")
	assert_true(g.is_cell_camera_lit(Vector2i(10, 1)), "Playable cell in front of camera is illuminated")

	g.clear_cameras()

	# 2. Character directly behind wall (8, 5) fades (7, 6), (8, 6), and (9, 6)
	g.update_pillar_occlusion([Vector2i(8, 5)] as Array[Vector2i])
	assert_true(g.faded_pillar_cells.has(Vector2i(8, 6)), "Character directly behind wall (8,5) fades wall (8,6)")
	assert_true(g.faded_pillar_cells.has(Vector2i(7, 6)), "Smooth cutaway radius also fades adjacent wall (7,6)")
	assert_true(g.faded_pillar_cells.has(Vector2i(9, 6)), "Smooth cutaway radius also fades adjacent wall (9,6)")

	# 3. Character standing right next to the back/side of the wall ((6, 6) to the left of (7, 6) or (10, 6) to the right of (9, 6))
	g.update_pillar_occlusion([Vector2i(6, 6)] as Array[Vector2i])
	assert_true(g.faded_pillar_cells.has(Vector2i(7, 6)), "Character standing to the left of wall (6,6) fades adjacent wall (7,6)")
	g.update_pillar_occlusion([Vector2i(10, 6)] as Array[Vector2i])
	assert_true(g.faded_pillar_cells.has(Vector2i(9, 6)), "Character standing to the right of wall (10,6) fades adjacent wall (9,6)")

	# 4. Character standing IN FRONT (South) of the wall ((7, 7), (8, 7), (9, 7)) NEVER triggers fade
	for front_x in [7, 8, 9]:
		g.update_pillar_occlusion([Vector2i(front_x, 7)] as Array[Vector2i])
		assert_false(g.faded_pillar_cells.has(Vector2i(7, 6)), "Character in front at (%d,7) never fades wall (7,6)" % front_x)
		assert_false(g.faded_pillar_cells.has(Vector2i(8, 6)), "Character in front at (%d,7) never fades wall (8,6)" % front_x)
		assert_false(g.faded_pillar_cells.has(Vector2i(9, 6)), "Character in front at (%d,7) never fades wall (9,6)" % front_x)

	# 5. Camera placed behind the interior wall (mounted on back face of (8, 6) facing UP into (8, 5)) triggers wall fade
	var back_cam: Dictionary = g.add_wall_camera(Vector2i(8, 6), 6.0, Vector2i.UP)
	assert_eq(back_cam["playable_cell"] as Vector2i, Vector2i(8, 5), "Back-mounted camera projects into (8,5) behind the wall")
	g.update_pillar_occlusion([] as Array[Vector2i])
	assert_true(g.faded_pillar_cells.has(Vector2i(8, 6)), "Camera behind wall at (8,5) fades wall (8,6)")


func test_wall_renderer_autotiles_horizontal_single_wide_and_vertical_walls() -> void:
	var g: TacticalGrid = _make_prop_grid()

	# 1. Horizontal wall facing the screen (`(5, 4), (6, 4), (7, 4)`):
	for wx in [5, 6, 7]:
		g.set_tile_type(Vector2i(wx, 4), TacticalGrid.TileType.WALL)

	var left_end: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(5, 4))
	var mid_seg: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(6, 4))
	var right_end: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(7, 4))
	assert_eq(
		int(left_end["kind"]),
		int(WallRenderer.WallSegmentKind.HORIZONTAL_LEFT_END),
		"Left end of horizontal wall uses HORIZONTAL_LEFT_END (L(12,7)+R(6,7) + (2,0) top border)"
	)
	assert_eq(
		int(mid_seg["kind"]),
		int(WallRenderer.WallSegmentKind.HORIZONTAL_MIDDLE),
		"Middle of horizontal wall uses HORIZONTAL_MIDDLE ((6,7) + (2,0) top border)"
	)
	assert_eq(
		int(right_end["kind"]),
		int(WallRenderer.WallSegmentKind.HORIZONTAL_RIGHT_END),
		"Right end of horizontal wall uses HORIZONTAL_RIGHT_END (L(6,7)+R(11,7) + (2,0) top border)"
	)

	# 2. 1-tile-wide vertical wall in the middle of the map (`(12, 5), (12, 6), (12, 7)`):
	for wy in [5, 6, 7]:
		g.set_tile_type(Vector2i(12, wy), TacticalGrid.TileType.WALL)

	var vert_top_5: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(12, 5))
	var vert_top_6: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(12, 6))
	var vert_south_face: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(12, 7))
	assert_eq(
		int(vert_top_5["kind"]),
		int(WallRenderer.WallSegmentKind.VERTICAL_TOP),
		"Upper vertical wall cell (12,5) uses VERTICAL_TOP (L(3,1)+R(1,1) + black roof)"
	)
	assert_eq(
		int(vert_top_6["kind"]),
		int(WallRenderer.WallSegmentKind.VERTICAL_TOP),
		"Middle vertical wall cell (12,6) uses VERTICAL_TOP (L(3,1)+R(1,1) + black roof)"
	)
	assert_eq(
		int(vert_south_face["kind"]),
		int(WallRenderer.WallSegmentKind.SINGLE_WIDE_FACING_SCREEN),
		"Southmost 1-tile-wide wall cell (12,7) uses SINGLE_WIDE_FACING_SCREEN (L(12,7)+R(11,7) + L(4,2)+R(5,2) top border)"
	)
	assert_eq(int(vert_top_5["anchor_row"]), 7, "Vertical wall (12,5) anchors cutaway row to South face (row 7) for seamless side fade")
	assert_eq(int(vert_top_6["anchor_row"]), 7, "Vertical wall (12,6) anchors cutaway row to South face (row 7) for seamless side fade")
	assert_eq(int(vert_south_face["anchor_row"]), 7, "South face (12,7) anchors cutaway row to row 7")
	assert_eq(vert_top_5["piece_id"] as StringName, &"north_end_1x1", "Northmost 1-thick vertical wall cell selects WallNorthEnd1x1.tscn")
	assert_eq(vert_top_6["piece_id"] as StringName, &"vert_middle", "Middle 1-thick vertical wall cell selects WallVertMiddle.tscn")
	assert_eq(vert_south_face["piece_id"] as StringName, &"south_end_1x1", "Southmost 1-thick vertical wall cell selects WallSouthEnd1x1.tscn")
	_assert_approx(
		WallRenderer.encode_wall_row_alpha(7) * 255.0,
		197.0,
		"Cutaway alpha tag encodes logical row (190 + 7 = 197)"
	)


func test_wall_piece_scenes_load_and_neighbor_selector_distinguishes_pillar_corners_and_junctions() -> void:
	WallRenderer.clear_wall_piece_cache()
	for piece_id: StringName in WallRenderer.WALL_PIECE_SCENES.keys():
		var path: String = String(WallRenderer.WALL_PIECE_SCENES[piece_id])
		var def: Dictionary = WallRenderer.get_wall_piece_definition(path)
		assert_false(def.is_empty(), "WallPiece scene loads cleanly: %s" % path)
		assert_eq(def["piece_id"] as StringName, piece_id, "WallPiece scene piece_id matches catalog for %s" % path)
		var layers: Array = def["layers"] as Array
		assert_gt(layers.size(), 0, "WallPiece scene %s extracts child Sprite2D/ColorRect draw layers" % path)

	var g: TacticalGrid = _make_prop_grid()

	# 1. Standalone 1x1 Pillar at (3, 5) vs. 1-thick Vertical South End at (12, 7)
	g.set_tile_type(Vector2i(3, 5), TacticalGrid.TileType.WALL)
	var pillar_info: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(3, 5))
	assert_eq(pillar_info["piece_id"] as StringName, &"pillar_1x1", "Standalone 1x1 wall cell selects WallPillar1x1.tscn")
	assert_eq(String(pillar_info["scene_path"]), "res://scenes/combat/walls/WallPillar1x1.tscn", "Standalone 1x1 pillar resolves to WallPillar1x1.tscn")

	# 2. L-Corners & T-Junctions:
	# Build a U/T shape: vertical left arm (6,3..5), horizontal bar (6..10, 5), vertical middle arm (8, 4..5), vertical right arm (10, 5..7)
	for y in [3, 4, 5]:
		g.set_tile_type(Vector2i(6, y), TacticalGrid.TileType.WALL)
	for x in [6, 7, 8, 9, 10]:
		g.set_tile_type(Vector2i(x, 5), TacticalGrid.TileType.WALL)
	g.set_tile_type(Vector2i(8, 4), TacticalGrid.TileType.WALL)
	for y in [5, 6, 7]:
		g.set_tile_type(Vector2i(10, y), TacticalGrid.TileType.WALL)

	var bl_corner: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(6, 5))
	var t_south: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(8, 5))
	var tr_corner: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(10, 5))
	var south_end: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(10, 7))

	assert_eq(bl_corner["piece_id"] as StringName, &"corner_bl", "Bottom-Left L-corner (6,5) selects WallCornerBL.tscn")
	assert_eq(t_south["piece_id"] as StringName, &"t_junction_south", "Inverted-T junction (8,5) selects WallTJunctionSouth.tscn")
	assert_eq(tr_corner["piece_id"] as StringName, &"corner_tr", "Top-Right L-corner turning South (10,5) selects WallCornerTR.tscn")
	assert_eq(south_end["piece_id"] as StringName, &"south_end_1x1", "South face of 1-thick vertical arm (10,7) selects WallSouthEnd1x1.tscn")

	# Verify North, South, West, East flush perimeter walls and 4 perimeter corners:
	var north_perim: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(4, 0))
	var south_perim: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(4, g.grid_height - 1))
	var west_perim: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(0, 4))
	var east_perim: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(g.grid_width - 1, 4))
	var perim_tl: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(0, 0))
	var perim_tr: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(g.grid_width - 1, 0))
	var perim_bl: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(0, g.grid_height - 1))
	var perim_br: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(g.grid_width - 1, g.grid_height - 1))
	assert_eq(north_perim["piece_id"] as StringName, &"perimeter_north", "North perimeter wall (y=0) selects WallPerimeterNorth.tscn")
	assert_eq(south_perim["piece_id"] as StringName, &"perimeter_south", "South perimeter wall (y=gh-1) selects WallPerimeterSouth.tscn")
	assert_eq(west_perim["piece_id"] as StringName, &"vert_right_edge", "West perimeter wall (x=0) selects flush WallVertRightEdge.tscn")
	assert_eq(east_perim["piece_id"] as StringName, &"vert_left_edge", "East perimeter wall (x=gw-1) selects flush WallVertLeftEdge.tscn")
	assert_eq(perim_tl["piece_id"] as StringName, &"perimeter_corner_tl", "Top-Left perimeter corner (0,0) selects WallPerimeterCornerTL.tscn")
	assert_eq(perim_tr["piece_id"] as StringName, &"perimeter_corner_tr", "Top-Right perimeter corner (gw-1,0) selects WallPerimeterCornerTR.tscn")
	assert_eq(perim_bl["piece_id"] as StringName, &"perimeter_corner_bl", "Bottom-Left perimeter corner (0,gh-1) selects WallPerimeterCornerBL.tscn")
	assert_eq(perim_br["piece_id"] as StringName, &"perimeter_corner_br", "Bottom-Right perimeter corner (gw-1,gh-1) selects WallPerimeterCornerBR.tscn")
	assert_true(g.is_2tile_wall_cell(Vector2i(4, g.grid_height - 1)), "South perimeter wall is a 2-tile-high wall cell that participates in cutaway fade")

	# 3. Placing a WallPiece prop override pins that specific `.tscn` scene to the cell while keeping TileType.WALL
	var custom_scene := load("res://scenes/combat/walls/WallPillar1x1.tscn") as PackedScene
	var custom_piece := track(custom_scene.instantiate()) as RoomProp
	assert_true(g.register_wall_piece_prop(Vector2i(7, 5), custom_piece), "WallPiece prop registers at (7,5)")
	assert_eq(g.get_tile_type(Vector2i(7, 5)), TacticalGrid.TileType.WALL, "WallPiece prop sets TileType.WALL on its footprint")
	var overridden_info: Dictionary = WallRenderer.classify_wall_cell(g, Vector2i(7, 5))
	assert_eq(overridden_info["piece_id"] as StringName, &"pillar_1x1", "Explicit WallPiece prop override takes precedence at (7,5)")


func test_self_unpin_hard_fight_resolves_or_is_interrupted() -> void:
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(4, 3)
	grid.heroine_cell = Vector2i(3, 3)
	var pinner := PatrolEnemy.new(&"hf_pinner", Vector2i(3, 2), Vector2.DOWN, [Vector2i(3, 2)])
	pinner.state = PatrolEnemy.State.ALERT
	sandbox.enemies = [pinner]
	sandbox._check_enemy_pin_or_melee(pinner)
	assert_true(tm.is_heroine_pinned, "Healthy heroine is pinned")

	tm.request_player_step(false, 1) # 1 pinned tick -> self-unpin
	assert_false(tm.is_heroine_pinned, "She self-unpins at TIER_4")
	assert_eq(pinner.state, PatrolEnemy.State.HARD_FIGHT, "Attacker is locked in a Hard Fight")
	assert_true(sandbox.is_heroine_in_hard_fight(), "Controller tracks the Hard Fight")

	var heroine_cell: Vector2i = grid.heroine_cell
	sandbox.command_protagonist_move(Vector2i.RIGHT)
	assert_eq(grid.heroine_cell, heroine_cell, "Heroine stays anchored while fighting")
	for _i in range(gs.balance.hard_fight_ticks):
		tm.request_player_step(false, 1)
	assert_false(pinner.is_active(), "Hard Fight ends with the attacker incapacitated")
	assert_false(sandbox.is_heroine_in_hard_fight(), "Hard Fight cleared")

	# A second alerted enemy reaching her mid-fight pins her and interrupts the fight.
	gs.reset_to_new_game()
	tm.reset_tick_manager()
	tm.register_actor(&"heroine", 80)
	var p1 := PatrolEnemy.new(&"hf_a", Vector2i(3, 2), Vector2.DOWN, [Vector2i(3, 2)])
	p1.state = PatrolEnemy.State.ALERT
	sandbox.enemies = [p1]
	grid.protagonist_cell = Vector2i(6, 3)
	grid.heroine_cell = Vector2i(3, 3)
	sandbox._check_enemy_pin_or_melee(p1)
	tm.request_player_step(false, 1)
	assert_eq(p1.state, PatrolEnemy.State.HARD_FIGHT, "First attacker in Hard Fight")
	var p2 := PatrolEnemy.new(&"hf_b", Vector2i(3, 4), Vector2.UP, [Vector2i(3, 4)])
	p2.state = PatrolEnemy.State.ALERT
	sandbox.enemies.append(p2)
	sandbox._check_enemy_pin_or_melee(p2)
	assert_true(tm.is_heroine_pinned, "Second enemy pins her mid-fight")
	assert_eq(p1.state, PatrolEnemy.State.ALERT, "Interrupted Hard Fight returns the first attacker to ALERT")
	assert_false(sandbox.is_heroine_in_hard_fight(), "Hard Fight interrupted")


func test_heroine_solo_speed_is_one_tile_per_tick() -> void:
	assert_eq(sandbox.companion.get_heroine_move_energy_cost(), gs.balance.heroine_move_energy_cost, "PASSIVE_FOLLOW regroups at 80")
	gs.heroine_stance = GameStateBus.HeroineStance.HOLD_COVER
	assert_eq(sandbox.companion.get_heroine_move_energy_cost(), 100, "Operating alone she walks 1 tile/tick")
	gs.heroine_stance = GameStateBus.HeroineStance.AUTONOMOUS_PURGE
	assert_eq(sandbox.companion.get_heroine_move_energy_cost(), 100, "AUTONOMOUS_PURGE walks 1 tile/tick")
	tm.request_player_step(false, 1)
	assert_eq(tm.get_actor_actions_next_tick(&"heroine"), 1, "Accumulator grants exactly 1 solo step per tick")


func test_crystal_is_the_only_rescue_and_shove_does_nothing() -> void:
	sandbox.enemies.clear()
	grid.protagonist_cell = Vector2i(4, 3)
	grid.heroine_cell = Vector2i(3, 3)
	var pinner := PatrolEnemy.new(&"cr_pinner", Vector2i(3, 2), Vector2.DOWN, [Vector2i(3, 2)])
	pinner.state = PatrolEnemy.State.ALERT
	sandbox.enemies = [pinner]
	gs.add_instability(55.0) # TIER_2: cannot self-unpin
	sandbox._check_enemy_pin_or_melee(pinner)
	assert_true(tm.is_heroine_pinned, "Heroine pinned at TIER_2")

	# Stepping onto her cell no longer shoves the attacker off.
	sandbox.command_protagonist_move(Vector2i.LEFT)
	assert_true(tm.is_heroine_pinned, "Protagonist cannot shove to rescue")
	assert_true(pinner.is_active(), "Attacker is untouched")

	# Crystal hand-off restores mana; she climbs back to TIER_3+ and breaks free herself.
	gs.crystal_charge = 100.0
	assert_true(sandbox.try_use_crystal(), "Crystal hand-off succeeds in range")
	assert_false(tm.is_heroine_pinned, "Restored mana lets her self-unpin")
	assert_eq(pinner.state, PatrolEnemy.State.HARD_FIGHT, "Attacker is locked into a Hard Fight")
	_assert_approx(gs.crystal_charge, 0.0, "Crystal charge is spent")
	assert_false(sandbox.try_use_crystal(), "An empty crystal does nothing")


func test_crystal_throw_needs_range_and_line_of_sight() -> void:
	gs.crystal_charge = 50.0
	grid.heroine_cell = Vector2i(3, 3)
	grid.protagonist_cell = Vector2i(3 + int(gs.balance.crystal_throw_range_tiles) + 2, 3)
	assert_false(sandbox.try_use_crystal(), "Out of throw range")
	_assert_approx(gs.crystal_charge, 50.0, "Charge kept when the throw fails")
