extends "res://tests/SimTest.gd"
## The items he uses: `CrystalItem` and `MolotovItem`, through `UseItemAction` (`docs/design/items.md`).
## What the fire does once it burns is in `test_fire.gd`.


## Every combat in this file starts with a Molotov in his hands.
func use_room(room: SimGridMap, protagonist_cell := Vector2i(3, 7), heroine_cell := Vector2i(2, 7)) -> void:
	super(room, protagonist_cell, heroine_cell)
	inventory.add(Items.MOLOTOV)


## The pair on open floor, with room to throw to his right.
func _open_floor() -> void:
	scene([
		"###########",
		"#.........#",
		"#.........#",
		"#.&@......#",
		"#.........#",
		"#.........#",
		"###########",
	])


## She is pinned from behind at TIER_2 by an enemy above her (she faces down), with him three tiles to her right.
func _pinned_with_him_in_reach() -> Enemy:
	scene([
		"#########",
		"#.......#",
		"#..a....#",
		"#..&..@.#",
		"#.......#",
		"#########",
	], {"&": Vector2.DOWN})
	var pinner: Enemy = chaser(&"a")
	sim.detection.check_contact(pinner)
	body.add_instability(55.0)
	return pinner


# ==============================================================================
# Crystal
# ==============================================================================

func test_a_crystal_is_not_thrown_beyond_its_range() -> void:
	scene([
		"###########",
		"#.&.....@.#",
		"#.........#",
		"###########",
	])
	assert_lt(crystal().throw_range_tiles, 6.0, "Its throw range")
	assert_false(use_item(Items.RESONANCE_CRYSTAL), "Six tiles is too far")
	assert_approx(inventory.crystal_charge, 100.0, "The charge is kept")


func test_a_crystal_is_not_thrown_without_a_clear_line() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&.P.@.#",
		"#.......#",
		"#########",
	])
	assert_false(use_item(Items.RESONANCE_CRYSTAL), "No line of sight")


func test_a_thrown_crystal_gives_her_its_whole_charge() -> void:
	scene([
		"########",
		"#.&..@.#",
		"#......#",
		"########",
	])
	body.spend_mana(60.0)
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "Three tiles, clear line")
	assert_approx(body.mana_total, 100.0, "Her mana is refilled up to mana_max")
	assert_approx(inventory.crystal_charge, 0.0, "The crystal is empty")


func test_an_empty_crystal_does_nothing() -> void:
	inventory.set_crystal_charge(0.0)
	assert_false(use_item(Items.RESONANCE_CRYSTAL), "Nothing to give")


# ==============================================================================
# Molotov
# ==============================================================================

func test_a_molotov_burns_three_by_three_for_its_duration() -> void:
	_open_floor()
	var target: Vector2i = sim.protagonist.cell + 2 * Vector2i.RIGHT
	assert_eq((Items.MOLOTOV as MolotovItem).get_area(sim, target).size(), 9, "One tile around the impact, on open floor")
	assert_true(use_item(Items.MOLOTOV, target), "Thrown")
	assert_eq(inventory.count(Items.MOLOTOV), 0, "It is used up")
	for _i in range(molotov().duration_ticks - 2):
		pass_tick()
	assert_true(sim.world.is_burning(target), "Still burning on its last tick")
	pass_tick()
	assert_false(sim.world.is_burning(target), "Out after its duration_ticks, the tick of the throw included")


func test_he_never_throws_a_molotov_that_would_burn_him() -> void:
	_open_floor()
	assert_false(use_item(Items.MOLOTOV, sim.protagonist.cell + Vector2i.RIGHT), "One tile away the fire would cover his own")
	assert_eq(inventory.count(Items.MOLOTOV), 1, "A refused throw keeps the Molotov")


## An unlit hall: him looking right with her behind him, a pillar two tiles down and to his right, and low cover
## below it.
func _hall() -> void:
	scene([
		"################",
		"#..............#",
		"#&@............#",
		"#..............#",
		"#...P..........#",
		"#.....-........#",
		"################",
	])


func test_a_molotov_lands_on_open_floor_in_range() -> void:
	_hall()
	assert_true(molotov().can_target(sim, Vector2i(5, 3)), "A few tiles off, on the floor")


func test_a_molotov_never_lands_on_a_wall_or_a_pillar() -> void:
	_hall()
	assert_false(molotov().can_target(sim, Vector2i(4, 4)), "A pillar")
	assert_false(molotov().can_target(sim, Vector2i(5, 0)), "A wall")


func test_a_molotov_never_lands_out_of_range() -> void:
	_hall()
	var reach: int = floori(molotov().throw_range_tiles)
	assert_true(molotov().can_target(sim, Vector2i(2 + reach, 2)), "At throw_range_tiles")
	assert_false(molotov().can_target(sim, Vector2i(2 + reach + 2, 2)), "Beyond it")


func test_a_pillar_in_the_way_stops_a_molotov() -> void:
	_hall()
	assert_false(molotov().can_target(sim, Vector2i(5, 5)), "Behind the pillar")


func test_a_molotov_flies_over_low_cover_in_the_dark() -> void:
	_hall()
	assert_true(molotov().can_target(sim, Vector2i(7, 5)), "Past the low cover beside it, in the unlit hall")


func test_the_aim_marks_her_tile_shielded_while_she_is_clothed() -> void:
	_open_floor()
	assert_eq(molotov().heroine_mark(sim, Vector2i(1, 2)), Item.HeroineMark.SHIELDED, "The fire would reach her")
	assert_eq(molotov().heroine_mark(sim, Vector2i(6, 3)), Item.HeroineMark.NONE, "Not there")


func test_the_aim_marks_her_tile_injured_at_tier_0() -> void:
	_open_floor()
	body.trigger_peak()
	assert_eq(body.outfit_integrity_tier, HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED, "Uniform gone")
	assert_eq(molotov().heroine_mark(sim, Vector2i(1, 2)), Item.HeroineMark.INJURED, "Nothing to shield her")


func test_he_uses_no_item_while_he_is_held() -> void:
	_open_floor()
	hold_him()
	assert_false(use_item(Items.MOLOTOV, Vector2i(6, 3)), "Held")
	assert_eq(inventory.count(Items.MOLOTOV), 1, "It stays in his hands")


func test_fire_on_the_enemy_holding_her_breaks_the_pin() -> void:
	var pinner: Enemy = _pinned_with_him_in_reach()
	assert_true(use_item(Items.MOLOTOV, Items.MOLOTOV.aim_start(sim)), "Thrown at whoever holds her")
	assert_false(sim.pins.is_held(sim.heroine), "It lets go")
	assert_true(sim.world.is_burning(pinner.cell) and sim.world.is_cell_lit(pinner.cell), "Its cell burns and gives light")
	assert_false(sim.pins.is_held(sim.heroine), "An enemy standing in fire does not grab her again")


func test_fire_reaching_her_is_absorbed_by_her_uniform() -> void:
	_pinned_with_him_in_reach()
	var total_before: float = body.mana_total
	use_item(Items.MOLOTOV, Items.MOLOTOV.aim_start(sim))
	assert_true(body.mana_total <= total_before - molotov().heroine_shield_mana_cost + 0.01, "For heroine_shield_mana_cost")
	assert_false(sim.is_game_over, "Clothed: no Game Over")
