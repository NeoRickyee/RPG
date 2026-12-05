class_name RoomBuilder
extends RefCounted
## Sets a painted room up once, before any combat: reads its painted children into a `SimGridMap` (through
## `RoomLoader`), gives the floor and everything upright the lit material, puts a wall piece scene on every wall
## cell and every prop and wall camera under the room's Y-sorted node, and adds the floor marks and the overlay.

const PROPS_NODE: String = "Props"
## Base tints; the lighting shader greys out whatever the light does not reach.
const FLOOR_TINT := Color(0.76, 0.84, 0.96)
const WALL_TINT := Color(0.72, 0.76, 0.88)
const PROP_TINT := Color(0.75, 0.80, 0.92)

var _room: RoomView


## Builds `room`. Returns false when nothing is painted.
static func build(room: RoomView, balance: BalanceConfig) -> bool:
	return RoomBuilder.new(room)._build(balance)


func _init(p_room: RoomView) -> void:
	_room = p_room


func _build(balance: BalanceConfig) -> bool:
	var layers: Array[TileMapLayer] = []
	for child in _room.get_children():
		if child is TileMapLayer:
			layers.append(child as TileMapLayer)
	var props_node := _room.get_node_or_null(PROPS_NODE) as Node2D
	var props: Array[RoomProp] = []
	if props_node != null:
		_collect(props_node, props, func(n: Node) -> bool: return n is RoomProp)
	var markers: Array[WallCameraMarker] = []
	_collect(_room, markers, func(n: Node) -> bool: return n is WallCameraMarker)
	var loaded: RoomLoader.Room = RoomLoader.load_room(layers, props, markers, balance.vision.wall_camera_radius_tiles)
	if loaded == null:
		return false
	var map: SimGridMap = loaded.map
	_room.map = map
	_room.cameras = loaded.cameras

	_room.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_room.floor_material.shader = RoomView.SHADER
	_room.floor_material.set_shader_parameter("sample_at_base", false)
	_room.upright_material.shader = RoomView.SHADER
	_room.upright_material.set_shader_parameter("sample_at_base", true)
	_room.vision_mask.name = "VisionMask"
	_room.add_child(_room.vision_mask)
	for material: ShaderMaterial in [_room.floor_material, _room.upright_material]:
		material.set_shader_parameter("light_mask", _room.vision_mask.get_texture())
		material.set_shader_parameter("grid_origin", Vector2.ZERO)
		material.set_shader_parameter("grid_size", Vector2(map.width, map.height) * Grid.TILE_PX)

	# The painted room moves so that map cell (0, 0) is at the origin.
	var shift: Vector2 = -Vector2(loaded.origin_cell) * Grid.TILE_PX
	for child in _room.get_children():
		if child is Node2D and child != props_node:
			(child as Node2D).position += shift # Layers, and whatever else is placed in the room (an `Encounter`)
	for layer in layers:
		layer.material = _room.floor_material
		layer.modulate = FLOOR_TINT
		for painted_cell in layer.get_used_cells():
			if RoomLoader.painted_tile_type(layer, painted_cell) == SimGridMap.TileType.WALL:
				layer.erase_cell(painted_cell) # The wall brush only marks the cell; a wall piece stands on it

	var floor_marks := FloorMarks.new()
	floor_marks.name = "FloorMarks"
	floor_marks.map = map
	floor_marks.material = _room.floor_material
	_room.add_child(floor_marks)
	_room.overlay.name = "Overlay"
	_room.add_child(_room.overlay)
	_room.sorted.name = "Sorted"
	_room.sorted.y_sort_enabled = true
	_room.add_child(_room.sorted)

	var hand_placed_walls: Dictionary[Vector2i, bool] = {}
	for prop in props:
		var anchor: Vector2i = prop.get_anchor_cell() - loaded.origin_cell
		if prop is WallPiece:
			hand_placed_walls[anchor] = true
			_add_wall_piece(prop as WallPiece, anchor)
		else:
			_add_prop(prop, anchor)
	for cell in map.get_all_cells():
		if map.get_tile_type(cell) == SimGridMap.TileType.WALL and not hand_placed_walls.has(cell):
			var scene := load(WallAutotile.classify(map, cell).get_scene_path()) as PackedScene
			if scene != null:
				_add_wall_piece(scene.instantiate() as WallPiece, cell)
	for camera in _room.cameras:
		var mount := WallCameraView.new(camera)
		_room.sorted.add_child(mount)
		_light(mount, mount.position.y, Grid.TILE_PX)
	return true


## Every node under `parent` (at any depth) that `wanted` accepts, in tree order.
func _collect(parent: Node, out: Array, wanted: Callable) -> void:
	for child in parent.get_children():
		if wanted.call(child):
			out.append(child)
		_collect(child, out, wanted)


func _add_prop(prop: RoomProp, anchor: Vector2i) -> void:
	_room.prop_anchors[prop] = anchor
	var rows: int = 1
	for offset in prop.get_footprint_offsets():
		rows = maxi(rows, 1 - offset.y)
	var sort_y: float = float(anchor.y + 1) * Grid.TILE_PX
	_add_sorted(prop, anchor, PROP_TINT)
	_light(prop, sort_y, float(rows) * Grid.TILE_PX)


func _add_wall_piece(piece: WallPiece, cell: Vector2i) -> void:
	var shape: WallAutotile.Shape = WallAutotile.classify(_room.map, cell)
	var sort_y: float = float(cell.y + 1) * Grid.TILE_PX
	_add_sorted(piece, cell, WALL_TINT)
	if shape.has_cutaway:
		_light(piece, sort_y, Grid.TILE_PX, float(shape.anchor_row + 1) * Grid.TILE_PX, sort_y - piece.baseboard_height_px)
	else:
		_light(piece, sort_y, Grid.TILE_PX)


## Puts a prop or wall piece under the Y-sorted node. Its own origin is the top of its anchor cell, but it sorts
## by the south edge of that cell, so it goes inside a holder that sits on that line.
func _add_sorted(piece: RoomProp, anchor: Vector2i, tint: Color) -> void:
	var holder := Node2D.new()
	holder.position = Vector2(float(anchor.x), float(anchor.y + 1)) * Grid.TILE_PX
	_room.sorted.add_child(holder)
	if piece.get_parent() != null:
		piece.get_parent().remove_child(piece)
	holder.add_child(piece)
	piece.position = Vector2(0.0, -Grid.TILE_PX)
	piece.modulate = Color(tint.r, tint.g, tint.b, piece.modulate.a)


## Gives an upright thing the shared lit material. `sort_y` is the south edge of its footprint and `depth_px`
## how far north the footprint reaches.
func _light(node: CanvasItem, sort_y: float, depth_px: float, cutaway_bottom_y: float = -1.0, cutaway_solid_y: float = 0.0) -> void:
	node.material = _room.upright_material
	RoomView.light_upright(node, sort_y - 1.0, depth_px - 2.0, cutaway_bottom_y, cutaway_solid_y)
