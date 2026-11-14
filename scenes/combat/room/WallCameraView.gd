class_name WallCameraView
extends Node2D
## A wall camera: the bracket on the wall face, the housing, and the pulsing lens in front of it. The node sits
## on the lens (`WallCamera.light_origin`), which is also its sort line.

var camera: SimGridMap.WallCamera
var _anim_time: float = 0.0


func _init(p_camera: SimGridMap.WallCamera) -> void:
	camera = p_camera
	position = camera.light_origin * float(Grid.TILE_PX)


func _process(delta: float) -> void:
	_anim_time += delta
	queue_redraw()


func _draw() -> void:
	var facing := Vector2(camera.facing)
	var edge: Vector2 = (camera.mount_edge - camera.light_origin) * float(Grid.TILE_PX)
	var perp := Vector2(-facing.y, facing.x)
	draw_line(edge - perp * 4.0, edge + perp * 4.0, Color("#2B3040"), 2.0)
	draw_line(edge, Vector2.ZERO, Color("#1A1E2B"), 2.5)
	draw_circle(Vector2.ZERO, 4.25, Color("#0A0C12"))
	draw_circle(Vector2.ZERO, 3.0, Color("#00E5FF"))
	draw_arc(Vector2.ZERO, 5.5 + 2.0 * sin(_anim_time * 4.0), 0.0, TAU, 24, Color(0.0, 0.90, 1.0, 0.50), 0.8)
