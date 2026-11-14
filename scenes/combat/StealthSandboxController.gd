class_name StealthSandboxController
extends Node2D
## Graybox stealth sandbox: sets up the encounter in its `Room`, creates the `CombatSim` and maps input to sim
## commands. All rules live in the sim (`scripts/sim/`); the `Room` child (`RoomView`) shows it, the `Camera`
## frames it and `Hud` draws the dock.

const PROTAGONIST_START := Vector2i(3, 7)
const HEROINE_START := Vector2i(2, 7)

## Charge of the Resonance Crystal he carries into the sandbox (`[1]` hands or throws it to the heroine).
@export var start_crystal_charge: float = 100.0
## Molotovs he carries in (`[2]` throws one on whoever holds one of them).
@export var start_molotovs: int = 1
## Game-placed room traps (cells); each pins the heroine once.
@export var room_trap_cells: Array[Vector2i] = [Vector2i(6, 12)]
## Test mode for tuning her AI: draw her vision cone and show her through the fog (toggle with `F2`).
@export var heroine_debug_view: bool = false

var sim: CombatSim = null
var show_debug_telemetry: bool = false

@onready var room: RoomView = $Room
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
	sim.place_units(PROTAGONIST_START, Vector2.RIGHT, HEROINE_START, Vector2.RIGHT)
	for i in range(room_trap_cells.size()):
		sim.add_room_trap(StringName("room_trap_%02d" % (i + 1)), room_trap_cells[i])

	# Enemy 1 patrols near the centre pillar and low cover.
	sim.add_enemy(PatrolEnemy.new(&"enemy_01", Vector2i(9, 5), Vector2.LEFT, [Vector2i(9, 5), Vector2i(7, 5), Vector2i(7, 9), Vector2i(9, 9)]))
	# Enemy 2 patrols inside the East wall camera light (a Dash-Strike target).
	sim.add_enemy(PatrolEnemy.new(&"enemy_02", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5), Vector2i(14, 9)]))

	var tm: TickManagerBus = _tm()
	if tm != null:
		tm.bind_sim(sim)
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null:
		director.bind_sim(sim, tm, _autoload("ContentGate") as ContentGateBus, gs)
	room.overlay.show_heroine_debug = heroine_debug_view
	room.bind_sim(sim)
	hud.sim = sim


## What he carries into the sandbox: the crystal first (`[1]`), then the Molotovs (`[2]`).
func _pack_sandbox_loadout(inventory: Inventory) -> void:
	inventory.clear()
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(start_crystal_charge)
	inventory.add(Items.MOLOTOV, start_molotovs)


# ==============================================================================
# Input (`WASD`, `Space`, `Ctrl/C`, `Q`, `E`, `F`, `1`, `2`, `F1`, `F2`)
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
	elif event.is_action_pressed("crouch_toggle"):
		sim.command_toggle_crouch()
	elif event.is_action_pressed("stance_toggle"):
		sim.command_toggle_heroine_mode()
	elif event.is_action_pressed("hold_close"):
		sim.command_hold_close(not sim.body.is_holding_close)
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
	elif event.is_action_pressed("move_up"):
		sim.command_move(Vector2i.UP)
	elif event.is_action_pressed("move_down"):
		sim.command_move(Vector2i.DOWN)
	elif event.is_action_pressed("move_left"):
		sim.command_move(Vector2i.LEFT)
	elif event.is_action_pressed("move_right"):
		sim.command_move(Vector2i.RIGHT)
	else:
		return false
	return true


## Uses the item on hotkey `index` (the order he picked them up), aimed where the item says by default.
func _use_carried_item(index: int) -> void:
	var items: Array[Item] = sim.protagonist.inventory.get_items()
	if index < items.size():
		sim.command_use_item(items[index], items[index].default_target(sim))
