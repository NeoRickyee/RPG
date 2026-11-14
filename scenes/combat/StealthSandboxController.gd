class_name StealthSandboxController
extends Node2D
## Graybox stealth sandbox: builds the room, creates the `CombatSim`, maps input to sim commands and
## draws. All rules live in the sim (`scripts/sim/`); this node only reads it.
## Drawing: `TacticalGrid` draws the floor and the overlays, `LitSceneLayer` the Y-sorted walls, props and pawns
## (built by `SandboxRenderer`), and `VisionMask` holds the light that `scene_lit.gdshader` applies to both.

## Authoring layers (children of this node) painted with `stealth_room_tileset.tres`, applied in this order.
const ROOM_LAYER_NAMES: Array[StringName] = [&"GroundLayer", &"PropsLayer"]
## Optional child node holding multi-cell `RoomProp` scenes; see `docs/tech/room-authoring.md`.
const PROP_CONTAINER_NAME: StringName = &"Props"

const PROTAGONIST_START := Vector2i(3, 7)
const HEROINE_START := Vector2i(2, 7)
## `[Hold Close]` embrace: the protagonist sprite leans this far toward her.
const HOLD_CLOSE_OFFSET_PX: float = 12.0
const HOLD_CLOSE_TWEEN_SEC: float = 0.18

## Wall camera mounts (cells) for painted rooms; each lights `wall_camera_radius_tiles` around it.
@export var wall_camera_cells: Array[Vector2i] = [Vector2i(14, 1)]
## Charge of the Resonance Crystal he carries into the sandbox (`[1]` hands or throws it to the heroine).
@export var start_crystal_charge: float = 100.0
## Molotovs he carries in (`[2]` throws one on whoever holds one of them).
@export var start_molotovs: int = 1
## Game-placed room traps (cells); each pins the heroine once.
@export var room_trap_cells: Array[Vector2i] = [Vector2i(6, 12)]
## Test mode for tuning her AI: draw her vision cone and show her through the fog (toggle with `F2`).
@export var heroine_debug_view: bool = false

var _embrace_tween: Tween = null

var grid: TacticalGrid = null
var vision_mask: VisionMask = null
var scene_layer: LitSceneLayer = null
var sim: CombatSim = null
var show_debug_telemetry: bool = false


func _gs() -> GameStateBus:
	return _autoload("GameState") as GameStateBus


func _tm() -> TickManagerBus:
	return _autoload("TickManager") as TickManagerBus


func _autoload(node_name: String) -> Node:
	return get_tree().root.get_node_or_null(node_name) if is_inside_tree() else null


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	vision_mask = VisionMask.new()
	vision_mask.name = "VisionMask"
	add_child(vision_mask)
	scene_layer = LitSceneLayer.new()
	scene_layer.name = "LitSceneLayer"
	add_child(scene_layer)
	_setup_sandbox()


func _process(_delta: float) -> void:
	queue_redraw()
	if grid != null and sim != null and scene_layer != null:
		scene_layer.show_items(SandboxRenderer.build_items(grid, sim), grid, sim, show_debug_telemetry)


func _setup_sandbox() -> void:
	var gs: GameStateBus = _gs()
	if gs == null:
		push_error("StealthSandboxController needs the GameState autoload.")
		return

	if grid == null:
		grid = TacticalGrid.new()
		grid.name = "TacticalGrid"
		# The 21x15 grid (672x480, scaled 2x = 1344x960) sits in the left 70% viewport (1344x1080) with an
		# 84px top margin so the North wall's 2-tile face and top border fit inside the frame.
		grid.scale = Vector2(2.0, 2.0)
		grid.position = Vector2(0.0, 84.0)
		grid.z_index = -1
		grid.show_heroine_debug = heroine_debug_view
		add_child(grid)
		if not _load_painted_room(gs.balance):
			grid.build_default_sandbox_room(gs.balance.wall_camera_radius_tiles)

	if sim != null:
		sim.release()
	_pack_sandbox_loadout(gs.inventory)
	sim = CombatSim.new(grid.map, gs.heroine, gs.balance, gs.inventory)
	grid.bind_sim(sim)
	sim.place_units(PROTAGONIST_START, Vector2.RIGHT, HEROINE_START, Vector2.RIGHT)
	for i in range(room_trap_cells.size()):
		sim.add_room_trap(StringName("room_trap_%02d" % (i + 1)), room_trap_cells[i])

	# Enemy 1 patrols near the centre pillar and low cover.
	sim.add_enemy(PatrolEnemy.new(&"enemy_01", Vector2i(9, 5), Vector2.LEFT, [Vector2i(9, 5), Vector2i(7, 5), Vector2i(7, 9), Vector2i(9, 9)]))
	# Enemy 2 patrols inside the East wall camera light (a Dash-Strike target).
	sim.add_enemy(PatrolEnemy.new(&"enemy_02", Vector2i(14, 5), Vector2.DOWN, [Vector2i(14, 5), Vector2i(14, 9)]))

	sim.tick_completed.connect(_on_sim_tick_completed)
	sim.pin_resolved.connect(_on_sim_pin_resolved)
	if not sim.body.peak_triggered.is_connected(_on_peak_triggered):
		sim.body.peak_triggered.connect(_on_peak_triggered)
	var tm: TickManagerBus = _tm()
	if tm != null:
		tm.bind_sim(sim)
	var director := _autoload("EventDirector") as EventDirectorBus
	if director != null:
		director.bind_sim(sim, tm, _autoload("ContentGate") as ContentGateBus, gs)
	refresh_tactical_overlays()


## What he carries into the sandbox: the crystal first (`[1]`), then the Molotovs (`[2]`).
func _pack_sandbox_loadout(inventory: Inventory) -> void:
	inventory.clear()
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(start_crystal_charge)
	inventory.add(Items.MOLOTOV, start_molotovs)


## Builds the room from the `GroundLayer` / `PropsLayer` children and `Props` scenes painted in the editor.
## Returns `false` when nothing is painted (the caller then builds the default room).
func _load_painted_room(balance: BalanceConfig) -> bool:
	var layers: Array[TileMapLayer] = []
	for layer_name in ROOM_LAYER_NAMES:
		var layer := get_node_or_null(NodePath(layer_name)) as TileMapLayer
		if layer != null:
			layers.append(layer)
	var props: Array[RoomProp] = []
	var prop_container := get_node_or_null(NodePath(PROP_CONTAINER_NAME)) as Node2D
	if prop_container != null:
		_collect_room_props(prop_container, props)
	if (layers.is_empty() and props.is_empty()) or not grid.load_from_tile_map_layers(layers, props):
		return false
	for layer in layers:
		layer.visible = false # Authoring-only art; the grid renders the room with lighting and Y-sorting
	if prop_container != null:
		prop_container.visible = false
	for camera_cell in wall_camera_cells:
		grid.map.add_wall_camera(camera_cell, balance.wall_camera_radius_tiles)
	return true


func _collect_room_props(parent: Node, out: Array[RoomProp]) -> void:
	for child in parent.get_children():
		if child is RoomProp:
			out.append(child as RoomProp)
		_collect_room_props(child, out)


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
		queue_redraw()
	elif event.is_action_pressed("debug_heroine_vision"):
		heroine_debug_view = not heroine_debug_view
		grid.show_heroine_debug = heroine_debug_view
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
		toggle_hold_close(not sim.body.is_holding_close)
	elif event.is_action_pressed("wait_tick"):
		sim.command_wait()
		if tm != null:
			tm.set_space_held(true)
	elif _handle_action_input(event):
		if tm != null:
			tm.stop_auto_play() # Moving or using an item stops auto-play
	else:
		return
	refresh_tactical_overlays()


## Uses the item on hotkey `index` (the order he picked them up), aimed where the item says by default.
func _use_carried_item(index: int) -> void:
	var items: Array[Item] = sim.protagonist.inventory.get_items()
	if index < items.size():
		sim.command_use_item(items[index], items[index].default_target(sim))


## Moves, items and the Dash. Returns true when `event` was one of them.
func _handle_action_input(event: InputEvent) -> bool:
	if event.is_action_pressed("dash_strike"):
		sim.command_dash()
	elif event.is_action_pressed("item_slot_1"):
		_use_carried_item(0)
	elif event.is_action_pressed("item_slot_2"):
		_use_carried_item(1)
	elif event.is_action_pressed("move_up"):
		_move(Vector2i.UP)
	elif event.is_action_pressed("move_down"):
		_move(Vector2i.DOWN)
	elif event.is_action_pressed("move_left"):
		_move(Vector2i.LEFT)
	elif event.is_action_pressed("move_right"):
		_move(Vector2i.RIGHT)
	else:
		return false
	return true


func _move(delta: Vector2i) -> void:
	if sim.command_move(delta):
		grid.protagonist_subtile_offset = Vector2.ZERO
		grid.heroine_subtile_offset = Vector2.ZERO


func toggle_hold_close(enabled: bool) -> bool:
	if sim.pins.is_heroine_pinned():
		return false
	var active: bool = sim.command_hold_close(enabled)
	var offset: Vector2 = hold_close_offset(sim.protagonist.cell, sim.heroine.cell, active)
	if is_inside_tree():
		if _embrace_tween != null and _embrace_tween.is_valid():
			_embrace_tween.kill()
		_embrace_tween = create_tween()
		_embrace_tween.tween_property(grid, "protagonist_subtile_offset", offset, HOLD_CLOSE_TWEEN_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		grid.protagonist_subtile_offset = offset
	return active


## Sprite lean toward her while `[Hold Close]` is active.
static func hold_close_offset(protagonist_cell: Vector2i, heroine_cell: Vector2i, active: bool) -> Vector2:
	if not active:
		return Vector2.ZERO
	var dir := Vector2(heroine_cell - protagonist_cell)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	return dir.normalized() * HOLD_CLOSE_OFFSET_PX


# ==============================================================================
# View refresh and drawing
# ==============================================================================

func _on_sim_tick_completed(_tick_index: int) -> void:
	refresh_tactical_overlays()


func _on_sim_pin_resolved(_resolution: PinSystem.Resolution) -> void:
	refresh_tactical_overlays()


func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	refresh_tactical_overlays()


func refresh_tactical_overlays() -> void:
	if grid == null:
		return
	grid.refresh_overlays()
	if vision_mask != null and scene_layer != null:
		vision_mask.update_from(grid, sim)
		scene_layer.set_light(vision_mask.get_texture(), grid)
		grid.floor_layer.material = scene_layer.floor_material
	queue_redraw()


func _draw() -> void:
	if grid != null and sim != null:
		SandboxRenderer.draw_dock(self, sim, show_debug_telemetry)
