extends "res://tests/SimTest.gd"
## `CompanionController`: following and swapping, the leash and regrouping, stances, `[Hold Close]`, the Dash
## and the escape dash (`docs/design/heroine.md`).


func _heroine_actions_next_tick() -> int:
	return sim.heroine.energy.actions_after_grant(gs.balance.base_tick_energy_threshold, sim.heroine.get_action_energy_cost(sim.world))


## He stands right of her, with open floor ahead of him.
func _side_by_side() -> void:
	scene([
		"########",
		"#.&@...#",
		"#......#",
		"########",
	])


## She stands seven tiles from him along an open row.
func _seven_tiles_apart() -> void:
	scene([
		"############",
		"#.&......@.#",
		"#..........#",
		"############",
	])


## A lit, unalerted guard four tiles in front of her, under a wall camera, looking away from the pair.
func _lit_guard(type: EnemyType = null) -> PatrolEnemy:
	scene([
		"########*###",
		"#..........#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN}, {"a": type})
	return enemy(&"a")


# ==============================================================================
# Following
# ==============================================================================

func test_stepping_onto_her_swaps_places() -> void:
	_side_by_side()
	var his: Vector2i = sim.protagonist.cell
	var hers: Vector2i = sim.heroine.cell
	assert_true(sim.command_move(Vector2i.LEFT), "The step succeeds")
	assert_eq(sim.protagonist.cell, hers, "He is on her cell")
	assert_eq(sim.heroine.cell, his, "She is on his")


func test_she_steps_into_the_cell_he_leaves() -> void:
	_side_by_side()
	var his: Vector2i = sim.protagonist.cell
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, his, "One tile behind him")
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.protagonist.cell, his + 2 * Vector2i.RIGHT, "He is two steps on")
	assert_eq(sim.heroine.cell, his + Vector2i.RIGHT, "And she is still one tile behind")


func test_her_deciding_changes_nothing() -> void:
	scene([
		"##########",
		"#@......&#",
		"#........#",
		"##########",
	])
	var first: Action = sim.companion.decide(sim.world)
	sim.companion.decide(sim.world)
	assert_true(first is StepAction, "Far from him, she steps back toward him")
	assert_eq(sim.heroine.steps_this_tick, 0, "Asking does not count a step; taking it does")


func test_her_regroup_goal_is_a_free_cell_next_to_him() -> void:
	scene([
		"###########",
		"#.........#",
		"#.&....a@.#",
		"#.........#",
		"###########",
	])
	var goal: Vector2i = sim.companion.choose_regroup_cell(sim.world, sim.heroine.cell)
	assert_eq(map.manhattan_distance(goal, sim.protagonist.cell), 1, "Next to him")
	assert_ne(goal, enemy(&"a").cell, "Never a cell an enemy stands on")


func test_she_has_no_regroup_goal_when_every_side_of_him_is_taken() -> void:
	scene([
		"###########",
		"#.......a.#",
		"#.&....b@c#",
		"#.......d.#",
		"###########",
	])
	assert_eq(sim.companion.choose_regroup_cell(sim.world, sim.heroine.cell), Grid.NO_CELL, "No free side")


func test_separated_she_walks_back_and_settles_next_to_him() -> void:
	_seven_tiles_apart()
	for _i in range(12):
		var before: Vector2i = sim.heroine.cell
		sim.command_wait()
		assert_true(map.manhattan_distance(before, sim.heroine.cell) <= 2, "Two steps a tick at most: she never teleports")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), gs.balance.companion_leash_tiles, "She ends up next to him")


func test_running_at_80_energy_a_step_she_catches_up_with_him_walking() -> void:
	scene([
		"###############",
		"#&..@.........#",
		"#.............#",
		"###############",
	])
	for _i in range(8):
		sim.command_move(Vector2i.RIGHT)
	assert_eq(map.manhattan_distance(sim.protagonist.cell, sim.heroine.cell), 1, "Three tiles behind, she is next to him after eight steps")


func test_she_regroups_around_an_enemy_and_never_drops_it() -> void:
	# The guard looks down the room, across the straight way back to him.
	scene([
		"##############",
		"#............#",
		"#.....a......#",
		"#..&......@..#",
		"#....P....P..#",
		"#....P.......#",
		"#...........L#",
		"#.......LL...#",
		"#...........L#",
		"#....P.......#",
		"#....P....P..#",
		"#............#",
		"##############",
	], {"a": Vector2.DOWN})
	gs.balance.aura_scent_radius_min = 0.0 # No scent: the enemy stays where it is
	gs.balance.aura_scent_radius_max = 0.0
	sim.body.decay_instability(0.0)
	var blocker: PatrolEnemy = enemy(&"a")
	for _i in range(30):
		if map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell) == 1:
			break
		sim.command_wait()
		assert_true(map.manhattan_distance(sim.heroine.cell, blocker.cell) > 1, "She keeps out of its reach")
		assert_true(blocker.is_active(), "She does not attack on the way")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), 1, "She gets back to him")
	assert_eq(blocker.state, PatrolEnemy.State.PATROL, "Unnoticed")


func test_she_takes_one_or_two_steps_a_tick_depending_on_her_energy() -> void:
	_seven_tiles_apart()
	set_energy(sim.heroine, 0)
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 1, "0 + 120 energy pays for one step of 80")
	set_energy(sim.heroine, 40)
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 2, "40 + 120 pays for two")


func test_she_brakes_before_a_second_step_into_an_enemy_cone() -> void:
	# She starts in a corridor along row 2; the guard's 5-tile cone ends at (5,2), so (4,2) is safe and (5,2) is not.
	scene([
		"###############",
		"#..PP.........#",
		"#.P&......a.@.#",
		"#..PP.........#",
		"###############",
	], {"a": Vector2.LEFT})
	var cone_guard: PatrolEnemy = enemy(&"a")
	var hers: Vector2i = sim.heroine.cell
	set_energy(sim.heroine, 60) # Enough for two steps this tick
	assert_eq(sim.companion.get_preview_cells(sim.world), [hers, hers + Vector2i.RIGHT] as Array[Vector2i], "Her preview stops after one tile")
	sim.command_wait()
	assert_eq(sim.heroine.cell, hers + Vector2i.RIGHT, "And so does she")
	assert_eq(cone_guard.state, PatrolEnemy.State.PATROL, "The guard never saw her")


func test_she_takes_no_step_at_weakened_speed_on_the_tick_she_stands_up() -> void:
	scene([
		"###############",
		"#.............#",
		"#..&........@.#",
		"#.............#",
		"###############",
	])
	var fell_on: Vector2i = sim.heroine.cell
	body.trigger_peak()
	for _i in range(gs.balance.peak_recovery_cooldown_ticks - 1):
		sim.command_wait()
	assert_eq(sim.heroine.cell, fell_on, "Collapsed, she stays where she fell")
	sim.command_wait() # She stands up: a weakened step costs 160, more than one tick's energy
	assert_true(body.is_heroine_weakened(), "She stood up weakened")
	assert_eq(sim.heroine.cell, fell_on, "No step yet")
	sim.command_wait()
	assert_eq(map.manhattan_distance(fell_on, sim.heroine.cell), 1, "One step on the next tick")


func test_separated_from_him_while_following_she_runs() -> void:
	_seven_tiles_apart()
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), gs.balance.heroine_run_energy_cost, "Catching up: the run cost")


func test_next_to_him_she_walks_one_tile_a_tick() -> void:
	_side_by_side()
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), gs.balance.heroine_walk_energy_cost, "The walk cost")
	sim.command_wait()
	assert_eq(_heroine_actions_next_tick(), 1, "Which is exactly one step a tick")


func test_holding_cover_she_walks_even_far_from_him() -> void:
	_seven_tiles_apart()
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), gs.balance.heroine_walk_energy_cost, "Not catching up: the walk cost")


func test_she_runs_to_free_him_in_any_stance() -> void:
	scene([
		"############",
		"#.&......@a#",
		"#..........#",
		"############",
	])
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	var holder: PatrolEnemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.detection.check_contact(holder)
	assert_true(sim.pins.is_held(sim.protagonist), "He is held")
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), gs.balance.heroine_run_energy_cost, "Coming to free him: the run cost")


# ==============================================================================
# Stance and [Hold Close]
# ==============================================================================

func test_the_stance_switches_while_she_could_see_him() -> void:
	_side_by_side()
	assert_true(sim.command_toggle_heroine_mode(), "Next to him")
	assert_eq(sim.heroine.stance, Heroine.Stance.HOLD_COVER, "She holds cover")


func test_the_stance_does_not_switch_behind_a_pillar() -> void:
	scene([
		"#######",
		"#.....#",
		"#.&P@.#",
		"#.....#",
		"#######",
	])
	assert_false(sim.command_toggle_heroine_mode(), "No line of sight")
	assert_eq(sim.heroine.stance, Heroine.Stance.PASSIVE_FOLLOW, "Unchanged")


func test_the_stance_does_not_switch_beyond_her_vision_range() -> void:
	scene([
		"##############",
		"#.&.........@#",
		"#............#",
		"##############",
	])
	assert_false(sim.command_toggle_heroine_mode(), "Ten tiles apart, nothing in between")


func test_the_stance_switches_whichever_way_she_faces() -> void:
	scene([
		"#####",
		"#.@.#",
		"#...#",
		"#...#",
		"#.&.#",
		"#####",
	], {"&": Vector2.DOWN}) # Her back to him
	assert_true(sim.command_toggle_heroine_mode(), "Her cone could reach him if she turned")


func test_hold_close_next_to_cover_hides_her_scent() -> void:
	scene([
		"######",
		"#..P.#",
		"#.@P.#",
		"#.&..#",
		"#....#",
		"######",
	])
	assert_true(sim.command_hold_close(true), "Next to a pillar")
	assert_approx(body.aura_scent_radius, 0.0, "Her scent is gone at once")


func test_there_is_no_hold_close_on_open_floor() -> void:
	scene([
		"#######",
		"#.....#",
		"#.....#",
		"#..@..#",
		"#..&..#",
		"#.....#",
		"#.....#",
		"#######",
	])
	assert_false(sim.command_hold_close(true), "Nothing to hide behind")


# ==============================================================================
# Dash
# ==============================================================================

func test_a_dash_strike_drops_a_lit_unalerted_enemy_from_the_tile_next_to_it() -> void:
	var target: PatrolEnemy = _lit_guard()
	assert_true(map.is_cell_camera_lit(target.cell), "The wall camera lights it")
	assert_true(sim.command_dash(), "[F] fires")
	assert_false(target.is_active(), "It drops at once")
	assert_eq(sim.heroine.cell, target.cell + Vector2i.LEFT, "She lands on the tile next to it on her side, not on its own")
	assert_eq(sim.heroine.facing, Vector2.RIGHT, "Facing it")


func test_a_dash_strike_lands_on_a_tile_that_shares_an_edge_with_the_enemy() -> void:
	# She comes at it on a diagonal; she still lands beside it, never on a corner.
	scene([
		"########*###",
		"#..........#",
		"#..&.......#",
		"#..........#",
		"#.@.....a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN})
	var target: PatrolEnemy = enemy(&"a")
	assert_true(sim.command_dash(), "[F] fires")
	assert_eq(map.manhattan_distance(sim.heroine.cell, target.cell), 1, "Next to it, not diagonal to it")
	assert_eq(sim.heroine.facing, Vector2(target.cell - sim.heroine.cell), "Facing it")


func test_the_dash_range_limits_the_landing_not_the_enemy() -> void:
	var target: PatrolEnemy = _lit_guard()
	var landing: Vector2i = target.cell + Vector2i.LEFT
	gs.balance.heroine_dash_range_tiles = float(map.manhattan_distance(sim.heroine.cell, landing))
	assert_true(sim.companion.can_dash_strike(sim.world, target), "The enemy is one tile past her range, the landing is in it")
	gs.balance.heroine_dash_range_tiles -= 1.0
	assert_false(sim.companion.can_dash_strike(sim.world, target), "One tile less and no landing is in reach")


func test_no_dash_strike_without_a_free_tile_next_to_the_enemy() -> void:
	# Low cover on three sides and another guard on the fourth.
	scene([
		"########*###",
		"#..........#",
		"#.......L..#",
		"#..@&..baL.#",
		"#.......L..#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.UP})
	var hers: Vector2i = sim.heroine.cell
	assert_eq(sim.companion.dash_strike_landing(sim.world, enemy(&"a")), Grid.NO_CELL, "Nowhere to land")
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a")), "So no Dash-Strike on it")
	assert_true(sim.command_dash(), "[F] takes the guard she can reach instead")
	assert_eq(sim.heroine.cell, enemy(&"b").cell + Vector2i.LEFT, "Next to that one")
	assert_ne(sim.heroine.cell, hers, "She never stays put and starts a fight from afar")


func test_each_dash_strike_order_takes_its_own_tick() -> void:
	scene([
		"########*###",
		"#.......b..#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.UP})
	gs.balance.heroine_dash_cooldown_ticks = 0 # Only the tick keeps her from a second Dash
	var start_tick: int = sim.tick_count
	assert_true(sim.command_dash(), "The first [F]")
	assert_eq(sim.tick_count, start_tick + 1, "Passes one tick")
	assert_true(sim.command_dash(), "The second [F]")
	assert_eq(sim.tick_count, start_tick + 2, "Passes the next one")
	var strikes_per_tick: Dictionary[int, int] = {}
	for hit: CombatEvents.Hit in sim.log.of_kind(CombatEvents.Hit):
		if hit.attacker == sim.heroine:
			strikes_per_tick[hit.tick] = strikes_per_tick.get(hit.tick, 0) + 1
	assert_eq(strikes_per_tick.size(), 2, "Two strikes")
	assert_eq(strikes_per_tick.values().max(), 1, "Never two on the same tick")


func test_a_second_dash_strike_is_refused_during_the_cooldown() -> void:
	scene([
		"########*###",
		"#.......b..#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.UP})
	assert_true(sim.command_dash(), "The first [F]")
	var tick_after_first: int = sim.tick_count
	var hers: Vector2i = sim.heroine.cell
	assert_false(sim.command_dash(), "The second is refused")
	assert_eq(sim.tick_count, tick_after_first, "And passes no time")
	assert_eq(sim.heroine.cell, hers, "She stays where she landed")
	assert_ne(enemy(&"a").is_active(), enemy(&"b").is_active(), "One guard dropped, the other is untouched")


func test_a_dash_costs_mana_and_starts_the_cooldown() -> void:
	_lit_guard()
	sim.command_dash()
	assert_approx(body.mana_total, 100.0 - gs.balance.heroine_dash_mana_cost, "heroine_dash_mana_cost")
	assert_eq(body.heroine_dash_cd, gs.balance.heroine_dash_cooldown_ticks - 1, "The cooldown, one tick already gone")
	assert_false(sim.companion.can_dash_now(sim.world), "No second Dash until it runs out")


func test_no_dash_at_an_enemy_in_the_dark() -> void:
	scene([
		"########",
		"#@&..a.#",
		"#......#",
		"########",
	])
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a")), "Outside every light")


func test_no_dash_at_an_alerted_enemy() -> void:
	var lit: PatrolEnemy = _lit_guard()
	assert_true(sim.companion.can_dash_strike(sim.world, lit), "Lit and unalerted: she can")
	alert(lit, sim.heroine)
	assert_false(sim.companion.can_dash_strike(sim.world, lit), "Alerted: she cannot")


func test_a_prop_on_the_straight_run_stops_the_dash() -> void:
	scene([
		"########*###",
		"#..........#",
		"#..........#",
		"#..@&.L.a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN})
	var hers: Vector2i = sim.heroine.cell
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a")), "A prop in between")
	assert_false(sim.command_dash(), "[F] does nothing")
	assert_eq(sim.heroine.cell, hers, "She stays where she is")


func test_a_prop_beside_the_straight_run_does_not_stop_the_dash() -> void:
	scene([
		"########*###",
		"#....&.....#",
		"#..........#",
		"#..@..L.a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN})
	assert_true(sim.companion.can_dash_strike(sim.world, enemy(&"a")), "Her line to it misses the prop")


func test_a_strong_enemy_survives_the_strike_and_the_fight_goes_on() -> void:
	var tough: PatrolEnemy = _lit_guard(type_with_hp(gs.balance.assassination_damage * 2.0))
	assert_true(sim.command_dash(), "[F] fires")
	assert_true(tough.is_active(), "More HP than assassination_damage: it stands")
	assert_true(tough.hp <= tough.type.max_hp - gs.balance.assassination_damage + 0.01, "It took assassination_damage, and the first exchange")
	assert_eq(map.manhattan_distance(sim.heroine.cell, tough.cell), 1, "She lands next to it")
	assert_eq(sim.heroine.facing, Vector2(tough.cell - sim.heroine.cell), "Facing it")
	assert_true(sim.fights.has(tough), "And they fight")


func test_after_a_self_unpin_she_dashes_to_where_every_enemy_is_in_front_of_her() -> void:
	scene([
		"#########",
		"#.......#",
		"#..a....#",
		"#..&..@.#",
		"#..b.P..#",
		"#....P..#",
		"#.......#",
		"#########",
	], {"&": Vector2.UP, "a": Vector2.LEFT, "b": Vector2.LEFT})
	var held_on: Vector2i = sim.heroine.cell
	sim.detection.check_contact(chaser(&"a")) # In front of her: a fight
	sim.detection.check_contact(chaser(&"b")) # Behind her: a pin
	var mana_before: float = body.mana_total
	sim.command_wait() # She breaks free and dashes on the same tick
	assert_false(sim.pins.is_held(sim.heroine), "She broke free")
	assert_ne(sim.heroine.cell, held_on, "She is no longer between them")
	assert_true(sim.companion.can_dash_to(sim.world, held_on), "Within Dash range and a clear run of where she was")
	assert_eq(body.heroine_dash_cd, gs.balance.heroine_dash_cooldown_ticks, "A normal Dash: the cooldown starts")
	assert_true(
		body.mana_total <= mana_before - gs.balance.self_unpin_mana_cost - gs.balance.heroine_dash_mana_cost + 0.01,
		"A normal Dash: its mana on top of the unpin"
	)
