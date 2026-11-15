extends GutTest
## `Sight`: vision shapes, the quarter-tile rule, cover and crouching, and the line a throw needs
## (`docs/design/stealth.md`).

const CONE_DEG: float = 145.0


## A horizontal band from row 1 down to `bottom_y`, as a stand-in for a vision shape.
func _band(bottom_y: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(1, 1), Vector2(10, 1), Vector2(10, bottom_y), Vector2(1, bottom_y)])


func _sees(m: SimGridMap, eye: Vector2i, facing: Vector2, target: Vector2i, range_tiles: float, target_crouches := false) -> bool:
	return Sight.is_cell_in_cone(m, eye, facing, target, range_tiles, CONE_DEG, false, target_crouches)


func test_a_tile_counts_as_seen_once_a_quarter_of_it_is_covered() -> void:
	var m := SimGridMap.new()
	assert_almost_eq(Sight.cell_coverage(_band(7.5), Vector2i(3, 7)), 0.5, 0.01, "The band covers half of tile (3,7)")
	assert_true(Sight.covered_cells(m, _band(7.3)).has(Vector2i(3, 7)), "30% covered counts")
	assert_false(Sight.covered_cells(m, _band(7.2)).has(Vector2i(3, 7)), "20% does not")


func test_the_coverage_threshold_is_a_setting() -> void:
	var m := SimGridMap.new()
	m.set_vision_min_coverage(0.6)
	assert_false(Sight.covered_cells(m, _band(7.5)).has(Vector2i(3, 7)), "Half a tile is not enough at 0.6")


func test_a_pillar_hides_the_tile_behind_it_and_nothing_beside_its_shadow() -> void:
	var m := SimGridMap.new()
	m.set_tile_type(Vector2i(5, 7), SimGridMap.TileType.PILLAR)
	assert_false(_sees(m, Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 7), 6.0), "Straight behind the pillar")
	assert_true(_sees(m, Vector2i(2, 7), Vector2.RIGHT, Vector2i(6, 5), 6.0), "Past the edge of its shadow")


func test_a_tile_on_the_edge_of_a_cone_counts_when_enough_of_it_is_inside() -> void:
	var m := SimGridMap.new()
	var edge_cell := Vector2i(4, 5) # Its centre is exactly on the 45-degree edge of a 90-degree cone from (2,3)
	var cone: PackedVector2Array = Sight.polygon(m, m.cell_center(Vector2i(2, 3)), Vector2.RIGHT, 6.0, 90.0, false)
	assert_almost_eq(Sight.cell_coverage(cone, edge_cell), 0.5, 0.03, "Half of it is inside")
	assert_true(Sight.is_cell_in_cone(m, Vector2i(2, 3), Vector2.RIGHT, edge_cell, 6.0, 90.0, false, false), "So it is seen")


func test_nothing_is_seen_beyond_the_range_or_behind_the_viewer() -> void:
	var m := SimGridMap.new()
	assert_true(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(6, 7), 5.0), "Four tiles ahead, range five")
	assert_false(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(3, 7), 5.0), "Seven tiles ahead")
	assert_false(_sees(m, Vector2i(10, 7), Vector2.LEFT, Vector2i(13, 7), 5.0), "Behind its back")


func test_low_cover_hides_only_someone_who_crouches() -> void:
	var m := SimGridMap.from_rows([
		"########",
		"#......#",
		"#...L..#",
		"#......#",
		"########",
	])
	assert_true(_sees(m, Vector2i(6, 2), Vector2.LEFT, Vector2i(3, 2), 5.0), "Standing, he is seen over the cover")
	assert_false(_sees(m, Vector2i(6, 2), Vector2.LEFT, Vector2i(3, 2), 5.0, true), "Crouching behind it, he is not")
	assert_true(_sees(m, Vector2i(6, 1), Vector2.LEFT, Vector2i(3, 1), 5.0, true), "Crouching on open floor hides nobody")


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
		for crouching: bool in [false, true]:
			assert_eq(
				Sight.has_line_of_sight(m, eye, cell, crouching, false),
				Sight.is_cell_in_cone(m, eye, Vector2.ZERO, cell, 20.0, 360.0, crouching, false),
				"Cell %s, crouching %s" % [cell, crouching]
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
	assert_false(Sight.has_line_of_sight(m, Vector2i(1, 1), Vector2i(5, 3)), "The pillar hides the tile behind it")
	assert_true(Sight.has_line_of_sight(m, Vector2i(3, 3), Vector2i(7, 3)), "Standing, he sees over low cover")
	assert_false(Sight.has_line_of_sight(m, Vector2i(3, 3), Vector2i(7, 3), true), "Crouching, he does not")


func test_there_is_no_line_through_the_corner_where_two_blockers_touch() -> void:
	var m := SimGridMap.from_rows([
		"######",
		"#....#",
		"#..P.#",
		"#.P..#",
		"#....#",
		"######",
	])
	assert_false(Sight.has_line_of_sight(m, Vector2i(1, 1), Vector2i(4, 4)), "Two pillars meeting at a corner leave no gap")
	assert_false(_sees(m, Vector2i(1, 1), Vector2(1, 1).normalized(), Vector2i(4, 4), 8.0), "And no enemy sees through it either")
