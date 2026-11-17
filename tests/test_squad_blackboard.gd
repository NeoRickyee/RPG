extends GutTest
## `SquadBlackboard`: what the enemies of one combat tell each other.


func test_posts_are_kept_and_withdrawn_per_enemy() -> void:
	var board := SquadBlackboard.new()
	board.post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	board.post(&"b", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	board.clear_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_null(board.get_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET), "One enemy's post is withdrawn")
	assert_eq(board.get_post(&"b", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET), Vector2i(1, 1), "The other's stays")
