class_name WallRenderer
extends RefCounted
## Modular Neighbor-Aware Wall Piece Selector & Composite `.tscn` Renderer (`res://scenes/combat/walls/*.tscn`).
##
## Every wall configuration—horizontal segments, 1-tile-wide pillars, 1-thick South/North wall ends,
## L-corners, T-junctions, vertical wall slices, and outer perimeter strips—is authored as an
## inspectable, editable `.tscn` prop scene (`WallPiece` root with `Sprite2D` and `ColorRect` children)
## inside `res://scenes/combat/walls/`.
##
## At runtime:
## 1. `classify_wall_cell(grid, cell)` inspects cardinal/diagonal neighbors (or any explicit `WallPiece`
##    placed under `Props` at `cell`) and selects the matching `.tscn` scene (`piece_id` + `scene_path`).
## 2. `draw_wall_cell()` and `draw_floor_shadow_and_perimeter_wall()` render the child `ColorRect` and
##    `Sprite2D` layers extracted from that `.tscn` scene, automatically splitting the bottom `5px`
##    wooden baseboard (`baseboard_height_px`) at `alpha = 1.0` while encoding `anchor_row` in `COLOR.a`
##    for the upper wall body, top borders, and roof fill.

enum WallSegmentKind {
	HORIZONTAL_MIDDLE = 0,
	HORIZONTAL_LEFT_END = 1,
	HORIZONTAL_RIGHT_END = 2,
	SINGLE_WIDE_FACING_SCREEN = 3,
	VERTICAL_TOP = 4,
	PERIMETER_SIDE = 5,
	PERIMETER_SOUTH = 6,
}

const WallPieceScript = preload("res://scenes/combat/walls/WallPiece.gd")
const TEX_WALLS: Texture2D = preload("res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Walls_32x32.png")
const TILE_TYPE_WALL: int = 1

const TILE_PX: float = 32.0
const HALF_TILE_PX: float = 16.0
const WALL_FACE_HEIGHT_PX: float = 64.0
const BASEBOARD_HEIGHT_PX: float = 5.0
const UPPER_FACE_HEIGHT_PX: float = WALL_FACE_HEIGHT_PX - BASEBOARD_HEIGHT_PX
const BORDER_THICKNESS_PX: float = 6.0

const CUTAWAY_ROW_ALPHA_BASE: float = 190.0
const MAX_SHADER_FADE_LOBES: int = 24

# ==============================================================================
# Visual Wall Piece `.tscn` Scene Catalog (`res://scenes/combat/walls/*.tscn`)
# ==============================================================================

const WALL_SCENE_DIR: String = "res://scenes/combat/walls/"

const WALL_PIECE_SCENES: Dictionary = {
	&"pillar_1x1": WALL_SCENE_DIR + "WallPillar1x1.tscn",
	&"south_end_1x1": WALL_SCENE_DIR + "WallSouthEnd1x1.tscn",
	&"north_end_1x1": WALL_SCENE_DIR + "WallNorthEnd1x1.tscn",
	&"horiz_middle": WALL_SCENE_DIR + "WallHorizMiddle.tscn",
	&"horiz_left_end": WALL_SCENE_DIR + "WallHorizLeftEnd.tscn",
	&"horiz_right_end": WALL_SCENE_DIR + "WallHorizRightEnd.tscn",
	&"corner_bl": WALL_SCENE_DIR + "WallCornerBL.tscn",
	&"corner_br": WALL_SCENE_DIR + "WallCornerBR.tscn",
	&"t_junction_south": WALL_SCENE_DIR + "WallTJunctionSouth.tscn",
	&"block_south_left": WALL_SCENE_DIR + "WallBlockSouthLeft.tscn",
	&"block_south_right": WALL_SCENE_DIR + "WallBlockSouthRight.tscn",
	&"block_south_middle": WALL_SCENE_DIR + "WallBlockSouthMiddle.tscn",
	&"vert_middle": WALL_SCENE_DIR + "WallVertMiddle.tscn",
	&"corner_tl": WALL_SCENE_DIR + "WallCornerTL.tscn",
	&"corner_tr": WALL_SCENE_DIR + "WallCornerTR.tscn",
	&"t_junction_north": WALL_SCENE_DIR + "WallTJunctionNorth.tscn",
	&"vert_left_edge": WALL_SCENE_DIR + "WallVertLeftEdge.tscn",
	&"vert_right_edge": WALL_SCENE_DIR + "WallVertRightEdge.tscn",
	&"t_junction_east": WALL_SCENE_DIR + "WallTJunctionEast.tscn",
	&"t_junction_west": WALL_SCENE_DIR + "WallTJunctionWest.tscn",
	&"vert_interior_fill": WALL_SCENE_DIR + "WallVertInteriorFill.tscn",
	&"perimeter_north": WALL_SCENE_DIR + "WallPerimeterNorth.tscn",
	&"perimeter_south": WALL_SCENE_DIR + "WallPerimeterSouth.tscn",
	&"perimeter_corner_tl": WALL_SCENE_DIR + "WallPerimeterCornerTL.tscn",
	&"perimeter_corner_tr": WALL_SCENE_DIR + "WallPerimeterCornerTR.tscn",
	&"perimeter_corner_bl": WALL_SCENE_DIR + "WallPerimeterCornerBL.tscn",
	&"perimeter_corner_br": WALL_SCENE_DIR + "WallPerimeterCornerBR.tscn",
}

# ==============================================================================
# Atlas Source Regions in `Office_Walls_32x32.png` (Reference Constants)
# ==============================================================================

const SRC_WALL_MID_FULL := Rect2(6.0 * TILE_PX, 7.0 * TILE_PX, TILE_PX, WALL_FACE_HEIGHT_PX) ## `(6, 7)`
const SRC_WALL_MID_LEFT_HALF := Rect2(6.0 * TILE_PX, 7.0 * TILE_PX, HALF_TILE_PX, WALL_FACE_HEIGHT_PX) ## Left half of `(6, 7)`
const SRC_WALL_MID_RIGHT_HALF := Rect2(6.0 * TILE_PX + HALF_TILE_PX, 7.0 * TILE_PX, HALF_TILE_PX, WALL_FACE_HEIGHT_PX) ## Right half of `(6, 7)`
const SRC_WALL_LEFT_EDGE_HALF := Rect2(12.0 * TILE_PX, 7.0 * TILE_PX, HALF_TILE_PX, WALL_FACE_HEIGHT_PX) ## Left half of `(12, 7)`
const SRC_WALL_RIGHT_EDGE_HALF := Rect2(11.0 * TILE_PX + HALF_TILE_PX, 7.0 * TILE_PX, HALF_TILE_PX, WALL_FACE_HEIGHT_PX) ## Right half of `(11, 7)`

const SRC_TOP_HORIZ_FULL := Rect2(2.0 * TILE_PX, 0.0 * TILE_PX, TILE_PX, TILE_PX) ## `(2, 0)` horizontal top border
const SRC_TOP_HORIZ_LEFT_HALF := Rect2(2.0 * TILE_PX, 0.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Left half of `(2, 0)`
const SRC_TOP_HORIZ_RIGHT_HALF := Rect2(2.0 * TILE_PX + HALF_TILE_PX, 0.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Right half of `(2, 0)`
const SRC_TOP_CAP_LEFT_HALF := Rect2(4.0 * TILE_PX, 2.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Left half of `(4, 2)`
const SRC_TOP_CAP_RIGHT_HALF := Rect2(5.0 * TILE_PX + HALF_TILE_PX, 2.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Right half of `(5, 2)`
const SRC_VERT_LEFT_HALF := Rect2(3.0 * TILE_PX, 1.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Left half of `(3, 1)`
const SRC_VERT_RIGHT_HALF := Rect2(1.0 * TILE_PX + HALF_TILE_PX, 1.0 * TILE_PX, HALF_TILE_PX, TILE_PX) ## Right half of `(1, 1)`

## Cached extracted `.tscn` wall piece definitions: `String (scene_path) -> Dictionary`
static var _scene_definition_cache: Dictionary = {}


## Clears the cached `.tscn` wall piece definitions so edited scenes reload from disk.
static func clear_wall_piece_cache() -> void:
	_scene_definition_cache.clear()


## Loads and caches the extracted layer definition for a `WallPiece` `.tscn` scene path.
static func get_wall_piece_definition(scene_path: String) -> Dictionary:
	if scene_path.is_empty():
		return {}
	if _scene_definition_cache.has(scene_path):
		return _scene_definition_cache[scene_path] as Dictionary

	var packed := load(scene_path) as PackedScene
	if packed == null:
		return {}
	var inst: Node = packed.instantiate()
	var def: Dictionary = extract_definition_from_node(inst, scene_path)
	inst.free()
	_scene_definition_cache[scene_path] = def
	return def


## Extracts a cached draw definition from a `WallPiece` (or `Node2D`) instance.
static func extract_definition_from_node(node: Node, scene_path: String = "") -> Dictionary:
	if node == null:
		return {}
	var p_id: StringName = &""
	var base_h: float = BASEBOARD_HEIGHT_PX
	var drop_shadow: bool = true
	var layers: Array[Dictionary] = []

	if node is WallPieceScript:
		var wp: Node = node
		p_id = wp.get("piece_id") as StringName
		base_h = float(wp.get("baseboard_height_px"))
		drop_shadow = bool(wp.get("has_floor_drop_shadow"))
		layers = wp.call("extract_draw_layers") as Array[Dictionary]

	return {
		"piece_id": p_id,
		"scene_path": scene_path if not scene_path.is_empty() else node.scene_file_path,
		"baseboard_height_px": base_h,
		"has_floor_drop_shadow": drop_shadow,
		"layers": layers,
	}


# ==============================================================================
# Neighbor Queries & Auto-Tile Classification
# ==============================================================================

## True when `cell` is inside the grid bounds and has `TileType.WALL`.
static func has_wall(grid: Node2D, cell: Vector2i) -> bool:
	return grid != null and bool(grid.call("is_in_bounds", cell)) and int(grid.call("get_tile_type", cell)) == TILE_TYPE_WALL


## True when `cell` is a `TileType.WALL` that renders as a Y-sorted 2-tile-high + top-border wall structure
## (all outer perimeter walls and all interior horizontal/vertical walls).
static func is_2tile_wall_cell(grid: Node2D, cell: Vector2i) -> bool:
	return has_wall(grid, cell)


## Finds the Southmost 2-tile-high wall row in the contiguous vertical column below `cell`.
static func get_southmost_wall_row(grid: Node2D, cell: Vector2i) -> int:
	var y: int = cell.y
	while is_2tile_wall_cell(grid, Vector2i(cell.x, y + 1)):
		y += 1
	return y


## Encodes the logical wall anchor row `wy` (`0..63`) into `COLOR.a` (`[0.745, 0.992]`) for `wall_cutaway.gdshader`.
static func encode_wall_row_alpha(anchor_row: int) -> float:
	var clamped_row: int = clampi(anchor_row, 0, 63)
	return (CUTAWAY_ROW_ALPHA_BASE + float(clamped_row)) / 255.0


## Classifies a `TileType.WALL` cell into its `WallSegmentKind`, specific `piece_id`, `.tscn` `scene_path`,
## and neighbor flags. Respects explicit `WallPiece` prop overrides registered on `grid`.
static func classify_wall_cell(grid: Node2D, cell: Vector2i) -> Dictionary:
	var gw: int = int(grid.get("grid_width")) if grid != null else 0
	var gh: int = int(grid.get("grid_height")) if grid != null else 0
	var override_def: Dictionary = _get_cell_override_definition(grid, cell)

	var has_north: bool = has_wall(grid, cell + Vector2i.UP)
	var has_south: bool = has_wall(grid, cell + Vector2i.DOWN)
	var has_left: bool = has_wall(grid, cell + Vector2i.LEFT)
	var has_right: bool = has_wall(grid, cell + Vector2i.RIGHT)
	var north_cell := cell + Vector2i.UP
	var north_has_left: bool = has_wall(grid, north_cell + Vector2i.LEFT)
	var north_has_right: bool = has_wall(grid, north_cell + Vector2i.RIGHT)
	var south_cell := cell + Vector2i.DOWN
	var south_has_left: bool = has_wall(grid, south_cell + Vector2i.LEFT)
	var south_has_right: bool = has_wall(grid, south_cell + Vector2i.RIGHT)

	var kind: WallSegmentKind = WallSegmentKind.HORIZONTAL_MIDDLE
	var piece_id: StringName = &"horiz_middle"
	var anchor_row: int = cell.y

	if cell.y >= gh - 1:
		kind = WallSegmentKind.PERIMETER_SOUTH
		anchor_row = cell.y
		if cell.x <= 0 and has_north and has_right:
			piece_id = &"perimeter_corner_bl"
		elif cell.x >= gw - 1 and has_north and has_left:
			piece_id = &"perimeter_corner_br"
		elif has_north and not north_has_left and not north_has_right:
			piece_id = &"t_junction_south"
		elif has_north and (north_has_left or north_has_right):
			piece_id = &"block_south_middle"
		else:
			piece_id = &"perimeter_south"
	elif cell.y == 0 and not has_north and cell.x <= 0 and has_south and has_right:
		kind = WallSegmentKind.VERTICAL_TOP
		anchor_row = 0
		piece_id = &"perimeter_corner_tl"
	elif cell.y == 0 and not has_north and cell.x >= gw - 1 and has_south and has_left:
		kind = WallSegmentKind.VERTICAL_TOP
		anchor_row = 0
		piece_id = &"perimeter_corner_tr"
	elif cell.x <= 0 and has_north and has_south:
		kind = WallSegmentKind.PERIMETER_SIDE
		anchor_row = 0
		if not has_right or (north_has_right and south_has_right):
			piece_id = &"vert_right_edge"
		else:
			piece_id = &"t_junction_east"
	elif cell.x >= gw - 1 and has_north and has_south:
		kind = WallSegmentKind.PERIMETER_SIDE
		anchor_row = 0
		if not has_left or (north_has_left and south_has_left):
			piece_id = &"vert_left_edge"
		else:
			piece_id = &"t_junction_west"
	elif has_south:
		kind = WallSegmentKind.VERTICAL_TOP
		anchor_row = mini(cell.y + 2, get_southmost_wall_row(grid, cell))
		if not has_north and cell.y > 0:
			if not has_left and not has_right:
				piece_id = &"north_end_1x1"
			elif not has_left and has_right:
				piece_id = &"corner_tl"
			elif has_left and not has_right:
				piece_id = &"corner_tr"
			else:
				piece_id = &"t_junction_north"
		else:
			if not has_left and not has_right:
				piece_id = &"vert_middle"
			elif not has_left and has_right:
				piece_id = &"vert_left_edge" if (north_has_right and south_has_right) else &"t_junction_east"
			elif has_left and not has_right:
				piece_id = &"vert_right_edge" if (north_has_left and south_has_left) else &"t_junction_west"
			else:
				piece_id = &"vert_interior_fill"
	elif not has_left and not has_right:
		kind = WallSegmentKind.SINGLE_WIDE_FACING_SCREEN
		piece_id = &"south_end_1x1" if has_north else &"pillar_1x1"
	elif not has_left and has_right:
		kind = WallSegmentKind.HORIZONTAL_LEFT_END
		if not has_north:
			piece_id = &"horiz_left_end"
		elif north_has_right:
			piece_id = &"block_south_left"
		else:
			piece_id = &"corner_bl"
	elif has_left and not has_right:
		kind = WallSegmentKind.HORIZONTAL_RIGHT_END
		if not has_north:
			piece_id = &"horiz_right_end"
		elif north_has_left:
			piece_id = &"block_south_right"
		else:
			piece_id = &"corner_br"
	else:
		kind = WallSegmentKind.HORIZONTAL_MIDDLE
		if cell.y == 0 and not has_north:
			piece_id = &"perimeter_north"
		elif not has_north:
			piece_id = &"horiz_middle"
		elif not north_has_left and not north_has_right:
			piece_id = &"t_junction_south"
		else:
			piece_id = &"block_south_middle"

	var scene_path: String = String(WALL_PIECE_SCENES.get(piece_id, ""))
	if not override_def.is_empty():
		if StringName(override_def.get("piece_id", &"")) != &"":
			piece_id = override_def["piece_id"] as StringName
		if not String(override_def.get("scene_path", "")).is_empty():
			scene_path = String(override_def["scene_path"])

	return {
		"kind": kind,
		"piece_id": piece_id,
		"scene_path": scene_path,
		"has_north": has_north,
		"has_south": has_south,
		"has_left": has_left,
		"has_right": has_right,
		"north_has_left": north_has_left,
		"north_has_right": north_has_right,
		"anchor_row": anchor_row,
	}


static func _get_cell_override_definition(grid: Node2D, cell: Vector2i) -> Dictionary:
	if grid == null:
		return {}
	var overrides: Variant = grid.get("_wall_piece_overrides")
	if overrides is Dictionary and (overrides as Dictionary).has(cell):
		return (overrides as Dictionary)[cell] as Dictionary
	return {}


# ==============================================================================
# Shader Uniform Synchronization
# ==============================================================================

## Synchronizes world-space fade lobes from `grid.wall_fade_lobes` into `wall_cutaway.gdshader`.
static func sync_cutaway_shader_uniforms(
	material: ShaderMaterial,
	grid: Node2D,
	g_pos: Vector2,
	g_scale: Vector2
) -> void:
	if material == null or grid == null:
		return
	var raw_lobes: Array = grid.get("wall_fade_lobes")
	var t_size: int = int(grid.get("tile_size"))
	var packed_lobes: Array[Vector4] = []
	var packed_bottom_y: Array[float] = []
	var max_lobes: int = mini(raw_lobes.size(), MAX_SHADER_FADE_LOBES)
	for i in range(max_lobes):
		var lobe: Dictionary = raw_lobes[i]
		var center_canvas: Vector2 = g_pos + (lobe["center_px"] as Vector2) * g_scale
		var r_in: float = float(lobe["r_inner_px"]) * g_scale.x
		var r_out: float = float(lobe["r_outer_px"]) * g_scale.x
		var max_row: int = int(lobe["max_wall_row"])
		var src_bottom_y: float = g_pos.y + float((max_row + 1) * t_size) * g_scale.y
		packed_lobes.append(Vector4(center_canvas.x, center_canvas.y, r_in, r_out))
		packed_bottom_y.append(src_bottom_y)
	while packed_lobes.size() < MAX_SHADER_FADE_LOBES:
		packed_lobes.append(Vector4.ZERO)
		packed_bottom_y.append(999999.0)
	material.set_shader_parameter("fade_lobe_count", max_lobes)
	material.set_shader_parameter("fade_lobes", packed_lobes)
	material.set_shader_parameter("fade_lobe_source_bottom_y", packed_bottom_y)
	material.set_shader_parameter("grid_offset_y", g_pos.y)
	material.set_shader_parameter("tile_px", float(t_size))
	material.set_shader_parameter("wall_scale_y", g_scale.y)


# ==============================================================================
# Rendering: Composite `.tscn` Wall Pieces (`WallPiece` Layers)
# ==============================================================================

## Draws the Y-sorted 2-tile-high wall face (`wy - 1 .. wy`) and/or top border + black roof slice (`wy - 2`)
## for `cell` onto `canvas` (`StealthSandboxController`) using its resolved `WallPiece` `.tscn` definition.
static func draw_wall_cell(
	canvas: CanvasItem,
	grid: Node2D,
	cell: Vector2i,
	g_pos: Vector2,
	g_scale: Vector2
) -> void:
	if canvas == null or grid == null:
		return

	var info: Dictionary = classify_wall_cell(grid, cell)
	var anchor_row: int = int(info["anchor_row"])
	var def: Dictionary = _resolve_cell_definition(grid, cell, info)
	if def.is_empty():
		return

	var rgb: Color = _compute_wall_lighting_rgb(grid, cell)
	var piece_id: StringName = info.get("piece_id", &"") as StringName
	var is_solid_outer_perimeter: bool = (
		int(info["kind"]) == WallSegmentKind.PERIMETER_SIDE
		or piece_id == &"perimeter_corner_tl"
		or piece_id == &"perimeter_corner_tr"
	)
	var fade_alpha: float = 1.0 if is_solid_outer_perimeter else encode_wall_row_alpha(anchor_row)
	var fade_tint := Color(rgb.r, rgb.g, rgb.b, fade_alpha)
	var solid_tint := Color(rgb.r, rgb.g, rgb.b, 1.0)

	var t_size: float = float(grid.get("tile_size"))
	var cell_px := Vector2(t_size, t_size) * g_scale
	var anchor_top_left: Vector2 = g_pos + Vector2(float(cell.x), float(cell.y)) * cell_px
	var base_h: float = float(def.get("baseboard_height_px", BASEBOARD_HEIGHT_PX))

	_draw_wall_piece_layers(
		canvas,
		def.get("layers", []) as Array,
		anchor_top_left,
		g_scale,
		fade_tint,
		solid_tint,
		fade_alpha,
		base_h
	)


## Draws floor-plane drop shadows and outer West/East perimeter wall pieces onto `grid` (`TacticalGrid`).
static func draw_floor_shadow_and_perimeter_wall(grid: Node2D, cell: Vector2i, rect: Rect2) -> void:
	if grid == null:
		return
	var info: Dictionary = classify_wall_cell(grid, cell)
	var def: Dictionary = _resolve_cell_definition(grid, cell, info)
	var t_size: float = float(grid.get("tile_size"))

	var casts_shadow: bool = bool(def.get("has_floor_drop_shadow", true))
	if casts_shadow and bool(grid.call("is_walkable", cell + Vector2i.DOWN)):
		var shadow_rect := Rect2(rect.position.x, rect.position.y + t_size, t_size, 8.0)
		grid.draw_rect(shadow_rect, Color(0.0, 0.0, 0.0, 0.45), true)

	if is_2tile_wall_cell(grid, cell):
		return

	var faded_pillars: Dictionary = grid.get("faded_pillar_cells")
	var wall_alpha: float = 0.45 if faded_pillars.has(cell) else 1.0
	var side_tint := Color(0.56, 0.60, 0.72, wall_alpha)
	_draw_wall_piece_layers(
		grid,
		def.get("layers", []) as Array,
		rect.position,
		Vector2.ONE,
		side_tint,
		side_tint,
		wall_alpha,
		0.0
	)


static func _resolve_cell_definition(grid: Node2D, cell: Vector2i, info: Dictionary) -> Dictionary:
	var override_def: Dictionary = _get_cell_override_definition(grid, cell)
	if not override_def.is_empty() and override_def.has("layers") and not (override_def["layers"] as Array).is_empty():
		return override_def
	var scene_path: String = String(info.get("scene_path", ""))
	return get_wall_piece_definition(scene_path)


static func _draw_wall_piece_layers(
	canvas: CanvasItem,
	layers: Array,
	anchor_top_left: Vector2,
	g_scale: Vector2,
	fade_tint: Color,
	solid_tint: Color,
	rect_alpha: float,
	baseboard_height_px: float
) -> void:
	var split_y: float = TILE_PX - baseboard_height_px
	for raw_layer in layers:
		var layer: Dictionary = raw_layer as Dictionary
		var l_type: String = String(layer.get("type", ""))
		if l_type == "rect":
			var local_r: Rect2 = layer["dst_rect"] as Rect2
			var base_col: Color = layer["color"] as Color
			var dst_r := Rect2(anchor_top_left + local_r.position * g_scale, local_r.size * g_scale)
			canvas.draw_rect(dst_r, Color(base_col.r, base_col.g, base_col.b, base_col.a * rect_alpha), true)
		elif l_type == "sprite":
			var tex: Texture2D = layer["texture"] as Texture2D
			if tex == null:
				continue
			var src_r: Rect2 = layer["src_rect"] as Rect2
			var local_dst: Rect2 = layer["dst_rect"] as Rect2
			var mod: Color = layer.get("modulate", Color.WHITE) as Color
			var f_tint := Color(fade_tint.r * mod.r, fade_tint.g * mod.g, fade_tint.b * mod.b, fade_tint.a * mod.a)
			var s_tint := Color(solid_tint.r * mod.r, solid_tint.g * mod.g, solid_tint.b * mod.b, solid_tint.a * mod.a)

			var y0: float = local_dst.position.y
			var y1: float = local_dst.end.y
			if baseboard_height_px > 0.0 and y0 < split_y and y1 > split_y and local_dst.size.y > 0.001:
				var upper_local_h: float = split_y - y0
				var base_local_h: float = y1 - split_y
				var ratio: float = upper_local_h / local_dst.size.y
				var upper_src_h: float = src_r.size.y * ratio
				var base_src_h: float = src_r.size.y - upper_src_h

				var upper_dst := Rect2(
					anchor_top_left + local_dst.position * g_scale,
					Vector2(local_dst.size.x, upper_local_h) * g_scale
				)
				var upper_src := Rect2(src_r.position, Vector2(src_r.size.x, upper_src_h))
				canvas.draw_texture_rect_region(tex, upper_dst, upper_src, f_tint)

				var base_dst := Rect2(
					anchor_top_left + Vector2(local_dst.position.x, split_y) * g_scale,
					Vector2(local_dst.size.x, base_local_h) * g_scale
				)
				var base_src := Rect2(src_r.position + Vector2(0.0, upper_src_h), Vector2(src_r.size.x, base_src_h))
				canvas.draw_texture_rect_region(tex, base_dst, base_src, s_tint)
			else:
				var use_tint: Color = s_tint if (baseboard_height_px > 0.0 and y0 >= split_y) else f_tint
				var full_dst := Rect2(anchor_top_left + local_dst.position * g_scale, local_dst.size * g_scale)
				canvas.draw_texture_rect_region(tex, full_dst, src_r, use_tint)


static func _compute_wall_lighting_rgb(grid: Node2D, cell: Vector2i) -> Color:
	var p_lit: Dictionary = grid.get("player_lit_cells")
	var h_lit: Dictionary = grid.get("heroine_lit_cells")
	var c_lit: Dictionary = grid.get("camera_lit_cells")
	var check_cells: Array[Vector2i] = [
		cell + Vector2i.DOWN,
		cell + Vector2i.LEFT,
		cell + Vector2i.RIGHT,
		cell + Vector2i.UP,
	]
	for adj in check_cells:
		if p_lit.has(adj) or h_lit.has(adj) or c_lit.has(adj):
			return Color(0.72, 0.76, 0.88, 1.0)
	return Color(0.50, 0.54, 0.66, 1.0)
