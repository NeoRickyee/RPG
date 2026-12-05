class_name WallCameraView
extends Node2D
## A wall camera: the bracket on the wall face, the housing, and the lens in front of it with its pulse
## (`PulseRing`). The node sits on the lens (`WallCamera.light_origin`), which is also its sort line. Drawn once.

var camera: WallCamera


func _init(p_camera: WallCamera) -> void:
	camera = p_camera
	position = camera.light_origin * float(Grid.TILE_PX)
	add_child(PulseRing.new(3.5, 7.5, TAU / 4.0, Color(0.0, 0.90, 1.0, 0.50), 0.8))


func _draw() -> void:
	var facing := Vector2(camera.facing)
	var edge: Vector2 = (camera.mount_edge - camera.light_origin) * float(Grid.TILE_PX)
	var perp := Vector2(-facing.y, facing.x)
	draw_line(edge - perp * 4.0, edge + perp * 4.0, Color("#2B3040"), 2.0)
	draw_line(edge, Vector2.ZERO, Color("#1A1E2B"), 2.5)
	draw_circle(Vector2.ZERO, 4.25, Color("#0A0C12"))
	draw_circle(Vector2.ZERO, 3.0, Palette.ALLY)
