class_name CombatInput
extends Node
## The player's keys in a combat, in one place: a table from input action to the `Action` or `Order` it gives
## (`_table`), applied through `CombatSim.perform`, and the input rules around it. A direction key moves him, or with
## `Alt` turns him in place; while he is held or down it passes a tick instead (`direction_action`). Moving, turning
## or using an item stops auto-play; `Space` passes a tick and plays on while held; `P` and `O` are the clock's
## (stealth.md, Time). The debug keys stay with the scene. A child of its `CombatScene`.

const DIRECTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}

var sim: CombatSim
var clock: TickManager
## Input action to a function of nothing that returns what it gives, or null when it gives nothing now.
var _table: Dictionary[StringName, Callable] = {}


func _init(p_sim: CombatSim, p_clock: TickManager) -> void:
	sim = p_sim
	clock = p_clock
	name = "CombatInput"
	_table = {
		&"wait_tick": func() -> Action: return WaitAction.new(),
		&"stance_toggle": func() -> Action: return StanceOrder.new(),
		&"hold_close": func() -> Action: return HoldCloseOrder.new(not sim.body.is_holding_close),
		&"free_from_trap": func() -> Action: return FreeFromTrapOrder.new(),
		&"dash_target_next": func() -> Action: return AimDashOrder.new(),
		&"dash_strike": func() -> Action: return DashStrikeOrder.new(sim.get_dash_target()),
		&"item_slot_1": func() -> Action: return _item_action(0),
		&"item_slot_2": func() -> Action: return _item_action(1),
	}


## What a direction key gives: a step, or with `turn` a turn in place; while he is held or down, a tick passing.
static func direction_action(p_sim: CombatSim, direction: Vector2i, turn: bool) -> Action:
	if p_sim.pins.is_held(p_sim.protagonist) or p_sim.protagonist.is_downed:
		return WaitAction.new()
	if turn:
		return TurnAction.new(Vector2(direction))
	return MoveAction.new(direction)


## What `event` gives, or null when it is not one of the keys of the table or gives nothing now.
func action_for(event: InputEvent) -> Action:
	for input_action: StringName in DIRECTIONS:
		if event.is_action_pressed(input_action):
			var turn: bool = event is InputEventWithModifiers and (event as InputEventWithModifiers).alt_pressed
			return direction_action(sim, DIRECTIONS[input_action], turn)
	for input_action: StringName in _table:
		if event.is_action_pressed(input_action):
			return _table[input_action].call()
	return null


func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event.is_action_released("wait_tick"):
		clock.set_space_held(false)
	elif event.is_action_pressed("time_play"):
		clock.toggle_play()
	elif event.is_action_pressed("time_fast"):
		clock.toggle_fast()
	else:
		var action: Action = action_for(event)
		if action == null:
			return
		sim.perform(action)
		if event.is_action_pressed("wait_tick"):
			clock.set_space_held(true)
		elif action is MoveAction or action is TurnAction or action is UseItemAction:
			clock.stop_auto_play()
	get_viewport().set_input_as_handled()


## The item on hotkey `index` (the order he picked them up), aimed where the item says by default.
func _item_action(index: int) -> Action:
	var items: Array[Item] = sim.protagonist.inventory.get_items()
	if index >= items.size():
		return null
	return UseItemAction.new(items[index], items[index].default_target(sim))
