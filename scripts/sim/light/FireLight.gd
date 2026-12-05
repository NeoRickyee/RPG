class_name FireLight
extends LightSource
## The light of every fire (items.md, Molotov): each burning tile lights itself and the floor tiles around it, so
## a fire lights its own area plus one tile. Light never goes round a wall corner: a tile diagonal to the fire is
## lit only when one of the two tiles between them is floor.

var fires: FireSystem


func _init(p_fires: FireSystem) -> void:
	fires = p_fires
	owner = p_fires


func is_lit(map: SimGridMap, cell: Vector2i, _min_coverage: float) -> bool:
	if fires.is_burning(cell):
		return true
	for y in range(-1, 2):
		for x in range(-1, 2):
			if fires.is_burning(cell + Vector2i(x, y)) and _reaches(map, cell + Vector2i(x, y), cell):
				return true
	return false


## One square per lit tile.
func get_shapes(map: SimGridMap) -> Array[LightSource.Shape]:
	var lit: Dictionary[Vector2i, bool] = {}
	for burning: Vector2i in fires.get_burning_cells():
		for y in range(-1, 2):
			for x in range(-1, 2):
				var cell: Vector2i = burning + Vector2i(x, y)
				if cell == burning or _reaches(map, burning, cell):
					lit[cell] = true
	var shapes: Array[LightSource.Shape] = []
	for cell: Vector2i in lit:
		var corner := Vector2(cell)
		var square := PackedVector2Array([corner, corner + Vector2.RIGHT, corner + Vector2.ONE, corner + Vector2.DOWN])
		shapes.append(LightSource.Shape.new(corner + Vector2(0.5, 0.5), square, true))
	return shapes


## The light of `burning` reaches `cell`, a floor tile next to it: straight across an edge, or diagonally past a floor
## tile on one side.
static func _reaches(map: SimGridMap, burning: Vector2i, cell: Vector2i) -> bool:
	if not map.is_walkable(cell):
		return false
	var d: Vector2i = cell - burning
	if d.x == 0 or d.y == 0:
		return true
	return map.is_walkable(burning + Vector2i(d.x, 0)) or map.is_walkable(burning + Vector2i(0, d.y))
