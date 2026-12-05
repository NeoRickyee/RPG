@tool
class_name WallCameraMarker
extends Node2D
## A wall camera of the room (stealth.md, Vision), placed by hand like a prop: a child of the `Room` node, or of a
## node at its origin. Snap it to the 32px grid on the wall cell it hangs on, or on the floor cell in front of a
## wall; `RoomLoader` hangs a `WallCamera` there (`WallCamera.mount`). An editor guide only, never shown in the game:
## in the editor it draws its cell, its facing and how far its light reaches (walls do not cut the guide).

enum Facing { AUTO, DOWN, UP, LEFT, RIGHT }

const FACING_VECTORS: Array[Vector2i] = [Vector2i.ZERO, Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]
const GUIDE_COLOR := Color(0.0, 0.9, 1.0)

## Which way it looks into the room. `AUTO` faces the free floor next to its wall.
@export var facing: Facing = Facing.AUTO:
	set(value):
		facing = value
		queue_redraw()
## How far it lights, in tiles; 0 is the default, `wall_camera_radius_tiles`.
@export_range(0.0, 20.0, 0.5) var radius_tiles: float = 0.0:
	set(value):
		radius_tiles = value
		queue_redraw()
## 360 lights all round it; less lights a cone along its facing.
@export_range(10.0, 360.0, 5.0) var cone_angle_deg: float = 360.0:
	set(value):
		cone_angle_deg = value
		queue_redraw()


func _ready() -> void:
	if not Engine.is_editor_hint():
		visible = false


## The cell it stands on, in the cells of the painted room.
func get_cell() -> Vector2i:
	return Vector2i((position / Grid.TILE_PX).floor())


func get_facing() -> Vector2i:
	return FACING_VECTORS[facing]


## Its reach in tiles: its own, or `default_radius_tiles` when it has none.
func get_radius_tiles(default_radius_tiles: float) -> float:
	return radius_tiles if radius_tiles > 0.0 else default_radius_tiles


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var rect := Rect2(-position.posmod(Grid.TILE_PX), Vector2(Grid.TILE_PX, Grid.TILE_PX)).grow(-3.0)
	draw_rect(rect, Color(GUIDE_COLOR, 0.3), true)
	draw_rect(rect, GUIDE_COLOR, false, 1.5)
	var centre: Vector2 = rect.get_center()
	var balance := load(GameStateBus.DEFAULT_BALANCE_PATH) as BalanceConfig
	var reach: float = get_radius_tiles(balance.vision.wall_camera_radius_tiles if balance != null else 0.0) * Grid.TILE_PX
	var look := Vector2(get_facing())
	if cone_angle_deg >= 359.9 or look == Vector2.ZERO:
		draw_arc(centre, reach, 0.0, TAU, 64, Color(GUIDE_COLOR, 0.6), 1.0)
	else:
		var half: float = deg_to_rad(cone_angle_deg) * 0.5
		draw_arc(centre, reach, look.angle() - half, look.angle() + half, 32, Color(GUIDE_COLOR, 0.6), 1.0)
		draw_line(centre, centre + look.rotated(-half) * reach, Color(GUIDE_COLOR, 0.6), 1.0)
		draw_line(centre, centre + look.rotated(half) * reach, Color(GUIDE_COLOR, 0.6), 1.0)
	if look != Vector2.ZERO:
		draw_line(centre, centre + look * 12.0, Color.WHITE, 2.0)
