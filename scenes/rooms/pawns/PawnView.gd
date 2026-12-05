class_name PawnView
extends Node2D
## One unit on the room floor. It follows its `Unit`: a step is a short slide (`show_move`), anything else snaps
## (`sync`). Whether it is drawn, and what around it the player knows, come from the `TacticalReadout` it is
## synced with; how it looks comes from its unit. The graybox figures are drawn in code by the subclasses; final art replaces `_draw_figure` with
## sprites inside this node and nothing else changes.
##
## The node's origin is its sort line, `SORT_BIAS_PX` south of the feet for a standing unit, so a pawn standing
## just north of a wall## or a cabinet is drawn behind it.

const SORT_BIAS_PX: float = 7.0
const STEP_SEC: float = 0.12
const HIT_FLASH_SEC: float = 0.25
const START_SEC: float = 0.20
## The figures are drawn in screen pixels at the room's 2x zoom.
const DRAW_SCALE: float = 0.5

var unit: Unit
var sim: CombatSim
## What the player knows, as of the last `sync`.
var readout: TacticalReadout = null

var _shown_cell: Vector2i = Grid.NO_CELL
var _shown_bias: float = SORT_BIAS_PX
var _shown_offset := Vector2.ZERO
var _tween: Tween = null


func _init(p_unit: Unit, p_sim: CombatSim) -> void:
	unit = p_unit
	sim = p_sim
	set_notify_local_transform(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		RoomView.light_upright(self, position.y - _shown_bias, 0.0)


## Brings the pawn up to date with its unit: where it stands (snapping if it is somewhere else), how it leans,
## whether the player sees it, and what it looks like.
func sync(p_readout: TacticalReadout) -> void:
	readout = p_readout
	visible = readout.is_shown(unit)
	var offset: Vector2 = _pose_offset()
	if unit.cell != _shown_cell:
		_place(unit.cell, offset, false)
	elif offset != _shown_offset or _sort_bias() != _shown_bias:
		_place(unit.cell, offset, true)
	queue_redraw()


## The unit moved: slide there for a step, jump for anything else (a dash, a shove).
func show_move(to_cell: Vector2i, is_step: bool) -> void:
	_place(to_cell, _pose_offset(), is_step)


## It was hit: a bright flash that fades.
func show_hit() -> void:
	if _can_animate():
		modulate = Color(2.2, 2.2, 2.2)
		create_tween().tween_property(self, "modulate", Color.WHITE, HIT_FLASH_SEC)


## It noticed something: it starts, growing for a moment.
func show_start() -> void:
	if _can_animate():
		scale = Vector2(1.3, 1.3)
		create_tween().tween_property(self, "scale", Vector2.ONE, START_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _can_animate() -> bool:
	return is_inside_tree() and visible


## The middle of all its tiles (`Unit.get_cells`), in tiles from its anchor cell's corner: (0.5, 0.5) for one tile.
func _footprint_centre() -> Vector2:
	var sum := Vector2.ZERO
	var cells: Array[Vector2i] = unit.get_cells()
	for unit_cell in cells:
		sum += Vector2(unit_cell - unit.cell)
	return sum / float(cells.size()) + Vector2(0.5, 0.5)


## Where its sort line sits below its feet: a unit lying on the floor (knocked out, down, collapsed) sorts at its
## feet, so anyone standing on or beside its tile is drawn over it.
func _sort_bias() -> float:
	return SORT_BIAS_PX if unit.is_standing() else 0.0


## Room px this pawn leans away from the centre of its cell (a grab, an embrace).
func _pose_offset() -> Vector2:
	return Vector2.ZERO


## Draws the figure with its feet at the origin, in screen pixels.
func _draw_figure(_font: Font) -> void:
	pass


func _draw() -> void:
	if readout == null:
		return
	draw_set_transform(Vector2(0.0, -_shown_bias), 0.0, Vector2(DRAW_SCALE, DRAW_SCALE))
	_draw_figure(ThemeDB.fallback_font)


func _place(cell: Vector2i, offset: Vector2, animated: bool) -> void:
	_shown_cell = cell
	_shown_offset = offset
	_shown_bias = _sort_bias()
	var target: Vector2 = (Vector2(cell) + _footprint_centre()) * float(Grid.TILE_PX) + offset + Vector2(0.0, _shown_bias)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if animated and _can_animate():
		_tween = create_tween()
		_tween.tween_property(self, "position", target, STEP_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		position = target


func _draw_ellipse(center: Vector2, radii: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(20):
		var angle: float = TAU * float(i) / 20.0
		points.append(center + Vector2(cos(angle) * radii.x, sin(angle) * radii.y))
	draw_colored_polygon(points, color)


func _draw_tag(text: String, at: Vector2, size: Vector2, font: Font, font_size: int, background: Color, color: Color) -> void:
	draw_rect(Rect2(at + Vector2(-4, -size.y + 4), size), background, true)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
