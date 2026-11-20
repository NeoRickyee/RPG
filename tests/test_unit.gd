extends GutTest
## `Unit`: where a tile is relative to a unit's facing (`side_of`).


func test_the_tile_ahead_is_its_front_and_the_one_behind_its_back() -> void:
	var unit := Unit.new(Vector2i(5, 5), Vector2.RIGHT)
	assert_eq(unit.side_of(Vector2i(6, 5)), Unit.Side.FRONT, "Ahead")
	assert_eq(unit.side_of(Vector2i(4, 5)), Unit.Side.BACK, "Behind")


func test_the_two_tiles_beside_it_are_its_sides() -> void:
	var unit := Unit.new(Vector2i(5, 5), Vector2.RIGHT)
	assert_eq(unit.side_of(Vector2i(5, 4)), Unit.Side.SIDE, "Above")
	assert_eq(unit.side_of(Vector2i(5, 6)), Unit.Side.SIDE, "Below")


func test_a_tile_that_shares_no_edge_with_it_is_on_no_side() -> void:
	var unit := Unit.new(Vector2i(5, 5), Vector2.RIGHT)
	assert_eq(unit.side_of(Vector2i(6, 6)), Unit.Side.NONE, "A diagonal")
	assert_eq(unit.side_of(Vector2i(7, 5)), Unit.Side.NONE, "Two tiles ahead")
	assert_eq(unit.side_of(Vector2i(5, 5)), Unit.Side.NONE, "Its own tile")


func test_a_slanted_facing_counts_as_the_nearest_cardinal() -> void:
	var unit := Unit.new(Vector2i(5, 5), Vector2(0.3, 0.95).normalized())
	assert_eq(unit.side_of(Vector2i(5, 6)), Unit.Side.FRONT, "Mostly down: the tile below is ahead")
	assert_eq(unit.side_of(Vector2i(6, 5)), Unit.Side.SIDE, "The tile to the right is beside it")
