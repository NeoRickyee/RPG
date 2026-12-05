class_name RoomLoader
extends RefCounted
## Reads a painted room into a `SimGridMap`: `TileMapLayer`s painted with `stealth_room_tileset.tres` plus
## `RoomProp` scenes (furniture and hand-placed wall pieces), and hangs its `WallCameraMarker`s as `WallCamera`s. Each tile's custom data says what it is in the game;
## its art is only its look. This is the only place authoring nodes become game data.

## Custom data layers of the authoring TileSet (`tools/build_room_tileset.gd`).
const DATA_TILE_TYPE: String = "tile_type" ## `SimGridMap.TileType` value
const DATA_IS_DECAL: String = "is_decal" ## Floor clutter: art only
const DATA_PASS_AXIS: String = "pass_axis" ## `SimGridMap.PassAxis` value (directional chair rows)


## A loaded room.
class Room:
	var map: SimGridMap
	## The painted cell that became the map's `(0, 0)`: the top-left of everything painted.
	var origin_cell: Vector2i
	## Its wall cameras, hung on `map`. A combat in the room lights them (`RoomView.add_lights_to`).
	var cameras: Array[WallCamera] = []


## The room painted on `layers` (applied in order) and `props`, with a camera on each of `cameras` reaching
## `camera_radius_tiles` unless the marker sets its own. Its size is the bounding box of everything painted. Returns
## null when nothing is painted.
static func load_room(
	layers: Array[TileMapLayer],
	props: Array[RoomProp] = [],
	cameras: Array[WallCameraMarker] = [],
	camera_radius_tiles: float = 0.0
) -> Room:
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
		return null

	var room := Room.new()
	room.map = SimGridMap.new()
	room.map.initialize(bounds.size.x, bounds.size.y)
	room.origin_cell = bounds.position
	for layer in layers:
		for painted_cell in layer.get_used_cells():
			_apply_painted_cell(room.map, layer, painted_cell, painted_cell - bounds.position)
	for prop in props:
		apply_prop(room.map, prop, prop.get_anchor_cell() - bounds.position)
	for marker in cameras:
		room.cameras.append(WallCamera.mount(
			room.map,
			marker.get_cell() - bounds.position,
			marker.get_facing(),
			marker.get_radius_tiles(camera_radius_tiles),
			marker.cone_angle_deg
		))
	return room


## Marks the footprint of `prop`, standing with its anchor on `anchor_cell`, on the map. The other cells its art
## covers stay walkable. Returns false when no footprint cell is inside the map.
static func apply_prop(map: SimGridMap, prop: RoomProp, anchor_cell: Vector2i) -> bool:
	var placed: bool = false
	for offset in prop.get_footprint_offsets():
		var cell: Vector2i = anchor_cell + offset
		if map.is_in_bounds(cell):
			map.set_tile_type(cell, prop.tile_type as SimGridMap.TileType, prop.pass_axis as SimGridMap.PassAxis)
			placed = true
	return placed


## Whether the tile painted on `painted_cell` is art only (floor clutter).
static func is_decal(layer: TileMapLayer, painted_cell: Vector2i) -> bool:
	var data: TileData = layer.get_cell_tile_data(painted_cell)
	return data != null and _has_data(layer, DATA_IS_DECAL) and bool(data.get_custom_data(DATA_IS_DECAL))


## The tile type painted on `painted_cell` (`FLOOR` for an empty cell or a decal).
static func painted_tile_type(layer: TileMapLayer, painted_cell: Vector2i) -> SimGridMap.TileType:
	var data: TileData = layer.get_cell_tile_data(painted_cell)
	if data == null or is_decal(layer, painted_cell):
		return SimGridMap.TileType.FLOOR
	return int(data.get_custom_data(DATA_TILE_TYPE)) as SimGridMap.TileType


static func _apply_painted_cell(map: SimGridMap, layer: TileMapLayer, painted_cell: Vector2i, cell: Vector2i) -> void:
	var data: TileData = layer.get_cell_tile_data(painted_cell)
	if data == null or is_decal(layer, painted_cell):
		return
	var pass_axis: SimGridMap.PassAxis = SimGridMap.PassAxis.ALL
	if _has_data(layer, DATA_PASS_AXIS):
		pass_axis = int(data.get_custom_data(DATA_PASS_AXIS)) as SimGridMap.PassAxis
	map.set_tile_type(cell, painted_tile_type(layer, painted_cell), pass_axis)


static func _has_data(layer: TileMapLayer, data_name: String) -> bool:
	return layer.tile_set != null and layer.tile_set.get_custom_data_layer_by_name(data_name) >= 0
