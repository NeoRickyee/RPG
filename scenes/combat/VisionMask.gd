class_name VisionMask
extends SubViewport
## Offscreen light mask for `scene_lit.gdshader`: white wherever the player's light reaches, black elsewhere,
## one texel per room pixel. The light is his vision cone and sense halo and his own tile, plus every shape of the
## combat's lights (`LightSystem.get_shapes`). His shapes and the cameras' are drawn `into_blockers`, so the near side
## of walls and furniture is lit too. Rules never read this; they use the same shapes without `into_blockers`.

const PX_PER_TILE: float = Grid.TILE_PX

var _drawer := Node2D.new()
var _shapes: Array[LightSource.Shape] = []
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
func update_from(map: SimGridMap, sim: CombatSim) -> void:
	size = Vector2i(int(map.width * PX_PER_TILE), int(map.height * PX_PER_TILE))
	_shapes.clear()
	_squares.clear()
	if sim != null:
		var p: Protagonist = sim.protagonist
		var origin: Vector2 = map.cell_center(p.cell)
		_add_shape(origin, sim.player_sight.cone_polygon(true), false)
		_add_shape(origin, sim.player_sight.halo_polygon(true), true)
		_squares.append(p.cell)
		_shapes.append_array(sim.light.get_shapes())
	_drawer.queue_redraw()


func _add_shape(origin: Vector2, points: PackedVector2Array, closed: bool) -> void:
	_shapes.append(LightSource.Shape.new(origin, points, closed))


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
