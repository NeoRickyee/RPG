class_name CombatScene
extends Node2D
## One combat: a room scene (`room_scene`, a `RoomView` with its painted layers, props, camera markers and
## encounters) and the encounter in it to play (`encounter_name`). It creates the `CombatSim`, fills it from the
## encounter, and owns everything that follows that combat: the room view, its `TickManager`, the `Camera` and the
## `Hud`, and its `CombatInput`. All rules live in the sim (`scripts/sim/`). A new room is a new room scene and nothing else.
## The screen layout follows the window: the tactical view (`View`, a `SubViewport` holding the room and its camera)
## takes the left 70% and the dock the right 30% (ui.md), styled by `combat_theme.tres`.

## The room to fight in.
@export var room_scene: PackedScene
## The `Encounter` node in the room to play.
@export var encounter_name: StringName = &"Encounter"
## Test mode for tuning her AI: draw her vision cone and show her through the fog (toggle with `F2`).
@export var heroine_debug_view: bool = false
## How the controls feel: the auto-play rates and the key repeat.
@export var controls: ControlSettings = preload("res://data/control_settings.tres")

var sim: CombatSim = null
var room: RoomView = null
var encounter: Encounter = null
## The real-time clock of this combat.
var clock: TickManager = null
var show_debug_telemetry: bool = false

## The tactical view: the room and its camera render here, in the left part of the screen layout.
@onready var view: SubViewport = $Screen/Layout/Tactical/View
@onready var camera: RoomCamera = $Screen/Layout/Tactical/View/Camera
@onready var hud: SandboxHud = $Screen/Layout/Dock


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
	view.add_child(room)
	view.move_child(room, 0)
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

	clock = TickManager.new(sim, controls)
	add_child(clock)
	var input := CombatInput.new(sim, clock)
	add_child(input)
	input.aim_changed.connect(room.show_aim)
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null:
		director.bind_sim(sim, clock, _autoload("ContentGate") as ContentGateBus, gs)
	room.show_heroine_debug = heroine_debug_view
	hud.sim = sim
	room.readout_changed.connect(func(readout: TacticalReadout) -> void: hud.readout = readout)
	room.bind_sim(sim)
	camera.room = room


## The event director outlives this scene: it lets go of this combat and its clock.
func _exit_tree() -> void:
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null and sim != null and director.sim == sim:
		director.bind_sim(null)


## What he carries in. A combat takes what the campaign gave him (`GameState.inventory`); a test scene packs its own.
func _pack_loadout(_inventory: Inventory) -> void:
	pass


# ==============================================================================
# Debug keys (`F1`, `F2`); the rest is `CombatInput`
# ==============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event.is_action_pressed("debug_telemetry"):
		show_debug_telemetry = not show_debug_telemetry
		hud.show_telemetry = show_debug_telemetry
		room.set_footprints_shown(show_debug_telemetry)
	elif event.is_action_pressed("debug_heroine_vision"):
		heroine_debug_view = not heroine_debug_view
		room.show_heroine_debug = heroine_debug_view
