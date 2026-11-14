class_name SimGridMap
extends RefCounted
## Headless map model for combat: tile types, walkability, directional chair rows, cardinal pathfinding,
## line of sight, vision cones and wall-camera light. No Node or rendering dependency.
## (Named `SimGridMap` because Godot already has a built-in `GridMap` class.)

enum TileType {
	FLOOR = 0,
	WALL = 1, ## Solid wall / border; blocks movement and all sight
	PILLAR = 2, ## Tall pillar or cabinet; blocks movement and all sight
	LOW_COVER = 3, ## Waist-high cover; blocks movement; blocks sight only when viewer or target crouches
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
## How far the camera lens sits in front of the wall face, in tiles. All positions here are in tile units
## (cell (x, y) spans x..x+1); views convert to pixels.
const CAMERA_LENS_OFFSET_TILES: float = 0.1875


## A wall-mounted camera and the floor it lights.
class WallCamera:
	var playable_cell: Vector2i ## Floor cell in front of the mount; light is traced from here
	var wall_cell: Vector2i ## Wall cell the bracket is fixed to (same as `playable_cell` when free-standing)
	var facing: Vector2i ## Direction from the wall into the room
	var radius_tiles: float
	var cone_angle_deg: float ## 360 = omnidirectional
	var mount_edge: Vector2 ## Wall face position (tile units)
	var light_origin: Vector2 ## Lens position (tile units); light is measured from here


var width: int = DEFAULT_WIDTH
var height: int = DEFAULT_HEIGHT

var astar: AStarGrid2D = AStarGrid2D.new()
## Built-in `AStar2D` graph used when directional chair rows exist.
var astar_2d: AStar2D = AStar2D.new()
var _astar_2d_dirty: bool = true

var _tiles: Dictionary[Vector2i, int] = {}
var _cell_pass_axis: Dictionary[Vector2i, int] = {}
var _cameras: Array[WallCamera] = []
## Floor cells lit by any wall camera.
var camera_lit_cells: Dictionary[Vector2i, bool] = {}
## Share of a tile a vision shape must cover for the tile to count as seen (`vision_tile_min_coverage`).
var vision_min_coverage: float = 0.25
## Vision shapes already computed since the tiles last changed (key -> PackedVector2Array).
var _vision_polygon_cache: Dictionary[String, PackedVector2Array] = {}


func _init(p_width: int = DEFAULT_WIDTH, p_height: int = DEFAULT_HEIGHT) -> void:
	initialize(p_width, p_height)


## Resets to an empty room with outer walls. Re-initializes in place so holders of this map stay valid.
func initialize(p_width: int, p_height: int) -> void:
	width = maxi(4, p_width)
	height = maxi(4, p_height)
	_tiles.clear()
	_cell_pass_axis.clear()
	_cameras.clear()
	camera_lit_cells.clear()
	_astar_2d_dirty = true

	astar.region = Rect2i(0, 0, width, height)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()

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
	var is_solid: bool = (
		(type == TileType.WALL or type == TileType.PILLAR or type == TileType.LOW_COVER)
		and pass_axis == PassAxis.ALL
	)
	astar.set_point_solid(cell, is_solid)
	_astar_2d_dirty = true
	_vision_polygon_cache.clear()


func set_cell_pass_axis(cell: Vector2i, pass_axis: PassAxis) -> void:
	if is_in_bounds(cell):
		set_tile_type(cell, get_tile_type(cell), pass_axis)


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


func is_walkable(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	return not astar.is_point_solid(cell)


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


func is_cardinal_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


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
		if get_tile_type(cell + d) == TileType.LOW_COVER:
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
# Pathfinding (`AStarGrid2D`, or `AStar2D` when chair rows exist)
# ==============================================================================

func _cell_to_astar_id(cell: Vector2i) -> int:
	return cell.y * width + cell.x


## Rebuilds the `AStar2D` graph, connecting neighbours only where `can_move_between` allows it.
func _ensure_astar_2d_graph() -> void:
	if not _astar_2d_dirty:
		return
	_astar_2d_dirty = false
	astar_2d.clear()
	for y in range(height):
		for x in range(width):
			var c := Vector2i(x, y)
			if is_walkable(c):
				astar_2d.add_point(_cell_to_astar_id(c), Vector2(c))
	for y in range(height):
		for x in range(width):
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


## Cardinal path that treats `solid_cells` as blocked and weights `avoid_cells` by `avoid_weight`.
func get_grid_path_avoiding(
	from_cell: Vector2i,
	to_cell: Vector2i,
	solid_cells: Dictionary[Vector2i, bool] = {},
	avoid_cells: Dictionary[Vector2i, bool] = {},
	avoid_weight: float = 12.0,
	allow_partial: bool = true
) -> Array[Vector2i]:
	if not is_in_bounds(from_cell) or not is_in_bounds(to_cell):
		return []
	if not _cell_pass_axis.is_empty():
		return _get_astar_2d_path(from_cell, to_cell, solid_cells, avoid_cells, avoid_weight, allow_partial)

	var temp_solids: Array[Vector2i] = []
	for c: Vector2i in solid_cells:
		if c != from_cell and c != to_cell and is_in_bounds(c) and not astar.is_point_solid(c):
			astar.set_point_solid(c, true)
			temp_solids.append(c)

	var temp_weights: Array[Vector2i] = []
	for ac: Vector2i in avoid_cells:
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
	solid_cells: Dictionary[Vector2i, bool],
	avoid_cells: Dictionary[Vector2i, bool],
	avoid_weight: float,
	allow_partial: bool
) -> Array[Vector2i]:
	_ensure_astar_2d_graph()
	var from_id: int = _cell_to_astar_id(from_cell)
	var to_id: int = _cell_to_astar_id(to_cell)
	if not astar_2d.has_point(from_id) or not astar_2d.has_point(to_id):
		return []

	var temp_disabled: Array[int] = []
	for c: Vector2i in solid_cells:
		var pid: int = _cell_to_astar_id(c)
		if c != from_cell and c != to_cell and astar_2d.has_point(pid) and not astar_2d.is_point_disabled(pid):
			astar_2d.set_point_disabled(pid, true)
			temp_disabled.append(pid)

	var temp_weighted: Array[int] = []
	for ac: Vector2i in avoid_cells:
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


## Shortest path from `from_cell` to the nearest walkable cell outside `area` (e.g. fire), avoiding
## `solid_cells`. Searches up to `max_radius` tiles out. Returns `[]` when there is no way out.
func find_exit_path(from_cell: Vector2i, area: Dictionary[Vector2i, bool], solid_cells: Dictionary[Vector2i, bool], max_radius: int = 4) -> Array[Vector2i]:
	var best_path: Array[Vector2i] = []
	var r: int = 1
	while best_path.is_empty() and r <= max_radius:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cand: Vector2i = from_cell + Vector2i(dx, dy)
				if area.has(cand) or solid_cells.has(cand) or not is_walkable(cand):
					continue
				var path: Array[Vector2i] = get_grid_path_avoiding(from_cell, cand, solid_cells, {}, 1.0, false)
				if path.size() >= 2 and (best_path.is_empty() or path.size() < best_path.size()):
					best_path = path
		r += 1
	return best_path


# ==============================================================================
# Line of Sight & Vision Cones
# ==============================================================================

## True when the viewer's vision shape covers at least `vision_min_coverage` of `target_cell`.
## Walls and pillars always block; low cover blocks when the viewer or the target is crouching.
func is_cell_in_vision_cone(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	target_cell: Vector2i,
	max_range_tiles: float,
	cone_angle_deg: float,
	viewer_is_crouching: bool,
	target_is_crouching: bool
) -> bool:
	if not is_in_bounds(origin_cell) or not is_in_bounds(target_cell):
		return false
	if origin_cell == target_cell:
		return true
	var origin: Vector2 = cell_center(origin_cell)
	if _distance_to_cell(origin, target_cell) > max_range_tiles:
		return false
	var poly: PackedVector2Array = get_vision_polygon(
		origin, facing_dir, max_range_tiles, cone_angle_deg, viewer_is_crouching or target_is_crouching
	)
	return cell_coverage(poly, target_cell) >= vision_min_coverage - 0.0001


## Samples the segment between cell centres. Walls and pillars always block; low cover blocks
## only when the viewer or the target is crouching.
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
	var steps: int = maxi(1, int(ceilf(start_pos.distance_to(end_pos) * 4.0)))
	for i in range(1, steps):
		var sample_pos: Vector2 = start_pos.lerp(end_pos, float(i) / float(steps))
		var cell := Vector2i(int(floorf(sample_pos.x)), int(floorf(sample_pos.y)))
		if cell == origin_cell or cell == target_cell:
			continue
		var tile_type: TileType = get_tile_type(cell)
		if tile_type == TileType.WALL or tile_type == TileType.PILLAR:
			return false
		if tile_type == TileType.LOW_COVER and (viewer_is_crouching or target_is_crouching):
			return false
	return true


## Walkable cells the viewer sees (each covered at least `vision_min_coverage` by its vision shape).
func compute_cone_cells(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float,
	viewer_is_crouching: bool
) -> Array[Vector2i]:
	var poly: PackedVector2Array = get_vision_polygon(
		cell_center(origin_cell), facing_dir, max_range_tiles, cone_angle_deg, viewer_is_crouching
	)
	var result: Array[Vector2i] = compute_covered_cells(poly)
	if is_in_bounds(origin_cell) and is_walkable(origin_cell) and not result.has(origin_cell):
		result.append(origin_cell)
	return result


## Walkable cells covered at least `vision_min_coverage` by `poly` (tile units).
func compute_covered_cells(poly: PackedVector2Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if poly.size() < 3:
		return result
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	for y in range(maxi(0, floori(bounds.position.y)), mini(height, ceili(bounds.end.y))):
		for x in range(maxi(0, floori(bounds.position.x)), mini(width, ceili(bounds.end.x))):
			var c := Vector2i(x, y)
			if is_walkable(c) and cell_coverage(poly, c) >= vision_min_coverage - 0.0001:
				result.append(c)
	return result


## Share (0..1) of `cell` inside `poly` (tile units).
func cell_coverage(poly: PackedVector2Array, cell: Vector2i) -> float:
	if poly.size() < 3:
		return 0.0
	var square := PackedVector2Array([
		Vector2(cell), Vector2(cell) + Vector2.RIGHT, Vector2(cell) + Vector2.ONE, Vector2(cell) + Vector2.DOWN,
	])
	var area: float = 0.0
	for piece in Geometry2D.intersect_polygons(poly, square):
		area += absf(_polygon_area(piece))
	return clampf(area, 0.0, 1.0)


## Exact visibility shape from `origin` (tile units): a cone of `cone_angle_deg` around `facing_dir`, or a full
## circle at 360, cut off at `max_range_tiles` and wherever sight is blocked. Walls and pillars block; low cover
## blocks when `low_cover_blocks`. With `into_blockers` each ray also crosses the first blocking tile it hits
## (for drawing light on the near side of walls and furniture; never for rules). Cached until the tiles change.
func get_vision_polygon(
	origin: Vector2,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float,
	low_cover_blocks: bool,
	into_blockers: bool = false
) -> PackedVector2Array:
	var full_circle: bool = cone_angle_deg >= 359.9 or facing_dir.length_squared() < 0.0001
	var facing_angle: float = 0.0 if full_circle else facing_dir.angle()
	var key: String = "%.4f,%.4f|%.4f|%.3f|%.2f|%s|%s" % [
		origin.x, origin.y, facing_angle, max_range_tiles, 360.0 if full_circle else cone_angle_deg, low_cover_blocks,
		into_blockers,
	]
	if _vision_polygon_cache.has(key):
		return _vision_polygon_cache[key]
	var poly: PackedVector2Array = _build_vision_polygon(
		origin, facing_angle, max_range_tiles, cone_angle_deg, full_circle, low_cover_blocks, into_blockers
	)
	if _vision_polygon_cache.size() > 512:
		_vision_polygon_cache.clear()
	_vision_polygon_cache[key] = poly
	return poly


func _build_vision_polygon(
	origin: Vector2,
	facing_angle: float,
	max_range: float,
	cone_angle_deg: float,
	full_circle: bool,
	low_cover_blocks: bool,
	into_blockers: bool
) -> PackedVector2Array:
	var start_angle: float = -PI if full_circle else facing_angle - deg_to_rad(cone_angle_deg) * 0.5
	var span: float = TAU if full_circle else deg_to_rad(cone_angle_deg)
	var offsets: Array[float] = []
	# The arc at max range, sampled every 2 degrees.
	var arc_steps: int = maxi(2, ceili(rad_to_deg(span) / 2.0))
	for i in range(arc_steps + 1):
		offsets.append(span * float(i) / float(arc_steps))
	# Rays just either side of every corner where open and blocked tiles meet, so shadow edges are exact.
	var r: int = ceili(max_range) + 1
	var oc := Vector2i(floori(origin.x), floori(origin.y))
	for cy in range(oc.y - r + 1, oc.y + r + 1):
		for cx in range(oc.x - r + 1, oc.x + r + 1):
			var corner := Vector2(cx, cy)
			if corner.distance_to(origin) > max_range + 0.001 or not _is_shadow_corner(cx, cy, low_cover_blocks):
				continue
			var off: float = wrapf(origin.angle_to_point(corner) - start_angle, 0.0, TAU)
			for e in [-0.0005, 0.0, 0.0005]:
				var o: float = off + e
				if (o >= 0.0 and o <= span) or full_circle:
					offsets.append(wrapf(o, 0.0, TAU) if full_circle else o)
	offsets.sort()
	var poly := PackedVector2Array()
	if not full_circle:
		poly.append(origin)
	var last: float = -1.0
	for o in offsets:
		if o - last < 0.00001:
			continue
		last = o
		var dir := Vector2.from_angle(start_angle + o)
		poly.append(origin + dir * _cast_sight_ray(origin, dir, max_range, low_cover_blocks, into_blockers))
	return poly


## A lattice corner where blocked and open tiles meet (only these can start a shadow edge).
func _is_shadow_corner(cx: int, cy: int, low_cover_blocks: bool) -> bool:
	var blocked: int = 0
	for d: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		if _blocks_sight(Vector2i(cx, cy) + d, low_cover_blocks):
			blocked += 1
	return blocked > 0 and blocked < 4


func _blocks_sight(cell: Vector2i, low_cover_blocks: bool) -> bool:
	if not is_in_bounds(cell):
		return true
	var t: TileType = get_tile_type(cell)
	return t == TileType.WALL or t == TileType.PILLAR or (t == TileType.LOW_COVER and low_cover_blocks)


## Distance along `dir` from `origin` to the first blocking tile (or past it with `into_blockers`), capped at
## `max_dist` (grid DDA).
func _cast_sight_ray(origin: Vector2, dir: Vector2, max_dist: float, low_cover_blocks: bool, into_blockers: bool = false) -> float:
	var cell := Vector2i(floori(origin.x), floori(origin.y))
	var step_x: int = 1 if dir.x > 0.0 else -1
	var step_y: int = 1 if dir.y > 0.0 else -1
	var t_delta_x: float = absf(1.0 / dir.x) if absf(dir.x) > 1e-9 else INF
	var t_delta_y: float = absf(1.0 / dir.y) if absf(dir.y) > 1e-9 else INF
	var t_max_x: float = INF
	if absf(dir.x) > 1e-9:
		t_max_x = ((float(cell.x + 1) - origin.x) / dir.x) if dir.x > 0.0 else ((origin.x - float(cell.x)) / -dir.x)
	var t_max_y: float = INF
	if absf(dir.y) > 1e-9:
		t_max_y = ((float(cell.y + 1) - origin.y) / dir.y) if dir.y > 0.0 else ((origin.y - float(cell.y)) / -dir.y)
	while true:
		var t: float
		if t_max_x < t_max_y:
			t = t_max_x
			t_max_x += t_delta_x
			cell.x += step_x
		else:
			t = t_max_y
			t_max_y += t_delta_y
			cell.y += step_y
		if t >= max_dist:
			return max_dist
		if _blocks_sight(cell, low_cover_blocks):
			return minf(minf(t_max_x, t_max_y), max_dist) if into_blockers else t
	return max_dist


static func _polygon_area(poly: PackedVector2Array) -> float:
	var area: float = 0.0
	for i in range(poly.size()):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


## Distance from `point` to the nearest point of `cell`'s square.
static func _distance_to_cell(point: Vector2, cell: Vector2i) -> float:
	var nearest := Vector2(clampf(point.x, cell.x, cell.x + 1), clampf(point.y, cell.y, cell.y + 1))
	return point.distance_to(nearest)


# ==============================================================================
# Wall Cameras
# ==============================================================================

## Mounts a camera. `cell` may be the wall cell itself or the floor cell in front of it.
## `cone_angle_deg` 360 lights a full circle; smaller values light a cone along `facing`.
func add_wall_camera(
	cell: Vector2i,
	radius_tiles: float,
	facing: Vector2i = Vector2i.ZERO,
	cone_angle_deg: float = 360.0
) -> WallCamera:
	var cam: WallCamera = _resolve_wall_camera_mount(cell, facing)
	cam.radius_tiles = radius_tiles
	cam.cone_angle_deg = cone_angle_deg
	_cameras.append(cam)
	_rebuild_camera_lit_cells()
	return cam


func _resolve_wall_camera_mount(cell: Vector2i, facing: Vector2i) -> WallCamera:
	var wall_cell: Vector2i = cell
	var playable_cell: Vector2i = cell
	var resolved_facing: Vector2i = facing

	if get_tile_type(cell) == TileType.WALL:
		if resolved_facing != Vector2i.ZERO and is_in_bounds(cell + resolved_facing) and is_walkable(cell + resolved_facing):
			playable_cell = cell + resolved_facing
		else:
			resolved_facing = Vector2i.DOWN
			for dir: Vector2i in [Vector2i.DOWN, Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT]:
				var cand: Vector2i = cell + dir
				if is_in_bounds(cand) and is_walkable(cand):
					resolved_facing = dir
					playable_cell = cand
					break
	else:
		# `cell` is a floor cell: snap the bracket to an adjacent wall if there is one.
		if resolved_facing != Vector2i.ZERO and get_tile_type(cell - resolved_facing) == TileType.WALL:
			wall_cell = cell - resolved_facing
		else:
			for dir: Vector2i in Grid.CARDINALS:
				var adj_w: Vector2i = cell + dir
				if is_in_bounds(adj_w) and get_tile_type(adj_w) == TileType.WALL:
					wall_cell = adj_w
					resolved_facing = -dir
					break
			if resolved_facing == Vector2i.ZERO:
				resolved_facing = Vector2i.DOWN

	var edge: Vector2 = cell_center(playable_cell)
	var light: Vector2 = edge
	if wall_cell != playable_cell:
		edge = cell_center(wall_cell) + Vector2(resolved_facing) * 0.5
		light = edge + Vector2(resolved_facing) * CAMERA_LENS_OFFSET_TILES

	var cam := WallCamera.new()
	cam.playable_cell = playable_cell
	cam.wall_cell = wall_cell
	cam.facing = resolved_facing
	cam.mount_edge = edge
	cam.light_origin = light
	return cam


func get_cameras() -> Array[WallCamera]:
	return _cameras


func clear_cameras() -> void:
	_cameras.clear()
	camera_lit_cells.clear()


## Sets the tile coverage rule and re-derives camera light with it.
func set_vision_min_coverage(value: float) -> void:
	if is_equal_approx(value, vision_min_coverage):
		return
	vision_min_coverage = value
	_rebuild_camera_lit_cells()


func is_cell_camera_lit(cell: Vector2i) -> bool:
	return camera_lit_cells.has(cell)


## Floor cells each camera's light shape covers at least `vision_min_coverage` (light comes from the lens).
func _rebuild_camera_lit_cells() -> void:
	camera_lit_cells.clear()
	for cam in _cameras:
		for c in compute_covered_cells(get_camera_light_polygon(cam)):
			camera_lit_cells[c] = true
		if is_walkable(cam.playable_cell):
			camera_lit_cells[cam.playable_cell] = true


## The area a camera lights (tile units): a circle, or a cone along its facing, blocked like sight.
func get_camera_light_polygon(cam: WallCamera) -> PackedVector2Array:
	return get_vision_polygon(cam.light_origin, Vector2(cam.facing), cam.radius_tiles, cam.cone_angle_deg, false)
