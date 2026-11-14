extends GutTest
## The combat sim on the sandbox room: `SimGridMap` (paths, sight cones, cover), `CombatSim` and
## `CompanionController` (leash, swaps, `[Hold Close]`, Dash-Strike, pins, fights), `PatrolEnemy` (scent, the
## `?` grace tick, alert chase), items and fire, and what the overlay shows of it (`RoomOverlay`).
## The room is `SandboxRoomFixture`; the painted room and its view are tested in `test_room_view.gd`.

var gs: GameStateBus
var body: HeroineBody
var tm: TickManagerBus
var sim: CombatSim
var overlay: RoomOverlay
var map: SimGridMap
var inventory: Inventory


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()
	body = gs.heroine

	map = SandboxRoomFixture.build_map(gs.balance.wall_camera_radius_tiles)
	sim = CombatSim.new(map, body, gs.balance)
	overlay = autofree(RoomOverlay.new()) as RoomOverlay
	overlay.bind(map, sim)
	sim.place_units(Vector2i(3, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	inventory = sim.protagonist.inventory
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(100.0)

	tm = autofree(TickManagerBus.new()) as TickManagerBus
	tm.bind_sim(sim)


func _heroine_actions_next_tick() -> int:
	return sim.heroine.energy.actions_after_grant(gs.balance.base_tick_energy_threshold, sim.heroine.get_action_energy_cost(gs.balance))


func _set_enemies(list: Array[PatrolEnemy]) -> void:
	sim.enemies.clear()
	for e in list:
		sim.add_enemy(e)


## An enemy that has seen the heroine where she stands now and is chasing her.
func _alerted_enemy(id: StringName, cell: Vector2i) -> PatrolEnemy:
	var e := PatrolEnemy.new(id, cell, Vector2.LEFT, [cell])
	sim.add_enemy(e)
	e.alert_on(sim.heroine.cell, true)
	return e


## The patrol type with different HP.
func _type_with_hp(max_hp: float) -> EnemyType:
	var type := PatrolEnemy.DEFAULT_TYPE.duplicate() as EnemyType
	type.max_hp = max_hp
	return type


func _assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])


func test_map_from_rows_reads_walls_cover_water_and_chair_rows() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#..P..#",
		"#.L-.~#",
		"#..|..#",
		"#######",
	])
	assert_eq(Vector2i(m.width, m.height), Vector2i(7, 5), "Size comes from the rows")
	assert_eq(m.get_tile_type(Vector2i(0, 0)), SimGridMap.TileType.WALL, "# is a wall")
	assert_true(m.is_walkable(Vector2i(1, 1)), ". is floor")
	assert_eq(m.get_tile_type(Vector2i(3, 1)), SimGridMap.TileType.PILLAR, "P is a pillar")
	assert_false(m.is_walkable(Vector2i(2, 2)), "L is low cover: it blocks movement")
	assert_true(m.has_line_of_sight(Vector2i(1, 2), Vector2i(4, 2), false, false), "Standing units see over low cover")
	assert_false(m.has_line_of_sight(Vector2i(1, 2), Vector2i(4, 2), true, false), "A crouching viewer does not")
	assert_eq(m.get_tile_type(Vector2i(5, 2)), SimGridMap.TileType.CONTAMINATED_WATER, "~ is contaminated water")
	assert_true(m.can_move_between(Vector2i(4, 2), Vector2i(3, 2)), "- is entered sideways")
	assert_false(m.can_move_between(Vector2i(3, 3), Vector2i(3, 2)), "- is not entered from below")
	assert_true(m.can_move_between(Vector2i(3, 2), Vector2i(3, 3)) == false, "- and | do not connect across axes")
	assert_false(m.can_move_between(Vector2i(2, 3), Vector2i(3, 3)), "| is not entered sideways")


func test_vision_counts_a_tile_once_a_quarter_of_it_is_covered() -> void:
	var m := SimGridMap.new()
	var band := func(bottom_y: float) -> PackedVector2Array:
		return PackedVector2Array([Vector2(1, 1), Vector2(10, 1), Vector2(10, bottom_y), Vector2(1, bottom_y)])
	_assert_approx(m.cell_coverage(band.call(7.5), Vector2i(3, 7)), 0.5, "Half of tile (3,7) is covered")
	assert_true(m.compute_covered_cells(band.call(7.3)).has(Vector2i(3, 7)), "30% covered counts as seen")
	assert_false(m.compute_covered_cells(band.call(7.2)).has(Vector2i(3, 7)), "20% covered does not")
	m.set_vision_min_coverage(0.6)
	assert_false(m.compute_covered_cells(band.call(7.5)).has(Vector2i(3, 7)), "The threshold comes from the setting")
	m.set_vision_min_coverage(0.25)

	# Shadows are exact: a pillar hides the tile right behind it, but not the open tiles beside its shadow.
	m.set_tile_type(Vector2i(5, 7), SimGridMap.TileType.PILLAR)
	assert_false(
		m.is_cell_in_vision_cone(Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 7), 6.0, 145.0, false, false),
		"Tile straight behind the pillar is in shadow"
	)
	assert_true(
		m.is_cell_in_vision_cone(Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 5), 6.0, 145.0, false, false),
		"Open tile past the pillar's shadow edge is seen"
	)
	# A tile whose centre is just outside the cone still counts when enough of it is inside.
	var cone: PackedVector2Array = m.get_vision_polygon(m.cell_center(Vector2i(2, 3)), Vector2.RIGHT, 6.0, 90.0, false)
	var edge_cell := Vector2i(4, 5) # Centre sits exactly on the 45-degree edge: half of it is inside
	_assert_approx(m.cell_coverage(cone, edge_cell), 0.5, "Edge tile is half inside the cone", 0.03)
	assert_true(m.is_cell_in_vision_cone(Vector2i(2, 3), Vector2.RIGHT, edge_cell, 6.0, 90.0, false, false), "Edge tile counts as seen")


func test_grid_astar_cardinal_pathfinding() -> void:
	assert_eq(map.width, 21, "Default sandbox room width is 21 tiles")
	assert_eq(map.height, 15, "Default sandbox room height is 15 tiles")
	assert_eq(map.astar.diagonal_mode, AStarGrid2D.DIAGONAL_MODE_NEVER, "AStarGrid2D must lock diagonal movement")

	var path: Array[Vector2i] = map.get_grid_path(Vector2i(2, 4), Vector2i(7, 4), false)
	assert_gt(path.size(), 5, "Path around pillar at (5,4) must detour cardinally")
	for i in range(path.size() - 1):
		assert_eq(
			map.manhattan_distance(path[i], path[i + 1]),
			1,
			"Every AStarGrid2D step must be strictly 1 cardinal tile"
		)


func test_vision_cone_145_deg_and_low_cover_crouch_occlusion() -> void:
	# Pillar at (5, 4) blocks line of sight between (3, 4) and (7, 4)
	assert_false(
		map.has_line_of_sight(Vector2i(3, 4), Vector2i(7, 4), false, false),
		"Tall pillar at (5,4) must block line-of-sight regardless of posture"
	)

	# Waist-high Low_Cover at (8, 7):
	# 1. Standing enemy at (10, 7) looking LEFT toward standing player at (7, 7) -> VISIBLE (looks over Low_Cover)
	assert_true(
		map.is_cell_in_vision_cone(Vector2i(10, 7), Vector2.LEFT, Vector2i(7, 7), 5.0, 145.0, false, false),
		"Standing enemy sees standing player across waist-high Low_Cover"
	)
	# 2. Standing enemy at (10, 7) looking LEFT toward CROUCHING player at (7, 7) -> BLOCKED by Low_Cover!
	assert_false(
		map.is_cell_in_vision_cone(Vector2i(10, 7), Vector2.LEFT, Vector2i(7, 7), 5.0, 145.0, false, true),
		"Waist-high Low_Cover must block enemy line-of-sight when player is crouching behind it"
	)
	# 3. On open floor (no Low_Cover between (10, 6) and (7, 6)), standing enemy spots crouching player equally!
	assert_true(
		map.is_cell_in_vision_cone(Vector2i(10, 6), Vector2.LEFT, Vector2i(7, 6), 5.0, 145.0, false, true),
		"On open floor without Low_Cover, enemy 5-tile cone spots crouching units equally"
	)


func test_companion_leash_doorway_swap_and_synchronized_crouch() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 7)
	sim.heroine.cell = Vector2i(2, 7)

	# 1. Step LEFT onto heroine's cell (2, 7) -> Must auto-swap cells (0 doorway blocking!)
	var moved_swap: bool = sim.command_move(Vector2i.LEFT)
	assert_true(moved_swap, "Stepping onto heroine cell must succeed via doorway swap")
	assert_eq(sim.protagonist.cell, Vector2i(2, 7), "Protagonist moved to (2,7)")
	assert_eq(sim.heroine.cell, Vector2i(3, 7), "Heroine swapped to (3,7)")

	# 2. Walk RIGHT 3 steps -> Heroine steps smoothly 1 tile per step (never falls behind or teleports 2 tiles!)
	sim.command_move(Vector2i.RIGHT) # swaps back: P=(3,7), H=(2,7)
	sim.command_move(Vector2i.RIGHT) # P=(4,7), H steps 1 tile to (3,7)
	assert_eq(sim.protagonist.cell, Vector2i(4, 7), "Protagonist at (4,7)")
	assert_eq(sim.heroine.cell, Vector2i(3, 7), "Heroine smoothly steps 1 tile to (3,7) without falling behind")

	sim.command_move(Vector2i.RIGHT) # P=(5,7), H steps 1 tile to (4,7)
	assert_eq(sim.protagonist.cell, Vector2i(5, 7), "Protagonist at (5,7)")
	assert_eq(sim.heroine.cell, Vector2i(4, 7), "Heroine smoothly steps 1 tile to (4,7)")

	# 3. Synchronized Crouch keeps aura_scent_radius identical to standing AND scales step ticks by x2 (2 ticks/step)
	var standing_aura: float = body.aura_scent_radius
	var tick_before_crouch_step: int = sim.tick_count
	sim.command_toggle_crouch()
	assert_true(sim.heroine.is_crouching, "Crouch toggled on")
	_assert_approx(body.aura_scent_radius, standing_aura, "Crouching uses the exact same aura_scent_radius as standing")

	sim.command_move(Vector2i.RIGHT) # P=(6,7), H=(5,7) while crouching
	assert_eq(
		sim.tick_count - tick_before_crouch_step,
		2,
		"Crouched step must advance 2 combat ticks (0.5 tiles/tick)"
	)
	assert_eq(sim.heroine.cell, Vector2i(5, 7), "Heroine stays 1 tile behind protagonist while crouching without teleporting")


func test_separated_follow_ai_los_mode_switch_and_pin_lock() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 7)
	sim.heroine.cell = Vector2i(2, 7)
	sim.heroine.facing = Vector2.RIGHT

	# 1. Switch to HOLD_COVER while adjacent (heroine can see protagonist)
	var mode_ok: bool = sim.command_toggle_heroine_mode()
	assert_true(mode_ok, "Mode switch succeeds when adjacent")
	assert_eq(sim.heroine.stance, Heroine.Stance.HOLD_COVER, "Heroine is now in HOLD_COVER")

	# 2. A pillar between them blocks [Q], even 2 tiles apart: pillar (5, 5) sits between (4, 5) and (6, 5).
	sim.heroine.cell = Vector2i(4, 5)
	sim.protagonist.cell = Vector2i(6, 5)
	assert_false(sim.command_toggle_heroine_mode(), "Mode switch is blocked without line of sight")
	assert_eq(sim.heroine.stance, Heroine.Stance.HOLD_COVER, "Remains in HOLD_COVER")

	# 3. Clear line of sight but beyond her vision range also blocks [Q].
	sim.heroine.cell = Vector2i(2, 2)
	sim.protagonist.cell = Vector2i(2, 12)
	assert_false(sim.command_toggle_heroine_mode(), "Mode switch is blocked beyond her vision range")

	# 4. Within range with clear line of sight [Q] works whichever way she faces.
	sim.heroine.cell = Vector2i(2, 7)
	sim.protagonist.cell = Vector2i(2, 4)
	sim.heroine.facing = Vector2.DOWN # Facing away from him
	var mode_back: bool = sim.command_toggle_heroine_mode()
	assert_true(mode_back, "Mode switch succeeds while protagonist is in heroine's sight")
	assert_eq(sim.heroine.stance, Heroine.Stance.PASSIVE_FOLLOW, "Switched back to PASSIVE_FOLLOW")

	# Verify that at `80 Energy/tile` (`1.25 tiles/tick`, `5 tiles per 4 ticks`), the separated heroine
	# catches up even while the protagonist walks (`100 Energy/tile = 1.0 tile/tick`)!
	sim.protagonist.cell = Vector2i(4, 2)
	sim.heroine.cell = Vector2i(1, 2) # 3 tiles behind (2 tiles separated from adjacent)
	# Walk protagonist East 8 steps (from (4,2) -> (12,2)) at 1.0 tile/tick:
	# Heroine at 1.25 tiles/tick gains +0.25 tiles/tick (1 extra tile every 4 ticks) and catches up to adjacent!
	for _walk_step in range(8):
		sim.command_move(Vector2i.RIGHT)
	assert_eq(
		map.manhattan_distance(sim.protagonist.cell, sim.heroine.cell),
		1,
		"Heroine (80 Energy/tile = 1.25x) catches up to walking protagonist (100 Energy/tile = 1.0x)"
	)

	# 5. Pin Lock Verification: When an ALERT enemy pins the heroine, she stays immobilized on her tile when player walks away
	sim.protagonist.cell = Vector2i(3, 4)
	sim.heroine.cell = Vector2i(2, 6)
	sim.heroine.facing = Vector2.DOWN
	var pinner := _alerted_enemy(&"pinner", Vector2i(2, 5)) # Behind her
	body.add_instability(55.0) # TIER_2: she cannot self-unpin, so the pin persists
	sim.check_contact(pinner)
	assert_true(sim.pins.is_heroine_pinned(), "Contact from her blind spot pins her")

	sim.command_move(Vector2i.RIGHT) # Protagonist moves to (4, 4)
	assert_eq(sim.heroine.cell, Vector2i(2, 6), "Pinned heroine must NOT move with protagonist")
	assert_true(sim.pins.is_heroine_pinned(), "Walking away must NOT cancel heroine pin state")


func test_enemy_scent_drift_hold_close_and_1_tick_suspicious_grace() -> void:
	sim.enemies.clear()
	var enemy := PatrolEnemy.new(&"guard_test", Vector2i(6, 7), Vector2.UP, [Vector2i(6, 7)])
	sim.add_enemy(enemy)

	# Place couple behind pillar at (5, 5): Protagonist at (4, 5), Heroine at (4, 6)
	sim.protagonist.cell = Vector2i(4, 5)
	sim.heroine.cell = Vector2i(4, 6)

	# 1. Trigger Mana Scent Pulse -> Enemy at (6, 7) is within 3.5 tiles of (4, 6) (`dist = 2.23`)
	var smelled: bool = enemy.receive_mana_scent_pulse(sim.world)
	assert_true(smelled, "Enemy within aura_scent_radius detects scent pulse")
	assert_eq(enemy.state, PatrolEnemy.State.SCENT_DRIFT, "Enemy enters SCENT_DRIFT (~) state")
	assert_eq(
		enemy.get_action_energy_cost(gs.balance),
		200,
		"SCENT_DRIFT moves at half-speed (200 Energy/tile)"
	)

	# 2. Player holds `[Hold Her Close / Suppress Aura]` (`[E]`) behind the pillar at (5, 5)
	var hold_ok: bool = sim.command_hold_close(true)
	assert_true(hold_ok, "Couple adjacent to pillar can engage [Hold Close]")
	_assert_approx(body.aura_scent_radius, 0.0, "[Hold Close] immediately drops aura_scent_radius to 0.0")
	_assert_approx(
		ProtagonistPawn.hold_close_offset(sim.protagonist.cell, sim.heroine.cell, hold_ok).length(),
		ProtagonistPawn.HOLD_CLOSE_LEAN_PX,
		"[Hold Close] leans his sprite toward her"
	)

	# Enemy takes a tick action while aura is suppressed -> returns to PATROL!
	enemy.decide_goal(false, body.aura_scent_radius <= 0.01)
	assert_eq(enemy.state, PatrolEnemy.State.PATROL, "Enemy loses scent trail and returns to PATROL when aura is 0")

	# 3. Test 1-tick `?` SUSPICIOUS grace window vs `!` ALERT escalation:
	enemy.cell = Vector2i(8, 3)
	enemy.facing = Vector2.LEFT
	sim.protagonist.cell = Vector2i(5, 3) # Distance 3 tiles, inside 5-tile 145° cone
	sim.heroine.cell = Vector2i(2, 3)

	var v1: Enemy.VisionResult = enemy.evaluate_vision(sim.world)
	assert_true(v1.spotted, "Protagonist spotted in 5-tile cone")
	assert_false(v1.transitioned_to_alert, "First tick in cone must grant 1-tick `?` grace window")
	assert_eq(enemy.state, PatrolEnemy.State.SUSPICIOUS, "Enemy state is SUSPICIOUS (?)")

	# Protagonist steps behind pillar at (5, 4) -> moves to (4, 4) so pillar at (5, 4) or out-of-cone breaks sight
	sim.protagonist.cell = Vector2i(2, 3) # Distance 6 tiles (outside 5-tile cone)
	var v2: Enemy.VisionResult = enemy.evaluate_vision(sim.world)
	assert_false(v2.spotted, "Stepping out of cone breaks sight")
	assert_eq(
		enemy.state,
		PatrolEnemy.State.SCENT_DRIFT,
		"Breaking sight during 1-tick `?` grace downgrades enemy to quiet check instead of `!` ALERT"
	)


func test_illuminated_dash_assassination_and_zero_knockback_double_enemy_chain() -> void:
	# 1. Test `[F]` 6-tile Illuminated Dash-Assassination inside East Wall Camera (at (14, 1), radius 7.0)
	sim.enemies.clear()
	var cam_enemy := PatrolEnemy.new(&"cam_guard", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5), Vector2i(14, 9)])
	sim.add_enemy(cam_enemy)

	sim.protagonist.cell = Vector2i(9, 5)
	sim.heroine.cell = Vector2i(10, 5) # 4 tiles away from (14, 5) <= 6-tile Dash range
	overlay.refresh()

	assert_true(map.is_cell_camera_lit(cam_enemy.cell), "Enemy at (14,5) is illuminated by Wall Camera")
	assert_gt(overlay.intent_arrows.size(), 0, "Camera-lit enemy must reveal 3-tick floor patrol intention arrows")

	var dash_ok: bool = sim.command_dash()
	assert_true(dash_ok, "Heroine executes [F] 6-tile Dash-Assassination on camera-lit unalerted enemy")
	assert_false(cam_enemy.is_active(), "Target enemy is incapacitated in 1 tick")
	assert_eq(sim.heroine.cell, Vector2i(14, 5), "Heroine leaped onto enemy cell (14,5)")
	_assert_approx(body.mana_total, 95.0, "Dash-Assassination costs 5.0 mana")
	assert_eq(body.heroine_dash_cd, 7, "Dash cooldown is set to 8 ticks and ticked down 1 on step (7 remaining)")

	# 2. Zero-knockback Peak with 2 enemies at her back (she faces RIGHT after the dash):
	sim.enemies.clear()
	var pin_enemy_1 := _alerted_enemy(&"pin_1", Vector2i(14, 4))
	var pin_enemy_2 := _alerted_enemy(&"pin_2", Vector2i(14, 6))

	body.add_instability(55.0) # TIER_2: no self-unpin, rescue window = 3 ticks
	sim.check_contact(pin_enemy_1)
	assert_eq(sim.pins.heroine_pinner, pin_enemy_1, "Enemy #1 pins heroine from her blind spot")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "Enters OBSERVATION_LOOP")

	# Advance pinned ticks until instability reaches 100% (Peak)
	sim.command_wait() # 70
	sim.command_wait() # 85
	sim.command_wait() # 100 -> Peak!

	# Verify Zero Knockback:
	# - Enemy #1 (pinning enemy) is incapacitated by her Peak discharge
	# - Enemy #2 (adjacent at (14,6)) suffered ZERO knockback and immediately chained a follow-up encounter
	#   on the helpless heroine during `recovery_cooldown` (`TIER_0_DEPLETED`)!
	assert_false(pin_enemy_1.is_active(), "Enemy #1 is incapacitated by Peak")
	assert_true(pin_enemy_2.is_active(), "Enemy #2 is NOT knocked back or incapacitated by Enemy #1's Peak")
	assert_eq(
		sim.pins.heroine_pinner,
		pin_enemy_2,
		"Adjacent Enemy #2 immediately initiates a follow-up encounter during recovery_cooldown (Zero Knockback)"
	)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "OBSERVATION_LOOP continues for Enemy #2")


func test_post_recovery_regroup_strictly_turn_based_and_never_kos_enemies() -> void:
	# Regression test for post-recovery real-time runaway / auto-KO bug:
	# Verifies that:
	# 1. When an ALERT enemy approaches the protagonist and heroine from the protagonist's side,
	#    `is_protagonist_restrained` / `RESCUE_AUTO_TICK` is NEVER triggered by standard patrol enemies.
	# 2. After the heroine Peaks (`recovery_cooldown = 6`) and finishes recovering (`recovery_cooldown == 0`),
	#    running real-time `_process(delta)` frames without player input moves her 0 tiles and advances 0 ticks.
	# 3. When the player advances turns (`Space` / `WASD`), the recovered heroine moves at most 1 cardinal
	#    tile per tick, routes around active enemies on the map, and NEVER KOs enemies along the way!
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(4, 3)
	sim.heroine.cell = Vector2i(3, 3)

	# Enemy #1 starts next to the PROTAGONIST at (5, 3) and goes for the heroine at (3, 3), who faces away.
	# He stands on its path, so it knocks him aside: (4, 4) is walled off here, so he lands on (4, 2).
	map.set_tile_type(Vector2i(4, 4), SimGridMap.TileType.PILLAR)
	sim.heroine.facing = Vector2.LEFT
	var pinner := _alerted_enemy(&"pinner", Vector2i(5, 3))
	# Enemy #2 patrols far enough not to smell her, and is later put on her regroup route
	var blocker_enemy := PatrolEnemy.new(&"blocker", Vector2i(14, 11), Vector2.DOWN, [Vector2i(14, 11)])
	sim.add_enemy(blocker_enemy)

	body.add_instability(55.0) # TIER_2: no self-unpin, so the pin resolves only via Peak

	sim.command_wait() # pinner steps into (4, 3), knocks him to (4, 2), and pins her from behind
	assert_eq(sim.protagonist.cell, Vector2i(4, 2), "He is knocked aside, perpendicular to the enemy's path")
	assert_eq(pinner.cell, Vector2i(4, 3), "The enemy carries on into his old cell")
	assert_true(sim.pins.is_heroine_pinned(), "Heroine is pinned at (3,3)")
	assert_false(sim.pins.is_protagonist_restrained(), "Enemies going for her never restrain him")

	# 2. Protagonist walks East while heroine is pinned:
	#    Walking advances combat ticks (+15.0 instability/tick): 55 -> 70 -> 85.
	sim.command_move(Vector2i.RIGHT) # P=(5,2), +15% instability
	assert_eq(sim.heroine.cell, Vector2i(3, 3), "Heroine remains pinned at (3,3)")
	assert_true(sim.pins.is_heroine_pinned(), "Heroine is still pinned")
	sim.command_move(Vector2i.RIGHT) # P=(6,2), 85% instability, still pinned
	assert_true(sim.pins.is_heroine_pinned(), "Pin persists below 100% instability")

	# `Space` in OBSERVATION_LOOP advances 1 tick: 85 -> 100 -> Peak!
	sim.command_wait()

	assert_false(pinner.is_active(), "Pinning enemy #1 incapacitated by Peak")
	assert_true(blocker_enemy.is_active(), "Blocker enemy is still active")
	assert_false(sim.pins.is_heroine_pinned(), "Heroine is no longer pinned after Peak")
	assert_false(sim.pins.is_protagonist_restrained(), "Protagonist is NOT restrained after heroine Peak")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Mode must be strictly STEP_DRIVEN")
	assert_eq(body.recovery_cooldown, 6, "Heroine enters 6-tick recovery_cooldown")
	_assert_approx(body.instability_gauge, 100.0, "Instability held at 100 during the collapse")

	# 3. Walk protagonist to (10, 3) while heroine ticks down recovery_cooldown (6 ticks)
	sim.command_move(Vector2i.RIGHT) # P=(7,3), recovery_cooldown = 5
	sim.command_move(Vector2i.RIGHT) # P=(8,3), recovery_cooldown = 4
	sim.command_move(Vector2i.RIGHT) # P=(9,3), recovery_cooldown = 3
	sim.command_move(Vector2i.RIGHT) # P=(10,3), recovery_cooldown = 2
	sim.command_wait()                 # wait tick, recovery_cooldown = 1
	assert_eq(sim.heroine.cell, Vector2i(3, 3), "Heroine must stay collapsed at (3,3) while recovery_cooldown > 0")

	# 6th tick: recovery_cooldown ticks 1 -> 0!
	sim.command_wait()
	assert_eq(body.recovery_cooldown, 0, "Heroine has now recovered (recovery_cooldown == 0)")
	_assert_approx(body.instability_gauge, 40.0, "The Peak reset applies when she stands up")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Mode must remain STEP_DRIVEN after recovery")

	# 4. Simulate 10 seconds of real-time `_process(delta)` with NO player input:
	#    Heroine must NOT move a single pixel/tile and tick count must NOT advance!
	var cell_after_recovery: Vector2i = sim.heroine.cell
	var tick_after_recovery: int = sim.tick_count
	for _frame in range(40):
		tm._process(0.25)
	assert_eq(sim.tick_count, tick_after_recovery, "No ticks may advance in _process() without player input")
	assert_eq(sim.heroine.cell, cell_after_recovery, "Heroine must NOT travel in real-time disregarding game ticks")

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
	blocker_enemy.cell = Vector2i(6, 2)
	blocker_enemy.patrol_waypoints = [Vector2i(6, 2)]
	blocker_enemy.facing = Vector2.DOWN
	blocker_enemy.state = PatrolEnemy.State.PATROL

	# Weakened after the Peak she regroups at half speed for `peak_weakened_ticks`, so allow extra ticks.
	for _step in range(30):
		if map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell) == 1:
			break
		var prev_h: Vector2i = sim.heroine.cell
		sim.command_wait()
		var step_dist: int = map.manhattan_distance(prev_h, sim.heroine.cell)
		assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Mode must stay STEP_DRIVEN during regroup")
		assert_true(step_dist <= 2, "Heroine moves at 80 Energy/tile (1.25 tiles/tick: 1 step on 3 ticks, 2 steps on 4th tick)")
		assert_true(
			map.manhattan_distance(sim.heroine.cell, blocker_enemy.cell) > 1,
			"Heroine must route around active enemy's 1-tile grab zone while regrouping"
		)
		assert_true(blocker_enemy.is_active(), "Heroine must NEVER KO enemies along the way while regrouping")

	gs.balance.aura_pulse_interval_ticks = saved_pulse_interval
	assert_eq(
		map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell),
		1,
		"Heroine cleanly regroups to an adjacent cell to the protagonist"
	)


func test_fog_of_war_enemy_visibility_heroine_intent_preview_and_2nd_step_cone_brake() -> void:
	# 1. Verify enemies in unlit Fog of War are NOT visible to the player (`is_enemy_visible_to_player == false`)
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(2, 7)
	sim.protagonist.facing = Vector2.LEFT
	sim.heroine.cell = Vector2i(1, 7)
	sim.heroine.facing = Vector2.LEFT

	var fog_enemy := PatrolEnemy.new(&"fog_guard", Vector2i(8, 12), Vector2.UP, [Vector2i(8, 12)])
	var cam_enemy := PatrolEnemy.new(&"cam_guard", Vector2i(14, 3), Vector2.DOWN, [Vector2i(14, 3)])
	_set_enemies([fog_enemy, cam_enemy])
	overlay.refresh()

	assert_false(
		sim.is_enemy_visible_to_player(fog_enemy),
		"Enemy in unlit Fog of War (outside player sight and camera light) must NOT be displayed"
	)
	assert_true(
		sim.is_enemy_visible_to_player(cam_enemy),
		"Enemy inside Wall Camera light IS displayed"
	)

	# She hides in the fog by the enemy rule: shown inside his cone or his sense halo, hidden further behind him,
	# shown in debug mode. Her scent ring hides with her.
	assert_true(overlay.is_heroine_shown(), "Heroine in front of him (inside his cone) is shown")
	sim.heroine.cell = Vector2i(3, 7)
	overlay.refresh()
	assert_true(overlay.is_heroine_shown(), "Heroine right behind him is inside his sense halo")
	assert_true(overlay.is_scent_ring_shown(), "Her scent ring shows while she is visible")
	sim.heroine.cell = Vector2i(4, 7)
	overlay.refresh()
	assert_false(overlay.is_heroine_shown(), "Heroine two tiles behind him in unlit fog is hidden")
	assert_false(overlay.is_scent_ring_shown(), "Her scent ring hides with her")
	assert_false(sim.is_enemy_visible_to_player(fog_enemy), "Her cone never reveals enemies to the player")
	overlay.show_heroine_debug = true
	assert_true(overlay.is_heroine_shown(), "Debug mode shows her through the fog")
	overlay.show_heroine_debug = false

	# His sense halo: an enemy right behind him is shown, even diagonally; one two tiles behind is not.
	var behind := PatrolEnemy.new(&"behind", Vector2i(3, 6), Vector2.UP, [Vector2i(3, 6)])
	var far_behind := PatrolEnemy.new(&"far_behind", Vector2i(5, 7), Vector2.UP, [Vector2i(5, 7)])
	_set_enemies([fog_enemy, cam_enemy, behind, far_behind])
	sim.heroine.cell = Vector2i(1, 7)
	overlay.refresh()
	assert_true(sim.is_enemy_visible_to_player(behind), "Diagonally behind him is inside the halo")
	assert_false(sim.is_enemy_visible_to_player(far_behind), "Two tiles behind him is outside the halo")
	_set_enemies([fog_enemy, cam_enemy])
	overlay.refresh()

	# 2. Verify Heroine Next-Turn Step Preview (`overlay.heroine_intent_cells`) distinguishes 1-tile vs. 2-tile turns:
	sim.enemies.clear()
	sim.heroine.cell = Vector2i(2, 2)
	sim.protagonist.cell = Vector2i(9, 2)
	sim.heroine.energy.value = 0 # 0 + 100 = 100 -> 1 step (80 cost, 20 leftover)
	overlay.refresh()
	assert_eq(
		overlay.heroine_intent_cells.size() - 1,
		1,
		"At 0/80 energy, heroine floor intent preview shows a 1-tile move"
	)

	sim.heroine.energy.value = 60 # 60 + 100 = 160 -> 2 steps (2 * 80 cost, 0 leftover)
	overlay.refresh()
	assert_eq(
		overlay.heroine_intent_cells.size() - 1,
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
	map.set_tile_type(Vector2i(2, 2), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(3, 1), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(3, 3), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(4, 1), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(4, 3), SimGridMap.TileType.PILLAR)
	sim.heroine.cell = Vector2i(3, 2)
	sim.protagonist.cell = Vector2i(12, 2)

	var cone_guard := PatrolEnemy.new(&"cone_guard", Vector2i(10, 2), Vector2.LEFT, [Vector2i(10, 2)])
	_set_enemies([cone_guard])
	sim.heroine.energy.value = 60 # 2-step turn queued!
	overlay.refresh()

	# Even though 2 actions are available, the preview and actual execution must brake at (4, 2) (1 tile)!
	assert_eq(
		overlay.heroine_intent_cells,
		[Vector2i(3, 2), Vector2i(4, 2)],
		"Preview brakes after 1 tile at the vision cone boundary instead of showing a 2-tile stumble into the cone"
	)

	sim.command_wait()
	assert_eq(
		sim.heroine.cell,
		Vector2i(4, 2),
		"Heroine brakes at (4, 2) after Step 1 instead of using Step 2 to stumble into the enemy vision cone at (5, 2)"
	)
	assert_eq(
		cone_guard.state,
		PatrolEnemy.State.PATROL,
		"Guard remains unalerted because heroine braked before entering the vision cone on her 2nd step"
	)


func test_protagonist_step_respects_directional_chair_rows() -> void:
	var chairs := CombatSim.new(SimGridMap.from_rows([
		"#######",
		"#.....#",
		"#..--.#",
		"#.....#",
		"#######",
	]), body, gs.balance)
	chairs.place_units(Vector2i(3, 1), Vector2.RIGHT, Vector2i(1, 1), Vector2.RIGHT)
	assert_false(chairs.command_move(Vector2i.DOWN), "Stepping into a horizontal chair row from the north is blocked")
	assert_eq(chairs.tick_count, 0, "A blocked step costs no time")
	chairs.place_units(Vector2i(2, 2), Vector2.RIGHT, Vector2i(1, 1), Vector2.RIGHT)
	assert_true(chairs.command_move(Vector2i.RIGHT), "Stepping into a horizontal chair row from the side is allowed")
	assert_eq(chairs.protagonist.cell, Vector2i(3, 2), "He is on the chair row")


func test_self_unpin_becomes_an_hp_fight_she_wins_or_another_pin_interrupts() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(4, 3)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.RIGHT
	var pinner := _alerted_enemy(&"hf_pinner", Vector2i(3, 2)) # Above her: blind spot
	sim.check_contact(pinner)
	assert_true(sim.pins.is_heroine_pinned(), "Healthy heroine is pinned from behind")

	var total_before: float = body.mana_total
	sim.command_wait() # 1 pinned tick -> self-unpin, then the first exchange
	assert_false(sim.pins.is_heroine_pinned(), "She self-unpins at TIER_4")
	assert_true(sim.fights.has(pinner), "The attacker is now in an ordinary fight with her")
	assert_true(sim.world.is_heroine_fighting(), "Sim tracks the fight")
	var expected_hit: float = gs.balance.heroine_attack_damage * gs.balance.alerted_damage_multiplier
	_assert_approx(pinner.hp, pinner.type.max_hp - expected_hit, "One exchange: she deals attack damage x alerted multiplier")

	var heroine_cell: Vector2i = sim.heroine.cell
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, heroine_cell, "Heroine stays anchored while fighting")
	for _i in range(20):
		if not pinner.is_active():
			break
		sim.command_wait()
	assert_false(pinner.is_active(), "The fight ends when the attacker's HP reaches 0")
	assert_false(sim.world.is_heroine_fighting(), "Fight cleared")
	var exchanges: int = int(ceilf(pinner.type.max_hp / expected_hit))
	var min_spent: float = gs.balance.self_unpin_mana_cost + exchanges * gs.balance.heroine_attack_mana_cost
	assert_true(body.mana_total <= total_before - min_spent + 0.01, "Every attack and every hit costs her mana")

	# A second alerted enemy reaching her blind spot mid-fight pins her and ends that fight.
	gs.reset_to_new_game()
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(6, 3)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.UP
	var p1 := _alerted_enemy(&"hf_a", Vector2i(3, 2)) # In front: a fight
	sim.check_contact(p1)
	assert_true(sim.fights.has(p1), "Contact inside her cone starts a fight")
	var p2 := _alerted_enemy(&"hf_b", Vector2i(3, 4)) # Behind
	sim.check_contact(p2)
	assert_true(sim.pins.is_heroine_pinned(), "Second enemy pins her mid-fight")
	assert_eq(p1.state, PatrolEnemy.State.ALERT, "The interrupted fighter returns to ALERT")
	assert_false(sim.world.is_heroine_fighting(), "Fight interrupted")


func test_escape_dash_after_self_unpin_puts_every_engaged_enemy_in_front() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(6, 3)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.UP
	var front := _alerted_enemy(&"front", Vector2i(3, 2))
	sim.check_contact(front)
	var back := _alerted_enemy(&"back", Vector2i(3, 4))
	sim.check_contact(back)
	assert_true(sim.pins.is_heroine_pinned(), "Pinned from behind while fighting the one in front")

	var mana_before: float = body.mana_total
	sim.command_wait() # self-unpin, escape dash on the same tick
	assert_false(sim.pins.is_heroine_pinned(), "She broke free")
	assert_ne(sim.heroine.cell, Vector2i(3, 3), "She dashed away from between them")
	assert_true(map.grid_distance(sim.heroine.cell, Vector2i(3, 3)) <= gs.balance.heroine_dash_range_tiles, "Within normal Dash range")
	assert_eq(body.heroine_dash_cd, gs.balance.heroine_dash_cooldown_ticks, "A normal Dash: the cooldown starts")
	assert_true(
		body.mana_total <= mana_before - gs.balance.self_unpin_mana_cost - gs.balance.heroine_dash_mana_cost + 0.01,
		"A normal Dash: it costs the Dash mana on top of the unpin"
	)


func test_fight_or_pin_is_decided_by_her_facing() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(5, 9)
	sim.heroine.cell = Vector2i(5, 7)
	sim.heroine.facing = Vector2.RIGHT
	var front := _alerted_enemy(&"front", Vector2i(6, 7))
	sim.check_contact(front)
	assert_true(sim.fights.has(front), "Contact inside her 145-degree cone starts a fight")
	assert_false(sim.pins.is_heroine_pinned(), "No pin when she sees it coming")

	var back := _alerted_enemy(&"back", Vector2i(4, 7))
	sim.check_contact(back)
	assert_eq(sim.pins.heroine_pinner, back, "Contact from her blind spot pins her")

	# While she is collapsed any contact pins her, even from the front.
	sim.pins.end_heroine_pin()
	back.incapacitate()
	front.incapacitate()
	body.trigger_peak()
	var front_again := _alerted_enemy(&"front_again", Vector2i(6, 7))
	sim.check_contact(front_again)
	assert_eq(sim.pins.heroine_pinner, front_again, "Collapsed: she cannot fight, so contact pins her")


func test_long_fight_drains_her_to_a_peak_that_incapacitates_nobody() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(5, 9)
	sim.heroine.cell = Vector2i(5, 7)
	sim.heroine.facing = Vector2.RIGHT
	var brute := _alerted_enemy(&"brute", Vector2i(6, 7))
	brute.type = _type_with_hp(1000.0)
	sim.check_contact(brute)
	assert_true(sim.world.is_heroine_fighting(), "Fight started")
	for _i in range(60):
		if body.is_heroine_collapsed():
			break
		sim.command_wait()
	assert_true(body.is_heroine_collapsed(), "Enemy hits drained her to a Peak")
	assert_true(brute.is_active(), "A Peak from hits incapacitates nobody")
	assert_eq(sim.pins.heroine_pinner, brute, "She collapses and the enemy pins her")


func test_dash_strike_deals_assassination_damage_and_strong_enemies_survive() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(9, 5)
	sim.heroine.cell = Vector2i(10, 5)
	var tough := PatrolEnemy.new(&"tough", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5)])
	sim.add_enemy(tough)
	tough.type = _type_with_hp(gs.balance.assassination_damage * 2.0)
	assert_true(sim.command_dash(), "Dash fires on the lit, unalerted target")
	assert_true(tough.is_active(), "An enemy with more HP than assassination_damage survives")
	assert_true(tough.hp <= tough.type.max_hp - gs.balance.assassination_damage + 0.01, "It took assassination_damage")
	assert_eq(map.manhattan_distance(sim.heroine.cell, tough.cell), 1, "She lands next to it")
	assert_true(sim.fights.has(tough), "The fight continues")


func test_knock_aside_to_a_free_side_or_swap_when_both_sides_are_blocked() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 7)
	sim.heroine.cell = Vector2i(2, 7)
	var e := _alerted_enemy(&"charger", Vector2i(6, 7))
	for _i in range(5):
		if sim.protagonist.cell != Vector2i(3, 7):
			break
		sim.command_wait()
	assert_true(
		sim.protagonist.cell == Vector2i(3, 6) or sim.protagonist.cell == Vector2i(3, 8),
		"Knocked 1 tile to a side, perpendicular to the enemy's path (got %s)" % str(sim.protagonist.cell)
	)
	assert_eq(e.cell, Vector2i(3, 7), "The enemy carries on")

	# Both sides blocked: they swap places.
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 7)
	sim.heroine.cell = Vector2i(2, 7)
	map.set_tile_type(Vector2i(3, 6), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(3, 8), SimGridMap.TileType.PILLAR)
	var e2 := _alerted_enemy(&"charger_2", Vector2i(6, 7))
	var before: Vector2i = e2.cell
	for _i in range(5):
		if sim.protagonist.cell != Vector2i(3, 7):
			break
		before = e2.cell
		sim.command_wait()
	assert_eq(sim.protagonist.cell, before, "Both sides blocked: he swaps into the enemy's cell")
	assert_eq(e2.cell, Vector2i(3, 7), "The enemy takes his cell")


func test_enemy_goes_for_the_protagonist_while_she_is_pinned_and_she_frees_him_by_fighting() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(10, 7)
	sim.heroine.cell = Vector2i(3, 7)
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null) # Held elsewhere (a trap)
	var hunter := PatrolEnemy.new(&"hunter", Vector2i(11, 7), Vector2.LEFT, [Vector2i(11, 7)])
	sim.add_enemy(hunter)
	hunter.alert_on(sim.protagonist.cell, false)
	hunter.remember_sighting(sim.heroine.cell, true)
	assert_eq(hunter.select_chase_target(true), Enemy.ChaseTarget.PROTAGONIST, "She is pinned: it goes for him")
	sim.command_wait()
	assert_true(sim.pins.is_protagonist_restrained(), "Contact pins the protagonist")
	assert_eq(sim.pins.protagonist_pinner, hunter, "PinSystem records who holds him")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "He is spotted: no observation presentation")

	# She is freed and drops everything to go for his attacker.
	sim.pins.end_heroine_pin()
	body.add_instability(-body.instability_gauge)
	for _i in range(40):
		if not sim.pins.is_protagonist_restrained():
			break
		sim.command_wait()
	assert_false(sim.pins.is_protagonist_restrained(), "When she reaches it, it lets him go")
	assert_true(sim.fights.has(hunter), "and fights her")
	assert_true(sim.protagonist.is_downed, "He stays incapacitated")

	# Down: no moving, no items; a direction key still advances a tick.
	var p_cell: Vector2i = sim.protagonist.cell
	var t: int = sim.tick_count
	assert_false(sim.command_move(Vector2i.LEFT), "A downed protagonist cannot move")
	assert_eq(sim.protagonist.cell, p_cell, "He stays put")
	assert_eq(sim.tick_count, t + 1, "The key advanced one tick")
	inventory.set_crystal_charge(50.0)
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "A downed protagonist cannot use items")

	var mana_before_fight: float = body.mana_total
	for _i in range(40):
		if not hunter.is_active():
			break
		sim.command_wait()
	assert_false(hunter.is_active(), "She wins the fight (HP to 0)")
	assert_true(body.mana_total < mana_before_fight - gs.balance.heroine_attack_mana_cost, "It fought back: its hits cost her mana")

	var mana_before_revive: float = body.mana_total
	for _i in range(20):
		if not sim.protagonist.is_downed:
			break
		sim.command_wait()
	assert_true(sim.log.last_of_kind(CombatEvents.ProtagonistRevived) != null and not sim.protagonist.is_downed, "She goes to him and brings him back")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), 1, "She revives him from next to him")
	_assert_approx(mana_before_revive - body.mana_total, gs.balance.protagonist_revive_mana_cost, "Reviving costs protagonist_revive_mana_cost", 0.5)
	assert_true(sim.command_move(Vector2i.UP) or sim.command_move(Vector2i.DOWN), "He can move again")


func test_holder_lets_him_go_for_a_tier0_heroine_fail_forward() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(10, 7)
	sim.heroine.cell = Vector2i(7, 6)
	var holder := PatrolEnemy.new(&"holder", Vector2i(11, 7), Vector2.LEFT, [Vector2i(11, 7)])
	sim.add_enemy(holder)
	holder.state = PatrolEnemy.State.ALERT
	sim.pins.set_protagonist_restrained(true, holder)
	body.trigger_peak() # She is collapsed at TIER_0, inside its cone
	sim.command_wait()
	assert_false(sim.pins.is_protagonist_restrained(), "It lets him go when it sees her at TIER_0")
	assert_eq(holder.select_chase_target(false), Enemy.ChaseTarget.HEROINE, "and goes for her")
	for _i in range(10):
		if sim.pins.is_heroine_pinned():
			break
		sim.command_wait()
	assert_eq(sim.pins.heroine_pinner, holder, "It pins her during the collapse")
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_HARD_ESCALATION, "A collapse re-pin is the TIER_0 grab")


func test_enemies_chase_the_last_seen_position_then_give_up() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 12)
	sim.heroine.cell = Vector2i(2, 12)
	var chaser := PatrolEnemy.new(&"chaser", Vector2i(14, 2), Vector2.LEFT, [Vector2i(14, 2)])
	sim.add_enemy(chaser)
	chaser.alert_on(Vector2i(9, 2), true) # Saw her there earlier; she is gone now
	sim.command_wait()
	assert_eq(chaser.cell.y, 2, "It heads for the last seen cell, not her live position")
	assert_true(chaser.cell.x < 14, "It moved toward (9, 2)")
	for _i in range(8):
		sim.command_wait()
	assert_eq(chaser.last_seen_heroine_cell, Grid.NO_CELL, "Reaching the spot without seeing her clears the memory")
	assert_ne(chaser.state, PatrolEnemy.State.ALERT, "With nothing left to chase it stops chasing")


func test_molotov_breaks_the_pin_shields_her_and_blocks_paths() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(6, 7)
	sim.heroine.cell = Vector2i(3, 7)
	sim.heroine.facing = Vector2.RIGHT
	var pinner := _alerted_enemy(&"grabber", Vector2i(3, 6))
	sim.check_contact(pinner)
	body.add_instability(55.0)
	assert_true(sim.pins.is_heroine_pinned(), "Pinned")
	inventory.add(Items.MOLOTOV)
	var total_before: float = body.mana_total
	assert_true(sim.command_use_item(Items.MOLOTOV, Items.MOLOTOV.default_target(sim)), "Molotov thrown on the pinner")
	assert_false(sim.pins.is_heroine_pinned(), "Fire on the pinning enemy breaks the pin")
	assert_true(sim.world.is_burning(pinner.cell) and sim.world.is_cell_lit(pinner.cell), "Its cell burns and gives light")
	assert_true(body.mana_total <= total_before - gs.balance.molotov_heroine_shield_mana_cost + 0.01, "Her uniform shielded her for its mana cost")
	assert_eq(inventory.count(Items.MOLOTOV), 0, "One Molotov used")
	assert_false(sim.is_game_over, "Clothed: no Game Over")
	assert_false(sim.pins.is_heroine_pinned(), "An enemy standing in fire cannot grab her again")
	var path: Array[Vector2i] = map.get_grid_path_avoiding(Vector2i(1, 7), Vector2i(5, 7), sim.world.get_burning_cells(), {}, 1.0, false)
	for c in path:
		assert_false(sim.world.is_burning(c), "Burning cells block pathfinding")


func test_fire_burns_enemies_each_tick_and_they_run_for_the_nearest_safe_tile() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(2, 12)
	sim.heroine.cell = Vector2i(2, 11)
	var burner := PatrolEnemy.new(&"burner", Vector2i(7, 12), Vector2.LEFT, [Vector2i(7, 12)])
	sim.add_enemy(burner)
	var bystander := PatrolEnemy.new(&"bystander", Vector2i(9, 12), Vector2.LEFT, [Vector2i(9, 12)])
	sim.add_enemy(bystander)
	inventory.add(Items.MOLOTOV)
	sim.protagonist.cell = Vector2i(4, 12)
	var hp_before: float = burner.hp
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(7, 12)), "Thrown at the enemy")
	assert_true(hp_before - burner.hp >= gs.balance.molotov_fire_damage_per_tick - 0.01 or not sim.world.is_burning(burner.cell), "Fire damaged it on the tick it was in")
	var posted: Variant = sim.blackboard.get_post(&"burner", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_true(posted is Vector2i and not sim.world.is_burning(posted as Vector2i), "It posted its escape tile on the squad blackboard")
	for _i in range(3):
		if not sim.world.is_burning(burner.cell):
			break
		sim.command_wait()
	assert_false(sim.world.is_burning(burner.cell), "It ran out of the fire by the shortest path")
	assert_true(burner.is_active(), "It survived by escaping")
	sim.command_wait()
	assert_true(sim.blackboard.get_post(&"burner", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET) == null, "Out of the fire it withdraws its post")
	for _i in range(gs.balance.molotov_duration_ticks):
		sim.command_wait()
		assert_false(sim.world.is_burning(bystander.cell), "Enemies outside never walk into fire")

	# An enemy that cannot get out burns down.
	sim.enemies.clear()
	var trapped := PatrolEnemy.new(&"trapped", Vector2i(13, 12), Vector2.LEFT, [Vector2i(13, 12)])
	sim.add_enemy(trapped)
	inventory.add(Items.MOLOTOV)
	for c in [Vector2i(12, 12), Vector2i(14, 12), Vector2i(13, 11), Vector2i(13, 13)]:
		map.set_tile_type(c, SimGridMap.TileType.PILLAR)
	sim.protagonist.cell = Vector2i(11, 10)
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(13, 12)), "Thrown")
	for _i in range(gs.balance.molotov_duration_ticks):
		sim.command_wait()
	var ticks_in_fire: int = gs.balance.molotov_duration_ticks
	assert_eq(trapped.is_active(), trapped.type.max_hp > ticks_in_fire * gs.balance.molotov_fire_damage_per_tick, "Fire damage adds up every tick")


func test_squad_blackboard_shares_values_and_posts() -> void:
	var board := SquadBlackboard.new()
	board.set_shared(&"alarm_cell", Vector2i(4, 4))
	assert_eq(board.get_shared(&"alarm_cell"), Vector2i(4, 4), "Shared value")
	board.post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	board.post(&"b", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	assert_eq(board.get_posts(SquadBlackboard.KEY_FIRE_ESCAPE_TARGET).size(), 2, "Every enemy can read every post")
	board.clear_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_eq(board.get_posts(SquadBlackboard.KEY_FIRE_ESCAPE_TARGET).keys(), [&"b"], "Posts are withdrawn per enemy")
	var e := PatrolEnemy.new(&"e", Vector2i(3, 3))
	sim.add_enemy(e)
	assert_eq(e.blackboard, sim.blackboard, "Every enemy in a sim shares one board")


func test_play_and_fast_controls_are_ready_for_on_screen_buttons() -> void:
	var modes: Array = []
	tm.auto_play_changed.connect(func(m: int) -> void: modes.append(m))
	tm.toggle_play()
	tm.toggle_fast()
	tm.toggle_fast()
	tm.set_auto_play(TickManagerBus.AutoPlay.PLAY)
	tm.stop_auto_play()
	assert_eq(modes, [
		TickManagerBus.AutoPlay.PLAY, TickManagerBus.AutoPlay.FAST, TickManagerBus.AutoPlay.OFF,
		TickManagerBus.AutoPlay.PLAY, TickManagerBus.AutoPlay.OFF,
	], "Buttons toggle and switch modes; every change is signalled for the UI")
	assert_eq(tm.get_auto_play(), TickManagerBus.AutoPlay.OFF, "State is queryable")
	# Read the project settings, not `InputMap`: inside the editor `InputMap` holds the editor's own actions.
	assert_true(ProjectSettings.has_setting("input/time_play") and ProjectSettings.has_setting("input/time_fast"), "Keyboard controls exist")


func test_molotov_never_burns_the_thrower_and_he_cannot_walk_into_fire() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(6, 7)
	sim.heroine.cell = Vector2i(6, 12)
	inventory.add(Items.MOLOTOV)
	assert_eq((Items.MOLOTOV as MolotovItem).get_area(sim, Vector2i(7, 2)).size(), 9, "A Molotov burns 3x3 on open floor: 1 tile around the impact")
	assert_false(sim.command_use_item(Items.MOLOTOV, Vector2i(7, 7)), "Too close: the fire would cover his own tile")
	assert_eq(inventory.count(Items.MOLOTOV), 1, "A refused throw keeps the Molotov")
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(8, 7)), "Two tiles away is fine")
	assert_false(sim.world.is_burning(sim.protagonist.cell), "He is never in his own fire")
	assert_eq(sim.fires.zones[0].ttl_ticks, gs.balance.molotov_duration_ticks - 1, "Lasts molotov_duration_ticks (one already burned)")
	assert_false(sim.command_move(Vector2i.RIGHT), "He cannot step into fire")
	assert_eq(sim.protagonist.cell, Vector2i(6, 7), "He stays out")


func test_heroine_pays_mana_each_tick_in_fire_and_walks_out_when_free() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(9, 7)
	sim.heroine.cell = Vector2i(5, 7)
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null, &"test_trap") # Held in place: she cannot leave the fire
	inventory.add(Items.MOLOTOV)
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(5, 7)), "Thrown on her")
	var after_throw: float = body.mana_total
	sim.command_wait()
	_assert_approx(after_throw - body.mana_total, gs.balance.molotov_heroine_burn_mana_per_tick, "Each tick in fire costs her molotov_heroine_burn_mana_per_tick", 0.05)

	# Free, she leaves the fire on her own.
	sim.pins.end_heroine_pin()
	for _i in range(3):
		if not sim.world.is_burning(sim.heroine.cell):
			break
		sim.command_wait()
	assert_false(sim.world.is_burning(sim.heroine.cell), "Free, she walks out of the fire by the shortest way")


func test_saved_from_a_pin_she_acts_at_once_unless_she_is_collapsed() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 2)
	sim.heroine.cell = Vector2i(3, 8)
	sim.heroine.facing = Vector2.DOWN
	var grabber := _alerted_enemy(&"grabber", Vector2i(3, 7)) # Behind her
	body.add_instability(55.0)
	sim.check_contact(grabber)
	inventory.add(Items.MOLOTOV)
	var before: Vector2i = sim.heroine.cell
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(3, 6)), "Fire on the pinner, not on her")
	assert_false(sim.world.is_burning(sim.heroine.cell), "She is outside the fire")
	assert_false(sim.pins.is_heroine_pinned(), "The pin is broken")
	assert_ne(sim.heroine.cell, before, "She is up and moving on the same tick")

	# Collapsed: freed, but she stays down until the collapse ends.
	sim.reset_encounter()
	gs.reset_to_new_game()
	sim.heroine.cell = Vector2i(3, 8)
	sim.heroine.facing = Vector2.DOWN
	body.trigger_peak()
	var grabber_2 := _alerted_enemy(&"grabber_2", Vector2i(3, 7))
	sim.check_contact(grabber_2)
	assert_true(sim.pins.is_heroine_pinned(), "Pinned during the collapse")
	inventory.add(Items.MOLOTOV)
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(3, 6)), "Fire on the pinner")
	assert_false(sim.pins.is_heroine_pinned(), "The pin is broken")
	assert_eq(sim.heroine.cell, Vector2i(3, 8), "Still collapsed: she does not move")
	assert_false(sim.is_game_over, "The fire did not touch her")


func test_molotov_on_a_tier0_heroine_is_the_only_game_over() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(6, 7)
	sim.heroine.cell = Vector2i(4, 7)
	body.trigger_peak()
	inventory.add(Items.MOLOTOV)
	assert_true(sim.command_use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown")
	assert_true(sim.log.last_of_kind(CombatEvents.GameOver) != null and sim.is_game_over, "Fire on her at TIER_0 is the Combat Game Over")
	var t: int = sim.tick_count
	sim.command_wait()
	assert_eq(sim.tick_count, t, "Nothing advances after the Game Over")


func test_fights_and_fire_have_one_owner_each() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(2, 12)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.RIGHT
	var front := _alerted_enemy(&"front", Vector2i(4, 3))
	sim.check_contact(front)
	assert_true(sim.fights.has(front), "Contact in front of her starts a fight")
	assert_eq(front.state, Enemy.State.ALERT, "A fighter stays ALERT: the fight is not stored on the enemy")
	assert_true(sim.world.is_engaged(front), "It is busy with her")
	assert_null(front.decide(sim.world).get("to_cell"), "An engaged enemy takes no step")
	front.take_damage(999.0)
	assert_false(sim.fights.has(front), "An enemy that drops is out of the fight")
	assert_false(sim.world.is_heroine_fighting(), "Nobody is left fighting her")

	sim.ignite([Vector2i(8, 12), Vector2i(9, 12)] as Array[Vector2i], 2)
	assert_true(sim.fires.is_burning(Vector2i(9, 12)), "The fire system knows what burns")
	assert_true(sim.world.blockers_for(sim.protagonist).has(Vector2i(8, 12)), "Burning cells are in everyone's way")
	sim.fires.age()
	sim.fires.age()
	assert_false(sim.world.is_burning(Vector2i(9, 12)), "A fire goes out when its ticks run out")


func test_enemies_never_share_a_tile() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(2, 12)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.RIGHT
	var front := _alerted_enemy(&"front", Vector2i(4, 3))
	var behind := _alerted_enemy(&"behind", Vector2i(5, 3))
	assert_true(sim.world.blockers_for(behind).has(front.cell), "Another standing enemy is in the way")
	assert_false(sim.world.blockers_for(behind).has(behind.cell), "A unit is never in its own way")
	assert_false(sim.move_unit(behind, front.cell), "A step onto another standing unit is refused")
	for _i in range(4):
		sim.command_wait()
		if front.is_active() and behind.is_active():
			assert_ne(behind.cell, front.cell, "The second chaser goes around the first")
			assert_ne(behind.cell, sim.heroine.cell, "And never onto her")


func test_follow_leash_targets_a_free_cell_next_to_him() -> void:
	sim.protagonist.cell = Vector2i(10, 3)
	sim.add_enemy(PatrolEnemy.new(&"west", Vector2i(9, 3)))
	var goal: Vector2i = sim.companion.choose_regroup_cell(sim.world, Vector2i(4, 3))
	assert_eq(map.manhattan_distance(goal, Vector2i(10, 3)), 1, "Goal is next to him")
	assert_ne(goal, Vector2i(9, 3), "Never a cell an enemy stands on")
	for cell: Vector2i in [Vector2i(11, 3), Vector2i(10, 2), Vector2i(10, 4)]:
		sim.add_enemy(PatrolEnemy.new(&"side", cell))
	assert_eq(sim.companion.choose_regroup_cell(sim.world, Vector2i(4, 3)), Grid.NO_CELL, "No free side: no goal")

	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(10, 3)
	sim.heroine.cell = Vector2i(4, 3)
	for _i in range(12):
		var prev: Vector2i = sim.heroine.cell
		sim.command_wait()
		assert_true(map.manhattan_distance(prev, sim.heroine.cell) <= 2, "She walks; she never teleports")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), gs.balance.companion_leash_tiles, "She settles next to him")


func test_standing_up_uses_weakened_speed_on_the_same_tick() -> void:
	# Regression: the old cached pace let her take one normal-speed step on the tick she stood up.
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(12, 3)
	sim.heroine.cell = Vector2i(3, 3)
	body.trigger_peak()
	for _i in range(gs.balance.peak_recovery_cooldown_ticks - 1):
		sim.command_wait()
	var before: Vector2i = sim.heroine.cell
	sim.command_wait() # Stand-up tick: weakened cost 160 > 100 energy
	assert_true(body.is_heroine_weakened(), "She stood up weakened")
	assert_eq(sim.heroine.cell, before, "No step on the stand-up tick at weakened speed")
	sim.command_wait()
	assert_eq(map.manhattan_distance(before, sim.heroine.cell), 1, "One weakened step on the next tick")


func test_alert_broadcast_does_not_pull_an_enemy_out_of_a_fight() -> void:
	sim.enemies.clear()
	sim.heroine.cell = Vector2i(5, 7)
	sim.heroine.facing = Vector2.RIGHT
	var fighter := _alerted_enemy(&"fighter", Vector2i(6, 7))
	sim.check_contact(fighter)
	var caller := PatrolEnemy.new(&"caller", Vector2i(8, 3), Vector2.LEFT, [Vector2i(8, 3)])
	sim.add_enemy(caller)
	sim._broadcast_alert(caller, sim.heroine.cell, true)
	assert_true(sim.fights.has(fighter), "An engaged enemy ignores the alert")


func test_room_trap_pins_her_and_the_event_director_presents_it() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(3, 7)
	sim.heroine.cell = Vector2i(2, 7)
	var trap := sim.add_room_trap(&"plate_01", Vector2i(3, 7))
	var director := autofree(EventDirectorBus.new()) as EventDirectorBus
	director.events.append(load("res://data/events/room_trap_basic.tres") as GameEvent)
	director.bind_sim(sim, tm, null)
	var shown: Array[String] = []
	director.event_started.connect(func(_ev: GameEvent, key: String) -> void: shown.append(key))

	body.add_instability(55.0) # TIER_2: she cannot break free on her own
	sim.command_move(Vector2i.RIGHT) # She steps into the cell he left: the trap
	assert_true(sim.pins.is_heroine_pinned(), "A room trap pins her under the normal pin rules")
	assert_eq(sim.pins.heroine_trap_id, &"plate_01", "PinSystem records the trap as the holder")
	assert_true(sim.pins.heroine_pinner == null, "No enemy holds her")
	assert_false(trap.armed, "One use")
	assert_eq(shown, ["EVT_ROOM_TRAP_BASIC_L0"], "The trap's event plays (L0 without a content gate)")
	assert_false(tm.paused, "The clock resumes once the event finishes")

	# The crystal lifts her back to TIER_3: she breaks free, and a trap leaves nobody to fight.
	inventory.set_crystal_charge(100.0)
	assert_true(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Crystal hand-off")
	assert_false(sim.pins.is_heroine_pinned(), "Self-unpin frees her from the trap")
	assert_false(sim.world.is_heroine_fighting(), "A trap leaves no fight behind")
	sim.command_wait()
	assert_eq(shown.size(), 1, "The event does not repeat once the trap is spent")


func test_heroine_solo_speed_is_one_tile_per_tick() -> void:
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), gs.balance.heroine_move_energy_cost, "PASSIVE_FOLLOW regroups at 80")
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), 100, "Operating alone she walks 1 tile/tick")
	sim.heroine.stance = Heroine.Stance.AUTONOMOUS_PURGE
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), 100, "AUTONOMOUS_PURGE walks 1 tile/tick")
	sim.command_wait()
	assert_eq(_heroine_actions_next_tick(), 1, "Accumulator grants exactly 1 solo step per tick")


func test_crystal_is_the_only_rescue_and_shove_does_nothing() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(4, 3)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.RIGHT
	var pinner := _alerted_enemy(&"cr_pinner", Vector2i(3, 2))
	body.add_instability(55.0) # TIER_2: cannot self-unpin
	sim.check_contact(pinner)
	assert_true(sim.pins.is_heroine_pinned(), "Heroine pinned at TIER_2")

	# Stepping onto her cell does not shove the attacker off.
	sim.command_move(Vector2i.LEFT)
	assert_true(sim.pins.is_heroine_pinned(), "Protagonist cannot shove to rescue")
	assert_true(pinner.is_active(), "Attacker is untouched")

	# Crystal hand-off restores mana; she climbs back to TIER_3+ and breaks free herself.
	inventory.set_crystal_charge(100.0)
	assert_true(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Crystal hand-off succeeds in range")
	assert_false(sim.pins.is_heroine_pinned(), "Restored mana lets her self-unpin")
	assert_true(sim.fights.has(pinner), "The attacker is now fighting her")
	_assert_approx(inventory.crystal_charge, 0.0, "Crystal charge is spent")
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "An empty crystal does nothing")


func test_crystal_throw_needs_range_and_line_of_sight() -> void:
	inventory.set_crystal_charge(50.0)
	sim.heroine.cell = Vector2i(3, 3)
	sim.protagonist.cell = Vector2i(3 + int(gs.balance.crystal_throw_range_tiles) + 2, 3)
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Out of throw range")
	_assert_approx(inventory.crystal_charge, 50.0, "Charge kept when the throw fails")


func test_the_log_tells_what_happened_in_order() -> void:
	sim.enemies.clear()
	sim.protagonist.cell = Vector2i(4, 3)
	sim.heroine.cell = Vector2i(3, 3)
	sim.heroine.facing = Vector2.RIGHT
	body.add_instability(60.0) # Below TIER_3: she cannot break free herself
	var sneak := _alerted_enemy(&"sneak", Vector2i(1, 3))

	var events: Array[CombatEvent] = sim.advance_tick()
	var moved: CombatEvents.UnitMoved = null
	for event in events:
		if event is CombatEvents.UnitMoved and (event as CombatEvents.UnitMoved).unit == sneak:
			moved = event
	assert_true(moved != null and moved.is_step, "The tick returns the enemy's step")
	assert_eq(moved.to_cell, Vector2i(2, 3), "The step says where it went")
	var pinned := sim.log.last_of_kind(CombatEvents.PinStarted) as CombatEvents.PinStarted
	assert_true(pinned != null and pinned.attacker == sneak, "She was pinned by the enemy behind her")
	assert_eq(pinned.tick, 1, "On tick 1")
	assert_true(events.find(moved) < events.find(pinned), "Events are in the order they happened")
	assert_true(sim.advance_tick().find(pinned) < 0, "A tick returns only what happened since the last one")

	for _i in range(10):
		if not sim.pins.is_heroine_pinned():
			break
		sim.advance_tick()
	var history: Array[CombatEvent] = sim.log.history
	var peak: CombatEvent = sim.log.last_of_kind(CombatEvents.Peak)
	var ended := sim.log.last_of_kind(CombatEvents.PinEnded) as CombatEvents.PinEnded
	var down := sim.log.last_of_kind(CombatEvents.EnemyDown) as CombatEvents.EnemyDown
	assert_true(peak != null and ended != null and down != null, "The Peak, the discharge and the end of the pin are logged")
	assert_eq(ended.resolution, PinSystem.Resolution.PEAK, "The pin ended by her Peak")
	assert_eq(down.enemy, sneak, "The discharge dropped the pinner")
	assert_true(history.find(peak) < history.find(down) and history.find(down) < history.find(ended), "Peak, then the discharge, then the pin ends")
	assert_true(str(sim.log).contains("she is pinned by sneak"), "The log prints as a readable story")


func test_her_body_reports_only_to_the_current_combat() -> void:
	var old_log: CombatLog = sim.log
	var next := CombatSim.new(SimGridMap.from_rows(["#####", "#...#", "#...#", "#####"]), body, gs.balance)
	next.place_units(Vector2i(1, 1), Vector2.RIGHT, Vector2i(2, 1), Vector2.RIGHT)
	sim.pins.start_heroine_pin(null)
	assert_false(body.is_heroine_pinned(), "A pin in the old combat no longer holds her")
	body.trigger_peak()
	assert_eq(old_log.of_kind(CombatEvents.Peak).size(), 0, "The old combat hears nothing")
	assert_eq(next.log.of_kind(CombatEvents.Peak).size(), 1, "The new one does")
	next.pins.start_heroine_pin(null)
	assert_true(body.is_heroine_pinned(), "She reads the new combat's pins")
	next = null
	assert_false(body.is_heroine_pinned(), "When the combat is dropped she is in none")
