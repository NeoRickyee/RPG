class_name RoomOverlay
extends Node2D
## What is drawn on the floor on top of the room art: enemy vision fans and watched tiles, her scent ring, fire,
## traps, intent paths and the dash reticle. It reads the sim (`refresh`) and decides nothing.
## Drawn in room pixels, unlit, under the walls, props and pawns.

## Seconds a scent ripple takes to cross the ring, and how many are on it at once.
const SCENT_RIPPLE_SEC: float = 2.4
const SCENT_RIPPLES: int = 3
## How long the inward ripple stays strong after an enemy picks up her scent.
const SCENT_PICKUP_FLASH_SEC: float = 1.2
const TILE: float = Grid.TILE_PX
## Patrol intent arrow length shown for lit enemies (`docs/design/stealth.md`).
const ENEMY_INTENT_PREVIEW_STEPS: int = 3


## An enemy vision fan to draw.
class ConeOverlay:
	var poly: PackedVector2Array
	var color: Color


## The ring of a Peak, spreading from her to its bloom radius.
class Bloom:
	var center_px: Vector2
	var radius_px: float
	var age_sec: float = 0.0


const BLOOM_SEC: float = 0.6

var map: SimGridMap
var sim: CombatSim = null

# Rebuilt by `refresh()`, read by `_draw()`.
var watched_enemy_cells: Dictionary[Vector2i, bool] = {} ## Cells inside a visible enemy's cone (red borders)
var aura_affected_cells: Array[Vector2i] = [] ## Walkable cells inside `aura_scent_radius`
var active_enemy_cones: Array[ConeOverlay] = []
## Patrol paths of the enemies standing in light, each starting on the enemy's cell.
var intent_arrows: Array[Array] = []
## Her next-tick path, starting on her cell.
var heroine_intent_cells: Array[Vector2i] = []
var heroine_vision_poly := PackedVector2Array()
var heroine_seen_cells: Array[Vector2i] = []
var dash_target_cell: Vector2i = Grid.NO_CELL
## The other enemies `[F]` could be aimed at (`[Tab]`).
var dash_other_cells: Array[Vector2i] = []
## Test mode for tuning her AI: draw her vision cone and show her through the fog. Off in the real game,
## where her cone is never drawn and she hides in the fog like an enemy.
var show_heroine_debug: bool = false

var _anim_time: float = 0.0
var _blooms: Array[Bloom] = []
## Seconds left of the strong inward ripple shown when an enemy picks up her scent (`show_scent_pickup`).
var _pickup_flash_sec: float = 0.0


func _process(delta: float) -> void:
	_anim_time += delta
	for i in range(_blooms.size() - 1, -1, -1):
		_blooms[i].age_sec += delta
		if _blooms[i].age_sec >= BLOOM_SEC:
			_blooms.remove_at(i)
	_pickup_flash_sec = maxf(0.0, _pickup_flash_sec - delta)
	queue_redraw() # The scent ripples and fire are animated


func bind(p_map: SimGridMap, p_sim: CombatSim) -> void:
	map = p_map
	sim = p_sim


## Rebuilds everything this node draws from the sim's current state.
func refresh() -> void:
	if sim == null:
		return
	var heroine: Heroine = sim.heroine

	aura_affected_cells.clear()
	if sim.body.aura_scent_radius > 0.05:
		aura_affected_cells = map.compute_radius_cells(heroine.cell, sim.body.aura_scent_radius)

	heroine_vision_poly = PackedVector2Array()
	heroine_seen_cells.clear()
	if show_heroine_debug:
		var her_eyes: Viewer = heroine.get_viewer(sim.world)
		heroine_vision_poly = _to_px(Sight.shape(map, her_eyes))
		heroine_seen_cells = Sight.cells(map, her_eyes, sim.balance.vision_tile_min_coverage)

	watched_enemy_cells.clear()
	intent_arrows.clear()
	active_enemy_cones.clear()
	for enemy in sim.enemies:
		if not enemy.is_active():
			continue
		var in_light: bool = sim.world.is_cell_lit(enemy.cell)
		if sim.player_sight.sees(enemy) and enemy.is_watching(sim.world):
			var eyes: Viewer = enemy.get_viewer(sim.world)
			for cell in Sight.cells(map, eyes, sim.balance.vision_tile_min_coverage):
				watched_enemy_cells[cell] = true
			var cone := ConeOverlay.new()
			cone.poly = _to_px(Sight.shape(map, eyes))
			cone.color = Palette.THREAT
			if enemy.state in [Enemy.State.SUSPICIOUS, Enemy.State.INVESTIGATE]:
				cone.color = Palette.SUSPICION
			elif enemy.state == Enemy.State.SCENT_DRIFT:
				cone.color = Palette.SCENT
			active_enemy_cones.append(cone)
		if in_light:
			var preview: Array[Vector2i] = enemy.get_intent_preview_cells(sim.world, ENEMY_INTENT_PREVIEW_STEPS)
			if preview.size() >= 2:
				intent_arrows.append(preview)

	var dash_enemy: Enemy = sim.get_dash_target()
	dash_target_cell = dash_enemy.cell if dash_enemy != null else Grid.NO_CELL
	dash_other_cells.clear()
	for other in sim.dash_targets():
		if other != dash_enemy:
			dash_other_cells.append(other.cell)
	heroine_intent_cells = sim.companion.get_preview_cells(sim.world)
	queue_redraw()


## She Peaked on `cell`: a ring spreads out to `radius_tiles`.
func show_bloom(cell: Vector2i, radius_tiles: float) -> void:
	var bloom := Bloom.new()
	bloom.center_px = _cell_center(cell)
	bloom.radius_px = radius_tiles * TILE
	_blooms.append(bloom)


## She hides in the fog by the same rule as an enemy (`show_heroine_debug` always shows her).
func is_heroine_shown() -> bool:
	return sim != null and (show_heroine_debug or sim.player_sight.sees(sim.heroine))


## Her scent ring shows only while she does, so it never gives away where she hides.
func is_scent_ring_shown() -> bool:
	return sim != null and sim.body.aura_scent_radius > 0.05 and is_heroine_shown()


## Someone picked up her scent, seen or not: the ring's inward ripple flares for a moment. It has no direction, so it
## says that someone is coming, never where from.
func show_scent_pickup() -> void:
	_pickup_flash_sec = SCENT_PICKUP_FLASH_SEC


## Some enemy, seen or not, is drifting toward her on her scent: the ring ripples inward instead of outward.
func is_scent_pulling() -> bool:
	for enemy in sim.enemies:
		if enemy.is_active() and enemy.state == Enemy.State.SCENT_DRIFT:
			return true
	return false


## Every cell an intent path that is drawn passes (hers while she is shown, the lit enemies'), for the wall cutaway.
func get_intent_waypoints() -> Array[Vector2i]:
	var cells: Array[Vector2i] = heroine_intent_cells.duplicate() if is_heroine_shown() else ([] as Array[Vector2i])
	for path: Array[Vector2i] in intent_arrows:
		cells.append_array(path)
	return cells


# ==============================================================================
# Drawing
# ==============================================================================

func _draw() -> void:
	if map == null:
		return
	var font: Font = ThemeDB.fallback_font
	_draw_vision_fans()
	_draw_watched_cells()
	_draw_scent_ring()
	_draw_fire_and_traps()
	_draw_intent_paths(font)
	_draw_dash_reticle(font)
	for bloom in _blooms:
		var t: float = bloom.age_sec / BLOOM_SEC
		draw_arc(bloom.center_px, bloom.radius_px * ease(t, 0.4), 0.0, TAU, 48, Color(Palette.HELD.r, Palette.HELD.g, Palette.HELD.b, 1.0 - t), 3.0)


func _draw_vision_fans() -> void:
	if show_heroine_debug and heroine_vision_poly.size() >= 3:
		draw_colored_polygon(heroine_vision_poly, Color(0.95, 0.55, 0.85, 0.12))
		draw_polyline(heroine_vision_poly, Color(0.98, 0.62, 0.88, 0.70), 1.5)
		for cell in heroine_seen_cells:
			draw_rect(_cell_rect(cell).grow(-4.0), Color(0.98, 0.62, 0.88, 0.45), false, 1.0)
	for cone in active_enemy_cones:
		if cone.poly.size() >= 3:
			draw_colored_polygon(cone.poly, Color(cone.color.r, cone.color.g, cone.color.b, 0.14))
			draw_polyline(cone.poly, Color(cone.color.r, cone.color.g, cone.color.b, 0.50), 1.2)


## Red tile borders and hatching on cells a visible enemy watches.
func _draw_watched_cells() -> void:
	for cell: Vector2i in watched_enemy_cells:
		var inner := _cell_rect(cell).grow(-2.0)
		draw_rect(inner, Color(1.0, 0.12, 0.20, 0.20), true)
		_draw_hazard_hatching(inner, Color(1.0, 0.22, 0.30, 0.34))
		draw_rect(inner, Palette.THREAT, false, 1.5)
		_draw_corner_brackets(inner.grow(-1.5), 4.0, Color(1.0, 0.60, 0.65, 0.90), 1.2)


## Pink circle at `aura_scent_radius`, a highlight on every affected walkable tile, and ripples: outward from her
## like rings on a pond while nothing follows the scent, inward toward her while something does
## (`is_scent_pulling`), stronger for a moment after a pickup (`show_scent_pickup`).
func _draw_scent_ring() -> void:
	if not is_scent_ring_shown():
		return
	for cell in aura_affected_cells:
		if watched_enemy_cells.has(cell):
			continue
		var rect := _cell_rect(cell).grow(-1.5)
		draw_rect(rect, Color(0.96, 0.44, 0.72, 0.10), true)
		draw_rect(rect, Color(0.98, 0.50, 0.78, 0.32), false, 1.0)
	var center: Vector2 = _cell_center(sim.heroine.cell)
	var radius_px: float = sim.body.aura_scent_radius * TILE
	draw_arc(center, radius_px, 0.0, TAU, 64, Color(1.0, 0.52, 0.80, 0.72), 1.6)
	var inward: bool = is_scent_pulling()
	var flash: float = _pickup_flash_sec / SCENT_PICKUP_FLASH_SEC
	for i in range(SCENT_RIPPLES):
		var phase: float = fposmod(_anim_time / SCENT_RIPPLE_SEC + float(i) / SCENT_RIPPLES, 1.0)
		if inward:
			var alpha: float = (0.30 + 0.45 * flash) * (0.35 + 0.65 * phase)
			draw_arc(center, radius_px * (1.0 - phase), 0.0, TAU, 64, Color(1.0, 0.42, 0.74, alpha), 1.8 + 1.6 * flash)
		else:
			draw_arc(center, radius_px * phase, 0.0, TAU, 64, Color(1.0, 0.62, 0.86, 0.28 * (1.0 - phase)), 1.2)


## Burning cells (orange) and armed room traps (dim marker; how traps are revealed is still open).
func _draw_fire_and_traps() -> void:
	if sim == null:
		return
	for cell: Vector2i in sim.world.get_burning_cells():
		var rect := _cell_rect(cell).grow(-1.0)
		var flicker: float = 0.30 + 0.10 * sin(_anim_time * 9.0 + float(cell.x * 3 + cell.y))
		draw_rect(rect, Color(1.0, 0.45, 0.05, flicker), true)
		draw_rect(rect, Palette.FIRE, false, 1.2)
	for trap in sim.traps.room_traps:
		if trap.armed:
			draw_rect(_cell_rect(trap.cell).grow(-9.0), Color(0.85, 0.75, 0.30, 0.22), false, 1.0)


## Her next-tick path (1 or 2 tiles) and the patrol arrows of lit enemies.
func _draw_intent_paths(font: Font) -> void:
	if heroine_intent_cells.size() >= 2 and is_heroine_shown():
		var step_count: int = heroine_intent_cells.size() - 1
		var color := Palette.ALLY if step_count == 1 else Palette.ALLY_FAST
		for i in range(1, heroine_intent_cells.size()):
			var step_rect := _cell_rect(heroine_intent_cells[i]).grow(-3.0)
			draw_rect(step_rect, Color(color.r, color.g, color.b, 0.14), true)
			if i == heroine_intent_cells.size() - 1:
				_draw_corner_brackets(step_rect, 5.0, color, 1.5)
				if font != null:
					draw_string(font, step_rect.position + Vector2(2, 9), "1T" if step_count == 1 else "2T>>", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, color)
		for i in range(heroine_intent_cells.size() - 1):
			var to: Vector2 = _cell_center(heroine_intent_cells[i + 1])
			draw_dashed_line(_cell_center(heroine_intent_cells[i]), to, color, 2.0, 3.5)
			draw_circle(to, 2.8, color)

	for path: Array[Vector2i] in intent_arrows:
		for i in range(path.size() - 1):
			var p0: Vector2 = _cell_center(path[i])
			var p1: Vector2 = _cell_center(path[i + 1])
			draw_dashed_line(p0, p1, Palette.INTENT, 2.0, 4.0)
			draw_circle(p1, 3.0, Palette.INTENT)
			if i == path.size() - 2:
				var dir: Vector2 = (p1 - p0).normalized()
				var perp := Vector2(-dir.y, dir.x)
				draw_colored_polygon(PackedVector2Array([p1 + dir * 3.0, p1 - dir * 6.0 + perp * 4.5, p1 - dir * 6.0 - perp * 4.5]), Palette.INTENT)


## The `[F]` target: brackets and an `F` badge beside its tile's top-right corner. Each other enemy it could be
## aimed at (`[Tab]`): faint brackets.
func _draw_dash_reticle(font: Font) -> void:
	for cell in dash_other_cells:
		_draw_corner_brackets(_cell_rect(cell).grow(-1.0), 5.0, Color(Palette.ALLY, 0.4), 1.0)
	if map.is_in_bounds(dash_target_cell):
		var rect := _cell_rect(dash_target_cell).grow(-1.0)
		_draw_corner_brackets(rect, 7.0, Palette.ALLY, 2.0)
		var badge := Rect2(Vector2(rect.end.x - 2.0, rect.position.y - 10.0), Vector2(12.0, 12.0))
		draw_rect(badge, Color("#10121A"), true)
		draw_rect(badge, Palette.ALLY, false, 1.0)
		if font != null:
			draw_string(font, badge.position + Vector2(0.0, 10.0), tr("UI_PROMPT_DASH"), HORIZONTAL_ALIGNMENT_CENTER, badge.size.x, 10, Palette.ALLY)


func _draw_hazard_hatching(rect: Rect2, color: Color) -> void:
	var w: float = rect.size.x
	var h: float = rect.size.y
	var d: float = -h
	while d < w:
		var from := Vector2(clampf(d, 0.0, w), clampf(-d, 0.0, h))
		var to := Vector2(clampf(d + h, 0.0, w), clampf(h - (d + h - w), 0.0, h))
		draw_line(rect.position + from, rect.position + to, color, 1.0)
		d += 7.0


func _draw_corner_brackets(rect: Rect2, len_px: float, color: Color, width: float) -> void:
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var at: Vector2 = rect.position + rect.size * corner
		var inward := Vector2(1.0 - 2.0 * corner.x, 1.0 - 2.0 * corner.y)
		draw_line(at, at + Vector2(len_px * inward.x, 0), color, width)
		draw_line(at, at + Vector2(0, len_px * inward.y), color, width)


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
