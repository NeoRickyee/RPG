class_name RoomOverlay
extends Node2D
## What is drawn on the floor on top of the room art: enemy vision fans and watched tiles, her scent ring, fire,
## traps, intent paths and the dash reticle. It draws the `TacticalReadout` it is shown and decides nothing.
## Drawn in room pixels, unlit, under the walls, props and pawns. It redraws only when shown a new readout: the
## scent ripples and the fire flicker run in shaders, the Peak bloom and the pickup flare in tweens.

## Seconds a scent ripple takes to cross the ring, and how many are on it at once.
const SCENT_RIPPLE_SEC: float = 2.4
const SCENT_RIPPLES: int = 3
## How long the inward ripple stays strong after an enemy picks up her scent.
const SCENT_PICKUP_FLASH_SEC: float = 1.2
const BLOOM_SEC: float = 0.6
const TILE: float = Grid.TILE_PX
const RIPPLES_SHADER: Shader = preload("res://shaders/scent_ripples.gdshader")
const FIRE_SHADER: Shader = preload("res://shaders/fire_flicker.gdshader")


## The ring of a Peak, spreading from her to its bloom radius and fading (`t` from 0 to 1).
class BloomRing:
	extends Node2D

	var radius_px: float
	var t: float = 0.0:
		set(value):
			t = value
			queue_redraw()

	func _draw() -> void:
		draw_arc(Vector2.ZERO, radius_px * ease(t, 0.4), 0.0, TAU, 48, Color(Palette.HELD, 1.0 - t), 3.0)


## What the player knows, as of the last `show_readout`.
var readout: TacticalReadout = null
## How strong the inward scent ripples are after a pickup, from 1 down to 0 (`show_scent_pickup`).
var pickup_flash: float = 0.0:
	set(value):
		pickup_flash = value
		_ripples_material.set_shader_parameter("flash", value)

## Layers drawn over this node's own drawing (fans, watched tiles, the scent ring), in this order.
var _ripples := Node2D.new()
var _fire := Node2D.new()
var _marks := Node2D.new()
var _ripples_material := ShaderMaterial.new()
var _flash_tween: Tween = null


func _init() -> void:
	_ripples_material.shader = RIPPLES_SHADER
	_ripples_material.set_shader_parameter("period_sec", SCENT_RIPPLE_SEC)
	_ripples_material.set_shader_parameter("ripples", SCENT_RIPPLES)
	_ripples.material = _ripples_material
	_ripples.draw.connect(_draw_ripples)
	var fire_material := ShaderMaterial.new()
	fire_material.shader = FIRE_SHADER
	fire_material.set_shader_parameter("tile_px", TILE)
	_fire.material = fire_material
	_fire.draw.connect(_draw_fire)
	_marks.draw.connect(_draw_marks)
	for layer: Node2D in [_ripples, _fire, _marks]:
		add_child(layer)


func show_readout(p_readout: TacticalReadout) -> void:
	readout = p_readout
	_ripples_material.set_shader_parameter("center_px", _cell_center(readout.heroine_cell))
	_ripples_material.set_shader_parameter("radius_px", readout.scent_radius * TILE)
	_ripples_material.set_shader_parameter("inward", readout.scent_pulling)
	queue_redraw()
	for layer: Node2D in [_ripples, _fire, _marks]:
		layer.queue_redraw()


## She Peaked on `cell`: a ring spreads out to `radius_tiles`.
func show_bloom(cell: Vector2i, radius_tiles: float) -> void:
	var bloom := BloomRing.new()
	bloom.position = _cell_center(cell)
	bloom.radius_px = radius_tiles * TILE
	add_child(bloom)
	var tween: Tween = bloom.create_tween()
	tween.tween_property(bloom, "t", 1.0, BLOOM_SEC)
	tween.tween_callback(bloom.queue_free)


## Someone picked up her scent, seen or not: the ring's inward ripple flares for a moment. It has no direction, so it
## says that someone is coming, never where from.
func show_scent_pickup() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	pickup_flash = 1.0
	_flash_tween = create_tween()
	_flash_tween.tween_property(self, "pickup_flash", 0.0, SCENT_PICKUP_FLASH_SEC)


# ==============================================================================
# Drawing
# ==============================================================================

func _draw() -> void:
	if readout == null:
		return
	_draw_vision_fans()
	_draw_watched_cells()
	_draw_scent_ring()


## Over the scent ripples and the fire: fire edges, traps, intent paths and the `[F]` marks.
func _draw_marks() -> void:
	if readout == null:
		return
	var font: Font = ThemeDB.fallback_font
	for cell in readout.burning_cells:
		_marks.draw_rect(_cell_rect(cell).grow(-1.0), Palette.FIRE, false, 1.2)
	# How traps are revealed is still open: a dim marker on every armed one.
	for cell in readout.armed_trap_cells:
		_marks.draw_rect(_cell_rect(cell).grow(-9.0), Color(0.85, 0.75, 0.30, 0.22), false, 1.0)
	_draw_intent_paths(_marks, font)
	_draw_dash_reticle(_marks, font)


func _draw_vision_fans() -> void:
	if readout.heroine_sight_shape.size() >= 3:
		var hers: PackedVector2Array = _to_px(readout.heroine_sight_shape)
		draw_colored_polygon(hers, Color(0.95, 0.55, 0.85, 0.12))
		draw_polyline(hers, Color(0.98, 0.62, 0.88, 0.70), 1.5)
		for cell in readout.heroine_seen_cells:
			draw_rect(_cell_rect(cell).grow(-4.0), Color(0.98, 0.62, 0.88, 0.45), false, 1.0)
	for sight in readout.enemy_sights:
		if sight.shape.size() >= 3:
			var color: Color = sight_color(sight.state)
			var poly: PackedVector2Array = _to_px(sight.shape)
			draw_colored_polygon(poly, Color(color, 0.14))
			draw_polyline(poly, Color(color, 0.50), 1.2)


## The colour of an enemy's sight: what it knows.
static func sight_color(state: Enemy.State) -> Color:
	match state:
		Enemy.State.SUSPICIOUS, Enemy.State.INVESTIGATE:
			return Palette.SUSPICION
		Enemy.State.SCENT_DRIFT:
			return Palette.SCENT
	return Palette.THREAT


## Red tile borders and hatching on cells a visible enemy watches.
func _draw_watched_cells() -> void:
	for cell: Vector2i in readout.watched_cells:
		var inner := _cell_rect(cell).grow(-2.0)
		draw_rect(inner, Color(1.0, 0.12, 0.20, 0.20), true)
		_draw_hazard_hatching(inner, Color(1.0, 0.22, 0.30, 0.34))
		draw_rect(inner, Palette.THREAT, false, 1.5)
		_draw_corner_brackets(self, inner.grow(-1.5), 4.0, Color(1.0, 0.60, 0.65, 0.90), 1.2)


## Pink circle at `aura_scent_radius`, a highlight on every affected walkable tile, and ripples: outward from her
## like rings on a pond while nothing follows the scent, inward toward her while something does
## (`TacticalReadout.scent_pulling`), stronger for a moment after a pickup (`show_scent_pickup`).
func _draw_scent_ring() -> void:
	if readout.scent_radius <= 0.0:
		return
	for cell in readout.scent_cells:
		if readout.watched_cells.has(cell):
			continue
		var rect := _cell_rect(cell).grow(-1.5)
		draw_rect(rect, Color(0.96, 0.44, 0.72, 0.10), true)
		draw_rect(rect, Color(0.98, 0.50, 0.78, 0.32), false, 1.0)
	var center: Vector2 = _cell_center(readout.heroine_cell)
	var radius_px: float = readout.scent_radius * TILE
	draw_arc(center, radius_px, 0.0, TAU, 64, Color(1.0, 0.52, 0.80, 0.72), 1.6)


## The square the scent ripples are drawn in (`scent_ripples.gdshader`).
func _draw_ripples() -> void:
	if readout != null and readout.scent_radius > 0.0:
		var reach: float = readout.scent_radius * TILE + 4.0
		_ripples.draw_rect(Rect2(_cell_center(readout.heroine_cell) - Vector2(reach, reach), Vector2(reach, reach) * 2.0), Color.WHITE, true)


## Burning tiles, filled; they flicker in `fire_flicker.gdshader`.
func _draw_fire() -> void:
	if readout != null:
		for cell in readout.burning_cells:
			_fire.draw_rect(_cell_rect(cell).grow(-1.0), Color(1.0, 0.45, 0.05, 1.0), true)


## Her next-tick path (1 or 2 tiles) and the patrol arrows of lit enemies.
func _draw_intent_paths(c: CanvasItem, font: Font) -> void:
	var steps: Array[Vector2i] = readout.heroine_steps
	if steps.size() >= 2:
		var step_count: int = steps.size() - 1
		var color := Palette.ALLY if step_count == 1 else Palette.ALLY_FAST
		for i in range(1, steps.size()):
			var step_rect := _cell_rect(steps[i]).grow(-3.0)
			c.draw_rect(step_rect, Color(color.r, color.g, color.b, 0.14), true)
			if i == steps.size() - 1:
				_draw_corner_brackets(c, step_rect, 5.0, color, 1.5)
				if font != null:
					c.draw_string(font, step_rect.position + Vector2(2, 9), "1T" if step_count == 1 else "2T>>", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, color)
		for i in range(steps.size() - 1):
			var to: Vector2 = _cell_center(steps[i + 1])
			c.draw_dashed_line(_cell_center(steps[i]), to, color, 2.0, 3.5)
			c.draw_circle(to, 2.8, color)

	for path: Array[Vector2i] in readout.enemy_paths:
		for i in range(path.size() - 1):
			var p0: Vector2 = _cell_center(path[i])
			var p1: Vector2 = _cell_center(path[i + 1])
			c.draw_dashed_line(p0, p1, Palette.INTENT, 2.0, 4.0)
			c.draw_circle(p1, 3.0, Palette.INTENT)
			if i == path.size() - 2:
				var dir: Vector2 = (p1 - p0).normalized()
				var perp := Vector2(-dir.y, dir.x)
				c.draw_colored_polygon(PackedVector2Array([p1 + dir * 3.0, p1 - dir * 6.0 + perp * 4.5, p1 - dir * 6.0 - perp * 4.5]), Palette.INTENT)


## The `[F]` target: brackets and an `F` badge beside its tile's top-right corner. Each other enemy it could be
## aimed at (`[Tab]`): faint brackets.
func _draw_dash_reticle(c: CanvasItem, font: Font) -> void:
	for other in readout.dash_others:
		_draw_corner_brackets(c, _cell_rect(other.cell).grow(-1.0), 5.0, Color(Palette.ALLY, 0.4), 1.0)
	if readout.dash_target != null:
		var rect := _cell_rect(readout.dash_target.cell).grow(-1.0)
		_draw_corner_brackets(c, rect, 7.0, Palette.ALLY, 2.0)
		var badge := Rect2(Vector2(rect.end.x - 2.0, rect.position.y - 10.0), Vector2(12.0, 12.0))
		c.draw_rect(badge, Color("#10121A"), true)
		c.draw_rect(badge, Palette.ALLY, false, 1.0)
		if font != null:
			c.draw_string(font, badge.position + Vector2(0.0, 10.0), tr("UI_PROMPT_DASH"), HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, 10, Palette.ALLY)


func _draw_hazard_hatching(rect: Rect2, color: Color) -> void:
	var w: float = rect.size.x
	var h: float = rect.size.y
	var d: float = -h
	while d < w:
		var from := Vector2(clampf(d, 0.0, w), clampf(-d, 0.0, h))
		var to := Vector2(clampf(d + h, 0.0, w), clampf(h - (d + h - w), 0.0, h))
		draw_line(rect.position + from, rect.position + to, color, 1.0)
		d += 7.0


func _draw_corner_brackets(c: CanvasItem, rect: Rect2, len_px: float, color: Color, width: float) -> void:
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var at: Vector2 = rect.position + rect.size * corner
		var inward := Vector2(1.0 - 2.0 * corner.x, 1.0 - 2.0 * corner.y)
		c.draw_line(at, at + Vector2(len_px * inward.x, 0), color, width)
		c.draw_line(at, at + Vector2(0, len_px * inward.y), color, width)


func _cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(cell) * TILE, Vector2(TILE, TILE))


func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE


## Tile units (as `SimGridMap` uses) to room pixels.
static func _to_px(tile_points: PackedVector2Array) -> PackedVector2Array:
	var px := PackedVector2Array()
	px.resize(tile_points.size())
	for i in range(tile_points.size()):
		px[i] = tile_points[i] * TILE
	return px
