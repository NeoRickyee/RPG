@tool
class_name Grid
extends RefCounted
## Grid constants shared by the sim, the views and the authoring tools.

## One logical tile in pixels. The sim works in tile units; views and authoring nodes convert with this.
const TILE_PX: int = 32
## "No cell": a goal, target or memory that is not set.
const NO_CELL := Vector2i(-1, -1)
## The four steps a unit can take, in the order neighbours are tried.
const CARDINALS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
## Slack on range checks, so a range of 4 tiles includes a cell exactly 4 tiles away.
const RANGE_SLACK_TILES: float = 0.01


## The middle of `cell` in room pixels.
static func cell_center_px(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE_PX


## The square of `cell` in room pixels.
static func cell_rect_px(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(cell) * TILE_PX, Vector2(TILE_PX, TILE_PX))


## True when cells `a` and `b` share an edge (one of the 4 tiles around a cell; not a diagonal, not the same cell).
static func is_next_to(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


## True when cells `a` and `b` are at most `range_tiles` apart (straight-line distance, in tiles).
static func within(a: Vector2i, b: Vector2i, range_tiles: float) -> bool:
	return Vector2(a).distance_to(Vector2(b)) <= range_tiles + RANGE_SLACK_TILES
