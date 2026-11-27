class_name SimGridMap
extends RefCounted
## Headless map model for combat: tile types, walkability, directional chair rows, cardinal pathfinding and the
## wall cameras. What can be seen from where is in `Sight`. No Node or rendering dependency.
## (Named `SimGridMap` because Godot already has a built-in `GridMap` class.)

enum TileType {
	FLOOR = 0,
	WALL = 1, ## Solid wall / border; blocks movement and all sight
	PILLAR = 2, ## Tall pillar or cabinet; blocks movement and all sight
	LOW_COVER = 3, ## Waist-high cover; blocks movement, never sight; hides a body standing against it from the far side
	CONTAMINATED_WATER = 4, ## Walkable floor hazard; contaminates the crystal on step
}

## Directional walkability for rows of chairs.
enum PassAxis {
	ALL = 0, ## Normal tile (solid if WALL/PILLAR/LOW_COVER; 4-way walkable otherwise)
	HORIZONTAL = 1, ## Walkable only through left/right steps
	VERTICAL = 2, ## Walkable only through up/down steps
}

const DEFAULT_WIDTH: int = 21
const DEFAULT_HEIGHT: int = 15

var width: int = DEFAULT_WIDTH
var height: int = DEFAULT_HEIGHT
## Share of a tile a vision shape must cover for the tile to count as seen (`vision_tile_min_coverage`).
var vision_min_coverage: float = 0.25
## Shapes `Sight.polygon` has built since a tile last changed. Only `Sight` reads or writes it.
var sight_cache: Dictionary[String, PackedVector2Array] = {}

var _tiles: Dictionary[Vector2i, int] = {}
var _cell_pass_axis: Dictionary[Vector2i, int] = {}
## One point per cell, joined wherever `can_move_between` allows a step. Rebuilt after a tile changes.
var _graph: AStar2D = AStar2D.new()
var _is_graph_stale: bool = true
var _cameras: Array[WallCamera] = []
var _camera_lit_cells: Dictionary[Vector2i, bool] = {}
var _is_camera_light_stale: bool = true


func _init(p_width: int = DEFAULT_WIDTH, p_height: int = DEFAULT_HEIGHT) -> void:
	initialize(p_width, p_height)


## Resets to an empty room with outer walls. Re-initializes in place so holders of this map stay valid.
func initialize(p_width: int, p_height: int) -> void:
	width = maxi(4, p_width)
	height = maxi(4, p_height)
	_tiles.clear()
	_cell_pass_axis.clear()
	_cameras.clear()
	for y in range(height):
		for x in range(width):
			var is_border: bool = (x == 0 or y == 0 or x == width - 1 or y == height - 1)
			set_tile_type(Vector2i(x, y), TileType.WALL if is_border else TileType.FLOOR)


## Builds a map from text rows, one character per cell, so a test can show the room it is about:
## `#` wall, `.` floor, `P` pillar (tall), `L` low cover, `~` contaminated water,
## `-` chair row passable left and right only, `|` chair row passable up and down only.
## Every row must have the same length. Nothing is added: draw the outer walls yourself.
static func from_rows(rows: Array[String]) -> SimGridMap:
	var row_width: int = rows[0].length() if not rows.is_empty() else 0
	var result := SimGridMap.new(row_width, rows.size())
	assert(result.width == row_width and result.height == rows.size(), "from_rows needs at least 4x4 cells")
	for y in range(rows.size()):
		assert(rows[y].length() == row_width, "from_rows: row %d has a different length" % y)
		for x in range(row_width):
			var cell := Vector2i(x, y)
			match rows[y][x]:
				"#":
					result.set_tile_type(cell, TileType.WALL)
				".":
					result.set_tile_type(cell, TileType.FLOOR)
				"P":
					result.set_tile_type(cell, TileType.PILLAR)
				"L":
					result.set_tile_type(cell, TileType.LOW_COVER)
				"~":
					result.set_tile_type(cell, TileType.CONTAMINATED_WATER)
				"-":
					result.set_tile_type(cell, TileType.LOW_COVER, PassAxis.HORIZONTAL)
				"|":
					result.set_tile_type(cell, TileType.LOW_COVER, PassAxis.VERTICAL)
				_:
					assert(false, "from_rows: unknown tile '%s' at %s" % [rows[y][x], cell])
	return result


# ==============================================================================
# Tiles
# ==============================================================================

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func set_tile_type(cell: Vector2i, type: TileType, pass_axis: PassAxis = PassAxis.ALL) -> void:
	if not is_in_bounds(cell):
		return
	_tiles[cell] = type
	if pass_axis == PassAxis.ALL:
		_cell_pass_axis.erase(cell)
	else:
		_cell_pass_axis[cell] = pass_axis
	_is_graph_stale = true
	_is_camera_light_stale = true
	sight_cache.clear()


func get_cell_pass_axis(cell: Vector2i) -> PassAxis:
	return _cell_pass_axis.get(cell, PassAxis.ALL) as PassAxis


func get_tile_type(cell: Vector2i) -> TileType:
	if not is_in_bounds(cell):
		return TileType.WALL
	return _tiles.get(cell, TileType.FLOOR) as TileType


func get_all_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	cells.assign(_tiles.keys())
	return cells


## A unit can stand here: floor or water, or a chair row (entered only along its axis).
func is_walkable(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	var type: TileType = get_tile_type(cell)
	return type == TileType.FLOOR or type == TileType.CONTAMINATED_WATER or _cell_pass_axis.has(cell)


## Sight stops at this cell: walls, pillars and the room's edge. Everyone sees over low cover.
func blocks_sight(cell: Vector2i) -> bool:
	var type: TileType = get_tile_type(cell)
	return type == TileType.WALL or type == TileType.PILLAR


func is_low_cover(cell: Vector2i) -> bool:
	return get_tile_type(cell) == TileType.LOW_COVER


## Checks a cardinal step, enforcing walkability and directional chair rows.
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


func grid_distance(a: Vector2i, b: Vector2i) -> float:
	return Vector2(a).distance_to(Vector2(b))


func manhattan_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


## Centre of `cell` in tile units.
func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell) + Vector2(0.5, 0.5)


func is_adjacent_to_cover(cell: Vector2i) -> bool:
	for d: Vector2i in Grid.CARDINALS:
		var t: TileType = get_tile_type(cell + d)
		if t == TileType.WALL or t == TileType.PILLAR or t == TileType.LOW_COVER:
			return true
	return false


func is_adjacent_to_low_cover(cell: Vector2i) -> bool:
	for d: Vector2i in Grid.CARDINALS:
		if is_low_cover(cell + d):
			return true
	return false


## Walkable cells within `radius_tiles` (Euclidean) of `center`.
func compute_radius_cells(center: Vector2i, radius_tiles: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var r_ceil: int = int(ceilf(radius_tiles))
	for dy in range(-r_ceil, r_ceil + 1):
		for dx in range(-r_ceil, r_ceil + 1):
			var c: Vector2i = center + Vector2i(dx, dy)
			if is_in_bounds(c) and is_walkable(c) and Grid.within(c, center, radius_tiles):
				result.append(c)
	return result


# ==============================================================================
# Pathfinding
# ==============================================================================

## Shortest cardinal path from `from_cell` to `to_cell`, both included. `solid_cells` are blocked for this
## search and each of `avoid_cells` costs `avoid_weight` steps to enter; neither applies to the two ends.
## With `allow_partial`, a goal that cannot be reached gives the path to the closest cell that can.
func get_grid_path(
	from_cell: Vector2i,
	to_cell: Vector2i,
	solid_cells: Dictionary[Vector2i, bool] = {},
	avoid_cells: Dictionary[Vector2i, bool] = {},
	avoid_weight: float = 12.0,
	allow_partial: bool = true
) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not is_in_bounds(from_cell) or not is_in_bounds(to_cell):
		return path
	_refresh_graph()
	var blocked: Array[int] = []
	for cell: Vector2i in solid_cells:
		if cell != from_cell and cell != to_cell and is_in_bounds(cell):
			_graph.set_point_disabled(_point_id(cell), true)
			blocked.append(_point_id(cell))
	var weighted: Array[int] = []
	for cell: Vector2i in avoid_cells:
		if cell != from_cell and cell != to_cell and is_in_bounds(cell):
			_graph.set_point_weight_scale(_point_id(cell), avoid_weight)
			weighted.append(_point_id(cell))

	for point: Vector2 in _graph.get_point_path(_point_id(from_cell), _point_id(to_cell), allow_partial):
		path.append(Vector2i(point))

	for id in weighted:
		_graph.set_point_weight_scale(id, 1.0)
	for id in blocked:
		_graph.set_point_disabled(id, false)
	return path


## A straight run between two cells is open: every tile the line between their centres crosses can be stood on,
## so no wall or prop is in the way (units are not). Where the line passes exactly through a corner, it is
## stopped only when the tiles on both sides of that corner block.
func has_clear_run(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	var cells: Array[Vector2i] = run_cells(from_cell, to_cell)
	for i in range(1, cells.size()):
		var cell: Vector2i = cells[i]
		var step: Vector2i = cell - cells[i - 1]
		if step.x != 0 and step.y != 0:
			# Through a corner: stopped only when both tiles beside it block.
			if not is_walkable(cells[i - 1] + Vector2i(step.x, 0)) and not is_walkable(cells[i - 1] + Vector2i(0, step.y)):
				return false
		if not is_walkable(cell):
			return false
	return true


## The tiles the straight line between two cell centres crosses, in order, both ends included. Where the line
## passes exactly through a corner it goes on diagonally, crossing neither tile beside the corner.
func run_cells(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	var span: Vector2i = (to_cell - from_cell).abs()
	var step: Vector2i = (to_cell - from_cell).sign()
	var cell: Vector2i = from_cell
	var cells: Array[Vector2i] = [cell]
	var done := Vector2i.ZERO
	while done.x < span.x or done.y < span.y:
		# Which tile edge the line reaches first: the next column (< 0), the next row (> 0), or both at a corner.
		var side: int = (1 + 2 * done.x) * span.y - (1 + 2 * done.y) * span.x
		if side == 0:
			cell += step
			done += Vector2i.ONE
		elif side < 0:
			cell.x += step.x
			done.x += 1
		else:
			cell.y += step.y
			done.y += 1
		cells.append(cell)
	return cells


## Shortest path from `from_cell` to the nearest of `goals` (cells that can be stood on), never entering
## `solid_cells`. `[from_cell]` when it is a goal itself, `[]` when none can be reached.
func find_path_to_nearest(
	from_cell: Vector2i, goals: Dictionary[Vector2i, bool], solid_cells: Dictionary[Vector2i, bool] = {}
) -> Array[Vector2i]:
	return _search(from_cell, func(cell: Vector2i) -> bool: return goals.has(cell), solid_cells)


## Shortest path from `from_cell` to the nearest cell outside `area` (fire, say), never entering `solid_cells`.
## `[]` when there is no way out.
func find_path_out_of(
	from_cell: Vector2i, area: Dictionary[Vector2i, bool], solid_cells: Dictionary[Vector2i, bool] = {}
) -> Array[Vector2i]:
	return _search(from_cell, func(cell: Vector2i) -> bool: return not area.has(cell), solid_cells)


## One breadth-first search outward from `from_cell`, so the first cell `is_goal` accepts is the nearest by steps.
func _search(from_cell: Vector2i, is_goal: Callable, solid_cells: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var came_from: Dictionary[Vector2i, Vector2i] = {from_cell: from_cell}
	var queue: Array[Vector2i] = [from_cell]
	var head: int = 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		if is_goal.call(cell):
			var path: Array[Vector2i] = [cell]
			while cell != from_cell:
				cell = came_from[cell]
				path.append(cell)
			path.reverse()
			return path
		for dir: Vector2i in Grid.CARDINALS:
			var next: Vector2i = cell + dir
			if not came_from.has(next) and not solid_cells.has(next) and can_move_between(cell, next):
				came_from[next] = cell
				queue.append(next)
	return []


func _point_id(cell: Vector2i) -> int:
	return cell.y * width + cell.x


func _refresh_graph() -> void:
	if not _is_graph_stale:
		return
	_is_graph_stale = false
	_graph.clear()
	for y in range(height):
		for x in range(width):
			_graph.add_point(_point_id(Vector2i(x, y)), Vector2(x, y))
	for y in range(height):
		for x in range(width):
			var cell := Vector2i(x, y)
			for dir: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				if is_walkable(cell) and can_move_between(cell, cell + dir):
					_graph.connect_points(_point_id(cell), _point_id(cell + dir))


# ==============================================================================
# Wall cameras
# ==============================================================================

## Mounts a camera. `cell` may be the wall cell itself or the floor cell in front of it.
## `cone_angle_deg` 360 lights a full circle; smaller values light a cone along `facing`.
func add_wall_camera(
	cell: Vector2i,
	radius_tiles: float,
	facing: Vector2i = Vector2i.ZERO,
	cone_angle_deg: float = 360.0
) -> WallCamera:
	var cam: WallCamera = WallCamera.mount(self, cell, facing, radius_tiles, cone_angle_deg)
	_cameras.append(cam)
	_is_camera_light_stale = true
	return cam


func get_cameras() -> Array[WallCamera]:
	return _cameras


## Sets the tile coverage rule (`vision_tile_min_coverage`); camera light follows it.
func set_vision_min_coverage(value: float) -> void:
	vision_min_coverage = value
	_is_camera_light_stale = true


## A camera lights the cell: its light shape covers at least `vision_min_coverage` of it (light comes from the
## lens), or it is the cell the camera hangs over.
func is_cell_camera_lit(cell: Vector2i) -> bool:
	if _is_camera_light_stale:
		_is_camera_light_stale = false
		_camera_lit_cells.clear()
		for cam in _cameras:
			for lit in Sight.covered_cells(self, cam.get_light_polygon(self)):
				_camera_lit_cells[lit] = true
			if is_walkable(cam.playable_cell):
				_camera_lit_cells[cam.playable_cell] = true
	return _camera_lit_cells.has(cell)
