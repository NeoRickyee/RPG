extends GutTest
## `Sight`: vision shapes, the quarter-tile rule, low cover, and the line a throw needs
## (`docs/design/stealth.md`).

const CONE_DEG: float = 145.0
## A quarter of a tile (`vision_tile_min_coverage`).
const COVERAGE: float = 0.25


## A horizontal band from row 1 down to `bottom_y`, as a stand-in for a vision shape.
func _band(bottom_y: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(1, 1), Vector2(10, 1), Vector2(10, bottom_y), Vector2(1, bottom_y)])


func _sees(m: SimGridMap, eye: Vector2i, facing: Vector2, target: Vector2i, range_tiles: float) -> bool:
	return Sight.sees(m, Viewer.new(eye, facing, range_tiles, CONE_DEG), target, COVERAGE)


## A crate at (4,2) with open floor all around it.
func _a_crate() -> SimGridMap:
	return SimGridMap.from_rows([
		"########",
		"#......#",
		"#...L..#",
		"#......#",
		"########",
	])


func test_a_tile_counts_as_seen_once_a_quarter_of_it_is_covered() -> void:
	var m := SimGridMap.new()
	assert_almost_eq(Sight.cell_coverage(_band(7.5), Vector2i(3, 7)), 0.5, 0.01, "The band covers half of tile (3,7)")
	assert_true(Sight.covered_cells(m, _band(7.3), COVERAGE).has(Vector2i(3, 7)), "30% covered counts")
	assert_false(Sight.covered_cells(m, _band(7.2), COVERAGE).has(Vector2i(3, 7)), "20% does not")


func test_the_coverage_threshold_is_an_argument() -> void:
	var m := SimGridMap.new()
	assert_false(Sight.covered_cells(m, _band(7.5), 0.6).has(Vector2i(3, 7)), "Half a tile is not enough at 0.6")


func test_a_pillar_hides_the_tile_behind_it_and_nothing_beside_its_shadow() -> void:
	var m := SimGridMap.new()
	m.set_tile_type(Vector2i(5, 7), SimGridMap.TileType.PILLAR)
	assert_false(_sees(m, Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 7), 6.0), "Straight behind the pillar")
	assert_true(_sees(m, Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 5), 6.0), "Past the edge of its shadow")


func test_a_tile_on_the_edge_of_a_cone_counts_when_enough_of_it_is_inside() -> void:
	var m := SimGridMap.new()
	var edge_cell := Vector2i(4, 5) # Its centre is exactly on the 45-degree edge of a 90-degree cone from (2,3)
	var cone: PackedVector2Array = Sight.polygon(m, m.cell_center(Vector2i(2, 3)), Vector2.RIGHT, 6.0, 90.0)
	assert_almost_eq(Sight.cell_coverage(cone, edge_cell), 0.5, 0.03, "Half of it is inside")
	assert_true(Sight.sees(m, Viewer.new(Vector2i(2, 3), Vector2.RIGHT, 6.0, 90.0), edge_cell, COVERAGE), "So it is seen")


func test_nothing_is_seen_beyond_the_range_or_behind_the_viewer() -> void:
	var m := SimGridMap.new()
	assert_true(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(6, 7), 5.0), "Four tiles ahead, range five")
	assert_false(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(3, 7), 5.0), "Seven tiles ahead")
	assert_false(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(13, 7), 5.0), "Behind its back")


func test_everyone_sees_over_low_cover() -> void:
	assert_true(_sees(_a_crate(), Vector2i(6, 2), Vector2.LEFT, Vector2i(3, 2), 5.0), "The tile behind the crate is inside the cone")


func test_low_cover_hides_whoever_stands_against_it_from_the_far_side() -> void:
	var m: SimGridMap = _a_crate()
	assert_true(Sight.is_hidden_behind_low_cover(m, Vector2i(6, 2), Vector2i(3, 2)), "Straight across the crate")
	assert_true(Sight.is_hidden_behind_low_cover(m, Vector2i(6, 1), Vector2i(3, 2)), "Across it at a shallow angle")


func test_low_cover_hides_nobody_from_the_side_or_from_behind() -> void:
	var m: SimGridMap = _a_crate()
	assert_false(Sight.is_hidden_behind_low_cover(m, Vector2i(3, 1), Vector2i(3, 2)), "From the side")
	assert_false(Sight.is_hidden_behind_low_cover(m, Vector2i(1, 2), Vector2i(3, 2)), "From behind")


func test_low_cover_hides_nobody_who_does_not_stand_against_it() -> void:
	assert_false(Sight.is_hidden_behind_low_cover(_a_crate(), Vector2i(6, 2), Vector2i(2, 2)), "One tile back from the crate")


func test_seen_along_an_exact_diagonal_both_sides_at_that_corner_must_be_covered() -> void:
	var one_side := SimGridMap.from_rows([
		"######",
		"#....#",
		"#.L..#",
		"#....#",
		"#....#",
		"######",
	])
	var both_sides := SimGridMap.from_rows([
		"######",
		"#....#",
		"#.L..#",
		"#L...#",
		"#....#",
		"######",
	])
	var hider := Vector2i(2, 3)
	var viewer := hider + Vector2i(-1, -1)
	assert_false(Sight.is_hidden_behind_low_cover(one_side, viewer, hider), "Cover above him only: the corner is open")
	assert_true(Sight.is_hidden_behind_low_cover(both_sides, viewer, hider), "Cover above and to his left closes the corner")


func test_a_throw_line_and_a_vision_cone_agree_on_every_cell() -> void:
	var m := SimGridMap.from_rows([
		"#########",
		"#.......#",
		"#..P....#",
		"#....L..#",
		"#.......#",
		"#########",
	])
	var eye := Vector2i(1, 1)
	for cell in m.get_all_cells():
		if not m.is_walkable(cell):
			continue
		assert_eq(
			Sight.has_line_of_sight(m, eye, cell, COVERAGE),
			Sight.sees(m, Viewer.new(eye, Vector2.ZERO, 20.0, 360.0), cell, COVERAGE),
			"Cell %s" % cell
		)


func test_a_throw_line_is_blocked_like_sight() -> void:
	var m := SimGridMap.from_rows([
		"#########",
		"#.......#",
		"#..P....#",
		"#....L..#",
		"#.......#",
		"#########",
	])
	assert_false(Sight.has_line_of_sight(m, Vector2i(1, 1), Vector2i(5, 3), COVERAGE), "The pillar hides the tile behind it")
	assert_true(Sight.has_line_of_sight(m, Vector2i(3, 3), Vector2i(7, 3), COVERAGE), "A throw goes over low cover")


func test_there_is_no_line_through_the_corner_where_two_blockers_touch() -> void:
	var m := SimGridMap.from_rows([
		"######",
		"#....#",
		"#..P.#",
		"#.P..#",
		"#....#",
		"######",
	])
	assert_false(Sight.has_line_of_sight(m, Vector2i(1, 1), Vector2i(4, 4), COVERAGE), "Two pillars meeting at a corner leave no gap")
	assert_false(_sees(m, Vector2i(1, 1), Vector2(1, 1).normalized(), Vector2i(4, 4), 8.0), "And no enemy sees through it either")
