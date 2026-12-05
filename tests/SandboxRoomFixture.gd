class_name SandboxRoomFixture
extends RefCounted
## The sandbox room as text, for sim tests: the same layout as the room painted in `scenes/rooms/SandboxRoom.tscn`
## (`test_room_view.gd` checks that the two agree). `P` is a tall cabinet, `L` a low locker, `~` contaminated water.

const CAMERA_CELL := Vector2i(14, 1)


## The tiles; the wall camera hangs on `CAMERA_CELL`.
static func build_map() -> SimGridMap:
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
	return map
