@tool
class_name EncounterMarker
extends Node2D
## Something an `Encounter` puts into the combat, placed in the room by hand: where the two of them start, an
## enemy, a room trap. Snap it to the 32px grid; the cell it stands on is where the thing goes. Markers are
## editor guides only and are never shown in the game.

enum Facing { RIGHT, DOWN, LEFT, UP }

const FACING_VECTORS: Array[Vector2] = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const TILE: float = Grid.TILE_PX


## The cell this marker stands on, in the cells of the room (the node its `Encounter` is a child of).
func get_cell() -> Vector2i:
	return _cell_at(position)


func _cell_at(marker_position: Vector2) -> Vector2i:
	var encounter := get_parent() as Node2D
	var offset: Vector2 = encounter.position if encounter != null else Vector2.ZERO
	return Vector2i(((offset + marker_position) / TILE).floor())


func _draw() -> void:
	if Engine.is_editor_hint():
		_draw_editor_guides()


func _draw_editor_guides() -> void:
	pass


## A filled cell with a line for the facing.
func _draw_cell_guide(color: Color, facing: Facing) -> void:
	var rect := Rect2(-position.posmod(TILE), Vector2(TILE, TILE)).grow(-4.0)
	draw_rect(rect, Color(color.r, color.g, color.b, 0.35), true)
	draw_rect(rect, color, false, 1.5)
	draw_line(rect.get_center(), rect.get_center() + FACING_VECTORS[facing] * 12.0, Color.WHITE, 2.0)
