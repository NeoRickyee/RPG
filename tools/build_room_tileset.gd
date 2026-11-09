extends SceneTree
## Regenerates `res://assets/tilesets/stealth_room_tileset.tres` with:
## 1. Ground Layer tiles:
##    - `(9, 1)` from `Office_Walls_32x32.png` as the `1x1` floor tile (`TileType.FLOOR`)
##    - `(6, 7)`, `(7, 7)`, `(8, 7)`, `(11, 7)`, `(12, 7)` from `Office_Walls_32x32.png` as `1x2` (2-tile-high) wall tiles (`TileType.WALL`)
##    - `(6, 5)` from `dirty_publicbathroom_set_withshadow.png` as contaminated water (`TileType.CONTAMINATED_WATER`)
## 2. Walkable `1x1` floor clutter decals (`is_decal = true`) from `Office_Furniture_32x32_Shadow.png`.
##
## All standing/blocking furniture (`PILLAR`, `LOW_COVER`, cabinets, tables, chair rows) is declared
## as `RoomProp` scenes in `res://scenes/combat/props/` rather than in this TileSet.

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
const WATER: int = TacticalGrid.TileType.CONTAMINATED_WATER


func _init() -> void:
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE_PX, TILE_PX)
	_add_custom_data(tile_set, 0, TacticalGrid.DATA_TILE_TYPE, TYPE_INT)
	_add_custom_data(tile_set, 1, TacticalGrid.DATA_VARIANT, TYPE_INT)
	_add_custom_data(tile_set, 2, TacticalGrid.DATA_IS_DECAL, TYPE_BOOL)

	var bathroom: TileSetAtlasSource = _add_source(tile_set, SRC_BATHROOM, TEX_BATHROOM)
	var walls: TileSetAtlasSource = _add_source(tile_set, SRC_WALLS, TEX_WALLS)
	var furniture: TileSetAtlasSource = _add_source(tile_set, SRC_FURNITURE, TEX_FURNITURE)

	# ==========================================================================
	# 1. Ground Layer: Floor (`1x1`), 2-Tile-High Walls (`1x2`), Contaminated Water
	# ==========================================================================
	_tile(walls, Vector2i(9, 1), 1, FLOOR, 0) # Clean grey office floor tile
	_tile(bathroom, Vector2i(6, 5), 1, WATER, 0) # Contaminated puddle

	_tile(walls, Vector2i(6, 7), 2, WALL, 0)  # 2-tile-high peeling plaster wall A
	_tile(walls, Vector2i(7, 7), 2, WALL, 1)  # 2-tile-high peeling plaster wall B
	_tile(walls, Vector2i(8, 7), 2, WALL, 2)  # 2-tile-high peeling plaster wall C
	_tile(walls, Vector2i(11, 7), 2, WALL, 3) # 2-tile-high striped wall D
	_tile(walls, Vector2i(12, 7), 2, WALL, 4) # 2-tile-high striped wall E

	# ==========================================================================
	# 2. Walkable `1x1` Floor Litter / Clutter Decals (`is_decal = true`)
	# ==========================================================================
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
	is_decal: bool = false
) -> void:
	source.create_tile(coords, Vector2i(1, rows))
	var data: TileData = source.get_tile_data(coords, 0)
	data.set_custom_data(TacticalGrid.DATA_TILE_TYPE, tile_type)
	data.set_custom_data(TacticalGrid.DATA_VARIANT, variant)
	data.set_custom_data(TacticalGrid.DATA_IS_DECAL, is_decal)
	data.texture_origin = Vector2i(0, (rows - 1) * TILE_PX)
