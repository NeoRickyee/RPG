class_name StealthSandboxController
extends Node2D
## Graybox stealth sandbox: creates the `CombatSim`, fills it from the room's `Encounter` and maps input to sim
## commands. All rules live in the sim (`scripts/sim/`); the `Room` child (`RoomView`) shows it, the `Camera`
## frames it and `Hud` draws the dock.

## Charge of the Resonance Crystal he carries into the sandbox (`[1]` hands or throws it to the heroine).
@export var start_crystal_charge: float = 100.0
## Molotovs he carries in (`[2]` throws one on whoever holds one of them).
@export var start_molotovs: int = 1
## Test mode for tuning her AI: draw her vision cone and show her through the fog (toggle with `F2`).
@export var heroine_debug_view: bool = false

var sim: CombatSim = null
var show_debug_telemetry: bool = false

@onready var room: RoomView = $Room
@onready var encounter: Encounter = $Room/Encounter
@onready var camera: RoomCamera = $Camera
@onready var hud: SandboxHud = $Hud/Dock


func _gs() -> GameStateBus:
	return _autoload("GameState") as GameStateBus


func _tm() -> TickManagerBus:
	return _autoload("TickManager") as TickManagerBus


func _autoload(node_name: String) -> Node:
	return get_tree().root.get_node_or_null(node_name) if is_inside_tree() else null


func _ready() -> void:
	var gs: GameStateBus = _gs()
	if gs == null:
		push_error("StealthSandboxController needs the GameState autoload.")
		return
	if not room.build(gs.balance):
		push_error("The sandbox room has nothing painted.")
		return
	_setup_sandbox(gs)


func _setup_sandbox(gs: GameStateBus) -> void:
	_pack_sandbox_loadout(gs.inventory)
	sim = CombatSim.new(room.map, gs.heroine, gs.balance, gs.inventory)
	room.add_lights_to(sim)
	encounter.populate(sim)

	var tm: TickManagerBus = _tm()
	if tm != null:
		tm.bind_sim(sim)
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null:
		director.bind_sim(sim, tm, _autoload("ContentGate") as ContentGateBus, gs)
	room.overlay.show_heroine_debug = heroine_debug_view
	room.bind_sim(sim)
	camera.room = room
	hud.sim = sim


## What he carries into the sandbox: the crystal first (`[1]`), then the Molotovs (`[2]`).
func _pack_sandbox_loadout(inventory: Inventory) -> void:
	inventory.clear()
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(start_crystal_charge)
	inventory.add(Items.MOLOTOV, start_molotovs)


# ==============================================================================
# Input (`WASD`, `Space`, `Q`, `E`, `F`, `1`, `2`, `F1`, `F2`)
# ==============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	var tm: TickManagerBus = _tm()
	if event.is_action_released("wait_tick"):
		if tm != null:
			tm.set_space_held(false)
		return
	if event.is_action_pressed("debug_telemetry"):
		show_debug_telemetry = not show_debug_telemetry
		hud.show_telemetry = show_debug_telemetry
		room.set_footprints_shown(show_debug_telemetry)
	elif event.is_action_pressed("debug_heroine_vision"):
		heroine_debug_view = not heroine_debug_view
		room.overlay.show_heroine_debug = heroine_debug_view
	elif event.is_action_pressed("time_play"):
		if tm != null:
			tm.toggle_play()
	elif event.is_action_pressed("time_fast"):
		if tm != null:
			tm.toggle_fast()
	elif event.is_action_pressed("stance_toggle"):
		sim.command_toggle_heroine_mode()
	elif event.is_action_pressed("hold_close"):
		sim.command_hold_close(not sim.body.is_holding_close)
	elif event.is_action_pressed("free_from_trap"):
		sim.command_free_from_trap()
	elif event.is_action_pressed("wait_tick"):
		sim.command_wait()
		if tm != null:
			tm.set_space_held(true)
	elif _handle_action_input(event):
		if tm != null:
			tm.stop_auto_play() # Moving or using an item stops auto-play
	else:
		return
	room.refresh() # Orders that cost no time end no tick, so the view is told by hand


## Moves, items and the Dash. Returns true when `event` was one of them.
func _handle_action_input(event: InputEvent) -> bool:
	if event.is_action_pressed("dash_strike"):
		sim.command_dash()
	elif event.is_action_pressed("item_slot_1"):
		_use_carried_item(0)
	elif event.is_action_pressed("item_slot_2"):
		_use_carried_item(1)
	else:
		var direction: Vector2i = _direction_pressed(event)
		if direction == Vector2i.ZERO:
			return false
		var turns: bool = event is InputEventWithModifiers and (event as InputEventWithModifiers).alt_pressed
		if turns and not sim.pins.is_held(sim.protagonist) and not sim.protagonist.is_downed:
			sim.perform(TurnAction.new(Vector2(direction))) # `Alt` + a direction: turn in place, one tick
		else:
			sim.command_move(direction) # While he is held or down this passes a tick, with or without `Alt`
	return true


## The direction of a move key pressed in `event`, or zero.
func _direction_pressed(event: InputEvent) -> Vector2i:
	if event.is_action_pressed("move_up"):
		return Vector2i.UP
	if event.is_action_pressed("move_down"):
		return Vector2i.DOWN
	if event.is_action_pressed("move_left"):
		return Vector2i.LEFT
	if event.is_action_pressed("move_right"):
		return Vector2i.RIGHT
	return Vector2i.ZERO


## Uses the item on hotkey `index` (the order he picked them up), aimed where the item says by default.
func _use_carried_item(index: int) -> void:
	var items: Array[Item] = sim.protagonist.inventory.get_items()
	if index < items.size():
		sim.command_use_item(items[index], items[index].default_target(sim))
