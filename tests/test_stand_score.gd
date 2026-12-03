extends "res://tests/SimTest.gd"
## `StandScore`: how good a tile and a facing are for her to stand on (`docs/design/heroine.md`, In a fight).


func test_a_wall_at_her_back_scores_better_than_open_floor() -> void:
	scene([
		"###########",
		"#.........#",
		"#.........#",
		"#....&....#",
		"#.........#",
		"#.a......@#",
		"###########",
	])
	var a: Enemy = enemy(&"a")
	alert(a, sim.heroine)
	sim.heroine.senses.hear(sim.heroine, sim.world, a.cell, a) # Behind her: heard, not seen
	var maps: Dictionary = {}
	var open := StandScore.new(sim.world, Vector2i(5, 3), Vector2.DOWN, maps)
	var walled := StandScore.new(sim.world, Vector2i(5, 1), Vector2.DOWN, maps)
	assert_true(open.forecast.back_reachable, "On open floor it can walk round to her back")
	assert_false(walled.forecast.back_reachable, "Against the wall it cannot")
	assert_gt(walled.value, open.value, "So the wall scores better")


func test_facing_the_enemy_she_fights_scores_better() -> void:
	scene([
		"##########",
		"#........#",
		"#...&a...#",
		"#........#",
		"#.......@#",
		"##########",
	])
	sim.fights.start(enemy(&"a"))
	sim.heroine.look(sim.world)
	var facing_it := StandScore.new(sim.world, sim.heroine.cell, Vector2.RIGHT)
	var side_on := StandScore.new(sim.world, sim.heroine.cell, Vector2.DOWN)
	assert_gt(facing_it.value, side_on.value, "Its hits cost her less from her front tile")
