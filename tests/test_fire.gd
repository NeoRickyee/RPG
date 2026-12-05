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
func _an_enemy_behind_her_down_the_room() -> Enemy:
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
	use_item(Items.MOLOTOV, stood_on + 2 * Vector2i.RIGHT)
	assert_false(_burning(stood_on), "He is outside his own fire")
	assert_false(walk(Vector2i.RIGHT), "The step into it is refused")
	assert_eq(sim.protagonist.cell, stood_on, "He stays out")


func test_burning_cells_block_paths() -> void:
	_open_floor()
	var fire: Vector2i = sim.protagonist.cell + 3 * Vector2i.RIGHT
	burn([fire] as Array[Vector2i], 5)
	var path: Array[Vector2i] = map.get_grid_path(fire + Vector2i.LEFT, fire + Vector2i.RIGHT, sim.world.get_burning_cells(), {}, 1.0, false)
	assert_false(path.is_empty(), "There is a way around")
	assert_false(path.has(fire), "It does not cross the fire")
	assert_true(sim.world.blockers_for(sim.protagonist).has(fire), "Fire is in everyone's way")


func test_a_fire_goes_out_when_its_ticks_run_out() -> void:
	_open_floor()
	var fire: Vector2i = sim.protagonist.cell + 3 * Vector2i.RIGHT
	burn([fire, fire + Vector2i.RIGHT] as Array[Vector2i], 2)
	assert_true(sim.fires.is_burning(fire), "Burning")
	assert_true(sim.log.last_of_kind(CombatEvents.FireStarted) != null, "The fire is logged")
	pass_tick()
	pass_tick()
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
	var trapped: Enemy = enemy(&"a")
	assert_true(use_item(Items.MOLOTOV, trapped.cell), "Thrown")
	assert_approx(trapped.hp, trapped.type.max_hp - molotov().fire_damage_per_tick, "The first tick of fire")
	pass_tick()
	assert_approx(trapped.hp, trapped.type.max_hp - 2.0 * molotov().fire_damage_per_tick, "And the second")


## An enemy fenced in by low cover, which he can see over, and a fire of its own numbers on it.
func _fenced_enemy_in(fires: Array[float]) -> Enemy:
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
	var trapped: Enemy = enemy(&"a")
	for damage in fires:
		var zone := FireSystem.Zone.new([trapped.cell] as Array[Vector2i], 5)
		zone.damage_per_tick = damage
		sim.fires.ignite(zone)
	return trapped


func test_a_fire_burns_with_the_numbers_its_source_gave_it() -> void:
	var trapped: Enemy = _fenced_enemy_in([3.0])
	pass_tick()
	assert_approx(trapped.hp, trapped.type.max_hp - 3.0, "Its own damage, not the Molotov's")


func test_where_fires_overlap_the_strongest_one_counts() -> void:
	var trapped: Enemy = _fenced_enemy_in([3.0, 5.0])
	pass_tick()
	assert_approx(trapped.hp, trapped.type.max_hp - 5.0, "Once, at the stronger fire's damage")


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
	var burner: Enemy = enemy(&"a")
	assert_true(use_item(Items.MOLOTOV, burner.cell), "Thrown at it")
	tick_until(func() -> bool: return not _burning(burner.cell), 3)
	assert_false(_burning(burner.cell), "It is out within three ticks")
	assert_true(burner.is_active(), "And alive")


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
	var bystander: Enemy = enemy(&"a")
	use_item(Items.MOLOTOV, bystander.cell + 2 * Vector2i.LEFT)
	for _i in range(molotov().duration_ticks):
		pass_tick()
		assert_false(_burning(bystander.cell), "It stays out")


# ==============================================================================
# Her in the fire
# ==============================================================================

func test_she_pays_mana_for_every_tick_she_stands_in_fire() -> void:
	_her_apart_from_him()
	body.add_instability(55.0)
	pin_her() # Held in place: she cannot leave
	assert_true(use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown on her")
	var after_throw: float = body.mana_total
	pass_tick()
	assert_approx(after_throw - body.mana_total, molotov().heroine_burn_mana_per_tick, "heroine_burn_mana_per_tick", 0.05)


func test_free_she_walks_out_of_the_fire() -> void:
	_her_apart_from_him()
	burn(molotov().get_area(sim, sim.heroine.cell), molotov().duration_ticks)
	tick_until(func() -> bool: return not _burning(sim.heroine.cell), 3)
	assert_false(_burning(sim.heroine.cell), "By the shortest way out")


func test_saved_from_a_pin_she_moves_on_the_same_tick() -> void:
	var grabber: Enemy = _an_enemy_behind_her_down_the_room()
	var held_on: Vector2i = sim.heroine.cell
	body.add_instability(55.0)
	sim.detection.check_contact(grabber)
	assert_true(use_item(Items.MOLOTOV, grabber.cell + Vector2i.UP), "Fire on the pinner, not on her")
	assert_false(_burning(held_on), "Her cell does not burn")
	assert_false(sim.pins.is_held(sim.heroine), "The pin is broken")
	assert_ne(sim.heroine.cell, held_on, "She is already moving")


func test_saved_from_a_pin_while_collapsed_she_stays_down() -> void:
	var grabber: Enemy = _an_enemy_behind_her_down_the_room()
	var held_on: Vector2i = sim.heroine.cell
	body.trigger_peak()
	sim.detection.check_contact(grabber)
	assert_true(sim.pins.is_held(sim.heroine), "Pinned during the collapse")
	assert_true(use_item(Items.MOLOTOV, grabber.cell + Vector2i.UP), "Fire on the pinner")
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
	assert_true(use_item(Items.MOLOTOV, sim.heroine.cell), "Thrown on her")
	assert_true(sim.log.last_of_kind(CombatEvents.GameOver) != null and sim.is_game_over, "The Combat Game Over")
	var tick: int = sim.tick_count
	pass_tick()
	assert_eq(sim.tick_count, tick, "Nothing advances after it")


func test_a_big_enemy_is_in_fire_when_any_of_its_tiles_burns() -> void:
	var wide: Enemy = wide_chaser(sim.heroine.cell + Vector2i(0, 3))
	burn([wide.cell + Vector2i.RIGHT] as Array[Vector2i], 2)
	assert_true(sim.world.is_in_fire(wide), "Only its right tile burns")
