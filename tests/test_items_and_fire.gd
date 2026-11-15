extends "res://tests/SimTest.gd"
## The items he uses (`CrystalItem`, `MolotovItem` through `UseItemAction`) and fire (`FireSystem`)
## (`docs/design/items.md`).


func before_each() -> void:
	super()
	inventory.add(Items.MOLOTOV)


func _burning(cell: Vector2i) -> bool:
	return sim.world.is_burning(cell)


## She is pinned from behind at TIER_2 by an enemy north of her, with him three tiles east.
func _pinned_with_him_in_reach() -> PatrolEnemy:
	place(Vector2i(6, 7), Vector2i(3, 7))
	var pinner: PatrolEnemy = alerted_enemy(&"grabber", Vector2i(3, 6))
	sim.check_contact(pinner)
	body.add_instability(55.0)
	return pinner


# ==============================================================================
# Crystal
# ==============================================================================

func test_a_crystal_is_not_thrown_beyond_its_range() -> void:
	place(Vector2i(3 + int(gs.balance.crystal_throw_range_tiles) + 2, 3), Vector2i(3, 3))
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Too far")
	assert_approx(inventory.crystal_charge, 100.0, "The charge is kept")


func test_a_crystal_is_not_thrown_without_a_clear_line() -> void:
	place(Vector2i(7, 4), Vector2i(3, 4)) # The pillar at (5,4) stands between them
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "No line of sight")


func test_a_thrown_crystal_gives_her_its_whole_charge() -> void:
	place(Vector2i(6, 3), Vector2i(3, 3))
	body.spend_mana(60.0)
	assert_true(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Three tiles, clear line")
	assert_approx(body.mana_total, 100.0, "Her mana is refilled up to mana_max")
	assert_approx(inventory.crystal_charge, 0.0, "The crystal is empty")


func test_an_empty_crystal_does_nothing() -> void:
	inventory.set_crystal_charge(0.0)
	assert_false(sim.command_use_item(Items.RESONANCE_CRYSTAL), "Nothing to give")


# ==============================================================================
# Molotov
# ==============================================================================

func test_a_molotov_burns_three_by_three_for_its_duration() -> void:
	place(Vector2i(6, 7), Vector2i(6, 12))
	assert_eq((Items.MOLOTOV as MolotovItem).get_area(sim, Vector2i(7, 2)).size(), 9, "One tile around the impact, on open floor")
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(8, 7)), "Thrown")
	assert_eq(inventory.count(Items.MOLOTOV), 0, "It is used up")
	assert_eq(sim.fires.zones[0].ttl_ticks, gs.balance.molotov_duration_ticks - 1, "molotov_duration_ticks, one already burned")


func test_he_never_throws_a_molotov_that_would_burn_him() -> void:
	place(Vector2i(6, 7), Vector2i(6, 12))
	assert_false(sim.command_use_item(Items.MOLOTOV, Vector2i(7, 7)), "One tile away the fire would cover his own")
	assert_eq(inventory.count(Items.MOLOTOV), 1, "A refused throw keeps the Molotov")


func test_he_cannot_walk_into_fire() -> void:
	place(Vector2i(6, 7), Vector2i(6, 12))
	sim.command_use_item(Items.MOLOTOV, Vector2i(8, 7))
	assert_false(_burning(sim.protagonist.cell), "He is outside his own fire")
	assert_false(sim.command_move(Vector2i.RIGHT), "The step into it is refused")
	assert_eq(sim.protagonist.cell, Vector2i(6, 7), "He stays out")


func test_fire_on_the_enemy_holding_her_breaks_the_pin() -> void:
	var pinner: PatrolEnemy = _pinned_with_him_in_reach()
	assert_true(sim.command_use_item(Items.MOLOTOV, Items.MOLOTOV.default_target(sim)), "Thrown at whoever holds her")
	assert_false(sim.pins.is_heroine_pinned(), "It lets go")
	assert_true(_burning(pinner.cell) and sim.world.is_cell_lit(pinner.cell), "Its cell burns and gives light")
	assert_false(sim.pins.is_heroine_pinned(), "An enemy standing in fire does not grab her again")


func test_fire_reaching_her_is_absorbed_by_her_uniform() -> void:
	_pinned_with_him_in_reach()
	var total_before: float = body.mana_total
	sim.command_use_item(Items.MOLOTOV, Items.MOLOTOV.default_target(sim))
	assert_true(body.mana_total <= total_before - gs.balance.molotov_heroine_shield_mana_cost + 0.01, "For molotov_heroine_shield_mana_cost")
	assert_false(sim.is_game_over, "Clothed: no Game Over")


func test_burning_cells_block_paths() -> void:
	place(Vector2i(6, 7), Vector2i(6, 12))
	sim.ignite([Vector2i(3, 7)] as Array[Vector2i], 5)
	var path: Array[Vector2i] = map.get_grid_path(Vector2i(1, 7), Vector2i(5, 7), sim.world.get_burning_cells(), {}, 1.0, false)
	assert_false(path.is_empty(), "There is a way around")
	assert_false(path.has(Vector2i(3, 7)), "It does not cross the fire")
	assert_true(sim.world.blockers_for(sim.protagonist).has(Vector2i(3, 7)), "Fire is in everyone's way")


func test_fire_damages_an_enemy_every_tick_it_stands_in_it() -> void:
	place(Vector2i(11, 10), Vector2i(2, 11))
	var trapped: PatrolEnemy = guard(&"trapped", Vector2i(13, 12))
	for cell: Vector2i in [Vector2i(12, 12), Vector2i(14, 12), Vector2i(13, 11), Vector2i(13, 13)]:
		map.set_tile_type(cell, SimGridMap.TileType.LOW_COVER) # Fenced in, but he can see it over the cover
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(13, 12)), "Thrown")
	assert_approx(trapped.hp, trapped.type.max_hp - gs.balance.molotov_fire_damage_per_tick, "The first tick of fire")
	sim.command_wait()
	assert_approx(trapped.hp, trapped.type.max_hp - 2.0 * gs.balance.molotov_fire_damage_per_tick, "And the second")


func test_a_burning_enemy_runs_for_the_nearest_safe_tile() -> void:
	place(Vector2i(4, 12), Vector2i(2, 11))
	var burner: PatrolEnemy = guard(&"burner", Vector2i(7, 12))
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(7, 12)), "Thrown at it")
	var posted: Variant = sim.blackboard.get_post(&"burner", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_true(posted is Vector2i and not _burning(posted as Vector2i), "It posts the safe tile it runs for")
	tick_until(func() -> bool: return not _burning(burner.cell), 3)
	assert_false(_burning(burner.cell), "It is out within three ticks")
	assert_true(burner.is_active(), "And alive")
	sim.command_wait()
	assert_true(sim.blackboard.get_post(&"burner", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET) == null, "Out of the fire it withdraws its post")


func test_an_enemy_outside_never_walks_into_fire() -> void:
	place(Vector2i(4, 12), Vector2i(2, 11))
	var bystander: PatrolEnemy = guard(&"bystander", Vector2i(9, 12))
	sim.command_use_item(Items.MOLOTOV, Vector2i(7, 12))
	for _i in range(gs.balance.molotov_duration_ticks):
		sim.command_wait()
		assert_false(_burning(bystander.cell), "It stays out")


func test_a_fire_goes_out_when_its_ticks_run_out() -> void:
	sim.ignite([Vector2i(8, 12), Vector2i(9, 12)] as Array[Vector2i], 2)
	assert_true(sim.fires.is_burning(Vector2i(9, 12)), "Burning")
	assert_true(sim.log.last_of_kind(CombatEvents.FireStarted) != null, "The fire is logged")
	sim.fires.age()
	sim.fires.age()
	assert_false(_burning(Vector2i(9, 12)), "Out after two ticks")


# ==============================================================================
# Her in the fire
# ==============================================================================

func test_she_pays_mana_for_every_tick_she_stands_in_fire() -> void:
	place(Vector2i(9, 7), Vector2i(5, 7))
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null, &"test_trap") # Held in place: she cannot leave
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(5, 7)), "Thrown on her")
	var after_throw: float = body.mana_total
	sim.command_wait()
	assert_approx(after_throw - body.mana_total, gs.balance.molotov_heroine_burn_mana_per_tick, "molotov_heroine_burn_mana_per_tick", 0.05)


func test_free_she_walks_out_of_the_fire() -> void:
	place(Vector2i(9, 7), Vector2i(5, 7))
	sim.ignite((Items.MOLOTOV as MolotovItem).get_area(sim, Vector2i(5, 7)), gs.balance.molotov_duration_ticks)
	tick_until(func() -> bool: return not _burning(sim.heroine.cell), 3)
	assert_false(_burning(sim.heroine.cell), "By the shortest way out")


func test_saved_from_a_pin_she_moves_on_the_same_tick() -> void:
	place(Vector2i(3, 2), Vector2i(3, 8), Vector2.DOWN)
	var grabber: PatrolEnemy = alerted_enemy(&"grabber", Vector2i(3, 7)) # Behind her
	body.add_instability(55.0)
	sim.check_contact(grabber)
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(3, 6)), "Fire on the pinner, not on her")
	assert_false(_burning(Vector2i(3, 8)), "Her cell does not burn")
	assert_false(sim.pins.is_heroine_pinned(), "The pin is broken")
	assert_ne(sim.heroine.cell, Vector2i(3, 8), "She is already moving")


func test_saved_from_a_pin_while_collapsed_she_stays_down() -> void:
	place(Vector2i(3, 2), Vector2i(3, 8), Vector2.DOWN)
	body.trigger_peak()
	var grabber: PatrolEnemy = alerted_enemy(&"grabber", Vector2i(3, 7))
	sim.check_contact(grabber)
	assert_true(sim.pins.is_heroine_pinned(), "Pinned during the collapse")
	assert_true(sim.command_use_item(Items.MOLOTOV, Vector2i(3, 6)), "Fire on the pinner")
	assert_false(sim.pins.is_heroine_pinned(), "The pin is broken")
	assert_eq(sim.heroine.cell, Vector2i(3, 8), "She does not move until the collapse ends")
	assert_false(sim.is_game_over, "The fire did not touch her")


func test_fire_on_her_at_tier_0_is_the_only_game_over() -> void:
	place(Vector2i(6, 7), Vector2i(4, 7))
	body.trigger_peak()
	assert_true(sim.command_use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown on her")
	assert_true(sim.log.last_of_kind(CombatEvents.GameOver) != null and sim.is_game_over, "The Combat Game Over")
	var tick: int = sim.tick_count
	sim.command_wait()
	assert_eq(sim.tick_count, tick, "Nothing advances after it")
