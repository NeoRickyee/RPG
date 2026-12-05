class_name FloorMarks
extends Node2D
## Marks on the floor that are part of the room, lit like the floor: tile hairlines, the shadow a wall casts on
## the floor south of it, and the glow on contaminated water with a ripple (`PulseRing`) on each of its tiles.
## Drawn once.

const TILE: float = Grid.TILE_PX

var map: SimGridMap


func _ready() -> void:
	for cell in map.get_all_cells():
		if map.get_tile_type(cell) == SimGridMap.TileType.CONTAMINATED_WATER:
			# The ripples of tiles side by side are out of step.
			var ripple := PulseRing.new(4.0, 9.0, TAU / 3.0, Color(1.0, 0.45, 1.0, 0.60), 1.0, float(cell.x + cell.y) / 3.0)
			ripple.position = (Vector2(cell) + Vector2(0.5, 0.5)) * TILE
			ripple.use_parent_material = true
			add_child(ripple)


func _draw() -> void:
	if map == null:
		return
	for cell in map.get_all_cells():
		var tile_type: SimGridMap.TileType = map.get_tile_type(cell)
		var rect := Rect2(Vector2(cell) * TILE, Vector2(TILE, TILE))
		if tile_type == SimGridMap.TileType.WALL:
			if map.is_walkable(cell + Vector2i.DOWN):
				draw_rect(Rect2(rect.position.x, rect.end.y, TILE, 8.0), Color(0.0, 0.0, 0.0, 0.45), true)
			continue
		draw_rect(rect, Color(0.55, 0.70, 0.90, 0.08), false, 1.0)
		if tile_type == SimGridMap.TileType.CONTAMINATED_WATER:
			var water_rect := rect.grow(-1.0)
			draw_rect(water_rect, Color(0.68, 0.0, 0.86, 0.30), true)
			draw_rect(water_rect, Palette.SCENT, false, 1.0)
