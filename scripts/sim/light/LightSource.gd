class_name LightSource
extends RefCounted
## One thing that gives light (stealth.md, Vision; items.md): the tiles it lights for the rules (`is_lit`) and the
## shapes it lights for the view (`get_shapes`). `LightSystem` holds them all. `owner` is what put it there, and
## `last_tick` the last tick it lights: it goes out when that tick ends (-1: until it is removed).


## A lit area for drawing, a triangle fan around `origin` in tile units. `closed`: the points go all round it (a
## circle, a tile); otherwise the first and last points are where a cone leaves it.
class Shape:
	var origin: Vector2
	var points: PackedVector2Array
	var closed: bool

	func _init(p_origin: Vector2, p_points: PackedVector2Array, p_closed: bool) -> void:
		origin = p_origin
		points = p_points
		closed = p_closed


var owner: Object
var last_tick: int = -1


## It lights `cell`. A shape lights a tile it covers at least `min_coverage` of (`vision_tile_min_coverage`).
func is_lit(_map: SimGridMap, _cell: Vector2i, _min_coverage: float) -> bool:
	return false


func get_shapes(_map: SimGridMap) -> Array[Shape]:
	return []
