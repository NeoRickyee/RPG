extends "res://tests/SimTest.gd"
## `PatrolEnemy` and how enemies move among each other: scent, the `?` grace tick, the chase, knocking him
## aside, fire, and the squad blackboard (`docs/design/stealth.md`, `docs/design/combat.md`).


func test_a_scent_pulse_within_her_aura_starts_a_slow_drift() -> void:
	place(Vector2i(4, 5), Vector2i(4, 6))
	var enemy: PatrolEnemy = guard(&"guard", Vector2i(6, 7), Vector2.UP)
	assert_true(enemy.receive_mana_scent_pulse(sim.world), "It is inside her 3.5-tile aura")
	assert_eq(enemy.state, PatrolEnemy.State.SCENT_DRIFT, "It drifts toward the scent")
	assert_eq(enemy.get_action_energy_cost(gs.balance), enemy.type.scent_drift_energy_cost, "At its drift speed")


func test_a_scent_pulse_beyond_her_aura_is_not_noticed() -> void:
	place(Vector2i(4, 5), Vector2i(4, 6))
	var enemy: PatrolEnemy = guard(&"far_guard", Vector2i(12, 12), Vector2.UP)
	assert_false(enemy.receive_mana_scent_pulse(sim.world), "Too far away")
	assert_eq(enemy.state, PatrolEnemy.State.PATROL, "It keeps patrolling")


func test_a_drifting_enemy_loses_the_trail_when_her_scent_is_gone() -> void:
	place(Vector2i(4, 5), Vector2i(4, 6))
	var enemy: PatrolEnemy = guard(&"guard", Vector2i(6, 7), Vector2.UP)
	enemy.receive_mana_scent_pulse(sim.world)
	assert_true(sim.command_hold_close(true), "Next to a pillar he can hold her close")
	enemy.decide_goal(false, body.aura_scent_radius <= 0.01)
	assert_eq(enemy.state, PatrolEnemy.State.PATROL, "With no scent it goes back to its patrol")


func test_the_first_tick_in_a_cone_is_only_a_suspicion() -> void:
	place(Vector2i(5, 3), Vector2i(2, 3))
	var enemy: PatrolEnemy = guard(&"guard", Vector2i(8, 3))
	var seen: Enemy.VisionResult = enemy.evaluate_vision(sim.world)
	assert_true(seen.spotted, "He is inside its cone")
	assert_false(seen.transitioned_to_alert, "The first tick does not alert it")
	assert_eq(enemy.state, PatrolEnemy.State.SUSPICIOUS, "It stops on `?`")


func test_breaking_sight_during_the_suspicion_drops_it_to_a_quiet_check() -> void:
	place(Vector2i(5, 3), Vector2i(2, 3))
	var enemy: PatrolEnemy = guard(&"guard", Vector2i(8, 3))
	enemy.evaluate_vision(sim.world)
	sim.protagonist.cell = Vector2i(1, 3) # Out of its range
	sim.heroine.cell = Vector2i(1, 2)
	assert_false(enemy.evaluate_vision(sim.world).spotted, "Nobody is in its cone any more")
	assert_eq(enemy.state, PatrolEnemy.State.SCENT_DRIFT, "It goes to look, without the alert")


func test_staying_in_sight_raises_the_alert() -> void:
	place(Vector2i(5, 3), Vector2i(2, 3))
	var enemy: PatrolEnemy = guard(&"guard", Vector2i(8, 3))
	enemy.evaluate_vision(sim.world)
	assert_true(enemy.evaluate_vision(sim.world).transitioned_to_alert, "Still in its cone on the next look")
	assert_eq(enemy.state, PatrolEnemy.State.ALERT, "It is on `!`")


func test_a_chaser_heads_for_where_it_last_saw_her() -> void:
	place(Vector2i(3, 12), Vector2i(2, 12))
	var chaser: PatrolEnemy = guard(&"chaser", Vector2i(14, 2))
	chaser.alert_on(Vector2i(9, 2), true) # It saw her there; she is elsewhere now
	sim.command_wait()
	assert_eq(chaser.cell.y, 2, "It stays on the row of the last seen cell")
	assert_true(chaser.cell.x < 14, "And moves toward it")


func test_a_chaser_gives_up_when_she_is_not_where_it_saw_her() -> void:
	place(Vector2i(3, 12), Vector2i(2, 12))
	var chaser: PatrolEnemy = guard(&"chaser", Vector2i(14, 2))
	chaser.alert_on(Vector2i(9, 2), true)
	for _i in range(9):
		sim.command_wait()
	assert_eq(chaser.last_seen_heroine_cell, Grid.NO_CELL, "Reaching the spot without seeing her clears its memory")
	assert_ne(chaser.state, PatrolEnemy.State.ALERT, "With nothing left to chase it stops")


func test_an_alert_does_not_pull_an_enemy_out_of_a_fight() -> void:
	place(Vector2i(3, 7), Vector2i(5, 7))
	var fighter: PatrolEnemy = alerted_enemy(&"fighter", Vector2i(6, 7))
	sim.check_contact(fighter)
	var caller: PatrolEnemy = guard(&"caller", Vector2i(8, 3))
	sim._broadcast_alert(caller, sim.heroine.cell, true)
	assert_true(sim.fights.has(fighter), "It stays in the fight")


func test_enemies_never_step_onto_each_other_or_onto_her() -> void:
	place(Vector2i(2, 12), Vector2i(3, 3))
	var front: PatrolEnemy = alerted_enemy(&"front", Vector2i(4, 3))
	var behind: PatrolEnemy = alerted_enemy(&"behind", Vector2i(5, 3))
	assert_true(sim.world.blockers_for(behind).has(front.cell), "Another standing enemy is in the way")
	assert_false(sim.world.blockers_for(behind).has(behind.cell), "A unit is never in its own way")
	assert_false(sim.move_unit(behind, front.cell), "A step onto another unit is refused")
	for _i in range(4):
		sim.command_wait()
		if front.is_active() and behind.is_active():
			assert_ne(behind.cell, front.cell, "The second chaser goes around the first")
			assert_ne(behind.cell, sim.heroine.cell, "And never onto her")


func test_an_enemy_going_for_her_knocks_him_one_tile_aside() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	var charger: PatrolEnemy = alerted_enemy(&"charger", Vector2i(6, 7))
	tick_until(func() -> bool: return sim.protagonist.cell != Vector2i(3, 7), 5)
	assert_true(
		sim.protagonist.cell == Vector2i(3, 6) or sim.protagonist.cell == Vector2i(3, 8),
		"To a side, across the enemy's path (got %s)" % str(sim.protagonist.cell)
	)
	assert_eq(charger.cell, Vector2i(3, 7), "The enemy carries on into his cell")


func test_with_both_sides_blocked_he_and_the_enemy_swap_places() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	map.set_tile_type(Vector2i(3, 6), SimGridMap.TileType.PILLAR)
	map.set_tile_type(Vector2i(3, 8), SimGridMap.TileType.PILLAR)
	var charger: PatrolEnemy = alerted_enemy(&"charger", Vector2i(6, 7))
	var came_from: Vector2i = charger.cell
	for _i in range(5):
		if sim.protagonist.cell != Vector2i(3, 7):
			break
		came_from = charger.cell
		sim.command_wait()
	assert_eq(sim.protagonist.cell, came_from, "He ends up in the cell the enemy came from")
	assert_eq(charger.cell, Vector2i(3, 7), "And the enemy in his")


func test_an_engaged_enemy_takes_no_step() -> void:
	place(Vector2i(2, 12), Vector2i(3, 3))
	var front: PatrolEnemy = alerted_enemy(&"front", Vector2i(4, 3))
	sim.check_contact(front)
	assert_true(sim.world.is_engaged(front), "It is busy with her")
	assert_null(front.decide(sim.world).get("to_cell"), "Its action is not a step")


func test_enemies_in_one_combat_share_a_blackboard() -> void:
	assert_eq(guard(&"a", Vector2i(3, 3)).blackboard, sim.blackboard, "The first")
	assert_eq(guard(&"b", Vector2i(5, 3)).blackboard, sim.blackboard, "And the second")
