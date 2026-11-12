class_name TacticalGrid
extends Node2D
## 1x1 Logical Tile Grid (`32x32px`), `AStarGrid2D` Pathfinding (`DIAGONAL_MODE_NEVER`),
## Line-of-Sight Occlusion (Tall Pillar/Wall vs. Waist-High `Low_Cover`),
## and Klei (*Invisible, Inc.*) Dual-Layer Vision + Abandoned Office 3/4 Pixel Art Prop & Tile Renderer.

# ==============================================================================
# Enums & Constants
# ==============================================================================

enum TileType {
	FLOOR = 0,
	WALL = 1, ## Solid wall / border; blocks movement and all sight
	PILLAR = 2, ## Tall interior pillar / tall rusty cabinet; blocks movement & all sight; fades to 45% opacity when occluding behind
	LOW_COVER = 3, ## Waist-high locker / filing cabinet / desk; blocks movement; blocks sight ONLY when target or viewer is crouching
	CONTAMINATED_WATER = 4, ## Walkable floor hazard; contaminates crystal on step
}

## Directional walkability for rows of chairs (`TileType.LOW_COVER` with directional squeeze passability):
enum PassAxis {
	ALL = 0, ## Normal tile (solid if WALL/PILLAR/LOW_COVER; 4-way walkable if FLOOR/CONTAMINATED_WATER)
	HORIZONTAL = 1, ## Horizontal chair row: walkable ONLY via Left/Right steps (`delta.y == 0`); blocks Up/Down steps!
	VERTICAL = 2, ## Vertical chair row: walkable ONLY via Up/Down steps (`delta.x == 0`); blocks Left/Right steps!
}

const DEFAULT_WIDTH: int = 21
const DEFAULT_HEIGHT: int = 15
const TILE_SIZE: int = 32
const WallPieceScript = preload("res://scenes/combat/walls/WallPiece.gd")

const TEX_WALLS: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Walls_32x32.png")
const TEX_FURNITURE: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Furniture_32x32_Shadow.png")
const TEX_BATHROOM: Texture2D = preload("res://assets/tilesets/public_bathroom/dirty_publicbathroom_set_withshadow.png")
const TEX_TERRAIN: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Terrain_32x32.png")

## Authoring TileSet custom data layer names (see `tools/build_room_tileset.gd`).
const DATA_TILE_TYPE: String = "tile_type" ## `TileType` enum value
const DATA_IS_DECAL: String = "is_decal" ## Non-blocking floor clutter drawn on top of the floor
const DATA_PASS_AXIS: String = "pass_axis" ## `PassAxis` enum value (directional chair row walkability)

# ==============================================================================
# Grid & Navigation State
# ==============================================================================

@export var grid_width: int = DEFAULT_WIDTH
@export var grid_height: int = DEFAULT_HEIGHT
@export var tile_size: int = TILE_SIZE

var astar: AStarGrid2D = AStarGrid2D.new()
## Built-in C++ `AStar2D` graph used for directional chair-row edges (`PassAxis.HORIZONTAL` / `VERTICAL`)
var astar_2d: AStar2D = AStar2D.new()
var _astar_2d_dirty: bool = true

## Logical tile storage: `Vector2i -> TileType`
var _tiles: Dictionary = {}
## Directional passability per cell (for rows of chairs): `Vector2i -> PassAxis`
var _cell_pass_axis: Dictionary = {}
## Non-blocking floor clutter decals (scattered papers, puddles, trash): `Vector2i -> { "texture": Texture2D, "region": Rect2 }`
var _floor_decals: Dictionary = {}
## Multi-cell / scene props (`RoomProp` nodes): `Array[Dictionary]`
## `{ "anchor": Vector2i, "texture": Texture2D, "region": Rect2, "tile_type": int, "footprint": Array[Vector2i], "fade_cells": Array[Vector2i] }`
## `anchor` = bottom-left cell of the sprite; `fade_cells` = sprite cells north of the footprint ("behind" zone).
var _props: Array[Dictionary] = []
## Footprint cell -> index into `_props` (these cells are rendered by their prop, not as per-cell tile props)
var _prop_cells: Dictionary = {}
## Prop indices currently faded to 45% opacity: `int -> true`
var faded_props: Dictionary = {}
## Explicit per-cell `WallPiece` scene overrides placed under `Props` or registered in code: `Vector2i -> Dictionary`
var _wall_piece_overrides: Dictionary = {}
## Persistent or temporary camera light sources: `Array[Dictionary]`
## `{ "cell": Vector2i, "radius": float, "cone_angle_deg": float }`
var _camera_sources: Array[Dictionary] = []

## Cached visual telemetry sets updated every tick/step for `_draw()`
var watched_enemy_cells: Dictionary = {} ## `Vector2i -> true` (1px crisp Red inner border + hazard hatching)
var player_lit_cells: Dictionary = {} ## `Vector2i -> true` (subtle Cyan border)
var heroine_lit_cells: Dictionary = {} ## `Vector2i -> true` (heroine's own 145° vision cone cells)
var aura_affected_cells: Dictionary = {} ## `Vector2i -> true` (walkable tiles inside `aura_scent_radius`)
var camera_lit_cells: Dictionary = {} ## `Vector2i -> true` (subtle Cyan recon tint)
var faded_pillar_cells: Dictionary = {} ## `Vector2i -> true` (45% opacity fade when unit or red border is behind)
## Active world-space cutaway fade lobes for `wall_cutaway.gdshader`:
## `{ "cell": Vector2i, "center_px": Vector2, "r_inner_px": float, "r_outer_px": float, "max_wall_row": int }`
var wall_fade_lobes: Array[Dictionary] = []
var intent_arrows: Array[Dictionary] = [] ## `{ "path": Array[Vector2i], "color": Color }`
var heroine_intent_cells: Array[Vector2i] = [] ## `[heroine_cell, step1]` (1-tile turn) or `[heroine_cell, step1, step2]` (2-tile turn)
var fog_echo_pings: Array[Dictionary] = [] ## `{ "cell": Vector2i, "color": Color, "label": String, "ttl": int }`
var active_enemy_cones: Array[Dictionary] = [] ## `{ "origin": Vector2, "poly": PackedVector2Array, "color": Color }`
var player_vision_poly: PackedVector2Array = PackedVector2Array()
var heroine_vision_poly: PackedVector2Array = PackedVector2Array()
var show_heroine_vision_cone: bool = false

## Current actor positions for rendering and occlusion checks
var protagonist_cell: Vector2i = Vector2i(2, 7)
var protagonist_facing: Vector2 = Vector2.RIGHT
var protagonist_subtile_offset: Vector2 = Vector2.ZERO
var heroine_cell: Vector2i = Vector2i(1, 7)
var heroine_facing: Vector2 = Vector2.RIGHT
var heroine_subtile_offset: Vector2 = Vector2.ZERO
var dash_target_cell: Vector2i = Vector2i(-1, -1)

## Animation phase (radian / seconds accumulator) for smooth Klei-style radar/scent waves
var anim_time: float = 0.0
var scent_pulse_burst_progress: float = 1.0 ## `0.0 -> 1.0` expanding wave triggered every 3 ticks


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	initialize_grid(grid_width, grid_height)


func _process(delta: float) -> void:
	anim_time += delta
	if scent_pulse_burst_progress < 1.0:
		scent_pulse_burst_progress = minf(1.0, scent_pulse_burst_progress + delta * 1.4)
	queue_redraw()


func trigger_scent_pulse_wave() -> void:
	scent_pulse_burst_progress = 0.0
	queue_redraw()


## Initializes an empty room with outer walls and configures `AStarGrid2D` (`DIAGONAL_MODE_NEVER`).
func initialize_grid(width: int, height: int) -> void:
	grid_width = maxi(4, width)
	grid_height = maxi(4, height)
	_tiles.clear()
	_cell_pass_axis.clear()
	_floor_decals.clear()
	_props.clear()
	_prop_cells.clear()
	faded_props.clear()
	_wall_piece_overrides.clear()
	_camera_sources.clear()
	_astar_2d_dirty = true
	watched_enemy_cells.clear()
	player_lit_cells.clear()
	heroine_lit_cells.clear()
	aura_affected_cells.clear()
	camera_lit_cells.clear()
	faded_pillar_cells.clear()
	wall_fade_lobes.clear()
	intent_arrows.clear()
	heroine_intent_cells.clear()
	fog_echo_pings.clear()
	active_enemy_cones.clear()
	player_vision_poly = PackedVector2Array()
	heroine_vision_poly = PackedVector2Array()
	show_heroine_vision_cone = false

	astar.region = Rect2i(0, 0, grid_width, grid_height)
	astar.cell_size = Vector2(tile_size, tile_size)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()

	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			var is_border: bool = (x == 0 or y == 0 or x == grid_width - 1 or y == grid_height - 1)
			set_tile_type(cell, TileType.WALL if is_border else TileType.FLOOR)

	queue_redraw()


## Builds a ready-to-play *Invisible, Inc.* graybox stealth room (`21x15` tiles)
## dressed with dark, slightly dirty abandoned office & bathroom pixel art assets.
func build_default_sandbox_room() -> void:
	initialize_grid(DEFAULT_WIDTH, DEFAULT_HEIGHT)

	# Tall Pillars & Tall Rusted Cabinets (`TallCabinet1x2.tscn`: `Rect2(15, 4, 1, 2)`)
	var pillars: Array[Vector2i] = [
		Vector2i(5, 4), Vector2i(5, 5),
		Vector2i(5, 9), Vector2i(5, 10),
		Vector2i(10, 4), Vector2i(10, 10),
		Vector2i(15, 4), Vector2i(15, 5),
		Vector2i(15, 9), Vector2i(15, 10),
	]
	for p_cell in pillars:
		register_prop(p_cell, TEX_FURNITURE, Rect2(15, 4, 1, 2), TileType.PILLAR, PassAxis.ALL, [Vector2i(0, 0)] as Array[Vector2i], true)

	# Waist-High Low_Cover Lockers (`LowLocker1x2.tscn`: `Rect2(10, 4, 1, 2)`)
	var low_covers: Array[Vector2i] = [
		Vector2i(8, 7), Vector2i(9, 7),
		Vector2i(12, 6), Vector2i(12, 8),
	]
	for lc_cell in low_covers:
		register_prop(lc_cell, TEX_FURNITURE, Rect2(10, 4, 1, 2), TileType.LOW_COVER, PassAxis.ALL, [Vector2i(0, 0)] as Array[Vector2i], false)

	# Contaminated Water Pool (Dirty bathroom puddle + glowing magenta miasma)
	set_tile_type(Vector2i(10, 12), TileType.CONTAMINATED_WATER)
	set_tile_type(Vector2i(11, 12), TileType.CONTAMINATED_WATER)

	# Non-blocking abandoned office floor clutter (scattered documents, broken clipboard, trash)
	_set_decal(Vector2i(4, 8), TEX_FURNITURE, Rect2(9 * 32, 9 * 32, 32, 32)) # Scattered papers 1
	_set_decal(Vector2i(11, 5), TEX_FURNITURE, Rect2(10 * 32, 9 * 32, 32, 32)) # Scattered papers 2
	_set_decal(Vector2i(13, 10), TEX_FURNITURE, Rect2(8 * 32, 9 * 32, 32, 32)) # Document sheet
	_set_decal(Vector2i(7, 11), TEX_FURNITURE, Rect2(10 * 32, 10 * 32, 32, 32)) # Folder / notes

	# Persistent Wall Camera on the East sector North wall (lights 7-tile radius, unlocks [F] Dash-Strike)
	add_wall_camera(Vector2i(14, 1), 7.0)
	queue_redraw()


## Builds the room from painted `TileMapLayer` authoring layers (`res://assets/tilesets/stealth_room_tileset.tres`).
## Layers are applied in order (e.g. ground first, props second); room size = bounding box of all painted cells.
## Each tile's custom data (`tile_type`, `variant`, `is_decal`) defines gameplay; its atlas art defines the look.
## Returns `false` (leaving the grid untouched) when nothing is painted.
## `props` are multi-cell `RoomProp` authoring nodes (same coordinate space as the layers); they are applied after
## the layers and also contribute to the room bounding box.
func load_from_tile_map_layers(layers: Array[TileMapLayer], props: Array[RoomProp] = []) -> bool:
	var bounds := Rect2i()
	var has_cells: bool = false
	for layer in layers:
		var used: Rect2i = layer.get_used_rect()
		if used.size == Vector2i.ZERO:
			continue
		bounds = used if not has_cells else bounds.merge(used)
		has_cells = true
	for prop in props:
		var anchor: Vector2i = prop.get_anchor_cell()
		var size_cells: Vector2i = prop.get_size_cells()
		var prop_rect := Rect2i(anchor.x, anchor.y - size_cells.y + 1, size_cells.x, size_cells.y)
		bounds = prop_rect if not has_cells else bounds.merge(prop_rect)
		has_cells = true
	if not has_cells:
		return false

	initialize_grid(bounds.size.x, bounds.size.y)
	for layer in layers:
		for painted_cell in layer.get_used_cells():
			_apply_painted_cell(layer, painted_cell, painted_cell - bounds.position)
	for prop in props:
		var anchor_cell: Vector2i = prop.get_anchor_cell() - bounds.position
		if prop is WallPieceScript:
			register_wall_piece_prop(anchor_cell, prop)
		else:
			register_prop(
				anchor_cell,
				prop.texture,
				prop.region,
				prop.tile_type,
				prop.pass_axis,
				prop.get_footprint_offsets(),
				prop.fade_when_occluding
			)
	queue_redraw()
	return true


## Registers a `WallPiece` prop scene (`res://scenes/combat/walls/*.tscn`) at `anchor`, marking its
## footprint cells as `TileType.WALL` and storing its composite child `Sprite2D`/`ColorRect` definition
## so `WallRenderer` renders this specific wall piece at `anchor`.
func register_wall_piece_prop(anchor: Vector2i, wall_piece: RoomProp) -> bool:
	if wall_piece == null or not is_in_bounds(anchor):
		return false
	for offset in wall_piece.get_footprint_offsets():
		var c: Vector2i = anchor + offset
		if is_in_bounds(c):
			set_tile_type(c, TileType.WALL, wall_piece.pass_axis as PassAxis)
	_wall_piece_overrides[anchor] = WallRenderer.extract_definition_from_node(wall_piece, wall_piece.scene_file_path)
	return true


## Overrides the `WallPiece` `.tscn` scene rendered at `cell` (and ensures `cell` is `TileType.WALL`).
func set_wall_piece_override(cell: Vector2i, scene_path: String) -> bool:
	if not is_in_bounds(cell) or scene_path.is_empty():
		return false
	set_tile_type(cell, TileType.WALL)
	var def: Dictionary = WallRenderer.get_wall_piece_definition(scene_path)
	if def.is_empty():
		return false
	_wall_piece_overrides[cell] = def
	return true


func get_wall_piece_override(cell: Vector2i) -> Dictionary:
	return _wall_piece_overrides.get(cell, {}) as Dictionary


## Registers one multi-cell prop. `anchor` = bottom-left cell of the sprite; `region` is in 32px grid cells
## (`col, row, width_cells, height_cells`); `footprint_offsets` are cells relative to `anchor` (`dy <= 0` is north)
## that block movement / sight per `tile_type` and `pass_axis`. Sprite cells outside the footprint stay walkable;
## for tall props (`TileType.PILLAR`) the ones north of the footprint become the fade zone.
## Returns the prop index, or `-1` if no footprint cell is inside the grid.
func register_prop(
	anchor: Vector2i,
	texture: Texture2D,
	region: Rect2,
	tile_type: int,
	pass_axis: int,
	footprint_offsets: Array[Vector2i],
	fade_enabled: bool = true
) -> int:
	var size_cells := Vector2i(
		maxi(1, roundi(region.size.x)),
		maxi(1, roundi(region.size.y))
	)
	var pixel_region := Rect2(region.position * float(tile_size), region.size * float(tile_size))
	var cells: Array[Vector2i] = []
	for offset in footprint_offsets:
		var c: Vector2i = anchor + offset
		if is_in_bounds(c) and not cells.has(c):
			cells.append(c)
	if cells.is_empty():
		return -1

	var index: int = _props.size()
	for c in cells:
		set_tile_type(c, tile_type as TileType, pass_axis as PassAxis)
		_prop_cells[c] = index

	var fade_cells: Array[Vector2i] = []
	if fade_enabled and tile_type == TileType.PILLAR:
		for dx in range(size_cells.x):
			var col: int = anchor.x + dx
			var base_row: int = -1000000
			for c in cells:
				if c.x == col:
					base_row = maxi(base_row, c.y)
			if base_row == -1000000:
				continue
			for row in range(anchor.y - size_cells.y + 1, base_row):
				var fade_cell := Vector2i(col, row)
				if is_in_bounds(fade_cell) and not cells.has(fade_cell):
					fade_cells.append(fade_cell)

	_props.append({
		"anchor": anchor,
		"texture": texture,
		"region": pixel_region,
		"tile_type": tile_type,
		"footprint": cells,
		"fade_cells": fade_cells,
	})
	_astar_2d_dirty = true
	return index


func get_props() -> Array[Dictionary]:
	return _props


## True when `cell` belongs to the footprint of a scene prop (rendered by the prop, not as a per-cell tile prop).
func is_cell_owned_by_prop(cell: Vector2i) -> bool:
	return _prop_cells.has(cell)


func get_prop_index_at(cell: Vector2i) -> int:
	return int(_prop_cells.get(cell, -1))


func _apply_painted_cell(layer: TileMapLayer, painted_cell: Vector2i, cell: Vector2i) -> void:
	var data: TileData = layer.get_cell_tile_data(painted_cell)
	if data == null:
		return
	var tile_type: TileType = int(data.get_custom_data(DATA_TILE_TYPE)) as TileType
	var pass_axis: PassAxis = PassAxis.ALL
	if layer.tile_set != null and layer.tile_set.get_custom_data_layer_by_name(DATA_PASS_AXIS) >= 0:
		pass_axis = int(data.get_custom_data(DATA_PASS_AXIS)) as PassAxis

	var atlas := layer.tile_set.get_source(layer.get_cell_source_id(painted_cell)) as TileSetAtlasSource
	var atlas_coords: Vector2i = layer.get_cell_atlas_coords(painted_cell)
	var sprite: Dictionary = {}
	if atlas != null and atlas.texture != null:
		var region: Rect2i = atlas.get_tile_texture_region(atlas_coords)
		sprite = {"texture": atlas.texture, "region": Rect2(region)}
		if tile_type == TileType.FLOOR and atlas.texture == TEX_WALLS and atlas_coords != Vector2i(9, 1):
			tile_type = TileType.WALL

	if layer.tile_set != null and layer.tile_set.get_custom_data_layer_by_name(DATA_IS_DECAL) >= 0 and bool(data.get_custom_data(DATA_IS_DECAL)):
		if not sprite.is_empty():
			_floor_decals[cell] = sprite
		return
	set_tile_type(cell, tile_type, pass_axis)


func _set_decal(cell: Vector2i, texture: Texture2D, region: Rect2) -> void:
	_floor_decals[cell] = {"texture": texture, "region": region}


# ==============================================================================
# Tile Queries & Pathfinding (`AStarGrid2D` + Built-In `AStar2D` for Chair Rows)
# ==============================================================================

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < grid_width and cell.y < grid_height


func set_tile_type(cell: Vector2i, type: TileType, pass_axis: PassAxis = PassAxis.ALL) -> void:
	if not is_in_bounds(cell):
		return
	_tiles[cell] = type
	if pass_axis == PassAxis.ALL:
		_cell_pass_axis.erase(cell)
	else:
		_cell_pass_axis[cell] = pass_axis
	var is_solid: bool = (
		(type == TileType.WALL or type == TileType.PILLAR or type == TileType.LOW_COVER)
		and pass_axis == PassAxis.ALL
	)
	astar.set_point_solid(cell, is_solid)
	_astar_2d_dirty = true


func set_cell_pass_axis(cell: Vector2i, pass_axis: PassAxis) -> void:
	if not is_in_bounds(cell):
		return
	set_tile_type(cell, get_tile_type(cell), pass_axis)


func get_cell_pass_axis(cell: Vector2i) -> PassAxis:
	return _cell_pass_axis.get(cell, PassAxis.ALL) as PassAxis


func get_tile_type(cell: Vector2i) -> TileType:
	if not is_in_bounds(cell):
		return TileType.WALL
	return _tiles.get(cell, TileType.FLOOR) as TileType


func is_walkable(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	return not astar.is_point_solid(cell)


## Checks whether an actor can step cardinally from `from_cell` to `to_cell`, enforcing both
## standard tile walkability and directional chair row constraints (`PassAxis.HORIZONTAL` / `PassAxis.VERTICAL`).
func can_move_between(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if not is_in_bounds(from_cell) or not is_walkable(to_cell):
		return false
	var delta: Vector2i = to_cell - from_cell
	if absi(delta.x) + absi(delta.y) != 1:
		return false
	var from_axis: PassAxis = get_cell_pass_axis(from_cell)
	var to_axis: PassAxis = get_cell_pass_axis(to_cell)
	if (from_axis == PassAxis.HORIZONTAL or to_axis == PassAxis.HORIZONTAL) and delta.y != 0:
		return false
	if (from_axis == PassAxis.VERTICAL or to_axis == PassAxis.VERTICAL) and delta.x != 0:
		return false
	return true


func is_cardinal_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


func grid_distance(a: Vector2i, b: Vector2i) -> float:
	return Vector2(a).distance_to(Vector2(b))


func manhattan_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func cell_to_world_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * tile_size + tile_size * 0.5, cell.y * tile_size + tile_size * 0.5)


func _cell_to_astar_id(cell: Vector2i) -> int:
	return cell.y * grid_width + cell.x


## Rebuilds Godot's built-in C++ `AStar2D` graph (`astar_2d`), connecting adjacent walkable cells
## ONLY when `can_move_between(cell, neighbor)` is allowed (respecting horizontal/vertical chair rows).
func _ensure_astar_2d_graph() -> void:
	if not _astar_2d_dirty:
		return
	_astar_2d_dirty = false
	astar_2d.clear()

	for y in range(grid_height):
		for x in range(grid_width):
			var c := Vector2i(x, y)
			if is_walkable(c):
				astar_2d.add_point(_cell_to_astar_id(c), Vector2(c))

	for y in range(grid_height):
		for x in range(grid_width):
			var c := Vector2i(x, y)
			if not is_walkable(c):
				continue
			for dir: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var next: Vector2i = c + dir
				if can_move_between(c, next):
					astar_2d.connect_points(_cell_to_astar_id(c), _cell_to_astar_id(next), true)


func get_grid_path(from_cell: Vector2i, to_cell: Vector2i, allow_partial: bool = true) -> Array[Vector2i]:
	if not is_in_bounds(from_cell) or not is_in_bounds(to_cell):
		return []
	if not _cell_pass_axis.is_empty():
		return _get_astar_2d_path(from_cell, to_cell, {}, {}, 1.0, allow_partial)
	return astar.get_id_path(from_cell, to_cell, allow_partial)


## Computes a cardinal path from `from_cell` to `to_cell` while temporarily marking `solid_cells`
## (e.g. enemy cells) as impassable and assigning higher traversal weight (`avoid_weight`) to
## `avoid_cells` (e.g. tiles cardinal-adjacent to enemies) so companion AI skirts around danger.
func get_grid_path_avoiding(
	from_cell: Vector2i,
	to_cell: Vector2i,
	solid_cells: Dictionary = {},
	avoid_cells: Dictionary = {},
	avoid_weight: float = 12.0,
	allow_partial: bool = true
) -> Array[Vector2i]:
	if not is_in_bounds(from_cell) or not is_in_bounds(to_cell):
		return []
	if not _cell_pass_axis.is_empty():
		return _get_astar_2d_path(from_cell, to_cell, solid_cells, avoid_cells, avoid_weight, allow_partial)

	var temp_solids: Array[Vector2i] = []
	for raw_c in solid_cells.keys():
		var c: Vector2i = raw_c as Vector2i
		if c != from_cell and c != to_cell and is_in_bounds(c) and not astar.is_point_solid(c):
			astar.set_point_solid(c, true)
			temp_solids.append(c)

	var temp_weights: Array[Vector2i] = []
	for raw_ac in avoid_cells.keys():
		var ac: Vector2i = raw_ac as Vector2i
		if ac != from_cell and ac != to_cell and is_in_bounds(ac) and not astar.is_point_solid(ac):
			astar.set_point_weight_scale(ac, avoid_weight)
			temp_weights.append(ac)

	var path: Array[Vector2i] = astar.get_id_path(from_cell, to_cell, allow_partial)

	for ac in temp_weights:
		astar.set_point_weight_scale(ac, 1.0)
	for c in temp_solids:
		astar.set_point_solid(c, false)

	return path


func _get_astar_2d_path(
	from_cell: Vector2i,
	to_cell: Vector2i,
	solid_cells: Dictionary,
	avoid_cells: Dictionary,
	avoid_weight: float,
	allow_partial: bool
) -> Array[Vector2i]:
	_ensure_astar_2d_graph()
	var from_id: int = _cell_to_astar_id(from_cell)
	var to_id: int = _cell_to_astar_id(to_cell)
	if not astar_2d.has_point(from_id) or not astar_2d.has_point(to_id):
		return []

	var temp_disabled: Array[int] = []
	for raw_c in solid_cells.keys():
		var c: Vector2i = raw_c as Vector2i
		var pid: int = _cell_to_astar_id(c)
		if c != from_cell and c != to_cell and astar_2d.has_point(pid) and not astar_2d.is_point_disabled(pid):
			astar_2d.set_point_disabled(pid, true)
			temp_disabled.append(pid)

	var temp_weighted: Array[int] = []
	for raw_ac in avoid_cells.keys():
		var ac: Vector2i = raw_ac as Vector2i
		var pid: int = _cell_to_astar_id(ac)
		if ac != from_cell and ac != to_cell and astar_2d.has_point(pid) and not astar_2d.is_point_disabled(pid):
			astar_2d.set_point_weight_scale(pid, avoid_weight)
			temp_weighted.append(pid)

	var raw_pts: PackedVector2Array = astar_2d.get_point_path(from_id, to_id, allow_partial)

	for pid in temp_weighted:
		astar_2d.set_point_weight_scale(pid, 1.0)
	for pid in temp_disabled:
		astar_2d.set_point_disabled(pid, false)

	var result: Array[Vector2i] = []
	for pt: Vector2 in raw_pts:
		result.append(Vector2i(roundi(pt.x), roundi(pt.y)))
	return result


func is_adjacent_to_cover(cell: Vector2i) -> bool:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d in dirs:
		var neighbor: Vector2i = cell + d
		var t: TileType = get_tile_type(neighbor)
		if t == TileType.WALL or t == TileType.PILLAR or t == TileType.LOW_COVER:
			return true
	return false


func is_adjacent_to_low_cover(cell: Vector2i) -> bool:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d in dirs:
		if get_tile_type(cell + d) == TileType.LOW_COVER:
			return true
	return false


# ==============================================================================
# Vision Cones (`145°`), Raycast Line-of-Sight & Low-Cover Occlusion (Section 5.2)
# ==============================================================================

func is_cell_in_vision_cone(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	target_cell: Vector2i,
	max_range_tiles: float,
	cone_angle_deg: float = 145.0,
	viewer_is_crouching: bool = false,
	target_is_crouching: bool = false
) -> bool:
	if not is_in_bounds(origin_cell) or not is_in_bounds(target_cell):
		return false
	if origin_cell == target_cell:
		return true

	var delta: Vector2 = Vector2(target_cell - origin_cell)
	var dist: float = delta.length()
	if dist > max_range_tiles + 0.001:
		return false

	var forward: Vector2 = facing_dir.normalized()
	if forward.length_squared() > 0.001:
		var cos_half_angle: float = cos(deg_to_rad(cone_angle_deg * 0.5))
		var dot_val: float = forward.dot(delta.normalized())
		if dot_val < cos_half_angle - 0.0001:
			return false

	return has_line_of_sight(origin_cell, target_cell, viewer_is_crouching, target_is_crouching)


func has_line_of_sight(
	origin_cell: Vector2i,
	target_cell: Vector2i,
	viewer_is_crouching: bool = false,
	target_is_crouching: bool = false
) -> bool:
	if origin_cell == target_cell:
		return true

	var start_pos: Vector2 = Vector2(origin_cell) + Vector2(0.5, 0.5)
	var end_pos: Vector2 = Vector2(target_cell) + Vector2(0.5, 0.5)
	var total_dist: float = start_pos.distance_to(end_pos)
	var steps: int = maxi(1, int(ceilf(total_dist * 4.0)))

	for i in range(1, steps):
		var t: float = float(i) / float(steps)
		var sample_pos: Vector2 = start_pos.lerp(end_pos, t)
		var cell := Vector2i(int(floorf(sample_pos.x)), int(floorf(sample_pos.y)))
		if cell == origin_cell or cell == target_cell:
			continue
		var tile_type: TileType = get_tile_type(cell)
		if tile_type == TileType.WALL or tile_type == TileType.PILLAR:
			return false
		if tile_type == TileType.LOW_COVER and (viewer_is_crouching or target_is_crouching):
			return false

	return true


func compute_cone_cells(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float = 145.0,
	viewer_is_crouching: bool = false
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var r_ceil: int = int(ceilf(max_range_tiles))
	for dy in range(-r_ceil, r_ceil + 1):
		for dx in range(-r_ceil, r_ceil + 1):
			var c := origin_cell + Vector2i(dx, dy)
			if not is_in_bounds(c) or not is_walkable(c):
				continue
			if is_cell_in_vision_cone(
				origin_cell,
				facing_dir,
				c,
				max_range_tiles,
				cone_angle_deg,
				viewer_is_crouching,
				false
			):
				result.append(c)
	return result


func compute_smooth_vision_fan_polygon(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float = 145.0,
	viewer_is_crouching: bool = false,
	ray_count: int = 48
) -> PackedVector2Array:
	var poly := PackedVector2Array()
	var origin_px: Vector2 = cell_to_world_center(origin_cell)
	poly.append(origin_px)

	var base_angle: float = facing_dir.angle() if facing_dir.length_squared() > 0.01 else 0.0
	var half_rad: float = deg_to_rad(cone_angle_deg * 0.5)
	var max_dist_px: float = max_range_tiles * float(tile_size)
	var step_px: float = 4.0

	for i in range(ray_count + 1):
		var ratio: float = float(i) / float(ray_count)
		var ang: float = base_angle - half_rad + ratio * (half_rad * 2.0)
		var dir := Vector2.from_angle(ang)
		var hit_px: Vector2 = origin_px + dir * max_dist_px
		var d: float = step_px
		while d <= max_dist_px:
			var sample_px: Vector2 = origin_px + dir * d
			var sample_cell := Vector2i(
				int(floorf(sample_px.x / float(tile_size))),
				int(floorf(sample_px.y / float(tile_size)))
			)
			if sample_cell != origin_cell:
				var t: TileType = get_tile_type(sample_cell)
				if t == TileType.WALL or t == TileType.PILLAR or (t == TileType.LOW_COVER and viewer_is_crouching):
					hit_px = sample_px
					break
			d += step_px
		poly.append(hit_px)

	return poly


# ==============================================================================
# Persistent Wall Cameras & Fog Echo Pings
# ==============================================================================

## Mounts a camera onto a wall (`cell` may be the `TileType.WALL` cell itself or the adjacent playable floor cell).
## Places both the camera art and the logical light center `6.0px` outside the wall face, inside `playable_cell`.
## `cone_angle_deg` defaults to `360.0` (current omnidirectional circle) and supports `< 360.0` for future vision cones.
func add_wall_camera(
	cell: Vector2i,
	radius_tiles: float = 7.0,
	facing: Vector2i = Vector2i.ZERO,
	cone_angle_deg: float = 360.0
) -> Dictionary:
	var mount: Dictionary = _resolve_wall_camera_mount(cell, facing)
	mount["radius"] = radius_tiles
	mount["cone_angle_deg"] = cone_angle_deg
	_camera_sources.append(mount)
	_rebuild_camera_lit_cells()
	return mount


func _resolve_wall_camera_mount(cell: Vector2i, facing: Vector2i = Vector2i.ZERO) -> Dictionary:
	var wall_cell: Vector2i = cell
	var playable_cell: Vector2i = cell
	var resolved_facing: Vector2i = facing
	var cardinals: Array[Vector2i] = [Vector2i.DOWN, Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT]

	if get_tile_type(cell) == TileType.WALL:
		if resolved_facing != Vector2i.ZERO and is_in_bounds(cell + resolved_facing) and is_walkable(cell + resolved_facing):
			playable_cell = cell + resolved_facing
		else:
			resolved_facing = Vector2i.DOWN
			for dir in cardinals:
				var cand: Vector2i = cell + dir
				if is_in_bounds(cand) and is_walkable(cand):
					resolved_facing = dir
					playable_cell = cand
					break
	else:
		# `cell` is already a playable floor cell: snap the mounting bracket to an adjacent wall cell if one exists
		playable_cell = cell
		if resolved_facing != Vector2i.ZERO and get_tile_type(cell - resolved_facing) == TileType.WALL:
			wall_cell = cell - resolved_facing
		else:
			for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var adj_w: Vector2i = cell + dir
				if is_in_bounds(adj_w) and get_tile_type(adj_w) == TileType.WALL:
					wall_cell = adj_w
					resolved_facing = -dir
					break
			if resolved_facing == Vector2i.ZERO:
				resolved_facing = Vector2i.DOWN

	var edge_px: Vector2 = cell_to_world_center( playable_cell )
	var light_px: Vector2 = edge_px
	if wall_cell != playable_cell:
		edge_px = cell_to_world_center(wall_cell) + Vector2(resolved_facing) * (float(tile_size) * 0.5)
		light_px = edge_px + Vector2(resolved_facing) * 6.0

	return {
		"cell": playable_cell,
		"wall_cell": wall_cell,
		"playable_cell": playable_cell,
		"facing": resolved_facing,
		"mount_edge_px": edge_px,
		"light_origin_px": light_px,
	}


func get_camera_sources() -> Array[Dictionary]:
	return _camera_sources


func clear_cameras() -> void:
	_camera_sources.clear()
	camera_lit_cells.clear()


func is_cell_camera_lit(cell: Vector2i) -> bool:
	return camera_lit_cells.has(cell)


func _rebuild_camera_lit_cells() -> void:
	camera_lit_cells.clear()
	for cam in _camera_sources:
		var cam_cell: Vector2i = cam["playable_cell"] if cam.has("playable_cell") else (cam["cell"] as Vector2i)
		var light_px: Vector2 = cam["light_origin_px"] if cam.has("light_origin_px") else cell_to_world_center(cam_cell)
		var radius: float = float(cam["radius"])
		var cone_deg: float = float(cam.get("cone_angle_deg", 360.0))
		var facing_vec: Vector2 = Vector2(cam.get("facing", Vector2i.DOWN) as Vector2i).normalized()
		var cos_half_cone: float = cos(deg_to_rad(cone_deg * 0.5)) if cone_deg < 359.9 else -1.0
		var r_ceil: int = int(ceilf(radius)) + 1
		for dy in range(-r_ceil, r_ceil + 1):
			for dx in range(-r_ceil, r_ceil + 1):
				var c := cam_cell + Vector2i(dx, dy)
				if not is_in_bounds(c) or not is_walkable(c):
					continue
				var target_px: Vector2 = cell_to_world_center(c)
				var dist_tiles: float = light_px.distance_to(target_px) / float(tile_size)
				if dist_tiles > radius + 0.20:
					continue
				if cone_deg < 359.9 and c != cam_cell and facing_vec.length_squared() > 0.001:
					var ray_dir: Vector2 = (target_px - light_px).normalized()
					if facing_vec.dot(ray_dir) < cos_half_cone - 0.0001:
						continue
				if has_line_of_sight(cam_cell, c, false, false):
					camera_lit_cells[c] = true


func add_fog_echo_ping(cell: Vector2i, color: Color, label: String = "~", ttl_ticks: int = 2) -> void:
	fog_echo_pings.append({
		"cell": cell,
		"color": color,
		"label": label,
		"ttl": ttl_ticks,
	})
	queue_redraw()


func decay_fog_echo_pings() -> void:
	for i in range(fog_echo_pings.size() - 1, -1, -1):
		var ttl: int = int(fog_echo_pings[i]["ttl"]) - 1
		if ttl <= 0:
			fog_echo_pings.remove_at(i)
		else:
			fog_echo_pings[i]["ttl"] = ttl


## True when `cell` is a `TileType.WALL` that renders as a 2-tile-high + top-border wall structure
## (North perimeter wall and all interior horizontal/vertical walls).
func is_2tile_wall_cell(cell: Vector2i) -> bool:
	return WallRenderer.is_2tile_wall_cell(self, cell)


## Updates 45% opacity fading of tall furniture (`faded_props`) and builds variable-radius cutaway lobes
## (`wall_fade_lobes` + `faded_pillar_cells`) for walls:
## - Scene props (`register_prop`): fade when a detected character stands in ANY of their `fade_cells`.
## - Walls (`TileType.WALL`) & non-prop pillars: fade smoothly via `wall_cutaway.gdshader` when a character
##   (protagonist, heroine, detected enemy), active movement/patrol intent path waypoint, or camera is
##   behind (`source_cell.y < wall.y`) or right next to the back/side (`source_cell.y == wall.y`, `abs(dx) == 1`) of the wall.
## - Characters standing IN FRONT (South, `source_cell.y > wall.y`) NEVER trigger wall fade.
func update_pillar_occlusion(occupied_cells: Array[Vector2i]) -> void:
	faded_pillar_cells.clear()
	faded_props.clear()
	wall_fade_lobes.clear()

	var occupied_map: Dictionary = {}
	for oc: Vector2i in occupied_cells:
		occupied_map[oc] = true
	for ping: Dictionary in fog_echo_pings:
		if ping.has("cell"):
			occupied_map[ping["cell"] as Vector2i] = true

	for prop_index in range(_props.size()):
		for fade_cell: Vector2i in (_props[prop_index]["fade_cells"] as Array[Vector2i]):
			if occupied_map.has(fade_cell):
				faded_props[prop_index] = true
				for fc: Vector2i in (_props[prop_index]["footprint"] as Array[Vector2i]):
					faded_pillar_cells[fc] = true
				break

	# 1. Character & Ping Fade Lobes (`r_inner = 26px`, `r_outer = 58px` for player/heroine; `24px..54px` for enemies/pings)
	for oc_key in occupied_map.keys():
		var oc_cell: Vector2i = oc_key as Vector2i
		var is_friendly: bool = (oc_cell == protagonist_cell or oc_cell == heroine_cell)
		wall_fade_lobes.append({
			"cell": oc_cell,
			"center_px": cell_to_world_center(oc_cell) + Vector2(0.0, -10.0),
			"r_inner_px": 26.0 if is_friendly else 24.0,
			"r_outer_px": 58.0 if is_friendly else 54.0,
			"max_wall_row": oc_cell.y,
		})

	# 2. Movement & Patrol Intent Path Waypoints (`r_inner = 16px`, `r_outer = 38px`)
	var waypoint_seen: Dictionary = occupied_map.duplicate()
	for hc: Vector2i in heroine_intent_cells:
		if not waypoint_seen.has(hc):
			waypoint_seen[hc] = true
			wall_fade_lobes.append({
				"cell": hc,
				"center_px": cell_to_world_center(hc) + Vector2(0.0, -6.0),
				"r_inner_px": 16.0,
				"r_outer_px": 38.0,
				"max_wall_row": hc.y,
			})
	for arrow: Dictionary in intent_arrows:
		if arrow.has("path"):
			for wp: Vector2i in (arrow["path"] as Array[Vector2i]):
				if not waypoint_seen.has(wp):
					waypoint_seen[wp] = true
					wall_fade_lobes.append({
						"cell": wp,
						"center_px": cell_to_world_center(wp) + Vector2(0.0, -6.0),
						"r_inner_px": 16.0,
						"r_outer_px": 38.0,
						"max_wall_row": wp.y,
					})

	# 3. Cameras Placed Behind a Wall (`r_inner = 32px`, `r_outer = 70px`)
	for cam: Dictionary in _camera_sources:
		var play_c: Vector2i = cam["playable_cell"] if cam.has("playable_cell") else (cam["cell"] as Vector2i)
		var light_px: Vector2 = cam["light_origin_px"] if cam.has("light_origin_px") else cell_to_world_center(play_c)
		wall_fade_lobes.append({
			"cell": play_c,
			"center_px": light_px + Vector2(0.0, -8.0),
			"r_inner_px": 32.0,
			"r_outer_px": 70.0,
			"max_wall_row": play_c.y,
		})

	# Mark logical `faded_pillar_cells` for any wall / non-prop pillar affected by an active fade lobe
	for cell_key in _tiles.keys():
		var c: Vector2i = cell_key as Vector2i
		if _prop_cells.has(c):
			continue
		var t: TileType = _tiles[c] as TileType
		if t != TileType.PILLAR and t != TileType.WALL:
			continue
		if t == TileType.PILLAR:
			if occupied_map.has(c + Vector2i(0, -1)):
				faded_pillar_cells[c] = true
			continue
		# `TileType.WALL`: fades when any trigger lobe is behind (`src.y < c.y`) or right next to the back/side (`src.y == c.y`, `abs(dx) == 1`),
		# and NEVER when the trigger is in front (`src.y > c.y`).
		var wall_overhang_px: Vector2 = cell_to_world_center(c) + Vector2(0.0, -10.0)
		for lobe: Dictionary in wall_fade_lobes:
			var max_row: int = int(lobe["max_wall_row"])
			if c.y < max_row:
				continue # Trigger is South (in front) of this wall -> never fade!
			var src_cell: Vector2i = lobe["cell"] as Vector2i
			var dx: int = absi(c.x - src_cell.x)
			var dy: int = c.y - src_cell.y # >= 0
			var dist_px: float = wall_overhang_px.distance_to(lobe["center_px"] as Vector2)
			if (dy == 1 and dx <= 1) or (dy == 0 and dx == 1) or (dy <= 2 and dist_px <= float(lobe["r_outer_px"])):
				faded_pillar_cells[c] = true
				break

# ==============================================================================
# Floor Plane & Klei (*Invisible, Inc.*) Tactical Ground Overlay Renderer
# (Vertical 3/4 Props & Characters are Y-Sorted together in StealthSandboxController!)
# ==============================================================================

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font

	# --------------------------------------------------------------------------
	# PASS 1: Office Floor Tiles `(9, 1)` from `Office_Walls_32x32.png` + Decals
	# --------------------------------------------------------------------------
	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			var rect := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
			var t: TileType = get_tile_type(cell)

			var is_lit_by_player: bool = player_lit_cells.has(cell) or heroine_lit_cells.has(cell)
			var is_lit_by_cam: bool = camera_lit_cells.has(cell)

			# Nocturnal lighting tint (dark blue-gray in fog, cool cyan-lit when in sight/camera)
			var tile_modulate := Color(0.38, 0.41, 0.52, 1.0)
			if is_lit_by_player:
				tile_modulate = Color(0.76, 0.84, 0.96, 1.0)
			elif is_lit_by_cam:
				tile_modulate = Color(0.62, 0.78, 0.90, 1.0)

			# Draw `(9, 1)` floor tile on walkable/interior cells, and dark wall foundation on `TileType.WALL` cells
			if t == TileType.WALL:
				draw_rect(rect, Color("#0E1017"), true)
			elif TEX_WALLS != null:
				draw_texture_rect_region(
					TEX_WALLS,
					rect,
					Rect2(9 * 32, 1 * 32, 32, 32),
					tile_modulate
				)
			else:
				draw_rect(rect, Color("#151821"), true)

			# Non-blocking floor clutter (scattered papers, folders)
			if _floor_decals.has(cell):
				var decal: Dictionary = _floor_decals[cell]
				draw_texture_rect_region(decal["texture"] as Texture2D, rect, decal["region"] as Rect2, tile_modulate)

			# Subtle Klei tactical grid hairlines + intersection "+" ticks
			draw_rect(rect, Color(0.55, 0.70, 0.90, 0.08), false, 1.0)
			draw_line(rect.position + Vector2(-2, 0), rect.position + Vector2(2, 0), Color(0.55, 0.70, 0.90, 0.18), 1.0)
			draw_line(rect.position + Vector2(0, -2), rect.position + Vector2(0, 2), Color(0.55, 0.70, 0.90, 0.18), 1.0)

			# Contaminated water hazard (dirty puddle sprite + glowing magenta miasma ripples)
			if t == TileType.CONTAMINATED_WATER:
				var water_rect := rect.grow(-1.0)
				draw_rect(water_rect, Color(0.68, 0.0, 0.86, 0.30), true)
				if TEX_BATHROOM != null:
					draw_texture_rect_region(
						TEX_BATHROOM,
						rect,
						Rect2(6 * 32, 5 * 32, 32, 32),
						Color(0.88, 0.25, 1.0, 0.85)
					)
				draw_rect(water_rect, Color("#D500F9"), false, 1.0)
				var ripple_r: float = 4.0 + 5.0 * (0.5 + 0.5 * sin(anim_time * 3.0 + float(x + y)))
				draw_arc(cell_to_world_center(cell), ripple_r, 0.0, TAU, 16, Color(1.0, 0.45, 1.0, 0.60), 1.0)

			# Camera recon grid corner brackets
			if is_lit_by_cam and is_walkable(cell):
				draw_corner_brackets(rect.grow(-2.0), 4.0, Color(0.0, 0.90, 1.0, 0.28), 1.0)

	# --------------------------------------------------------------------------
	# PASS 2: Layer 1 Smooth Analog 145° Vision Fans (Projected on Floor Plane!)
	# --------------------------------------------------------------------------
	if player_vision_poly.size() >= 3:
		draw_colored_polygon(player_vision_poly, Color(0.0, 0.90, 1.0, 0.09))
		draw_polyline(player_vision_poly, Color(0.0, 0.90, 1.0, 0.28), 1.0)

	if show_heroine_vision_cone and heroine_vision_poly.size() >= 3:
		draw_colored_polygon(heroine_vision_poly, Color(0.95, 0.55, 0.85, 0.08))
		draw_polyline(heroine_vision_poly, Color(0.98, 0.62, 0.88, 0.30), 1.0)

	for cone_info in active_enemy_cones:
		var poly: PackedVector2Array = cone_info["poly"]
		var base_col: Color = cone_info["color"]
		if poly.size() >= 3:
			draw_colored_polygon(poly, Color(base_col.r, base_col.g, base_col.b, 0.14))
			draw_polyline(poly, Color(base_col.r, base_col.g, base_col.b, 0.50), 1.2)

	# --------------------------------------------------------------------------
	# PASS 3: Layer 2 Discrete Grid Precision (*Invisible, Inc.* Red Tile Borders & Hatching)
	# --------------------------------------------------------------------------
	for cell_key in watched_enemy_cells.keys():
		var c: Vector2i = cell_key as Vector2i
		var rect := Rect2(c.x * tile_size, c.y * tile_size, tile_size, tile_size)
		var inner := rect.grow(-2.0)
		draw_rect(inner, Color(1.0, 0.12, 0.20, 0.20), true)
		_draw_hazard_hatching(inner, Color(1.0, 0.22, 0.30, 0.34))
		draw_rect(inner, Color("#FF2A3C"), false, 1.5)
		draw_corner_brackets(inner.grow(-1.5), 4.0, Color(1.0, 0.60, 0.65, 0.90), 1.2)

	# --------------------------------------------------------------------------
	# PASS 4: Heroine Mana Scent Ring (`aura_scent_radius`) — Static Pinkish Circle + Affected Tile Highlight
	# --------------------------------------------------------------------------
	var gs: Node = get_tree().root.get_node_or_null("GameState") if is_inside_tree() else null
	var aura_tiles: float = float(gs.get("aura_scent_radius")) if gs != null else 3.5
	if aura_tiles > 0.05:
		var pink_fill := Color(0.96, 0.44, 0.72, 0.10)
		var pink_tile_border := Color(0.98, 0.50, 0.78, 0.32)
		var pink_circle := Color(1.0, 0.52, 0.80, 0.72)

		# 1. Highlight every walkable tile affected by the aura so tile boundaries are 100% clear
		for aura_key in aura_affected_cells.keys():
			var ac: Vector2i = aura_key as Vector2i
			if watched_enemy_cells.has(ac):
				continue
			var a_rect := Rect2(ac.x * tile_size, ac.y * tile_size, tile_size, tile_size).grow(-1.5)
			draw_rect(a_rect, pink_fill, true)
			draw_rect(a_rect, pink_tile_border, false, 1.0)

		# 2. Simple static pinkish circle (no bouncing, no spinning segments, no wave bursts)
		var scent_px: float = aura_tiles * float(tile_size)
		var heroine_center: Vector2 = cell_to_world_center(heroine_cell) + heroine_subtile_offset
		draw_arc(heroine_center, scent_px, 0.0, TAU, 64, pink_circle, 1.6)

	# --------------------------------------------------------------------------
	# PASS 5: 3-Tick Dotted Patrol Intention Arrows & Heroine Next-Turn Step Preview (1 vs. 2 Tiles)
	# --------------------------------------------------------------------------
	if heroine_intent_cells.size() >= 2:
		var h_step_count: int = heroine_intent_cells.size() - 1
		var h_col := Color("#00E5FF") if h_step_count == 1 else Color("#72EFDD")
		for idx in range(1, heroine_intent_cells.size()):
			var step_c: Vector2i = heroine_intent_cells[idx]
			var step_rect := Rect2(step_c.x * tile_size, step_c.y * tile_size, tile_size, tile_size).grow(-3.0)
			draw_rect(step_rect, Color(h_col.r, h_col.g, h_col.b, 0.14), true)
			if idx == heroine_intent_cells.size() - 1:
				draw_corner_brackets(step_rect, 5.0, h_col, 1.5)
				if font != null:
					var tag_txt: String = "1T" if h_step_count == 1 else "2T>>"
					draw_string(font, step_rect.position + Vector2(2, 9), tag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, h_col)
		for i in range(heroine_intent_cells.size() - 1):
			var hp0: Vector2 = cell_to_world_center(heroine_intent_cells[i])
			var hp1: Vector2 = cell_to_world_center(heroine_intent_cells[i + 1])
			draw_dashed_line(hp0, hp1, h_col, 2.0, 3.5)
			draw_circle(hp1, 2.8, h_col)

	for arrow in intent_arrows:
		var path: Array = arrow["path"]
		var col: Color = arrow["color"]
		for i in range(path.size() - 1):
			var p0: Vector2 = cell_to_world_center(path[i] as Vector2i)
			var p1: Vector2 = cell_to_world_center(path[i + 1] as Vector2i)
			draw_dashed_line(p0, p1, col, 2.0, 4.0)
			draw_circle(p1, 3.0, col)
			if i == path.size() - 2:
				var dir: Vector2 = (p1 - p0).normalized()
				var perp: Vector2 = Vector2(-dir.y, dir.x)
				var tip_poly := PackedVector2Array([
					p1 + dir * 3.0,
					p1 - dir * 6.0 + perp * 4.5,
					p1 - dir * 6.0 - perp * 4.5,
				])
				draw_colored_polygon(tip_poly, col)

	# --------------------------------------------------------------------------
	# PASS 6: Outer Perimeter Border Strips & Wall Floor Drop Shadows
	# (2-Tile-High Walls, Top Borders, Wall Cameras, Scene Props & Characters are Y-Sorted in StealthSandboxController!)
	# --------------------------------------------------------------------------
	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			if get_tile_type(cell) == TileType.WALL:
				var rect := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
				WallRenderer.draw_floor_shadow_and_perimeter_wall(self, cell, rect)

	# --------------------------------------------------------------------------
	# PASS 7: Fog Echo Pings (`~`) & `[F]` Dash-Strike Reticle
	# --------------------------------------------------------------------------
	for ping in fog_echo_pings:
		var p_center: Vector2 = cell_to_world_center(ping["cell"] as Vector2i)
		var p_col: Color = ping["color"]
		var ring_expand: float = 9.0 + 4.0 * (0.5 + 0.5 * sin(anim_time * 8.0))
		draw_arc(p_center, ring_expand, 0.0, TAU, 28, p_col, 2.0)
		draw_arc(p_center, ring_expand + 4.5, 0.0, TAU, 28, Color(p_col.r, p_col.g, p_col.b, 0.45), 1.2)
		if font != null:
			draw_string(font, p_center + Vector2(-4, 4), String(ping["label"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 11, p_col)

	if is_in_bounds(dash_target_cell):
		var d_rect := Rect2(dash_target_cell.x * tile_size + 1, dash_target_cell.y * tile_size + 1, tile_size - 2, tile_size - 2)
		draw_corner_brackets(d_rect, 7.0, Color("#00E5FF"), 2.0)
		if font != null:
			draw_string(font, d_rect.position + Vector2(3, 11), "[F] DASH", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#00E5FF"))


func _draw_hazard_hatching(rect: Rect2, col: Color) -> void:
	var step: float = 7.0
	var w: float = rect.size.x
	var h: float = rect.size.y
	var d: float = -h
	while d < w:
		var x0: float = clampf(d, 0.0, w)
		var y0: float = clampf(-d, 0.0, h)
		var x1: float = clampf(d + h, 0.0, w)
		var y1: float = clampf(h - (d + h - w), 0.0, h)
		draw_line(rect.position + Vector2(x0, y0), rect.position + Vector2(x1, y1), col, 1.0)
		d += step


func draw_corner_brackets(rect: Rect2, len_px: float, col: Color, width: float) -> void:
	var tl: Vector2 = rect.position
	var top_right := Vector2(rect.end.x, rect.position.y)
	var bl := Vector2(rect.position.x, rect.end.y)
	var br: Vector2 = rect.end

	draw_line(tl, tl + Vector2(len_px, 0), col, width)
	draw_line(tl, tl + Vector2(0, len_px), col, width)
	draw_line(top_right, top_right + Vector2(-len_px, 0), col, width)
	draw_line(top_right, top_right + Vector2(0, len_px), col, width)
	draw_line(bl, bl + Vector2(len_px, 0), col, width)
	draw_line(bl, bl + Vector2(0, -len_px), col, width)
	draw_line(br, br + Vector2(-len_px, 0), col, width)
	draw_line(br, br + Vector2(0, -len_px), col, width)


func _draw_segmented_ring(center: Vector2, radius: float, segments: int, angle_offset: float, col: Color) -> void:
	var step_ang: float = TAU / float(segments)
	for i in range(segments):
		var a0: float = angle_offset + float(i) * step_ang
		var a1: float = a0 + step_ang * 0.45
		draw_arc(center, radius, a0, a1, 4, col, 1.2)
