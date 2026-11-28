extends "res://tests/SimTest.gd"
## `FireSystem`: what burning cells do to paths, to enemies and to her (`docs/design/items.md`).
## Throwing the Molotov that starts a fire is in `test_items.gd`.


## Every combat in this file starts with a Molotov in his hands.
func use_room(room: SimGridMap, protagonist_cell := Vector2i(3, 7), heroine_cell := Vector2i(2, 7)) -> void:
	super(room, protagonist_cell, heroine_cell)
	inventory.add(Items.MOLOTOV)


func _burning(cell: Vector2i) -> bool:
	return sim.world.is_burning(cell)


## The pair on open floor, with room for a fire to his right.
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


## She stands four tiles from him: a fire around her does not reach him.
func _her_apart_from_him() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&...@.#",
		"#.......#",
		"#########",
	])


## He is up the room; she is at the bottom of it looking down, with an enemy right behind her.
func _an_enemy_behind_her_down_the_room() -> PatrolEnemy:
	scene([
		"#######",
		"#..@..#",
		"#.....#",
		"#.....#",
		"#.....#",
		"#.....#",
		"#..a..#",
		"#..&..#",
		"#.....#",
		"#######",
	], {"&": Vector2.DOWN, "a": Vector2.LEFT})
	return chaser(&"a")


# ==============================================================================
# Burning cells
# ==============================================================================

func test_he_cannot_walk_into_fire() -> void:
	_open_floor()
	var stood_on: Vector2i = sim.protagonist.cell
	sim.command_use_item(Items.MOLOTOV, stood_on + 2 * Vector2i.RIGHT)
	assert_false(_burning(stood_on), "He is outside his own fire")
	assert_false(sim.command_move(Vector2i.RIGHT), "The step into it is refused")
	assert_eq(sim.protagonist.cell, stood_on, "He stays out")


func test_burning_cells_block_paths() -> void:
	_open_floor()
	var fire: Vector2i = sim.protagonist.cell + 3 * Vector2i.RIGHT
	sim.fires.ignite([fire] as Array[Vector2i], 5)
	var path: Array[Vector2i] = map.get_grid_path(fire + Vector2i.LEFT, fire + Vector2i.RIGHT, sim.world.get_burning_cells(), {}, 1.0, false)
	assert_false(path.is_empty(), "There is a way around")
	assert_false(path.has(fire), "It does not cross the fire")
	assert_true(sim.world.blockers_for(sim.protagonist).has(fire), "Fire is in everyone's way")


func test_a_fire_goes_out_when_its_ticks_run_out() -> void:
	_open_floor()
	var fire: Vector2i = sim.protagonist.cell + 3 * Vector2i.RIGHT
	sim.fires.ignite([fire, fire + Vector2i.RIGHT] as Array[Vector2i], 2)
	assert_true(sim.fires.is_burning(fire), "Burning")
	assert_true(sim.log.last_of_kind(CombatEvents.FireStarted) != null, "The fire is logged")
	sim.command_wait()
	sim.command_wait()
	assert_false(_burning(fire), "Out after two ticks")


# ==============================================================================
# Enemies in the fire
# ==============================================================================

func test_fire_damages_an_enemy_every_tick_it_stands_in_it() -> void:
	# Fenced in by low cover, which he can see over.
	scene([
		"#########",
		"#.......#",
		"#&.@....#",
		"#....L..#",
		"#...LaL.#",
		"#....L..#",
		"#.......#",
		"#########",
	])
	var trapped: PatrolEnemy = enemy(&"a")
	assert_true(sim.command_use_item(Items.MOLOTOV, trapped.cell), "Thrown")
	assert_approx(trapped.hp, trapped.type.max_hp - gs.balance.molotov_fire_damage_per_tick, "The first tick of fire")
	sim.command_wait()
	assert_approx(trapped.hp, trapped.type.max_hp - 2.0 * gs.balance.molotov_fire_damage_per_tick, "And the second")


func test_a_burning_enemy_runs_for_the_nearest_safe_tile() -> void:
	scene([
		"###########",
		"#.........#",
		"#&........#",
		"#..@..a...#",
		"#.........#",
		"#.........#",
		"###########",
	], {"a": Vector2.LEFT})
	var burner: PatrolEnemy = enemy(&"a")
	assert_true(sim.command_use_item(Items.MOLOTOV, burner.cell), "Thrown at it")
	var posted: Variant = sim.blackboard.get_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_true(posted is Vector2i and not _burning(posted as Vector2i), "It posts the safe tile it runs for")
	tick_until(func() -> bool: return not _burning(burner.cell), 3)
	assert_false(_burning(burner.cell), "It is out within three ticks")
	assert_true(burner.is_active(), "And alive")
	sim.command_wait()
	assert_true(sim.blackboard.get_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET) == null, "Out of the fire it withdraws its post")


func test_an_enemy_outside_never_walks_into_fire() -> void:
	# The fire fills the three columns between him and the bystander.
	scene([
		"############",
		"#..........#",
		"#&.........#",
		"#..@....a..#",
		"#..........#",
		"#..........#",
		"############",
	], {"a": Vector2.LEFT})
	var bystander: PatrolEnemy = enemy(&"a")
	sim.command_use_item(Items.MOLOTOV, bystander.cell + 2 * Vector2i.LEFT)
	for _i in range(gs.balance.molotov_duration_ticks):
		sim.command_wait()
		assert_false(_burning(bystander.cell), "It stays out")


# ==============================================================================
# Her in the fire
# ==============================================================================

func test_she_pays_mana_for_every_tick_she_stands_in_fire() -> void:
	_her_apart_from_him()
	body.add_instability(55.0)
	pin_her() # Held in place: she cannot leave
	assert_true(sim.command_use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown on her")
	var after_throw: float = body.mana_total
	sim.command_wait()
	assert_approx(after_throw - body.mana_total, gs.balance.molotov_heroine_burn_mana_per_tick, "molotov_heroine_burn_mana_per_tick", 0.05)


func test_free_she_walks_out_of_the_fire() -> void:
	_her_apart_from_him()
	sim.fires.ignite((Items.MOLOTOV as MolotovItem).get_area(sim, sim.heroine.cell), gs.balance.molotov_duration_ticks)
	tick_until(func() -> bool: return not _burning(sim.heroine.cell), 3)
	assert_false(_burning(sim.heroine.cell), "By the shortest way out")


func test_saved_from_a_pin_she_moves_on_the_same_tick() -> void:
	var grabber: PatrolEnemy = _an_enemy_behind_her_down_the_room()
	var held_on: Vector2i = sim.heroine.cell
	body.add_instability(55.0)
	sim.detection.check_contact(grabber)
	assert_true(sim.command_use_item(Items.MOLOTOV, grabber.cell + Vector2i.UP), "Fire on the pinner, not on her")
	assert_false(_burning(held_on), "Her cell does not burn")
	assert_false(sim.pins.is_held(sim.heroine), "The pin is broken")
	assert_ne(sim.heroine.cell, held_on, "She is already moving")


func test_saved_from_a_pin_while_collapsed_she_stays_down() -> void:
	var grabber: PatrolEnemy = _an_enemy_behind_her_down_the_room()
	var held_on: Vector2i = sim.heroine.cell
	body.trigger_peak()
	sim.detection.check_contact(grabber)
	assert_true(sim.pins.is_held(sim.heroine), "Pinned during the collapse")
	assert_true(sim.command_use_item(Items.MOLOTOV, grabber.cell + Vector2i.UP), "Fire on the pinner")
	assert_false(sim.pins.is_held(sim.heroine), "The pin is broken")
	assert_eq(sim.heroine.cell, held_on, "She does not move until the collapse ends")
	assert_false(sim.is_game_over, "The fire did not touch her")


func test_fire_on_her_at_tier_0_is_the_only_game_over() -> void:
	scene([
		"#######",
		"#.....#",
		"#.&.@.#",
		"#.....#",
		"#######",
	])
	body.trigger_peak()
	assert_true(sim.command_use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown on her")
	assert_true(sim.log.last_of_kind(CombatEvents.GameOver) != null and sim.is_game_over, "The Combat Game Over")
	var tick: int = sim.tick_count
	sim.command_wait()
	assert_eq(sim.tick_count, tick, "Nothing advances after it")


func test_a_big_enemy_is_in_fire_when_any_of_its_tiles_burns() -> void:
	var wide: PatrolEnemy = wide_chaser(sim.heroine.cell + Vector2i(0, 3))
	sim.fires.ignite([wide.cell + Vector2i.RIGHT] as Array[Vector2i], 2)
	assert_true(sim.world.is_in_fire(wide), "Only its right tile burns")
