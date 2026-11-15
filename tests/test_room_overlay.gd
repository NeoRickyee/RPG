extends "res://tests/SimTest.gd"
## `RoomOverlay`: what the tactical overlay shows of the sim (her, her scent ring, intent paths), and the lean
## of `[Hold Close]` on his pawn. The room view itself is in `test_room_view.gd`.

var overlay: RoomOverlay


func before_each() -> void:
	super()
	overlay = autofree(RoomOverlay.new()) as RoomOverlay
	overlay.bind(map, sim)


## He looks left from (2,7); she stands on `heroine_cell`.
func _he_looks_left_with_her_on(heroine_cell: Vector2i) -> void:
	place(Vector2i(2, 7), heroine_cell)
	sim.protagonist.facing = Vector2.LEFT
	overlay.refresh()


func test_she_is_shown_inside_his_cone() -> void:
	_he_looks_left_with_her_on(Vector2i(1, 7))
	assert_true(overlay.is_heroine_shown(), "In front of him")
	assert_true(overlay.is_scent_ring_shown(), "With her scent ring")


func test_she_is_shown_right_behind_him() -> void:
	_he_looks_left_with_her_on(Vector2i(3, 7))
	assert_true(overlay.is_heroine_shown(), "Inside his sense halo")


func test_she_and_her_scent_ring_hide_in_the_fog() -> void:
	_he_looks_left_with_her_on(Vector2i(4, 7))
	assert_false(overlay.is_heroine_shown(), "Two tiles behind him, in the dark")
	assert_false(overlay.is_scent_ring_shown(), "Her ring would give her away")


func test_debug_mode_shows_her_through_the_fog() -> void:
	_he_looks_left_with_her_on(Vector2i(4, 7))
	overlay.show_heroine_debug = true
	assert_true(overlay.is_heroine_shown(), "F2 is for tuning her AI")


func test_a_lit_enemy_shows_where_it_will_walk() -> void:
	place(Vector2i(9, 5), Vector2i(10, 5))
	sim.add_enemy(PatrolEnemy.new(&"cam_guard", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5), Vector2i(14, 9)]))
	overlay.refresh()
	assert_gt(overlay.intent_arrows.size(), 0, "Its patrol route is drawn under the camera's light")


func test_her_way_back_to_him_is_previewed() -> void:
	place(Vector2i(9, 2), Vector2i(2, 2))
	sim.heroine.energy.value = 60 # Two steps next tick
	overlay.refresh()
	assert_eq(overlay.heroine_intent_cells.size(), 3, "Her cell and the two she will walk")
	assert_eq(overlay.heroine_intent_cells, sim.companion.get_preview_cells(sim.world), "The path her AI plans")


func test_hold_close_leans_his_pawn_toward_her() -> void:
	var lean: Vector2 = ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), true)
	assert_approx(lean.length(), ProtagonistPawn.HOLD_CLOSE_LEAN_PX, "By HOLD_CLOSE_LEAN_PX")
	assert_true(lean.y > 0.0, "Toward her cell")
	assert_eq(ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), false), Vector2.ZERO, "Not while he is not holding her")
