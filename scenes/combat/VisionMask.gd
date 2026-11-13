class_name VisionMask
extends SubViewport
## Offscreen light mask for `scene_lit.gdshader`: white wherever the player's light reaches, black elsewhere,
## one texel per grid pixel. The light is his vision shape, every camera's light shape and burning tiles, plus
## his own tile. Shapes come from `SimGridMap.get_vision_polygon(..., into_blockers = true)`, so the near side of
## walls and furniture is lit too. Rules never read this; they use the same shapes without `into_blockers`.

const PX_PER_TILE: float = 32.0

## A lit area: a triangle fan around `origin` (`closed` for full circles, whose points do not include the origin).
class LitShape:
	var origin: Vector2
	var points: PackedVector2Array
	var closed: bool


var _drawer := Node2D.new()
var _shapes: Array[LitShape] = []
var _squares: Array[Vector2i] = []


func _init() -> void:
	transparent_bg = false
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	size = Vector2i(8, 8)
	_drawer.draw.connect(_on_drawer_draw)
	add_child(_drawer)


## Rebuilds the mask from the sim's current state.
func update_from(grid: TacticalGrid, sim: CombatSim) -> void:
	var map: SimGridMap = grid.map
	size = Vector2i(int(map.width * PX_PER_TILE), int(map.height * PX_PER_TILE))
	_shapes.clear()
	_squares.clear()
	if sim != null:
		var p: Protagonist = sim.protagonist
		var range_tiles: float = (
			sim.balance.player_vision_crouching_tiles if p.is_crouching else sim.balance.player_vision_standing_tiles
		)
		var origin: Vector2 = map.cell_center(p.cell)
		_add_shape(origin, map.get_vision_polygon(origin, p.facing, range_tiles, sim.balance.vision_cone_angle_deg, p.is_crouching, true), false)
		_squares.append(p.cell)
		for c in sim.get_burning_cells().keys():
			_squares.append(c as Vector2i)
	for cam in map.get_cameras():
		var full: bool = cam.cone_angle_deg >= 359.9
		_add_shape(cam.light_origin, map.get_vision_polygon(cam.light_origin, Vector2(cam.facing), cam.radius_tiles, cam.cone_angle_deg, false, true), full)
	_drawer.queue_redraw()


func _add_shape(origin: Vector2, points: PackedVector2Array, closed: bool) -> void:
	var shape := LitShape.new()
	shape.origin = origin
	shape.points = points
	shape.closed = closed
	_shapes.append(shape)


func _on_drawer_draw() -> void:
	_drawer.draw_rect(Rect2(Vector2.ZERO, Vector2(size)), Color.BLACK, true)
	var white := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var no_uvs := PackedVector2Array()
	for shape in _shapes:
		var pts: PackedVector2Array = shape.points
		var o: Vector2 = shape.origin * PX_PER_TILE
		var first: int = 0 if shape.closed else 1
		var last: int = pts.size() if shape.closed else pts.size() - 1
		for i in range(first, last):
			var a: Vector2 = pts[i] * PX_PER_TILE
			var b: Vector2 = pts[(i + 1) % pts.size()] * PX_PER_TILE
			_drawer.draw_primitive(PackedVector2Array([o, a, b]), white, no_uvs)
	for cell in _squares:
		_drawer.draw_rect(Rect2(Vector2(cell) * PX_PER_TILE, Vector2.ONE * PX_PER_TILE), Color.WHITE, true)
