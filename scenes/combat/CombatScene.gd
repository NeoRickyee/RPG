class_name CombatScene
extends Node2D
## One combat: a room scene (`room_scene`, a `RoomView` with its painted layers, props, camera markers and
## encounters) and the encounter in it to play (`encounter_name`). It creates the `CombatSim`, fills it from the
## encounter, and owns everything that follows that combat: the room view, its `TickManager`, the `Camera` and the
## `Hud`, and the input. All rules live in the sim (`scripts/sim/`). A new room is a new room scene and nothing else.

## The room to fight in.
@export var room_scene: PackedScene
## The `Encounter` node in the room to play.
@export var encounter_name: StringName = &"Encounter"
## Test mode for tuning her AI: draw her vision cone and show her through the fog (toggle with `F2`).
@export var heroine_debug_view: bool = false

var sim: CombatSim = null
var room: RoomView = null
var encounter: Encounter = null
## The real-time clock of this combat.
var clock: TickManager = null
var show_debug_telemetry: bool = false

@onready var camera: RoomCamera = $Camera
@onready var hud: SandboxHud = $Hud/Dock


func _autoload(node_name: String) -> Node:
	return get_tree().root.get_node_or_null(node_name) if is_inside_tree() else null


func _ready() -> void:
	var gs := _autoload("GameState") as GameStateBus
	if gs == null:
		push_error("CombatScene needs the GameState autoload.")
		return
	if room_scene == null:
		push_error("CombatScene %s has no room_scene." % name)
		return
	room = room_scene.instantiate() as RoomView
	room.name = "Room"
	add_child(room)
	move_child(room, 0)
	if not room.build(gs.balance):
		push_error("The room %s has nothing painted." % room_scene.resource_path)
		return
	encounter = room.get_node_or_null(NodePath(encounter_name)) as Encounter
	if encounter == null:
		push_error("The room %s has no Encounter named %s." % [room_scene.resource_path, encounter_name])
		return
	_start_combat(gs)


func _start_combat(gs: GameStateBus) -> void:
	_pack_loadout(gs.inventory)
	sim = CombatSim.new(room.map, gs.heroine, gs.balance, gs.inventory)
	room.add_lights_to(sim)
	encounter.populate(sim)

	clock = TickManager.new(sim)
	add_child(clock)
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null:
		director.bind_sim(sim, clock, _autoload("ContentGate") as ContentGateBus, gs)
	room.overlay.show_heroine_debug = heroine_debug_view
	room.bind_sim(sim)
	camera.room = room
	hud.sim = sim


## The event director outlives this scene: it lets go of this combat and its clock.
func _exit_tree() -> void:
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null and sim != null and director.sim == sim:
		director.bind_sim(null)


## What he carries in. A combat takes what the campaign gave him (`GameState.inventory`); a test scene packs its own.
func _pack_loadout(_inventory: Inventory) -> void:
	pass


# ==============================================================================
# Input (`WASD`, `Space`, `Q`, `E`, `F`, `Tab`, `R`, `1`, `2`, `F1`, `F2`)
# ==============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event.is_action_released("wait_tick"):
		clock.set_space_held(false)
		return
	if event.is_action_pressed("debug_telemetry"):
		show_debug_telemetry = not show_debug_telemetry
		hud.show_telemetry = show_debug_telemetry
		room.set_footprints_shown(show_debug_telemetry)
	elif event.is_action_pressed("debug_heroine_vision"):
		heroine_debug_view = not heroine_debug_view
		room.overlay.show_heroine_debug = heroine_debug_view
	elif event.is_action_pressed("time_play"):
		clock.toggle_play()
	elif event.is_action_pressed("time_fast"):
		clock.toggle_fast()
	elif event.is_action_pressed("stance_toggle"):
		sim.command_toggle_heroine_mode()
	elif event.is_action_pressed("hold_close"):
		sim.command_hold_close(not sim.body.is_holding_close)
	elif event.is_action_pressed("dash_target_next"):
		sim.cycle_dash_target()
	elif event.is_action_pressed("free_from_trap"):
		sim.command_free_from_trap()
	elif event.is_action_pressed("wait_tick"):
		sim.command_wait()
		clock.set_space_held(true)
	elif _handle_action_input(event):
		clock.stop_auto_play() # Moving or using an item stops auto-play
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
