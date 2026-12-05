class_name PatrolSenses
extends Senses
## The standard enemy's senses and the alert states they move it through (stealth.md, Detection): `PATROL` ->
## `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick freeze)` -> `ALERT (!)`, and `INVESTIGATE (?)` for a noise or a lost
## sighting. Anything that draws it more overrides scent, and the newest noise or sighting wins. A patrol or a
## drifter that sees someone freezes on `?` first; an investigator, already on `?`, goes straight to `!`.

## A look between its steps froze it on `?` this tick, so the look at the end of the tick does not also raise `!`.
var _froze_mid_tick: bool = false


## A noise reaches it (stealth.md, Noise): patrolling, drifting or already investigating, it goes to `INVESTIGATE`
## and heads for the source, the newest noise replacing the tile it was after (a lost sighting too). Frozen on `?`,
## on `!`, or fighting or holding someone, it ignores noise.
func hear(unit: Unit, world: WorldView, noise_cell: Vector2i, _source: Unit) -> void:
	var e := unit as Enemy
	if not e.is_active() or world.is_engaged(e):
		return
	if e.state in [Enemy.State.PATROL, Enemy.State.SCENT_DRIFT, Enemy.State.INVESTIGATE]:
		e.state = Enemy.State.INVESTIGATE
		e.investigate_target_cell = noise_cell


## Patrolling or drifting inside her ring, it drifts toward the tile she stands on now. Anything else it is doing
## (investigating, `?`, `!`, a fight or a hold) draws it more, and the scent is ignored. Outside the ring a drifter
## keeps going to the last tile it smelled her on.
func smell(unit: Unit, world: WorldView) -> bool:
	var e := unit as Enemy
	if not e.is_active() or world.is_engaged(e) or not (e.state == Enemy.State.PATROL or e.state == Enemy.State.SCENT_DRIFT):
		return false
	var aura_radius_tiles: float = world.condition.scent_radius()
	if aura_radius_tiles <= 0.01:
		if e.state == Enemy.State.SCENT_DRIFT:
			e.state = Enemy.State.PATROL
			e.investigate_target_cell = Grid.NO_CELL
		return false
	if not Grid.within(e.cell, world.heroine.cell, aura_radius_tiles):
		return false
	var picked_up: bool = e.state == Enemy.State.PATROL
	e.state = Enemy.State.SCENT_DRIFT
	e.investigate_target_cell = world.heroine.cell
	return picked_up


## Sight check at the end of a tick: a first sighting freezes it for one tick (`?` toward who it saw); still in sight
## at the next check, it raises `!` on them. Breaking sight during the freeze sends it to `INVESTIGATE`, at its
## walking pace and still on `?`: to the last tile of their move it saw, plus one step in that move's direction
## (`_last_seen_on_move`). An investigator that sees someone goes straight to `!`.
## Every sighting updates what it remembers of that unit (`Unit.awareness`); reaching a remembered cell and not
## seeing the target there forgets it, and an ALERT enemy with nothing left to chase returns to its patrol. A chaser
## that sees someone new freezes on `?` for them (`_new_target`).
func look(unit: Unit, world: WorldView) -> Enemy.VisionResult:
	var e := unit as Enemy
	var result := Enemy.VisionResult.new()
	if not e.is_active() or world.is_engaged(e):
		return result

	var her: Heroine = world.heroine
	var him: Protagonist = world.protagonist
	var chasing: Unit = e.select_chase_target(world) if e.state == Enemy.State.ALERT else null
	var sees_heroine: bool = e.sees_unit_on(world, her.cell)
	var sees_protagonist: bool = e.sees_unit_on(world, him.cell)
	_update_memory(e, world, her, sees_heroine)
	_update_memory(e, world, him, sees_protagonist)
	_look_for_him_while_waiting(e, world, sees_protagonist)

	if _froze_mid_tick:
		_froze_mid_tick = false # The freeze it began during its turn holds through the next tick
		return result

	var lost: bool = not (sees_heroine if chasing == her else sees_protagonist)
	var noticed: Unit = _new_target(world, chasing, sees_heroine, sees_protagonist, lost)
	if noticed != null:
		_freeze_on(e, world, noticed)
		result.spotted = true
		result.target = noticed
		result.target_cell = noticed.cell
		return result

	if sees_heroine or sees_protagonist:
		var seen: Unit = her if sees_heroine else him
		result.spotted = true
		result.target = seen
		result.target_cell = seen.cell
		e.investigate_target_cell = seen.cell
		if e.state == Enemy.State.SUSPICIOUS or e.state == Enemy.State.INVESTIGATE:
			e.state = Enemy.State.ALERT
			e.set_awareness_level(seen, Awareness.Level.ALERT)
			result.transitioned_to_alert = true
		elif e.state != Enemy.State.ALERT:
			e.state = Enemy.State.SUSPICIOUS
			e.set_awareness_level(seen, Awareness.Level.SUSPICIOUS)
		return result

	if e.state == Enemy.State.SUSPICIOUS:
		e.state = Enemy.State.INVESTIGATE
		for lost_unit: Unit in [her, him]:
			if e.awareness_level(lost_unit) == Awareness.Level.SUSPICIOUS:
				var on_move: Vector2i = _last_seen_on_move(e, world, lost_unit)
				if on_move != Grid.NO_CELL:
					e.investigate_target_cell = on_move
				e.set_awareness_level(lost_unit, Awareness.Level.NONE) # It lost them during the freeze
	elif e.state == Enemy.State.ALERT and not e.knows_of(her) and not e.knows_of(him):
		e.state = Enemy.State.PATROL
		e.investigate_target_cell = Grid.NO_CELL
	elif e.state == Enemy.State.INVESTIGATE and _check_remembered_cell(e, world, e.investigate_target_cell) == Grid.NO_CELL:
		e.state = Enemy.State.PATROL # It sees the tile and nothing is there
		e.investigate_target_cell = Grid.NO_CELL
	return result


## A look for its target before one of its actions. Seeing its target, it knows where the target stands. Not seeing
## it before its first action, it takes the last tile of the target's move it saw, plus one step in that move's
## direction (`_last_seen_on_move`). It freezes on `?` for someone new, dropping the rest of its turn: the free
## heroine while it is after him, or him once it has lost her, meaning it does not see her now and will not at the
## end of the steps it has left this turn. An investigator that walks into view of someone raises `!` and chases
## from the next tick.
func look_mid_turn(unit: Unit, world: WorldView, steps_left: int, first: bool) -> bool:
	var e := unit as Enemy
	if e.state == Enemy.State.INVESTIGATE and not world.is_engaged(e) and not world.is_in_fire(e):
		return _alert_on_sight(e, world) != null
	if not e.is_alerted() or world.is_engaged(e) or world.is_in_fire(e):
		return false
	var chased: Unit = e.select_chase_target(world)
	if chased == null:
		return false
	var chases_her: bool = chased == world.heroine
	var sees_heroine: bool = e.sees_unit_on(world, world.heroine.cell)
	var sees_protagonist: bool = e.sees_unit_on(world, world.protagonist.cell)
	var sees_chased: bool = sees_heroine if chases_her else sees_protagonist
	_look_for_him_while_waiting(e, world, sees_protagonist)
	if sees_chased:
		e.remember(chased, chased.cell)
	elif first:
		var known: Vector2i = _last_seen_on_move(e, world, chased)
		if known != Grid.NO_CELL:
			e.remember(chased, known)
	var lost: bool = (
		not sees_chased
		and chases_her
		and sees_protagonist
		and not _would_see_after(e, world, chased.cell, steps_left)
	)
	var noticed: Unit = _new_target(world, chased, sees_heroine, sees_protagonist, lost)
	if noticed == null:
		return false
	_freeze_on(e, world, noticed)
	_froze_mid_tick = true
	return true


## An investigator (`?`) that sees him or her before its turn goes to `!` and chases on this tick.
func look_before_turn(unit: Unit, world: WorldView) -> Unit:
	var e := unit as Enemy
	if e.state != Enemy.State.INVESTIGATE or not e.is_active() or world.is_engaged(e):
		return null
	return _alert_on_sight(e, world)


## An investigator that sees her or him (her first: she takes priority) raises `!` on them. Returns who, or null.
func _alert_on_sight(e: Enemy, world: WorldView) -> Unit:
	for unit: Unit in [world.heroine, world.protagonist]:
		if e.sees_unit_on(world, unit.cell):
			e.alert_on(unit, unit.cell)
			return unit
	return null


## Seeing `unit`, it remembers the tile; not seeing it, it forgets it once it is next to the remembered tile and sees
## it empty (`_check_remembered_cell`).
func _update_memory(e: Enemy, world: WorldView, unit: Unit, sees: bool) -> void:
	if sees:
		e.remember(unit, unit.cell)
	elif e.knows_of(unit) and _check_remembered_cell(e, world, e.last_seen_cell(unit)) == Grid.NO_CELL:
		e.forget(unit)


## Waiting by her (`Enemy.is_waiting_by_her`): seeing him puts it on `!` for him, so it goes for him; seeing the tile
## where it last saw him empty, at any distance, it forgets him and stays with her.
func _look_for_him_while_waiting(e: Enemy, world: WorldView, sees_protagonist: bool) -> void:
	if not e.is_waiting_by_her(world):
		return
	var him: Protagonist = world.protagonist
	if sees_protagonist:
		e.remember(him, him.cell, Awareness.Level.ALERT)
	elif e.knows_of(him) and e.sees_cell(world, e.last_seen_cell(him)):
		e.forget(him)


## Who a chaser (after `chasing`) freezes on `?` for (stealth.md, A new target): the free heroine when it is after
## him, since she takes priority; him when it has `lost` her. Null for nobody.
func _new_target(world: WorldView, chasing: Unit, sees_heroine: bool, sees_protagonist: bool, lost: bool) -> Unit:
	if chasing == world.protagonist and sees_heroine and not world.pins.is_held(world.heroine):
		return world.heroine
	if chasing == world.heroine and lost and sees_protagonist:
		return world.protagonist
	return null


## Freezes on `?` for `who`, remembering where they stand. Turning to him means it has given up on her.
func _freeze_on(e: Enemy, world: WorldView, who: Unit) -> void:
	e.remember(who, who.cell)
	e.set_awareness_level(who, Awareness.Level.SUSPICIOUS)
	if who == world.protagonist:
		e.forget(world.heroine)
	e.investigate_target_cell = who.cell
	e.state = Enemy.State.SUSPICIOUS


## Where it should look for `unit`, which it no longer sees: the last tile of its move since the end of the last
## tick that it saw (`Unit.moved_through`, a Dash included), then one more tile in the direction of that move, when
## it can walk there. `Grid.NO_CELL` when it saw none of the move.
func _last_seen_on_move(e: Enemy, world: WorldView, unit: Unit) -> Vector2i:
	var path: Array[Vector2i] = unit.get_moved_through()
	var last: int = path.size() - 1
	for i in range(last, -1, -1):
		if not e.sees_unit_on(world, path[i]):
			continue
		if i == last:
			return path[i]
		var ahead := Vector2i(Unit.snap_cardinal(Vector2(path[last] - path[i])))
		var beyond: Vector2i = path[i] + ahead
		return beyond if world.map.can_move_between(path[i], beyond) else path[i]
	return Grid.NO_CELL


## Whether, after the `steps` it has left this turn toward its chase goal, it would see `target_cell`.
func _would_see_after(e: Enemy, world: WorldView, target_cell: Vector2i, steps: int) -> bool:
	var path: Array[Vector2i] = world.planned_path(e, steps)
	var at: Vector2i = path[path.size() - 1]
	var looking: Vector2 = e.facing if path.size() < 2 else Vector2(at - path[path.size() - 2])
	return (
		Sight.sees(world.map, e.get_viewer(world).at(at, looking), target_cell, world.balance.vision.vision_tile_min_coverage)
		and not Sight.is_hidden_behind_low_cover(world.map, at, target_cell)
	)


## Next to a remembered cell where the target is not seen: if it can see that cell, the target is gone and the
## memory clears; if it is looking the other way, it keeps it, and its next turn is a turn toward the cell.
func _check_remembered_cell(e: Enemy, world: WorldView, remembered: Vector2i) -> Vector2i:
	if remembered == Grid.NO_CELL or (remembered != e.cell and not Grid.is_next_to(e.cell, remembered)):
		return remembered
	if remembered == e.cell or e.sees_cell(world, remembered):
		return Grid.NO_CELL
	return remembered
