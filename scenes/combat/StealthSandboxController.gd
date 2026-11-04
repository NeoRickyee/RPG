class_name StealthSandboxController
extends Node2D
## Playable Klei (*Invisible, Inc.*) Graybox Stealth Sandbox Controller (Phase 2).
## Coordinates `TacticalGrid`, `CompanionController`, `PatrolEnemy` squad,
## sub-tile offset tweens (`12px` embrace / lunge), and `F1` Developer Telemetry Overlay.

var _injected_game_state: GameStateBus = null
var _injected_tick_manager: TickManagerBus = null

var grid: TacticalGrid = null
var companion: CompanionController = CompanionController.new()
var enemies: Array[PatrolEnemy] = []

var pinning_enemy_heroine: PatrolEnemy = null
var pinning_enemy_protagonist: PatrolEnemy = null

var show_debug_telemetry: bool = true
var _embrace_tween: Tween = null


func set_system_overrides(gs: GameStateBus, tm: TickManagerBus) -> void:
	_injected_game_state = gs
	_injected_tick_manager = tm
	companion.set_game_state_override(gs)


func _gs() -> GameStateBus:
	if _injected_game_state != null:
		return _injected_game_state
	if is_inside_tree():
		var node: Node = get_tree().root.get_node_or_null("GameState")
		if node is GameStateBus:
			return node as GameStateBus
	return null


func _tm() -> TickManagerBus:
	if _injected_tick_manager != null:
		return _injected_tick_manager
	if is_inside_tree():
		var node: Node = get_tree().root.get_node_or_null("TickManager")
		if node is TickManagerBus:
			return node as TickManagerBus
	return null


func _ready() -> void:
	_setup_sandbox()


func _setup_sandbox() -> void:
	if grid == null:
		grid = TacticalGrid.new()
		grid.name = "TacticalGrid"
		# Center the 21x15 grid (672x480 -> scaled 2x = 1344x960) inside the Left 70% viewport (1344x1080)
		grid.scale = Vector2(2.0, 2.0)
		grid.position = Vector2(0.0, 60.0)
		add_child(grid)
		grid.build_default_sandbox_room()

	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	companion.set_game_state_override(gs)

	grid.protagonist_cell = Vector2i(3, 7)
	grid.protagonist_facing = Vector2.RIGHT
	grid.heroine_cell = Vector2i(2, 7)
	grid.heroine_facing = Vector2.RIGHT

	enemies.clear()
	pinning_enemy_heroine = null
	pinning_enemy_protagonist = null

	# Spawn 2 standard patrol enemies:
	# Enemy 1 patrols near the center pillar & Low_Cover
	var e1 := PatrolEnemy.new(
		&"enemy_01",
		Vector2i(9, 5),
		Vector2.LEFT,
		[Vector2i(9, 5), Vector2i(7, 5), Vector2i(7, 9), Vector2i(9, 9)]
	)
	# Enemy 2 patrols inside the East Wall Camera zone (ideal target for [F] 6-tile Dash-Assassination)
	var e2 := PatrolEnemy.new(
		&"enemy_02",
		Vector2i(14, 5),
		Vector2.DOWN,
		[Vector2i(14, 5), Vector2i(14, 9)]
	)
	enemies.append(e1)
	enemies.append(e2)

	if tm != null:
		if not tm.entity_action_ready.is_connected(_on_entity_action_ready):
			tm.entity_action_ready.connect(_on_entity_action_ready)
		if not tm.combat_tick_completed.is_connected(_on_combat_tick_completed):
			tm.combat_tick_completed.connect(_on_combat_tick_completed)
		if not tm.observation_encounter_finished.is_connected(_on_observation_encounter_finished):
			tm.observation_encounter_finished.connect(_on_observation_encounter_finished)

		tm.register_actor(&"heroine", gs.balance.heroine_move_energy_cost if gs != null else 80)
		for enemy in enemies:
			tm.register_actor(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance if gs != null else null))

	if gs != null and not gs.peak_triggered.is_connected(_on_peak_triggered):
		gs.peak_triggered.connect(_on_peak_triggered)

	refresh_tactical_overlays()


# ==============================================================================
# Player Input & Step-Tick Actions (`WASD`, `Space`, `Ctrl/C`, `E`, `F`, `F1`)
# ==============================================================================

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_telemetry"):
		show_debug_telemetry = not show_debug_telemetry
		queue_redraw()
		return

	if event.is_action_pressed("crouch_toggle"):
		companion.toggle_synchronized_crouch()
		refresh_tactical_overlays()
		return

	if event.is_action_pressed("hold_close"):
		var gs: GameStateBus = _gs()
		var next_hold: bool = not (gs.is_holding_close if gs != null else false)
		toggle_hold_close(next_hold)
		return

	if event.is_action_pressed("dash_strike"):
		try_dash_assassinate_visible_target()
		return

	if event.is_action_pressed("wait_tick"):
		var tm: TickManagerBus = _tm()
		if tm != null:
			tm.request_player_step(false)
			refresh_tactical_overlays()
		return

	var move_delta := Vector2i.ZERO
	if event.is_action_pressed("move_up"):
		move_delta = Vector2i.UP
	elif event.is_action_pressed("move_down"):
		move_delta = Vector2i.DOWN
	elif event.is_action_pressed("move_left"):
		move_delta = Vector2i.LEFT
	elif event.is_action_pressed("move_right"):
		move_delta = Vector2i.RIGHT

	if move_delta != Vector2i.ZERO:
		command_protagonist_move(move_delta)


## Moves the protagonist 1 cardinal tile (`move_delta`), handles doorway cell-swapping
## and `PASSIVE_FOLLOW` leash, and advances 1 `STEP_DRIVEN` tick.
func command_protagonist_move(move_delta: Vector2i) -> bool:
	var tm: TickManagerBus = _tm()
	var gs: GameStateBus = _gs()
	if tm != null and tm.is_protagonist_restrained:
		return false

	var blocked: Dictionary = {}
	for enemy in enemies:
		if enemy.is_active():
			blocked[enemy.cell] = true

	var prev_protag: Vector2i = grid.protagonist_cell
	var prev_heroine: Vector2i = grid.heroine_cell
	var res: Dictionary = companion.resolve_protagonist_step(
		grid, prev_protag, prev_heroine, move_delta, blocked
	)
	if not bool(res["moved"]):
		return false

	grid.protagonist_cell = res["protagonist_cell"]
	grid.protagonist_facing = Vector2(move_delta)
	grid.protagonist_subtile_offset = Vector2.ZERO
	if res["heroine_cell"] != prev_heroine:
		grid.heroine_facing = Vector2( (res["heroine_cell"] as Vector2i) - prev_heroine ).normalized()
	grid.heroine_cell = res["heroine_cell"]
	grid.heroine_subtile_offset = Vector2.ZERO

	# Check contaminated water hazard on protagonist step
	if gs != null and grid.get_tile_type(grid.protagonist_cell) == TacticalGrid.TileType.CONTAMINATED_WATER:
		if gs.crystal_charge > 0.0:
			gs.crystal_is_contaminated = true
			gs.crystal_state_changed.emit(gs.crystal_charge, gs.crystal_is_contaminated)

	if tm != null:
		# Moving while heroine is in OBSERVATION_LOOP exits observation so player can rescue her
		tm.request_player_step(true)

	refresh_tactical_overlays()
	return true


## Toggles `[Hold Her Close / Suppress Aura]` (`[E]`) with a 0.2s `12px` sub-tile embrace offset tween.
func toggle_hold_close(enabled: bool) -> bool:
	var offset: Vector2 = companion.set_hold_close(
		enabled, grid, grid.protagonist_cell, grid.heroine_cell
	)
	var gs: GameStateBus = _gs()
	var active: bool = gs.is_holding_close if gs != null else false

	if is_inside_tree():
		if _embrace_tween != null and _embrace_tween.is_valid():
			_embrace_tween.kill()
		_embrace_tween = create_tween()
		_embrace_tween.tween_property(grid, "protagonist_subtile_offset", offset, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		grid.protagonist_subtile_offset = offset

	refresh_tactical_overlays()
	return active


## Executes `[F]` 6-tile Illuminated Dash-Assassination on the best valid target in range.
func try_dash_assassinate_visible_target() -> bool:
	var target_enemy: PatrolEnemy = _find_dash_target_enemy()
	if target_enemy == null:
		return false

	var ok: bool = companion.execute_dash_strike(
		grid,
		grid.heroine_cell,
		target_enemy.cell,
		target_enemy.is_alerted(),
		not target_enemy.is_active()
	)
	if not ok:
		return false

	var dir := Vector2(target_enemy.cell - grid.heroine_cell)
	if dir.length_squared() > 0.01:
		grid.heroine_facing = dir.normalized()
	grid.heroine_cell = target_enemy.cell
	target_enemy.incapacitate()

	var tm: TickManagerBus = _tm()
	if tm != null:
		tm.request_player_step(true)

	refresh_tactical_overlays()
	return true


func _find_dash_target_enemy() -> PatrolEnemy:
	for enemy in enemies:
		if companion.can_execute_dash_strike(
			grid,
			grid.heroine_cell,
			enemy.cell,
			enemy.is_alerted(),
			not enemy.is_active()
		):
			return enemy
	return null


# ==============================================================================
# Combat Tick & AI Resolution (`PATROL` -> `SCENT_DRIFT` -> `SUSPICIOUS` -> `ALERT` -> `PINNING`)
# ==============================================================================

func _on_entity_action_ready(actor_id: StringName, _remaining_energy: int) -> void:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()

	if actor_id == &"heroine":
		if tm != null and tm.current_mode == TickManagerBus.TickMode.RESCUE_AUTO_TICK:
			# Charge along shortest AStarGrid2D path to free restrained protagonist!
			grid.heroine_cell = companion.step_heroine_rescue_toward_protagonist(
				grid, grid.heroine_cell, grid.protagonist_cell
			)
			if grid.grid_distance(grid.heroine_cell, grid.protagonist_cell) <= 1.5:
				if pinning_enemy_protagonist != null:
					pinning_enemy_protagonist.incapacitate()
					pinning_enemy_protagonist = null
				tm.set_protagonist_restrained(false)
		return

	# Enemy actor step
	for enemy in enemies:
		if enemy.enemy_id == actor_id and enemy.is_active():
			var aura_suppressed: bool = (gs != null and gs.aura_scent_radius <= 0.01)
			enemy.execute_tick_action(grid, grid.protagonist_cell, grid.heroine_cell, aura_suppressed)
			_check_enemy_pin_or_melee(enemy)
			if tm != null and gs != null:
				tm.set_actor_energy_cost(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance))


func _on_combat_tick_completed(tick_index: int) -> void:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	grid.decay_fog_echo_pings()

	# 1. Stage 1 Detection: Mana Scent Ring Pulse every 3 ticks
	var pulse_interval: int = gs.balance.aura_pulse_interval_ticks if gs != null else 3
	if pulse_interval > 0 and (tick_index % pulse_interval == 0):
		var radius: float = gs.aura_scent_radius if gs != null else 3.5
		for enemy in enemies:
			if enemy.receive_mana_scent_pulse(grid, grid.heroine_cell, radius) and tm != null and gs != null:
				tm.set_actor_energy_cost(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance))

	# 2. Stage 2 Detection: 145° Vision Cones (`?` 1-tick freeze -> `!` Alert Broadcast across 8 tiles)
	var is_crouching: bool = gs.is_crouching if gs != null else false
	var v_range: float = gs.balance.enemy_vision_tiles if gs != null else 5.0
	var v_angle: float = gs.balance.vision_cone_angle_deg if gs != null else 145.0
	var alert_broadcast_range: float = gs.balance.enemy_alert_broadcast_tiles if gs != null else 8.0

	for enemy in enemies:
		var v_res: Dictionary = enemy.evaluate_vision(
			grid, grid.protagonist_cell, grid.heroine_cell, is_crouching, v_range, v_angle
		)
		if bool(v_res.get("transitioned_to_alert", false)):
			var target_c: Vector2i = v_res.get("target_cell", grid.heroine_cell)
			_broadcast_enemy_alert(enemy, target_c, alert_broadcast_range)
		if tm != null and gs != null:
			tm.set_actor_energy_cost(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance))

	# 3. Check adjacent pins or melee self-defense
	for enemy in enemies:
		if enemy.is_active():
			_check_enemy_pin_or_melee(enemy)

	refresh_tactical_overlays()


func _broadcast_enemy_alert(source_enemy: PatrolEnemy, target_cell: Vector2i, radius_tiles: float) -> void:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	for other in enemies:
		if other == source_enemy or not other.is_active():
			continue
		if grid.grid_distance(source_enemy.cell, other.cell) <= radius_tiles + 0.01:
			if other.state != PatrolEnemy.State.PINNING_HEROINE and other.state != PatrolEnemy.State.PINNING_PROTAGONIST:
				other.state = PatrolEnemy.State.ALERT
				other.investigate_target_cell = target_cell
				if tm != null and gs != null:
					tm.set_actor_energy_cost(other.enemy_id, other.get_action_energy_cost(gs.balance))


func _check_enemy_pin_or_melee(enemy: PatrolEnemy) -> void:
	if not enemy.is_active():
		return
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()

	var melee_range: float = gs.balance.companion_melee_defense_tiles if gs != null else 1.5

	# Check contact with heroine
	if grid.grid_distance(enemy.cell, grid.heroine_cell) <= melee_range + 0.01:
		if enemy.state != PatrolEnemy.State.PINNING_HEROINE:
			# If heroine is depleted (`TIER_0_DEPLETED` / `recovery_cooldown > 0`) or enemy is ALERT,
			# enemy pins the heroine and initiates hands-free `OBSERVATION_LOOP`!
			enemy.state = PatrolEnemy.State.PINNING_HEROINE
			enemy.cell = grid.heroine_cell
			pinning_enemy_heroine = enemy
			if tm != null:
				tm.start_observation_loop(3)
		return

	# Check contact with protagonist
	if grid.grid_distance(enemy.cell, grid.protagonist_cell) <= 1.05:
		if enemy.state != PatrolEnemy.State.PINNING_PROTAGONIST:
			enemy.state = PatrolEnemy.State.PINNING_PROTAGONIST
			enemy.cell = grid.protagonist_cell
			pinning_enemy_protagonist = enemy
			if tm != null:
				tm.set_protagonist_restrained(true)


## Zero Knockback at Peak Rule:
## Incapacitates ONLY the 1 enemy currently pinning the heroine (`pinning_enemy_heroine`),
## leaving any 2nd adjacent enemy untouched so it can immediately initiate a follow-up encounter
## during `recovery_cooldown`!
func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	if pinning_enemy_heroine != null and pinning_enemy_heroine.is_active():
		pinning_enemy_heroine.incapacitate()
		pinning_enemy_heroine = null
	refresh_tactical_overlays()


func _on_observation_encounter_finished(_resolved_via_peak: bool) -> void:
	if pinning_enemy_heroine != null and not pinning_enemy_heroine.is_active():
		pinning_enemy_heroine = null

	# If a 2nd active enemy is already adjacent while heroine is in `recovery_cooldown`,
	# it immediately chains a follow-up encounter (Zero Knockback rule)!
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	if gs != null and gs.recovery_cooldown > 0:
		for enemy in enemies:
			if enemy.is_active() and grid.grid_distance(enemy.cell, grid.heroine_cell) <= 1.5:
				enemy.state = PatrolEnemy.State.PINNING_HEROINE
				enemy.cell = grid.heroine_cell
				pinning_enemy_heroine = enemy
				if tm != null:
					tm.start_observation_loop(3)
				break
	refresh_tactical_overlays()


# ==============================================================================
# Tactical Overlay Synchronization & Entity Graybox Token Rendering
# ==============================================================================

func refresh_tactical_overlays() -> void:
	if grid == null:
		return
	var gs: GameStateBus = _gs()
	var is_crouching: bool = gs.is_crouching if gs != null else false
	var cone_deg: float = gs.balance.vision_cone_angle_deg if gs != null else 145.0
	var p_range: float = (
		(gs.balance.player_vision_crouching_tiles if is_crouching else gs.balance.player_vision_standing_tiles)
		if gs != null
		else (3.5 if is_crouching else 6.0)
	)
	var e_range: float = gs.balance.enemy_vision_tiles if gs != null else 5.0

	# 1. Compute friendly player vision cells
	grid.player_lit_cells.clear()
	var p_cells: Array[Vector2i] = grid.compute_cone_cells(
		grid.protagonist_cell, grid.protagonist_facing, p_range, cone_deg, is_crouching
	)
	for c in p_cells:
		grid.player_lit_cells[c] = true

	# 2. Compute enemy Red watched borders & 3-tick Camera Patrol Intention Arrows
	# Strict Unlit Fog vs. Camera Patrol-Arrow Foresight (Section 5.2):
	# Enemy cones are only visible if the enemy is inside player sight OR inside a Camera cone,
	# and 3-tick patrol intention arrows are revealed whenever the enemy is inside Camera coverage!
	grid.watched_enemy_cells.clear()
	grid.intent_arrows.clear()
	for enemy in enemies:
		if not enemy.is_active():
			continue
		var in_cam: bool = grid.is_cell_camera_lit(enemy.cell)
		var in_player_sight: bool = grid.player_lit_cells.has(enemy.cell)
		if in_cam or in_player_sight:
			var e_cone: Array[Vector2i] = grid.compute_cone_cells(
				enemy.cell, enemy.facing, e_range, cone_deg, false
			)
			for ec in e_cone:
				grid.watched_enemy_cells[ec] = true
		if in_cam:
			var preview: Array[Vector2i] = enemy.get_intent_preview_cells(grid, 3)
			if preview.size() >= 2:
				grid.intent_arrows.append({
					"path": preview,
					"color": Color("#FF9E00"),
				})

	# 3. Update Dash target reticle (`[F]`)
	var dash_enemy: PatrolEnemy = _find_dash_target_enemy()
	grid.dash_target_cell = dash_enemy.cell if dash_enemy != null else Vector2i(-1, -1)

	# 4. Update 45% Pillar Opacity Fading when units or Red borders are behind a pillar
	var occupied: Array[Vector2i] = [grid.protagonist_cell, grid.heroine_cell]
	for enemy in enemies:
		if enemy.is_active():
			occupied.append(enemy.cell)
	grid.update_pillar_occlusion(occupied)

	grid.queue_redraw()
	queue_redraw()


func _draw() -> void:
	if grid == null:
		return
	var font: Font = ThemeDB.fallback_font
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	var is_crouching: bool = gs.is_crouching if gs != null else false

	# Draw entities in screen space matching `grid.scale` and `grid.position`
	var g_scale: Vector2 = grid.scale
	var g_pos: Vector2 = grid.position

	# 1. Draw Enemies (if visible in player sight, camera sight, or debug mode)
	for enemy in enemies:
		var e_world: Vector2 = g_pos + grid.cell_to_world_center(enemy.cell) * g_scale
		var e_col := Color("#FF2A3C") if enemy.is_active() else Color(0.45, 0.45, 0.5, 0.5)
		if enemy.state == PatrolEnemy.State.SCENT_DRIFT:
			e_col = Color("#D500F9")
		elif enemy.state == PatrolEnemy.State.SUSPICIOUS:
			e_col = Color("#FFD166")
		draw_rect(Rect2(e_world - Vector2(18, 18), Vector2(36, 36)), e_col, true)
		draw_line(e_world, e_world + enemy.facing * 22.0, Color.WHITE, 2.5)
		var badge: String = enemy.get_status_badge()
		if font != null and not badge.is_empty():
			draw_string(font, e_world + Vector2(-8, -22), badge, HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color.WHITE)

	# 2. Draw Heroine Token (Cyan/Magenta tier-colored circle + Outfit Tier label)
	var h_world: Vector2 = g_pos + (grid.cell_to_world_center(grid.heroine_cell) + grid.heroine_subtile_offset) * g_scale
	var h_col := Color("#00E5FF") if (gs == null or gs.recovery_cooldown <= 0) else Color("#D500F9")
	draw_circle(h_world, 16.0 if not is_crouching else 13.0, h_col)
	draw_line(h_world, h_world + grid.heroine_facing * 20.0, Color.WHITE, 2.0)
	if font != null and gs != null:
		var tier_label: String = "T%d" % int(gs.outfit_integrity_tier)
		draw_string(font, h_world + Vector2(-10, 5), tier_label, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color("#161822"))

	# 3. Draw Protagonist Token (Blue/Teal square + Blue `[Hidden]` shield when crouching behind Low_Cover)
	var p_world: Vector2 = g_pos + (grid.cell_to_world_center(grid.protagonist_cell) + grid.protagonist_subtile_offset) * g_scale
	var p_size: float = 30.0 if not is_crouching else 24.0
	draw_rect(Rect2(p_world - Vector2(p_size * 0.5, p_size * 0.5), Vector2(p_size, p_size)), Color("#4EA8DE"), true)
	draw_line(p_world, p_world + grid.protagonist_facing * 20.0, Color.WHITE, 2.0)
	if is_crouching and grid.is_adjacent_to_low_cover(grid.protagonist_cell) and font != null:
		draw_string(font, p_world + Vector2(-22, -20), "[Hidden]", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#00E5FF"))

	# 4. Draw Right 30% Placeholder Dock Frame (`x = 1344..1920`) & F1 Developer Telemetry Overlay
	var dock_rect := Rect2(1344.0, 0.0, 576.0, 1080.0)
	draw_rect(dock_rect, Color("#181824"), true)
	draw_rect(dock_rect.grow(-2.0), Color("#4A4E69"), false, 2.0)

	if show_debug_telemetry and font != null and gs != null and tm != null:
		var lines: Array[String] = [
			"=== KLEI STEALTH SANDBOX (F1 TELEMETRY) ===",
			"Tick: %d | Mode: %s" % [tm.combat_tick_count, TickManagerBus.TickMode.keys()[tm.current_mode]],
			"Mana Total: %.1f / %.1f | Usable (Current): %.1f" % [gs.mana_total, gs.mana_max, gs.mana_current],
			"Instability: %.1f%% | Outfit Tier: %s" % [
				gs.instability_gauge,
				GameStateBus.OutfitIntegrityTier.keys()[gs.outfit_integrity_tier]
			],
			"Aura Scent Radius: %.2f tiles | Recovery CD: %d" % [gs.aura_scent_radius, gs.recovery_cooldown],
			"Crouching [Ctrl/C]: %s | Hold Close [E]: %s" % [str(gs.is_crouching), str(gs.is_holding_close)],
			"Heroine Dash CD [F]: %d ticks | Crystal Flicker: %.1f Hz" % [gs.heroine_dash_cd, gs.get_crystal_flicker_hz()],
			"Protagonist: %s | Heroine: %s" % [str(grid.protagonist_cell), str(grid.heroine_cell)],
			"Controls: [WASD] Move | [Space] Wait/Next | [C] Crouch | [E] Hold Close | [F] Dash-Strike",
		]
		var y_off: float = 40.0
		for line in lines:
			draw_string(font, Vector2(1368.0, y_off), line, HORIZONTAL_ALIGNMENT_LEFT, 530, 15, Color("#F2E9E4"))
			y_off += 28.0

