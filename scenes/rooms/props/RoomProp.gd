@tool
class_name RoomProp
extends Node2D
## One piece of furniture (tall cabinet, low table, chair row, ...): its art and what it is in the game.
## Drop a prop scene under the `Props` node of a room and snap it to the 32px grid. The game shows this node as
## it is; `RoomLoader` reads its footprint into the map.
##
## Anchor convention: `position` is the top-left corner of the ANCHOR cell = the bottom-left cell of the sprite.
## The sprite rises UP and extends RIGHT from the anchor cell, at native size.
##
## `footprint` lists the cells that carry gameplay data, as offsets from the anchor cell (`dy <= 0` is north).
## Empty footprint = the whole bottom row of the sprite. Sprite cells outside the footprint are pure art:
## walkable, and (for tall props) the "behind" zone where a detected character fades the prop to 45% opacity.

## Opacity while someone the player knows about stands behind it.
const FADED_ALPHA: float = 0.45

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
## Gameplay type: 1 = wall (blocks movement & sight, camera-mountable, auto-tiles), 2 = tall (blocks movement & sight, fades when occluding), 3 = low cover (blocks movement, never sight; hides whoever stands against it from the far side).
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

## Debug (`F1`): outline the footprint cells in the game.
var show_footprint: bool = false:
	set(value):
		show_footprint = value
		queue_redraw()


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


## Offsets (from the anchor) of the cells behind a tall prop: under its art, north of its footprint. A detected
## character standing on one fades the prop. Empty for low props and props that do not fade.
func get_fade_offsets() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not fade_when_occluding or tile_type != SimGridMap.TileType.PILLAR:
		return result
	var cells: Array[Vector2i] = get_footprint_offsets()
	var size_cells: Vector2i = get_size_cells()
	for dx in range(size_cells.x):
		var south_row: int = -size_cells.y # The southmost footprint row in this column
		for c in cells:
			if c.x == dx:
				south_row = maxi(south_row, c.y)
		for row in range(-size_cells.y + 1, south_row):
			var cell := Vector2i(dx, row)
			if not cells.has(cell):
				result.append(cell)
	return result


## Fades the prop (someone stands behind it) or shows it solid again.
func set_faded(faded: bool) -> void:
	modulate.a = FADED_ALPHA if faded else 1.0


## The sprite at native size, bottom-left on the anchor cell, plus the footprint guides in the editor or with
## `show_footprint`.
func _draw() -> void:
	if texture != null:
		var px_region: Rect2 = get_pixel_region()
		draw_texture_rect_region(texture, Rect2(0.0, float(Grid.TILE_PX) - px_region.size.y, px_region.size.x, px_region.size.y), px_region)
	if Engine.is_editor_hint():
		_draw_editor_guides()
	elif show_footprint:
		for offset in get_footprint_offsets():
			var outline := Color(0.55, 0.62, 0.80, 0.5) if tile_type == SimGridMap.TileType.PILLAR else Color(0.35, 0.78, 0.95, 0.6)
			if pass_axis != SimGridMap.PassAxis.ALL:
				outline = Color(0.45, 0.95, 0.72, 0.7)
			draw_rect(Rect2(Vector2(offset * Grid.TILE_PX), Vector2.ONE * Grid.TILE_PX).grow(-1.5), outline, false, 1.0)


func _draw_editor_guides() -> void:
	var tint := Color(0.95, 0.35, 0.25, 0.35) if pass_axis == 0 else Color(0.35, 0.95, 0.60, 0.35)
	for offset in get_footprint_offsets():
		draw_rect(Rect2(float(offset.x * Grid.TILE_PX), float(offset.y * Grid.TILE_PX), Grid.TILE_PX, Grid.TILE_PX), tint, true)
