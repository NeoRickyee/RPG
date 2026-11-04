class_name TacticalGrid
extends Node2D
## 1x1 Logical Tile Grid (`32x32px`), `AStarGrid2D` Pathfinding (`DIAGONAL_MODE_NEVER`),
## Line-of-Sight Occlusion (Tall Pillar/Wall vs. Waist-High `Low_Cover`),
## and Klei (*Invisible, Inc.*) Procedural Tactical Overlay Renderer.

# ==============================================================================
# Enums & Constants
# ==============================================================================

enum TileType {
	FLOOR = 0,
	WALL = 1, ## Solid wall / border; blocks movement and all sight
	PILLAR = 2, ## Tall interior pillar; blocks movement and all sight; fades to 45% opacity when occluding behind
	LOW_COVER = 3, ## Waist-high desk/crate/half-wall; blocks movement; blocks sight ONLY when target or viewer is crouching
	CONTAMINATED_WATER = 4, ## Walkable floor hazard; contaminates crystal on step
}

const DEFAULT_WIDTH: int = 21
const DEFAULT_HEIGHT: int = 15
const TILE_SIZE: int = 32

# ==============================================================================
# Grid & Navigation State
# ==============================================================================

@export var grid_width: int = DEFAULT_WIDTH
@export var grid_height: int = DEFAULT_HEIGHT
@export var tile_size: int = TILE_SIZE

var astar: AStarGrid2D = AStarGrid2D.new()
var floor_layer: TileMapLayer = null

## Logical tile storage: `Vector2i -> TileType`
var _tiles: Dictionary = {}
## Persistent or temporary camera light sources: `Array[Dictionary]`
## `{ "cell": Vector2i, "radius": float, "facing": Vector2, "is_cone": bool, "cone_deg": float }`
var _camera_sources: Array[Dictionary] = []

## Cached visual telemetry sets updated every tick/step for `_draw()`
var watched_enemy_cells: Dictionary = {} ## `Vector2i -> true` (1px crisp Red inner border)
var player_lit_cells: Dictionary = {} ## `Vector2i -> true` (subtle Cyan border)
var camera_lit_cells: Dictionary = {} ## `Vector2i -> true` (subtle Amber/Cyan recon tint)
var faded_pillar_cells: Dictionary = {} ## `Vector2i -> true` (45% opacity fade when unit or red border is behind)
var intent_arrows: Array[Dictionary] = [] ## `{ "path": Array[Vector2i], "color": Color }`
var fog_echo_pings: Array[Dictionary] = [] ## `{ "cell": Vector2i, "color": Color, "label": String, "ttl": int }`

## Current actor positions for rendering and occlusion checks
var protagonist_cell: Vector2i = Vector2i(2, 7)
var protagonist_facing: Vector2 = Vector2.RIGHT
var protagonist_subtile_offset: Vector2 = Vector2.ZERO
var heroine_cell: Vector2i = Vector2i(1, 7)
var heroine_facing: Vector2 = Vector2.RIGHT
var heroine_subtile_offset: Vector2 = Vector2.ZERO
var dash_target_cell: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	_setup_tile_map_layer()
	initialize_grid(grid_width, grid_height)


func _setup_tile_map_layer() -> void:
	if floor_layer == null:
		floor_layer = TileMapLayer.new()
		floor_layer.name = "FloorTileMapLayer"
		add_child(floor_layer)


## Initializes an empty room with outer walls and configures `AStarGrid2D` (`DIAGONAL_MODE_NEVER`).
func initialize_grid(width: int, height: int) -> void:
	grid_width = maxi(4, width)
	grid_height = maxi(4, height)
	_tiles.clear()
	_camera_sources.clear()
	watched_enemy_cells.clear()
	player_lit_cells.clear()
	camera_lit_cells.clear()
	faded_pillar_cells.clear()
	intent_arrows.clear()
	fog_echo_pings.clear()

	astar.region = Rect2i(0, 0, grid_width, grid_height)
	astar.cell_size = Vector2(tile_size, tile_size)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()

	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			var is_border: bool = (x == 0 or y == 0 or x == grid_width - 1 or y == grid_height - 1)
			set_tile_type(cell, TileType.WALL if is_border else TileType.FLOOR)

	queue_redraw()


## Builds a ready-to-play *Invisible, Inc.* graybox stealth room (`21x15` tiles)
## with pillars, waist-high `Low_Cover` desks, a contaminated water hazard, and a pre-mounted Wall Camera.
func build_default_sandbox_room() -> void:
	initialize_grid(DEFAULT_WIDTH, DEFAULT_HEIGHT)

	# Tall Pillars (Block movement & all sight; fade to 45% when occluding tile behind)
	var pillars: Array[Vector2i] = [
		Vector2i(5, 4), Vector2i(5, 5),
		Vector2i(5, 9), Vector2i(5, 10),
		Vector2i(10, 4), Vector2i(10, 10),
		Vector2i(15, 4), Vector2i(15, 5),
		Vector2i(15, 9), Vector2i(15, 10),
	]
	for p in pillars:
		set_tile_type(p, TileType.PILLAR)

	# Waist-High Low_Cover Props (Block sight when crouching; standing looks over them)
	var low_covers: Array[Vector2i] = [
		Vector2i(8, 7), Vector2i(9, 7),
		Vector2i(12, 6), Vector2i(12, 8),
	]
	for lc in low_covers:
		set_tile_type(lc, TileType.LOW_COVER)

	# Contaminated Water Pool
	set_tile_type(Vector2i(10, 12), TileType.CONTAMINATED_WATER)
	set_tile_type(Vector2i(11, 12), TileType.CONTAMINATED_WATER)

	# Persistent Wall Camera on the East sector North wall (lights 7-tile radius, unlocks [F] Dash-Strike)
	add_wall_camera(Vector2i(14, 1), 7.0)
	queue_redraw()


# ==============================================================================
# Tile Queries & Pathfinding (`AStarGrid2D`)
# ==============================================================================

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < grid_width and cell.y < grid_height


func set_tile_type(cell: Vector2i, type: TileType) -> void:
	if not is_in_bounds(cell):
		return
	_tiles[cell] = type
	var is_solid: bool = (type == TileType.WALL or type == TileType.PILLAR or type == TileType.LOW_COVER)
	astar.set_point_solid(cell, is_solid)


func get_tile_type(cell: Vector2i) -> TileType:
	if not is_in_bounds(cell):
		return TileType.WALL
	return _tiles.get(cell, TileType.FLOOR) as TileType


func is_walkable(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return false
	return not astar.is_point_solid(cell)


func is_cardinal_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


func grid_distance(a: Vector2i, b: Vector2i) -> float:
	return Vector2(a).distance_to(Vector2(b))


func manhattan_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func cell_to_world_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * tile_size + tile_size * 0.5, cell.y * tile_size + tile_size * 0.5)


## Returns a 4-direction cardinal path between `from_cell` and `to_cell`.
func get_grid_path(from_cell: Vector2i, to_cell: Vector2i, allow_partial: bool = true) -> Array[Vector2i]:
	if not is_in_bounds(from_cell) or not is_in_bounds(to_cell):
		return []
	return astar.get_id_path(from_cell, to_cell, allow_partial)


## Checks whether `cell` is adjacent to any cover (Wall, Pillar, or Low_Cover).
func is_adjacent_to_cover(cell: Vector2i) -> bool:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d in dirs:
		var neighbor: Vector2i = cell + d
		var t: TileType = get_tile_type(neighbor)
		if t == TileType.WALL or t == TileType.PILLAR or t == TileType.LOW_COVER:
			return true
	return false


## Checks whether `cell` is directly adjacent to `Low_Cover` (grants blue `[Hidden]` shield when crouching).
func is_adjacent_to_low_cover(cell: Vector2i) -> bool:
	var dirs: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d in dirs:
		if get_tile_type(cell + d) == TileType.LOW_COVER:
			return true
	return false


# ==============================================================================
# Vision Cones (`145°`), Raycast Line-of-Sight & Low-Cover Occlusion (Section 5.2)
# ==============================================================================

## Checks whether `target_cell` is inside a `cone_angle_deg` (`145°`) vision cone of `max_range_tiles`
## AND has an unobstructed line of sight from `origin_cell`.
## Rules:
## - `WALL` and `PILLAR` always block line of sight.
## - `LOW_COVER` blocks line of sight if `viewer_is_crouching == true` OR if `target_is_crouching == true`
##   (standing enemies on open floor spot standing and crouching units equally, EXCEPT when the crouching
##   unit is occluded behind a waist-high `LOW_COVER` prop!).
func is_cell_in_vision_cone(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	target_cell: Vector2i,
	max_range_tiles: float,
	cone_angle_deg: float = 145.0,
	viewer_is_crouching: bool = false,
	target_is_crouching: bool = false
) -> bool:
	if not is_in_bounds(origin_cell) or not is_in_bounds(target_cell):
		return false
	if origin_cell == target_cell:
		return true

	var delta: Vector2 = Vector2(target_cell - origin_cell)
	var dist: float = delta.length()
	if dist > max_range_tiles + 0.001:
		return false

	var forward: Vector2 = facing_dir.normalized()
	if forward.length_squared() > 0.001:
		var cos_half_angle: float = cos(deg_to_rad(cone_angle_deg * 0.5))
		var dot_val: float = forward.dot(delta.normalized())
		if dot_val < cos_half_angle - 0.0001:
			return false

	return has_line_of_sight(origin_cell, target_cell, viewer_is_crouching, target_is_crouching)


## Supercover / sample-step grid raycast between cell centers.
func has_line_of_sight(
	origin_cell: Vector2i,
	target_cell: Vector2i,
	viewer_is_crouching: bool = false,
	target_is_crouching: bool = false
) -> bool:
	if origin_cell == target_cell:
		return true

	var start_pos: Vector2 = Vector2(origin_cell) + Vector2(0.5, 0.5)
	var end_pos: Vector2 = Vector2(target_cell) + Vector2(0.5, 0.5)
	var total_dist: float = start_pos.distance_to(end_pos)
	var steps: int = maxi(1, int(ceilf(total_dist * 4.0)))

	for i in range(1, steps):
		var t: float = float(i) / float(steps)
		var sample_pos: Vector2 = start_pos.lerp(end_pos, t)
		var cell := Vector2i(int(floorf(sample_pos.x)), int(floorf(sample_pos.y)))
		if cell == origin_cell or cell == target_cell:
			continue
		var tile_type: TileType = get_tile_type(cell)
		if tile_type == TileType.WALL or tile_type == TileType.PILLAR:
			return false
		if tile_type == TileType.LOW_COVER and (viewer_is_crouching or target_is_crouching):
			return false

	return true


## Computes all walkable floor tiles watched by a cone from `origin_cell`.
func compute_cone_cells(
	origin_cell: Vector2i,
	facing_dir: Vector2,
	max_range_tiles: float,
	cone_angle_deg: float = 145.0,
	viewer_is_crouching: bool = false
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var r_ceil: int = int(ceilf(max_range_tiles))
	for dy in range(-r_ceil, r_ceil + 1):
		for dx in range(-r_ceil, r_ceil + 1):
			var c := origin_cell + Vector2i(dx, dy)
			if not is_in_bounds(c) or not is_walkable(c):
				continue
			if is_cell_in_vision_cone(
				origin_cell,
				facing_dir,
				c,
				max_range_tiles,
				cone_angle_deg,
				viewer_is_crouching,
				false
			):
				result.append(c)
	return result


# ==============================================================================
# Persistent Wall Cameras & Fog Echo Pings
# ==============================================================================

func add_wall_camera(cell: Vector2i, radius_tiles: float = 7.0) -> void:
	_camera_sources.append({
		"cell": cell,
		"radius": radius_tiles,
	})
	_rebuild_camera_lit_cells()


func clear_cameras() -> void:
	_camera_sources.clear()
	camera_lit_cells.clear()


func is_cell_camera_lit(cell: Vector2i) -> bool:
	return camera_lit_cells.has(cell)


func _rebuild_camera_lit_cells() -> void:
	camera_lit_cells.clear()
	for cam in _camera_sources:
		var cam_cell: Vector2i = cam["cell"]
		var radius: float = float(cam["radius"])
		var r_ceil: int = int(ceilf(radius))
		for dy in range(-r_ceil, r_ceil + 1):
			for dx in range(-r_ceil, r_ceil + 1):
				var c := cam_cell + Vector2i(dx, dy)
				if not is_in_bounds(c) or not is_walkable(c):
					continue
				if grid_distance(cam_cell, c) <= radius and has_line_of_sight(cam_cell, c, false, false):
					camera_lit_cells[c] = true


func add_fog_echo_ping(cell: Vector2i, color: Color, label: String = "~", ttl_ticks: int = 2) -> void:
	fog_echo_pings.append({
		"cell": cell,
		"color": color,
		"label": label,
		"ttl": ttl_ticks,
	})
	queue_redraw()


func decay_fog_echo_pings() -> void:
	for i in range(fog_echo_pings.size() - 1, -1, -1):
		var ttl: int = int(fog_echo_pings[i]["ttl"]) - 1
		if ttl <= 0:
			fog_echo_pings.remove_at(i)
		else:
			fog_echo_pings[i]["ttl"] = ttl


## Updates pillar 45% opacity fading (`faded_pillar_cells`):
## Any tall pillar (`TileType.PILLAR`) whose North tile (`cell + Vector2i.UP`) contains a unit
## or a Red danger border automatically fades to 45% opacity (`modulate.a = 0.45`).
func update_pillar_occlusion(occupied_cells: Array[Vector2i]) -> void:
	faded_pillar_cells.clear()
	var occupied_map: Dictionary = {}
	for oc in occupied_cells:
		occupied_map[oc] = true

	for cell_key in _tiles.keys():
		var c: Vector2i = cell_key as Vector2i
		if _tiles[c] != TileType.PILLAR:
			continue
		var behind_north: Vector2i = c + Vector2i.UP
		if occupied_map.has(behind_north) or watched_enemy_cells.has(behind_north):
			faded_pillar_cells[c] = true


# ==============================================================================
# Klei (*Invisible, Inc.*) Procedural Tactical Renderer (`_draw()`)
# ==============================================================================

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size: int = 11

	# 1. Draw Base Floor, Walls, Low_Cover, Contaminated Water, and Pillars
	for y in range(grid_height):
		for x in range(grid_width):
			var cell := Vector2i(x, y)
			var rect := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
			var t: TileType = get_tile_type(cell)

			# Base floor fill
			var is_lit_by_player: bool = player_lit_cells.has(cell)
			var is_lit_by_cam: bool = camera_lit_cells.has(cell)
			var floor_color := Color("#161822")
			if is_lit_by_player:
				floor_color = Color("#23293A")
			elif is_lit_by_cam:
				floor_color = Color("#1F2833")

			draw_rect(rect, floor_color, true)
			draw_rect(rect, Color(1.0, 1.0, 1.0, 0.06), false, 1.0)

			match t:
				TileType.WALL:
					# Cutaway South-wall thin profile vs standard wall block
					draw_rect(rect, Color("#0D0E14"), true)
					draw_rect(rect.grow(-1.0), Color("#353849"), false, 1.0)
				TileType.PILLAR:
					var alpha: float = 0.45 if faded_pillar_cells.has(cell) else 1.0
					var pillar_col := Color(0.28, 0.31, 0.42, alpha)
					var cap_col := Color(0.42, 0.46, 0.60, alpha)
					draw_rect(rect.grow(-2.0), pillar_col, true)
					draw_rect(Rect2(rect.position.x + 2, rect.position.y - 6, tile_size - 4, 10), cap_col, true)
					draw_rect(rect.grow(-2.0), Color(0.7, 0.75, 0.9, alpha * 0.6), false, 1.0)
				TileType.LOW_COVER:
					var lc_rect := Rect2(rect.position.x + 3, rect.position.y + 8, tile_size - 6, tile_size - 11)
					draw_rect(lc_rect, Color("#3D5A80"), true)
					draw_rect(lc_rect, Color("#98C1D9"), false, 1.0)
				TileType.CONTAMINATED_WATER:
					draw_rect(rect.grow(-2.0), Color(0.83, 0.0, 0.97, 0.28), true)
					draw_rect(rect.grow(-2.0), Color("#D500F9"), false, 1.0)

			# Camera coverage subtle corner ticks
			if is_lit_by_cam and is_walkable(cell):
				draw_rect(rect.grow(-3.0), Color(0.0, 0.90, 1.0, 0.14), false, 1.0)

			# Layer 2 Discrete Grid Precision: Crisp 1px Red inner border on every enemy-watched tile
			if watched_enemy_cells.has(cell):
				var red_rect := rect.grow(-2.0)
				draw_rect(red_rect, Color(1.0, 0.15, 0.22, 0.18), true)
				draw_rect(red_rect, Color("#FF2A3C"), false, 1.5)

	# 2. Draw Heroine Cyan Mana Scent Ring (`aura_scent_radius`)
	var gs: Node = get_tree().root.get_node_or_null("GameState") if is_inside_tree() else null
	if gs != null and float(gs.get("aura_scent_radius")) > 0.05:
		var scent_px: float = float(gs.get("aura_scent_radius")) * float(tile_size)
		var heroine_center: Vector2 = cell_to_world_center(heroine_cell) + heroine_subtile_offset
		draw_arc(heroine_center, scent_px, 0.0, TAU, 48, Color(0.0, 0.90, 1.0, 0.35), 1.5)

	# 3. Draw 3-Tick Dotted Patrol Intention Arrows on Floor
	for arrow in intent_arrows:
		var path: Array = arrow["path"]
		var col: Color = arrow["color"]
		for i in range(path.size() - 1):
			var p0: Vector2 = cell_to_world_center(path[i] as Vector2i)
			var p1: Vector2 = cell_to_world_center(path[i + 1] as Vector2i)
			draw_dashed_line(p0, p1, col, 2.0, 4.0)
			if i == path.size() - 2:
				var dir: Vector2 = (p1 - p0).normalized()
				var perp: Vector2 = Vector2(-dir.y, dir.x)
				draw_line(p1, p1 - dir * 7.0 + perp * 4.0, col, 2.0)
				draw_line(p1, p1 - dir * 7.0 - perp * 4.0, col, 2.0)

	# 4. Draw Wall Camera Mounts
	for cam in _camera_sources:
		var cam_pos: Vector2 = cell_to_world_center(cam["cell"] as Vector2i)
		draw_circle(cam_pos, 5.0, Color("#00E5FF"))
		draw_circle(cam_pos, 8.0, Color(0.0, 0.9, 1.0, 0.25))

	# 5. Draw Fog Echo Pings (`~` purple scent ping / amber diamond rival ping)
	for ping in fog_echo_pings:
		var p_center: Vector2 = cell_to_world_center(ping["cell"] as Vector2i)
		var p_col: Color = ping["color"]
		draw_arc(p_center, 11.0, 0.0, TAU, 24, p_col, 2.0)
		if font != null:
			draw_string(font, p_center + Vector2(-4, 4), String(ping["label"]), HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, p_col)

	# 6. Draw Dash Target Reticle (`[F]`) if valid
	if is_in_bounds(dash_target_cell):
		var d_rect := Rect2(dash_target_cell.x * tile_size + 2, dash_target_cell.y * tile_size + 2, tile_size - 4, tile_size - 4)
		draw_rect(d_rect, Color("#00E5FF"), false, 2.0)
		if font != null:
			draw_string(font, d_rect.position + Vector2(3, 12), "[F]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#00E5FF"))

