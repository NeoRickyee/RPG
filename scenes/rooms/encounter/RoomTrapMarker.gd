@tool
class_name RoomTrapMarker
extends EncounterMarker
## A game-placed trap that pins the heroine once when she steps on its cell. The node's name is the trap's id,
## which events match on (`StoryEvent`).


func _draw_editor_guides() -> void:
	_draw_cell_guide(Color(0.85, 0.75, 0.30), Facing.RIGHT)
