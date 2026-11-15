@tool
class_name UnitStart
extends EncounterMarker
## Where the protagonist or the heroine starts the encounter.

enum Who { PROTAGONIST, HEROINE }

@export var who: Who = Who.PROTAGONIST:
	set(value):
		who = value
		queue_redraw()
@export var facing: Facing = Facing.RIGHT:
	set(value):
		facing = value
		queue_redraw()


func _draw_editor_guides() -> void:
	_draw_cell_guide(Color("#4EA8DE") if who == Who.PROTAGONIST else Palette.ALLY, facing)
