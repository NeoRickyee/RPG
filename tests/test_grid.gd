extends GutTest
## `Grid`: the checks every layer shares.


func test_the_four_tiles_that_share_an_edge_are_next_to_a_cell() -> void:
	for step: Vector2i in Grid.CARDINALS:
		assert_true(Grid.is_next_to(Vector2i(3, 3), Vector2i(3, 3) + step), "One step %s" % step)


func test_a_diagonal_a_tile_two_away_and_the_cell_itself_are_not_next_to_it() -> void:
	assert_false(Grid.is_next_to(Vector2i(3, 3), Vector2i(4, 4)), "A diagonal")
	assert_false(Grid.is_next_to(Vector2i(3, 3), Vector2i(5, 3)), "Two tiles away")
	assert_false(Grid.is_next_to(Vector2i(3, 3), Vector2i(3, 3)), "The cell itself")
