extends "res://tests/SimTest.gd"
## `TurnAction`: turning in place (`docs/design/stealth.md`, Turning). His turn is a key press, one tick; an AI
## unit's is free, once a tick.


func test_a_turn_faces_him_the_new_way_and_passes_one_tick() -> void:
	var stood_on: Vector2i = sim.protagonist.cell
	var tick: int = sim.tick_count
	assert_true(sim.perform(TurnAction.new(Vector2.UP)), "He turns")
	assert_eq(sim.protagonist.facing, Vector2.UP, "He looks up")
	assert_eq(sim.protagonist.cell, stood_on, "Without moving")
	assert_eq(sim.tick_count, tick + 1, "It took one tick")


func test_a_turn_to_where_he_already_looks_costs_no_time() -> void:
	var tick: int = sim.tick_count
	assert_false(sim.perform(TurnAction.new(sim.protagonist.facing)), "Refused")
	assert_eq(sim.tick_count, tick, "No tick passed")


func test_held_he_cannot_turn() -> void:
	scene([
		"######",
		"#.a@.#",
		"######",
		"#&####",
		"######",
	], {"a": Vector2.RIGHT})
	var holder: PatrolEnemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.detection.check_contact(holder)
	assert_true(sim.pins.is_held(sim.protagonist), "It holds him")
	assert_false(sim.perform(TurnAction.new(Vector2.LEFT)), "No turn while he is held")


func test_a_chaser_next_to_him_but_looking_away_turns_to_him_as_its_turn() -> void:
	scene([
		"######",
		"#.a@.#",
		"######",
		"#&####",
		"######",
	], {"a": Vector2.LEFT})
	var turning: PatrolEnemy = enemy(&"a")
	alert(turning, sim.protagonist)
	var stood_on: Vector2i = turning.cell
	sim.command_wait()
	assert_eq(turning.facing, Vector2.RIGHT, "It turned to him")
	assert_eq(turning.cell, stood_on, "In place")
	assert_true(sim.pins.is_held(sim.protagonist), "And grabbed him on the same tick")


func test_an_enemy_turns_in_place_at_most_once_a_tick() -> void:
	scene([
		"######",
		"#.a.##",
		"######",
		"#&#@.#",
		"######",
	], {"a": Vector2.LEFT})
	var turning: PatrolEnemy = enemy(&"a")
	assert_true(TurnAction.new(Vector2.RIGHT).can_apply(sim, turning), "A first turn")
	TurnAction.new(Vector2.RIGHT).apply(sim, turning)
	assert_false(TurnAction.new(Vector2.UP).can_apply(sim, turning), "No second turn on the same tick")
	sim.command_wait()
	assert_true(TurnAction.new(Vector2.UP).can_apply(sim, turning), "On the next tick it may turn again")
