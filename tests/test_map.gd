extends GutTest
## `SimGridMap`: tiles, paths, searches, the straight run a Dash needs and wall-camera light, on small maps drawn
## as text. What is seen from where is in `test_sight.gd`.


func _cells(cells: Array[Vector2i]) -> Dictionary[Vector2i, bool]:
	var result: Dictionary[Vector2i, bool] = {}
	for cell in cells:
		result[cell] = true
	return result


func test_a_path_to_a_cell_that_cannot_be_reached_is_empty_or_stops_at_the_closest_cell() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#..#..#",
		"#..#..#",
		"#######",
	])
	assert_eq(m.get_grid_path(Vector2i(1, 1), Vector2i(5, 1), {}, {}, 1.0, false), [] as Array[Vector2i], "No way through the wall")
	var partial: Array[Vector2i] = m.get_grid_path(Vector2i(1, 1), Vector2i(5, 1))
	assert_eq(partial[partial.size() - 1], Vector2i(2, 1), "A partial path ends at the closest cell")


func test_a_path_goes_around_solid_cells_and_prefers_not_to_enter_avoided_ones() -> void:
	var m := SimGridMap.from_rows([
		"#####",
		"#...#",
		"#...#",
		"#####",
	])
	var straight: Array[Vector2i] = m.get_grid_path(Vector2i(1, 1), Vector2i(3, 1))
	assert_eq(straight, [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)] as Array[Vector2i], "The direct way")
	for cells: Dictionary[Vector2i, bool] in [_cells([Vector2i(2, 1)]), {} as Dictionary[Vector2i, bool]]:
		var solid: Dictionary[Vector2i, bool] = cells
		var avoid: Dictionary[Vector2i, bool] = _cells([Vector2i(2, 1)]) if cells.is_empty() else ({} as Dictionary[Vector2i, bool])
		var around: Array[Vector2i] = m.get_grid_path(Vector2i(1, 1), Vector2i(3, 1), solid, avoid, 12.0, false)
		assert_eq(around.size(), 5, "Around the cell, by the lower row")
		assert_false(around.has(Vector2i(2, 1)), "The cell is not entered")
	assert_eq(m.get_grid_path(Vector2i(1, 1), Vector2i(3, 1)), straight, "Nothing stays blocked after a search")


func test_the_nearest_goal_is_found_by_steps_not_by_distance() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#.#...#",
		"#.#.#.#",
		"#...#.#",
		"#######",
	])
	var goals: Dictionary[Vector2i, bool] = _cells([Vector2i(5, 3), Vector2i(1, 1)])
	var path: Array[Vector2i] = m.find_path_to_nearest(Vector2i(3, 1), goals)
	assert_eq(path[path.size() - 1], Vector2i(5, 3), "Four steps away beats two tiles away behind a wall")
	assert_eq(path.size(), 5, "The path has both ends")
	assert_eq(m.find_path_to_nearest(Vector2i(1, 1), goals), [Vector2i(1, 1)] as Array[Vector2i], "Standing on a goal")
	var blocked: Dictionary[Vector2i, bool] = _cells([Vector2i(4, 1), Vector2i(3, 2)])
	assert_eq(m.find_path_to_nearest(Vector2i(3, 1), goals, blocked), [] as Array[Vector2i], "No goal can be reached")


func test_the_way_out_of_an_area_is_the_shortest_one_that_is_open() -> void:
	var m := SimGridMap.from_rows([
		"########",
		"########",
		"#......#",
		"########",
	])
	var fire: Dictionary[Vector2i, bool] = _cells([Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)])
	assert_eq(
		m.find_path_out_of(Vector2i(3, 2), fire), [Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2)] as Array[Vector2i],
		"Out by the open end"
	)
	assert_eq(m.find_path_out_of(Vector2i(3, 2), fire, _cells([Vector2i(4, 2)])), [] as Array[Vector2i], "Someone stands in the way: trapped")


func test_camera_light_follows_the_tiles() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#.....#",
		"#.....#",
		"#.....#",
		"#######",
	])
	var cam: WallCamera = m.add_wall_camera(Vector2i(3, 0), 6.0)
	assert_eq(cam.playable_cell, Vector2i(3, 1), "It hangs over the floor below its wall")
	assert_true(m.is_cell_camera_lit(Vector2i(3, 3)), "The floor below is lit")
	m.set_tile_type(Vector2i(3, 2), SimGridMap.TileType.PILLAR)
	assert_false(m.is_cell_camera_lit(Vector2i(3, 3)), "A pillar placed afterwards throws its shadow")
	assert_true(m.is_cell_camera_lit(Vector2i(3, 1)), "The cell under the camera stays lit")


func test_a_clear_run_is_a_straight_line_no_wall_or_prop_stands_in() -> void:
	var m := SimGridMap.from_rows([
		"#########",
		"#.......#",
		"#..P.L..#",
		"#.......#",
		"#..PP...#",
		"#...P...#",
		"#########",
	])
	assert_true(m.has_clear_run(Vector2i(1, 1), Vector2i(7, 1)), "Open floor")
	assert_true(m.has_clear_run(Vector2i(6, 1), Vector2i(7, 3)), "A slanted line over open floor")
	assert_false(m.has_clear_run(Vector2i(1, 2), Vector2i(4, 2)), "A tall prop is in the way")
	assert_false(m.has_clear_run(Vector2i(4, 2), Vector2i(7, 2)), "So is a low one")
	assert_false(m.has_clear_run(Vector2i(1, 1), Vector2i(1, 0)), "Not into a wall")
	assert_true(m.has_clear_run(Vector2i(4, 3), Vector2i(5, 4)), "Past the corner of one prop")
	assert_false(m.has_clear_run(Vector2i(2, 3), Vector2i(4, 5)), "Not through the tile a prop stands on")
	assert_false(m.has_clear_run(Vector2i(5, 4), Vector2i(3, 6)), "Out of the room is blocked")


## A room whose floor tiles (1, 1) and (2, 2) meet at one corner, with `upper` on (2, 1) and `lower` on (1, 2): the
## two tiles beside that corner.
func _corner_between(upper: String, lower: String) -> SimGridMap:
	return SimGridMap.from_rows([
		"#####",
		"#." + upper + ".#",
		"#" + lower + "..#",
		"#####",
	])


func test_two_blocking_tiles_that_touch_at_a_corner_close_a_line_through_it() -> void:
	var pairs: Array[Array] = [
		["L", "L", "two low covers"],
		["P", "P", "two pillars"],
		["P", "L", "a pillar and a low cover"],
		["#", "L", "a wall and a low cover"],
		["#", "P", "a wall and a pillar"],
	]
	for pair: Array in pairs:
		var m: SimGridMap = _corner_between(pair[0], pair[1])
		assert_false(m.has_clear_run(Vector2i(1, 1), Vector2i(2, 2)), "Not between %s" % pair[2])
		assert_false(m.has_clear_run(Vector2i(2, 2), Vector2i(1, 1)), "Not between %s, the other way" % pair[2])
		var swapped: SimGridMap = _corner_between(pair[1], pair[0])
		assert_false(swapped.has_clear_run(Vector2i(1, 1), Vector2i(2, 2)), "Not between %s, swapped sides" % pair[2])


func test_one_blocking_tile_at_a_corner_leaves_a_line_through_it_open() -> void:
	for blocker: String in ["L", "P", "#"]:
		assert_true(_corner_between(blocker, ".").has_clear_run(Vector2i(1, 1), Vector2i(2, 2)), "Past one '%s' above" % blocker)
		assert_true(_corner_between(".", blocker).has_clear_run(Vector2i(1, 1), Vector2i(2, 2)), "Past one '%s' beside" % blocker)


func test_a_map_is_read_from_rows_of_text() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#..P..#",
		"#.L-.~#",
		"#..|..#",
		"#######",
	])
	assert_eq(Vector2i(m.width, m.height), Vector2i(7, 5), "Its size comes from the rows")
	assert_eq(m.get_tile_type(Vector2i(0, 0)), SimGridMap.TileType.WALL, "# is a wall")
	assert_true(m.is_walkable(Vector2i(1, 1)), ". is floor")
	assert_eq(m.get_tile_type(Vector2i(3, 1)), SimGridMap.TileType.PILLAR, "P is a pillar")
	assert_false(m.is_walkable(Vector2i(2, 2)), "L is low cover: it blocks movement")
	assert_eq(m.get_tile_type(Vector2i(5, 2)), SimGridMap.TileType.CONTAMINATED_WATER, "~ is contaminated water")
	assert_true(m.is_walkable(Vector2i(5, 2)), "Water can be walked through")


func test_a_chair_row_is_entered_only_along_its_axis() -> void:
	var m := SimGridMap.from_rows([
		"#######",
		"#.....#",
		"#..-..#",
		"#..|..#",
		"#.....#",
		"#######",
	])
	assert_true(m.can_move_between(Vector2i(4, 2), Vector2i(3, 2)), "- is entered sideways")
	assert_false(m.can_move_between(Vector2i(3, 1), Vector2i(3, 2)), "- is not entered from above")
	assert_true(m.can_move_between(Vector2i(3, 4), Vector2i(3, 3)), "| is entered from below")
	assert_false(m.can_move_between(Vector2i(2, 3), Vector2i(3, 3)), "| is not entered sideways")
	assert_false(m.can_move_between(Vector2i(3, 2), Vector2i(3, 3)), "- and | do not connect across their axes")


func test_a_path_takes_only_cardinal_steps_around_a_pillar() -> void:
	var m: SimGridMap = SandboxRoomFixture.build_map(7.0)
	var path: Array[Vector2i] = m.get_grid_path(Vector2i(2, 4), Vector2i(7, 4), {}, {}, 1.0, false)
	assert_gt(path.size(), 6, "Longer than the straight line the pillar at (5,4) blocks")
	for i in range(path.size() - 1):
		assert_eq(m.manhattan_distance(path[i], path[i + 1]), 1, "One cardinal tile per step")
		assert_true(m.is_walkable(path[i + 1]), "Onto floor")
