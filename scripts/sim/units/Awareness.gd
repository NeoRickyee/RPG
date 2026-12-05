class_name Awareness
extends RefCounted
## What one unit knows of another (`Unit.awareness`): how alert it is to it, and the last tile it saw it on.

## `?` and `!` toward that unit. Only `ALERT` is aware of it (combat.md, Damage): a `?` enemy still takes her
## surprise damage.
enum Level {
	NONE = 0, ## Remembered, not noticed
	SUSPICIOUS = 1, ## `?`
	ALERT = 2, ## `!`
}

var level: Level = Level.NONE
## The last tile it saw that unit on.
var last_cell: Vector2i = Grid.NO_CELL


func _init(p_level: Level, p_cell: Vector2i) -> void:
	level = p_level
	last_cell = p_cell
