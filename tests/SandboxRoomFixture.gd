class_name SandboxRoomFixture
extends RefCounted
## The sandbox room as text, for sim tests: the same layout as the room painted in `StealthSandbox.tscn`
## (`test_room_view.gd` checks that the two agree). `P` is a tall cabinet, `L` a low locker, `~` contaminated water.

const CAMERA_CELL := Vector2i(14, 1)


static func build_map(wall_camera_radius_tiles: float) -> SimGridMap:
	var map := SimGridMap.from_rows([
		"#####################",
		"#...................#",
		"#...................#",
		"#...................#",
		"#....P....P....P....#",
		"#....P.........P....#",
		"#...........L.......#",
		"#.......LL..........#",
		"#...........L.......#",
		"#....P.........P....#",
		"#....P....P....P....#",
		"#...................#",
		"#.........~~........#",
		"#...................#",
		"#####################",
	])
	map.add_wall_camera(CAMERA_CELL, wall_camera_radius_tiles)
	return map
