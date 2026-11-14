@tool
class_name RoomProp
extends Node2D
## Authoring node for one multi-cell furniture prop (tall cabinet, low table, chair row, ...).
## Drop a prop scene under the `Props` node of a room (e.g. `StealthSandbox.tscn`) and snap it to the 32px grid.
##
## Anchor convention: `position` is the top-left corner of the ANCHOR cell = the bottom-left cell of the sprite.
## The sprite rises UP and extends RIGHT from the anchor cell, at native size.
##
## `footprint` lists the cells that carry gameplay data, as offsets from the anchor cell (`dy <= 0` is north).
## Empty footprint = the whole bottom row of the sprite. Sprite cells outside the footprint are pure art:
## walkable, and (for tall props) the "behind" zone where a detected character fades the prop to 45% opacity.

const DEFAULT_TEXTURE: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Furniture_32x32_Shadow.png")

## Sprite sheet. Defaults to the office furniture sheet.
@export var texture: Texture2D = DEFAULT_TEXTURE:
	set(value):
		texture = value
		queue_redraw()
## Source rectangle in 32px grid cells on the sprite sheet (`x = col, y = row, w = width_cells, h = height_cells`).
## Example: `Rect2(9, 0, 1, 3)` = column 9, row 0, 1 cell wide, 3 cells tall.
@export var region: Rect2 = Rect2(0, 0, 1, 2):
	set(value):
		region = value
		queue_redraw()
## Gameplay type: 1 = wall (blocks movement & sight, camera-mountable, auto-tiles), 2 = tall (blocks movement & sight, fades when occluding), 3 = low cover (blocks movement, sight only when crouching).
@export_enum("Wall:1", "Tall:2", "Low Cover:3") var tile_type: int = 2:
	set(value):
		tile_type = value
		queue_redraw()
## Directional passability of footprint cells: 0 = solid, 1 = chair row walkable left/right only, 2 = walkable up/down only.
@export_enum("Solid:0", "Horizontal Row:1", "Vertical Row:2") var pass_axis: int = 0:
	set(value):
		pass_axis = value
		queue_redraw()
## Offsets from the anchor cell (`Vector2i(dx, dy)`, `dy <= 0`). Empty = whole bottom row of the sprite.
@export var footprint: Array[Vector2i] = []:
	set(value):
		footprint = value
		queue_redraw()
## Tall props only: fade to 45% when a detected character stands in the sprite cells north of the footprint.
@export var fade_when_occluding: bool = true


func _ready() -> void:
	_sync_root_name_to_file()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_sync_root_name_to_file()


## Keeps the root node name matched to the `.tscn` file name when a prop scene is duplicated in the editor.
func _sync_root_name_to_file() -> void:
	if not Engine.is_editor_hint() or scene_file_path.is_empty():
		return
	if get_tree() != null and get_tree().edited_scene_root == self:
		var expected_name: String = scene_file_path.get_file().get_basename()
		if not expected_name.is_empty() and name != expected_name:
			name = expected_name


## Sprite size in cells (`width, height`).
func get_size_cells() -> Vector2i:
	return Vector2i(
		maxi(1, int(roundf(region.size.x))),
		maxi(1, int(roundf(region.size.y)))
	)


## Source rectangle converted from grid cells to pixels (`region * 32`).
func get_pixel_region() -> Rect2:
	return Rect2(region.position * float(Grid.TILE_PX), region.size * float(Grid.TILE_PX))


## Anchor cell (bottom-left cell of the sprite) in the coordinates of the room's authoring layers.
func get_anchor_cell() -> Vector2i:
	return Vector2i(floori(position.x / float(Grid.TILE_PX)), floori(position.y / float(Grid.TILE_PX)))


## Footprint as offsets from the anchor (bottom row of the sprite when none is set).
func get_footprint_offsets() -> Array[Vector2i]:
	if not footprint.is_empty():
		return footprint
	var result: Array[Vector2i] = []
	for dx in range(get_size_cells().x):
		result.append(Vector2i(dx, 0))
	return result


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	_draw_editor_preview()


func _draw_editor_preview() -> void:
	if texture == null:
		return
	var size_cells: Vector2i = get_size_cells()
	var px_region: Rect2 = get_pixel_region()
	var dst := Rect2(0.0, float(Grid.TILE_PX - size_cells.y * Grid.TILE_PX), px_region.size.x, px_region.size.y)
	draw_texture_rect_region(texture, dst, px_region)
	var tint := Color(0.95, 0.35, 0.25, 0.35) if pass_axis == 0 else Color(0.35, 0.95, 0.60, 0.35)
	for offset in get_footprint_offsets():
		draw_rect(Rect2(float(offset.x * Grid.TILE_PX), float(offset.y * Grid.TILE_PX), Grid.TILE_PX, Grid.TILE_PX), tint, true)
