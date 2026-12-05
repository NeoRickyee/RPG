extends "res://tests/SimTest.gd"
## `LightSystem` and its sources: wall cameras and fire (stealth.md, Vision; items.md).


func test_camera_light_follows_the_tiles() -> void:
	use_room(SimGridMap.from_rows([
		"#######",
		"#.....#",
		"#.....#",
		"#.....#",
		"#######",
	]))
	var cam: WallCamera = add_camera(Vector2i(3, 0))
	assert_eq(cam.playable_cell, Vector2i(3, 1), "It hangs over the floor below its wall")
	assert_true(sim.light.is_lit(Vector2i(3, 3)), "The floor below is lit")
	map.set_tile_type(Vector2i(3, 2), SimGridMap.TileType.PILLAR)
	assert_false(sim.light.is_lit(Vector2i(3, 3)), "A pillar placed afterwards throws its shadow")
	assert_true(sim.light.is_lit(Vector2i(3, 1)), "The cell under the camera stays lit")


func test_a_fire_lights_its_own_area_and_one_tile_around_it() -> void:
	use_open_room()
	var centre := Vector2i(8, 5)
	assert_false(sim.light.is_lit(centre), "Dark before")
	burn([centre] as Array[Vector2i], 3)
	assert_true(sim.light.is_lit(centre), "The burning tile")
	assert_true(sim.light.is_lit(centre + Vector2i(1, 1)), "The tile around it, diagonals too")
	assert_false(sim.light.is_lit(centre + Vector2i(2, 0)), "Not two tiles out")


func test_fire_light_does_not_go_round_a_wall_corner() -> void:
	use_room(SimGridMap.from_rows([
		"########",
		"#..#...#",
		"#...#..#",
		"#......#",
		"########",
	]), Vector2i(6, 3), Vector2i(5, 3))
	burn([Vector2i(3, 2)] as Array[Vector2i], 3)
	assert_false(sim.light.is_lit(Vector2i(4, 1)), "Walls on both sides between them: the corner stops it")
	assert_true(sim.light.is_lit(Vector2i(2, 1)), "Floor on one side: it gets past")


func test_a_light_goes_out_after_its_last_tick() -> void:
	use_open_room()
	var source := TestLight.new(Vector2i(8, 5))
	source.last_tick = sim.tick_count + 2
	sim.light.add(source)
	pass_tick()
	assert_true(sim.light.is_lit(Vector2i(8, 5)), "It lights through its last tick")
	pass_tick()
	assert_false(sim.light.is_lit(Vector2i(8, 5)), "Then it is gone")


## A light on one tile.
class TestLight extends LightSource:
	var cell: Vector2i

	func _init(p_cell: Vector2i) -> void:
		cell = p_cell

	func is_lit(_map: SimGridMap, p_cell: Vector2i, _min_coverage: float) -> bool:
		return p_cell == cell
