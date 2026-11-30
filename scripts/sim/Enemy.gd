class_name Enemy
extends Unit
## A hostile unit: identity, HP, alert state, what it remembers and its route. Every kind of enemy is this class;
## a kind is data (`type`, an `EnemyType` file) that names its numbers, its `brain` (what it does, `PatrolBrain`) and
## its `senses` (what it notices, `PatrolSenses`), so kinds mix parts instead of copying code. Contact, fights and
## pins are applied by `CombatSim`.

## The kind an enemy built without a type is (`EnemyTypes.PATROL`). Loaded when needed: the type file names scripts
## that read this class, so this class cannot preload the file.
const DEFAULT_TYPE_PATH: String = "res://data/enemies/patrol.tres"

## What it is doing. Who it knows about, and how alert it is to each, is its `awareness` (`Unit`). Whether it is
## holding someone or fighting her is not stored here: ask `PinSystem` and `FightSystem` (an enemy doing either stays
## `ALERT`).
enum State {
	PATROL = 0,
	SCENT_DRIFT = 1, ## `~` drifts at half speed toward the tile it last smelled her on
	SUSPICIOUS = 2, ## `?` 1-tick freeze after first spotting a target
	ALERT = 3, ## `!` chases the last place it saw a target; alerts allies in range
	INVESTIGATE = 4, ## `?` walks to the newest noise it heard or sighting it lost, until it sees that tile empty
}

## Result of one sight check.
class VisionResult:
	var spotted: bool = false
	var transitioned_to_alert: bool = false
	var target_cell: Vector2i = Grid.NO_CELL
	## Who it saw (him or her).
	var target: Unit = null


## Its kind (`data/enemies/`). Setting it refills its HP and gives it a fresh brain and senses of that kind.
var type: EnemyType = EnemyType.new():
	set(value):
		type = value
		hp = value.max_hp
		brain = value.brain.new() as Brain if value.brain != null else Brain.new()
		senses = value.senses.new() as Senses if value.senses != null else Senses.new()
var hp: float = type.max_hp
## Every change is reported into the combat's log as `CombatEvents.AwarenessChanged` while it is active.
var state: State = State.PATROL:
	set(value):
		if value == state:
			return
		var before: State = state
		state = value
		var log: CombatLog = combat_log()
		if log != null and is_active():
			log.add(CombatEvents.AwarenessChanged.new(self, before, value))
## Out of the fight (HP 0, or a Peak discharge).
var is_incapacitated: bool = false
## Cell a drifting or investigating enemy is heading to: the scent origin, or the noise it heard.
var investigate_target_cell: Vector2i = Grid.NO_CELL
## The route it patrols (its own cell when it stands guard).
var patrol_waypoints: Array[Vector2i] = []
## What it notices (`Senses`), from its type. Its `brain` is on `Unit`.
var senses: Senses = Senses.new()


func _init(
	p_id: StringName = &"enemy_01",
	p_cell: Vector2i = Vector2i.ZERO,
	p_facing: Vector2 = Vector2.LEFT,
	p_waypoints: Array[Vector2i] = [],
	p_type: EnemyType = null
) -> void:
	id = p_id
	type = p_type if p_type != null else load(DEFAULT_TYPE_PATH) as EnemyType
	place(p_cell, p_facing.normalized() if p_facing.length_squared() > 0.01 else Vector2.LEFT)
	patrol_waypoints = p_waypoints.duplicate()
	if patrol_waypoints.is_empty():
		patrol_waypoints.append(cell)



## Her scent ring, checked every tick. Returns true when it picks up her scent on this tick (it was not drifting).
func smell(world: WorldView) -> bool:
	return senses.smell(self, world)


## It heard a noise on `noise_cell` (`NoiseSystem`).
func hear(world: WorldView, noise_cell: Vector2i) -> void:
	senses.hear(self, world, noise_cell)


## A look before its turn, before its pace is read: an investigating enemy (`?`) that sees him or her goes to `!`
## here and chases on this tick (stealth.md, Detection). Returns who it raised `!` on, or null.
func look_before_turn(world: WorldView) -> Unit:
	return senses.look_before_turn(self, world)


## A look for its target before one of its actions in its turn (`steps_left` counts that action), `first` before the
## first. Not shown. Returns true when the rest of its turn is dropped.
func look_mid_turn(world: WorldView, steps_left: int, first: bool) -> bool:
	return senses.look_mid_turn(self, world, steps_left, first)


## One sight check at the end of a tick: updates what it remembers and how alert it is.
func evaluate_vision(world: WorldView) -> VisionResult:
	return senses.look(self, world)


## What it does instead of a step it cannot take (already where it is going, or blocked): a free turn, or null.
func idle_action(world: WorldView) -> Action:
	return brain.idle_action(self, world)


## At the end of the enemy pass: whether it was blocked this tick and could not move at all (`EnemyMoves`).
func note_blocked(world: WorldView, was_blocked: bool) -> void:
	brain.note_blocked(self, world, was_blocked)


## The step, then its brain's bookkeeping for it (a waypoint reached).
func step_to(to_cell: Vector2i) -> void:
	var from_cell: Vector2i = cell
	super(to_cell)
	brain.stepped(self, from_cell)


## The path it intends to walk (starting with `cell`), shown under light.
func get_intent_preview_cells(world: WorldView, steps: int) -> Array[Vector2i]:
	if not is_active() or world.is_engaged(self):
		return [cell] as Array[Vector2i]
	return world.planned_path(self, steps)


func is_active() -> bool:
	return not is_incapacitated


## Knocked out, it lies on its tile and others step over it.
func is_standing() -> bool:
	return is_active()


func is_alerted() -> bool:
	return is_active() and state == State.ALERT


func incapacitate() -> void:
	is_incapacitated = true


## Applies damage; returns true when this drops it to 0 HP (it is then incapacitated).
func take_damage(amount: float) -> bool:
	if not is_active():
		return false
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		incapacitate()
		return true
	return false


## Raises `!` on `target`, which it saw on `target_cell`, and chases.
func alert_on(target: Unit, target_cell: Vector2i) -> void:
	state = State.ALERT
	remember(target, target_cell, Awareness.Level.ALERT)


## Target priority (combat.md), over the units it remembers. Null when it has no one to go for.
## 1. Her, if it can hold her: she is free, or the holds on her let it join (`PinSystem.can_join`).
## 3. Her held by others: it waits next to her (`is_waiting_by_her`), unless it is on `!` for him (4): seeing him
##    while it waits puts it there.
## 4. Him, unless he is down, for kinds that grab him then (`EnemyType.grabs_downed_protagonist`).
## (Rule 2, shoving him aside, and rule 5, letting go of him for her, are in `CombatSim`.)
func select_chase_target(world: WorldView) -> Unit:
	var her: Heroine = world.heroine
	var him: Protagonist = world.protagonist
	var held: bool = world.pins.is_held(her)
	if knows_of(her) and (not held or world.pins.can_join(self, her)):
		return her
	var goes_for_him: bool = knows_of(him) and (not him.is_downed or type.grabs_downed_protagonist)
	if knows_of(her) and held and not (goes_for_him and is_aware_of(him)):
		return her
	return him if goes_for_him else null


## It is after her while others hold her and it cannot join them (combat.md, target priority 3): it stands next to
## her and faces her, and looks toward the last tile it saw him on until it sees that tile empty.
func is_waiting_by_her(world: WorldView) -> bool:
	return (
		state == State.ALERT
		and select_chase_target(world) == world.heroine
		and world.pins.is_held(world.heroine)
		and not world.pins.can_join(self, world.heroine)
	)



## The tile it heads for while chasing: the last tile it saw its target on.
func get_chase_goal(world: WorldView) -> Vector2i:
	var target: Unit = select_chase_target(world)
	return last_seen_cell(target) if target != null else Grid.NO_CELL


## Its cone of `type.vision_tiles`. While it holds him it watches all around at the same range (stealth.md, Vision).
func get_viewer(world: WorldView) -> Viewer:
	var angle: float = 360.0 if world.pins.is_holding_unit(self, world.protagonist) else world.balance.vision_cone_angle_deg
	return Viewer.new(cell, facing, type.vision_tiles, angle)


## It looks for anyone (stealth.md, Vision): every active enemy except one busy with her, fighting her or holding
## her. Its cone is drawn, and she avoids it, only while this holds. An enemy holding him still looks, all around.
func is_watching(world: WorldView) -> bool:
	return is_active() and not world.fights.has(self) and not world.pins.is_holding_unit(self, world.heroine)


## The tile is inside its sight.
func sees_cell(world: WorldView, target_cell: Vector2i) -> bool:
	return Sight.sees(world.map, get_viewer(world), target_cell)


## It sees him or her standing on that tile: inside its sight and not hidden behind low cover.
func sees_unit_on(world: WorldView, target_cell: Vector2i) -> bool:
	return sees_cell(world, target_cell) and not Sight.is_hidden_behind_low_cover(world.map, cell, target_cell)
