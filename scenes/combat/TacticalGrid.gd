class_name TacticalGrid
extends Node2D
## Floor-plane view of the combat map. Builds the room (code-built default or painted `TileMapLayer`s plus
## `RoomProp` scenes) into a `SimGridMap`, keeps the art that goes with it, and draws the floor, vision fans,
## tile overlays, scent ring, intent paths and fog pings. Walls, props and pawns are Y-sorted and drawn by
## `StealthSandboxController` through `SandboxRenderer`.
##
## Game rules live in `CombatSim`; this node only reads it (`refresh_overlays`) and never decides outcomes.

const WallPieceScript = preload("res://scenes/combat/walls/WallPiece.gd")

const TEX_WALLS: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Walls_32x32.png")
const TEX_FURNITURE: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Furniture_32x32_Shadow.png")
const TEX_BATHROOM: Texture2D = preload("res://assets/tilesets/public_bathroom/dirty_publicbathroom_set_withshadow.png")

## Authoring TileSet custom data layer names (see `tools/build_room_tileset.gd`).
const DATA_TILE_TYPE: String = "tile_type" ## `SimGridMap.TileType` value
const DATA_IS_DECAL: String = "is_decal" ## Non-blocking floor clutter drawn on top of the floor
const DATA_PASS_AXIS: String = "pass_axis" ## `SimGridMap.PassAxis` value (directional chair rows)

## Code-built room: wall camera mount on the East sector North wall.
const DEFAULT_ROOM_CAMERA_CELL := Vector2i(14, 1)
const ENEMY_CONE_COLOR := Color("#FF2A3C")
const SUSPICIOUS_CONE_COLOR := Color("#FFD166")
const SCENT_COLOR := Color("#D500F9")
const INTENT_ARROW_COLOR := Color("#FF9E00")
const FIRE_COLOR := Color("#FF6D00")
## Patrol intent arrow length shown for lit enemies (`docs/design/stealth.md`).
const ENEMY_INTENT_PREVIEW_STEPS: int = 3


## Art for a sprite cell (floor decal).
class TileSprite:
	var texture: Texture2D
	var region: Rect2

	func _init(p_texture: Texture2D, p_region: Rect2) -> void:
		texture = p_texture
		region = p_region


## Art and fade data for one multi-cell scene prop (`RoomProp`).
class PropArt:
	var anchor: Vector2i ## Bottom-left cell of the sprite
	var texture: Texture2D
	var region: Rect2 ## Pixel region on `texture`
	var tile_type: int
	var footprint: Array[Vector2i] = []
	var fade_cells: Array[Vector2i] = [] ## Sprite cells north of the footprint ("behind" zone)


## An enemy vision fan to draw.
class ConeOverlay:
	var poly: PackedVector2Array
	var color: Color


## A dotted intention path to draw.
class IntentArrow:
	var path: Array[Vector2i]
	var color: Color


## Logical tile size in pixels. The sim works in tiles; this view converts.
const TILE_SIZE: int = 32

var map: SimGridMap = SimGridMap.new()
## Sim this view reads. Null for a bare map (authoring tests).
var sim: CombatSim = null

var grid_width: int:
	get:
		return map.width
var grid_height: int:
	get:
		return map.height
var tile_size: int:
	get:
		return TILE_SIZE
var camera_lit_cells: Dictionary:
	get:
		return map.camera_lit_cells

var _floor_decals: Dictionary = {} ## Vector2i -> TileSprite
var _props: Array[PropArt] = []
var _prop_cells: Dictionary = {} ## Footprint cell -> index into `_props`
var faded_props: Dictionary = {} ## Prop index -> true while faded to 45%
## Explicit per-cell `WallPiece` definitions (read by `WallRenderer`): Vector2i -> Dictionary
var _wall_piece_overrides: Dictionary = {}

# Overlay caches, rebuilt by `refresh_overlays()` and read by `_draw()` / `WallRenderer`.
var watched_enemy_cells: Dictionary = {} ## Cells inside a visible enemy's cone (red borders)
var player_lit_cells: Dictionary = {}
var heroine_lit_cells: Dictionary = {}
var aura_affected_cells: Dictionary = {} ## Walkable cells inside `aura_scent_radius`
var faded_pillar_cells: Dictionary = {}
## Cutaway fade lobes for `wall_cutaway.gdshader` (read by `WallRenderer`):
## `{ "cell": Vector2i, "center_px": Vector2, "r_inner_px": float, "r_outer_px": float, "max_wall_row": int }`
var wall_fade_lobes: Array[Dictionary] = []
var intent_arrows: Array[IntentArrow] = []
var heroine_intent_cells: Array[Vector2i] = []
var active_enemy_cones: Array[ConeOverlay] = []
var player_vision_poly: PackedVector2Array = PackedVector2Array()
var heroine_vision_poly: PackedVector2Array = PackedVector2Array()
## Test mode for tuning her AI: draw her vision cone and show her through the fog. Off in the real game,
## where her cone is never drawn and she hides in the fog like an enemy.
var show_heroine_debug: bool = false
var dash_target_cell: Vector2i = Vector2i(-1, -1)

## Sub-tile sprite offsets (tweened by the controller for `[Hold Close]`).
var protagonist_subtile_offset: Vector2 = Vector2.ZERO
var heroine_subtile_offset: Vector2 = Vector2.ZERO
var anim_time: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	anim_time += delta
	queue_redraw()


func bind_sim(p_sim: CombatSim) -> void:
	sim = p_sim


## Resets to an empty room with outer walls and clears all art and overlays.
func initialize_grid(width: int, height: int) -> void:
	map.initialize(width, height)
	_floor_decals.clear()
	_props.clear()
	_prop_cells.clear()
	faded_props.clear()
	_wall_piece_overrides.clear()
	watched_enemy_cells.clear()
	player_lit_cells.clear()
	heroine_lit_cells.clear()
	aura_affected_cells.clear()
	faded_pillar_cells.clear()
	wall_fade_lobes.clear()
	intent_arrows.clear()
	heroine_intent_cells.clear()
	active_enemy_cones.clear()
	player_vision_poly = PackedVector2Array()
	heroine_vision_poly = PackedVector2Array()
	queue_redraw()


# ==============================================================================
# Room building
# ==============================================================================

## Code-built `21x15` sandbox room (used when nothing is painted in the scene).
func build_default_sandbox_room(wall_camera_radius_tiles: float) -> void:
	initialize_grid(SimGridMap.DEFAULT_WIDTH, SimGridMap.DEFAULT_HEIGHT)

	var pillars: Array[Vector2i] = [
		Vector2i(5, 4), Vector2i(5, 5),
		Vector2i(5, 9), Vector2i(5, 10),
		Vector2i(10, 4), Vector2i(10, 10),
		Vector2i(15, 4), Vector2i(15, 5),
		Vector2i(15, 9), Vector2i(15, 10),
	]
	for p_cell in pillars:
		register_prop(p_cell, TEX_FURNITURE, Rect2(15, 4, 1, 2), SimGridMap.TileType.PILLAR, SimGridMap.PassAxis.ALL, [Vector2i(0, 0)] as Array[Vector2i], true)

	var low_covers: Array[Vector2i] = [
		Vector2i(8, 7), Vector2i(9, 7),
		Vector2i(12, 6), Vector2i(12, 8),
	]
	for lc_cell in low_covers:
		register_prop(lc_cell, TEX_FURNITURE, Rect2(10, 4, 1, 2), SimGridMap.TileType.LOW_COVER, SimGridMap.PassAxis.ALL, [Vector2i(0, 0)] as Array[Vector2i], false)

	map.set_tile_type(Vector2i(10, 12), SimGridMap.TileType.CONTAMINATED_WATER)
	map.set_tile_type(Vector2i(11, 12), SimGridMap.TileType.CONTAMINATED_WATER)

	_set_decal(Vector2i(4, 8), TEX_FURNITURE, Rect2(9 * 32, 9 * 32, 32, 32))
	_set_decal(Vector2i(11, 5), TEX_FURNITURE, Rect2(10 * 32, 9 * 32, 32, 32))
	_set_decal(Vector2i(13, 10), TEX_FURNITURE, Rect2(8 * 32, 9 * 32, 32, 32))
	_set_decal(Vector2i(7, 11), TEX_FURNITURE, Rect2(10 * 32, 10 * 32, 32, 32))

	map.add_wall_camera(DEFAULT_ROOM_CAMERA_CELL, wall_camera_radius_tiles)
	queue_redraw()


## Builds the room from painted `TileMapLayer`s (`res://assets/tilesets/stealth_room_tileset.tres`), applied
## in order; room size = bounding box of all painted cells and props. Each tile's custom data defines gameplay,
## its atlas art defines the look. `props` are `RoomProp` nodes in the same coordinate space.
## Returns `false` (leaving the grid untouched) when nothing is painted.
func load_from_tile_map_layers(layers: Array[TileMapLayer], props: Array[RoomProp] = []) -> bool:
	var bounds := Rect2i()
	var has_cells: bool = false
	for layer in layers:
		var used: Rect2i = layer.get_used_rect()
		if used.size == Vector2i.ZERO:
			continue
		bounds = used if not has_cells else bounds.merge(used)
		has_cells = true
	for prop in props:
		var anchor: Vector2i = prop.get_anchor_cell()
		var size_cells: Vector2i = prop.get_size_cells()
		var prop_rect := Rect2i(anchor.x, anchor.y - size_cells.y + 1, size_cells.x, size_cells.y)
		bounds = prop_rect if not has_cells else bounds.merge(prop_rect)
		has_cells = true
	if not has_cells:
		return false

	initialize_grid(bounds.size.x, bounds.size.y)
	for layer in layers:
		for painted_cell in layer.get_used_cells():
			_apply_painted_cell(layer, painted_cell, painted_cell - bounds.position)
	for prop in props:
		var anchor_cell: Vector2i = prop.get_anchor_cell() - bounds.position
		if prop is WallPieceScript:
			register_wall_piece_prop(anchor_cell, prop)
		else:
			register_prop(anchor_cell, prop.texture, prop.region, prop.tile_type, prop.pass_axis, prop.get_footprint_offsets(), prop.fade_when_occluding)
	queue_redraw()
	return true


## Registers a `WallPiece` prop scene at `anchor`: its footprint becomes `TileType.WALL` and its
## composite layer definition is stored so `WallRenderer` draws this exact piece.
func register_wall_piece_prop(anchor: Vector2i, wall_piece: RoomProp) -> bool:
	if wall_piece == null or not map.is_in_bounds(anchor):
		return false
	for offset in wall_piece.get_footprint_offsets():
		var c: Vector2i = anchor + offset
		if map.is_in_bounds(c):
			map.set_tile_type(c, SimGridMap.TileType.WALL, wall_piece.pass_axis as SimGridMap.PassAxis)
	_wall_piece_overrides[anchor] = WallRenderer.extract_definition_from_node(wall_piece, wall_piece.scene_file_path)
	return true


## Overrides the `WallPiece` scene drawn at `cell` (and makes `cell` a wall).
func set_wall_piece_override(cell: Vector2i, scene_path: String) -> bool:
	if not map.is_in_bounds(cell) or scene_path.is_empty():
		return false
	map.set_tile_type(cell, SimGridMap.TileType.WALL)
	var def: Dictionary = WallRenderer.get_wall_piece_definition(scene_path)
	if def.is_empty():
		return false
	_wall_piece_overrides[cell] = def
	return true


func get_wall_piece_override(cell: Vector2i) -> Dictionary:
	return _wall_piece_overrides.get(cell, {}) as Dictionary


## Registers one multi-cell prop. `anchor` = bottom-left sprite cell; `region` is in 32px cells
## (`col, row, width_cells, height_cells`); `footprint_offsets` (relative to `anchor`, `dy <= 0` is north) get
## `tile_type` / `pass_axis` on the map. Other sprite cells stay walkable; for tall props the ones north of the
## footprint are the fade zone. Returns the prop index, or `-1` if no footprint cell is inside the grid.
func register_prop(
	anchor: Vector2i,
	texture: Texture2D,
	region: Rect2,
	tile_type: int,
	pass_axis: int,
	footprint_offsets: Array[Vector2i],
	fade_enabled: bool = true
) -> int:
	var size_cells := Vector2i(maxi(1, roundi(region.size.x)), maxi(1, roundi(region.size.y)))
	var cells: Array[Vector2i] = []
	for offset in footprint_offsets:
		var c: Vector2i = anchor + offset
		if map.is_in_bounds(c) and not cells.has(c):
			cells.append(c)
	if cells.is_empty():
		return -1

	var index: int = _props.size()
	for c in cells:
		map.set_tile_type(c, tile_type as SimGridMap.TileType, pass_axis as SimGridMap.PassAxis)
		_prop_cells[c] = index

	var fade_cells: Array[Vector2i] = []
	if fade_enabled and tile_type == SimGridMap.TileType.PILLAR:
		for dx in range(size_cells.x):
			var col: int = anchor.x + dx
			var base_row: int = -1000000
			for c in cells:
				if c.x == col:
					base_row = maxi(base_row, c.y)
			if base_row == -1000000:
				continue
			for row in range(anchor.y - size_cells.y + 1, base_row):
				var fade_cell := Vector2i(col, row)
				if map.is_in_bounds(fade_cell) and not cells.has(fade_cell):
					fade_cells.append(fade_cell)

	var prop := PropArt.new()
	prop.anchor = anchor
	prop.texture = texture
	prop.region = Rect2(region.position * float(tile_size), region.size * float(tile_size))
	prop.tile_type = tile_type
	prop.footprint = cells
	prop.fade_cells = fade_cells
	_props.append(prop)
	return index


func get_props() -> Array[PropArt]:
	return _props


## True when `cell` belongs to a scene prop's footprint (drawn by the prop, not per cell).
func is_cell_owned_by_prop(cell: Vector2i) -> bool:
	return _prop_cells.has(cell)


func _apply_painted_cell(layer: TileMapLayer, painted_cell: Vector2i, cell: Vector2i) -> void:
	var data: TileData = layer.get_cell_tile_data(painted_cell)
	if data == null:
		return
	var tile_type: SimGridMap.TileType = int(data.get_custom_data(DATA_TILE_TYPE)) as SimGridMap.TileType
	var pass_axis: SimGridMap.PassAxis = SimGridMap.PassAxis.ALL
	if layer.tile_set != null and layer.tile_set.get_custom_data_layer_by_name(DATA_PASS_AXIS) >= 0:
		pass_axis = int(data.get_custom_data(DATA_PASS_AXIS)) as SimGridMap.PassAxis

	var atlas := layer.tile_set.get_source(layer.get_cell_source_id(painted_cell)) as TileSetAtlasSource
	var atlas_coords: Vector2i = layer.get_cell_atlas_coords(painted_cell)
	var sprite: TileSprite = null
	if atlas != null and atlas.texture != null:
		sprite = TileSprite.new(atlas.texture, Rect2(atlas.get_tile_texture_region(atlas_coords)))
		if tile_type == SimGridMap.TileType.FLOOR and atlas.texture == TEX_WALLS and atlas_coords != Vector2i(9, 1):
			tile_type = SimGridMap.TileType.WALL

	if layer.tile_set != null and layer.tile_set.get_custom_data_layer_by_name(DATA_IS_DECAL) >= 0 and bool(data.get_custom_data(DATA_IS_DECAL)):
		if sprite != null:
			_floor_decals[cell] = sprite
		return
	map.set_tile_type(cell, tile_type, pass_axis)


func _set_decal(cell: Vector2i, texture: Texture2D, region: Rect2) -> void:
	_floor_decals[cell] = TileSprite.new(texture, region)


# Map queries used by `WallRenderer` (it reads this node through `get`/`call`).

func is_in_bounds(cell: Vector2i) -> bool:
	return map.is_in_bounds(cell)


func get_tile_type(cell: Vector2i) -> SimGridMap.TileType:
	return map.get_tile_type(cell)


func is_walkable(cell: Vector2i) -> bool:
	return map.is_walkable(cell)


func is_2tile_wall_cell(cell: Vector2i) -> bool:
	return WallRenderer.is_2tile_wall_cell(self, cell)


func cell_to_world_center(cell: Vector2i) -> Vector2:
	return to_px(map.cell_center(cell))


## Tile units (as used by `SimGridMap`) to grid-local pixels.
func to_px(tile_pos: Vector2) -> Vector2:
	return tile_pos * float(TILE_SIZE)


# ==============================================================================
# Overlays (read from the sim)
# ==============================================================================

## Rebuilds every overlay cache from the bound sim: friendly vision fans and lit cells, the scent ring,
## visible enemy cones, camera intent arrows, the dash reticle, the heroine's next-tick path and occlusion fades.
func refresh_overlays() -> void:
	if sim == null:
		return
	var body: HeroineBody = sim.body
	var b: BalanceConfig = sim.balance
	var p: Protagonist = sim.protagonist
	var h: Heroine = sim.heroine
	var crouching: bool = sim.heroine.is_crouching
	var cone_deg: float = b.vision_cone_angle_deg
	var p_range: float = b.player_vision_crouching_tiles if crouching else b.player_vision_standing_tiles
	var e_range: float = b.enemy_vision_tiles

	player_lit_cells = _to_set(map.compute_cone_cells(p.cell, p.facing, p_range, cone_deg, crouching))
	player_vision_poly = compute_smooth_vision_fan_polygon(p.cell, p.facing, p_range, cone_deg, crouching)

	heroine_lit_cells = _to_set(map.compute_cone_cells(h.cell, h.facing, p_range, cone_deg, crouching))
	heroine_vision_poly = compute_smooth_vision_fan_polygon(h.cell, h.facing, p_range, cone_deg, crouching)

	aura_affected_cells.clear()
	if body.aura_scent_radius > 0.05:
		aura_affected_cells = _to_set(map.compute_radius_cells(h.cell, body.aura_scent_radius))

	watched_enemy_cells.clear()
	intent_arrows.clear()
	active_enemy_cones.clear()
	for enemy in sim.enemies:
		if not enemy.is_active():
			continue
		var in_cam: bool = sim.is_cell_lit(enemy.cell)
		var in_friendly_sight: bool = player_lit_cells.has(enemy.cell)
		if (in_cam or in_friendly_sight) and not enemy.is_pinning():
			for ec in map.compute_cone_cells(enemy.cell, enemy.facing, e_range, cone_deg, false):
				watched_enemy_cells[ec] = true
			var cone := ConeOverlay.new()
			cone.poly = compute_smooth_vision_fan_polygon(enemy.cell, enemy.facing, e_range, cone_deg, false)
			cone.color = ENEMY_CONE_COLOR
			if enemy.state == Enemy.State.SUSPICIOUS:
				cone.color = SUSPICIOUS_CONE_COLOR
			elif enemy.state == Enemy.State.SCENT_DRIFT:
				cone.color = SCENT_COLOR
			active_enemy_cones.append(cone)
		if in_cam:
			var preview: Array[Vector2i] = enemy.get_intent_preview_cells(map, ENEMY_INTENT_PREVIEW_STEPS, sim.pins.is_heroine_pinned())
			if preview.size() >= 2:
				var arrow := IntentArrow.new()
				arrow.path = preview
				arrow.color = INTENT_ARROW_COLOR
				intent_arrows.append(arrow)

	var dash_enemy: PatrolEnemy = sim.find_dash_target()
	dash_target_cell = dash_enemy.cell if dash_enemy != null else Vector2i(-1, -1)

	heroine_intent_cells = sim.get_heroine_preview_cells()

	var occupied: Array[Vector2i] = [p.cell, h.cell]
	for enemy in sim.enemies:
		if enemy.is_active() and is_enemy_detected_by_player(enemy):
			occupied.append(enemy.cell)
	update_pillar_occlusion(occupied)
	queue_redraw()


static func _to_set(cells: Array[Vector2i]) -> Dictionary:
	var result: Dictionary = {}
	for c in cells:
		result[c] = true
	return result


## The player sees a cell inside his own cone or in camera or fire light. Her sight is never shared.
func is_cell_visible_to_player(cell: Vector2i) -> bool:
	var lit: bool = sim.is_cell_lit(cell) if sim != null else map.is_cell_camera_lit(cell)
	return player_lit_cells.has(cell) or lit


## Shown only when the player sees its cell, or while holding someone.
## Enemies in unlit fog are hidden (only their `~` pings show).
func is_enemy_visible_to_player(enemy: Enemy) -> bool:
	if enemy == null:
		return false
	if enemy.is_pinning():
		return true
	return is_cell_visible_to_player(enemy.cell)


## She hides in the fog by the same rule as an enemy (`show_heroine_debug` always shows her).
func is_heroine_visible_to_player() -> bool:
	if sim == null:
		return false
	return show_heroine_debug or is_cell_visible_to_player(sim.heroine.cell)


## Visible, or marked by a fog ping on its cell.
func is_enemy_detected_by_player(enemy: Enemy) -> bool:
	if is_enemy_visible_to_player(enemy):
		return true
	return enemy != null and sim != null and sim.has_fog_ping_at(enemy.cell)


func compute_smooth_vision_fan_polygon(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float,
	viewer_is_crouching: bool,
	ray_count: int = 48
) -> PackedVector2Array:
	var poly := PackedVector2Array()
	var origin_px: Vector2 = cell_to_world_center(origin_cell)
	poly.append(origin_px)

	var base_angle: float = facing_dir.angle() if facing_dir.length_squared() > 0.01 else 0.0
	var half_rad: float = deg_to_rad(cone_angle_deg * 0.5)
	var max_dist_px: float = max_range_tiles * float(tile_size)
	var step_px: float = 4.0

	for i in range(ray_count + 1):
		var ang: float = base_angle - half_rad + (float(i) / float(ray_count)) * (half_rad * 2.0)
		var dir := Vector2.from_angle(ang)
		var hit_px: Vector2 = origin_px + dir * max_dist_px
		var d: float = step_px
		while d <= max_dist_px:
			var sample_px: Vector2 = origin_px + dir * d
			var sample_cell := Vector2i(int(floorf(sample_px.x / float(tile_size))), int(floorf(sample_px.y / float(tile_size))))
			if sample_cell != origin_cell:
				var t: SimGridMap.TileType = map.get_tile_type(sample_cell)
				if t == SimGridMap.TileType.WALL or t == SimGridMap.TileType.PILLAR or (t == SimGridMap.TileType.LOW_COVER and viewer_is_crouching):
					hit_px = sample_px
					break
			d += step_px
		poly.append(hit_px)
	return poly


## Updates the 45% fade of tall props (`faded_props`) and the wall cutaway lobes (`wall_fade_lobes` +
## `faded_pillar_cells`):
## - props fade when a detected character stands in any of their `fade_cells`;
## - walls and non-prop pillars fade when a character, intent waypoint or camera is behind them
##   (`source.y < wall.y`) or right beside their back/side (`source.y == wall.y`, `abs(dx) == 1`);
## - characters in front (south) never fade walls.
func update_pillar_occlusion(occupied_cells: Array[Vector2i]) -> void:
	faded_pillar_cells.clear()
	faded_props.clear()
	wall_fade_lobes.clear()

	var occupied_map: Dictionary = {}
	for oc: Vector2i in occupied_cells:
		occupied_map[oc] = true
	if sim != null:
		for ping in sim.fog_pings:
			occupied_map[ping.cell] = true

	for prop_index in range(_props.size()):
		for fade_cell: Vector2i in _props[prop_index].fade_cells:
			if occupied_map.has(fade_cell):
				faded_props[prop_index] = true
				for fc: Vector2i in _props[prop_index].footprint:
					faded_pillar_cells[fc] = true
				break

	# 1. Characters and pings (friendly: 26..58px, others: 24..54px)
	for oc_key in occupied_map.keys():
		var oc_cell: Vector2i = oc_key as Vector2i
		var is_friendly: bool = sim != null and (oc_cell == sim.protagonist.cell or oc_cell == sim.heroine.cell)
		_add_fade_lobe(oc_cell, Vector2(0.0, -10.0), 26.0 if is_friendly else 24.0, 58.0 if is_friendly else 54.0)

	# 2. Intent path waypoints (16..38px)
	var waypoint_seen: Dictionary = occupied_map.duplicate()
	var waypoints: Array[Vector2i] = heroine_intent_cells.duplicate()
	for arrow in intent_arrows:
		waypoints.append_array(arrow.path)
	for wp in waypoints:
		if not waypoint_seen.has(wp):
			waypoint_seen[wp] = true
			_add_fade_lobe(wp, Vector2(0.0, -6.0), 16.0, 38.0)

	# 3. Cameras behind a wall (32..70px)
	for cam in map.get_cameras():
		wall_fade_lobes.append({
			"cell": cam.playable_cell,
			"center_px": to_px(cam.light_origin) + Vector2(0.0, -8.0),
			"r_inner_px": 32.0,
			"r_outer_px": 70.0,
			"max_wall_row": cam.playable_cell.y,
		})

	for c in map.get_all_cells():
		if _prop_cells.has(c):
			continue
		var t: SimGridMap.TileType = map.get_tile_type(c)
		if t == SimGridMap.TileType.PILLAR:
			if occupied_map.has(c + Vector2i(0, -1)):
				faded_pillar_cells[c] = true
			continue
		if t != SimGridMap.TileType.WALL:
			continue
		var wall_overhang_px: Vector2 = cell_to_world_center(c) + Vector2(0.0, -10.0)
		for lobe: Dictionary in wall_fade_lobes:
			if c.y < int(lobe["max_wall_row"]):
				continue # Trigger is in front (south) of this wall
			var src_cell: Vector2i = lobe["cell"] as Vector2i
			var dx: int = absi(c.x - src_cell.x)
			var dy: int = c.y - src_cell.y
			var dist_px: float = wall_overhang_px.distance_to(lobe["center_px"] as Vector2)
			if (dy == 1 and dx <= 1) or (dy == 0 and dx == 1) or (dy <= 2 and dist_px <= float(lobe["r_outer_px"])):
				faded_pillar_cells[c] = true
				break


func _add_fade_lobe(cell: Vector2i, center_offset: Vector2, r_inner: float, r_outer: float) -> void:
	wall_fade_lobes.append({
		"cell": cell,
		"center_px": cell_to_world_center(cell) + center_offset,
		"r_inner_px": r_inner,
		"r_outer_px": r_outer,
		"max_wall_row": cell.y,
	})


# ==============================================================================
# Floor-plane drawing
# ==============================================================================

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	_draw_floor()
	_draw_vision_fans()
	_draw_watched_cells()
	_draw_scent_ring()
	_draw_fire_and_traps()
	_draw_intent_paths(font)
	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			if map.get_tile_type(cell) == SimGridMap.TileType.WALL:
				WallRenderer.draw_floor_shadow_and_perimeter_wall(self, cell, Rect2(x * tile_size, y * tile_size, tile_size, tile_size))
	_draw_fog_pings_and_dash_reticle(font)


## Floor tiles, decals, grid hairlines, contaminated water and camera brackets, tinted by light.
func _draw_floor() -> void:
	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			var rect := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
			var t: SimGridMap.TileType = map.get_tile_type(cell)
			var is_lit_by_player: bool = player_lit_cells.has(cell)
			var is_lit_by_cam: bool = map.is_cell_camera_lit(cell)

			var tile_modulate := Color(0.38, 0.41, 0.52, 1.0)
			if is_lit_by_player:
				tile_modulate = Color(0.76, 0.84, 0.96, 1.0)
			elif is_lit_by_cam:
				tile_modulate = Color(0.62, 0.78, 0.90, 1.0)

			if t == SimGridMap.TileType.WALL:
				draw_rect(rect, Color("#0E1017"), true)
			elif TEX_WALLS != null:
				draw_texture_rect_region(TEX_WALLS, rect, Rect2(9 * 32, 1 * 32, 32, 32), tile_modulate)
			else:
				draw_rect(rect, Color("#151821"), true)

			if _floor_decals.has(cell):
				var decal: TileSprite = _floor_decals[cell]
				draw_texture_rect_region(decal.texture, rect, decal.region, tile_modulate)

			draw_rect(rect, Color(0.55, 0.70, 0.90, 0.08), false, 1.0)
			draw_line(rect.position + Vector2(-2, 0), rect.position + Vector2(2, 0), Color(0.55, 0.70, 0.90, 0.18), 1.0)
			draw_line(rect.position + Vector2(0, -2), rect.position + Vector2(0, 2), Color(0.55, 0.70, 0.90, 0.18), 1.0)

			if t == SimGridMap.TileType.CONTAMINATED_WATER:
				var water_rect := rect.grow(-1.0)
				draw_rect(water_rect, Color(0.68, 0.0, 0.86, 0.30), true)
				if TEX_BATHROOM != null:
					draw_texture_rect_region(TEX_BATHROOM, rect, Rect2(6 * 32, 5 * 32, 32, 32), Color(0.88, 0.25, 1.0, 0.85))
				draw_rect(water_rect, SCENT_COLOR, false, 1.0)
				var ripple_r: float = 4.0 + 5.0 * (0.5 + 0.5 * sin(anim_time * 3.0 + float(x + y)))
				draw_arc(cell_to_world_center(cell), ripple_r, 0.0, TAU, 16, Color(1.0, 0.45, 1.0, 0.60), 1.0)

			if is_lit_by_cam and map.is_walkable(cell):
				draw_corner_brackets(rect.grow(-2.0), 4.0, Color(0.0, 0.90, 1.0, 0.28), 1.0)


func _draw_vision_fans() -> void:
	if player_vision_poly.size() >= 3:
		draw_colored_polygon(player_vision_poly, Color(0.0, 0.90, 1.0, 0.09))
		draw_polyline(player_vision_poly, Color(0.0, 0.90, 1.0, 0.28), 1.0)
	if show_heroine_debug and heroine_vision_poly.size() >= 3:
		draw_colored_polygon(heroine_vision_poly, Color(0.95, 0.55, 0.85, 0.12))
		draw_polyline(heroine_vision_poly, Color(0.98, 0.62, 0.88, 0.70), 1.5)
		for cell_key in heroine_lit_cells.keys():
			var hc: Vector2i = cell_key as Vector2i
			draw_rect(Rect2(hc.x * tile_size, hc.y * tile_size, tile_size, tile_size).grow(-4.0), Color(0.98, 0.62, 0.88, 0.45), false, 1.0)
	for cone in active_enemy_cones:
		if cone.poly.size() >= 3:
			draw_colored_polygon(cone.poly, Color(cone.color.r, cone.color.g, cone.color.b, 0.14))
			draw_polyline(cone.poly, Color(cone.color.r, cone.color.g, cone.color.b, 0.50), 1.2)


## Red tile borders and hatching on cells a visible enemy watches.
func _draw_watched_cells() -> void:
	for cell_key in watched_enemy_cells.keys():
		var c: Vector2i = cell_key as Vector2i
		var inner := Rect2(c.x * tile_size, c.y * tile_size, tile_size, tile_size).grow(-2.0)
		draw_rect(inner, Color(1.0, 0.12, 0.20, 0.20), true)
		_draw_hazard_hatching(inner, Color(1.0, 0.22, 0.30, 0.34))
		draw_rect(inner, ENEMY_CONE_COLOR, false, 1.5)
		draw_corner_brackets(inner.grow(-1.5), 4.0, Color(1.0, 0.60, 0.65, 0.90), 1.2)


## Static pink circle at `aura_scent_radius` plus a highlight on every affected walkable tile.
func _draw_scent_ring() -> void:
	if sim == null or sim.body.aura_scent_radius <= 0.05:
		return
	var pink_fill := Color(0.96, 0.44, 0.72, 0.10)
	var pink_tile_border := Color(0.98, 0.50, 0.78, 0.32)
	for aura_key in aura_affected_cells.keys():
		var ac: Vector2i = aura_key as Vector2i
		if watched_enemy_cells.has(ac):
			continue
		var a_rect := Rect2(ac.x * tile_size, ac.y * tile_size, tile_size, tile_size).grow(-1.5)
		draw_rect(a_rect, pink_fill, true)
		draw_rect(a_rect, pink_tile_border, false, 1.0)
	var heroine_center: Vector2 = cell_to_world_center(sim.heroine.cell) + heroine_subtile_offset
	draw_arc(heroine_center, sim.body.aura_scent_radius * float(tile_size), 0.0, TAU, 64, Color(1.0, 0.52, 0.80, 0.72), 1.6)


## Burning Molotov cells (orange) and armed room traps (dim marker; how traps are revealed is still open).
func _draw_fire_and_traps() -> void:
	if sim == null:
		return
	for c in sim.get_burning_cells().keys():
		var cell: Vector2i = c as Vector2i
		var rect := Rect2(cell.x * tile_size, cell.y * tile_size, tile_size, tile_size).grow(-1.0)
		var flicker: float = 0.30 + 0.10 * sin(anim_time * 9.0 + float(cell.x * 3 + cell.y))
		draw_rect(rect, Color(1.0, 0.45, 0.05, flicker), true)
		draw_rect(rect, FIRE_COLOR, false, 1.2)
	for trap in sim.room_traps:
		if trap.armed:
			var t_rect := Rect2(trap.cell.x * tile_size, trap.cell.y * tile_size, tile_size, tile_size).grow(-9.0)
			draw_rect(t_rect, Color(0.85, 0.75, 0.30, 0.22), false, 1.0)


## Heroine next-tick path (1 vs. 2 tiles) and 3-tick enemy patrol arrows.
func _draw_intent_paths(font: Font) -> void:
	if heroine_intent_cells.size() >= 2 and is_heroine_visible_to_player():
		var h_step_count: int = heroine_intent_cells.size() - 1
		var h_col := Color("#00E5FF") if h_step_count == 1 else Color("#72EFDD")
		for idx in range(1, heroine_intent_cells.size()):
			var step_c: Vector2i = heroine_intent_cells[idx]
			var step_rect := Rect2(step_c.x * tile_size, step_c.y * tile_size, tile_size, tile_size).grow(-3.0)
			draw_rect(step_rect, Color(h_col.r, h_col.g, h_col.b, 0.14), true)
			if idx == heroine_intent_cells.size() - 1:
				draw_corner_brackets(step_rect, 5.0, h_col, 1.5)
				if font != null:
					draw_string(font, step_rect.position + Vector2(2, 9), "1T" if h_step_count == 1 else "2T>>", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, h_col)
		for i in range(heroine_intent_cells.size() - 1):
			var hp0: Vector2 = cell_to_world_center(heroine_intent_cells[i])
			var hp1: Vector2 = cell_to_world_center(heroine_intent_cells[i + 1])
			draw_dashed_line(hp0, hp1, h_col, 2.0, 3.5)
			draw_circle(hp1, 2.8, h_col)

	for arrow in intent_arrows:
		var path: Array[Vector2i] = arrow.path
		for i in range(path.size() - 1):
			var p0: Vector2 = cell_to_world_center(path[i])
			var p1: Vector2 = cell_to_world_center(path[i + 1])
			draw_dashed_line(p0, p1, arrow.color, 2.0, 4.0)
			draw_circle(p1, 3.0, arrow.color)
			if i == path.size() - 2:
				var dir: Vector2 = (p1 - p0).normalized()
				var perp: Vector2 = Vector2(-dir.y, dir.x)
				draw_colored_polygon(PackedVector2Array([
					p1 + dir * 3.0,
					p1 - dir * 6.0 + perp * 4.5,
					p1 - dir * 6.0 - perp * 4.5,
				]), arrow.color)


func _draw_fog_pings_and_dash_reticle(font: Font) -> void:
	if sim != null:
		for ping in sim.fog_pings:
			var p_center: Vector2 = cell_to_world_center(ping.cell)
			var p_col: Color = SCENT_COLOR
			var ring_expand: float = 9.0 + 4.0 * (0.5 + 0.5 * sin(anim_time * 8.0))
			draw_arc(p_center, ring_expand, 0.0, TAU, 28, p_col, 2.0)
			draw_arc(p_center, ring_expand + 4.5, 0.0, TAU, 28, Color(p_col.r, p_col.g, p_col.b, 0.45), 1.2)
			if font != null:
				draw_string(font, p_center + Vector2(-4, 4), "~", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, p_col)

	if map.is_in_bounds(dash_target_cell):
		var d_rect := Rect2(dash_target_cell.x * tile_size + 1, dash_target_cell.y * tile_size + 1, tile_size - 2, tile_size - 2)
		draw_corner_brackets(d_rect, 7.0, Color("#00E5FF"), 2.0)
		if font != null:
			draw_string(font, d_rect.position + Vector2(3, 11), "[F] DASH", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#00E5FF"))


func _draw_hazard_hatching(rect: Rect2, col: Color) -> void:
	var step: float = 7.0
	var w: float = rect.size.x
	var h: float = rect.size.y
	var d: float = -h
	while d < w:
		var x0: float = clampf(d, 0.0, w)
		var y0: float = clampf(-d, 0.0, h)
		var x1: float = clampf(d + h, 0.0, w)
		var y1: float = clampf(h - (d + h - w), 0.0, h)
		draw_line(rect.position + Vector2(x0, y0), rect.position + Vector2(x1, y1), col, 1.0)
		d += step


func draw_corner_brackets(rect: Rect2, len_px: float, col: Color, width: float) -> void:
	var tl: Vector2 = rect.position
	var top_right := Vector2(rect.end.x, rect.position.y)
	var bl := Vector2(rect.position.x, rect.end.y)
	var br: Vector2 = rect.end
	draw_line(tl, tl + Vector2(len_px, 0), col, width)
	draw_line(tl, tl + Vector2(0, len_px), col, width)
	draw_line(top_right, top_right + Vector2(-len_px, 0), col, width)
	draw_line(top_right, top_right + Vector2(0, len_px), col, width)
	draw_line(bl, bl + Vector2(len_px, 0), col, width)
	draw_line(bl, bl + Vector2(0, -len_px), col, width)
	draw_line(br, br + Vector2(-len_px, 0), col, width)
	draw_line(br, br + Vector2(0, -len_px), col, width)
