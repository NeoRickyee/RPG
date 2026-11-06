extends SceneTree
## Regenerates the room-authoring palette `res://assets/tilesets/stealth_room_tileset.tres`.
##
## Run from the project root (close nothing — the editor picks up the file on its next scan):
##   Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tools/build_room_tileset.gd
##
## Every tile carries three custom data fields read by `TacticalGrid.load_from_tile_map_layers()`:
##   tile_type (int)   -> `TacticalGrid.TileType` (FLOOR / WALL / PILLAR / LOW_COVER / CONTAMINATED_WATER)
##   variant   (int)   -> visual variant (walls pick a peeling-plaster column)
##   is_decal  (bool)  -> non-blocking floor clutter drawn over the floor
## To add a new prop, add one `_tile(...)` line below and re-run — or edit the .tres in the TileSet editor.

const OUTPUT_PATH: String = "res://assets/tilesets/stealth_room_tileset.tres"
const TILE_PX: int = 32

const OFFICE_DIR: String = "res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/"
const TEX_FURNITURE: String = OFFICE_DIR + "Office_Furniture_32x32_Shadow.png"
const TEX_WALLS: String = OFFICE_DIR + "Office_Walls_32x32.png"
const TEX_BATHROOM: String = "res://assets/tilesets/public_bathroom/dirty_publicbathroom_set_withshadow.png"

## Atlas source ids (use these with `TileMapLayer.set_cell()` and `tilemap_manage`).
const SRC_FURNITURE: int = 0
const SRC_BATHROOM: int = 1
const SRC_WALLS: int = 2

const FLOOR: int = TacticalGrid.TileType.FLOOR
const WALL: int = TacticalGrid.TileType.WALL
const PILLAR: int = TacticalGrid.TileType.PILLAR
const LOW_COVER: int = TacticalGrid.TileType.LOW_COVER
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

	# --- Ground layer: floors, walls, hazards -------------------------------------------------
	_tile(bathroom, Vector2i(10, 9), 1, FLOOR) # Dark stained ceramic floor
	_tile(walls, Vector2i(9, 8), 1, FLOOR, 3) # Cracked concrete floor
	_tile(bathroom, Vector2i(6, 5), 1, WATER) # Contaminated puddle
	_tile(walls, Vector2i(6, 7), 1, WALL, 0) # Peeling plaster wall A
	_tile(walls, Vector2i(7, 7), 1, WALL, 1) # Peeling plaster wall B
	_tile(walls, Vector2i(8, 7), 1, WALL, 2) # Peeling plaster wall C

	# --- Props layer: tall props (block all sight; art is 2 cells tall, anchored on the bottom cell) ---
	_tile(furniture, Vector2i(15, 4), 2, PILLAR, 0) # Rusted 3-drawer filing cabinet
	_tile(furniture, Vector2i(8, 1), 2, PILLAR, 1) # Rusted metal locker
	_tile(furniture, Vector2i(15, 6), 2, PILLAR, 2) # Oxidized green filing cabinet
	_tile(furniture, Vector2i(6, 1), 2, PILLAR, 3) # Steel monolith cabinet
	_tile(furniture, Vector2i(16, 4), 2, PILLAR, 4) # Rusted cabinet B
	_tile(furniture, Vector2i(17, 4), 2, PILLAR, 5) # Grey cabinet
	_tile(furniture, Vector2i(16, 6), 2, PILLAR, 6) # Green cabinet B
	_tile(furniture, Vector2i(17, 6), 2, PILLAR, 7) # Green cabinet C

	# --- Props layer: waist-high cover (blocks sight only while crouching) ---
	_tile(furniture, Vector2i(10, 4), 2, LOW_COVER, 0) # Grey 2-drawer locker
	_tile(furniture, Vector2i(11, 4), 2, LOW_COVER, 1) # Rusted 2-drawer locker
	_tile(furniture, Vector2i(0, 3), 2, LOW_COVER, 2) # Green grungy chest
	_tile(furniture, Vector2i(10, 14), 2, LOW_COVER, 3) # Heavy floor safe

	# --- Props layer: floor clutter (walkable, never blocks sight) ---
	_tile(furniture, Vector2i(9, 9), 1, FLOOR, 0, true) # Scattered papers 1
	_tile(furniture, Vector2i(10, 9), 1, FLOOR, 0, true) # Scattered papers 2
	_tile(furniture, Vector2i(8, 9), 1, FLOOR, 0, true) # Document sheet
	_tile(furniture, Vector2i(10, 10), 1, FLOOR, 0, true) # Folder / notes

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
	tile_set.add_source(source, source_id) # Must be added before tiles so custom data layers exist
	return source


## Registers one palette tile. `rows` > 1 makes a tall tile whose texture is shifted up so the
## painted cell is its bottom row (the cell the prop actually blocks).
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
