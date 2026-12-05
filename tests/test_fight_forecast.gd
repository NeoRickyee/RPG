extends "res://tests/SimTest.gd"
## `FightForecast`: a fight rolled forward from a tile and a facing over the enemies she knows
## (`docs/design/heroine.md`, In a fight).


## The room drawn, every enemy in it after her, and she knows of each: seen in her cone, or heard behind her.
func _her_in(rows: Array[String], types: Dictionary = {}) -> void:
	scene(rows, {}, types)
	for e in sim.enemies:
		alert(e, sim.heroine)
	sim.heroine.look(sim.world)
	for e in sim.enemies:
		if sim.heroine.known(e) == null:
			sim.heroine.senses.hear(sim.heroine, sim.world, e.cell, e)


func test_with_nobody_after_her_every_enemy_is_down_at_once() -> void:
	_her_in([
		"##########",
		"#...&....#",
		"#.......@#",
		"##########",
	])
	var forecast := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(forecast.result, FightForecast.Result.ALL_DOWN, "Nothing to fight")
	assert_eq(forecast.ticks, 0, "Over before it starts")


func test_one_enemy_in_front_of_her_goes_down() -> void:
	_her_in([
		"##########",
		"#...&a...#",
		"#.......@#",
		"##########",
	])
	var forecast := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(forecast.result, FightForecast.Result.ALL_DOWN, "She wins it")
	assert_lt(forecast.mana_left, body.mana_current, "At a cost")


func test_an_enemy_on_her_back_tile_ends_it_badly() -> void:
	_her_in([
		"##########",
		"#..a&b...#",
		"#.......@#",
		"##########",
	])
	var forecast := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(forecast.result, FightForecast.Result.BACK, "The one behind her pins her")


func test_a_strong_enemy_drains_her_below_her_reserve() -> void:
	_her_in([
		"##########",
		"#...&a...#",
		"#.......@#",
		"##########",
	], {"a": type_with_hp(500.0)})
	var forecast := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(forecast.result, FightForecast.Result.RESERVE, "She cannot get through its HP")
	assert_lt(forecast.mana_left, balance.judgement.fight_mana_reserve, "Her mana falls below the reserve")


func test_a_far_enemy_joins_on_the_tick_it_can_arrive() -> void:
	_her_in([
		"############",
		"#...&a....b#",
		"#.........@#",
		"############",
	])
	var near := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(near.opponents.size(), 2, "Both are after her")
	assert_gt(near.ticks, 0, "The second one takes ticks to get there")


func test_an_enemy_she_has_only_heard_is_taken_to_be_stronger() -> void:
	_her_in([
		"##########",
		"#...&a...#",
		"#.......@#",
		"##########",
	])
	var seen := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	var known: KnownEnemy = sim.heroine.known(enemy(&"a"))
	known.type = null # As if she had only heard it
	var heard := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_true(seen.is_better_than(heard), "The cautious numbers end worse")


func test_an_enemy_she_does_not_know_of_is_not_counted() -> void:
	_her_in([
		"##########",
		"#.b.&a...#",
		"#.......@#",
		"##########",
	])
	sim.heroine.forget(enemy(&"b"))
	var forecast := FightForecast.new(sim.world, sim.heroine.cell, sim.heroine.facing)
	assert_eq(forecast.opponents.size(), 1, "Only the one in her record")
