extends "res://tests/SimTest.gd"
## `HeroineSenses` and her record of enemies (`KnownEnemy`): what she has seen or heard, and how she knows it
## (`docs/design/heroine.md`, What she knows; `stealth.md`, Noise).


## A chaser after him on the other side of a wall from her, out of her sight, close enough for her to hear its steps.
func _a_chaser_beyond_a_wall() -> Enemy:
	scene([
		"##########",
		"#..#.....#",
		"#.&#@.a..#",
		"#..#.....#",
		"##########",
	], {"&": Vector2.UP})
	var a: Enemy = enemy(&"a")
	alert(a, sim.protagonist)
	return a


func test_an_enemy_in_her_cone_is_in_her_record_with_its_kind() -> void:
	scene([
		"##########",
		"#&...a...#",
		"#.......@#",
		"##########",
	])
	var known: KnownEnemy = sim.heroine.known(enemy(&"a"))
	assert_not_null(known, "She sees it")
	assert_eq(known.type, enemy(&"a").type, "And knows its kind")
	assert_eq(known.last_cell, enemy(&"a").cell, "And where it stands")


func test_an_enemy_behind_her_is_not_in_her_record() -> void:
	scene([
		"##########",
		"#a..&....#",
		"#.......@#",
		"##########",
	])
	assert_null(sim.heroine.known(enemy(&"a")), "Her cone looks the other way")


func test_she_hears_a_chase_step_as_a_tile_with_no_kind() -> void:
	var a: Enemy = _a_chaser_beyond_a_wall()
	hold_her_still()
	sim.command_wait()
	var known: KnownEnemy = sim.heroine.known(a)
	assert_not_null(known, "She heard it")
	assert_true(known.is_heard_only(), "A tile and nothing more")
	assert_eq(known.last_cell, a.cell, "The tile of its step")


func test_no_enemy_hears_a_chase_step() -> void:
	var a: Enemy = _a_chaser_beyond_a_wall()
	var b: Enemy = guard(&"b", Vector2i(6, 1), Vector2.UP) # Beyond her scent
	hold_her_still()
	sim.command_wait()
	assert_ne(a.cell, Vector2i(6, 2), "The chaser stepped")
	assert_eq(b.state, Enemy.State.PATROL, "Its ally next to the step does not investigate it")


func test_a_heard_enemy_becomes_a_seen_one_in_her_cone() -> void:
	var a: Enemy = _a_chaser_beyond_a_wall()
	hold_her_still()
	sim.command_wait()
	put(a, Vector2i(2, 1))
	sim.heroine.look(sim.world)
	var known: KnownEnemy = sim.heroine.known(a)
	assert_false(known.is_heard_only(), "Now she knows its kind")
	assert_true(known.in_sight, "She sees it")


func test_an_enemy_she_strikes_down_leaves_her_record() -> void:
	scene([
		"########*###",
		"#..........#",
		"#..........#",
		"#..@&...a..#",
		"#..........#",
		"############",
	], {"a": Vector2.DOWN})
	var a: Enemy = enemy(&"a")
	assert_not_null(sim.heroine.known(a), "She sees it")
	sim.command_dash()
	assert_false(a.is_active(), "The Dash-Strike drops it")
	assert_null(sim.heroine.known(a), "She knows it is down")


## A guard in her cone, and her holding still to watch it.
func _a_guard_she_watches() -> Enemy:
	scene([
		"##########",
		"#&.......#",
		"#....a...#",
		"#.......@#",
		"##########",
	], {"a": Vector2.DOWN})
	hold_her_still()
	return enemy(&"a")


func test_a_guard_she_sees_on_its_tile_through_the_enemies_turn_is_standing_still() -> void:
	var a: Enemy = _a_guard_she_watches()
	assert_false(sim.heroine.known(a).still, "One look is not enough")
	sim.command_wait()
	assert_true(sim.heroine.known(a).still, "On the same tile after the enemies' turn, it is")


func test_a_patrol_she_sees_walking_is_not_standing_still() -> void:
	var a: Enemy = _a_guard_she_watches()
	a.patrol_waypoints = [Vector2i(5, 2), Vector2i(7, 2)] as Array[Vector2i]
	sim.command_wait()
	assert_ne(a.cell, Vector2i(5, 2), "It walked")
	assert_false(sim.heroine.known(a).still, "It moved between her looks")


func test_she_forgets_a_moving_enemys_cone_after_cone_memory_ticks() -> void:
	var a: Enemy = _a_guard_she_watches()
	var known: KnownEnemy = sim.heroine.known(a)
	known.in_sight = false
	known.still = false
	var memory: int = gs.balance.cone_memory_ticks
	assert_not_null(known.cone_on(known.seen_tick + memory, memory), "She still goes by it")
	assert_null(known.cone_on(known.seen_tick + memory + 1, memory), "Then it is gone")


func test_she_keeps_a_still_guards_cone_however_long_ago() -> void:
	var a: Enemy = _a_guard_she_watches()
	var known: KnownEnemy = sim.heroine.known(a)
	known.in_sight = false
	known.still = true
	assert_not_null(known.cone_on(known.seen_tick + 100, gs.balance.cone_memory_ticks), "Until she sees its tile empty")
