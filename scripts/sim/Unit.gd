class_name Unit
extends RefCounted
## A character on the combat grid. Owns its cell, facing and action energy.

var cell: Vector2i = Vector2i.ZERO
var facing: Vector2 = Vector2.RIGHT
var energy: ActionEnergy = ActionEnergy.new()
## Crouching lowers this unit behind low cover. The protagonist and the heroine crouch together.
var is_crouching: bool = false


func _init(p_cell: Vector2i = Vector2i.ZERO, p_facing: Vector2 = Vector2.RIGHT) -> void:
	cell = p_cell
	facing = p_facing


## Turns to the cardinal direction of `target` (unchanged when `target` is this cell).
func face_toward_cell(target: Vector2i) -> void:
	var dir := Vector2(target - cell)
	if dir.length_squared() > 0.01:
		facing = snap_cardinal(dir)


static func snap_cardinal(dir: Vector2) -> Vector2:
	if absf(dir.x) >= absf(dir.y):
		return Vector2.RIGHT if dir.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if dir.y >= 0.0 else Vector2.UP
