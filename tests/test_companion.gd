extends "res://tests/SimTest.gd"
## `CompanionController`: following and swapping, the leash and regrouping, stances, `[Hold Close]`, the Dash
## and the escape dash (`docs/design/heroine.md`).


func _heroine_actions_next_tick() -> int:
	return sim.heroine.energy.actions_after_grant(balance.pace.base_tick_energy_threshold, sim.heroine.get_action_energy_cost(sim.world))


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
func _lit_guard(type: EnemyType = null) -> Enemy:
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
	assert_true(walk(Vector2i.LEFT), "The step succeeds")
	assert_eq(sim.protagonist.cell, hers, "He is on her cell")
	assert_eq(sim.heroine.cell, his, "She is on his")


func test_she_steps_into_the_cell_he_leaves() -> void:
	_side_by_side()
	var his: Vector2i = sim.protagonist.cell
	walk(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, his, "One tile behind him")
	walk(Vector2i.RIGHT)
	assert_eq(sim.protagonist.cell, his + 2 * Vector2i.RIGHT, "He is two steps on")
	assert_eq(sim.heroine.cell, his + Vector2i.RIGHT, "And she is still one tile behind")


func test_her_deciding_changes_nothing() -> void:
	scene([
		"##########",
		"#@......&#",
		"#........#",
		"##########",
	])
	var first: Action = sim.companion.decide(sim.heroine, sim.world)
	sim.companion.decide(sim.heroine, sim.world)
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
		pass_tick()
		assert_true(map.manhattan_distance(before, sim.heroine.cell) <= 2, "Two steps a tick at most: she never teleports")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), balance.heroine.companion_leash_tiles, "She ends up next to him")


func test_running_at_80_energy_a_step_she_catches_up_with_him_walking() -> void:
	scene([
		"###############",
		"#&..@.........#",
		"#.............#",
		"###############",
	])
	for _i in range(8):
		walk(Vector2i.RIGHT)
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
	balance.mana.aura_scent_radius_min = 0.0 # No scent: the enemy stays where it is
	balance.mana.aura_scent_radius_max = 0.0
	sim.body.decay_instability(0.0)
	var blocker: Enemy = enemy(&"a")
	for _i in range(30):
		if map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell) == 1:
			break
		pass_tick()
		assert_true(map.manhattan_distance(sim.heroine.cell, blocker.cell) > 1, "She keeps out of its reach")
		assert_true(blocker.is_active(), "She does not attack on the way")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), 1, "She gets back to him")
	assert_eq(blocker.state, Enemy.State.PATROL, "Unnoticed")


func test_she_takes_one_or_two_steps_a_tick_depending_on_her_energy() -> void:
	_seven_tiles_apart()
	set_energy(sim.heroine, 0)
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 1, "0 + 120 energy pays for one step of 80")
	set_energy(sim.heroine, 40)
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 2, "40 + 120 pays for two")


func test_she_waits_at_the_edge_of_a_cone_she_sees() -> void:
	# She starts in a corridor along row 2 and sees the guard; its 3-tile cone ends at (5,2), so (4,2) is safe and (5,2)
	# is not.
	var short_sighted := EnemyTypes.PATROL.duplicate() as EnemyType
	short_sighted.vision_tiles = 3.0
	scene([
		"###############",
		"#..PP.........#",
		"#.P&....a...@.#",
		"#..PP.........#",
		"###############",
	], {"a": Vector2.LEFT}, {"a": short_sighted})
	var cone_guard: Enemy = enemy(&"a")
	var hers: Vector2i = sim.heroine.cell
	set_energy(sim.heroine, 60) # Enough for two steps this tick
	assert_eq(sim.companion.get_preview_cells(sim.world), [hers, hers + Vector2i.RIGHT] as Array[Vector2i], "Her preview stops after one tile")
	pass_tick()
	assert_eq(sim.heroine.cell, hers + Vector2i.RIGHT, "And so does she")
	assert_eq(cone_guard.state, Enemy.State.PATROL, "The guard never saw her")


func test_she_walks_into_a_cone_she_has_never_seen() -> void:
	# The same corridor, the guard beyond her sight: she does not know its cone is there.
	var short_sighted := EnemyTypes.PATROL.duplicate() as EnemyType
	short_sighted.vision_tiles = 3.0
	scene([
		"###############",
		"#..PP.........#",
		"#.P&.....a..@.#",
		"#..PP.........#",
		"###############",
	], {"a": Vector2.LEFT, "&": Vector2.LEFT}, {"a": short_sighted})
	assert_null(sim.heroine.known(enemy(&"a")), "She has not seen it")
	set_energy(sim.heroine, 60)
	pass_tick()
	assert_eq(sim.heroine.cell, Vector2i(5, 2), "Two steps, the second into its cone")


## A corridor with a guard she remembers but does not see (she faces away): its 3-tile cone covers the next tile on her
## way back to him. `still` is whether she saw it standing still.
func _a_remembered_cone_ahead(still: bool) -> void:
	var short_sighted := EnemyTypes.PATROL.duplicate() as EnemyType
	short_sighted.vision_tiles = 3.0
	scene([
		"###############",
		"#..PP.........#",
		"#.P&...a....@.#",
		"#..PP.........#",
		"###############",
	], {"a": Vector2.LEFT, "&": Vector2.LEFT}, {"a": short_sighted})
	var a: Enemy = enemy(&"a")
	var known := KnownEnemy.new(a, a.cell)
	known.type = a.type
	known.cone = a.get_viewer(sim.world)
	known.seen_tick = sim.tick_count
	known.still = still
	sim.heroine.awareness[a] = known
	assert_true(Sight.sees(map, known.cone, Vector2i(4, 2), balance.vision.vision_tile_min_coverage), "Its cone covers the tile ahead of her")


func test_she_waits_at_the_remembered_cone_of_a_guard_she_saw_standing_still() -> void:
	_a_remembered_cone_ahead(true)
	pass_tick()
	assert_eq(sim.heroine.cell, Vector2i(3, 2), "A guard on post: she remembers it and waits")


func test_she_does_not_stop_for_the_remembered_cone_of_a_moving_enemy() -> void:
	_a_remembered_cone_ahead(false)
	pass_tick()
	assert_gt(sim.heroine.cell.x, 3, "With no way round, she walks on")


func test_she_judges_a_cone_where_its_enemy_will_be_after_its_move() -> void:
	# The guard walks toward her down the corridor: the tile ahead of her is outside its cone now, inside it after its
	# step.
	var short_sighted := EnemyTypes.PATROL.duplicate() as EnemyType
	short_sighted.vision_tiles = 3.0
	scene([
		"###############",
		"#..PP.........#",
		"#.P&.....a..@.#",
		"#..PP.........#",
		"###############",
	], {"a": Vector2.LEFT}, {"a": short_sighted})
	var walker: Enemy = enemy(&"a")
	walker.patrol_waypoints = [Vector2i(9, 2), Vector2i(5, 2)] as Array[Vector2i]
	assert_false(walker.sees_cell(sim.world, Vector2i(5, 2)), "Its cone does not reach (5,2) yet")
	set_energy(sim.heroine, 60)
	pass_tick()
	assert_eq(sim.heroine.cell, Vector2i(4, 2), "She stops short of where its cone will be")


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
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks - 1):
		pass_tick()
	assert_eq(sim.heroine.cell, fell_on, "Collapsed, she stays where she fell")
	pass_tick() # She stands up: a weakened step costs 160, more than one tick's energy
	assert_true(sim.condition.is_weakened(), "She stood up weakened")
	assert_eq(sim.heroine.cell, fell_on, "No step yet")
	pass_tick()
	assert_eq(map.manhattan_distance(fell_on, sim.heroine.cell), 1, "One step on the next tick")


func test_separated_from_him_while_following_she_runs() -> void:
	_seven_tiles_apart()
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), balance.heroine.heroine_run_energy_cost, "Catching up: the run cost")


func test_next_to_him_she_walks_one_tile_a_tick() -> void:
	_side_by_side()
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), balance.heroine.heroine_walk_energy_cost, "The walk cost")
	pass_tick()
	assert_eq(_heroine_actions_next_tick(), 1, "Which is exactly one step a tick")


func test_holding_cover_she_walks_even_far_from_him() -> void:
	_seven_tiles_apart()
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), balance.heroine.heroine_walk_energy_cost, "Not catching up: the walk cost")


func test_she_runs_to_free_him_in_any_stance() -> void:
	scene([
		"############",
		"#.&......@a#",
		"#..........#",
		"############",
	])
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	var holder: Enemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.detection.check_contact(holder)
	assert_true(sim.pins.is_held(sim.protagonist), "He is held")
	assert_eq(sim.heroine.get_action_energy_cost(sim.world), balance.heroine.heroine_run_energy_cost, "Coming to free him: the run cost")


# ==============================================================================
# Stance and [Hold Close]
# ==============================================================================

func test_the_stance_switches_while_she_could_see_him() -> void:
	_side_by_side()
	assert_true(toggle_stance(), "Next to him")
	assert_eq(sim.heroine.stance, Heroine.Stance.HOLD_COVER, "She holds cover")


func test_the_stance_does_not_switch_behind_a_pillar() -> void:
	scene([
		"#######",
		"#.....#",
		"#.&P@.#",
		"#.....#",
		"#######",
	])
	assert_false(toggle_stance(), "No line of sight")
	assert_eq(sim.heroine.stance, Heroine.Stance.PASSIVE_FOLLOW, "Unchanged")


func test_the_stance_does_not_switch_beyond_her_vision_range() -> void:
	scene([
		"##############",
		"#.&.........@#",
		"#............#",
		"##############",
	])
	assert_false(toggle_stance(), "Ten tiles apart, nothing in between")


func test_the_stance_switches_whichever_way_she_faces() -> void:
	scene([
		"#####",
		"#.@.#",
		"#...#",
		"#...#",
		"#.&.#",
		"#####",
	], {"&": Vector2.DOWN}) # Her back to him
	assert_true(toggle_stance(), "Her cone could reach him if she turned")


func test_hold_close_next_to_cover_hides_her_scent() -> void:
	scene([
		"######",
		"#..P.#",
		"#.@P.#",
		"#.&..#",
		"#....#",
		"######",
	])
	assert_true(hold_close(true), "Next to a pillar")
	assert_approx(sim.condition.scent_radius(), 0.0, "Her scent is gone at once")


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
	assert_false(hold_close(true), "Nothing to hide behind")


# ==============================================================================
# Dash
# ==============================================================================

func test_a_dash_strike_drops_a_lit_unalerted_enemy_from_the_tile_next_to_it() -> void:
	var target: Enemy = _lit_guard()
	assert_true(sim.world.is_cell_lit(target.cell), "The wall camera lights it")
	assert_true(dash_strike(), "[F] fires")
	assert_false(target.is_active(), "It drops at once")
	assert_eq(sim.heroine.cell, target.cell + Vector2i.LEFT, "She lands on the tile next to it on her side, not on its own")
	assert_eq(sim.heroine.facing, Vector2.RIGHT, "Facing it")


func test_a_dash_strike_lands_on_a_tile_that_shares_an_edge_with_the_enemy() -> void:
	# She comes at it on a diagonal; she still lands beside it, never on a corner.
	scene([
		"########*###",
		"#..........#",
		"#..@.......#",
		"#....&.....#",
		"#.......a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN})
	var target: Enemy = enemy(&"a")
	assert_true(dash_strike(), "[F] fires")
	assert_eq(map.manhattan_distance(sim.heroine.cell, target.cell), 1, "Next to it, not diagonal to it")
	assert_eq(sim.heroine.facing, Vector2(target.cell - sim.heroine.cell), "Facing it")


func test_the_dash_range_limits_the_landing_not_the_enemy() -> void:
	var target: Enemy = _lit_guard()
	var landing: Vector2i = target.cell + Vector2i.LEFT
	balance.heroine.heroine_dash_range_tiles = float(map.manhattan_distance(sim.heroine.cell, landing))
	assert_true(sim.companion.can_dash_strike(sim.world, target, true), "The enemy is one tile past her range, the landing is in it")
	balance.heroine.heroine_dash_range_tiles -= 1.0
	assert_false(sim.companion.can_dash_strike(sim.world, target, true), "One tile less and no landing is in reach")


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
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a"), true), "So no Dash-Strike on it")
	assert_true(dash_strike(), "[F] takes the guard she can reach instead")
	assert_eq(sim.heroine.cell, enemy(&"b").cell + Vector2i.LEFT, "Next to that one")
	assert_ne(sim.heroine.cell, hers, "She never stays put and starts a fight from afar")


func test_the_dash_strike_happens_on_the_key_press_and_passes_no_tick() -> void:
	var target: Enemy = _lit_guard()
	var hers: Vector2i = sim.heroine.cell
	var start_tick: int = sim.tick_count
	assert_true(dash_strike(target), "[F] on it")
	assert_eq(sim.tick_count, start_tick, "No time passes")
	assert_ne(sim.heroine.cell, hers, "She has Dashed")
	assert_false(target.is_active(), "And struck")


func test_the_dash_strike_uses_up_her_next_turn() -> void:
	_lit_guard()
	assert_true(dash_strike(), "[F]")
	var landed: Vector2i = sim.heroine.cell
	walk(Vector2i.LEFT)
	assert_eq(sim.heroine.cell, landed, "She does not follow him on the next tick")
	walk(Vector2i.LEFT)
	assert_ne(sim.heroine.cell, landed, "The tick after, she does")


func test_his_action_after_the_dash_strike_is_his_own() -> void:
	_lit_guard()
	var his: Vector2i = sim.protagonist.cell
	assert_true(dash_strike(), "[F]")
	assert_true(walk(Vector2i.LEFT), "He still moves")
	assert_eq(sim.protagonist.cell, his + Vector2i.LEFT, "One step, as without [F]")


func test_a_dash_strike_on_an_enemy_next_to_her_also_uses_up_her_next_turn() -> void:
	var tough: Enemy = _lit_guard(type_with_hp(balance.fights.assassination_damage * 3.0))
	put(sim.heroine, tough.cell + Vector2i.LEFT)
	assert_true(dash_strike(tough), "[F] on the enemy next to her")
	assert_eq(sim.condition.dash_cooldown, 0, "A strike without a Dash")
	assert_true(sim.heroine.turn_spent, "Her next turn is used up")
	assert_false(dash_strike(tough), "So a second [F] waits for the tick")
	var hp: float = tough.hp
	pass_tick()
	assert_approx(tough.hp, hp, "Nor does she strike in the fight that tick")


func test_there_is_no_dash_strike_while_she_is_held() -> void:
	_lit_guard()
	var z: Enemy = guard(&"z", sim.heroine.cell + Vector2i.DOWN, Vector2.UP)
	alert(z, sim.heroine)
	sim.pins.grab(z, sim.heroine)
	assert_null(sim.get_dash_target(), "No [F] mark")
	assert_false(dash_strike(), "And [F] does nothing")


## Two guards she could Dash-Strike: `a` 4 tiles to her right, `b` farther, up by the camera.
func _two_targets() -> void:
	scene([
		"########*###",
		"#.......b..#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.UP})
	assert_eq(sim.dash_targets().size(), 2, "Both can be struck")


func test_the_dash_target_starts_on_the_nearest_enemy() -> void:
	_two_targets()
	assert_eq(sim.get_dash_target(), enemy(&"a"), "The nearer one")


func test_tab_cycles_through_every_target_and_back() -> void:
	_two_targets()
	var start_tick: int = sim.tick_count
	assert_eq(sim.cycle_dash_target(), enemy(&"b"), "The next one")
	assert_eq(sim.cycle_dash_target(), enemy(&"a"), "Back to the first")
	assert_eq(sim.tick_count, start_tick, "No time passes")


func test_the_dash_strike_goes_to_the_chosen_target() -> void:
	_two_targets()
	sim.cycle_dash_target()
	assert_true(dash_strike(), "[F]")
	assert_false(enemy(&"b").is_active(), "The one the player picked")
	assert_true(enemy(&"a").is_active(), "Not the nearest")


func test_the_chosen_target_is_kept_until_she_cannot_strike_it() -> void:
	_two_targets()
	sim.cycle_dash_target()
	pass_tick()
	assert_eq(sim.get_dash_target(), enemy(&"b"), "Kept across a tick")
	sim.damage_enemy(enemy(&"b"), 1000.0)
	assert_eq(sim.get_dash_target(), enemy(&"a"), "Once it is down, the aim moves to the nearest she can strike")


func test_a_pick_she_lost_is_forgotten() -> void:
	_two_targets()
	sim.cycle_dash_target()
	hold_her_still()
	var her_cell: Vector2i = sim.heroine.cell
	put(sim.heroine, Vector2i(1, 4))
	assert_null(sim.get_dash_target(), "Out of reach of both")
	pass_tick()
	put(sim.heroine, her_cell)
	assert_eq(sim.get_dash_target(), enemy(&"a"), "Back in reach, [F] aims at the nearest again, not the old pick")


func test_asking_for_the_target_changes_nothing() -> void:
	_two_targets()
	sim.cycle_dash_target()
	put(sim.heroine, Vector2i(1, 4))
	sim.get_dash_target()
	TacticalReadout.build(sim)
	put(sim.heroine, Vector2i(4, 3))
	assert_eq(sim.get_dash_target(), enemy(&"b"), "Only the sim forgets a pick, when it announces a change")


func test_a_second_dash_strike_is_refused_during_the_cooldown() -> void:
	scene([
		"########*###",
		"#.......b..#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.UP})
	assert_true(dash_strike(), "The first [F]")
	pass_tick()
	var tick_after_first: int = sim.tick_count
	var hers: Vector2i = sim.heroine.cell
	assert_false(dash_strike(), "The second is refused")
	assert_eq(sim.tick_count, tick_after_first, "And passes no time")
	assert_eq(sim.heroine.cell, hers, "She stays where she landed")
	assert_ne(enemy(&"a").is_active(), enemy(&"b").is_active(), "One guard dropped, the other is untouched")


func test_a_dash_costs_mana_and_starts_the_cooldown() -> void:
	_lit_guard()
	dash_strike()
	assert_approx(body.mana_total, 100.0 - balance.heroine.heroine_dash_mana_cost, "heroine_dash_mana_cost")
	assert_eq(sim.condition.dash_cooldown, balance.heroine.heroine_dash_cooldown_ticks, "The full cooldown, counted from the next tick")
	assert_false(DashAction.is_ready(sim.world), "No second Dash until it runs out")


func test_no_dash_strike_on_an_enemy_nobody_has_detected() -> void:
	# Behind him, beyond his senses, in the dark, and behind her too.
	scene([
		"##########",
		"#a...@&..#",
		"#........#",
		"##########",
	])
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a"), true), "Not for [F]")
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a"), false), "Nor for her own Dash")


func test_her_own_dash_strike_may_go_by_her_cone() -> void:
	scene([
		"##########",
		"#@&..a...#",
		"#........#",
		"##########",
	], {"@": Vector2.LEFT})
	assert_false(sim.player_sight.sees(enemy(&"a")), "He does not see it")
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a"), true), "So no [F] mark")
	assert_true(sim.companion.can_dash_strike(sim.world, enemy(&"a"), false), "But she sees it, for a Dash of her own")


func test_a_dash_strike_on_an_alerted_enemy_is_a_normal_hit() -> void:
	var lit: Enemy = _lit_guard()
	alert(lit, sim.heroine)
	assert_true(sim.companion.can_dash_strike(sim.world, lit, true), "Awareness does not refuse it")
	assert_true(dash_strike(lit), "[F] fires")
	assert_approx(
		lit.hp, lit.type.max_hp - balance.fights.heroine_attack_damage * balance.fights.alerted_damage_multiplier, "Her normal hit"
	)


func test_a_dash_needs_only_some_usable_mana() -> void:
	_lit_guard()
	body.spend_mana(100.0 - balance.heroine.heroine_dash_mana_cost * 0.5)
	assert_lt(body.mana_current, balance.heroine.heroine_dash_mana_cost, "Less than a Dash costs")
	assert_true(DashAction.is_ready(sim.world), "A mana cost never refuses it while she has some")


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
	assert_false(sim.companion.can_dash_strike(sim.world, enemy(&"a"), true), "A prop in between")
	assert_false(dash_strike(), "[F] does nothing")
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
	assert_true(sim.companion.can_dash_strike(sim.world, enemy(&"a"), true), "Her line to it misses the prop")


func test_a_strong_enemy_survives_the_strike_and_the_fight_goes_on() -> void:
	var tough: Enemy = _lit_guard(type_with_hp(balance.fights.assassination_damage * 2.0))
	assert_true(dash_strike(), "[F] fires")
	assert_true(tough.is_active(), "More HP than assassination_damage: it stands")
	assert_approx(tough.hp, tough.type.max_hp - balance.fights.assassination_damage, "One strike that tick: the exchange adds none")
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
	pass_tick() # She breaks free and dashes on the same tick
	assert_false(sim.pins.is_held(sim.heroine), "She broke free")
	assert_ne(sim.heroine.cell, held_on, "She is no longer between them")
	assert_true(DashAction.reaches(sim.world, held_on, sim.heroine.cell), "Within Dash range and a clear run of where she was")
	assert_eq(sim.condition.dash_cooldown, balance.heroine.heroine_dash_cooldown_ticks, "A normal Dash: the cooldown starts")
	assert_true(
		body.mana_total <= mana_before - balance.pins.self_unpin_mana_cost - balance.heroine.heroine_dash_mana_cost + 0.01,
		"A normal Dash: its mana on top of the unpin"
	)


# ==============================================================================
# What she knows, and a fight
# ==============================================================================

## A chaser after her four tiles behind her, out of her cone; he stands next to her.
func _a_chaser_behind_her() -> Enemy:
	scene([
		"############",
		"#..........#",
		"#.a...&@...#",
		"#..........#",
		"############",
	])
	var a: Enemy = enemy(&"a")
	alert(a, sim.heroine)
	assert_null(sim.heroine.known(a), "She has not seen it")
	return a


func test_holding_cover_she_turns_to_a_chaser_she_hears_behind_her() -> void:
	_a_chaser_behind_her()
	hold_her_still()
	pass_tick() # She hears its steps
	pass_tick() # And turns to it before it reaches her
	assert_lt(sim.heroine.facing.x, 0.0, "She faces it")
	assert_false(sim.pins.is_held(sim.heroine), "So it meets her front, not her back")


func test_following_him_she_does_not_turn_to_a_chaser_behind_her() -> void:
	_a_chaser_behind_her()
	pass_tick()
	pass_tick()
	assert_eq(sim.heroine.facing, Vector2.RIGHT, "The [F] mark on it is the player's answer")


func test_she_stays_in_a_fight_she_wins() -> void:
	scene([
		"###########",
		"#.........#",
		"#....&a...#",
		"#.........#",
		"#........@#",
		"###########",
	])
	sim.fights.start(enemy(&"a"))
	var hers: Vector2i = sim.heroine.cell
	pass_tick()
	assert_eq(sim.heroine.cell, hers, "She stays")
	assert_eq(sim.condition.dash_cooldown, 0, "And spends no Dash")


func test_she_dashes_out_of_a_fight_that_would_take_her_from_behind() -> void:
	scene([
		"###########",
		"#.........#",
		"#.b..&a...#",
		"#.........#",
		"#........@#",
		"###########",
	])
	sim.fights.start(enemy(&"a"))
	var b: Enemy = chaser(&"b")
	sim.heroine.senses.hear(sim.heroine, sim.world, b.cell, b) # Heard coming, behind her
	var hers: Vector2i = sim.heroine.cell
	var stay := FightForecast.new(sim.world, hers, sim.heroine.facing)
	assert_eq(stay.result, FightForecast.Result.BACK, "Staying, the second one reaches her back tile")
	pass_tick()
	assert_ne(sim.heroine.cell, hers, "She Dashes out")
	assert_eq(sim.condition.dash_cooldown, balance.heroine.heroine_dash_cooldown_ticks, "A normal Dash")


func test_a_dash_strike_that_peaks_her_drops_the_strike() -> void:
	var target: Enemy = _lit_guard()
	body.mana_total = balance.heroine.heroine_dash_mana_cost
	body.mana_current = balance.heroine.heroine_dash_mana_cost
	assert_true(dash_strike(), "[F] fires")
	assert_true(sim.condition.is_down, "Paying for the Dash Peaks her")
	assert_eq(target.hp, target.type.max_hp, "And the strike is dropped")


# ==============================================================================
# Protecting him
# ==============================================================================

## A chaser after him two tiles above him, in her cone; she stands three tiles to his right, facing it.
func _a_chaser_after_him(rows_above: int = 2) -> Enemy:
	var rows: Array[String] = ["###########"]
	for y in range(6):
		rows.append("#.........#")
	rows.append("###########")
	var him := Vector2i(4, 6)
	rows[him.y] = "#...@..&..#"
	var a_cell := Vector2i(4, him.y - rows_above)
	rows[a_cell.y] = rows[a_cell.y].substr(0, a_cell.x) + "a" + rows[a_cell.y].substr(a_cell.x + 1)
	scene(rows, {"&": Vector2.LEFT})
	var a: Enemy = enemy(&"a")
	alert(a, sim.protagonist)
	sim.heroine.look(sim.world)
	return a


func test_she_dash_strikes_a_chaser_whose_next_move_reaches_him() -> void:
	var a: Enemy = _a_chaser_after_him()
	pass_tick()
	assert_false(a.is_active(), "She drops it before it gets to him")
	assert_false(sim.pins.is_held(sim.protagonist), "He is free")


func test_she_does_not_protect_him_earlier_than_that() -> void:
	var a: Enemy = _a_chaser_after_him(4)
	pass_tick()
	assert_true(a.is_active(), "Its next move does not reach him yet")
	assert_eq(sim.condition.dash_cooldown, 0, "So she spends no Dash")
