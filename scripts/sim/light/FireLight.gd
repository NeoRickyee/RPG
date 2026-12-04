class_name FireLight
extends LightSource
## The light of every fire (items.md, Molotov): each burning tile lights itself and the floor tiles around it, so
## a fire lights its own area plus one tile.

var fires: FireSystem


func _init(p_fires: FireSystem) -> void:
	fires = p_fires
	owner = p_fires


func is_lit(map: SimGridMap, cell: Vector2i, _min_coverage: float) -> bool:
	if fires.is_burning(cell):
		return true
	if not map.is_walkable(cell):
		return false
	for y in range(-1, 2):
		for x in range(-1, 2):
			if fires.is_burning(cell + Vector2i(x, y)):
				return true
	return false


## One square per lit tile.
func get_shapes(map: SimGridMap) -> Array[LightSource.Shape]:
	var lit: Dictionary[Vector2i, bool] = {}
	for burning: Vector2i in fires.get_burning_cells():
		for y in range(-1, 2):
			for x in range(-1, 2):
				var cell: Vector2i = burning + Vector2i(x, y)
				if cell == burning or map.is_walkable(cell):
					lit[cell] = true
	var shapes: Array[LightSource.Shape] = []
	for cell: Vector2i in lit:
		var corner := Vector2(cell)
		var square := PackedVector2Array([corner, corner + Vector2.RIGHT, corner + Vector2.ONE, corner + Vector2.DOWN])
		shapes.append(LightSource.Shape.new(corner + Vector2(0.5, 0.5), square, true))
	return shapes
