class_name Unit
extends RefCounted
## A character on the combat grid. Owns its cell, facing and action energy.

var cell: Vector2i = Vector2i.ZERO
var facing: Vector2 = Vector2.RIGHT
var energy: ActionEnergy = ActionEnergy.new()


func _init(p_cell: Vector2i = Vector2i.ZERO, p_facing: Vector2 = Vector2.RIGHT) -> void:
	cell = p_cell
	facing = p_facing


static func snap_cardinal(dir: Vector2) -> Vector2:
	if absf(dir.x) >= absf(dir.y):
		return Vector2.RIGHT if dir.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if dir.y >= 0.0 else Vector2.UP
