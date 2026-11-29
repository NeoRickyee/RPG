extends "res://tests/SimTest.gd"
## `RoomOverlay`: what the tactical overlay shows of the sim (her, her scent ring, intent paths), and the lean
## of `[Hold Close]` on his pawn. The room view itself is in `test_room_view.gd`.

var overlay: RoomOverlay


## Every combat in this file has an overlay on it.
func use_room(room: SimGridMap, protagonist_cell := Vector2i(3, 7), heroine_cell := Vector2i(2, 7)) -> void:
	super(room, protagonist_cell, heroine_cell)
	overlay = autofree(RoomOverlay.new()) as RoomOverlay
	overlay.bind(map, sim)


## A dark room one row deep, drawn as `row`, in which he looks left.
func _he_looks_left(row: String) -> void:
	scene(["#######", row, "#.....#", "#######"], {"@": Vector2.LEFT})
	overlay.refresh()


func test_she_is_shown_inside_his_cone() -> void:
	_he_looks_left("#&@...#")
	assert_true(overlay.is_heroine_shown(), "In front of him")
	assert_true(overlay.is_scent_ring_shown(), "With her scent ring")


func test_she_is_shown_right_behind_him() -> void:
	_he_looks_left("#.@&..#")
	assert_true(overlay.is_heroine_shown(), "Inside his sense halo")


func test_she_and_her_scent_ring_hide_in_the_fog() -> void:
	_he_looks_left("#.@.&.#")
	assert_false(overlay.is_heroine_shown(), "Two tiles behind him, in the dark")
	assert_false(overlay.is_scent_ring_shown(), "Her ring would give her away")


func test_debug_mode_shows_her_through_the_fog() -> void:
	_he_looks_left("#.@.&.#")
	overlay.show_heroine_debug = true
	assert_true(overlay.is_heroine_shown(), "F2 is for tuning her AI")


func test_a_lit_enemy_shows_where_it_will_walk() -> void:
	scene([
		"######*##",
		"#.......#",
		"#@&.....#",
		"#.......#",
		"#.......#",
		"#.......#",
		"#########",
	])
	# It walks up and down the column under the camera.
	sim.add_enemy(PatrolEnemy.new(&"walker", Vector2i(6, 2), Vector2.DOWN, [Vector2i(6, 2), Vector2i(6, 5)]))
	overlay.refresh()
	assert_gt(overlay.intent_arrows.size(), 0, "Its patrol route is drawn under the camera's light")


func test_her_way_back_to_him_is_previewed() -> void:
	scene([
		"############",
		"#.&......@.#",
		"#..........#",
		"############",
	])
	set_energy(sim.heroine, 60) # Two steps next tick
	overlay.refresh()
	assert_eq(overlay.heroine_intent_cells.size(), 3, "Her cell and the two she will walk")
	assert_eq(overlay.heroine_intent_cells, sim.companion.get_preview_cells(sim.world), "The path her AI plans")


func test_hold_close_leans_his_pawn_toward_her() -> void:
	var lean: Vector2 = ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), true)
	assert_approx(lean.length(), ProtagonistPawn.HOLD_CLOSE_LEAN_PX, "By HOLD_CLOSE_LEAN_PX")
	assert_true(lean.y > 0.0, "Toward her cell")
	assert_eq(ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), false), Vector2.ZERO, "Not while he is not holding her")


func test_an_enemy_fighting_her_has_no_cone_and_no_look_line() -> void:
	scene([
		"#########",
		"#.......#",
		"#.@.&a..#",
		"#.......#",
		"#########",
	], {"a": Vector2.LEFT})
	alert(enemy(&"a"), sim.heroine)
	sim.fights.start(enemy(&"a"))
	overlay.refresh()
	assert_true(sim.player_sight.sees(enemy(&"a")), "He sees it")
	assert_eq(overlay.active_enemy_cones.size(), 0, "Busy with her, it shows no cone")
	assert_true(overlay.watched_enemy_cells.is_empty(), "And watches no tile")


func test_an_enemy_holding_him_is_drawn_with_a_full_circle() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&.a@..#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT, "@": Vector2.LEFT})
	sim.pins.grab(enemy(&"a"), sim.protagonist)
	overlay.refresh()
	assert_eq(overlay.active_enemy_cones.size(), 1, "Its sight is drawn")
	assert_true(overlay.watched_enemy_cells.has(Vector2i(3, 2)), "Behind it too")
