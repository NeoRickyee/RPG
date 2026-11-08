extends SceneTree
## Regenerates `res://assets/tilesets/stealth_room_tileset.tres` with:
## 1-cell-wide (`1x1` and `1x2`) tiles carrying custom data:
##    - `tile_type` (`TacticalGrid.TileType`)
##    - `variant`   (`int`)
##    - `is_decal`  (`bool`)
##    - `pass_axis` (`TacticalGrid.PassAxis` for directional chair rows via C++ `AStar2D`)
## Multi-cell furniture (tall/wide/sideways cabinets, tables, chair rows) is NOT stamped from this palette:
## use the `RoomProp` scenes in `res://scenes/combat/props/`.

const OUTPUT_PATH: String = "res://assets/tilesets/stealth_room_tileset.tres"
const TILE_PX: int = 32

const OFFICE_DIR: String = "res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/"
const TEX_FURNITURE: String = OFFICE_DIR + "Office_Furniture_32x32_Shadow.png"
const TEX_WALLS: String = OFFICE_DIR + "Office_Walls_32x32.png"
const TEX_BATHROOM: String = "res://assets/tilesets/public_bathroom/dirty_publicbathroom_set_withshadow.png"

const SRC_FURNITURE: int = 0
const SRC_BATHROOM: int = 1
const SRC_WALLS: int = 2

const FLOOR: int = TacticalGrid.TileType.FLOOR
const WALL: int = TacticalGrid.TileType.WALL
const PILLAR: int = TacticalGrid.TileType.PILLAR
const LOW_COVER: int = TacticalGrid.TileType.LOW_COVER
const WATER: int = TacticalGrid.TileType.CONTAMINATED_WATER

const AXIS_ALL: int = TacticalGrid.PassAxis.ALL
const AXIS_H: int = TacticalGrid.PassAxis.HORIZONTAL
const AXIS_V: int = TacticalGrid.PassAxis.VERTICAL


func _init() -> void:
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE_PX, TILE_PX)
	_add_custom_data(tile_set, 0, TacticalGrid.DATA_TILE_TYPE, TYPE_INT)
	_add_custom_data(tile_set, 1, TacticalGrid.DATA_VARIANT, TYPE_INT)
	_add_custom_data(tile_set, 2, TacticalGrid.DATA_IS_DECAL, TYPE_BOOL)
	_add_custom_data(tile_set, 3, TacticalGrid.DATA_PASS_AXIS, TYPE_INT)

	var bathroom: TileSetAtlasSource = _add_source(tile_set, SRC_BATHROOM, TEX_BATHROOM)
	var walls: TileSetAtlasSource = _add_source(tile_set, SRC_WALLS, TEX_WALLS)
	var furniture: TileSetAtlasSource = _add_source(tile_set, SRC_FURNITURE, TEX_FURNITURE)

	# ==========================================================================
	# 1. Ground Layer: Floors, Walls, Contaminated Water
	# ==========================================================================
	_tile(bathroom, Vector2i(10, 9), 1, FLOOR) # Dark stained ceramic floor
	_tile(walls, Vector2i(9, 8), 1, FLOOR, 3) # Cracked concrete floor
	_tile(bathroom, Vector2i(6, 5), 1, WATER) # Contaminated puddle
	_tile(walls, Vector2i(6, 7), 1, WALL, 0) # Peeling plaster wall A
	_tile(walls, Vector2i(7, 7), 1, WALL, 1) # Peeling plaster wall B
	_tile(walls, Vector2i(8, 7), 1, WALL, 2) # Peeling plaster wall C

	# ==========================================================================
	# 2. Single-Tile Props (`1x2` Tall Pillars, `1x2` Low Cover, `1x1` Clutter)
	# ==========================================================================
	# Default sandbox 1x2 pillars (keeps StealthSandbox.tscn 100% compatible)
	_tile(furniture, Vector2i(15, 4), 2, PILLAR, 0) # Rusted 3-drawer filing cabinet
	_tile(furniture, Vector2i(8, 1), 2, PILLAR, 1)  # Rusted metal locker
	_tile(furniture, Vector2i(15, 6), 2, PILLAR, 2) # Oxidized green filing cabinet
	_tile(furniture, Vector2i(6, 1), 2, PILLAR, 3)  # Steel monolith cabinet
	_tile(furniture, Vector2i(16, 4), 2, PILLAR, 4) # Rusted cabinet B
	_tile(furniture, Vector2i(17, 4), 2, PILLAR, 5) # Grey cabinet
	_tile(furniture, Vector2i(18, 4), 2, PILLAR, 8) # Rusted cabinet open drawer
	_tile(furniture, Vector2i(19, 4), 2, PILLAR, 9) # Rusted cabinet side
	_tile(furniture, Vector2i(16, 6), 2, PILLAR, 6) # Green cabinet B
	_tile(furniture, Vector2i(17, 6), 2, PILLAR, 7) # Green cabinet C
	_tile(furniture, Vector2i(18, 6), 2, PILLAR, 10) # Green cabinet open drawer
	_tile(furniture, Vector2i(19, 6), 2, PILLAR, 11) # Green cabinet side

	# Default sandbox 1x2 waist-high low cover
	_tile(furniture, Vector2i(10, 4), 2, LOW_COVER, 0) # Grey 2-drawer locker
	_tile(furniture, Vector2i(11, 4), 2, LOW_COVER, 1) # Rusted 2-drawer locker
	_tile(furniture, Vector2i(0, 3), 2, LOW_COVER, 2)  # Green grungy chest (left half)
	_tile(furniture, Vector2i(10, 14), 2, LOW_COVER, 3) # Heavy floor safe
	_tile(furniture, Vector2i(12, 4), 2, LOW_COVER, 4)
	_tile(furniture, Vector2i(13, 4), 2, LOW_COVER, 5)
	_tile(furniture, Vector2i(14, 4), 2, LOW_COVER, 6)
	_tile(furniture, Vector2i(8, 3), 2, LOW_COVER)
	_tile(furniture, Vector2i(9, 3), 2, LOW_COVER)
	_tile(furniture, Vector2i(19, 0), 2, LOW_COVER)
	_tile(furniture, Vector2i(19, 2), 2, LOW_COVER)
	_tile(furniture, Vector2i(10, 6), 2, LOW_COVER)
	_tile(furniture, Vector2i(11, 0), 2, LOW_COVER)
	_tile(furniture, Vector2i(11, 2), 2, LOW_COVER)
	_tile(furniture, Vector2i(12, 2), 2, LOW_COVER)
	_tile(furniture, Vector2i(12, 10), 2, LOW_COVER) # Water cooler A
	_tile(furniture, Vector2i(13, 10), 2, LOW_COVER) # Water cooler B
	_tile(furniture, Vector2i(14, 10), 2, LOW_COVER) # Water cooler C
	_tile(furniture, Vector2i(11, 14), 2, LOW_COVER) # Safe B
	_tile(furniture, Vector2i(12, 14), 2, LOW_COVER) # Safe C
	_tile(furniture, Vector2i(13, 14), 2, LOW_COVER) # Safe D
	_tile(furniture, Vector2i(16, 14), 2, LOW_COVER) # Partition A
	_tile(furniture, Vector2i(17, 14), 2, LOW_COVER) # Partition B
	_tile(furniture, Vector2i(18, 14), 2, LOW_COVER) # Partition C
	_tile(furniture, Vector2i(19, 14), 2, LOW_COVER) # Partition D

	# 1x1 Low Cover props (trash cans, file boxes, small safes)
	for c1 in [
		Vector2i(4, 12), Vector2i(5, 12), Vector2i(8, 12), Vector2i(9, 12), Vector2i(10, 12),
		Vector2i(10, 13), Vector2i(11, 13), Vector2i(12, 13), Vector2i(13, 13),
		Vector2i(1, 10), Vector2i(15, 10), Vector2i(15, 11),
	]:
		_tile(furniture, c1, 1, LOW_COVER)

	# 1x1 Walkable floor decals (papers, books, phones, charts, mug)
	for dc in [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0),
		Vector2i(4, 0), Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0),
		Vector2i(2, 5), Vector2i(2, 6), Vector2i(8, 7),
		Vector2i(8, 8), Vector2i(9, 8), Vector2i(10, 8), Vector2i(11, 8),
		Vector2i(8, 9), Vector2i(9, 9), Vector2i(10, 9), Vector2i(11, 9),
		Vector2i(10, 10), Vector2i(11, 10), Vector2i(10, 11), Vector2i(11, 11),
		Vector2i(6, 9), Vector2i(7, 9), Vector2i(13, 12),
		Vector2i(0, 12), Vector2i(1, 12), Vector2i(2, 12), Vector2i(3, 12),
		Vector2i(2, 13), Vector2i(3, 13), Vector2i(4, 13), Vector2i(5, 13),
	]:
		_tile(furniture, dc, 1, FLOOR, 0, true)

	# Individual swivel & waiting chairs with directional passability (`PassAxis.HORIZONTAL` / `VERTICAL`)
	for ch_h in [Vector2i(0, 10), Vector2i(12, 8), Vector2i(13, 8), Vector2i(16, 8), Vector2i(16, 10)]:
		_tile(furniture, ch_h, 2, LOW_COVER, 0, false, AXIS_H)
	for ch_h1 in [Vector2i(1, 11), Vector2i(17, 9), Vector2i(17, 11)]:
		_tile(furniture, ch_h1, 1, LOW_COVER, 0, false, AXIS_H)
	for ch_v in [
		Vector2i(8, 10), Vector2i(9, 10), Vector2i(14, 8), Vector2i(15, 8),
		Vector2i(18, 8), Vector2i(19, 8), Vector2i(18, 10), Vector2i(19, 10),
	]:
		_tile(furniture, ch_v, 2, LOW_COVER, 0, false, AXIS_V)

	var error: Error = ResourceSaver.save(tile_set, OUTPUT_PATH)
	print("[build_room_tileset] saved %s -> %s" % [OUTPUT_PATH, error_string(error)])
	quit(0 if error == OK else 1)


func _add_custom_data(tile_set: TileSet, index: int, layer_name: String, type: Variant.Type) -> void:
	tile_set.add_custom_data_layer(index)
	tile_set.set_custom_data_layer_name(index, layer_name)
	tile_set.set_custom_data_layer_type(index, type)


func _add_source(tile_set: TileSet, source_id: int, texture_path: String) -> TileSetAtlasSource:
	var source := TileSetAtlasSource.new()
	source.texture = load(texture_path) as Texture2D
	source.texture_region_size = Vector2i(TILE_PX, TILE_PX)
	tile_set.add_source(source, source_id)
	return source


func _tile(
	source: TileSetAtlasSource,
	coords: Vector2i,
	rows: int,
	tile_type: int,
	variant: int = 0,
	is_decal: bool = false,
	pass_axis: int = AXIS_ALL
) -> void:
	source.create_tile(coords, Vector2i(1, rows))
	var data: TileData = source.get_tile_data(coords, 0)
	data.set_custom_data(TacticalGrid.DATA_TILE_TYPE, tile_type)
	data.set_custom_data(TacticalGrid.DATA_VARIANT, variant)
	data.set_custom_data(TacticalGrid.DATA_IS_DECAL, is_decal)
	data.set_custom_data(TacticalGrid.DATA_PASS_AXIS, pass_axis)
	data.texture_origin = Vector2i(0, (rows - 1) * TILE_PX)
