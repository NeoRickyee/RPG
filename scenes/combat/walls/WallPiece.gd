@tool
class_name WallPiece
extends RoomProp
## One wall shape as an editable scene (`res://scenes/combat/walls/*.tscn`).
##
## Each `WallPiece` scene is a `RoomProp` (`tile_type = TileType.WALL`) whose visual parts
## are standard child nodes (`ColorRect` for `#000000` roof fills and `Sprite2D` with
## `region_enabled = true` for `Office_Walls_32x32.png` sub-regions). The game shows these nodes as they are:
## `RoomView` instantiates the piece `WallAutotile` picks for each wall cell.
##
## Coordinate Convention (matching `RoomProp`):
## - `(0, 0)` to `(32, 32)` is the `1x1` logical anchor cell on the floor (`wy`).
## - `(0, -32)` to `(32, 32)` is the 2-tile-high (`32x64px`) screen-facing wall face (`wy - 1 .. wy`),
##   whose bottom `baseboard_height_px` (`y = 27..32`) is the solid wooden baseboard.
## - `(0, -64)` to `(32, -32)` is the `wy - 2` (`32x32px`) top border / roof slice.
##
## You can open any `res://scenes/combat/walls/*.tscn` directly in the Godot 2D Editor to inspect,
## move, resize, or add `Sprite2D` and `ColorRect` layers, or drag a `WallPiece` scene under a room's
## `Props` node to override a specific wall cell.

const WALL_TEXTURE: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Walls_32x32.png")

## The name `WallAutotile` picks this piece by.
@export var piece_id: StringName = &""

## Height in pixels at the bottom of the anchor cell (`y = 32 - baseboard_height_px .. 32`)
## that stays 100% solid (`alpha = 1.0`) when the upper wall body fades.
@export var baseboard_height_px: float = 5.0:
	set(value):
		baseboard_height_px = clampf(value, 0.0, float(Grid.TILE_PX))
		queue_redraw()

## Whether this wall piece casts an 8px floor drop shadow onto a walkable cell South of it.
@export var has_floor_drop_shadow: bool = true


func _init() -> void:
	texture = null
	region = Rect2(0, 0, 1, 1)
	tile_type = 1


func _draw_editor_guides() -> void:
	# Draw the 1x1 logical collision footprint on the floor cell `(0, 0, 32, 32)`
	var footprint_tint := Color(0.95, 0.35, 0.25, 0.28)
	for offset in get_footprint_offsets():
		draw_rect(Rect2(float(offset.x * Grid.TILE_PX), float(offset.y * Grid.TILE_PX), Grid.TILE_PX, Grid.TILE_PX), footprint_tint, true)
		draw_rect(Rect2(float(offset.x * Grid.TILE_PX), float(offset.y * Grid.TILE_PX), Grid.TILE_PX, Grid.TILE_PX), Color(0.95, 0.35, 0.25, 0.65), false, 1.0)

	# When inspecting the WallPiece `.tscn` directly as the edited scene root, draw helpful cell guides
	# for `wy - 2` (`y = -64..-32`), `wy - 1` (`y = -32..0`), and the `5px` baseboard line (`y = 27`).
	if get_tree() != null and get_tree().edited_scene_root == self:
		draw_rect(Rect2(0.0, -2.0 * float(Grid.TILE_PX), float(Grid.TILE_PX), float(Grid.TILE_PX)), Color(0.55, 0.75, 1.0, 0.25), false, 1.0)
		draw_rect(Rect2(0.0, -1.0 * float(Grid.TILE_PX), float(Grid.TILE_PX), float(Grid.TILE_PX)), Color(0.55, 0.75, 1.0, 0.25), false, 1.0)
		if baseboard_height_px > 0.0:
			var base_y: float = float(Grid.TILE_PX) - baseboard_height_px
			draw_line(Vector2(0.0, base_y), Vector2(float(Grid.TILE_PX), base_y), Color(0.0, 0.90, 1.0, 0.65), 1.0)

