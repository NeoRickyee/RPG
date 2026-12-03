extends "res://tests/SimTest.gd"
## `EnemyMoves` and `DistanceMap`: the enemies' steps of a tick, resolved together so the order of the enemy list
## changes nothing (`docs/design/stealth.md`, Time and Tracking).


func test_a_distance_map_counts_steps_around_walls_to_the_nearest_goal() -> void:
	use_open_room()
	var walls: Dictionary[Vector2i, bool] = {Vector2i(5, 4): true}
	var steps := DistanceMap.new(map, [Vector2i(5, 3)] as Array[Vector2i], walls)
	assert_eq(steps.steps_from(Vector2i(5, 3)), 0, "The goal is no step away")
	assert_eq(steps.steps_from(Vector2i(5, 5)), 4, "Below the wall it walks around it")
	assert_eq(steps.steps_from(Vector2i(5, 4)), DistanceMap.UNREACHABLE, "A wall is never reached")


func test_the_rear_of_a_line_in_a_corridor_keeps_its_step() -> void:
	scene([
		"############",
		"#ab.......&#",
		"#@##########",
		"############",
	])
	hold_her_still()
	var rear: Enemy = chaser(&"a")
	var front: Enemy = chaser(&"b")
	assert_eq(sim.enemies[0], rear, "The rear one comes first in the list")
	sim.command_wait()
	assert_gt(front.cell.x, 2, "The front one steps")
	assert_gt(rear.cell.x, 1, "And the one behind it steps into the tile it left, on the same tick")


func test_chasers_surround_her_instead_of_queueing() -> void:
	scene([
		"###########",
		"#.........#",
		"#.........#",
		"#...&...ab#",
		"#.........#",
		"#@........#",
		"###########",
	])
	hold_her_still()
	var a: Enemy = chaser(&"a")
	var b: Enemy = chaser(&"b")
	tick_until(func() -> bool: return a.is_next_to(sim.heroine) and b.is_next_to(sim.heroine), 8)
	assert_true(a.is_next_to(sim.heroine) and b.is_next_to(sim.heroine), "Both reach her")
	assert_ne(a.cell, b.cell, "On two of the tiles next to her")


## Where every enemy stands after `ticks` ticks of three chasers closing in, with the enemy list reversed or not.
## Each run starts with her body fresh, as her choices read her mana.
func _cells_after_a_chase(reversed: bool, ticks: int) -> Array[Vector2i]:
	body.reset()
	scene([
		"###########",
		"#a.......b#",
		"#.........#",
		"#....&....#",
		"#.........#",
		"#@...c....#",
		"###########",
	])
	hold_her_still()
	for id: StringName in [&"a", &"b", &"c"]:
		chaser(id)
	if reversed:
		sim.enemies.reverse()
	for _i in range(ticks):
		sim.command_wait()
	var cells: Array[Vector2i] = []
	for id: StringName in [&"a", &"b", &"c"]:
		cells.append(enemy(id).cell)
	return cells


func test_the_order_of_the_enemy_list_changes_nothing() -> void:
	var in_order: Array[Vector2i] = _cells_after_a_chase(false, 3)
	var reversed: Array[Vector2i] = _cells_after_a_chase(true, 3)
	assert_eq(reversed, in_order, "Every enemy ends on the same tile either way")


func test_two_patrols_meeting_head_on_in_a_corridor_are_never_stuck_for_good() -> void:
	scene([
		"###########",
		"#a.......b#",
		"###########",
		"###########",
		"###########",
		"###########",
		"#@&.......#",
		"###########",
	]) # The pair is out of reach of her scent
	var a: Enemy = enemy(&"a")
	var b: Enemy = enemy(&"b")
	a.patrol_waypoints = [Vector2i(1, 1), Vector2i(9, 1)] as Array[Vector2i]
	b.patrol_waypoints = [Vector2i(9, 1), Vector2i(1, 1)] as Array[Vector2i]
	var met: bool = false
	var stuck: int = 0
	var longest_stuck: int = 0
	for _i in range(20):
		var before: Array[Vector2i] = [a.cell, b.cell]
		sim.command_wait()
		met = met or a.is_next_to(b)
		stuck = stuck + 1 if [a.cell, b.cell] == before else 0
		longest_stuck = maxi(longest_stuck, stuck)
	assert_true(met, "They meet in the corridor")
	assert_lte(longest_stuck, gs.balance.patrol_blocked_ticks, "Blocked that long, one turns back and both walk on")


func test_the_chase_preview_is_where_the_tick_takes_it() -> void:
	scene([
		"############",
		"#&.........#",
		"#..........#",
		"#.........a#",
		"#@.........#",
		"############",
	])
	hold_her_still()
	var a: Enemy = chaser(&"a")
	var start: Vector2i = a.cell
	var preview: Array[Vector2i] = sim.world.cells_reached_next_tick(a)
	assert_eq(a.cell, start, "Asking moves nobody")
	assert_eq(preview[0], start, "The preview starts where it stands")
	assert_gt(preview.size(), 1, "And goes somewhere")
	sim.command_wait()
	assert_eq(a.cell, preview[preview.size() - 1], "The tick ends where the preview said")
