class_name SandboxRenderer
extends RefCounted
## Builds the Y-sorted draw list of the sandbox (2-tile walls, wall cameras, `RoomProp`s and pawns) for
## `LitSceneLayer`, draws each item, and draws the right-hand dock and the `F1` telemetry panel.
## Reads `TacticalGrid` and `CombatSim`; decides nothing. Light and shadow come from `scene_lit.gdshader`.

const DOCK_RECT := Rect2(1344.0, 0.0, 576.0, 1080.0)
## Base tint for props; the lighting shader greys out whatever the light does not reach.
const PROP_TINT := Color(0.75, 0.80, 0.92)


## One entry of the Y-sorted draw list. `y` is its ground line in canvas px (the sort key).
class DrawItem:
	enum Kind { WALL, WALL_CAMERA, ROOM_PROP, ENEMY, HEROINE, PROTAGONIST }
	var y: float
	var kind: Kind
	var cell: Vector2i
	var pos: Vector2
	var index: int = -1
	var camera: SimGridMap.WallCamera = null
	var enemy: Enemy = null
	## Tile rows of ground the thing stands on, north of `y` (0 for characters).
	var footprint_rows: int = 0

	func _init(p_y: float, p_kind: Kind, p_rows: int = 0) -> void:
		y = p_y
		kind = p_kind
		footprint_rows = p_rows


static func build_items(grid: TacticalGrid, sim: CombatSim) -> Array[DrawItem]:
	var is_pinned: bool = sim.pins.is_heroine_pinned()
	var g_scale: Vector2 = grid.scale
	var g_pos: Vector2 = grid.position

	var items: Array[DrawItem] = []
	for wy in range(grid.grid_height):
		for wx in range(grid.grid_width):
			var wc := Vector2i(wx, wy)
			if grid.is_2tile_wall_cell(wc):
				var wall := DrawItem.new(g_pos.y + float((wy + 1) * grid.tile_size) * g_scale.y, DrawItem.Kind.WALL, 1)
				wall.cell = wc
				items.append(wall)

	for cam in grid.map.get_cameras():
		var cam_item := DrawItem.new(g_pos.y + grid.to_px(cam.light_origin).y * g_scale.y, DrawItem.Kind.WALL_CAMERA, 1)
		cam_item.camera = cam
		items.append(cam_item)

	var props: Array[TacticalGrid.PropArt] = grid.get_props()
	for prop_index in range(props.size()):
		var prop: TacticalGrid.PropArt = props[prop_index]
		var top_row: int = prop.anchor.y
		for c in prop.footprint:
			top_row = mini(top_row, c.y)
		var prop_item := DrawItem.new(
			g_pos.y + float((prop.anchor.y + 1) * grid.tile_size) * g_scale.y, DrawItem.Kind.ROOM_PROP, prop.anchor.y - top_row + 1
		)
		prop_item.index = prop_index
		items.append(prop_item)

	for enemy in sim.enemies:
		if not grid.is_enemy_visible_to_player(enemy):
			continue
		var e_world: Vector2 = g_pos + grid.cell_to_world_center(enemy.cell) * g_scale
		if sim.pins.is_pinner(enemy):
			# Lean into the held unit's tile so the grab reads at a glance.
			var held: Vector2i = sim.heroine.cell if enemy == sim.pins.heroine_pinner else sim.protagonist.cell
			e_world += (Vector2(held - enemy.cell) * float(grid.tile_size) * g_scale) * 0.35
		var enemy_item := DrawItem.new(e_world.y + 14.5, DrawItem.Kind.ENEMY)
		enemy_item.pos = e_world
		enemy_item.enemy = enemy
		items.append(enemy_item)

	var h_world: Vector2 = g_pos + (grid.cell_to_world_center(sim.heroine.cell) + grid.heroine_subtile_offset) * g_scale
	if is_pinned:
		h_world += Vector2(-8.0, 2.0)
	if grid.is_heroine_visible_to_player():
		var heroine_item := DrawItem.new(h_world.y + 14.0, DrawItem.Kind.HEROINE)
		heroine_item.pos = h_world
		items.append(heroine_item)

	var p_world: Vector2 = g_pos + (grid.cell_to_world_center(sim.protagonist.cell) + grid.protagonist_subtile_offset) * g_scale
	var protagonist_item := DrawItem.new(p_world.y + 14.0, DrawItem.Kind.PROTAGONIST)
	protagonist_item.pos = p_world
	items.append(protagonist_item)
	return items


## Draws one item onto `canvas` in the controller's coordinates.
static func draw_item(canvas: CanvasItem, grid: TacticalGrid, sim: CombatSim, item: DrawItem, show_telemetry: bool) -> void:
	var font: Font = ThemeDB.fallback_font
	var g_scale: Vector2 = grid.scale
	var g_pos: Vector2 = grid.position
	match item.kind:
		DrawItem.Kind.WALL:
			WallRenderer.draw_wall_cell(canvas, grid, item.cell, g_pos, g_scale)
		DrawItem.Kind.WALL_CAMERA:
			_draw_wall_camera_mount(canvas, grid, item.camera, g_pos, g_scale)
		DrawItem.Kind.ROOM_PROP:
			_draw_room_prop(canvas, grid, grid.get_props()[item.index], grid.faded_props.has(item.index), g_pos, g_scale, show_telemetry)
		DrawItem.Kind.ENEMY:
			_draw_enemy_pawn(canvas, sim, item.pos, item.enemy, font)
		DrawItem.Kind.HEROINE:
			_draw_heroine_pawn(canvas, grid, sim, item.pos, sim.pins.is_heroine_pinned(), font)
		DrawItem.Kind.PROTAGONIST:
			_draw_protagonist_pawn(canvas, grid, sim, item.pos, font)


## The right-hand dock frame and, with `F1`, the telemetry panel.
static func draw_dock(canvas: CanvasItem, sim: CombatSim, show_telemetry: bool) -> void:
	var font: Font = ThemeDB.fallback_font
	canvas.draw_rect(DOCK_RECT, Color("#181824"), true)
	canvas.draw_rect(DOCK_RECT.grow(-2.0), Color("#4A4E69"), false, 2.0)
	if show_telemetry and font != null:
		_draw_telemetry(canvas, sim, font)


static func _draw_telemetry(canvas: CanvasItem, sim: CombatSim, font: Font) -> void:
	var body: HeroineBody = sim.body
	var heroine_sees_player: bool = sim.companion.can_heroine_see_protagonist(sim.world)
	var lines: Array[String] = [
		"=== KLEI STEALTH SANDBOX (F1 TELEMETRY) ===",
		"Tick: %d | Mode: %s" % [sim.tick_count, CombatSim.TickMode.keys()[sim.get_tick_mode()]],
		"Mana Total: %.1f / %.1f | Usable (Current): %.1f" % [body.mana_total, body.mana_max, body.mana_current],
		"Instability: %.1f%% | Outfit Tier: %s" % [
			body.instability_gauge,
			HeroineBody.OutfitIntegrityTier.keys()[body.outfit_integrity_tier]
		],
		"Aura Scent Radius: %.2f tiles | Collapse: %d | Weakened: %d | Crystal [1]: %.0f" % [
			body.aura_scent_radius, body.recovery_cooldown, body.weakened_ticks, sim.protagonist.inventory.crystal_charge
		],
		"Crouching [Ctrl/C]: %s (2 ticks/step) | Hold Close [E]: %s" % [str(sim.protagonist.is_crouching), str(body.is_holding_close)],
		"Heroine Stance [Q]: %s | Sees Player: %s" % [
			Heroine.Stance.keys()[sim.heroine.stance],
			str(heroine_sees_player)
		],
		"Heroine Pinned: %s (%s, Peak in %d ticks) | Fighting: %s | Dash CD [F]: %d" % [
			str(sim.pins.is_heroine_pinned()),
			HeroineBody.GrabState.keys()[body.get_grab_state()],
			body.get_pin_ticks_to_peak(),
			_fight_summary(sim),
			body.heroine_dash_cd
		],
		"Protagonist: %s%s | Heroine: %s | Molotovs [2]: %d" % [
			str(sim.protagonist.cell),
			" (HELD)" if sim.pins.is_protagonist_restrained() else (" (DOWN)" if sim.protagonist.is_downed else ""),
			str(sim.heroine.cell),
			sim.protagonist.inventory.count(Items.MOLOTOV),
		],
		"Controls: [WASD] Move | [Space] Wait (hold = play) | [P] Play | [O] Fast",
		"          [C] Crouch | [Q] Mode | [E] Hold | [F] Dash | [1] Crystal | [2] Molotov",
	]
	if sim.is_game_over:
		lines.append(canvas.tr("UI_GAME_OVER_FRIENDLY_FIRE"))
	var y_off: float = 40.0
	for line in lines:
		canvas.draw_string(font, Vector2(1368.0, y_off), line, HORIZONTAL_ALIGNMENT_LEFT, 530, 14, Color("#F2E9E4"))
		y_off += 28.0


static func _fight_summary(sim: CombatSim) -> String:
	var parts: Array[String] = []
	for enemy in sim.world.get_fighting_enemies():
		parts.append("%s %.0f/%.0f HP" % [enemy.enemy_id, enemy.hp, enemy.type.max_hp])
	return "none" if parts.is_empty() else ", ".join(parts)


## Wall camera: bracket on the wall face (`mount_edge`), housing and pulsing lens in front (`light_origin`).
static func _draw_wall_camera_mount(canvas: CanvasItem, grid: TacticalGrid, cam: SimGridMap.WallCamera, g_pos: Vector2, g_scale: Vector2) -> void:
	var facing: Vector2 = Vector2(cam.facing)
	var edge_world: Vector2 = g_pos + grid.to_px(cam.mount_edge) * g_scale
	var lens_world: Vector2 = g_pos + grid.to_px(cam.light_origin) * g_scale
	var perp := Vector2(-facing.y, facing.x)
	canvas.draw_line(edge_world - perp * 8.0, edge_world + perp * 8.0, Color("#2B3040"), 4.0)
	canvas.draw_line(edge_world, lens_world, Color("#1A1E2B"), 5.0)
	canvas.draw_circle(lens_world, 8.5, Color("#0A0C12"))
	canvas.draw_circle(lens_world, 6.0, Color("#00E5FF"))
	var pulse_r: float = 11.0 + 4.0 * sin(grid.anim_time * 4.0)
	canvas.draw_arc(lens_world, pulse_r, 0.0, TAU, 24, Color(0.0, 0.90, 1.0, 0.50), 1.6)


## Prop art at native size, bottom-left aligned to its anchor, at 45% when faded; with `F1` on,
## an outline per footprint cell (green = chair row, cyan = low cover, grey = tall).
static func _draw_room_prop(
	canvas: CanvasItem,
	grid: TacticalGrid,
	prop: TacticalGrid.PropArt,
	faded: bool,
	g_pos: Vector2,
	g_scale: Vector2,
	show_outlines: bool
) -> void:
	if prop.texture == null:
		return
	var is_tall: bool = prop.tile_type == SimGridMap.TileType.PILLAR
	var alpha: float = 0.45 if faded else 1.0
	var tint := Color(PROP_TINT.r, PROP_TINT.g, PROP_TINT.b, alpha)

	var cell_px := Vector2(grid.tile_size, grid.tile_size) * g_scale
	var bottom_left := g_pos + Vector2(prop.anchor.x, prop.anchor.y + 1) * cell_px
	var dst_size: Vector2 = prop.region.size * g_scale
	canvas.draw_texture_rect_region(prop.texture, Rect2(bottom_left - Vector2(0.0, dst_size.y), dst_size), prop.region, tint)

	if show_outlines:
		for cell in prop.footprint:
			var outline_col := Color(0.55, 0.62, 0.80, 0.25 * alpha) if is_tall else Color(0.35, 0.78, 0.95, 0.32)
			if grid.map.get_cell_pass_axis(cell) != SimGridMap.PassAxis.ALL:
				outline_col = Color(0.45, 0.95, 0.72, 0.36)
			canvas.draw_rect(Rect2(g_pos + Vector2(cell) * cell_px + Vector2(3, 3), cell_px - Vector2(6, 6)), outline_col, false, 1.5)


## Enemy pawn (`32x48px` silhouette at 2x).
static func _draw_enemy_pawn(canvas: CanvasItem, sim: CombatSim, foot_center: Vector2, enemy: Enemy, font: Font) -> void:
	_draw_ellipse(canvas, foot_center + Vector2(0, 10), Vector2(20, 8), Color(0, 0, 0, 0.55))

	var body_col := Color("#FF2A3C") if enemy.is_active() else Color(0.42, 0.44, 0.50, 0.55)
	if enemy.state == Enemy.State.SCENT_DRIFT:
		body_col = Color("#D500F9")
	elif enemy.state == Enemy.State.SUSPICIOUS:
		body_col = Color("#FFD166")

	var height_px: float = 52.0 if enemy.is_active() else 22.0
	var body_rect := Rect2(foot_center.x - 15.0, foot_center.y + 10.0 - height_px, 30.0, height_px - 12.0)
	var head_center := Vector2(foot_center.x, body_rect.position.y - 6.0)

	canvas.draw_rect(Rect2(foot_center.x - 10.0, foot_center.y - 4.0, 8.0, 14.0), Color("#14161F"), true)
	canvas.draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 8.0, 14.0), Color("#14161F"), true)
	canvas.draw_rect(body_rect, body_col.darkened(0.30), true)
	canvas.draw_rect(body_rect, body_col.lightened(0.20), false, 2.0)
	canvas.draw_circle(head_center, 11.0, body_col)
	canvas.draw_line(head_center, head_center + enemy.facing * 18.0, Color.WHITE, 2.5)

	var badge: String = status_badge(sim, enemy)
	if font != null and not badge.is_empty():
		var badge_pos := head_center + Vector2(-10, -18)
		canvas.draw_rect(Rect2(badge_pos + Vector2(-4, -14), Vector2(32, 18)), Color(0.06, 0.07, 0.11, 0.88), true)
		canvas.draw_string(font, badge_pos, badge, HORIZONTAL_ALIGNMENT_CENTER, 26, 13, body_col.lightened(0.35))


## Badge above an enemy pawn: `~`, `?` and `!` are symbols, the rest go through `tr()`; `""` for none.
static func status_badge(sim: CombatSim, enemy: Enemy) -> String:
	if not enemy.is_active():
		return TranslationServer.translate("UI_BADGE_INCAPACITATED")
	if sim.pins.is_pinner(enemy):
		return TranslationServer.translate("UI_BADGE_PINNING")
	if sim.fights.has(enemy):
		return TranslationServer.translate("UI_BADGE_FIGHTING")
	match enemy.state:
		Enemy.State.SCENT_DRIFT:
			return "~"
		Enemy.State.SUSPICIOUS:
			return "?"
		Enemy.State.ALERT:
			return "!"
	return ""


## Heroine pawn (`32x48px` standing / `32x32px` crouching, pinned or collapsed).
static func _draw_heroine_pawn(canvas: CanvasItem, grid: TacticalGrid, sim: CombatSim, foot_center: Vector2, is_pinned: bool, font: Font) -> void:
	var body: HeroineBody = sim.body
	_draw_ellipse(canvas, foot_center + Vector2(0, 10), Vector2(18, 7), Color(0, 0, 0, 0.50))

	var is_crouching: bool = sim.heroine.is_crouching
	var is_depleted: bool = body.recovery_cooldown > 0
	var base_col := Color("#00E5FF") if not (is_depleted or is_pinned) else Color("#F72585")
	var torso_h: float = 24.0 if (is_crouching or is_pinned or is_depleted) else 36.0
	var torso_rect := Rect2(foot_center.x - 12.0, foot_center.y + 6.0 - torso_h, 24.0, torso_h - 6.0)
	var head_center := Vector2(foot_center.x, torso_rect.position.y - 7.0)

	if not is_crouching and not is_pinned and not is_depleted:
		canvas.draw_rect(Rect2(foot_center.x - 8.0, foot_center.y - 4.0, 6.0, 12.0), Color("#1A1E2E"), true)
		canvas.draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 6.0, 12.0), Color("#1A1E2E"), true)
	canvas.draw_rect(torso_rect, base_col.darkened(0.22), true)
	canvas.draw_rect(torso_rect, Color.WHITE, false, 1.8)
	canvas.draw_circle(head_center, 10.0, base_col.lightened(0.18))
	canvas.draw_line(head_center, head_center + sim.heroine.facing * 16.0, Color.WHITE, 2.0)

	if font == null:
		return
	canvas.draw_string(font, Vector2(torso_rect.position.x + 3, torso_rect.position.y + 15), "T%d" % int(body.outfit_integrity_tier), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#0E1017"))

	if is_pinned:
		var pin_tag := "PINNED [G%d | %dT]" % [int(body.get_grab_state()), body.get_pin_ticks_to_peak()]
		var tag_pos := head_center + Vector2(-42, -22)
		canvas.draw_rect(Rect2(tag_pos + Vector2(-4, -13), Vector2(96, 17)), Color(0.28, 0.02, 0.12, 0.92), true)
		canvas.draw_string(font, tag_pos, pin_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#FF8FA3"))
	elif sim.heroine.stance == Heroine.Stance.HOLD_COVER:
		var hold_pos := head_center + Vector2(-24, -20)
		canvas.draw_rect(Rect2(hold_pos + Vector2(-4, -12), Vector2(54, 16)), Color(0.08, 0.12, 0.20, 0.88), true)
		canvas.draw_string(font, hold_pos, "[HOLD]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#A8DADC"))
	elif grid.heroine_intent_cells.size() >= 2:
		var steps_queued: int = grid.heroine_intent_cells.size() - 1
		var step_tag: String = "[NEXT: %d %s]" % [steps_queued, "TILE" if steps_queued == 1 else "TILES >>"]
		var step_pos := head_center + Vector2(-42, -20)
		var badge_col := Color("#00E5FF") if steps_queued == 1 else Color("#72EFDD")
		canvas.draw_rect(Rect2(step_pos + Vector2(-4, -12), Vector2(96, 16)), Color(0.05, 0.14, 0.20, 0.90), true)
		canvas.draw_string(font, step_pos, step_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, badge_col)


## Protagonist pawn (`32x48px` standing / `32x32px` crouching).
static func _draw_protagonist_pawn(canvas: CanvasItem, grid: TacticalGrid, sim: CombatSim, foot_center: Vector2, font: Font) -> void:
	_draw_ellipse(canvas, foot_center + Vector2(0, 10), Vector2(19, 8), Color(0, 0, 0, 0.50))

	var is_crouching: bool = sim.protagonist.is_crouching or sim.protagonist.is_downed
	var base_col := Color("#4EA8DE") if not sim.protagonist.is_downed else Color("#5C677D")
	var torso_h: float = 25.0 if is_crouching else 38.0
	var torso_rect := Rect2(foot_center.x - 13.0, foot_center.y + 6.0 - torso_h, 26.0, torso_h - 6.0)
	var head_center := Vector2(foot_center.x, torso_rect.position.y - 7.0)

	if not is_crouching:
		canvas.draw_rect(Rect2(foot_center.x - 9.0, foot_center.y - 4.0, 7.0, 12.0), Color("#161A26"), true)
		canvas.draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 7.0, 12.0), Color("#161A26"), true)
	canvas.draw_rect(torso_rect, base_col.darkened(0.28), true)
	canvas.draw_rect(torso_rect, base_col.lightened(0.30), false, 1.8)
	canvas.draw_circle(head_center, 10.5, base_col)
	canvas.draw_line(head_center, head_center + sim.protagonist.facing * 17.0, Color.WHITE, 2.2)

	if is_crouching and grid.map.is_adjacent_to_low_cover(sim.protagonist.cell) and font != null:
		var tag_pos := head_center + Vector2(-28, -16)
		canvas.draw_rect(Rect2(tag_pos + Vector2(-3, -12), Vector2(58, 15)), Color(0.04, 0.12, 0.18, 0.90), true)
		canvas.draw_string(font, tag_pos, "[HIDDEN]", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#00E5FF"))


static func _draw_ellipse(canvas: CanvasItem, center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	var steps: int = 20
	for i in range(steps):
		var ang: float = TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(ang) * radii.x, sin(ang) * radii.y))
	canvas.draw_colored_polygon(pts, col)
