extends "res://tests/SimTest.gd"
## `CompanionController`: following and swapping, the leash and regrouping, stances, `[Hold Close]`, the Dash
## and the escape dash (`docs/design/heroine.md`).


func _heroine_actions_next_tick() -> int:
	return sim.heroine.energy.actions_after_grant(gs.balance.base_tick_energy_threshold, sim.heroine.get_action_energy_cost(gs.balance))


## A lit, unalerted guard four tiles from her, inside the wall camera's light.
func _lit_guard() -> PatrolEnemy:
	place(Vector2i(9, 5), Vector2i(10, 5))
	return guard(&"cam_guard", Vector2i(14, 5), Vector2.DOWN)


# ==============================================================================
# Following
# ==============================================================================

func test_stepping_onto_her_swaps_places() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	assert_true(sim.command_move(Vector2i.LEFT), "The step succeeds")
	assert_eq(sim.protagonist.cell, Vector2i(2, 7), "He is on her cell")
	assert_eq(sim.heroine.cell, Vector2i(3, 7), "She is on his")


func test_she_steps_into_the_cell_he_leaves() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, Vector2i(3, 7), "One tile behind him")
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.protagonist.cell, Vector2i(5, 7), "He is two steps on")
	assert_eq(sim.heroine.cell, Vector2i(4, 7), "And she is still one tile behind")


func test_they_crouch_together_and_a_crouched_step_takes_two_ticks() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	var standing_aura: float = body.aura_scent_radius
	sim.command_toggle_crouch()
	assert_true(sim.heroine.is_crouching, "She crouches with him")
	assert_approx(body.aura_scent_radius, standing_aura, "Crouching does not change her scent")
	var tick: int = sim.tick_count
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.tick_count - tick, 2, "Half a tile per tick")
	assert_eq(sim.heroine.cell, Vector2i(3, 7), "She keeps up")


func test_her_regroup_goal_is_a_free_cell_next_to_him() -> void:
	place(Vector2i(10, 3), Vector2i(4, 3))
	guard(&"west", Vector2i(9, 3))
	var goal: Vector2i = sim.companion.choose_regroup_cell(sim.world, Vector2i(4, 3))
	assert_eq(map.manhattan_distance(goal, Vector2i(10, 3)), 1, "Next to him")
	assert_ne(goal, Vector2i(9, 3), "Never a cell an enemy stands on")


func test_she_has_no_regroup_goal_when_every_side_of_him_is_taken() -> void:
	place(Vector2i(10, 3), Vector2i(4, 3))
	for cell: Vector2i in [Vector2i(9, 3), Vector2i(11, 3), Vector2i(10, 2), Vector2i(10, 4)]:
		guard(&"side", cell)
	assert_eq(sim.companion.choose_regroup_cell(sim.world, Vector2i(4, 3)), Grid.NO_CELL, "No free side")


func test_separated_she_walks_back_and_settles_next_to_him() -> void:
	place(Vector2i(10, 3), Vector2i(4, 3))
	for _i in range(12):
		var before: Vector2i = sim.heroine.cell
		sim.command_wait()
		assert_true(map.manhattan_distance(before, sim.heroine.cell) <= 2, "Two steps a tick at most: she never teleports")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), gs.balance.companion_leash_tiles, "She ends up next to him")


func test_at_80_energy_a_step_she_catches_up_with_him_walking() -> void:
	place(Vector2i(4, 2), Vector2i(1, 2))
	for _i in range(8):
		sim.command_move(Vector2i.RIGHT)
	assert_eq(map.manhattan_distance(sim.protagonist.cell, sim.heroine.cell), 1, "Three tiles behind, she is next to him after eight steps")


func test_she_regroups_around_an_enemy_and_never_drops_it() -> void:
	place(Vector2i(10, 3), Vector2i(3, 3))
	gs.balance.aura_pulse_interval_ticks = 999 # No scent pulse: the enemy stays where it is
	var blocker: PatrolEnemy = guard(&"blocker", Vector2i(6, 2), Vector2.DOWN)
	for _i in range(30):
		if map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell) == 1:
			break
		sim.command_wait()
		assert_true(map.manhattan_distance(sim.heroine.cell, blocker.cell) > 1, "She keeps out of its reach")
		assert_true(blocker.is_active(), "She does not attack on the way")
	gs.balance.aura_pulse_interval_ticks = 3
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), 1, "She gets back to him")
	assert_eq(blocker.state, PatrolEnemy.State.PATROL, "Unnoticed")


func test_she_takes_one_or_two_steps_a_tick_depending_on_her_energy() -> void:
	place(Vector2i(9, 2), Vector2i(2, 2))
	sim.heroine.energy.value = 0
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 1, "0 + 100 energy pays for one step of 80")
	sim.heroine.energy.value = 60
	assert_eq(sim.companion.get_preview_cells(sim.world).size() - 1, 2, "60 + 100 pays for two")


func test_she_brakes_before_a_second_step_into_an_enemy_cone() -> void:
	# A corridor along row 2; the guard's 5-tile cone ends at (5,2), so (4,2) is safe and (5,2) is not.
	for cell: Vector2i in [Vector2i(2, 2), Vector2i(3, 1), Vector2i(3, 3), Vector2i(4, 1), Vector2i(4, 3)]:
		map.set_tile_type(cell, SimGridMap.TileType.PILLAR)
	place(Vector2i(12, 2), Vector2i(3, 2))
	var cone_guard: PatrolEnemy = guard(&"cone_guard", Vector2i(10, 2))
	sim.heroine.energy.value = 60 # Enough for two steps this tick
	assert_eq(sim.companion.get_preview_cells(sim.world), [Vector2i(3, 2), Vector2i(4, 2)] as Array[Vector2i], "Her preview stops after one tile")
	sim.command_wait()
	assert_eq(sim.heroine.cell, Vector2i(4, 2), "And so does she")
	assert_eq(cone_guard.state, PatrolEnemy.State.PATROL, "The guard never saw her")


func test_she_takes_no_step_at_weakened_speed_on_the_tick_she_stands_up() -> void:
	place(Vector2i(12, 3), Vector2i(3, 3))
	body.trigger_peak()
	for _i in range(gs.balance.peak_recovery_cooldown_ticks - 1):
		sim.command_wait()
	assert_eq(sim.heroine.cell, Vector2i(3, 3), "Collapsed, she stays where she fell")
	sim.command_wait() # She stands up: a weakened step costs 160, more than one tick's energy
	assert_true(body.is_heroine_weakened(), "She stood up weakened")
	assert_eq(sim.heroine.cell, Vector2i(3, 3), "No step yet")
	sim.command_wait()
	assert_eq(map.manhattan_distance(Vector2i(3, 3), sim.heroine.cell), 1, "One step on the next tick")


func test_on_her_own_she_walks_one_tile_a_tick() -> void:
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), gs.balance.heroine_move_energy_cost, "Following him: the regroup cost")
	sim.heroine.stance = Heroine.Stance.HOLD_COVER
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), gs.balance.heroine_solo_energy_cost, "Holding cover: the solo cost")
	sim.heroine.stance = Heroine.Stance.AUTONOMOUS_PURGE
	assert_eq(sim.heroine.get_action_energy_cost(gs.balance), gs.balance.heroine_solo_energy_cost, "Purging on her own: the same")
	sim.command_wait()
	assert_eq(_heroine_actions_next_tick(), 1, "Which is exactly one step a tick")


# ==============================================================================
# Stance and [Hold Close]
# ==============================================================================

func test_the_stance_switches_while_she_could_see_him() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	assert_true(sim.command_toggle_heroine_mode(), "Next to him")
	assert_eq(sim.heroine.stance, Heroine.Stance.HOLD_COVER, "She holds cover")


func test_the_stance_does_not_switch_behind_a_pillar() -> void:
	place(Vector2i(6, 5), Vector2i(4, 5)) # The pillar at (5,5) is between them
	assert_false(sim.command_toggle_heroine_mode(), "No line of sight")
	assert_eq(sim.heroine.stance, Heroine.Stance.PASSIVE_FOLLOW, "Unchanged")


func test_the_stance_does_not_switch_beyond_her_vision_range() -> void:
	place(Vector2i(2, 12), Vector2i(2, 2))
	assert_false(sim.command_toggle_heroine_mode(), "Ten tiles apart, nothing in between")


func test_the_stance_switches_whichever_way_she_faces() -> void:
	place(Vector2i(2, 4), Vector2i(2, 7), Vector2.DOWN) # Her back to him
	assert_true(sim.command_toggle_heroine_mode(), "Her cone could reach him if she turned")


func test_hold_close_needs_cover_next_to_one_of_them() -> void:
	place(Vector2i(4, 5), Vector2i(4, 6)) # He stands next to the pillar at (5,5)
	assert_true(sim.command_hold_close(true), "Next to a pillar")
	assert_approx(body.aura_scent_radius, 0.0, "Her scent is gone at once")
	place(Vector2i(2, 2), Vector2i(2, 3))
	sim.command_hold_close(false)
	assert_false(sim.command_hold_close(true), "On open floor there is nothing to hide behind")


# ==============================================================================
# Dash
# ==============================================================================

func test_a_dash_strike_drops_a_lit_unalerted_enemy_and_she_lands_on_its_cell() -> void:
	var target: PatrolEnemy = _lit_guard()
	assert_true(map.is_cell_camera_lit(target.cell), "The wall camera lights it")
	assert_true(sim.command_dash(), "[F] fires")
	assert_false(target.is_active(), "It drops at once")
	assert_eq(sim.heroine.cell, Vector2i(14, 5), "She lands where it stood")


func test_a_dash_costs_mana_and_starts_the_cooldown() -> void:
	_lit_guard()
	sim.command_dash()
	assert_approx(body.mana_total, 100.0 - gs.balance.heroine_dash_mana_cost, "heroine_dash_mana_cost")
	assert_eq(body.heroine_dash_cd, gs.balance.heroine_dash_cooldown_ticks - 1, "The cooldown, one tick already gone")
	assert_false(sim.companion.can_dash_now(sim.world), "No second Dash until it runs out")


func test_no_dash_at_an_enemy_in_the_dark_or_one_that_is_alerted() -> void:
	place(Vector2i(2, 12), Vector2i(3, 12))
	var unlit: PatrolEnemy = guard(&"unlit", Vector2i(6, 12), Vector2.RIGHT)
	assert_false(sim.companion.can_dash_strike(sim.world, unlit), "Outside every light")
	var lit: PatrolEnemy = _lit_guard()
	lit.alert_on(sim.heroine.cell, true)
	assert_false(sim.companion.can_dash_strike(sim.world, lit), "Alerted")


func test_a_dash_needs_a_straight_run_clear_of_walls_and_props() -> void:
	var target: PatrolEnemy = _lit_guard()
	assert_true(sim.companion.can_dash_strike(sim.world, target), "Nothing in between")
	map.set_tile_type(Vector2i(12, 5), SimGridMap.TileType.LOW_COVER)
	assert_false(sim.companion.can_dash_strike(sim.world, target), "A prop in between stops the Dash")
	assert_false(sim.command_dash(), "[F] does nothing")
	assert_eq(sim.heroine.cell, Vector2i(10, 5), "She stays where she is")
	sim.heroine.cell = Vector2i(11, 3)
	assert_true(sim.companion.can_dash_strike(sim.world, target), "From where the line misses the prop, the run is clear")


func test_a_strong_enemy_survives_the_strike_and_the_fight_goes_on() -> void:
	var tough: PatrolEnemy = _lit_guard()
	tough.type = type_with_hp(gs.balance.assassination_damage * 2.0)
	assert_true(sim.command_dash(), "[F] fires")
	assert_true(tough.is_active(), "More HP than assassination_damage: it stands")
	assert_true(tough.hp <= tough.type.max_hp - gs.balance.assassination_damage + 0.01, "It took assassination_damage, and the first exchange")
	assert_eq(map.manhattan_distance(sim.heroine.cell, tough.cell), 1, "She lands next to it")
	assert_true(sim.fights.has(tough), "And they fight")


func test_after_a_self_unpin_she_dashes_to_where_every_enemy_is_in_front_of_her() -> void:
	place(Vector2i(6, 3), Vector2i(3, 3), Vector2.UP)
	var front: PatrolEnemy = alerted_enemy(&"front", Vector2i(3, 2))
	sim.check_contact(front)
	var back: PatrolEnemy = alerted_enemy(&"back", Vector2i(3, 4))
	sim.check_contact(back)
	var mana_before: float = body.mana_total
	sim.command_wait() # She breaks free and dashes on the same tick
	assert_false(sim.pins.is_heroine_pinned(), "She broke free")
	assert_ne(sim.heroine.cell, Vector2i(3, 3), "She is no longer between them")
	assert_true(sim.companion.can_dash_to(sim.world, Vector2i(3, 3)), "Within Dash range and a clear run of where she was")
	assert_eq(body.heroine_dash_cd, gs.balance.heroine_dash_cooldown_ticks, "A normal Dash: the cooldown starts")
	assert_true(
		body.mana_total <= mana_before - gs.balance.self_unpin_mana_cost - gs.balance.heroine_dash_mana_cost + 0.01,
		"A normal Dash: its mana on top of the unpin"
	)
