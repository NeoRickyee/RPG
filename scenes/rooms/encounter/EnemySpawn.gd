@tool
class_name EnemySpawn
extends EncounterMarker
## One enemy: its kind, where it starts and the route it patrols. The route is this marker's cell followed by
## its `Marker2D` children in order (none = it stands guard). The node's name is the enemy's id.

## Its kind: numbers, brain and senses (`data/enemies/`). Empty is the standard patrol (`EnemyTypes.PATROL`).
@export var type: EnemyType
@export var facing: Facing = Facing.LEFT:
	set(value):
		facing = value
		queue_redraw()


## The patrol route in room cells, starting with the spawn cell.
func get_waypoints() -> Array[Vector2i]:
	var cells: Array[Vector2i] = [get_cell()]
	for child in get_children():
		if child is Marker2D:
			cells.append(_cell_at(position + (child as Marker2D).position))
	return cells


func create_enemy() -> Enemy:
	var kind: EnemyType = type if type != null else EnemyTypes.PATROL
	return kind.create(StringName(name), get_cell(), FACING_VECTORS[facing], get_waypoints())


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw() # The route follows its markers while they are dragged


func _draw_editor_guides() -> void:
	_draw_cell_guide(Palette.THREAT, facing)
	var to_center: Vector2 = Vector2(Grid.TILE_PX, Grid.TILE_PX) * 0.5 - position.posmod(Grid.TILE_PX)
	var route := PackedVector2Array([to_center])
	for child in get_children():
		if child is Marker2D:
			route.append((child as Marker2D).position + to_center)
	if route.size() >= 2:
		route.append(to_center)
		draw_polyline(route, Palette.INTENT, 1.5)
