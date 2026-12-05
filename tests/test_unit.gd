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


func test_every_unit_has_an_id_for_the_log() -> void:
	assert_eq(Protagonist.new().id, &"protagonist", "Him")
	assert_eq(Heroine.new(CompanionController.new()).id, &"heroine", "Her")
	assert_eq(Enemy.new(&"guard_3").id, &"guard_3", "An enemy keeps the id it was placed with")


func test_a_knocked_out_enemy_and_a_downed_protagonist_lie_on_the_floor_and_block_nobody() -> void:
	var knocked_out := Enemy.new()
	knocked_out.incapacitate()
	var downed := Protagonist.new()
	downed.is_downed = true
	assert_false(knocked_out.is_standing() or knocked_out.blocks_its_tile(), "The enemy")
	assert_false(downed.is_standing() or downed.blocks_its_tile(), "Him")


func test_a_collapsed_heroine_is_not_standing_but_still_blocks_her_tile() -> void:
	var collapsed_body := HeroineBody.new()
	var her := Heroine.new(CompanionController.new())
	her.condition = CombatCondition.new(collapsed_body, collapsed_body.balance, CombatLog.new())
	assert_true(her.is_standing(), "Standing to begin with")
	collapsed_body.add_instability(100.0)
	assert_false(her.is_standing(), "Collapsed after a Peak")
	assert_true(her.blocks_its_tile(), "Still in the way")


## A unit two tiles wide: its anchor and the tile to its right.
class WideUnit extends Unit:
	func get_cells() -> Array[Vector2i]:
		return [cell, cell + Vector2i.RIGHT] as Array[Vector2i]


func test_a_unit_is_next_to_another_by_whichever_of_its_tiles_touches_it() -> void:
	var wide := WideUnit.new(Vector2i(3, 5))
	var beyond_its_far_tile := Unit.new(Vector2i(5, 5))
	assert_true(wide.is_next_to(beyond_its_far_tile), "Its right tile touches it")
	assert_eq(wide.cell_next_to(beyond_its_far_tile), Vector2i(4, 5), "Through that tile")
	assert_false(wide.is_next_to(Unit.new(Vector2i(6, 5))), "One tile further it does not")


func test_the_side_a_big_unit_is_on_is_read_from_the_tile_that_touches() -> void:
	var her := Unit.new(Vector2i(5, 5), Vector2.LEFT)
	assert_eq(her.side_of_unit(WideUnit.new(Vector2i(3, 5))), Unit.Side.FRONT, "Its right tile is on her front tile")
