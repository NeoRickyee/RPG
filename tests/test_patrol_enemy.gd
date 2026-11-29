extends "res://tests/SimTest.gd"
## `PatrolEnemy` and how enemies move among each other: scent, the `?` grace tick, the chase, knocking him
## aside, and fire (`docs/design/stealth.md`, `docs/design/combat.md`).


## A guard two tiles from her, inside her 3.5-tile aura, with a pillar next to him.
func _a_guard_inside_her_aura() -> PatrolEnemy:
	scene([
		"#########",
		"#...P...#",
		"#..@P...#",
		"#..&....#",
		"#....a..#",
		"#.......#",
		"#########",
	], {"a": Vector2.UP})
	return enemy(&"a")


## A guard with him three tiles in front of it, inside its cone, and her beyond its range.
func _a_guard_with_him_in_its_cone() -> PatrolEnemy:
	scene([
		"##########",
		"#........#",
		"#.&..@..a#",
		"#........#",
		"##########",
	], {"a": Vector2.LEFT})
	return enemy(&"a")


## A chaser that saw her five tiles ahead of it, while the pair is in fact behind a wall.
func _a_chaser_after_a_stale_sighting() -> PatrolEnemy:
	scene([
		"################",
		"#&@#..........a#",
		"#..#...........#",
		"################",
	], {"a": Vector2.LEFT})
	var stale: PatrolEnemy = enemy(&"a")
	alert(stale, sim.heroine, stale.cell + 5 * Vector2i.LEFT)
	return stale


func test_deciding_changes_nothing() -> void:
	scene([
		"#########",
		"#.......#",
		"#@&..a..#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT})
	var guard_a: PatrolEnemy = enemy(&"a")
	guard_a.patrol_waypoints = [guard_a.cell, Vector2i(7, 2)] as Array[Vector2i]
	var first: Action = guard_a.decide(sim.world)
	var second: Action = guard_a.decide(sim.world)
	assert_eq(guard_a.current_waypoint_index, 0, "Standing on its waypoint, deciding does not move it on")
	assert_eq((second as WalkAction).target, (first as WalkAction).target, "Asked again, it gives the same answer")
	assert_eq(guard_a.get_intent_preview_cells(sim.world, 2), [guard_a.cell, Vector2i(6, 2), Vector2i(7, 2)] as Array[Vector2i], "Which the preview shows")


func test_a_patrol_moves_on_when_it_reaches_its_waypoint() -> void:
	scene([
		"#########",
		"#.......#",
		"#@&..a..#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT})
	var guard_a: PatrolEnemy = enemy(&"a")
	guard_a.patrol_waypoints = [guard_a.cell, Vector2i(6, 2)] as Array[Vector2i]
	hold_her_still()
	sim.command_wait()
	assert_eq(guard_a.cell, Vector2i(6, 2), "It walked to its next waypoint")
	assert_eq(guard_a.decide_goal(sim.world), Vector2i(5, 2), "And now heads back to the first")


func test_a_patrol_walks_its_whole_route() -> void:
	scene([
		"############",
		"#a.........#",
		"############",
		"############",
		"############",
		"############",
		"#@&........#",
		"############",
	]) # The pair is out of reach of her scent
	var guard_a: PatrolEnemy = enemy(&"a")
	guard_a.patrol_waypoints = [Vector2i(1, 1), Vector2i(10, 1)] as Array[Vector2i]
	tick_until(func() -> bool: return guard_a.cell == Vector2i(10, 1), 12)
	assert_eq(guard_a.cell, Vector2i(10, 1), "It walks from its first waypoint to the far one")
	tick_until(func() -> bool: return guard_a.cell == Vector2i(1, 1), 12)
	assert_eq(guard_a.cell, Vector2i(1, 1), "And back")


func test_inside_her_aura_an_enemy_starts_a_slow_drift() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	assert_true(guard_a.smell(sim.world), "It is inside her 3.5-tile aura")
	assert_eq(guard_a.state, PatrolEnemy.State.SCENT_DRIFT, "It drifts toward the scent")
	assert_eq(guard_a.get_action_energy_cost(sim.world), guard_a.type.scent_drift_energy_cost, "At its drift speed")


func test_her_scent_reaches_an_enemy_on_the_first_tick_it_is_inside_the_ring() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	put(guard_a, guard_a.cell, Vector2.DOWN) # Looking away from them
	hold_her_still()
	sim.command_wait()
	assert_eq(guard_a.state, PatrolEnemy.State.SCENT_DRIFT, "There is no pulse to wait for")
	assert_eq(sim.log.of_kind(CombatEvents.ScentPicked).size(), 1, "The pickup is logged")
	sim.command_wait()
	assert_eq(sim.log.of_kind(CombatEvents.ScentPicked).size(), 1, "Once, not every tick it keeps drifting")


func test_a_drifter_follows_the_tile_she_stands_on_now() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	guard_a.smell(sim.world)
	put(sim.heroine, sim.heroine.cell + Vector2i.RIGHT)
	guard_a.smell(sim.world)
	assert_eq(guard_a.investigate_target_cell, sim.heroine.cell, "Each tick it smells where she is")


func test_an_enemy_investigating_a_noise_ignores_her_scent() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	guard_a.hear(sim.world, Vector2i(6, 5))
	assert_false(guard_a.smell(sim.world), "Noise draws it more than scent")
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE, "It keeps going to the noise")
	assert_eq(guard_a.investigate_target_cell, Vector2i(6, 5), "And to the same tile")


func test_a_drifter_that_hears_a_noise_goes_to_the_noise() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	guard_a.smell(sim.world)
	guard_a.hear(sim.world, Vector2i(6, 5))
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE, "Noise overrides scent")


func test_a_drifter_that_sees_her_freezes_on_a_question_mark_first() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	guard_a.smell(sim.world)
	put(guard_a, guard_a.cell, Vector2.LEFT)
	assert_true(guard_a.evaluate_vision(sim.world).spotted, "She is in its cone")
	assert_eq(guard_a.state, PatrolEnemy.State.SUSPICIOUS, "A drifter does not skip `?`")


func test_her_scent_outside_the_ring_is_not_noticed() -> void:
	scene([
		"############",
		"#@.........#",
		"#&.........#",
		"#..........#",
		"#..........#",
		"#.........a#",
		"############",
	])
	assert_false(enemy(&"a").smell(sim.world), "Too far away")
	assert_eq(enemy(&"a").state, PatrolEnemy.State.PATROL, "It keeps patrolling")


func test_a_drifting_enemy_loses_the_trail_when_her_scent_is_gone() -> void:
	var guard_a: PatrolEnemy = _a_guard_inside_her_aura()
	guard_a.smell(sim.world)
	assert_true(sim.command_hold_close(true), "Next to a pillar he can hold her close")
	guard_a.smell(sim.world)
	assert_eq(guard_a.state, PatrolEnemy.State.PATROL, "With no scent it goes back to its patrol")


func test_the_first_tick_in_a_cone_is_only_a_suspicion() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_in_its_cone()
	var seen: Enemy.VisionResult = guard_a.evaluate_vision(sim.world)
	assert_true(seen.spotted, "He is inside its cone")
	assert_false(seen.transitioned_to_alert, "The first tick does not alert it")
	assert_eq(guard_a.state, PatrolEnemy.State.SUSPICIOUS, "It stops on `?`")


func test_breaking_sight_during_the_suspicion_sends_it_to_investigate_that_tile() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_in_its_cone()
	var seen_on: Vector2i = sim.protagonist.cell
	guard_a.evaluate_vision(sim.world)
	put(sim.protagonist, sim.heroine.cell + Vector2i.LEFT) # Out of its range, like her
	assert_false(guard_a.evaluate_vision(sim.world).spotted, "Nobody is in its cone any more")
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE, "It goes to look, without the alert")
	assert_eq(guard_a.investigate_target_cell, seen_on, "At the tile it saw him on")
	assert_eq(guard_a.get_action_energy_cost(sim.world), guard_a.type.patrol_energy_cost, "At its walking pace")
	assert_eq(EnemyPawn.status_badge(sim, guard_a), "?", "Keeping its `?`")


func test_a_lost_sighting_is_searched_one_step_along_the_move_it_saw() -> void:
	scene([
		"##########",
		"#........#",
		"#.&...@.a#",
		"#..###.###",
		"#..###.###",
		"##########",
	], {"a": Vector2.LEFT})
	hold_her_still()
	var guard_a: PatrolEnemy = enemy(&"a")
	guard_a.evaluate_vision(sim.world)
	assert_eq(guard_a.state, PatrolEnemy.State.SUSPICIOUS, "It froze on him on (6, 2)")
	sim.command_move(Vector2i.DOWN) # Into the gap, out of its sight
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE, "It lost him and goes to look")
	assert_eq(guard_a.investigate_target_cell, Vector2i(6, 3), "One step past where it last saw him, the way he went")


func test_a_newer_noise_replaces_a_lost_sighting_and_scent_moves_neither() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_in_its_cone()
	guard_a.evaluate_vision(sim.world)
	put(sim.protagonist, sim.heroine.cell + Vector2i.LEFT)
	guard_a.evaluate_vision(sim.world)
	var searched: Vector2i = guard_a.investigate_target_cell
	assert_false(guard_a.smell(sim.world), "Scent does not move an investigator")
	assert_eq(guard_a.investigate_target_cell, searched, "It keeps the tile it saw him on")
	guard_a.hear(sim.world, Vector2i(8, 1))
	assert_eq([guard_a.state, guard_a.investigate_target_cell], [PatrolEnemy.State.INVESTIGATE, Vector2i(8, 1)], "The newest noise wins")


func test_an_investigator_that_sees_someone_goes_straight_to_alert() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_in_its_cone()
	guard_a.hear(sim.world, Vector2i(1, 1))
	var seen: Enemy.VisionResult = guard_a.evaluate_vision(sim.world)
	assert_true(seen.transitioned_to_alert, "Already on `?`, it skips the freeze")
	assert_eq(guard_a.state, PatrolEnemy.State.ALERT, "And raises `!`")


func test_someone_walking_into_an_investigators_cone_is_chased_on_that_tick() -> void:
	scene([
		"############",
		"#..........#",
		"#.&.@.....a#",
		"#.........b#",
		"############",
	], {"a": Vector2.DOWN, "b": Vector2.DOWN})
	hold_her_still()
	var guard_a: PatrolEnemy = enemy(&"a")
	guard_a.hear(sim.world, Vector2i(10, 3))
	enemy(&"b").hear(sim.world, Vector2i(10, 1))
	put(guard_a, guard_a.cell, Vector2.LEFT)
	put(sim.protagonist, Vector2i(5, 2))
	var before: Vector2i = guard_a.cell
	sim.command_wait()
	assert_eq(guard_a.state, PatrolEnemy.State.ALERT, "Seeing him before its turn, it raises `!`")
	assert_lt(guard_a.cell.x, before.x, "And chases him on the same tick")
	assert_eq(enemy(&"b").state, PatrolEnemy.State.ALERT, "Its `!` alerts the enemy next to it")


func test_a_guard_does_not_see_him_behind_low_cover() -> void:
	scene([
		"##########",
		"#........#",
		"#.&.@L..a#",
		"#........#",
		"##########",
	], {"a": Vector2.LEFT})
	assert_false(enemy(&"a").evaluate_vision(sim.world).spotted, "The crate is between them")
	assert_eq(enemy(&"a").state, PatrolEnemy.State.PATROL, "It keeps patrolling")


func test_a_guard_sees_him_beside_low_cover_from_the_open_side() -> void:
	scene([
		"##########",
		"#...L....#",
		"#.&.@...a#",
		"#........#",
		"##########",
	], {"a": Vector2.LEFT})
	assert_true(enemy(&"a").evaluate_vision(sim.world).spotted, "The crate is beside him, not between them")


func test_staying_in_sight_raises_the_alert() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_in_its_cone()
	guard_a.evaluate_vision(sim.world)
	assert_true(guard_a.evaluate_vision(sim.world).transitioned_to_alert, "Still in its cone on the next look")
	assert_eq(guard_a.state, PatrolEnemy.State.ALERT, "It is on `!`")


func test_a_chaser_heads_for_where_it_last_saw_her() -> void:
	var stale: PatrolEnemy = _a_chaser_after_a_stale_sighting()
	var started_on: Vector2i = stale.cell
	sim.command_wait()
	assert_eq(stale.cell.y, started_on.y, "It stays on the row of the last seen cell")
	assert_true(stale.cell.x < started_on.x, "And moves toward it")


func test_a_chaser_gives_up_when_she_is_not_where_it_saw_her() -> void:
	var stale: PatrolEnemy = _a_chaser_after_a_stale_sighting()
	for _i in range(9):
		sim.command_wait()
	assert_false(stale.knows_of(sim.heroine), "Reaching the spot without seeing her clears its memory")
	assert_ne(stale.state, PatrolEnemy.State.ALERT, "With nothing left to chase it stops")


func test_an_alert_does_not_pull_an_enemy_out_of_a_fight() -> void:
	scene([
		"###########",
		"#.........#",
		"#.@.&a..b.#",
		"#.........#",
		"###########",
	], {"a": Vector2.LEFT, "b": Vector2.LEFT})
	var fighter: PatrolEnemy = chaser(&"a")
	sim.detection.check_contact(fighter)
	var caller: PatrolEnemy = enemy(&"b") # She is inside its cone
	sim.command_wait() # `?`
	sim.command_wait() # `!`: it alerts its allies
	assert_eq(caller.state, PatrolEnemy.State.ALERT, "The caller raised the alert")
	assert_true(sim.fights.has(fighter), "The fighter stays in the fight")


func test_enemies_never_step_onto_each_other_or_onto_her() -> void:
	scene([
		"#########",
		"#.......#",
		"#..&ab..#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#@......#",
		"#########",
	], {"a": Vector2.LEFT, "b": Vector2.LEFT})
	var front: PatrolEnemy = chaser(&"a")
	var behind: PatrolEnemy = chaser(&"b")
	assert_true(sim.world.blockers_for(behind).has(front.cell), "Another standing enemy is in the way")
	assert_false(sim.world.blockers_for(behind).has(behind.cell), "A unit is never in its own way")
	assert_false(sim.move_unit(behind, front.cell), "A step onto another unit is refused")
	for _i in range(4):
		sim.command_wait()
		if front.is_active() and behind.is_active():
			assert_ne(behind.cell, front.cell, "The second chaser goes around the first")
			assert_ne(behind.cell, sim.heroine.cell, "And never onto her")


func test_an_enemy_going_for_her_knocks_him_one_tile_aside() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&@..a.#",
		"#.......#",
		"#########",
	], {"a": Vector2.LEFT})
	var charger: PatrolEnemy = chaser(&"a")
	var stood_on: Vector2i = sim.protagonist.cell
	tick_until(func() -> bool: return sim.protagonist.cell != stood_on, 5)
	assert_true(
		sim.protagonist.cell == stood_on + Vector2i.UP or sim.protagonist.cell == stood_on + Vector2i.DOWN,
		"To a side, across the enemy's path (got %s)" % str(sim.protagonist.cell)
	)
	assert_eq(charger.cell, stood_on, "The enemy carries on into his cell")


func test_with_both_sides_blocked_he_and_the_enemy_swap_places() -> void:
	var one_tile_chaser := EnemyTypes.PATROL.duplicate() as EnemyType
	one_tile_chaser.chase_speed = EnemyType.ChaseSpeed.ONE_TILE # One step a tick: the cell it came from is where it stood
	scene([
		"########",
		"#..P...#",
		"#.&@..a#",
		"#..P...#",
		"########",
	], {"a": Vector2.LEFT}, {"a": one_tile_chaser})
	var charger: PatrolEnemy = chaser(&"a")
	var stood_on: Vector2i = sim.protagonist.cell
	var came_from: Vector2i = charger.cell
	for _i in range(5):
		if sim.protagonist.cell != stood_on:
			break
		came_from = charger.cell
		sim.command_wait()
	assert_eq(sim.protagonist.cell, came_from, "He ends up in the cell the enemy came from")
	assert_eq(charger.cell, stood_on, "And the enemy in his")


func test_an_engaged_enemy_takes_no_step() -> void:
	scene([
		"######",
		"#.&a.#",
		"#....#",
		"#.@..#",
		"######",
	])
	var front: PatrolEnemy = chaser(&"a")
	sim.detection.check_contact(front)
	assert_true(sim.world.is_engaged(front), "It is busy with her")
	assert_null(front.decide(sim.world).get("to_cell"), "Its action is not a step")


func test_a_chaser_that_loses_him_heads_one_tile_past_where_it_last_saw_his_move() -> void:
	# He runs out of its 5-tile sight in one go: it saw the run up to (6, 1), not where it ended.
	scene([
		"###########",
		"#a..@.....#",
		"###########",
		"#&#########",
		"###########",
	])
	var watcher: PatrolEnemy = enemy(&"a")
	alert(watcher, sim.protagonist)
	dash(sim.protagonist, Vector2i(9, 1))
	sim.command_wait()
	assert_eq(watcher.last_seen_cell(sim.protagonist), Vector2i(7, 1), "The last tile of the run it saw, then one more")


func test_a_chaser_after_him_that_sees_her_stops_and_freezes_on_her() -> void:
	scene([
		"############",
		"#a.&......@#",
		"############",
		"############",
	])
	hold_her_still()
	var watcher: PatrolEnemy = enemy(&"a")
	alert(watcher, sim.protagonist)
	var stood_on: Vector2i = watcher.cell
	sim.command_wait()
	assert_eq(watcher.cell, stood_on, "It drops its move")
	assert_eq(watcher.state, PatrolEnemy.State.SUSPICIOUS, "And freezes on `?`")
	sim.command_wait()
	assert_eq(watcher.state, PatrolEnemy.State.ALERT, "Still in sight a tick later: `!`")
	assert_eq(watcher.select_chase_target(sim.world), sim.heroine, "After her, who takes priority")


func test_a_chaser_that_has_lost_her_and_sees_him_freezes_on_him() -> void:
	scene([
		"##########",
		"#a...@...#",
		"##########",
		"#&########",
		"##########",
	])
	var watcher: PatrolEnemy = enemy(&"a")
	alert(watcher, sim.heroine, Vector2i(3, 1))
	var stood_on: Vector2i = watcher.cell
	sim.command_wait()
	assert_eq(watcher.cell, stood_on, "It drops its move")
	assert_eq(watcher.state, PatrolEnemy.State.SUSPICIOUS, "And freezes on `?` for him")
	assert_false(watcher.knows_of(sim.heroine), "Giving up on her")


func test_a_fast_chaser_is_not_stopped_by_a_first_step_that_looks_away_from_her() -> void:
	# Its first step faces up, where it sees him and not her; its second faces her again.
	scene([
		"########",
		"#@######",
		"#....&.#",
		"#a######",
		"########",
	], {"a": Vector2.UP}, {"a": type_with_chase_speed(EnemyType.ChaseSpeed.TWO_TILES)})
	hold_her_still()
	var fast: PatrolEnemy = chaser(&"a")
	sim.command_wait()
	assert_eq(fast.cell, Vector2i(2, 2), "Both steps taken")
	assert_eq(fast.state, PatrolEnemy.State.ALERT, "Still after her")


func test_an_alert_tells_allies_about_the_callers_target_only() -> void:
	scene([
		"############",
		"#..........#",
		"#....@...ab#",
		"#..........#",
		"#&.........#",
		"############",
	], {"a": Vector2.LEFT, "b": Vector2.LEFT})
	hold_her_still()
	var caller: PatrolEnemy = enemy(&"a")
	var ally: PatrolEnemy = enemy(&"b")
	remember(caller, sim.heroine) # It knows of her too, but raises the alarm about him
	sim.command_wait() # `?` on him
	sim.command_wait() # `!` on him: it alerts its allies
	assert_true(ally.is_aware_of(sim.protagonist), "The ally is after him")
	assert_false(ally.knows_of(sim.heroine), "And learns nothing about her")


# ==============================================================================
# Its eyes
# ==============================================================================

func test_an_enemy_holding_him_sees_all_around() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&.a@..#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT})
	var holder: PatrolEnemy = enemy(&"a")
	assert_false(holder.sees_unit_on(sim.world, sim.heroine.cell), "Facing him, she is behind it")
	sim.pins.grab(holder, sim.protagonist)
	assert_true(holder.get_viewer(sim.world).is_all_round(), "Holding him, it looks all around")
	assert_true(holder.sees_unit_on(sim.world, sim.heroine.cell), "So it sees her coming")
	assert_true(sim.world.get_enemy_vision_cells().has(sim.heroine.cell), "And she counts its circle as a cone")


func test_an_enemy_holding_her_watches_nothing() -> void:
	scene([
		"#########",
		"#.......#",
		"#.@..&a.#",
		"#.......#",
		"#########",
	], {"a": Vector2.LEFT})
	var holder: PatrolEnemy = enemy(&"a")
	assert_true(sim.world.get_enemy_vision_cells().has(Vector2i(4, 2)), "Free, its cone covers the tile in front of her")
	sim.pins.grab(holder, sim.heroine)
	assert_false(holder.is_watching(sim.world), "Holding her, it is busy with her")
	assert_true(sim.world.get_enemy_vision_cells().is_empty(), "So its cone is nobody's danger")


## An enemy fighting her on (5, 2), its back to the room below, and him far to its left in the dark.
func _an_enemy_fighting_her() -> PatrolEnemy:
	scene([
		"##########",
		"#........#",
		"#....&a..#",
		"#........#",
		"#@.......#",
		"##########",
	], {"a": Vector2.LEFT, "@": Vector2.UP})
	var fighter: PatrolEnemy = enemy(&"a")
	alert(fighter, sim.heroine)
	sim.fights.start(fighter)
	return fighter


func test_an_enemy_fighting_her_watches_nothing() -> void:
	var fighter: PatrolEnemy = _an_enemy_fighting_her()
	assert_false(fighter.is_watching(sim.world), "Fighting her, it is busy with her")
	assert_true(sim.world.get_enemy_vision_cells().is_empty(), "So its cone is nobody's danger")


func test_he_walks_in_front_of_a_fighter_unseen() -> void:
	var fighter: PatrolEnemy = _an_enemy_fighting_her()
	put(sim.protagonist, Vector2i(4, 3))
	assert_true(Sight.sees(sim.map, Viewer.new(fighter.cell, fighter.facing, fighter.type.vision_tiles, 90.0), sim.protagonist.cell), "He stands where its cone would be")
	sim.command_wait()
	assert_true(sim.fights.has(fighter), "Still fighting her")
	assert_false(fighter.knows_of(sim.protagonist), "It did not see him")
