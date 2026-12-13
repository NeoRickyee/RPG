class_name WallAutotile
extends RefCounted
## Picks the wall piece scene for a wall cell from its neighbours. Every wall shape (runs, ends, corners,
## T-junctions, pillars, the outer perimeter) is an editable scene in `res://scenes/rooms/walls/`; this only
## chooses which one stands on a cell. `RoomBuilder` asks once per wall cell when the room is built.

enum Kind {
	HORIZONTAL_MIDDLE,
	HORIZONTAL_LEFT_END,
	HORIZONTAL_RIGHT_END,
	SINGLE_WIDE_FACING_SCREEN,
	VERTICAL_TOP,
	PERIMETER_SIDE,
	PERIMETER_SOUTH,
}

const SCENE_DIR: String = "res://scenes/rooms/walls/"

const PIECE_SCENES: Dictionary[StringName, String] = {
	&"pillar_1x1": SCENE_DIR + "WallPillar1x1.tscn",
	&"south_end_1x1": SCENE_DIR + "WallSouthEnd1x1.tscn",
	&"north_end_1x1": SCENE_DIR + "WallNorthEnd1x1.tscn",
	&"horiz_middle": SCENE_DIR + "WallHorizMiddle.tscn",
	&"horiz_left_end": SCENE_DIR + "WallHorizLeftEnd.tscn",
	&"horiz_right_end": SCENE_DIR + "WallHorizRightEnd.tscn",
	&"corner_bl": SCENE_DIR + "WallCornerBL.tscn",
	&"corner_br": SCENE_DIR + "WallCornerBR.tscn",
	&"t_junction_south": SCENE_DIR + "WallTJunctionSouth.tscn",
	&"block_south_left": SCENE_DIR + "WallBlockSouthLeft.tscn",
	&"block_south_right": SCENE_DIR + "WallBlockSouthRight.tscn",
	&"block_south_middle": SCENE_DIR + "WallBlockSouthMiddle.tscn",
	&"vert_middle": SCENE_DIR + "WallVertMiddle.tscn",
	&"corner_tl": SCENE_DIR + "WallCornerTL.tscn",
	&"corner_tr": SCENE_DIR + "WallCornerTR.tscn",
	&"t_junction_north": SCENE_DIR + "WallTJunctionNorth.tscn",
	&"vert_left_edge": SCENE_DIR + "WallVertLeftEdge.tscn",
	&"vert_right_edge": SCENE_DIR + "WallVertRightEdge.tscn",
	&"t_junction_east": SCENE_DIR + "WallTJunctionEast.tscn",
	&"t_junction_west": SCENE_DIR + "WallTJunctionWest.tscn",
	&"vert_interior_fill": SCENE_DIR + "WallVertInteriorFill.tscn",
	&"perimeter_north": SCENE_DIR + "WallPerimeterNorth.tscn",
	&"perimeter_south": SCENE_DIR + "WallPerimeterSouth.tscn",
	&"perimeter_corner_tl": SCENE_DIR + "WallPerimeterCornerTL.tscn",
	&"perimeter_corner_tr": SCENE_DIR + "WallPerimeterCornerTR.tscn",
	&"perimeter_corner_bl": SCENE_DIR + "WallPerimeterCornerBL.tscn",
	&"perimeter_corner_br": SCENE_DIR + "WallPerimeterCornerBR.tscn",
}


## What stands on one wall cell.
class Shape:
	var kind: Kind
	var piece_id: StringName
	## The row whose south edge is this wall's bottom line: its own row for a wall facing the screen, further
	## south for a cell inside a vertical run. The cutaway compares it with whoever stands behind.
	var anchor_row: int
	## False for the outer side walls and top corners, which never fade.
	var has_cutaway: bool = true

	func get_scene_path() -> String:
		return WallAutotile.PIECE_SCENES.get(piece_id, "")


static func has_wall(map: SimGridMap, cell: Vector2i) -> bool:
	return map.is_in_bounds(cell) and map.get_tile_type(cell) == SimGridMap.TileType.WALL


## The shape for the wall cell `cell`.
static func classify(map: SimGridMap, cell: Vector2i) -> Shape:
	var north: bool = has_wall(map, cell + Vector2i.UP)
	var south: bool = has_wall(map, cell + Vector2i.DOWN)
	var left: bool = has_wall(map, cell + Vector2i.LEFT)
	var right: bool = has_wall(map, cell + Vector2i.RIGHT)
	var north_left: bool = has_wall(map, cell + Vector2i(-1, -1))
	var north_right: bool = has_wall(map, cell + Vector2i(1, -1))
	var south_left: bool = has_wall(map, cell + Vector2i(-1, 1))
	var south_right: bool = has_wall(map, cell + Vector2i(1, 1))
	var on_west_edge: bool = cell.x <= 0
	var on_east_edge: bool = cell.x >= map.width - 1

	var shape := Shape.new()
	shape.anchor_row = cell.y
	if cell.y >= map.height - 1:
		shape.kind = Kind.PERIMETER_SOUTH
		if on_west_edge and north and right:
			shape.piece_id = &"perimeter_corner_bl"
		elif on_east_edge and north and left:
			shape.piece_id = &"perimeter_corner_br"
		elif north and not north_left and not north_right:
			shape.piece_id = &"t_junction_south"
		elif north:
			shape.piece_id = &"block_south_middle"
		else:
			shape.piece_id = &"perimeter_south"
	elif cell.y == 0 and not north and south and ((on_west_edge and right) or (on_east_edge and left)):
		shape.kind = Kind.VERTICAL_TOP
		shape.piece_id = &"perimeter_corner_tl" if on_west_edge else &"perimeter_corner_tr"
		shape.has_cutaway = false
	elif on_west_edge and north and south:
		shape.kind = Kind.PERIMETER_SIDE
		shape.piece_id = &"vert_right_edge" if (not right or (north_right and south_right)) else &"t_junction_east"
		shape.has_cutaway = false
	elif on_east_edge and north and south:
		shape.kind = Kind.PERIMETER_SIDE
		shape.piece_id = &"vert_left_edge" if (not left or (north_left and south_left)) else &"t_junction_west"
		shape.has_cutaway = false
	elif south:
		shape.kind = Kind.VERTICAL_TOP
		shape.anchor_row = mini(cell.y + 2, _southmost_wall_row(map, cell))
		if not north and cell.y > 0:
			if not left and not right:
				shape.piece_id = &"north_end_1x1"
			elif not left:
				shape.piece_id = &"corner_tl"
			elif not right:
				shape.piece_id = &"corner_tr"
			else:
				shape.piece_id = &"t_junction_north"
		elif not left and not right:
			shape.piece_id = &"vert_middle"
		elif not left:
			shape.piece_id = &"vert_left_edge" if (north_right and south_right) else &"t_junction_east"
		elif not right:
			shape.piece_id = &"vert_right_edge" if (north_left and south_left) else &"t_junction_west"
		else:
			shape.piece_id = &"vert_interior_fill"
	elif not left and not right:
		shape.kind = Kind.SINGLE_WIDE_FACING_SCREEN
		shape.piece_id = &"south_end_1x1" if north else &"pillar_1x1"
	elif not left:
		shape.kind = Kind.HORIZONTAL_LEFT_END
		if not north:
			shape.piece_id = &"horiz_left_end"
		else:
			shape.piece_id = &"block_south_left" if north_right else &"corner_bl"
	elif not right:
		shape.kind = Kind.HORIZONTAL_RIGHT_END
		if not north:
			shape.piece_id = &"horiz_right_end"
		else:
			shape.piece_id = &"block_south_right" if north_left else &"corner_br"
	else:
		shape.kind = Kind.HORIZONTAL_MIDDLE
		if not north:
			shape.piece_id = &"perimeter_north" if cell.y == 0 else &"horiz_middle"
		elif not north_left and not north_right:
			shape.piece_id = &"t_junction_south"
		else:
			shape.piece_id = &"block_south_middle"
	return shape


## The last wall row of the unbroken column of walls running south from `cell`.
static func _southmost_wall_row(map: SimGridMap, cell: Vector2i) -> int:
	var y: int = cell.y
	while has_wall(map, Vector2i(cell.x, y + 1)):
		y += 1
	return y
