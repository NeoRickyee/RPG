class_name CombatInput
extends Node
## The player's keys in a combat, in one place: a table from input action to the `Action` or `Order` it gives
## (`_table`), applied through `CombatSim.perform`, and the input rules around it. A direction key moves him, or with
## `Alt` turns him in place; while he is held or down it passes a tick instead (`direction_action`). Moving, turning
## or using an item stops auto-play; `Space` passes a tick and plays on while held; `P` and `O` are the clock's
## (stealth.md, Time). A held direction key keeps him walking (`MoveRepeater`): each repeat is the same step a press
## gives, and the walk stops by itself (`stops_walk`). The hotkey of an item aimed at a tile opens the aim mode:
## direction keys move the aim and pass no time, the same hotkey or `Enter` throws, `Esc` leaves (items.md). The
## debug keys stay with the scene. A child of its `CombatScene`.

const DIRECTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}
## The item hotkeys, in the order he picked the items up.
const ITEM_KEYS: Array[StringName] = [&"item_slot_1", &"item_slot_2"]

## The aim mode opened, moved or closed: `item` is null once it is closed.
signal aim_changed(item: Item, cell: Vector2i)

var sim: CombatSim
var clock: TickManager
var repeater: MoveRepeater
## The item being aimed (null while not aiming), the tile it is aimed at, and the hotkey that opened the aim.
var aim_item: Item = null
var aim_cell: Vector2i = Grid.NO_CELL
var _aim_key: StringName = &""
## Input action to a function of nothing that returns what it gives, or null when it gives nothing now.
var _table: Dictionary[StringName, Callable] = {}


func _init(p_sim: CombatSim, p_clock: TickManager) -> void:
	sim = p_sim
	clock = p_clock
	name = "CombatInput"
	repeater = MoveRepeater.new(clock.controls.move_repeat_delay_sec, clock.controls.move_repeat_interval_sec)
	sim.tick_completed.connect(_on_tick_completed)
	_table = {
		&"wait_tick": func() -> Action: return WaitAction.new(),
		&"stance_toggle": func() -> Action: return StanceOrder.new(),
		&"hold_close": func() -> Action: return HoldCloseOrder.new(not sim.condition.is_holding_close),
		&"free_from_trap": func() -> Action: return FreeFromTrapOrder.new(),
		&"dash_target_next": func() -> Action: return AimDashOrder.new(),
		&"dash_strike": func() -> Action: return DashStrikeOrder.new(sim.get_dash_target()),
	}
	for i in range(ITEM_KEYS.size()):
		_table[ITEM_KEYS[i]] = _item_action.bind(i)


## Whether he is held or down: he can neither move nor use an item.
static func is_restrained(p_sim: CombatSim) -> bool:
	return p_sim.pins.is_held(p_sim.protagonist) or p_sim.protagonist.is_downed


## What a direction key gives: a step, or with `turn` a turn in place; while he is held or down, a tick passing.
static func direction_action(p_sim: CombatSim, direction: Vector2i, turn: bool) -> Action:
	if is_restrained(p_sim):
		return WaitAction.new()
	if turn:
		return TurnAction.new(Vector2(direction))
	return MoveAction.new(direction)


## The walk stops on a tick in which something happened the player should react to: an enemy he sees went to `?`
## or `!` (`badge` rose), she was pinned, he was grabbed, she Peaked, or the combat ended. Only what he can see or
## already knows stops it, so the stop is never free radar.
static func stops_walk(p_sim: CombatSim, events: Array[CombatEvent]) -> bool:
	for event in events:
		if event is CombatEvents.AwarenessChanged:
			var change := event as CombatEvents.AwarenessChanged
			if badge(change.to_state) > badge(change.from_state) and p_sim.player_sight.sees(change.enemy):
				return true
		elif (
			event is CombatEvents.PinStarted
			or event is CombatEvents.ProtagonistHeld
			or event is CombatEvents.Peak
			or event is CombatEvents.GameOver
		):
			return true
	return false


## The mark over an enemy for `state`: 0 none, 1 `?`, 2 `!`.
static func badge(state: Enemy.State) -> int:
	match state:
		Enemy.State.SUSPICIOUS, Enemy.State.INVESTIGATE:
			return 1
		Enemy.State.ALERT:
			return 2
	return 0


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
	if is_aiming():
		if _aim_input(event):
			get_viewport().set_input_as_handled()
		return
	var aimed: Item = _tile_item_for(event)
	if aimed != null and not is_restrained(sim):
		start_aim(aimed, _item_key_of(event))
		get_viewport().set_input_as_handled()
		return
	var released: Vector2i = _direction_released(event)
	if released != Vector2i.ZERO:
		repeater.release(released)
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
		if action is MoveAction:
			repeater.press((action as MoveAction).delta) # Before the step, so a stop on its tick ends the walk
		sim.perform(action)
		if event.is_action_pressed("wait_tick"):
			clock.set_space_held(true)
		elif action is MoveAction or action is TurnAction or action is UseItemAction:
			clock.stop_auto_play()
	get_viewport().set_input_as_handled()


## Each frame: the walk's next step, if one is due, or while aiming the aim's. The walk stops while the clock is
## paused (a cutaway), once the combat is over, and when he is held or down, so a held key never fast-forwards his
## own pin. A blocked step costs no time, so the walk keeps trying and goes on once the way clears.
func _process(delta: float) -> void:
	if sim == null:
		return
	if is_aiming() and sim.is_game_over:
		cancel_aim()
	if not repeater.is_walking():
		return
	if sim.is_game_over or clock.paused:
		repeater.cancel()
		return
	var direction: Vector2i = repeater.advance(delta)
	if direction == Vector2i.ZERO:
		return
	if is_aiming():
		move_aim(direction)
		return
	var action: Action = direction_action(sim, direction, false)
	if not action is MoveAction:
		repeater.cancel()
		return
	sim.perform(action)
	clock.stop_auto_play()


func _on_tick_completed(_tick: int, events: Array[CombatEvent]) -> void:
	if stops_walk(sim, events):
		repeater.cancel()


func _direction_released(event: InputEvent) -> Vector2i:
	for input_action: StringName in DIRECTIONS:
		if event.is_action_released(input_action):
			return DIRECTIONS[input_action]
	return Vector2i.ZERO


## The item on hotkey `index` (the order he picked them up), sent where it goes. An item aimed at a tile gives no
## action here: its hotkey opens the aim mode.
func _item_action(index: int) -> Action:
	var item: Item = _item_on(index)
	if item == null or item.is_aimed_at_tile():
		return null
	return UseItemAction.new(item, item.default_target(sim))


func _item_on(index: int) -> Item:
	var items: Array[Item] = sim.protagonist.inventory.get_items()
	return items[index] if index < items.size() else null


# ==============================================================================
# Aiming an item at a tile
# ==============================================================================

func is_aiming() -> bool:
	return aim_item != null


## Opens the aim mode for `item` where it says its aim starts (on his own tile when it can land nowhere). Time
## stands still while he aims: auto-play stops and so does the walk.
func start_aim(item: Item, key: StringName = &"") -> void:
	aim_item = item
	_aim_key = key
	aim_cell = item.aim_start(sim)
	if aim_cell == Grid.NO_CELL:
		aim_cell = sim.protagonist.cell
	clock.stop_auto_play()
	clock.set_space_held(false)
	repeater.cancel()
	aim_changed.emit(aim_item, aim_cell)


## Moves the aim a tile, inside the room. Passes no time.
func move_aim(direction: Vector2i) -> void:
	var cell: Vector2i = aim_cell + direction
	if sim.map.is_in_bounds(cell):
		aim_cell = cell
		aim_changed.emit(aim_item, aim_cell)


## Throws at the aim. Returns false, and stays in the aim mode, when the item cannot land there.
func confirm_aim() -> bool:
	if not sim.perform(UseItemAction.new(aim_item, aim_cell)):
		return false
	cancel_aim()
	return true


func cancel_aim() -> void:
	aim_item = null
	aim_cell = Grid.NO_CELL
	_aim_key = &""
	repeater.cancel()
	aim_changed.emit(null, Grid.NO_CELL)


## The keys of the aim mode; every other key is ignored while he aims. Returns whether it used the key.
func _aim_input(event: InputEvent) -> bool:
	var released: Vector2i = _direction_released(event)
	if released != Vector2i.ZERO:
		repeater.release(released)
		return true
	for input_action: StringName in DIRECTIONS:
		if event.is_action_pressed(input_action):
			repeater.press(DIRECTIONS[input_action])
			move_aim(DIRECTIONS[input_action])
			return true
	if event.is_action_pressed(&"aim_confirm") or (_aim_key != &"" and event.is_action_pressed(_aim_key)):
		confirm_aim()
		return true
	if event.is_action_pressed(&"aim_cancel"):
		cancel_aim()
		return true
	return false


## The item aimed at a tile on the hotkey `event` presses, or null.
func _tile_item_for(event: InputEvent) -> Item:
	var key: StringName = _item_key_of(event)
	if key == &"":
		return null
	var item: Item = _item_on(ITEM_KEYS.find(key))
	return item if item != null and item.is_aimed_at_tile() else null


func _item_key_of(event: InputEvent) -> StringName:
	for key in ITEM_KEYS:
		if event.is_action_pressed(key):
			return key
	return &""
