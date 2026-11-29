extends "res://tests/SimTest.gd"
## `PlayerSight`: fog of war, what the player sees and what he has sensed without seeing.


## He looks left, away from everything drawn to his right.
func _he_looks_away(rows: Array[String]) -> void:
	scene(rows, {"@": Vector2.LEFT})


func test_an_enemy_in_the_dark_outside_his_sight_is_hidden() -> void:
	_he_looks_away([
		"###########",
		"#&@.......#",
		"#.........#",
		"#........a#",
		"###########",
	])
	assert_false(sim.player_sight.sees(enemy(&"a")), "No light, not in his cone")


func test_an_enemy_in_camera_light_is_shown_wherever_he_looks() -> void:
	_he_looks_away([
		"#########*#",
		"#&@.......#",
		"#........a#",
		"#.........#",
		"###########",
	])
	assert_true(sim.player_sight.sees(enemy(&"a")), "The wall camera lights it")


func test_he_senses_what_is_right_behind_him() -> void:
	_he_looks_away([
		"#######",
		"#..a..#",
		"#&@..b#",
		"#.....#",
		"#######",
	])
	assert_true(sim.player_sight.sees(enemy(&"a")), "Diagonally behind him is inside his halo")
	assert_false(sim.player_sight.sees(enemy(&"b")), "Three tiles behind him is not")


func test_her_sight_reveals_nothing_to_the_player() -> void:
	_he_looks_away([
		"##########",
		"#.@......#",
		"#........#",
		"#........#",
		"#....&.a.#",
		"##########",
	])
	assert_false(sim.player_sight.sees(enemy(&"a")), "Two tiles in front of her, still hidden")


func test_an_enemy_holding_her_in_the_dark_is_hidden() -> void:
	_he_looks_away([
		"##########",
		"#.@......#",
		"#........#",
		"#........#",
		"#.....&a.#",
		"##########",
	])
	sim.pins.grab(enemy(&"a"), sim.heroine)
	assert_false(sim.player_sight.sees(enemy(&"a")), "A hold does not show through the fog")
	assert_false(sim.player_sight.sees(sim.heroine), "Nor does she")


func test_a_unit_is_seen_when_any_of_its_tiles_is() -> void:
	scene([
		"#########",
		"#.......#",
		"#..@....#",
		"#.......#",
		"#&......#",
		"#########",
	], {"@": Vector2.UP})
	var wide := WideEnemy.new(&"wide", Vector2i(1, 3), Vector2.LEFT, [Vector2i(1, 3)])
	sim.add_enemy(wide)
	assert_true(sim.player_sight.sees(wide), "Its anchor is out of sight, its other tile is in his halo")
	put(wide, Vector2i(5, 4))
	assert_false(sim.player_sight.sees(wide), "Neither tile is in sight")


func test_a_scent_ping_marks_an_enemy_in_the_fog_for_two_ticks() -> void:
	_he_looks_away([
		"##########",
		"#&@......#",
		"#........#",
		"#.......a#",
		"##########",
	])
	hold_her_still()
	sim.log.add(CombatEvents.ScentPicked.new(enemy(&"a")))
	assert_true(sim.player_sight.is_detected(enemy(&"a")), "The ping marks it")
	sim.command_wait()
	assert_true(sim.player_sight.has_ping_at(Vector2i(8, 3)), "Still there after one tick")
	sim.command_wait()
	assert_false(sim.player_sight.has_ping_at(Vector2i(8, 3)), "Gone after two")
