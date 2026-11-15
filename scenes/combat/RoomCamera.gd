class_name RoomCamera
extends Camera2D
## Frames the room in the tactical view (the left 70% of the screen, `docs/design/ui.md`) and follows the
## protagonist. It never shows past the room's edges; a room smaller than the view sits in its top-left corner.
## The camera is anchored on its top-left corner, so `position` is the room pixel shown there.

## The tactical view on screen, in screen pixels.
const VIEW_SIZE_PX := Vector2(1344.0, 1080.0)
## Room px shown above the room's first row: the north wall's face rises that far.
const TOP_MARGIN_PX: float = 42.0

var room: RoomView = null


func _process(_delta: float) -> void:
	if room == null or room.sim == null or room.map == null:
		return
	var pawn: PawnView = room.pawns.get(room.sim.protagonist)
	if pawn != null:
		position = get_view_origin(pawn.position, Vector2(room.map.width, room.map.height) * float(Grid.TILE_PX), VIEW_SIZE_PX / zoom)


## The room pixel to show in the top-left corner so that `focus` is centred, without leaving the room.
static func get_view_origin(focus: Vector2, room_size: Vector2, view_size: Vector2) -> Vector2:
	var lowest := Vector2(0.0, -TOP_MARGIN_PX)
	var highest := Vector2(maxf(lowest.x, room_size.x - view_size.x), maxf(lowest.y, room_size.y - view_size.y))
	return (focus - view_size * 0.5).clamp(lowest, highest)
