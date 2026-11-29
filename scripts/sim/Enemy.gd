class_name Enemy
extends Unit
## Base class for hostile units: identity, alert state, HP, what it remembers seeing, and the energy cost
## its state implies. `CombatSim` only knows this class. Its numbers are its `type` (an `EnemyType` file); how it
## behaves is a subclass that overrides `decide` (from `Unit`), `evaluate_vision`, `smell` and
## `get_intent_preview_cells`, as `PatrolEnemy` does. Contact, fights and pins are applied by `CombatSim`.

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


## Its numbers (`data/enemies/`). Setting it refills its HP.
var type: EnemyType = EnemyType.new():
	set(value):
		type = value
		hp = value.max_hp
var hp: float = type.max_hp
## Every change is reported into the combat's log as `CombatEvents.AwarenessChanged` while it is active.
var state: State = State.PATROL:
	set(value):
		if value == state:
			return
		var before: State = state
		state = value
		var log := _log_ref.get_ref() as CombatLog if _log_ref != null else null
		if log != null and is_active():
			log.add(CombatEvents.AwarenessChanged.new(self, before, value))
## Out of the fight (HP 0, or a Peak discharge).
var is_incapacitated: bool = false
## Cell a drifting or investigating enemy is heading to: the scent origin, or the noise it heard.
var investigate_target_cell: Vector2i = Grid.NO_CELL

## Board shared by every enemy in the combat (set by `CombatSim.add_enemy`).
var blackboard: SquadBlackboard = null
## The log of the combat it is in (`bind_log`), held weakly: the log's events hold the enemy.
var _log_ref: WeakRef = null


## Puts it in a combat whose log hears its state changes.
func bind_log(log: CombatLog) -> void:
	_log_ref = weakref(log) if log != null else null


## Her scent ring, checked every tick. Returns true when it picks up her scent on this tick (it was not drifting).
func smell(_world: WorldView) -> bool:
	return false


## It heard a noise on `noise_cell` (`NoiseSystem`). Its own way of reacting; `PatrolEnemy` investigates.
func hear(_world: WorldView, _noise_cell: Vector2i) -> void:
	pass


## A look before its turn, before its energy cost is read: an investigating enemy (`?`) that sees him or her goes
## to `!` here and chases on this tick (stealth.md, Detection). Returns who it raised `!` on, or null.
func look_before_turn(_world: WorldView) -> Unit:
	return null


## A look for its target before one of its actions in its turn (`steps_left` counts that action), `first` before the
## first. Not shown, and it changes what the enemy remembers only, except that it may freeze it on `?` for someone
## new (stealth.md, A new target). Returns true when the rest of its turn is dropped.
func look_mid_turn(_world: WorldView, _steps_left: int, _first: bool) -> bool:
	return false


## One sight check at the end of a tick: updates what it remembers and how alert it is.
func evaluate_vision(_world: WorldView) -> VisionResult:
	return VisionResult.new()


## The path it intends to walk (starting with `cell`), shown under light.
func get_intent_preview_cells(_world: WorldView, _steps: int) -> Array[Vector2i]:
	return [cell]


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


## Energy cost per action for the accumulator, derived from the current state.
func get_action_energy_cost(_world: WorldView) -> int:
	match state:
		State.SCENT_DRIFT:
			return type.scent_drift_energy_cost
		State.ALERT:
			return type.chase_speed
		_:
			return type.patrol_energy_cost

