class_name Viewer
extends RefCounted
## A pair of eyes: where they are, which way they look, how far and how wide (stealth.md, Vision). A unit's own
## eyes are `Unit.get_viewer`; `at` asks what the same eyes would see from somewhere else, for a planned step.
## `Sight.sees`, `Sight.cells` and `Sight.shape` take one.

var cell: Vector2i
## `Vector2.ZERO` looks all around, like an angle of 360.
var facing: Vector2
var range_tiles: float
var angle_deg: float


func _init(p_cell: Vector2i, p_facing: Vector2, p_range_tiles: float, p_angle_deg: float) -> void:
	cell = p_cell
	facing = p_facing
	range_tiles = p_range_tiles
	angle_deg = p_angle_deg


## The same eyes on `p_cell`, looking along `p_facing`.
func at(p_cell: Vector2i, p_facing: Vector2) -> Viewer:
	return Viewer.new(p_cell, p_facing, range_tiles, angle_deg)


## The same eyes looking all around, whichever way they face.
func all_round() -> Viewer:
	return Viewer.new(cell, Vector2.ZERO, range_tiles, 360.0)


## Looks all around rather than through a cone.
func is_all_round() -> bool:
	return angle_deg >= 359.9 or facing.length_squared() < 0.0001


## What a cache needs to tell two viewers apart.
func key() -> Array:
	return [cell, facing, range_tiles, angle_deg]
