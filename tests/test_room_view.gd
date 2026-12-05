extends GutTest
## The painted room and its view: `RoomLoader` (painted nodes to a `SimGridMap`), `RoomProp` footprints and
## fades, `WallAutotile` (which wall piece stands on a cell), and `RoomView` (the room shown as nodes that
## follow the sim).

const SANDBOX_ROOM: String = "res://scenes/rooms/SandboxRoom.tscn"

var gs: GameStateBus


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()


## The sandbox room, in the tree, not built yet.
func _sandbox_room() -> RoomView:
	var room := (load(SANDBOX_ROOM) as PackedScene).instantiate() as RoomView
	add_child_autofree(room)
	return room


func _prop(region: Rect2, tile_type: int, footprint: Array[Vector2i], pass_axis: int = 0) -> RoomProp:
	var prop := autofree(RoomProp.new()) as RoomProp
	prop.region = region
	prop.tile_type = tile_type
	prop.footprint = footprint
	prop.pass_axis = pass_axis
	return prop


func _empty_map() -> SimGridMap:
	var map := SimGridMap.new()
	map.initialize(16, 14)
	return map


## Whether someone standing on `cell` is behind `prop`, whose anchor is on `anchor`.
func _is_behind(prop: RoomProp, anchor: Vector2i, cell: Vector2i) -> bool:
	return prop.get_fade_offsets().has(cell - anchor)


# ==============================================================================
# RoomLoader
# ==============================================================================

func test_painted_sandbox_room_matches_the_test_fixture() -> void:
	var room: RoomView = _sandbox_room()
	assert_true(room.build(gs.balance), "The painted sandbox room builds")
	var reference: SimGridMap = SandboxRoomFixture.build_map()
	assert_eq(Vector2i(room.map.width, room.map.height), Vector2i(reference.width, reference.height), "Same size")
	var mismatches: Array[String] = []
	for cell in reference.get_all_cells():
		if room.map.get_tile_type(cell) != reference.get_tile_type(cell):
			mismatches.append("%s painted=%d fixture=%d" % [cell, room.map.get_tile_type(cell), reference.get_tile_type(cell)])
	assert_eq(mismatches, [] as Array[String], "Every cell has the fixture's tile type")
	assert_eq(room.cameras.size(), 1, "One wall camera")
	var expected := WallCamera.mount(reference, SandboxRoomFixture.CAMERA_CELL, Vector2i.ZERO, 7.0, 360.0)
	assert_eq(room.cameras[0].playable_cell, expected.playable_cell, "Where the fixture has it")


func test_loader_hangs_a_camera_on_each_marker() -> void:
	var layer := autofree(TileMapLayer.new()) as TileMapLayer
	layer.tile_set = load("res://assets/tilesets/stealth_room_tileset.tres") as TileSet
	for y in range(6):
		for x in range(8):
			var wall: bool = x == 0 or y == 0 or x == 7 or y == 5
			layer.set_cell(Vector2i(x + 2, y + 3), 2, Vector2i(6, 7) if wall else Vector2i(9, 1))
	var default_reach := autofree(WallCameraMarker.new()) as WallCameraMarker
	default_reach.position = Vector2(5 * 32 + 16, 3 * 32 + 16) # On the top wall
	var cone := autofree(WallCameraMarker.new()) as WallCameraMarker
	cone.position = Vector2(3 * 32 + 16, 6 * 32 + 16) # On the floor by the left wall
	cone.facing = WallCameraMarker.Facing.RIGHT
	cone.radius_tiles = 3.0
	cone.cone_angle_deg = 90.0

	var room: RoomLoader.Room = RoomLoader.load_room(
		[layer] as Array[TileMapLayer], [] as Array[RoomProp], [default_reach, cone] as Array[WallCameraMarker], 6.0
	)
	assert_eq(room.cameras.size(), 2, "One camera per marker")
	assert_eq(room.cameras[0].wall_cell, Vector2i(3, 0), "In the cells of the map")
	assert_eq(room.cameras[0].playable_cell, Vector2i(3, 1), "Facing the floor below its wall")
	assert_eq(room.cameras[0].radius_tiles, 6.0, "The default reach")
	assert_eq(room.cameras[1].facing, Vector2i.RIGHT, "Its own facing")
	assert_eq(room.cameras[1].radius_tiles, 3.0, "Its own reach")
	assert_eq(room.cameras[1].cone_angle_deg, 90.0, "Its own cone")


func test_loader_takes_its_bounds_from_layers_and_props() -> void:
	var layer := autofree(TileMapLayer.new()) as TileMapLayer
	layer.tile_set = load("res://assets/tilesets/stealth_room_tileset.tres") as TileSet
	for y in range(8):
		for x in range(10):
			if x == 0 or y == 0 or x == 9 or y == 7:
				layer.set_cell(Vector2i(x + 2, y + 3), 2, Vector2i(6, 7)) # The wall brush
			else:
				layer.set_cell(Vector2i(x + 2, y + 3), 2, Vector2i(9, 1)) # Floor
	var prop: RoomProp = _prop(Rect2(9, 0, 1, 3), SimGridMap.TileType.PILLAR, [Vector2i(0, 0)] as Array[Vector2i])
	prop.position = Vector2(6 * 32, 8 * 32)

	var room: RoomLoader.Room = RoomLoader.load_room([layer] as Array[TileMapLayer], [prop] as Array[RoomProp])
	assert_eq(room.origin_cell, Vector2i(2, 3), "The top-left painted cell becomes the map's origin")
	assert_eq(Vector2i(room.map.width, room.map.height), Vector2i(10, 8), "Room size is the painted bounding box")
	assert_eq(room.map.get_tile_type(Vector2i(0, 4)), SimGridMap.TileType.WALL, "The wall brush tile is a wall by its tile data")
	assert_false(room.map.is_walkable(Vector2i(4, 5)), "The prop's footprint blocks at its painted cell")
	assert_true(room.map.is_walkable(Vector2i(4, 4)), "Cells covered only by its art stay walkable")
	assert_null(RoomLoader.load_room([] as Array[TileMapLayer]), "Nothing painted is no room")


# ==============================================================================
# RoomProp
# ==============================================================================

func test_tall_prop_fades_only_for_someone_behind_it() -> void:
	# 1x3 cabinet with a 1x1 base on (3, 8); its art covers (3, 6..8).
	var map: SimGridMap = _empty_map()
	var cabinet: RoomProp = _prop(Rect2(9, 0, 1, 3), SimGridMap.TileType.PILLAR, [Vector2i(0, 0)] as Array[Vector2i])
	assert_true(RoomLoader.apply_prop(map, cabinet, Vector2i(3, 8)), "The cabinet stands on the map")
	assert_false(map.is_walkable(Vector2i(3, 8)), "Its base blocks movement")
	assert_true(map.is_walkable(Vector2i(3, 7)), "Cells covered only by the art stay walkable")
	assert_true(_is_behind(cabinet, Vector2i(3, 8), Vector2i(3, 7)), "Right behind it")
	assert_true(_is_behind(cabinet, Vector2i(3, 8), Vector2i(3, 6)), "Behind the top of its art")
	assert_false(_is_behind(cabinet, Vector2i(3, 8), Vector2i(3, 5)), "Above the art is not behind it")
	assert_false(_is_behind(cabinet, Vector2i(3, 8), Vector2i(3, 9)), "In front (south) is not behind it")

	# 2x2 cabinet, base on both bottom cells.
	var wide: RoomProp = _prop(Rect2(0, 1, 2, 2), SimGridMap.TileType.PILLAR, [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i])
	assert_true(_is_behind(wide, Vector2i(4, 5), Vector2i(4, 4)), "Behind the left half")
	assert_true(_is_behind(wide, Vector2i(4, 5), Vector2i(5, 4)), "Behind the right half")
	assert_false(_is_behind(wide, Vector2i(4, 5), Vector2i(6, 4)), "Beside it is not behind it")

	# 1x3 cabinet seen from the side: its base is two cells deep.
	var side: RoomProp = _prop(Rect2(9, 5, 1, 3), SimGridMap.TileType.PILLAR, [Vector2i(0, 0), Vector2i(0, -1)] as Array[Vector2i])
	RoomLoader.apply_prop(map, side, Vector2i(9, 9))
	assert_false(map.is_walkable(Vector2i(9, 8)), "Both base cells block")
	assert_true(_is_behind(side, Vector2i(9, 9), Vector2i(9, 7)), "Behind the deep base")
	assert_false(_is_behind(side, Vector2i(9, 9), Vector2i(10, 8)), "Beside it is not behind it")

	cabinet.set_faded(true)
	_assert_alpha(cabinet, RoomProp.FADED_ALPHA, "A faded prop is see-through")
	cabinet.set_faded(false)
	_assert_alpha(cabinet, 1.0, "And solid again afterwards")


func test_low_props_never_fade_and_chair_rows_pass_one_way() -> void:
	var map: SimGridMap = _empty_map()
	# 2x2 low table with an open bottom-left corner.
	var table: RoomProp = _prop(Rect2(14, 12, 2, 2), SimGridMap.TileType.LOW_COVER, [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0)] as Array[Vector2i])
	RoomLoader.apply_prop(map, table, Vector2i(2, 3))
	assert_true(map.is_walkable(Vector2i(2, 3)), "The table's open corner is walkable")
	assert_false(map.is_walkable(Vector2i(2, 2)), "Table top-left blocks")
	assert_false(map.is_walkable(Vector2i(3, 3)), "Table bottom-right blocks")
	assert_eq(table.get_fade_offsets(), [] as Array[Vector2i], "Low props never fade")

	var row_h: RoomProp = _prop(Rect2(2, 10, 2, 2), SimGridMap.TileType.LOW_COVER, [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i], SimGridMap.PassAxis.HORIZONTAL)
	var row_v: RoomProp = _prop(Rect2(6, 10, 1, 2), SimGridMap.TileType.LOW_COVER, [Vector2i(0, 0), Vector2i(0, -1)] as Array[Vector2i], SimGridMap.PassAxis.VERTICAL)
	RoomLoader.apply_prop(map, row_h, Vector2i(6, 8))
	RoomLoader.apply_prop(map, row_v, Vector2i(10, 8))
	assert_true(map.can_move_between(Vector2i(5, 8), Vector2i(6, 8)), "Horizontal chair row allows left/right entry")
	assert_false(map.can_move_between(Vector2i(6, 7), Vector2i(6, 8)), "Horizontal chair row blocks vertical entry")
	assert_true(map.can_move_between(Vector2i(10, 9), Vector2i(10, 8)), "Vertical chair row allows up/down entry")
	assert_false(map.can_move_between(Vector2i(9, 8), Vector2i(10, 8)), "Vertical chair row blocks sideways entry")
	var path: Array[Vector2i] = map.get_grid_path(Vector2i(9, 8), Vector2i(11, 8), {}, {}, 1.0, false)
	for i in range(path.size() - 1):
		assert_true(map.can_move_between(path[i], path[i + 1]), "Every path step respects chair row edges")


func _assert_alpha(item: CanvasItem, expected: float, message: String) -> void:
	assert_almost_eq(item.modulate.a, expected, 0.001, message)


# ==============================================================================
# WallAutotile
# ==============================================================================

func _piece(map: SimGridMap, cell: Vector2i) -> StringName:
	return WallAutotile.classify(map, cell).piece_id


func _set_walls(map: SimGridMap, cells: Array[Vector2i]) -> void:
	for cell in cells:
		map.set_tile_type(cell, SimGridMap.TileType.WALL)


func test_every_wall_piece_scene_loads_under_its_name() -> void:
	for piece_id: StringName in WallAutotile.PIECE_SCENES:
		var scene := load(WallAutotile.PIECE_SCENES[piece_id]) as PackedScene
		assert_not_null(scene, "Wall piece scene exists: %s" % piece_id)
		var piece := autofree(scene.instantiate()) as WallPiece
		assert_eq(piece.piece_id, piece_id, "The scene's piece_id is its name in the catalogue")
		assert_gt(piece.get_child_count(), 0, "It is made of sprites")


func test_horizontal_and_vertical_runs() -> void:
	var map: SimGridMap = _empty_map()
	_set_walls(map, [Vector2i(5, 4), Vector2i(6, 4), Vector2i(7, 4)])
	assert_eq(WallAutotile.classify(map, Vector2i(5, 4)).kind, WallAutotile.Kind.HORIZONTAL_LEFT_END, "Left end of a wall facing the screen")
	assert_eq(WallAutotile.classify(map, Vector2i(6, 4)).kind, WallAutotile.Kind.HORIZONTAL_MIDDLE, "Its middle")
	assert_eq(WallAutotile.classify(map, Vector2i(7, 4)).kind, WallAutotile.Kind.HORIZONTAL_RIGHT_END, "Its right end")

	_set_walls(map, [Vector2i(12, 5), Vector2i(12, 6), Vector2i(12, 7)])
	var top: WallAutotile.Shape = WallAutotile.classify(map, Vector2i(12, 5))
	var middle: WallAutotile.Shape = WallAutotile.classify(map, Vector2i(12, 6))
	var south: WallAutotile.Shape = WallAutotile.classify(map, Vector2i(12, 7))
	assert_eq(top.kind, WallAutotile.Kind.VERTICAL_TOP, "A cell with wall south of it is part of a vertical run")
	assert_eq(south.kind, WallAutotile.Kind.SINGLE_WIDE_FACING_SCREEN, "The run's last cell faces the screen")
	assert_eq([top.piece_id, middle.piece_id, south.piece_id], [&"north_end_1x1", &"vert_middle", &"south_end_1x1"], "The pieces of a 1-wide vertical wall")
	assert_eq([top.anchor_row, middle.anchor_row, south.anchor_row], [7, 7, 7], "The whole run fades as one, from its south face")
	assert_true(top.has_cutaway, "Interior walls fade")


func test_pillars_corners_junctions_and_the_perimeter() -> void:
	var map: SimGridMap = _empty_map()
	map.set_tile_type(Vector2i(3, 5), SimGridMap.TileType.WALL)
	var pillar: WallAutotile.Shape = WallAutotile.classify(map, Vector2i(3, 5))
	assert_eq(pillar.piece_id, &"pillar_1x1", "A wall cell on its own is a pillar")
	assert_eq(pillar.get_scene_path(), "res://scenes/combat/walls/WallPillar1x1.tscn", "Its scene")

	# A vertical left arm (6, 3..5), a bar (6..10, 5), a stub (8, 4) and a right arm going south (10, 5..7).
	_set_walls(map, [Vector2i(6, 3), Vector2i(6, 4), Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5), Vector2i(10, 5)])
	_set_walls(map, [Vector2i(8, 4), Vector2i(10, 6), Vector2i(10, 7)])
	assert_eq(_piece(map, Vector2i(6, 5)), &"corner_bl", "Bottom-left corner")
	assert_eq(_piece(map, Vector2i(8, 5)), &"t_junction_south", "Upside-down T")
	assert_eq(_piece(map, Vector2i(10, 5)), &"corner_tr", "Top-right corner turning south")
	assert_eq(_piece(map, Vector2i(10, 7)), &"south_end_1x1", "South end of the right arm")

	var east: int = map.width - 1
	var south: int = map.height - 1
	assert_eq(_piece(map, Vector2i(4, 0)), &"perimeter_north", "North wall")
	assert_eq(_piece(map, Vector2i(4, south)), &"perimeter_south", "South wall")
	assert_eq(_piece(map, Vector2i(0, 4)), &"vert_right_edge", "West wall")
	assert_eq(_piece(map, Vector2i(east, 4)), &"vert_left_edge", "East wall")
	assert_eq(_piece(map, Vector2i(0, 0)), &"perimeter_corner_tl", "Top-left corner of the room")
	assert_eq(_piece(map, Vector2i(east, 0)), &"perimeter_corner_tr", "Top-right corner of the room")
	assert_eq(_piece(map, Vector2i(0, south)), &"perimeter_corner_bl", "Bottom-left corner of the room")
	assert_eq(_piece(map, Vector2i(east, south)), &"perimeter_corner_br", "Bottom-right corner of the room")
	assert_true(WallAutotile.classify(map, Vector2i(4, south)).has_cutaway, "The south wall fades for someone behind it")
	assert_false(WallAutotile.classify(map, Vector2i(0, 4)).has_cutaway, "The side walls never fade")


# ==============================================================================
# Wall cameras
# ==============================================================================

func test_wall_camera_mounts_on_the_wall_and_lights_the_cell_in_front() -> void:
	var map: SimGridMap = _empty_map()
	_set_walls(map, [Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6)])
	var mount := WallCamera.mount(map, Vector2i(10, 0), Vector2i.ZERO, 6.0, 360.0)
	assert_eq(mount.wall_cell, Vector2i(10, 0), "Camera mounts onto the wall cell (10,0)")
	assert_eq(mount.playable_cell, Vector2i(10, 1), "Camera projects into playable cell (10,1)")
	assert_eq(mount.facing, Vector2i.DOWN, "Camera on the north wall faces down into the room")
	assert_almost_eq(mount.mount_edge.y * Grid.TILE_PX, 32.0, 0.01, "The bracket is on the wall's edge")
	assert_almost_eq(mount.light_origin.y * Grid.TILE_PX, 38.0, 0.01, "The lens sits 6px in front of the wall")
	assert_true(CameraLight.new(mount).is_lit(map, Vector2i(10, 1), 0.25), "The cell in front of the camera is lit")
	var back := WallCamera.mount(map, Vector2i(8, 6), Vector2i.UP, 6.0, 360.0)
	assert_eq(back.playable_cell, Vector2i(8, 5), "A camera on the back of a wall looks into the cell behind it")


# ==============================================================================
# RoomView
# ==============================================================================

func _sandbox_with_sim() -> RoomView:
	var room: RoomView = _sandbox_room()
	room.build(gs.balance)
	var sim := CombatSim.new(room.map, gs.heroine, gs.balance)
	room.add_lights_to(sim)
	sim.place_units(Vector2i(3, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	room.bind_sim(sim)
	return room


func _pawn_cell(pawn: PawnView) -> Vector2i:
	return Vector2i((pawn.position / float(Grid.TILE_PX)).floor())


func test_room_view_shows_what_is_painted() -> void:
	var room: RoomView = _sandbox_room()
	room.build(gs.balance)
	assert_eq(room.prop_anchors.size(), 14, "Every painted prop is shown")
	var wall_cells: int = 0
	for cell in room.map.get_all_cells():
		if room.map.get_tile_type(cell) == SimGridMap.TileType.WALL:
			wall_cells += 1
	var wall_pieces: Array[Node] = room.find_children("*", "Node2D", true, false).filter(func(n: Node) -> bool: return n is WallPiece)
	assert_eq(wall_pieces.size(), wall_cells, "One wall piece stands on every wall cell")
	var ground := room.get_node("GroundLayer") as TileMapLayer
	assert_eq(ground.get_cell_source_id(Vector2i(0, 0)), -1, "The wall brush tiles are gone: the wall pieces show the walls")
	assert_ne(ground.get_cell_source_id(Vector2i(3, 3)), -1, "The painted floor stays")
	for prop: RoomProp in room.prop_anchors:
		assert_false(room.map.is_walkable(room.prop_anchors[prop]), "Each prop stands on the cell it blocks")
		break


func test_pawns_follow_their_units_and_hide_in_the_fog() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	var in_fog := Enemy.new(&"in_fog", Vector2i(8, 12), Vector2.UP, [Vector2i(8, 12)])
	var in_light := Enemy.new(&"in_light", Vector2i(14, 3), Vector2.DOWN, [Vector2i(14, 3)])
	sim.add_enemy(in_fog)
	sim.add_enemy(in_light)
	room.refresh()
	assert_eq(room.pawns.size(), 4, "One pawn per unit, enemies added later included")
	assert_false(room.pawns[in_fog].visible, "An enemy in unlit fog is not shown")
	assert_true(room.pawns[in_light].visible, "An enemy in camera light is")

	assert_true(sim.perform(MoveAction.new(Vector2i.RIGHT)), "He steps right")
	await wait_seconds(PawnView.STEP_SEC + 0.05) # Steps slide
	assert_eq(_pawn_cell(room.pawns[sim.protagonist]), sim.protagonist.cell, "His pawn is where he is")
	assert_eq(_pawn_cell(room.pawns[sim.heroine]), sim.heroine.cell, "Hers followed her")
	sim.protagonist.cell = Vector2i(9, 2)
	room.refresh()
	assert_eq(_pawn_cell(room.pawns[sim.protagonist]), Vector2i(9, 2), "A pawn snaps to a unit that was put somewhere else")


func test_props_fade_and_walls_open_for_whoever_the_player_knows_about() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	var cabinet: RoomProp = null
	for prop: RoomProp in room.prop_anchors:
		if room.prop_anchors[prop] == Vector2i(5, 4):
			cabinet = prop
	assert_not_null(cabinet, "The tall cabinet on (5, 4)")
	_assert_alpha(cabinet, 1.0, "Solid while nobody is behind it")
	sim.protagonist.cell = Vector2i(5, 3)
	room.refresh()
	_assert_alpha(cabinet, RoomProp.FADED_ALPHA, "It fades while he stands behind it")

	var his_lobes: Array[Cutaway.Lobe] = room.cutaway.lobes.filter(func(l: Cutaway.Lobe) -> bool: return l.cell == Vector2i(5, 3))
	assert_eq(his_lobes.size(), 1, "A cutaway lobe opens over him")
	var his: Cutaway.Lobe = his_lobes[0]
	assert_almost_eq(his.r_outer_px, 58.0, 0.01, "The two of them get the large lobe")
	var camera_lobes: Array[Cutaway.Lobe] = room.cutaway.lobes.filter(func(l: Cutaway.Lobe) -> bool: return l.cell == Vector2i(14, 1))
	assert_eq(camera_lobes.size(), 1, "A wall camera keeps the wall in front of it open")

	var hidden := Enemy.new(&"hidden", Vector2i(8, 12), Vector2.UP, [Vector2i(8, 12)])
	sim.add_enemy(hidden)
	room.refresh()
	assert_false(room.readout.known_cells.has(hidden.cell), "An enemy the player does not see opens nothing")


## Her on (5, 3), behind the tall cabinet on (5, 4), and him three tiles east of her: `he_faces` decides whether he
## sees her.
func _her_behind_the_cabinet(he_faces: Vector2) -> RoomView:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	sim.place_units(Vector2i(8, 3), he_faces, Vector2i(5, 3), Vector2.UP)
	room.refresh()
	return room


func _cabinet(room: RoomView) -> RoomProp:
	for prop: RoomProp in room.prop_anchors:
		if room.prop_anchors[prop] == Vector2i(5, 4):
			return prop
	return null


func test_a_prop_opens_in_front_of_her_only_while_he_sees_her() -> void:
	var seen: RoomView = _her_behind_the_cabinet(Vector2.LEFT)
	assert_true(seen.sim.player_sight.sees(seen.sim.heroine), "Facing her, he sees her")
	_assert_alpha(_cabinet(seen), RoomProp.FADED_ALPHA, "So the cabinet fades")
	var hidden: RoomView = _her_behind_the_cabinet(Vector2.RIGHT)
	assert_false(hidden.sim.player_sight.sees(hidden.sim.heroine), "Facing away, she is in the fog")
	_assert_alpha(_cabinet(hidden), 1.0, "And the cabinet stays solid, giving her away to no one")
	assert_false(hidden.readout.known_cells.has(hidden.sim.heroine.cell), "No lobe opens over her")


func test_hold_close_leans_his_pawn_toward_her() -> void:
	var lean: Vector2 = ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), true)
	assert_almost_eq(lean.length(), ProtagonistPawn.HOLD_CLOSE_LEAN_PX, 0.01, "By HOLD_CLOSE_LEAN_PX")
	assert_true(lean.y > 0.0, "Toward her cell")
	assert_eq(ProtagonistPawn.hold_close_offset(Vector2i(4, 5), Vector2i(4, 6), false), Vector2.ZERO, "Not while he is not holding her")


# ==============================================================================
# Encounter and camera
# ==============================================================================

func test_encounter_markers_fill_the_combat() -> void:
	var room: RoomView = _sandbox_room()
	room.build(gs.balance)
	var sim := CombatSim.new(room.map, gs.heroine, gs.balance)
	(room.get_node("Encounter") as Encounter).populate(sim)
	assert_eq([sim.protagonist.cell, sim.heroine.cell], [Vector2i(3, 7), Vector2i(2, 7)], "The two of them start on their markers")
	assert_eq(sim.protagonist.facing, Vector2.RIGHT, "Facing the way the marker says")
	assert_eq(sim.enemies.size(), 2, "One enemy per spawn marker")
	var first := sim.enemies[0] as Enemy
	assert_eq(first.id, &"enemy_01", "The marker's name is the enemy's id")
	assert_eq(first.cell, Vector2i(9, 5), "It starts on its marker")
	assert_eq(first.patrol_waypoints, [Vector2i(9, 5), Vector2i(7, 5), Vector2i(7, 9), Vector2i(9, 9)] as Array[Vector2i], "Its route is its cell, then its child markers")
	assert_eq(first.type, EnemyTypes.PATROL, "Its kind is the marker's EnemyType")
	assert_eq(sim.enemies[1].facing, Vector2.DOWN, "The second enemy faces down")
	assert_eq(sim.traps.room_traps.size(), 1, "One trap per trap marker")
	assert_eq([sim.traps.room_traps[0].trap_id, sim.traps.room_traps[0].cell], [&"room_trap_01", Vector2i(6, 12)], "Named and placed by its marker")


func test_enemy_type_builds_its_behaviour() -> void:
	var enemy: Enemy = EnemyTypes.PATROL.create(&"made", Vector2i(4, 4), Vector2.UP, [Vector2i(4, 4), Vector2i(4, 6)] as Array[Vector2i])
	assert_true(enemy is Enemy, "The patrol type builds a Enemy")
	assert_eq(enemy.type, EnemyTypes.PATROL, "With that type's numbers")
	assert_eq((enemy as Enemy).patrol_waypoints.size(), 2, "And the route it was given")


func test_camera_follows_him_without_leaving_the_room() -> void:
	var view := Vector2(672, 540)
	var top := Vector2(0.0, -RoomCamera.TOP_MARGIN_PX)
	assert_eq(RoomCamera.get_view_origin(Vector2(300, 200), Vector2(672, 480), view), top, "A room that fits the view stays put")
	var big := Vector2(2000, 1500)
	assert_eq(RoomCamera.get_view_origin(Vector2(1000, 700), big, view), Vector2(1000, 700) - view * 0.5, "In a large room he is centred")
	assert_eq(RoomCamera.get_view_origin(Vector2(10, 10), big, view), top, "The view stops at the room's top-left")
	assert_eq(RoomCamera.get_view_origin(Vector2(1990, 1490), big, view), big - view, "And at its bottom-right")


func test_events_play_without_changing_the_sim() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	var guard := Enemy.new(&"guard", Vector2i(5, 7), Vector2.LEFT, [Vector2i(5, 7)])
	sim.add_enemy(guard)
	sim.perform(WaitAction.new()) # He notices them
	sim.perform(WaitAction.new()) # And raises the alarm
	assert_eq(guard.state, Enemy.State.ALERT, "The guard in front of them is alerted")
	assert_true(room.pawns[guard].visible, "And shown")
	gs.heroine.trigger_peak()
	sim.perform(WaitAction.new())
	assert_eq(_blooms(room).size(), 1, "Her Peak shows as a bloom")
	await wait_seconds(RoomOverlay.BLOOM_SEC + 0.1)
	assert_eq(_blooms(room).size(), 0, "Which fades out")


func _blooms(room: RoomView) -> Array[Node]:
	return room.overlay.get_children().filter(func(n: Node) -> bool: return n is RoomOverlay.BloomRing and not n.is_queued_for_deletion())


func test_a_unit_lying_on_the_floor_is_drawn_under_one_standing_on_its_tile() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	var knocked_out := Enemy.new(&"down", sim.heroine.cell, Vector2.LEFT, [sim.heroine.cell])
	sim.add_enemy(knocked_out)
	knocked_out.incapacitate()
	room.refresh()
	assert_lt(room.pawns[knocked_out].position.y, room.pawns[sim.heroine].position.y, "It sorts before her, so she is drawn over it")


class WideEnemy extends Enemy:
	func get_cells() -> Array[Vector2i]:
		return [cell, cell + Vector2i.RIGHT] as Array[Vector2i]


func test_a_big_unit_stands_centred_on_all_its_tiles() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	var anchor := Vector2i(8, 9)
	var wide := WideEnemy.new(&"wide", anchor, Vector2.LEFT, [anchor])
	sim.add_enemy(wide)
	room.refresh()
	var unit: Unit = wide
	assert_eq(room.pawns[unit].position.x, float((anchor.x + 1) * Grid.TILE_PX), "On the edge between its two tiles")


func test_her_scent_ring_ripples_inward_while_someone_follows_it_seen_or_not() -> void:
	var room: RoomView = _sandbox_with_sim()
	var sim: CombatSim = room.sim
	assert_false(room.readout.scent_pulling, "Nobody follows her scent: the ripples run outward")
	var unseen := Enemy.new(&"unseen", Vector2i(2, 10), Vector2.DOWN, [Vector2i(2, 10)])
	sim.add_enemy(unseen)
	sim.heroine.stance = Heroine.Stance.HOLD_COVER # She stays where she is
	sim.perform(WaitAction.new())
	assert_false(sim.player_sight.sees(unseen), "It is in the fog")
	assert_eq(unseen.state, Enemy.State.SCENT_DRIFT, "It picked up her scent")
	assert_true(room.readout.scent_pulling, "So the ripples run inward, with no direction to give it away")
	assert_gt(room.overlay.pickup_flash, 0.0, "And flare for the pickup")
