class_name PatrolBrain
extends Brain
## The standard enemy's decisions: walk its route (`Enemy.patrol_waypoints`), drift on her scent, investigate, and
## chase (stealth.md, Detection; combat.md, target priority). It names where to go (`WalkAction`); which tile it steps
## onto is chosen with every other enemy's step (`EnemyMoves`). What it notices is its `PatrolSenses`.

## The waypoint it is walking to.
var current_waypoint_index: int = 0
## Which way it walks its route: +1 forward, -1 back (it turns back when blocked, `note_blocked`).
var _route_step: int = 1
## Ticks in a row it has been blocked.
var _blocked_ticks: int = 0


## Run out of fire, wait while a fight or a hold keeps it in place, or walk toward its goal (`goal`).
func decide(unit: Unit, world: WorldView) -> Action:
	var enemy := unit as Enemy
	if not enemy.is_active():
		return null
	if world.is_in_fire(enemy) and not world.pins.is_holding(enemy):
		return WalkAction.out_of_the_fire() # It drops whatever it was doing, a fight included
	if world.pins.is_holding(enemy) or (world.fights.has(enemy) and enemy.type.fight_holds_in_place):
		return WaitAction.new()
	var target: Vector2i = goal(enemy, world)
	if target == Grid.NO_CELL:
		return idle_action(enemy, world)
	var chases_her: bool = enemy.state == Enemy.State.ALERT and enemy.select_chase_target(world) == world.heroine
	if chases_her and enemy.type.paths_to_her_back and not world.pins.is_held(world.heroine):
		target = _her_back_tile(world, target)
	return WalkAction.new(target, chases_her, target if enemy.state == Enemy.State.ALERT else Grid.NO_CELL)


## Energy per action, by what it is doing: its chase speed on `!`, its drift speed on `~`, its walking pace otherwise.
func pace(unit: Unit, _world: WorldView) -> int:
	var enemy := unit as Enemy
	match enemy.state:
		Enemy.State.SCENT_DRIFT:
			return enemy.type.scent_drift_energy_cost
		Enemy.State.ALERT:
			return enemy.type.chase_speed
	return enemy.type.patrol_energy_cost


## The tile its next step heads for, or `Grid.NO_CELL` when it stays put (a frozen `?` enemy never moves, nor one
## already where it is going): a waypoint, a scent origin or investigated tile, or the last place it saw its target.
func goal(enemy: Enemy, world: WorldView) -> Vector2i:
	if not enemy.is_active() or enemy.state == Enemy.State.SUSPICIOUS:
		return Grid.NO_CELL
	var target: Vector2i = enemy.cell
	match enemy.state:
		Enemy.State.PATROL:
			if not enemy.patrol_waypoints.is_empty():
				target = enemy.patrol_waypoints[_patrol_goal_index(enemy, enemy.cell)]
		Enemy.State.SCENT_DRIFT, Enemy.State.INVESTIGATE:
			if enemy.investigate_target_cell != Grid.NO_CELL:
				target = enemy.investigate_target_cell
		Enemy.State.ALERT:
			target = enemy.get_chase_goal(world)
	return target if target != enemy.cell else Grid.NO_CELL


## Not stepping: waiting by her, it looks where it last saw him; next to the tile it is after and looking away, it
## turns to it.
func idle_action(unit: Unit, world: WorldView) -> Action:
	var enemy := unit as Enemy
	var his_tile: Vector2i = enemy.last_seen_cell(world.protagonist)
	if enemy.is_waiting_by_her(world) and his_tile != Grid.NO_CELL and not enemy.sees_cell(world, his_tile):
		return TurnAction.new(Unit.snap_cardinal(Vector2(his_tile - enemy.cell)))
	var target: Vector2i = goal(enemy, world)
	if (
		enemy.state in [Enemy.State.ALERT, Enemy.State.INVESTIGATE]
		and target != Grid.NO_CELL
		and Grid.is_next_to(enemy.cell, target)
		and not enemy.sees_cell(world, target)
	):
		return TurnAction.new(Vector2(target - enemy.cell))
	return null


## The arrival bookkeeping: a patrol heads for the waypoint it walked toward, and moves on to the next one once it
## reaches it; a drift that reached the scent origin goes back to patrolling.
func stepped(unit: Unit, from_cell: Vector2i) -> void:
	var enemy := unit as Enemy
	var waypoints: Array[Vector2i] = enemy.patrol_waypoints
	if enemy.state == Enemy.State.PATROL and waypoints.size() > 1:
		var heading: int = _patrol_goal_index(enemy, from_cell)
		var arrived: bool = enemy.cell == waypoints[heading]
		current_waypoint_index = posmod(heading + _route_step, waypoints.size()) if arrived else heading
	elif enemy.state == Enemy.State.SCENT_DRIFT and enemy.cell == enemy.investigate_target_cell:
		enemy.state = Enemy.State.PATROL
		enemy.investigate_target_cell = Grid.NO_CELL


## A patrol blocked for `patrol_blocked_ticks` ticks in a row (two patrols meeting head-on in a corridor) turns back
## to its previous waypoint and walks its route the other way.
func note_blocked(unit: Unit, world: WorldView, was_blocked: bool) -> void:
	var enemy := unit as Enemy
	if not was_blocked:
		_blocked_ticks = 0
		return
	_blocked_ticks += 1
	var count: int = enemy.patrol_waypoints.size()
	if enemy.state != Enemy.State.PATROL or count < 2 or _blocked_ticks < world.balance.patrol_blocked_ticks:
		return
	_blocked_ticks = 0
	var heading: int = _patrol_goal_index(enemy, enemy.cell)
	_route_step = -_route_step
	current_waypoint_index = posmod(heading + _route_step, count)


## The waypoint it walks to from `at`: the current one, or the next one while it stands on the current one.
func _patrol_goal_index(enemy: Enemy, at: Vector2i) -> int:
	var count: int = enemy.patrol_waypoints.size()
	var index: int = posmod(current_waypoint_index, count)
	if count > 1 and at == enemy.patrol_waypoints[index]:
		return posmod(index + _route_step, count)
	return index


## Her back tile (the one behind her facing) when it can stand there; `fallback` otherwise. Kinds that go for her
## back read it (`EnemyType.paths_to_her_back`).
func _her_back_tile(world: WorldView, fallback: Vector2i) -> Vector2i:
	var her: Heroine = world.heroine
	var back: Vector2i = her.cell - Vector2i(Unit.snap_cardinal(her.facing))
	return back if world.map.is_walkable(back) else fallback
