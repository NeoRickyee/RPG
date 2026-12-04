extends "res://tests/SimTest.gd"
## `Order`s: what the player does that takes no tick (`docs/design/heroine.md`, `combat.md` Room traps).


## She is caught in a room trap with him next to her.
func _her_in_a_trap() -> void:
	scene([
		"########",
		"#.&^@..#",
		"#......#",
		"########",
	])
	sim.command_move(Vector2i.RIGHT) # He walks off; she follows onto the trap
	assert_true(sim.pins.is_held_by_trap(sim.heroine), "The trap holds her")


func test_an_order_passes_no_tick() -> void:
	_side_by_side_by_cover()
	var start_tick: int = sim.tick_count
	assert_true(sim.command_toggle_heroine_mode(), "[Q]")
	assert_eq(sim.tick_count, start_tick, "No time passes")


func test_he_frees_her_from_a_trap_from_next_to_her() -> void:
	_her_in_a_trap()
	if not sim.protagonist.is_next_to(sim.heroine):
		put(sim.protagonist, sim.heroine.cell + Vector2i.RIGHT)
	var start_tick: int = sim.tick_count
	assert_true(sim.command_free_from_trap(), "He frees her")
	assert_false(sim.pins.is_held(sim.heroine), "The trap lets go")
	assert_eq(sim.tick_count, start_tick, "At once")


func test_he_cannot_free_her_from_a_distance() -> void:
	_her_in_a_trap()
	put(sim.protagonist, sim.heroine.cell + Vector2i(3, 1))
	assert_false(sim.command_free_from_trap(), "Not next to her")
	assert_true(sim.pins.is_held_by_trap(sim.heroine), "She is still caught")


func test_freeing_her_from_a_trap_leaves_an_enemys_hold() -> void:
	_her_in_a_trap()
	put(sim.protagonist, sim.heroine.cell + Vector2i.RIGHT)
	var a: Enemy = guard(&"z", sim.heroine.cell + Vector2i.DOWN, Vector2.UP)
	alert(a, sim.heroine)
	sim.pins.grab(a, sim.heroine)
	assert_true(sim.command_free_from_trap(), "He frees her from the trap")
	assert_true(sim.pins.is_holding_unit(a, sim.heroine), "The enemy still holds her")


## The pair side by side, close enough for her to see him.
func _side_by_side_by_cover() -> void:
	scene([
		"########",
		"#.&@...#",
		"#......#",
		"########",
	])
