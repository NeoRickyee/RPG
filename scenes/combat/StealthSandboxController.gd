class_name StealthSandboxController
extends Node2D
## Playable Klei (*Invisible, Inc.*) Graybox Stealth Sandbox Controller (Phase 2).
## Coordinates `TacticalGrid`, `CompanionController`, `PatrolEnemy` squad,
## Unified Y-Sorted Orthogonal 3/4 Top-Down Prop & Pawn Rendering (using the Post-Apoc Office & Bathroom packs),
## sub-tile offset tweens (`12px` embrace / lunge), and `F1` Developer Telemetry Overlay.

## Authoring layers (children of this node) painted with `stealth_room_tileset.tres`, applied in this order.
const ROOM_LAYER_NAMES: Array[StringName] = [&"GroundLayer", &"PropsLayer"]

## Optional child node holding multi-cell `RoomProp` scenes (tall cabinets, tables, chair rows); see `docs/tech/room-authoring.md`.
const PROP_CONTAINER_NAME: StringName = &"Props"
const WALL_CUTAWAY_SHADER: Shader = preload("res://shaders/wall_cutaway.gdshader")

## Wall camera mounts (cells) for painted rooms; each lights `wall_camera_radius_tiles` around it.
@export var wall_camera_cells: Array[Vector2i] = [Vector2i(14, 1)]
## Resonance Crystal charge the protagonist carries into the sandbox (`[1]` hands or throws it to the heroine).
@export var start_crystal_charge: float = 100.0

var _injected_game_state: GameStateBus = null
var _injected_tick_manager: TickManagerBus = null
var _wall_cutaway_material: ShaderMaterial = null

var grid: TacticalGrid = null
var companion: CompanionController = CompanionController.new()
var enemies: Array[PatrolEnemy] = []

var pinning_enemy_heroine: PatrolEnemy = null
var pinning_enemy_protagonist: PatrolEnemy = null
## Enemy locked in a Hard Fight with the heroine after she self-unpinned, and ticks left until it drops.
var hard_fight_enemy: PatrolEnemy = null
var hard_fight_ticks_remaining: int = 0

var show_debug_telemetry: bool = false
var _embrace_tween: Tween = null
var _heroine_stepped_with_protagonist_this_turn: bool = false
var _heroine_steps_this_tick: int = 0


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
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _wall_cutaway_material == null and WALL_CUTAWAY_SHADER != null:
		_wall_cutaway_material = ShaderMaterial.new()
		_wall_cutaway_material.shader = WALL_CUTAWAY_SHADER
		material = _wall_cutaway_material
	_setup_sandbox()


func _process(_delta: float) -> void:
	queue_redraw()


## Builds the room from the `GroundLayer` / `PropsLayer` TileMapLayer children painted in the editor
## (palette: `res://assets/tilesets/stealth_room_tileset.tres`). Returns `false` when no layers are painted,
## in which case the caller falls back to the code-built default room.
func _load_painted_room() -> bool:
	var layers: Array[TileMapLayer] = []
	for layer_name in ROOM_LAYER_NAMES:
		var layer := get_node_or_null(NodePath(layer_name)) as TileMapLayer
		if layer != null:
			layers.append(layer)
	var props: Array[RoomProp] = []
	var prop_container := get_node_or_null(NodePath(PROP_CONTAINER_NAME)) as Node2D
	if prop_container != null:
		_collect_room_props(prop_container, props)
	if (layers.is_empty() and props.is_empty()) or not grid.load_from_tile_map_layers(layers, props):
		return false
	for layer in layers:
		layer.visible = false # Authoring-only art; the grid renders the room with lighting and Y-sorting
	if prop_container != null:
		prop_container.visible = false # Authoring-only previews; props are drawn Y-sorted by the grid renderer
	for camera_cell in wall_camera_cells:
		grid.add_wall_camera(camera_cell, _wall_camera_radius())
	return true


func _collect_room_props(parent: Node, out: Array[RoomProp]) -> void:
	for child in parent.get_children():
		if child is RoomProp:
			out.append(child as RoomProp)
		_collect_room_props(child, out)


func _wall_camera_radius() -> float:
	var gs: GameStateBus = _gs()
	return gs.balance.wall_camera_radius_tiles if gs != null else 7.0


func _setup_sandbox() -> void:
	if grid == null:
		grid = TacticalGrid.new()
		grid.name = "TacticalGrid"
		# Position the 21x15 grid (672x480 -> scaled 2x = 1344x960) inside the Left 70% viewport (1344x1080)
		# with 84px top margin so the North wall's 2-tile face + `(2, 0)` top border sits cleanly inside the frame.
		grid.scale = Vector2(2.0, 2.0)
		grid.position = Vector2(0.0, 84.0)
		grid.z_index = -1
		add_child(grid)
		if not _load_painted_room():
			grid.build_default_sandbox_room()

	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	companion.set_game_state_override(gs)

	grid.protagonist_cell = Vector2i(3, 7)
	grid.protagonist_facing = Vector2.RIGHT
	grid.heroine_cell = Vector2i(2, 7)
	grid.heroine_facing = Vector2.RIGHT
	companion.heroine_watch_facing = Vector2.RIGHT
	companion.is_glancing_at_protagonist = false
	companion.last_mode_feedback = "PASSIVE_FOLLOW"

	if gs != null:
		gs.crystal_charge = start_crystal_charge
		gs.crystal_state_changed.emit(gs.crystal_charge, gs.crystal_is_contaminated)

	enemies.clear()
	pinning_enemy_heroine = null
	pinning_enemy_protagonist = null
	hard_fight_enemy = null
	hard_fight_ticks_remaining = 0
	_heroine_stepped_with_protagonist_this_turn = false
	_heroine_steps_this_tick = 0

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
		tm.set_protagonist_restrained(false)
		if not tm.combat_tick_started.is_connected(_on_combat_tick_started):
			tm.combat_tick_started.connect(_on_combat_tick_started)
		if not tm.entity_action_ready.is_connected(_on_entity_action_ready):
			tm.entity_action_ready.connect(_on_entity_action_ready)
		if not tm.combat_tick_completed.is_connected(_on_combat_tick_completed):
			tm.combat_tick_completed.connect(_on_combat_tick_completed)
		if not tm.observation_encounter_finished.is_connected(_on_observation_encounter_finished):
			tm.observation_encounter_finished.connect(_on_observation_encounter_finished)

		tm.register_actor(&"heroine", companion.get_heroine_move_energy_cost())
		for enemy in enemies:
			tm.register_actor(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance if gs != null else null))

	if gs != null and not gs.peak_triggered.is_connected(_on_peak_triggered):
		gs.peak_triggered.connect(_on_peak_triggered)

	refresh_tactical_overlays()


# ==============================================================================
# Player Input & Step-Tick Actions (`WASD`, `Space`, `Ctrl/C`, `Q`, `E`, `F`, `F1`)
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

	if event.is_action_pressed("stance_toggle"):
		toggle_heroine_mode()
		return

	if event.is_action_pressed("hold_close"):
		var gs: GameStateBus = _gs()
		var next_hold: bool = not (gs.is_holding_close if gs != null else false)
		toggle_hold_close(next_hold)
		return

	if event.is_action_pressed("dash_strike"):
		try_dash_assassinate_visible_target()
		return

	if event.is_action_pressed("item_slot_1"):
		try_use_crystal()
		return

	if event.is_action_pressed("wait_tick"):
		var tm: TickManagerBus = _tm()
		if tm != null:
			_heroine_stepped_with_protagonist_this_turn = false
			tm.request_player_step(false, 1)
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


func toggle_heroine_mode() -> bool:
	var tm: TickManagerBus = _tm()
	var is_pinned: bool = tm != null and tm.is_heroine_pinned
	var res: Dictionary = companion.try_toggle_heroine_mode(
		grid,
		grid.protagonist_cell,
		grid.heroine_cell,
		grid.heroine_facing,
		is_pinned
	)
	if tm != null:
		tm.set_actor_energy_cost(&"heroine", companion.get_heroine_move_energy_cost())
	refresh_tactical_overlays()
	return bool(res.get("changed", false))


func command_protagonist_move(move_delta: Vector2i) -> bool:
	var tm: TickManagerBus = _tm()
	var gs: GameStateBus = _gs()
	if tm != null and tm.is_protagonist_restrained:
		return false

	var is_heroine_pinned: bool = (tm != null and tm.is_heroine_pinned) or (pinning_enemy_heroine != null and pinning_enemy_heroine.is_active())
	var is_heroine_anchored: bool = is_heroine_pinned or is_heroine_in_hard_fight()
	var target_cell: Vector2i = grid.protagonist_cell + move_delta

	var blocked: Dictionary = {}
	for enemy in enemies:
		if enemy.is_active():
			blocked[enemy.cell] = true

	var prev_protag: Vector2i = grid.protagonist_cell
	var prev_heroine: Vector2i = grid.heroine_cell
	var res: Dictionary = companion.resolve_protagonist_step(
		grid, prev_protag, prev_heroine, move_delta, blocked, is_heroine_anchored
	)
	if not bool(res["moved"]):
		return false

	grid.protagonist_cell = res["protagonist_cell"]
	grid.protagonist_facing = Vector2(move_delta)
	grid.protagonist_subtile_offset = Vector2.ZERO
	if res["heroine_cell"] != prev_heroine:
		grid.heroine_facing = Vector2((res["heroine_cell"] as Vector2i) - prev_heroine).normalized()
		companion.heroine_watch_facing = grid.heroine_facing
	grid.heroine_cell = res["heroine_cell"]
	grid.heroine_subtile_offset = Vector2.ZERO

	_heroine_stepped_with_protagonist_this_turn = bool(res.get("heroine_stepped_with_player", false))

	if gs != null and grid.get_tile_type(grid.protagonist_cell) == TacticalGrid.TileType.CONTAMINATED_WATER:
		if gs.crystal_charge > 0.0:
			gs.crystal_is_contaminated = true
			gs.crystal_state_changed.emit(gs.crystal_charge, gs.crystal_is_contaminated)

	# Crouching scales the tick count per step by x2 (`200 Energy / 100 = 2 ticks` per 1-tile crouched step),
	# so the crouched player moves at 0.5 tiles/tick relative to patrolling enemies!
	var ticks_for_step: int = 1
	if gs != null and gs.is_crouching:
		ticks_for_step = maxi(
			1,
			int(roundf(float(gs.balance.protagonist_crouch_energy_cost) / float(maxi(1, gs.balance.base_tick_energy_threshold))))
		)

	if tm != null:
		# Walking while the heroine is pinned does NOT cancel the pin (`interrupt = false`);
		# each step advances combat ticks, so pin instability keeps rising toward Peak.
		if tm.current_mode == TickManagerBus.TickMode.OBSERVATION_LOOP:
			tm.advance_ticks_while_pinned(ticks_for_step)
		else:
			tm.request_player_step(false, ticks_for_step)

	_heroine_stepped_with_protagonist_this_turn = false
	refresh_tactical_overlays()
	return true


func toggle_hold_close(enabled: bool) -> bool:
	var tm: TickManagerBus = _tm()
	if tm != null and tm.is_heroine_pinned:
		return false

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


func try_dash_assassinate_visible_target() -> bool:
	var tm: TickManagerBus = _tm()
	if tm != null and tm.is_heroine_pinned:
		return false

	var target_enemy: PatrolEnemy = _find_dash_target_enemy()
	if target_enemy == null:
		return false

	var ok: bool = companion.execute_dash_strike(
		grid,
		grid.heroine_cell,
		target_enemy.cell,
		target_enemy.is_alerted(),
		not target_enemy.is_active(),
		tm != null and tm.is_heroine_pinned
	)
	if not ok:
		return false

	var dir := Vector2(target_enemy.cell - grid.heroine_cell)
	if dir.length_squared() > 0.01:
		grid.heroine_facing = dir.normalized()
		companion.heroine_watch_facing = grid.heroine_facing
	grid.heroine_cell = target_enemy.cell
	target_enemy.incapacitate()

	# Prevent the heroine from immediately walking away on the exact same tick as her Dash-Assassination
	_heroine_stepped_with_protagonist_this_turn = true
	if tm != null:
		tm.request_player_step(false, 1)
	_heroine_stepped_with_protagonist_this_turn = false

	refresh_tactical_overlays()
	return true


func _find_dash_target_enemy() -> PatrolEnemy:
	var tm: TickManagerBus = _tm()
	var is_pinned: bool = tm != null and tm.is_heroine_pinned
	for enemy in enemies:
		if companion.can_execute_dash_strike(
			grid,
			grid.heroine_cell,
			enemy.cell,
			enemy.is_alerted(),
			not enemy.is_active(),
			is_pinned
		):
			return enemy
	return null


# ==============================================================================
# Combat Tick & AI Resolution
# ==============================================================================

func _on_combat_tick_started(_tick_index: int) -> void:
	_heroine_steps_this_tick = 0


func _get_all_enemy_vision_cells() -> Dictionary:
	var danger_cells: Dictionary = grid.watched_enemy_cells.duplicate() if grid != null else {}
	if grid == null:
		return danger_cells
	var gs: GameStateBus = _gs()
	var e_range: float = gs.balance.enemy_vision_tiles if gs != null else 5.0
	var cone_deg: float = gs.balance.vision_cone_angle_deg if gs != null else 145.0
	for enemy in enemies:
		if not enemy.is_active():
			continue
		if enemy.state == PatrolEnemy.State.PINNING_HEROINE or enemy.state == PatrolEnemy.State.PINNING_PROTAGONIST:
			continue
		var cells: Array[Vector2i] = grid.compute_cone_cells(enemy.cell, enemy.facing, e_range, cone_deg, false)
		for c in cells:
			danger_cells[c] = true
	return danger_cells


func _on_entity_action_ready(actor_id: StringName, _remaining_energy: int) -> void:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	var is_heroine_pinned: bool = (tm != null and tm.is_heroine_pinned) or (pinning_enemy_heroine != null and pinning_enemy_heroine.is_active())

	if actor_id == &"heroine":
		if _heroine_stepped_with_protagonist_this_turn:
			if tm != null:
				tm.set_actor_energy(&"heroine", 0)
			return

		if tm != null and tm.current_mode == TickManagerBus.TickMode.RESCUE_AUTO_TICK:
			var prev_h: Vector2i = grid.heroine_cell
			grid.heroine_cell = companion.step_heroine_rescue_toward_protagonist(
				grid, grid.heroine_cell, grid.protagonist_cell
			)
			if grid.heroine_cell != prev_h:
				grid.heroine_facing = Vector2(grid.heroine_cell - prev_h).normalized()
			if grid.grid_distance(grid.heroine_cell, grid.protagonist_cell) <= 1.5:
				if pinning_enemy_protagonist != null:
					pinning_enemy_protagonist.incapacitate()
					pinning_enemy_protagonist = null
				tm.set_protagonist_restrained(false)
			return

		# When separated in `PASSIVE_FOLLOW` (e.g. after `[F]` Dash-Assassination, after recovering from a pin,
		# or after switching mode back to `PASSIVE_FOLLOW`), each `80-Energy` action (`1.25 tiles/tick`)
		# advances the heroine 1 cardinal tile along `AStarGrid2D` toward the protagonist
		# (with an automatic 2nd-step vision-cone brake so she never stumbles 2 tiles into an enemy cone)!
		if not is_heroine_pinned and not is_heroine_in_hard_fight() and (gs == null or gs.recovery_cooldown <= 0):
			if gs == null or gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW:
				if grid.manhattan_distance(grid.protagonist_cell, grid.heroine_cell) > 1:
					var blocked: Dictionary = {}
					for e in enemies:
						if e.is_active():
							blocked[e.cell] = true
					var danger_cones: Dictionary = _get_all_enemy_vision_cells()
					var prev_cell: Vector2i = grid.heroine_cell
					var next_cell: Vector2i = companion.step_heroine_follow_ai(
						grid,
						prev_cell,
						grid.protagonist_cell,
						blocked,
						is_heroine_pinned,
						danger_cones,
						_heroine_steps_this_tick,
						true
					)
					if next_cell != prev_cell:
						grid.heroine_cell = next_cell
						grid.heroine_facing = Vector2(next_cell - prev_cell).normalized()
						companion.heroine_watch_facing = grid.heroine_facing
						_heroine_steps_this_tick += 1
						if grid.manhattan_distance(grid.protagonist_cell, grid.heroine_cell) <= 1 and tm != null:
							tm.set_actor_energy(&"heroine", 0)
					elif _heroine_steps_this_tick >= 1 and tm != null:
						# Braked before 2nd step (e.g. at vision cone edge): clear leftover energy
						tm.set_actor_energy(&"heroine", 0)
					return

		# When not actively separated & regrouping, keep accumulated energy at 0 so the 1,1,1,2 cadence
		# always starts predictably from 0 when she becomes separated.
		if tm != null:
			tm.set_actor_energy(&"heroine", 0)
		return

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
	_advance_hard_fight()
	if tm != null:
		tm.set_actor_energy_cost(&"heroine", companion.get_heroine_move_energy_cost())

	var is_heroine_pinned: bool = (tm != null and tm.is_heroine_pinned) or (pinning_enemy_heroine != null and pinning_enemy_heroine.is_active())

	# Update heroine's periodic Line-of-Sight glance toward the protagonist when operating separately
	grid.heroine_facing = companion.evaluate_periodic_glance_facing(
		grid,
		grid.protagonist_cell,
		grid.heroine_cell,
		grid.heroine_facing,
		tick_index,
		is_heroine_pinned
	)

	var pulse_interval: int = gs.balance.aura_pulse_interval_ticks if gs != null else 3
	if pulse_interval > 0 and (tick_index % pulse_interval == 0):
		var radius: float = gs.aura_scent_radius if gs != null else 3.5
		for enemy in enemies:
			if enemy.receive_mana_scent_pulse(grid, grid.heroine_cell, radius) and tm != null and gs != null:
				tm.set_actor_energy_cost(enemy.enemy_id, enemy.get_action_energy_cost(gs.balance))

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
	if enemy.state != PatrolEnemy.State.ALERT:
		# Only fully ALERT (!) enemies can initiate a pin during normal tick resolution
		# (unalerted PATROL, SCENT_DRIFT, and 1-tick `?` SUSPICIOUS enemies must never insta-pin).
		return

	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()

	# Pin triggers when an ALERT enemy steps onto or cardinal-adjacent (`manhattan_distance <= 1`) to the heroine.
	# Standard patrol enemies target and pin ONLY the heroine (never triggering `RESCUE_AUTO_TICK` on the protagonist).
	if grid.manhattan_distance(enemy.cell, grid.heroine_cell) <= 1:
		if pinning_enemy_heroine == null or not pinning_enemy_heroine.is_active():
			# A new pin interrupts any Hard Fight in progress (the fought enemy resumes its chase).
			_interrupt_hard_fight()
			enemy.state = PatrolEnemy.State.PINNING_HEROINE
			enemy.cell = grid.heroine_cell
			pinning_enemy_heroine = enemy
			if gs != null:
				gs.is_holding_close = false
				gs._recalculate_invariant_and_telemetry()
			if tm != null and not tm.is_heroine_pinned:
				tm.start_observation_loop()


func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	# Pin resolution is owned by TickManager (`PinResolution.PEAK` -> `_on_observation_encounter_finished`).
	refresh_tactical_overlays()


func _on_observation_encounter_finished(resolution: TickManagerBus.PinResolution) -> void:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	var pinner: PatrolEnemy = pinning_enemy_heroine
	pinning_enemy_heroine = null

	match resolution:
		TickManagerBus.PinResolution.PEAK:
			# Zero knockback: the Peak discharge incapacitates only the enemy that was pinning her.
			if pinner != null and pinner.is_active():
				pinner.incapacitate()
			# During recovery_cooldown (TIER_0) an adjacent enemy can immediately start a follow-up pin.
			if gs != null and gs.recovery_cooldown > 0:
				for enemy in enemies:
					if enemy.is_active() and grid.grid_distance(enemy.cell, grid.heroine_cell) <= 1.5:
						enemy.state = PatrolEnemy.State.PINNING_HEROINE
						enemy.cell = grid.heroine_cell
						pinning_enemy_heroine = enemy
						if tm != null:
							tm.start_observation_loop()
						break
		TickManagerBus.PinResolution.SELF_UNPIN:
			# She shoved the attacker off: it is locked into a Hard Fight she wins on her own,
			# unless another alerted enemy reaches her first.
			if pinner != null and pinner.is_active():
				pinner.state = PatrolEnemy.State.HARD_FIGHT
				hard_fight_enemy = pinner
				# Low damage while weakened stretches the fight (mechanical, not a special rule).
				var base_ticks: int = gs.balance.hard_fight_ticks if gs != null else 3
				var dmg: float = gs.get_heroine_damage_multiplier() if gs != null else 1.0
				hard_fight_ticks_remaining = maxi(1, int(ceilf(float(base_ticks) / maxf(dmg, 0.05))))
	refresh_tactical_overlays()


## `[1]` Resonance Crystal: hand it over (adjacent) or throw it (within `crystal_throw_range_tiles`, clear line of
## sight). The charge flows into her mana; if that lifts her back to TIER_3 she breaks a pin herself. It is the
## protagonist's only way to help a pinned heroine. Uses 1 combat tick like any item.
func try_use_crystal() -> bool:
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	if gs == null or (gs.crystal_charge <= 0.0 and not gs.crystal_is_contaminated):
		return false
	if tm != null and tm.is_protagonist_restrained:
		return false
	var dist: float = grid.grid_distance(grid.protagonist_cell, grid.heroine_cell)
	var in_hand_off_range: bool = dist <= gs.balance.crystal_contact_max_distance_tiles + 0.01
	var in_throw_range: bool = (
		dist <= gs.balance.crystal_throw_range_tiles + 0.01
		and grid.has_line_of_sight(grid.protagonist_cell, grid.heroine_cell, gs.is_crouching, gs.is_crouching)
	)
	if not in_hand_off_range and not in_throw_range:
		return false
	if not gs.try_absorb_crystal(0.0):
		return false
	if tm != null:
		tm.try_self_unpin_now()
		tm.request_player_step(false, 1)
	refresh_tactical_overlays()
	return true


func is_heroine_in_hard_fight() -> bool:
	return hard_fight_enemy != null and hard_fight_enemy.is_active() and hard_fight_enemy.state == PatrolEnemy.State.HARD_FIGHT


func _advance_hard_fight() -> void:
	if not is_heroine_in_hard_fight():
		hard_fight_enemy = null
		hard_fight_ticks_remaining = 0
		return
	hard_fight_ticks_remaining -= 1
	if hard_fight_ticks_remaining <= 0:
		hard_fight_enemy.incapacitate()
		hard_fight_enemy = null
		hard_fight_ticks_remaining = 0


func _interrupt_hard_fight() -> void:
	if is_heroine_in_hard_fight():
		hard_fight_enemy.state = PatrolEnemy.State.ALERT
	hard_fight_enemy = null
	hard_fight_ticks_remaining = 0


# ==============================================================================
# Tactical Overlay Synchronization & Unified Y-Sorted 3/4 Prop + Pawn Renderer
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

	# 1. Protagonist 145° Vision Cone
	grid.player_lit_cells.clear()
	var p_cells: Array[Vector2i] = grid.compute_cone_cells(
		grid.protagonist_cell, grid.protagonist_facing, p_range, cone_deg, is_crouching
	)
	for c in p_cells:
		grid.player_lit_cells[c] = true
	grid.player_vision_poly = grid.compute_smooth_vision_fan_polygon(
		grid.protagonist_cell, grid.protagonist_facing, p_range, cone_deg, is_crouching
	)

	# 2. Heroine 145° Vision Cone (shown when operating separately or separated > 1.5 tiles)
	grid.heroine_lit_cells.clear()
	var h_cells: Array[Vector2i] = grid.compute_cone_cells(
		grid.heroine_cell, grid.heroine_facing, p_range, cone_deg, is_crouching
	)
	for hc in h_cells:
		grid.heroine_lit_cells[hc] = true
	grid.heroine_vision_poly = grid.compute_smooth_vision_fan_polygon(
		grid.heroine_cell, grid.heroine_facing, p_range, cone_deg, is_crouching
	)
	grid.show_heroine_vision_cone = (
		(gs != null and gs.heroine_stance != GameStateBus.HeroineStance.PASSIVE_FOLLOW)
		or grid.grid_distance(grid.protagonist_cell, grid.heroine_cell) > 1.5
	)

	# 3. Discrete Tiles Affected by Heroine's Mana Scent Ring (`aura_scent_radius`)
	grid.aura_affected_cells.clear()
	var aura_r: float = gs.aura_scent_radius if gs != null else 3.5
	if aura_r > 0.05:
		var r_ceil: int = int(ceilf(aura_r))
		for dy in range(-r_ceil, r_ceil + 1):
			for dx in range(-r_ceil, r_ceil + 1):
				var ac: Vector2i = grid.heroine_cell + Vector2i(dx, dy)
				if grid.is_in_bounds(ac) and grid.is_walkable(ac):
					if grid.grid_distance(ac, grid.heroine_cell) <= aura_r + 0.01:
						grid.aura_affected_cells[ac] = true

	# 4. Enemy Vision Cones & Camera Patrol Arrows
	grid.watched_enemy_cells.clear()
	grid.intent_arrows.clear()
	grid.active_enemy_cones.clear()
	for enemy in enemies:
		if not enemy.is_active():
			continue
		var in_cam: bool = grid.is_cell_camera_lit(enemy.cell)
		var in_friendly_sight: bool = grid.player_lit_cells.has(enemy.cell) or grid.heroine_lit_cells.has(enemy.cell)
		if in_cam or in_friendly_sight:
			if enemy.state != PatrolEnemy.State.PINNING_HEROINE and enemy.state != PatrolEnemy.State.PINNING_PROTAGONIST:
				var e_cone: Array[Vector2i] = grid.compute_cone_cells(
					enemy.cell, enemy.facing, e_range, cone_deg, false
				)
				for ec in e_cone:
					grid.watched_enemy_cells[ec] = true

				var fan_col := Color("#FF2A3C")
				if enemy.state == PatrolEnemy.State.SUSPICIOUS:
					fan_col = Color("#FFD166")
				elif enemy.state == PatrolEnemy.State.SCENT_DRIFT:
					fan_col = Color("#D500F9")

				var e_poly: PackedVector2Array = grid.compute_smooth_vision_fan_polygon(
					enemy.cell, enemy.facing, e_range, cone_deg, false
				)
				grid.active_enemy_cones.append({
					"origin": grid.cell_to_world_center(enemy.cell),
					"poly": e_poly,
					"color": fan_col,
				})

		if in_cam:
			var preview: Array[Vector2i] = enemy.get_intent_preview_cells(grid, 3)
			if preview.size() >= 2:
				grid.intent_arrows.append({
					"path": preview,
					"color": Color("#FF9E00"),
				})

	var dash_enemy: PatrolEnemy = _find_dash_target_enemy()
	grid.dash_target_cell = dash_enemy.cell if dash_enemy != null else Vector2i(-1, -1)

	# 5. Heroine Next-Turn Step Preview (1 Tile vs. 2 Tiles Floor Intent Path)
	var tm: TickManagerBus = _tm()
	var is_heroine_pinned: bool = (tm != null and tm.is_heroine_pinned) or (pinning_enemy_heroine != null and pinning_enemy_heroine.is_active())
	var blocked_for_preview: Dictionary = {}
	for enemy in enemies:
		if enemy.is_active():
			blocked_for_preview[enemy.cell] = true
	var actions_next: int = tm.get_actor_actions_next_tick(&"heroine") if tm != null else 1
	grid.heroine_intent_cells = companion.get_heroine_next_turn_preview_cells(
		grid,
		grid.heroine_cell,
		grid.protagonist_cell,
		blocked_for_preview,
		_get_all_enemy_vision_cells(),
		actions_next,
		is_heroine_pinned
	)

	var occupied: Array[Vector2i] = [grid.protagonist_cell, grid.heroine_cell]
	for enemy in enemies:
		if enemy.is_active() and is_enemy_detected_by_player(enemy):
			occupied.append(enemy.cell)
	grid.update_pillar_occlusion(occupied)

	grid.queue_redraw()
	queue_redraw()


## Returns true ONLY if `enemy` is currently illuminated by the protagonist's vision cone,
## the heroine's vision cone, a camera light, or is actively pinning the heroine/protagonist.
## Enemies in unlit Fog of War are completely hidden (only their purple `~` scent echo pings are shown).
func is_enemy_visible_to_player(enemy: PatrolEnemy) -> bool:
	if grid == null or enemy == null:
		return false
	if enemy.state == PatrolEnemy.State.PINNING_HEROINE or enemy.state == PatrolEnemy.State.PINNING_PROTAGONIST:
		return true
	return (
		grid.player_lit_cells.has(enemy.cell)
		or grid.heroine_lit_cells.has(enemy.cell)
		or grid.camera_lit_cells.has(enemy.cell)
	)


## Returns true if `enemy` is detected by the player in ANY way:
## - Direct vision cone (`player_lit_cells` or `heroine_lit_cells`)
## - Camera recon light (`camera_lit_cells`)
## - Active grapple/pin (`PINNING_HEROINE` / `PINNING_PROTAGONIST`)
## - Active sound, Mana Scent (`~`), or radar/Inspector ping on `enemy.cell` (`grid.fog_echo_pings`)
func is_enemy_detected_by_player(enemy: PatrolEnemy) -> bool:
	if is_enemy_visible_to_player(enemy):
		return true
	if grid == null or enemy == null:
		return false
	for ping: Dictionary in grid.fog_echo_pings:
		if ping.has("cell") and (ping["cell"] as Vector2i) == enemy.cell:
			return true
	return false


func _draw() -> void:
	if grid == null:
		return
	var font: Font = ThemeDB.fallback_font
	var gs: GameStateBus = _gs()
	var tm: TickManagerBus = _tm()
	var is_crouching: bool = gs.is_crouching if gs != null else false
	var is_heroine_pinned: bool = (tm != null and tm.is_heroine_pinned) or (pinning_enemy_heroine != null and pinning_enemy_heroine.is_active())

	var g_scale: Vector2 = grid.scale
	var g_pos: Vector2 = grid.position
	WallRenderer.sync_cutaway_shader_uniforms(_wall_cutaway_material, grid, g_pos, g_scale)

	# ==========================================================================
	# Unified Y-Sort List:
	# Sorts ALL 2-Tile-High Walls, Wall-Mounted Cameras, Scene Props (`RoomProp`),
	# and Characters (`Protagonist`, `Heroine`, `Enemies`) by their bottom baseline Y coordinate!
	# ==========================================================================
	var draw_list: Array[Dictionary] = []

	for wy in range(grid.grid_height):
		for wx in range(grid.grid_width):
			var wc := Vector2i(wx, wy)
			if grid.is_2tile_wall_cell(wc):
				draw_list.append({
					"y": g_pos.y + float((wy + 1) * grid.tile_size) * g_scale.y,
					"kind": "wall",
					"cell": wc,
				})

	for cam: Dictionary in grid.get_camera_sources():
		var light_px: Vector2 = cam["light_origin_px"] if cam.has("light_origin_px") else grid.cell_to_world_center(cam["cell"] as Vector2i)
		draw_list.append({
			"y": g_pos.y + light_px.y * g_scale.y,
			"kind": "wall_camera",
			"camera": cam,
		})

	var scene_props: Array[Dictionary] = grid.get_props()
	for prop_index in range(scene_props.size()):
		var prop_anchor: Vector2i = scene_props[prop_index]["anchor"] as Vector2i
		draw_list.append({
			"y": g_pos.y + float((prop_anchor.y + 1) * grid.tile_size) * g_scale.y,
			"kind": "room_prop",
			"index": prop_index,
		})

	for enemy in enemies:
		if not is_enemy_visible_to_player(enemy):
			continue
		var e_world: Vector2 = g_pos + grid.cell_to_world_center(enemy.cell) * g_scale
		# Offset enemy slightly when grappling/pinning the heroine so both pawns are clearly visible
		if enemy.state == PatrolEnemy.State.PINNING_HEROINE:
			e_world += Vector2(12.0, -4.0)
		draw_list.append({
			"y": e_world.y + 14.5,
			"kind": "enemy",
			"pos": e_world,
			"enemy": enemy,
		})

	var h_world: Vector2 = g_pos + (grid.cell_to_world_center(grid.heroine_cell) + grid.heroine_subtile_offset) * g_scale
	if is_heroine_pinned:
		h_world += Vector2(-8.0, 2.0)
	draw_list.append({
		"y": h_world.y + 14.0,
		"kind": "heroine",
		"pos": h_world,
	})

	var p_world: Vector2 = g_pos + (grid.cell_to_world_center(grid.protagonist_cell) + grid.protagonist_subtile_offset) * g_scale
	draw_list.append({
		"y": p_world.y + 14.0,
		"kind": "protagonist",
		"pos": p_world,
	})

	draw_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))

	for item in draw_list:
		var kind: String = item["kind"]
		match kind:
			"wall":
				WallRenderer.draw_wall_cell(self, grid, item["cell"] as Vector2i, g_pos, g_scale)
			"wall_camera":
				_draw_wall_camera_mount(item["camera"] as Dictionary, g_pos, g_scale)
			"room_prop":
				_draw_room_prop(int(item["index"]), g_pos, g_scale)
			"enemy":
				_draw_3_4_enemy_pawn(item["pos"] as Vector2, item["enemy"] as PatrolEnemy, font)
			"heroine":
				_draw_3_4_heroine_pawn(item["pos"] as Vector2, is_crouching, is_heroine_pinned, gs, tm, font)
			"protagonist":
				_draw_3_4_protagonist_pawn(item["pos"] as Vector2, is_crouching, font)

	# Draw Right 30% Placeholder Dock Frame (`x = 1344..1920`) & F1 Developer Telemetry Overlay
	var dock_rect := Rect2(1344.0, 0.0, 576.0, 1080.0)
	draw_rect(dock_rect, Color("#181824"), true)
	draw_rect(dock_rect.grow(-2.0), Color("#4A4E69"), false, 2.0)

	if show_debug_telemetry and font != null and gs != null and tm != null:
		var heroine_sees_player: bool = companion.can_heroine_see_protagonist(
			grid, grid.protagonist_cell, grid.heroine_cell, grid.heroine_facing
		)
		var lines: Array[String] = [
			"=== KLEI STEALTH SANDBOX (F1 TELEMETRY) ===",
			"Tick: %d | Mode: %s" % [tm.combat_tick_count, TickManagerBus.TickMode.keys()[tm.current_mode]],
			"Mana Total: %.1f / %.1f | Usable (Current): %.1f" % [gs.mana_total, gs.mana_max, gs.mana_current],
			"Instability: %.1f%% | Outfit Tier: %s" % [
				gs.instability_gauge,
				GameStateBus.OutfitIntegrityTier.keys()[gs.outfit_integrity_tier]
			],
			"Aura Scent Radius: %.2f tiles | Collapse: %d | Weakened: %d | Crystal [1]: %.0f" % [
				gs.aura_scent_radius, gs.recovery_cooldown, gs.weakened_ticks, gs.crystal_charge
			],
			"Crouching [Ctrl/C]: %s (2 ticks/step) | Hold Close [E]: %s" % [str(gs.is_crouching), str(gs.is_holding_close)],
			"Heroine Stance [Q]: %s | Sees Player: %s" % [
				GameStateBus.HeroineStance.keys()[gs.heroine_stance],
				str(heroine_sees_player)
			],
			"Heroine Pinned: %s (%s, Peak in %d ticks) | Hard Fight: %d | Dash CD [F]: %d" % [
				str(is_heroine_pinned),
				GameStateBus.GrabState.keys()[gs.get_grab_state()],
				gs.get_pin_ticks_to_peak(),
				hard_fight_ticks_remaining,
				gs.heroine_dash_cd
			],
			"Protagonist: %s | Heroine: %s" % [str(grid.protagonist_cell), str(grid.heroine_cell)],
			"Controls: [WASD] Move | [Space] Wait | [C] Crouch | [Q] Mode | [E] Hold | [F] Dash | [1] Crystal",
		]
		var y_off: float = 40.0
		for line in lines:
			draw_string(font, Vector2(1368.0, y_off), line, HORIZONTAL_ALIGNMENT_LEFT, 530, 14, Color("#F2E9E4"))
			y_off += 28.0


## Renders a wall-mounted camera with its bracket anchored on the wall face (`mount_edge_px`)
## and its housing + pulsing cyan lens extending `6px` into the playable area (`light_origin_px`).
func _draw_wall_camera_mount(cam: Dictionary, g_pos: Vector2, g_scale: Vector2) -> void:
	var edge_px: Vector2 = cam["mount_edge_px"] if cam.has("mount_edge_px") else grid.cell_to_world_center(cam["cell"] as Vector2i)
	var light_px: Vector2 = cam["light_origin_px"] if cam.has("light_origin_px") else edge_px
	var facing: Vector2 = Vector2(cam["facing"] as Vector2i) if cam.has("facing") else Vector2.DOWN

	var edge_world: Vector2 = g_pos + edge_px * g_scale
	var lens_world: Vector2 = g_pos + light_px * g_scale
	var perp := Vector2(-facing.y, facing.x)

	# Wall mounting bracket plate flush with the wall edge
	var p0: Vector2 = edge_world - perp * 8.0
	var p1: Vector2 = edge_world + perp * 8.0
	draw_line(p0, p1, Color("#2B3040"), 4.0)
	draw_line(edge_world, lens_world, Color("#1A1E2B"), 5.0)

	# Camera housing & glowing cyan lens sitting outside the wall inside the playable area
	draw_circle(lens_world, 8.5, Color("#0A0C12"))
	draw_circle(lens_world, 6.0, Color("#00E5FF"))
	var pulse_r: float = 11.0 + 4.0 * sin(grid.anim_time * 4.0)
	draw_arc(lens_world, pulse_r, 0.0, TAU, 24, Color(0.0, 0.90, 1.0, 0.50), 1.6)


## Renders one multi-cell scene prop (`RoomProp`); tall props fade while a detected character is in their "behind" cells.
func _draw_room_prop(prop_index: int, g_pos: Vector2, g_scale: Vector2) -> void:
	var prop: Dictionary = grid.get_props()[prop_index]
	_draw_prop_art(
		prop["texture"] as Texture2D,
		prop["region"] as Rect2,
		prop["anchor"] as Vector2i,
		prop["footprint"] as Array[Vector2i],
		int(prop["tile_type"]) == TacticalGrid.TileType.PILLAR,
		grid.faded_props.has(prop_index),
		g_pos,
		g_scale
	)


## Draws prop art at native size, bottom-left aligned to `anchor` (rising North, extending East), lit-tinted,
## at 45% opacity when `faded`, plus a tactical outline on every footprint cell
## (green = directional chair row, cyan = low cover, grey = tall).
func _draw_prop_art(
	texture: Texture2D,
	region: Rect2,
	anchor: Vector2i,
	footprint: Array[Vector2i],
	is_tall: bool,
	faded: bool,
	g_pos: Vector2,
	g_scale: Vector2
) -> void:
	if texture == null:
		return
	var is_lit: bool = false
	for cell in footprint:
		if grid.player_lit_cells.has(cell) or grid.heroine_lit_cells.has(cell) or grid.camera_lit_cells.has(cell):
			is_lit = true
			break
	var alpha: float = 0.45 if faded else 1.0
	var tint := Color(0.75, 0.80, 0.92, alpha) if is_lit else Color(0.46, 0.50, 0.64, alpha)

	var cell_px := Vector2(grid.tile_size, grid.tile_size) * g_scale
	var bottom_left := g_pos + Vector2(anchor.x, anchor.y + 1) * cell_px
	var dst_size: Vector2 = region.size * g_scale
	draw_texture_rect_region(texture, Rect2(bottom_left - Vector2(0.0, dst_size.y), dst_size), region, tint)

	if show_debug_telemetry:
		for cell in footprint:
			var outline_col := Color(0.55, 0.62, 0.80, 0.25 * alpha) if is_tall else Color(0.35, 0.78, 0.95, 0.32)
			if grid.get_cell_pass_axis(cell) != TacticalGrid.PassAxis.ALL:
				outline_col = Color(0.45, 0.95, 0.72, 0.36)
			draw_rect(Rect2(g_pos + Vector2(cell) * cell_px + Vector2(3, 3), cell_px - Vector2(6, 6)), outline_col, false, 1.5)


## Renders an Orthogonal 3/4 Top-Down Enemy Pawn (`32x48px` standing silhouette scaled 2x):
func _draw_3_4_enemy_pawn(foot_center: Vector2, enemy: PatrolEnemy, font: Font) -> void:
	draw_Set_ellipse(foot_center + Vector2(0, 10), Vector2(20, 8), Color(0, 0, 0, 0.55))

	var body_col := Color("#FF2A3C") if enemy.is_active() else Color(0.42, 0.44, 0.50, 0.55)
	if enemy.state == PatrolEnemy.State.SCENT_DRIFT:
		body_col = Color("#D500F9")
	elif enemy.state == PatrolEnemy.State.SUSPICIOUS:
		body_col = Color("#FFD166")

	var height_px: float = 52.0 if enemy.is_active() else 22.0
	var body_rect := Rect2(foot_center.x - 15.0, foot_center.y + 10.0 - height_px, 30.0, height_px - 12.0)
	var head_center := Vector2(foot_center.x, body_rect.position.y - 6.0)

	draw_rect(Rect2(foot_center.x - 10.0, foot_center.y - 4.0, 8.0, 14.0), Color("#14161F"), true)
	draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 8.0, 14.0), Color("#14161F"), true)
	draw_rect(body_rect, body_col.darkened(0.30), true)
	draw_rect(body_rect, body_col.lightened(0.20), false, 2.0)
	draw_circle(head_center, 11.0, body_col)
	draw_line(head_center, head_center + enemy.facing * 18.0, Color.WHITE, 2.5)

	var badge: String = enemy.get_status_badge()
	if font != null and not badge.is_empty():
		var badge_pos := head_center + Vector2(-10, -18)
		draw_rect(Rect2(badge_pos + Vector2(-4, -14), Vector2(32, 18)), Color(0.06, 0.07, 0.11, 0.88), true)
		draw_string(font, badge_pos, badge, HORIZONTAL_ALIGNMENT_CENTER, 26, 13, body_col.lightened(0.35))


## Renders an Orthogonal 3/4 Top-Down Heroine Pawn (`32x48px` standing / `32x32px` crouching):
func _draw_3_4_heroine_pawn(
	foot_center: Vector2,
	is_crouching: bool,
	is_pinned: bool,
	gs: GameStateBus,
	tm: TickManagerBus,
	font: Font
) -> void:
	draw_Set_ellipse(foot_center + Vector2(0, 10), Vector2(18, 7), Color(0, 0, 0, 0.50))

	var is_depleted: bool = (gs != null and gs.recovery_cooldown > 0)
	var base_col := Color("#00E5FF") if not (is_depleted or is_pinned) else Color("#F72585")
	var torso_h: float = 24.0 if (is_crouching or is_pinned or is_depleted) else 36.0
	var torso_rect := Rect2(foot_center.x - 12.0, foot_center.y + 6.0 - torso_h, 24.0, torso_h - 6.0)
	var head_center := Vector2(foot_center.x, torso_rect.position.y - 7.0)

	if not is_crouching and not is_pinned and not is_depleted:
		draw_rect(Rect2(foot_center.x - 8.0, foot_center.y - 4.0, 6.0, 12.0), Color("#1A1E2E"), true)
		draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 6.0, 12.0), Color("#1A1E2E"), true)
	draw_rect(torso_rect, base_col.darkened(0.22), true)
	draw_rect(torso_rect, Color.WHITE, false, 1.8)
	draw_circle(head_center, 10.0, base_col.lightened(0.18))
	draw_line(head_center, head_center + grid.heroine_facing * 16.0, Color.WHITE, 2.0)

	if font != null and gs != null:
		var tier_label: String = "T%d" % int(gs.outfit_integrity_tier)
		draw_string(font, Vector2(torso_rect.position.x + 3, torso_rect.position.y + 15), tier_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#0E1017"))

		if is_pinned and tm != null:
			var pin_tag := "PINNED [G%d | %dT]" % [int(gs.get_grab_state()), gs.get_pin_ticks_to_peak()]
			var tag_pos := head_center + Vector2(-42, -22)
			draw_rect(Rect2(tag_pos + Vector2(-4, -13), Vector2(96, 17)), Color(0.28, 0.02, 0.12, 0.92), true)
			draw_string(font, tag_pos, pin_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#FF8FA3"))
		elif companion.is_glancing_at_protagonist:
			var glance_pos := head_center + Vector2(-34, -20)
			draw_rect(Rect2(glance_pos + Vector2(-4, -12), Vector2(78, 16)), Color(0.08, 0.16, 0.24, 0.90), true)
			draw_string(font, glance_pos, "[LOOKING - Q]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#FF99C8"))
		elif gs.heroine_stance == GameStateBus.HeroineStance.HOLD_COVER:
			var hold_pos := head_center + Vector2(-24, -20)
			draw_rect(Rect2(hold_pos + Vector2(-4, -12), Vector2(54, 16)), Color(0.08, 0.12, 0.20, 0.88), true)
			draw_string(font, hold_pos, "[HOLD]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#A8DADC"))
		elif grid.heroine_intent_cells.size() >= 2:
			var steps_queued: int = grid.heroine_intent_cells.size() - 1
			var step_tag: String = "[NEXT: %d %s]" % [steps_queued, "TILE" if steps_queued == 1 else "TILES >>"]
			var step_pos := head_center + Vector2(-42, -20)
			var badge_col := Color("#00E5FF") if steps_queued == 1 else Color("#72EFDD")
			draw_rect(Rect2(step_pos + Vector2(-4, -12), Vector2(96, 16)), Color(0.05, 0.14, 0.20, 0.90), true)
			draw_string(font, step_pos, step_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, badge_col)


## Renders an Orthogonal 3/4 Top-Down Protagonist Pawn (`32x48px` standing / `32x32px` crouching)
func _draw_3_4_protagonist_pawn(foot_center: Vector2, is_crouching: bool, font: Font) -> void:
	draw_Set_ellipse(foot_center + Vector2(0, 10), Vector2(19, 8), Color(0, 0, 0, 0.50))

	var base_col := Color("#4EA8DE")
	var torso_h: float = 25.0 if is_crouching else 38.0
	var torso_rect := Rect2(foot_center.x - 13.0, foot_center.y + 6.0 - torso_h, 26.0, torso_h - 6.0)
	var head_center := Vector2(foot_center.x, torso_rect.position.y - 7.0)

	if not is_crouching:
		draw_rect(Rect2(foot_center.x - 9.0, foot_center.y - 4.0, 7.0, 12.0), Color("#161A26"), true)
		draw_rect(Rect2(foot_center.x + 2.0, foot_center.y - 4.0, 7.0, 12.0), Color("#161A26"), true)
	draw_rect(torso_rect, base_col.darkened(0.28), true)
	draw_rect(torso_rect, base_col.lightened(0.30), false, 1.8)
	draw_circle(head_center, 10.5, base_col)
	draw_line(head_center, head_center + grid.protagonist_facing * 17.0, Color.WHITE, 2.2)

	if is_crouching and grid.is_adjacent_to_low_cover(grid.protagonist_cell) and font != null:
		var tag_pos := head_center + Vector2(-28, -16)
		draw_rect(Rect2(tag_pos + Vector2(-3, -12), Vector2(58, 15)), Color(0.04, 0.12, 0.18, 0.90), true)
		draw_string(font, tag_pos, "[HIDDEN]", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#00E5FF"))


func draw_Set_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	var steps: int = 20
	for i in range(steps):
		var ang: float = TAU * float(i) / float(steps)
		pts.append(center + Vector2(cos(ang) * radii.x, sin(ang) * radii.y))
	draw_colored_polygon(pts, col)
