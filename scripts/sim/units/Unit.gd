class_name Unit
extends RefCounted
## A character on the combat grid. Owns its cell, facing and action energy.
## Its facing changes in three places only (stealth.md, Turning): a step faces the step (`step_to`), an action aimed
## at a unit next to it faces that unit (`face_target`: an attack, a grab, a revive), and a turn sets it outright
## (`turn_to`: `TurnAction`, a Dash landing, the turn that comes with breaking free). Every change is logged where it
## happens, as `CombatEvents.Turned`, while the unit is in a combat (`bind_log`); `place` puts it somewhere silently.

## Where a tile is relative to a unit's facing (`side_of`).
enum Side {
	NONE = 0, ## Not one of the 4 tiles that share an edge with its cell
	FRONT = 1,
	SIDE = 2,
	BACK = 3,
}

## Its name in the log: an enemy's own id, `&"protagonist"`, `&"heroine"`.
var id: StringName = &"unit"
var cell: Vector2i = Vector2i.ZERO
## Which way it looks. Setting it to a new value is a turn, logged as `CombatEvents.Turned`, a step's turn included.
var facing: Vector2:
	get:
		return _facing
	set(value):
		if value == _facing:
			return
		var before: Vector2 = _facing
		_facing = value
		var log: CombatLog = combat_log()
		if log != null:
			log.add(CombatEvents.Turned.new(self, before, value))
var energy: ActionEnergy = ActionEnergy.new()
## The tiles it has passed through since the end of the last tick, in order, starting where it stood then. What an
## enemy that lost sight of it knows of its move is read from this (`PatrolSenses`, stealth.md Tracking).
var moved_through: Array[Vector2i] = []
## Who it knows about, and how (`Awareness`): an enemy's memory of him and her, and her record of enemies
## (`KnownEnemy`).
var awareness: Dictionary[Unit, Awareness] = {}
## It has turned in place (`TurnAction`) this tick, so it may not again until the next one (stealth.md, Turning).
var turned_in_place: bool = false
## It has struck this tick (`FightSystem.strike`): one strike a tick, whatever it comes from.
var attacked_this_tick: bool = false
## What it does, for an AI unit (`Brain`): its decisions and its pace. Null for him: the player decides.
var brain: Brain = null
## What it notices, for an AI unit (`Senses`). Null for him: what he sees is `PlayerSight`.
var senses: Senses = null

var _facing: Vector2 = Vector2.RIGHT
## The log of the combat it is in (`bind_log`), held weakly: the log's events hold the unit.
var _log_ref: WeakRef = null


func _init(p_cell: Vector2i = Vector2i.ZERO, p_facing: Vector2 = Vector2.RIGHT) -> void:
	place(p_cell, p_facing)


## Puts it in a combat whose log hears its changes.
func bind_log(log: CombatLog) -> void:
	_log_ref = weakref(log) if log != null else null


## The log of the combat it is in, or null.
func combat_log() -> CombatLog:
	return _log_ref.get_ref() as CombatLog if _log_ref != null else null


## Puts it on `p_cell` facing `p_facing` without a step or a turn (setting up a combat, arranging a test): nothing is
## logged.
func place(p_cell: Vector2i, p_facing: Vector2) -> void:
	cell = p_cell
	_facing = p_facing


## Energy one action costs the unit now (its speed): its brain's pace.
func get_action_energy_cost(world: WorldView) -> int:
	return brain.pace(self, world) if brain != null else world.balance.pace.base_tick_energy_threshold


## Up and able to act: not knocked out, down or collapsed.
func is_standing() -> bool:
	return true


## Other units cannot step onto its tile. A unit lying on the floor that others may step over does not block.
func blocks_its_tile() -> bool:
	return is_standing()


## The tiles it covers. One for every unit today; a 2x2 boss will cover four.
func get_cells() -> Array[Vector2i]:
	return [cell] as Array[Vector2i]


## Its eyes (stealth.md, Vision): him and her look through a cone of `player_vision_tiles`; an enemy overrides it.
func get_viewer(world: WorldView) -> Viewer:
	return Viewer.new(cell, facing, world.balance.vision.player_vision_tiles, world.balance.vision.vision_cone_angle_deg)


## What the unit does with its next action (its brain decides), or null to do nothing and keep its energy.
func decide(world: WorldView) -> Action:
	return brain.decide(self, world) if brain != null else null


## Which side of this unit `other_cell` is on, from its facing snapped to the nearest cardinal: the tile ahead is
## `FRONT`, the one behind `BACK`, the two beside `SIDE`. `NONE` for a tile that shares no edge with its cell.
func side_of(other_cell: Vector2i) -> Unit.Side:
	if not Grid.is_next_to(cell, other_cell):
		return Unit.Side.NONE
	var ahead := Vector2i(snap_cardinal(facing))
	var offset: Vector2i = other_cell - cell
	if offset == ahead:
		return Unit.Side.FRONT
	if offset == -ahead:
		return Unit.Side.BACK
	return Unit.Side.SIDE


# ==============================================================================
# Who it knows about
# ==============================================================================

## It remembers a tile it saw `other` on.
func knows_of(other: Unit) -> bool:
	return awareness.has(other)


## The last tile it saw `other` on, or `Grid.NO_CELL` when it knows nothing of it.
func last_seen_cell(other: Unit) -> Vector2i:
	return awareness[other].last_cell if awareness.has(other) else Grid.NO_CELL


## It is on `!` because of `other`. The only reading of "aware" (combat.md, Damage); `?` is not.
func is_aware_of(other: Unit) -> bool:
	return awareness.has(other) and awareness[other].level == Awareness.Level.ALERT


func awareness_level(other: Unit) -> Awareness.Level:
	return awareness[other].level if awareness.has(other) else Awareness.Level.NONE


## It saw `other` on `seen_cell`. Its level toward `other` stays as it was unless `level` raises it.
func remember(other: Unit, seen_cell: Vector2i, level: Awareness.Level = Awareness.Level.NONE) -> void:
	if awareness.has(other):
		awareness[other].last_cell = seen_cell
		awareness[other].level = maxi(awareness[other].level, level) as Awareness.Level
	else:
		awareness[other] = Awareness.new(level, seen_cell)


## Sets its level toward `other`, which it must already know of.
func set_awareness_level(other: Unit, level: Awareness.Level) -> void:
	if awareness.has(other):
		awareness[other].level = level


## It noticed `other` on `seen_cell`: one step up, from nothing to `?` and from `?` to `!`.
func notice(other: Unit, seen_cell: Vector2i) -> void:
	var raised: int = mini(awareness_level(other) + 1, Awareness.Level.ALERT)
	remember(other, seen_cell, raised as Awareness.Level)


func forget(other: Unit) -> void:
	awareness.erase(other)


## The tile of this unit that shares an edge with a tile of `other`, or `Grid.NO_CELL` when none does. For a unit
## of one tile it is that tile; a bigger unit touches others with one of its tiles.
func cell_next_to(other: Unit) -> Vector2i:
	for mine in get_cells():
		for theirs in other.get_cells():
			if Grid.is_next_to(mine, theirs):
				return mine
	return Grid.NO_CELL


## A tile of this unit shares an edge with a tile of `other`: what contact, fights and attacks mean by "next to".
func is_next_to(other: Unit) -> bool:
	return cell_next_to(other) != Grid.NO_CELL


## Which side of this unit `other` is on (`side_of`), read from the tile of `other` that touches it.
func side_of_unit(other: Unit) -> Unit.Side:
	var theirs: Vector2i = other.cell_next_to(self)
	return Unit.Side.NONE if theirs == Grid.NO_CELL else side_of(theirs)


## Its move since the end of the last tick (`moved_through`), or just its tile when it has not moved.
func get_moved_through() -> Array[Vector2i]:
	if moved_through.is_empty():
		return [cell] as Array[Vector2i]
	return moved_through


## Records that it went from where it stood over `cells` (each tile after its current one).
func record_move(cells: Array[Vector2i]) -> void:
	if moved_through.is_empty():
		moved_through.append(cell)
	moved_through.append_array(cells)


## Walks onto the neighbouring `to_cell`, facing the step.
func step_to(to_cell: Vector2i) -> void:
	facing = snap_cardinal(Vector2(to_cell - cell))
	cell = to_cell


## Faces the unit on `target`, which its action is aimed at: the cardinal direction of that tile (unchanged when
## `target` is its own tile).
func face_target(target: Vector2i) -> void:
	var dir := Vector2(target - cell)
	if dir.length_squared() > 0.01:
		facing = snap_cardinal(dir)


## Faces `direction` (any way, not only a cardinal one; unchanged for a zero vector).
func turn_to(direction: Vector2) -> void:
	if direction.length_squared() > 0.01:
		facing = direction.normalized()


static func snap_cardinal(dir: Vector2) -> Vector2:
	if absf(dir.x) >= absf(dir.y):
		return Vector2.RIGHT if dir.x >= 0.0 else Vector2.LEFT
	return Vector2.DOWN if dir.y >= 0.0 else Vector2.UP
