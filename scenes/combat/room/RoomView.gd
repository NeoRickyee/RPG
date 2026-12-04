class_name RoomView
extends Node2D
## A room as it is painted, shown as it is: the floor `TileMapLayer`s, the `RoomProp` scenes under `Props`, a
## wall piece scene on every wall cell, wall cameras and one pawn per unit. Everything upright lives under one
## Y-sorted node, so Godot orders it; nothing is rebuilt per frame. Coordinates are room pixels: cell `(x, y)` is
## at `(x, y) * Grid.TILE_PX`, and the camera decides where the room sits on screen.
##
## `build` reads the painted nodes into `map` (through `RoomLoader`) and sets the room up once. `bind_sim` gives
## it a combat to show; after that it follows the sim's ticks and `refresh` brings it up to date after anything
## else. It reads the sim and decides nothing.
##
## Children it expects: any number of `TileMapLayer`s and a `Props` node holding `RoomProp` scenes.

const SHADER: Shader = preload("res://shaders/scene_lit.gdshader")
const PROPS_NODE: String = "Props"
const TILE: float = Grid.TILE_PX
const BACKDROP_COLOR := Color("#0E1017")
## Base tints; the lighting shader greys out whatever the light does not reach.
const FLOOR_TINT := Color(0.76, 0.84, 0.96)
const WALL_TINT := Color(0.72, 0.76, 0.88)
const PROP_TINT := Color(0.75, 0.80, 0.92)
## The lit shader takes this many cutaway lobes.
const MAX_FADE_LOBES: int = 24


## A hole the cutaway opens in the walls in front of someone or something worth seeing.
class Lobe:
	var cell: Vector2i ## Who or what it is for. Only walls at or south of this row fade
	var center_px: Vector2
	var r_inner_px: float
	var r_outer_px: float

	func _init(p_cell: Vector2i, p_center_px: Vector2, p_r_inner_px: float, p_r_outer_px: float) -> void:
		cell = p_cell
		center_px = p_center_px
		r_inner_px = p_r_inner_px
		r_outer_px = p_r_outer_px


var map: SimGridMap
## The cameras of its `WallCameraMarker`s, hung on `map` by `build`. A combat in this room lights them (`add_lights_to`).
var cameras: Array[WallCamera] = []
var sim: CombatSim = null
var overlay := RoomOverlay.new()
var vision_mask := VisionMask.new()
## The props of the room and the cell each one's anchor stands on.
var prop_anchors: Dictionary[RoomProp, Vector2i] = {}
var pawns: Dictionary[Unit, PawnView] = {}
var fade_lobes: Array[Lobe] = []

var _sorted := Node2D.new()
var _floor_material := ShaderMaterial.new()
var _upright_material := ShaderMaterial.new()


# ==============================================================================
# Building the room
# ==============================================================================

## Reads the painted children into `map` and sets up everything that does not change during a combat.
## Returns false when nothing is painted.
func build(balance: BalanceConfig) -> bool:
	var layers: Array[TileMapLayer] = []
	for child in get_children():
		if child is TileMapLayer:
			layers.append(child as TileMapLayer)
	var props_node := get_node_or_null(PROPS_NODE) as Node2D
	var props: Array[RoomProp] = []
	if props_node != null:
		_collect_props(props_node, props)
	var markers: Array[WallCameraMarker] = []
	_collect_camera_markers(self, markers)
	var room: RoomLoader.Room = RoomLoader.load_room(layers, props, markers, balance.wall_camera_radius_tiles)
	if room == null:
		return false
	map = room.map
	cameras = room.cameras

	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_floor_material.shader = SHADER
	_floor_material.set_shader_parameter("sample_at_base", false)
	_upright_material.shader = SHADER
	_upright_material.set_shader_parameter("sample_at_base", true)
	vision_mask.name = "VisionMask"
	add_child(vision_mask)
	for material: ShaderMaterial in [_floor_material, _upright_material]:
		material.set_shader_parameter("light_mask", vision_mask.get_texture())
		material.set_shader_parameter("grid_origin", Vector2.ZERO)
		material.set_shader_parameter("grid_size", Vector2(map.width, map.height) * TILE)

	# The painted room moves so that map cell (0, 0) is at the origin.
	var shift: Vector2 = -Vector2(room.origin_cell) * TILE
	for child in get_children():
		if child is Node2D and child != props_node:
			(child as Node2D).position += shift # Layers, and whatever else is placed in the room (an `Encounter`)
	for layer in layers:
		layer.material = _floor_material
		layer.modulate = FLOOR_TINT
		for painted_cell in layer.get_used_cells():
			if RoomLoader.painted_tile_type(layer, painted_cell) == SimGridMap.TileType.WALL:
				layer.erase_cell(painted_cell) # The wall brush only marks the cell; a wall piece stands on it

	var floor_marks := FloorMarks.new()
	floor_marks.name = "FloorMarks"
	floor_marks.map = map
	floor_marks.material = _floor_material
	add_child(floor_marks)
	overlay.name = "Overlay"
	overlay.bind(map, sim)
	add_child(overlay)
	_sorted.name = "Sorted"
	_sorted.y_sort_enabled = true
	add_child(_sorted)

	var hand_placed_walls: Dictionary[Vector2i, bool] = {}
	for prop in props:
		var anchor: Vector2i = prop.get_anchor_cell() - room.origin_cell
		if prop is WallPiece:
			hand_placed_walls[anchor] = true
			_add_wall_piece(prop as WallPiece, anchor)
		else:
			_add_prop(prop, anchor)
	for cell in map.get_all_cells():
		if map.get_tile_type(cell) == SimGridMap.TileType.WALL and not hand_placed_walls.has(cell):
			var scene := load(WallAutotile.classify(map, cell).get_scene_path()) as PackedScene
			if scene != null:
				_add_wall_piece(scene.instantiate() as WallPiece, cell)
	for camera in cameras:
		var mount := WallCameraView.new(camera)
		_sorted.add_child(mount)
		_light(mount, mount.position.y, TILE)
	queue_redraw()
	return true


func _draw() -> void:
	if map != null:
		draw_rect(Rect2(Vector2.ZERO, Vector2(map.width, map.height) * TILE), BACKDROP_COLOR, true)


func _collect_props(parent: Node, out: Array[RoomProp]) -> void:
	for child in parent.get_children():
		if child is RoomProp:
			out.append(child as RoomProp)
		_collect_props(child, out)


func _collect_camera_markers(parent: Node, out: Array[WallCameraMarker]) -> void:
	for child in parent.get_children():
		if child is WallCameraMarker:
			out.append(child as WallCameraMarker)
		_collect_camera_markers(child, out)


func _add_prop(prop: RoomProp, anchor: Vector2i) -> void:
	prop_anchors[prop] = anchor
	var rows: int = 1
	for offset in prop.get_footprint_offsets():
		rows = maxi(rows, 1 - offset.y)
	var sort_y: float = float(anchor.y + 1) * TILE
	_add_sorted(prop, anchor, PROP_TINT)
	_light(prop, sort_y, float(rows) * TILE)


func _add_wall_piece(piece: WallPiece, cell: Vector2i) -> void:
	var shape: WallAutotile.Shape = WallAutotile.classify(map, cell)
	var sort_y: float = float(cell.y + 1) * TILE
	_add_sorted(piece, cell, WALL_TINT)
	if shape.has_cutaway:
		_light(piece, sort_y, TILE, float(shape.anchor_row + 1) * TILE, sort_y - piece.baseboard_height_px)
	else:
		_light(piece, sort_y, TILE)


## Puts a prop or wall piece under the Y-sorted node. Its own origin is the top of its anchor cell, but it sorts
## by the south edge of that cell, so it goes inside a holder that sits on that line.
func _add_sorted(piece: RoomProp, anchor: Vector2i, tint: Color) -> void:
	var holder := Node2D.new()
	holder.position = Vector2(float(anchor.x), float(anchor.y + 1)) * TILE
	_sorted.add_child(holder)
	if piece.get_parent() != null:
		piece.get_parent().remove_child(piece)
	holder.add_child(piece)
	piece.position = Vector2(0.0, -TILE)
	piece.modulate = Color(tint.r, tint.g, tint.b, piece.modulate.a)


## Gives an upright thing the shared lit material. `sort_y` is the south edge of its footprint and `depth_px`
## how far north the footprint reaches.
func _light(node: CanvasItem, sort_y: float, depth_px: float, cutaway_bottom_y: float = -1.0, cutaway_solid_y: float = 0.0) -> void:
	node.material = _upright_material
	light_upright(node, sort_y - 1.0, depth_px - 2.0, cutaway_bottom_y, cutaway_solid_y)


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
	overlay.bind(map, sim)
	if sim != null:
		sim.tick_completed.connect(_on_tick_completed)
		sim.changed.connect(_on_changed)
	refresh()


## Brings the whole view up to date with the sim: overlays, pawns, fades and light.
func refresh() -> void:
	if sim == null or map == null:
		return
	overlay.refresh()
	_ensure_pawns()
	for pawn: PawnView in pawns.values():
		pawn.sync()
	_refresh_fades()
	vision_mask.update_from(map, sim)


## Debug (`F1`): outline every prop's footprint.
func set_footprints_shown(shown: bool) -> void:
	for prop: RoomProp in prop_anchors:
		prop.show_footprint = shown


## A tick ended.
func _on_tick_completed(_tick_index: int, events: Array[CombatEvent]) -> void:
	_on_changed(events)


## Something changed, on a tick or by a free order: the view plays what happened, then everything else catches up.
func _on_changed(events: Array[CombatEvent]) -> void:
	_ensure_pawns()
	for event in events:
		_play_event(event)
	refresh()


## How each kind of event looks. An event with no branch here changes only what `refresh` shows.
func _play_event(event: CombatEvent) -> void:
	if event is CombatEvents.UnitMoved:
		var moved := event as CombatEvents.UnitMoved
		if pawns.has(moved.unit):
			pawns[moved.unit].show_move(moved.to_cell, moved.is_step)
	elif event is CombatEvents.Hit:
		var hit := event as CombatEvents.Hit
		if pawns.has(hit.target):
			pawns[hit.target].show_hit()
	elif event is CombatEvents.AwarenessChanged:
		var change := event as CombatEvents.AwarenessChanged
		if pawns.has(change.enemy) and change.to_state in [Enemy.State.SUSPICIOUS, Enemy.State.ALERT]:
			pawns[change.enemy].show_start()
	elif event is CombatEvents.ScentPicked:
		overlay.show_scent_pickup()
	elif event is CombatEvents.Peak:
		if overlay.is_heroine_shown():
			overlay.show_bloom(sim.heroine.cell, (event as CombatEvents.Peak).bloom_radius_tiles)


## One pawn per unit of the combat (`CombatSim.units`), enemies added later included.
func _ensure_pawns() -> void:
	for unit in sim.units:
		if pawns.has(unit):
			continue
		var pawn: PawnView = _new_pawn(unit)
		pawn.material = _upright_material
		pawns[unit] = pawn
		_sorted.add_child(pawn)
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
		var hers := HeroinePawn.new(unit, sim)
		hers.overlay = overlay
		return hers
	return ProtagonistPawn.new(unit, sim)


# ==============================================================================
# Fades: tall props and walls open up in front of whoever the player knows about
# ==============================================================================

## The tiles of everyone the player sees: his own, and every tile of each unit `PlayerSight.sees` (her while she is
## shown, an enemy while it is also active). A fade never opens over someone hidden, so it gives nobody away.
func get_known_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = [sim.protagonist.cell]
	for unit in sim.units:
		if unit == sim.protagonist or not _is_shown(unit):
			continue
		for cell in unit.get_cells():
			if not cells.has(cell):
				cells.append(cell)
	return cells


func _is_shown(unit: Unit) -> bool:
	if unit == sim.heroine:
		return overlay.is_heroine_shown()
	if unit is Enemy and not (unit as Enemy).is_active():
		return false
	return sim.player_sight.sees(unit)


## A tall prop fades while someone known stands behind it (`RoomProp.get_fade_offsets`).
func is_prop_occluding(prop: RoomProp, known_cells: Array[Vector2i]) -> bool:
	for offset in prop.get_fade_offsets():
		if known_cells.has(prop_anchors[prop] + offset):
			return true
	return false


## The cutaway lobes: a large one over everyone known (the two of them slightly larger), a small one over each
## intent waypoint, and one in front of every wall camera. A lobe fades only walls at or south of its own row,
## so someone in front of a wall never opens it.
func build_fade_lobes(known_cells: Array[Vector2i]) -> Array[Lobe]:
	var lobes: Array[Lobe] = []
	for cell in known_cells:
		var is_friendly: bool = cell == sim.protagonist.cell or cell == sim.heroine.cell
		lobes.append(Lobe.new(cell, _cell_center(cell) + Vector2(0.0, -10.0), 26.0 if is_friendly else 24.0, 58.0 if is_friendly else 54.0))
	var seen: Array[Vector2i] = known_cells.duplicate()
	for cell in overlay.get_intent_waypoints():
		if not seen.has(cell):
			seen.append(cell)
			lobes.append(Lobe.new(cell, _cell_center(cell) + Vector2(0.0, -6.0), 16.0, 38.0))
	for camera in cameras:
		lobes.append(Lobe.new(camera.playable_cell, camera.light_origin * TILE + Vector2(0.0, -8.0), 32.0, 70.0))
	return lobes


func _refresh_fades() -> void:
	var known_cells: Array[Vector2i] = get_known_cells()
	for prop: RoomProp in prop_anchors:
		prop.set_faded(is_prop_occluding(prop, known_cells))

	fade_lobes = build_fade_lobes(known_cells)
	var packed: Array[Vector4] = []
	var source_bottom_y: Array[float] = []
	for i in range(MAX_FADE_LOBES):
		if i < fade_lobes.size():
			var lobe: Lobe = fade_lobes[i]
			packed.append(Vector4(lobe.center_px.x, lobe.center_px.y, lobe.r_inner_px, lobe.r_outer_px))
			source_bottom_y.append(float(lobe.cell.y + 1) * TILE)
		else:
			packed.append(Vector4.ZERO)
			source_bottom_y.append(999999.0)
	_upright_material.set_shader_parameter("fade_lobe_count", mini(fade_lobes.size(), MAX_FADE_LOBES))
	_upright_material.set_shader_parameter("fade_lobes", packed)
	_upright_material.set_shader_parameter("fade_lobe_source_bottom_y", source_bottom_y)


func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE
