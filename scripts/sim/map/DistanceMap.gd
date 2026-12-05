class_name DistanceMap
extends RefCounted
## Steps from every tile to the nearest of a set of goal tiles: one breadth-first search outward from the goals,
## over walkable tiles and the map's one-way edges (chair rows), with `walls` closed. An enemy walks downhill on it
## (`EnemyMoves`); every enemy with the same goals and the same walls shares one.

const UNREACHABLE: int = 1 << 30

var _steps: Dictionary[Vector2i, int] = {}


func _init(map: SimGridMap, goals: Array[Vector2i], walls: Dictionary[Vector2i, bool]) -> void:
	var queue: Array[Vector2i] = []
	for goal in goals:
		if map.is_walkable(goal) and not walls.has(goal) and not _steps.has(goal):
			_steps[goal] = 0
			queue.append(goal)
	var head: int = 0
	while head < queue.size():
		var at: Vector2i = queue[head]
		head += 1
		for d: Vector2i in Grid.CARDINALS:
			var from_cell: Vector2i = at + d
			if _steps.has(from_cell) or walls.has(from_cell) or not map.is_walkable(from_cell):
				continue
			if not map.can_move_between(from_cell, at):
				continue
			_steps[from_cell] = _steps[at] + 1
			queue.append(from_cell)


## Steps from `cell` to the nearest goal, or `UNREACHABLE`.
func steps_from(cell: Vector2i) -> int:
	return _steps.get(cell, UNREACHABLE)
