class_name Sight
extends RefCounted
## Sight on a `SimGridMap`: the exact shape a viewer (`Viewer`) or a light covers, and which tiles count as seen.
## Every sight rule goes through `polygon`, so a vision cone, camera light and a throw agree at every corner.
## Positions are in tile units (cell (x, y) spans x..x+1); views convert to pixels.

## Every function that says which tiles count as seen takes `min_coverage`, the share of a tile a shape must cover
## (`vision_tile_min_coverage`).

## Slack on the coverage threshold, so a tile covered exactly `min_coverage` counts.
const COVERAGE_SLACK: float = 0.0001
## The far arc of a shape is sampled this often.
const ARC_STEP_DEG: float = 2.0
## Rays are cast this far either side of a shadow corner (radians).
const CORNER_NUDGE_RAD: float = 0.0005
const MAX_CACHED_SHAPES: int = 512

## Shapes `polygon` has built for one map, until a tile of it changes (`SimGridMap.revision`) or another map is asked.
static var _cache_map_id: int = 0
static var _cache_revision: int = -1
static var _cache: Dictionary[String, PackedVector2Array] = {}


## True when the viewer's shape covers at least `min_coverage` of `target_cell`.
## Walls and pillars block. Everyone sees over low cover; whether it hides a body is `is_hidden_behind_low_cover`.
static func sees(map: SimGridMap, viewer: Viewer, target_cell: Vector2i, min_coverage: float) -> bool:
	if not map.is_in_bounds(viewer.cell) or not map.is_in_bounds(target_cell):
		return false
	if viewer.cell == target_cell:
		return true
	if _distance_to_cell(map.cell_center(viewer.cell), target_cell) > viewer.range_tiles:
		return false
	return cell_coverage(shape(map, viewer), target_cell) >= min_coverage - COVERAGE_SLACK


## Walkable cells the viewer sees, its own cell included.
static func cells(map: SimGridMap, viewer: Viewer, min_coverage: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = covered_cells(map, shape(map, viewer), min_coverage)
	if map.is_walkable(viewer.cell) and not result.has(viewer.cell):
		result.append(viewer.cell)
	return result


## The viewer's exact shape (`polygon` from the centre of its cell). `into_blockers` is for drawing light only.
static func shape(map: SimGridMap, viewer: Viewer, into_blockers: bool = false) -> PackedVector2Array:
	var angle: float = 360.0 if viewer.is_all_round() else viewer.angle_deg
	return polygon(map, map.cell_center(viewer.cell), viewer.facing, viewer.range_tiles, angle, into_blockers)


## Low cover hides whoever stands on `target_cell` from an enemy on `viewer_cell`: the straight line between
## the two tile centres leaves the target's tile through a side that low cover stands against. Seen from any
## other side the target is in plain view. On an exact diagonal the line leaves through a corner, and both
## sides at that corner must be covered.
static func is_hidden_behind_low_cover(map: SimGridMap, viewer_cell: Vector2i, target_cell: Vector2i) -> bool:
	var toward: Vector2i = viewer_cell - target_cell
	if toward == Vector2i.ZERO:
		return false
	var side_x := Vector2i(signi(toward.x), 0)
	var side_y := Vector2i(0, signi(toward.y))
	if absi(toward.x) > absi(toward.y):
		return map.is_low_cover(target_cell + side_x)
	if absi(toward.y) > absi(toward.x):
		return map.is_low_cover(target_cell + side_y)
	return map.is_low_cover(target_cell + side_x) and map.is_low_cover(target_cell + side_y)


## A clear line between two cells at any distance (throws): the same test as vision, looking all around.
static func has_line_of_sight(map: SimGridMap, origin_cell: Vector2i, target_cell: Vector2i, min_coverage: float) -> bool:
	var reach: float = Vector2(origin_cell).distance_to(Vector2(target_cell)) + 1.0 # Past the far corner of the tile
	return sees(map, Viewer.new(origin_cell, Vector2.ZERO, reach, 360.0), target_cell, min_coverage)


## Walkable cells covered at least `min_coverage` by `poly`.
static func covered_cells(map: SimGridMap, poly: PackedVector2Array, min_coverage: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if poly.size() < 3:
		return result
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	for y in range(maxi(0, floori(bounds.position.y)), mini(map.height, ceili(bounds.end.y))):
		for x in range(maxi(0, floori(bounds.position.x)), mini(map.width, ceili(bounds.end.x))):
			var c := Vector2i(x, y)
			if map.is_walkable(c) and cell_coverage(poly, c) >= min_coverage - COVERAGE_SLACK:
				result.append(c)
	return result


## Share (0..1) of `cell` inside `poly`.
static func cell_coverage(poly: PackedVector2Array, cell: Vector2i) -> float:
	if poly.size() < 3:
		return 0.0
	var square := PackedVector2Array([
		Vector2(cell), Vector2(cell) + Vector2.RIGHT, Vector2(cell) + Vector2.ONE, Vector2(cell) + Vector2.DOWN,
	])
	var area: float = 0.0
	for piece in Geometry2D.intersect_polygons(poly, square):
		area += absf(_polygon_area(piece))
	return clampf(area, 0.0, 1.0)


## Exact visibility shape from `origin`: a cone of `cone_angle_deg` around `facing_dir`, or a full circle at 360
## or with no facing, cut off at `max_range_tiles` and wherever sight is blocked. Walls and pillars block; low
## cover never does. With `into_blockers` each ray also crosses the first blocking tile it hits (for drawing
## light on the near side of walls; never for rules). Kept until a tile changes.
static func polygon(
	map: SimGridMap,
	origin: Vector2,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float,
	into_blockers: bool = false
) -> PackedVector2Array:
	var full_circle: bool = cone_angle_deg >= 359.9 or facing_dir.length_squared() < 0.0001
	var facing_angle: float = 0.0 if full_circle else facing_dir.angle()
	var key: String = "%.4f,%.4f|%.4f|%.3f|%.2f|%s" % [
		origin.x, origin.y, facing_angle, max_range_tiles, 360.0 if full_circle else cone_angle_deg, into_blockers,
	]
	if _cache_map_id != map.get_instance_id() or _cache_revision != map.revision:
		_cache_map_id = map.get_instance_id()
		_cache_revision = map.revision
		_cache.clear()
	if _cache.has(key):
		return _cache[key]
	var span: float = TAU if full_circle else deg_to_rad(cone_angle_deg)
	var start_angle: float = -PI if full_circle else facing_angle - span * 0.5
	var poly: PackedVector2Array = _build(map, origin, start_angle, span, max_range_tiles, into_blockers)
	if _cache.size() > MAX_CACHED_SHAPES:
		_cache.clear()
	_cache[key] = poly
	return poly


static func _build(
	map: SimGridMap,
	origin: Vector2,
	start_angle: float,
	span: float,
	max_range: float,
	into_blockers: bool
) -> PackedVector2Array:
	var full_circle: bool = span >= TAU
	var offsets: Array[float] = []
	var arc_steps: int = maxi(2, ceili(rad_to_deg(span) / ARC_STEP_DEG))
	for i in range(arc_steps + 1):
		offsets.append(span * float(i) / float(arc_steps))
	# Rays just either side of every corner where open and blocked tiles meet, so shadow edges are exact.
	var r: int = ceili(max_range) + 1
	var oc := Vector2i(floori(origin.x), floori(origin.y))
	for cy in range(oc.y - r + 1, oc.y + r + 1):
		for cx in range(oc.x - r + 1, oc.x + r + 1):
			var corner := Vector2(cx, cy)
			if corner.distance_to(origin) > max_range + 0.001 or not _is_shadow_corner(map, cx, cy):
				continue
			var off: float = wrapf(origin.angle_to_point(corner) - start_angle, 0.0, TAU)
			for nudge: float in [-CORNER_NUDGE_RAD, 0.0, CORNER_NUDGE_RAD]:
				var o: float = off + nudge
				if full_circle:
					offsets.append(wrapf(o, 0.0, TAU))
				elif o >= 0.0 and o <= span:
					offsets.append(o)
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
		poly.append(origin + dir * _cast_ray(map, origin, dir, max_range, into_blockers))
	return poly


## A lattice corner where blocked and open tiles meet (only these can start a shadow edge).
static func _is_shadow_corner(map: SimGridMap, cx: int, cy: int) -> bool:
	var blocked: int = 0
	for d: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		if map.blocks_sight(Vector2i(cx, cy) + d):
			blocked += 1
	return blocked > 0 and blocked < 4


## Distance along `dir` from `origin` to the first blocking tile (or past it with `into_blockers`), capped at
## `max_dist`. Walks the grid tile by tile, so nothing is skipped.
static func _cast_ray(map: SimGridMap, origin: Vector2, dir: Vector2, max_dist: float, into_blockers: bool) -> float:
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
		if map.blocks_sight(cell):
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
