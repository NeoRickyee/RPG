extends "res://tests/SimTest.gd"
## `TacticalReadout`: what the player knows of a combat, as every view shows it. No scene is needed.

var readout: TacticalReadout


func _read(heroine_debug: bool = false) -> void:
	readout = TacticalReadout.build(sim, heroine_debug)


## A dark room one row deep, drawn as `row`, in which he looks left.
func _he_looks_left(row: String) -> void:
	scene(["#######", row, "#.....#", "#######"], {"@": Vector2.LEFT})
	_read()


func test_she_is_shown_inside_his_cone() -> void:
	_he_looks_left("#&@...#")
	assert_true(readout.is_shown(sim.heroine), "In front of him")
	assert_gt(readout.scent_radius, 0.0, "With her scent ring")


func test_she_is_shown_right_behind_him() -> void:
	_he_looks_left("#.@&..#")
	assert_true(readout.is_shown(sim.heroine), "Inside his sense halo")


func test_she_her_scent_ring_and_her_next_steps_hide_in_the_fog() -> void:
	_he_looks_left("#.@.&.#")
	assert_false(readout.is_shown(sim.heroine), "Two tiles behind him, in the dark")
	assert_eq(readout.scent_radius, 0.0, "Her ring would give her away")
	assert_true(readout.heroine_steps.is_empty(), "So would her next steps")
	assert_false(readout.known_cells.has(sim.heroine.cell), "No cutaway opens over her")


func test_debug_mode_shows_her_through_the_fog() -> void:
	_he_looks_left("#.@.&.#")
	_read(true)
	assert_true(readout.is_shown(sim.heroine), "F2 is for tuning her AI")
	assert_gt(readout.heroine_sight_shape.size(), 2, "With her sight")


func test_his_tile_is_known_and_an_unseen_enemy_is_not() -> void:
	_he_looks_left("#&@..a#")
	assert_eq(readout.protagonist_cell, sim.protagonist.cell, "His tile")
	assert_true(readout.known_cells.has(sim.protagonist.cell), "Opens the cutaway")
	assert_false(readout.is_shown(enemy(&"a")), "Behind him in the dark")
	assert_false(readout.known_cells.has(enemy(&"a").cell), "So it opens no cutaway")


func test_a_knocked_out_enemy_he_sees_is_drawn_but_opens_no_cutaway() -> void:
	_he_looks_left("#a@&..#")
	enemy(&"a").incapacitate()
	_read()
	assert_true(readout.is_shown(enemy(&"a")), "Its pawn lies on the floor")
	assert_false(readout.known_cells.has(enemy(&"a").cell), "A cutaway is for someone who can still act")


func test_a_lit_enemy_shows_where_it_will_walk() -> void:
	scene([
		"######*##",
		"#.......#",
		"#@&.....#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#########",
	])
	# It walks up and down the column under the camera.
	sim.add_enemy(Enemy.new(&"walker", Vector2i(6, 2), Vector2.DOWN, [Vector2i(6, 2), Vector2i(6, 5)]))
	_read()
	assert_gt(readout.enemy_paths.size(), 0, "Its patrol route is drawn under the camera's light")
	assert_true(readout.intent_waypoints().has(Vector2i(6, 3)), "And the cutaway keeps it in view")


func test_her_way_back_to_him_is_previewed() -> void:
	scene([
		"############",
		"#.&....@...#",
		"#..........#",
		"############",
	], {"@": Vector2.LEFT})
	set_energy(sim.heroine, 60) # Two steps next tick
	_read()
	assert_eq(readout.heroine_steps.size(), 3, "Her cell and the two she will walk")
	assert_eq(readout.heroine_steps, sim.companion.get_preview_cells(sim.world), "The path her AI plans")


func test_an_enemy_fighting_her_has_no_sight() -> void:
	scene([
		"#########",
		"#.......#",
		"#.@.&a..#",
		"#.......#",
		"#########",
	], {"a": Vector2.LEFT})
	alert(enemy(&"a"), sim.heroine)
	sim.fights.start(enemy(&"a"))
	_read()
	assert_true(readout.is_shown(enemy(&"a")), "He sees it")
	assert_eq(readout.enemy_sights.size(), 0, "Busy with her, it shows no sight")
	assert_true(readout.watched_cells.is_empty(), "And watches no tile")


func test_an_enemy_holding_him_watches_all_around() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&.a@..#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT, "@": Vector2.LEFT})
	sim.pins.grab(enemy(&"a"), sim.protagonist)
	_read()
	assert_eq(readout.enemy_sights.size(), 1, "Its sight is drawn")
	assert_true(readout.watched_cells.has(Vector2i(3, 2)), "Behind it too")


func test_low_cover_beside_him_marks_that_side() -> void:
	scene(["#####", "#.L.#", "#.@&#", "#...#", "#####"])
	_read()
	assert_eq(readout.covered_sides, [Vector2i.UP] as Array[Vector2i], "Only the side with low cover")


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


func test_the_dash_target_is_marked_and_the_others_bracketed() -> void:
	_two_targets()
	sim.cycle_dash_target()
	_read()
	assert_eq(readout.dash_target, enemy(&"b"), "The one [Tab] picked")
	assert_eq(readout.dash_others, [enemy(&"a")] as Array[Enemy], "The rest [Tab] could pick")
	assert_eq(readout.dash_key, TacticalReadout.DashKey.BRIGHT, "[F] would act")


func test_the_dash_key_dims_during_the_cooldown_with_no_one_to_strike() -> void:
	_two_targets()
	assert_true(dash_strike(enemy(&"b")), "[F]")
	sim.damage_enemy(enemy(&"a"), 1000.0)
	sim.damage_enemy(enemy(&"b"), 1000.0)
	_read()
	assert_null(readout.dash_target, "Nobody left to strike")
	assert_eq(readout.dash_key, TacticalReadout.DashKey.DIM, "And the Dash is cooling down")
	assert_eq(readout.dash_cooldown_left, 1.0, "All of it still to run")


func test_the_dash_key_goes_dark_while_she_is_held() -> void:
	scene(["#######", "#.@&a.#", "#.....#", "#######"], {"a": Vector2.LEFT})
	alert(enemy(&"a"), sim.heroine)
	sim.pins.grab(enemy(&"a"), sim.heroine)
	_read()
	assert_eq(readout.dash_key, TacticalReadout.DashKey.DARK, "[F] does nothing")
	assert_null(readout.dash_target, "And marks no one")


func test_the_aim_shows_its_footprint_and_whether_it_can_land() -> void:
	_he_looks_left("#&@...#")
	readout = TacticalReadout.build(sim, false, Items.MOLOTOV, Vector2i(3, 1))
	assert_eq(readout.aim_cell, Vector2i(3, 1), "Its tile")
	assert_eq(readout.aim_area, Items.MOLOTOV.get_area(sim, Vector2i(3, 1)), "What it would cover")
	assert_false(readout.aim_valid, "Its fire would reach him")


func test_the_aim_marks_her_tile_only_while_she_is_shown() -> void:
	_he_looks_left("#&@...#")
	readout = TacticalReadout.build(sim, false, Items.MOLOTOV, Vector2i(1, 2))
	assert_eq(readout.aim_heroine_mark, Item.HeroineMark.SHIELDED, "She is in front of him")
	_he_looks_left("#.@.&.#")
	readout = TacticalReadout.build(sim, false, Items.MOLOTOV, Vector2i(4, 2))
	assert_eq(readout.aim_heroine_mark, Item.HeroineMark.NONE, "In the fog: the aim does not give her away")
