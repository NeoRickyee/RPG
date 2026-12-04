class_name WallCamera
extends RefCounted
## A wall-mounted camera and the light it casts. Positions are in tile units. `mount` hangs one on a map, and a
## `CameraLight` in the combat's `LightSystem` lights the cells it covers.

## How far the lens sits in front of the wall face, in tiles.
const LENS_OFFSET_TILES: float = 0.1875

var playable_cell: Vector2i ## Floor cell in front of the mount
var wall_cell: Vector2i ## Wall cell the bracket is fixed to (same as `playable_cell` when free-standing)
var facing: Vector2i ## Direction from the wall into the room
var radius_tiles: float
var cone_angle_deg: float ## 360 = all around
var mount_edge: Vector2 ## Where the bracket meets the wall face
var light_origin: Vector2 ## The lens; light is measured from here


## Works out where a camera asked for at `cell` hangs. `cell` may be the wall cell itself or the floor cell in
## front of it; `facing` zero means "find the wall yourself".
static func mount(map: SimGridMap, cell: Vector2i, facing: Vector2i, radius_tiles: float, cone_angle_deg: float) -> WallCamera:
	var cam := WallCamera.new()
	cam.radius_tiles = radius_tiles
	cam.cone_angle_deg = cone_angle_deg
	cam.wall_cell = cell
	cam.playable_cell = cell
	cam.facing = facing
	if map.get_tile_type(cell) == SimGridMap.TileType.WALL:
		if facing == Vector2i.ZERO or not map.is_walkable(cell + facing):
			cam.facing = Vector2i.DOWN
			for dir: Vector2i in [Vector2i.DOWN, Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT]:
				if map.is_walkable(cell + dir):
					cam.facing = dir
					break
		if map.is_walkable(cell + cam.facing):
			cam.playable_cell = cell + cam.facing
	elif facing != Vector2i.ZERO and map.get_tile_type(cell - facing) == SimGridMap.TileType.WALL:
		cam.wall_cell = cell - facing
	else:
		# A floor cell: the bracket goes on a wall next to it, if there is one.
		cam.facing = Vector2i.DOWN if facing == Vector2i.ZERO else facing
		for dir: Vector2i in Grid.CARDINALS:
			if map.is_in_bounds(cell + dir) and map.get_tile_type(cell + dir) == SimGridMap.TileType.WALL:
				cam.wall_cell = cell + dir
				cam.facing = -dir
				break

	cam.mount_edge = map.cell_center(cam.playable_cell)
	cam.light_origin = cam.mount_edge
	if cam.wall_cell != cam.playable_cell:
		cam.mount_edge = map.cell_center(cam.wall_cell) + Vector2(cam.facing) * 0.5
		cam.light_origin = cam.mount_edge + Vector2(cam.facing) * LENS_OFFSET_TILES
	return cam


## The area it lights: a circle, or a cone along its facing, blocked like sight. `into_blockers` is for drawing
## (see `Sight.polygon`).
func get_light_polygon(map: SimGridMap, into_blockers: bool = false) -> PackedVector2Array:
	return Sight.polygon(map, light_origin, Vector2(facing), radius_tiles, cone_angle_deg, into_blockers)
