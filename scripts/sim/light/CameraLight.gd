class_name CameraLight
extends LightSource
## The light of a wall camera (`WallCamera`): its shape, blocked like sight, and the cell it hangs over.

var camera: WallCamera
## The tiles it lights, kept until a tile of the map changes.
var _cells: Dictionary[Vector2i, bool] = {}
var _key: Array = []


func _init(p_camera: WallCamera) -> void:
	camera = p_camera
	owner = p_camera


func is_lit(map: SimGridMap, cell: Vector2i, min_coverage: float) -> bool:
	var key: Array = [map, map.revision, min_coverage]
	if key != _key:
		_key = key
		_cells.clear()
		for lit in Sight.covered_cells(map, camera.get_light_polygon(map), min_coverage):
			_cells[lit] = true
		if map.is_walkable(camera.playable_cell):
			_cells[camera.playable_cell] = true
	return _cells.has(cell)


## Drawn across the first wall or prop it hits, so their near side is lit too.
func get_shapes(map: SimGridMap) -> Array[LightSource.Shape]:
	var full: bool = camera.cone_angle_deg >= 359.9
	return [LightSource.Shape.new(camera.light_origin, camera.get_light_polygon(map, true), full)]
