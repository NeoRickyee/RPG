class_name RoomView
extends Node2D
## A room as it is painted, shown as it is: the floor `TileMapLayer`s, the `RoomProp` scenes under `Props`, a
## wall piece scene on every wall cell, wall cameras and one pawn per unit. Everything upright lives under one
## Y-sorted node, so Godot orders it; nothing is rebuilt per frame. Coordinates are room pixels: cell `(x, y)` is
## at `(x, y) * Grid.TILE_PX`, and the camera decides where the room sits on screen.
##
## `build` sets the room up once (`RoomBuilder`). `bind_sim` gives it a combat to show; after that it follows the
## sim by itself: on every tick and every free order (`CombatSim.changed`) it plays what happened (`_play_event`),
## works out what the player knows once (`TacticalReadout`) and shows it everywhere: the overlay, the pawns, the
## cutaway (`Cutaway`) and whoever listens to `readout_changed` (the HUD). It decides nothing.
##
## Children it expects: any number of `TileMapLayer`s and a `Props` node holding `RoomProp` scenes.

const SHADER: Shader = preload("res://shaders/scene_lit.gdshader")
const BACKDROP_COLOR := Color("#0E1017")

## A refresh worked out what the player knows.
signal readout_changed(readout: TacticalReadout)

var map: SimGridMap
## The cameras of its `WallCameraMarker`s, hung on `map` by `build`. A combat in this room lights them (`add_lights_to`).
var cameras: Array[WallCamera] = []
var sim: CombatSim = null
## What the player knows, as of the last refresh.
var readout: TacticalReadout = null
## Test mode for tuning her AI: draw her sight and show her through the fog (`F2`).
var show_heroine_debug: bool = false:
	set(value):
		show_heroine_debug = value
		refresh()
## What he is aiming and where (`CombatInput.aim_changed`, through `show_aim`).
var _aim_item: Item = null
var _aim_cell: Vector2i = Grid.NO_CELL
var overlay := RoomOverlay.new()
var vision_mask := VisionMask.new()
var cutaway: Cutaway = null
## The props of the room and the cell each one's anchor stands on.
var prop_anchors: Dictionary[RoomProp, Vector2i] = {}
var pawns: Dictionary[Unit, PawnView] = {}
## Everything upright: props, wall pieces, wall cameras and pawns, ordered by Godot.
var sorted := Node2D.new()
var floor_material := ShaderMaterial.new()
var upright_material := ShaderMaterial.new()

## How each kind of event looks, by its class. An event with no entry changes only what a refresh shows.
var _event_players: Dictionary[Script, Callable] = {}


func _init() -> void:
	_event_players = {
		CombatEvents.UnitMoved: _play_moved,
		CombatEvents.Hit: _play_hit,
		CombatEvents.AwarenessChanged: _play_awareness,
		CombatEvents.ScentPicked: _play_scent_picked,
		CombatEvents.Peak: _play_peak,
	}


## Sets the room up from its painted children. Returns false when nothing is painted.
func build(balance: BalanceConfig) -> bool:
	if not RoomBuilder.build(self, balance):
		return false
	cutaway = Cutaway.new(upright_material, prop_anchors, cameras)
	queue_redraw()
	return true


func _draw() -> void:
	if map != null:
		draw_rect(Rect2(Vector2.ZERO, Vector2(map.width, map.height) * Grid.TILE_PX), BACKDROP_COLOR, true)


## Tells the lit shader where an upright thing stands (`scene_lit.gdshader`): its ground line and how deep its
## footprint is (0 for a character), and for a wall that fades, its bottom line and the line its baseboard stays
## solid below. The values are per canvas item, so they are set on the node and on everything inside it.
static func light_upright(node: CanvasItem, base_y: float, footprint_depth: float, cutaway_bottom_y: float = -1.0, cutaway_solid_y: float = 0.0) -> void:
	node.set_instance_shader_parameter(&"base_y", base_y)
	node.set_instance_shader_parameter(&"footprint_depth", footprint_depth)
	node.set_instance_shader_parameter(&"cutaway_bottom_y", cutaway_bottom_y)
	node.set_instance_shader_parameter(&"cutaway_solid_y", cutaway_solid_y)
	for child in node.get_children():
		if child is CanvasItem:
			(child as CanvasItem).use_parent_material = true
			light_upright(child as CanvasItem, base_y, footprint_depth, cutaway_bottom_y, cutaway_solid_y)


## Debug (`F1`): outline every prop's footprint.
func set_footprints_shown(shown: bool) -> void:
	for prop: RoomProp in prop_anchors:
		prop.show_footprint = shown


# ==============================================================================
# Showing a combat
# ==============================================================================

## The room's own lights, for a combat in it: its wall cameras.
func add_lights_to(p_sim: CombatSim) -> void:
	for camera in cameras:
		p_sim.light.add(CameraLight.new(camera))


func bind_sim(p_sim: CombatSim) -> void:
	if sim != null and sim.tick_completed.is_connected(_on_tick_completed):
		sim.tick_completed.disconnect(_on_tick_completed)
		sim.changed.disconnect(_on_changed)
	for pawn: PawnView in pawns.values():
		pawn.queue_free()
	pawns.clear()
	sim = p_sim
	if sim != null:
		sim.tick_completed.connect(_on_tick_completed)
		sim.changed.connect(_on_changed)
	refresh()


## He opened, moved or closed the aim of an item (`item` null once closed).
func show_aim(item: Item, cell: Vector2i) -> void:
	_aim_item = item
	_aim_cell = cell
	refresh()


## Brings the whole view up to date with the sim at once. The view does this by itself after every change the sim
## announces; call it only after changing the sim behind its back (a test placing units) or how it is shown.
func refresh() -> void:
	_on_changed([] as Array[CombatEvent])


func _on_tick_completed(_tick_index: int, events: Array[CombatEvent]) -> void:
	_on_changed(events)


## Something changed, on a tick or by a free order: the view plays what happened, then everything else catches up.
func _on_changed(events: Array[CombatEvent]) -> void:
	if sim == null or map == null:
		return
	readout = TacticalReadout.build(sim, show_heroine_debug, _aim_item, _aim_cell)
	_ensure_pawns()
	for event in events:
		var player: Callable = _event_players.get(event.get_script(), Callable())
		if player.is_valid():
			player.call(event)
	overlay.show_readout(readout)
	for pawn: PawnView in pawns.values():
		pawn.sync(readout)
	cutaway.update(readout)
	vision_mask.update_from(map, sim)
	readout_changed.emit(readout)


func _play_moved(moved: CombatEvents.UnitMoved) -> void:
	if pawns.has(moved.unit):
		pawns[moved.unit].show_move(moved.to_cell, moved.is_step)


func _play_hit(hit: CombatEvents.Hit) -> void:
	if pawns.has(hit.target):
		pawns[hit.target].show_hit()


func _play_awareness(change: CombatEvents.AwarenessChanged) -> void:
	if pawns.has(change.enemy) and change.to_state in [Enemy.State.SUSPICIOUS, Enemy.State.ALERT]:
		pawns[change.enemy].show_start()


func _play_scent_picked(_picked: CombatEvents.ScentPicked) -> void:
	overlay.show_scent_pickup()


func _play_peak(peak: CombatEvents.Peak) -> void:
	if readout.is_shown(sim.heroine):
		overlay.show_bloom(sim.heroine.cell, peak.bloom_radius_tiles)


## One pawn per unit of the combat (`CombatSim.units`), enemies added later included.
func _ensure_pawns() -> void:
	for unit in sim.units:
		if pawns.has(unit):
			continue
		var pawn: PawnView = _new_pawn(unit)
		pawn.material = upright_material
		pawns[unit] = pawn
		sorted.add_child(pawn)
		_adopt_tree_node(unit)


## Puts the node an enemy's behavior tree runs on (`SimAgent`) under this view, so the LimboAI debugger shows the
## tree while the game runs from the editor. The tree runs the same either way.
func _adopt_tree_node(unit: Unit) -> void:
	if not unit.brain is EnemyBrain:
		return
	var agent: SimAgent = (unit.brain as EnemyBrain).agent(unit as Enemy)
	if agent != null and agent.get_parent() == null:
		add_child(agent)


## The pawn that draws `unit`: the one place that maps a kind of unit to how it looks.
func _new_pawn(unit: Unit) -> PawnView:
	if unit is Enemy:
		return EnemyPawn.new(unit, sim)
	if unit is Heroine:
		return HeroinePawn.new(unit, sim)
	return ProtagonistPawn.new(unit, sim)
