class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; decides every outcome.
## Views (`TacticalGrid`, `StealthSandboxController`) read this object and draw; `TickManager` only
## decides *when* a tick runs in the real-time modes.
##
## One combat tick (`advance_tick`) always runs in this order:
##   1. Heroine body: `GameState.process_combat_tick()` (cooldowns, collapse, pin / hold / suppress
##      instability). A Peak here resolves the pin at once (`_on_peak_triggered`).
##   2. Pin clock: count the pinned tick; she self-unpins if `GameState.can_heroine_self_unpin` allows it.
##   3. Actions: every unit gets `base_tick_energy_threshold` energy and acts while it can pay the pace it
##      committed to at its last decision (`ActionEnergy.cost`). Heroine first, then enemies in list order.
##      Enemy actions can start pins.
##   4. Resolution: fog pings age, the Hard Fight advances, the heroine glances, the scent pulse fires,
##      enemies look, alerts spread, and alerted enemies next to her pin her.
##   5. `tick_completed` is emitted for the views.

## How player actions and time advance (derived from `PinSystem`, never set directly).
enum TickMode {
	STEP_DRIVEN = 0, ## Ticks advance only on player actions
	RESCUE_AUTO_TICK = 1, ## Protagonist is held: ticks run on a real-time timer while she comes for him
	OBSERVATION_LOOP = 2, ## Heroine is pinned: ticks run on a real-time timer (or `[Advance >>]`)
}

## Fog-of-war marker left where the player sensed an enemy without seeing it.
class FogPing:
	enum Kind { SCENT } ## `~`: an enemy picked up her scent
	var cell: Vector2i
	var kind: Kind
	var ttl_ticks: int

	func _init(p_cell: Vector2i, p_kind: Kind, p_ttl: int) -> void:
		cell = p_cell
		kind = p_kind
		ttl_ticks = p_ttl


signal tick_completed(tick_index: int)
signal tick_mode_changed(new_mode: TickMode)
signal pin_resolved(resolution: PinSystem.Resolution)

## Ticks a scent ping stays on the map.
const SCENT_PING_TTL_TICKS: int = 2
## Tiles within which the heroine counts as "next to" a unit (the 8 surrounding cells).
const ADJACENT_TILES: float = 1.5
## Intent arrow length shown for camera-lit enemies.
const ENEMY_INTENT_PREVIEW_STEPS: int = 3

var map: SimGridMap
var gs: GameStateBus
var balance: BalanceConfig
var pins: PinSystem
var companion: CompanionController
var protagonist: Protagonist
var heroine: Heroine
var enemies: Array[PatrolEnemy] = []
var fog_pings: Array[FogPing] = []
var tick_count: int = 0

## Enemy locked in a Hard Fight with the heroine after she self-unpinned, and ticks until it drops.
## (To be replaced by the HP and damage model; see `docs/DESIGN_CHECKLIST.md`.)
var hard_fight_enemy: Enemy = null
var hard_fight_ticks_remaining: int = 0

var _tick_mode: TickMode = TickMode.STEP_DRIVEN


func _init(p_map: SimGridMap, p_gs: GameStateBus, p_balance: BalanceConfig) -> void:
	map = p_map
	gs = p_gs
	balance = p_balance
	protagonist = Protagonist.new()
	heroine = Heroine.new()
	companion = CompanionController.new(heroine, gs, balance)
	pins = PinSystem.new()
	pins.changed.connect(_on_pins_changed)
	gs.bind_pin_system(pins)
	gs.peak_triggered.connect(_on_peak_triggered)


## Disconnects from `GameState`. Call before dropping a sim whose `GameState` lives on.
func release() -> void:
	if gs.peak_triggered.is_connected(_on_peak_triggered):
		gs.peak_triggered.disconnect(_on_peak_triggered)
	if gs.get_pin_system() == pins:
		gs.bind_pin_system(null)


func place_units(p_cell: Vector2i, p_facing: Vector2, h_cell: Vector2i, h_facing: Vector2) -> void:
	protagonist.cell = p_cell
	protagonist.facing = p_facing
	protagonist.energy.clear()
	heroine.cell = h_cell
	heroine.facing = h_facing
	heroine.watch_facing = h_facing
	heroine.is_glancing_at_protagonist = false
	heroine.last_mode_feedback = "PASSIVE_FOLLOW"
	heroine.steps_this_tick = 0
	heroine.moved_with_protagonist = false
	heroine.energy.clear()
	_commit_heroine_pace()


func add_enemy(enemy: PatrolEnemy) -> void:
	enemy.energy.clear()
	_commit_enemy_pace(enemy)
	enemies.append(enemy)


## Clears enemies, pins, Hard Fight, pings and the tick counter.
func reset_encounter() -> void:
	enemies.clear()
	fog_pings.clear()
	hard_fight_enemy = null
	hard_fight_ticks_remaining = 0
	tick_count = 0
	pins.reset()


# ==============================================================================
# Tick mode
# ==============================================================================

func get_tick_mode() -> TickMode:
	return _tick_mode


func _on_pins_changed() -> void:
	gs.refresh_telemetry()
	var mode: TickMode = TickMode.STEP_DRIVEN
	if pins.is_heroine_pinned():
		mode = TickMode.OBSERVATION_LOOP
	elif pins.is_protagonist_restrained():
		mode = TickMode.RESCUE_AUTO_TICK
	if mode != _tick_mode:
		_tick_mode = mode
		tick_mode_changed.emit(mode)


## Spends the combat ticks a player action costs:
## `STEP_DRIVEN` runs `count` ticks (stopping if the mode changes), `OBSERVATION_LOOP` runs them while
## she is still pinned, and `RESCUE_AUTO_TICK` runs none (time is on the real-time timer).
func spend_player_ticks(count: int) -> void:
	var n: int = maxi(1, count)
	match _tick_mode:
		TickMode.OBSERVATION_LOOP:
			for _i in range(n):
				if not pins.is_heroine_pinned():
					break
				advance_tick()
		TickMode.STEP_DRIVEN:
			for _i in range(n):
				if _tick_mode == TickMode.STEP_DRIVEN:
					advance_tick()


# ==============================================================================
# The combat tick
# ==============================================================================

func advance_tick() -> void:
	tick_count += 1
	heroine.steps_this_tick = 0

	# 1. Heroine body (may Peak and resolve the pin).
	gs.process_combat_tick()

	# 2. Pin clock.
	_tick_heroine_pin()

	# 3. Actions, each unit at the pace it committed to at its last decision.
	var grant: int = balance.base_tick_energy_threshold
	if not heroine.energy.has_committed_cost():
		_commit_heroine_pace()
	heroine.energy.run_turn(grant, _heroine_action)
	for enemy in enemies.duplicate():
		if not enemy.energy.has_committed_cost():
			_commit_enemy_pace(enemy)
		enemy.energy.run_turn(grant, _enemy_action.bind(enemy))

	# 4. Resolution.
	_age_fog_pings()
	_advance_hard_fight()
	_commit_heroine_pace()
	heroine.facing = companion.evaluate_periodic_glance_facing(
		map, protagonist.cell, heroine.cell, heroine.facing, tick_count, pins.is_heroine_pinned()
	)
	_emit_scent_pulse()
	_evaluate_enemy_vision()
	for enemy in enemies:
		if enemy.is_active():
			_try_enemy_pin(enemy)

	# 5. Views.
	tick_completed.emit(tick_count)


func _tick_heroine_pin() -> void:
	if not pins.is_heroine_pinned():
		return
	var pinned_ticks: int = pins.count_pinned_tick()
	if gs.can_heroine_self_unpin(pinned_ticks) and gs.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
	# A spend that triggers Peak has already resolved the pin through `_on_peak_triggered`.


func _heroine_action() -> void:
	if heroine.moved_with_protagonist:
		heroine.energy.clear()
		return

	if _tick_mode == TickMode.RESCUE_AUTO_TICK:
		var prev: Vector2i = heroine.cell
		heroine.cell = companion.step_heroine_rescue_toward_protagonist(map, heroine.cell, protagonist.cell)
		if heroine.cell != prev:
			heroine.facing = Vector2(heroine.cell - prev).normalized()
		if map.grid_distance(heroine.cell, protagonist.cell) <= ADJACENT_TILES:
			var holder: Enemy = pins.protagonist_pinner
			if holder != null:
				holder.incapacitate()
			pins.set_protagonist_restrained(false)
		return

	# Separated in PASSIVE_FOLLOW: regroup one tile per action along AStar (with the 2nd-step brake).
	var can_regroup: bool = (
		not pins.is_heroine_pinned()
		and not is_heroine_in_hard_fight()
		and gs.recovery_cooldown <= 0
		and gs.heroine_stance == GameStateBus.HeroineStance.PASSIVE_FOLLOW
		and map.manhattan_distance(protagonist.cell, heroine.cell) > 1
	)
	if not can_regroup:
		# Not regrouping: keep energy at 0 so the 1,1,1,2 cadence starts cleanly when she separates.
		heroine.energy.clear()
		return

	var prev_cell: Vector2i = heroine.cell
	var next_cell: Vector2i = companion.step_heroine_follow_ai(
		map,
		prev_cell,
		protagonist.cell,
		get_active_enemy_cells(),
		false,
		get_enemy_vision_cells(),
		heroine.steps_this_tick,
		true
	)
	if next_cell != prev_cell:
		heroine.cell = next_cell
		heroine.facing = Vector2(next_cell - prev_cell).normalized()
		heroine.watch_facing = heroine.facing
		heroine.steps_this_tick += 1
		if map.manhattan_distance(protagonist.cell, heroine.cell) <= 1:
			heroine.energy.clear()
	elif heroine.steps_this_tick >= 1:
		heroine.energy.clear() # Braked before the 2nd step


func _enemy_action(enemy: PatrolEnemy) -> void:
	if not enemy.is_active():
		return
	enemy.execute_tick_action(map, protagonist.cell, heroine.cell, gs.aura_scent_radius <= 0.01)
	_try_enemy_pin(enemy)
	_commit_enemy_pace(enemy)


## Heroine pace: re-committed at the end of every tick and when her stance changes.
func _commit_heroine_pace() -> void:
	heroine.energy.cost = companion.get_heroine_move_energy_cost()


## Enemy pace: re-committed whenever its own AI decides (after acting, smelling, looking, or being alerted).
func _commit_enemy_pace(enemy: Enemy) -> void:
	enemy.energy.cost = enemy.get_action_energy_cost(balance)


func _age_fog_pings() -> void:
	for i in range(fog_pings.size() - 1, -1, -1):
		fog_pings[i].ttl_ticks -= 1
		if fog_pings[i].ttl_ticks <= 0:
			fog_pings.remove_at(i)


func _emit_scent_pulse() -> void:
	var interval: int = balance.aura_pulse_interval_ticks
	if interval <= 0 or tick_count % interval != 0:
		return
	for enemy in enemies:
		if enemy.receive_mana_scent_pulse(map, heroine.cell, gs.aura_scent_radius):
			fog_pings.append(FogPing.new(enemy.cell, FogPing.Kind.SCENT, SCENT_PING_TTL_TICKS))
			_commit_enemy_pace(enemy)


func _evaluate_enemy_vision() -> void:
	for enemy in enemies:
		var seen: PatrolEnemy.VisionResult = enemy.evaluate_vision(
			map,
			protagonist.cell,
			heroine.cell,
			gs.is_crouching,
			balance.enemy_vision_tiles,
			balance.vision_cone_angle_deg
		)
		if seen.transitioned_to_alert:
			_broadcast_alert(enemy, seen.target_cell)
		_commit_enemy_pace(enemy)


func _broadcast_alert(source: Enemy, target_cell: Vector2i) -> void:
	for other in enemies:
		if other == source or not other.is_active():
			continue
		if map.grid_distance(source.cell, other.cell) <= balance.enemy_alert_broadcast_tiles + 0.01 and not other.is_pinning():
			other.state = Enemy.State.ALERT
			other.investigate_target_cell = target_cell
			_commit_enemy_pace(other)


# ==============================================================================
# Pins and the Hard Fight
# ==============================================================================

## An ALERT enemy on or cardinal-adjacent to the free heroine pins her.
## Unalerted, drifting and `?` enemies never pin. Standard enemies never pin the protagonist.
func _try_enemy_pin(enemy: PatrolEnemy) -> void:
	if not enemy.is_active() or enemy.state != Enemy.State.ALERT:
		return
	if map.manhattan_distance(enemy.cell, heroine.cell) > 1 or pins.is_heroine_pinned():
		return
	_interrupt_hard_fight() # The fought enemy resumes its chase
	enemy.state = Enemy.State.PINNING_HEROINE
	enemy.cell = heroine.cell
	gs.set_holding_close(false)
	pins.start_heroine_pin(enemy)


func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	if pins.is_heroine_pinned():
		_resolve_heroine_pin(PinSystem.Resolution.PEAK)


## Ends the heroine pin and applies its consequences.
## - PEAK: the Peak incapacitates only the pinner (zero knockback). While she is collapsed, the first
##   other enemy within reach pins her at once.
## - SELF_UNPIN: the pinner is locked in a Hard Fight that lasts longer while she is weakened.
func _resolve_heroine_pin(resolution: PinSystem.Resolution) -> void:
	var attacker: Enemy = pins.end_heroine_pin()
	match resolution:
		PinSystem.Resolution.PEAK:
			if attacker != null and attacker.is_active():
				attacker.incapacitate()
			if gs.recovery_cooldown > 0:
				for enemy in enemies:
					if enemy.is_active() and map.grid_distance(enemy.cell, heroine.cell) <= ADJACENT_TILES:
						enemy.state = Enemy.State.PINNING_HEROINE
						enemy.cell = heroine.cell
						pins.start_heroine_pin(enemy)
						break
		PinSystem.Resolution.SELF_UNPIN:
			if attacker != null and attacker.is_active():
				attacker.state = Enemy.State.HARD_FIGHT
				hard_fight_enemy = attacker
				var damage: float = maxf(gs.get_heroine_damage_multiplier(), 0.05)
				hard_fight_ticks_remaining = maxi(1, int(ceilf(float(balance.hard_fight_ticks) / damage)))
	pin_resolved.emit(resolution)


## Re-checks self-unpin right away (after a crystal restored her mana). Returns true if she was eligible.
func try_self_unpin_now() -> bool:
	if not pins.is_heroine_pinned() or not gs.can_heroine_self_unpin(pins.heroine_pin_ticks):
		return false
	if gs.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
	return true


func is_heroine_in_hard_fight() -> bool:
	return hard_fight_enemy != null and hard_fight_enemy.is_active() and hard_fight_enemy.state == Enemy.State.HARD_FIGHT


## Pinned or fighting: she cannot move with the protagonist.
func is_heroine_anchored() -> bool:
	return pins.is_heroine_pinned() or is_heroine_in_hard_fight()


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
		hard_fight_enemy.state = Enemy.State.ALERT
	hard_fight_enemy = null
	hard_fight_ticks_remaining = 0


# ==============================================================================
# Player commands (each returns whether it did anything)
# ==============================================================================

func command_move(move_delta: Vector2i) -> bool:
	if pins.is_protagonist_restrained():
		return false
	var prev_heroine: Vector2i = heroine.cell
	var step: CompanionController.StepResult = companion.resolve_protagonist_step(
		map, protagonist.cell, heroine.cell, move_delta, get_active_enemy_cells(), is_heroine_anchored()
	)
	if not step.moved:
		return false

	protagonist.cell = step.protagonist_cell
	protagonist.facing = Vector2(move_delta)
	if step.heroine_cell != prev_heroine:
		heroine.facing = Vector2(step.heroine_cell - prev_heroine).normalized()
		heroine.watch_facing = heroine.facing
	heroine.cell = step.heroine_cell

	if map.get_tile_type(protagonist.cell) == SimGridMap.TileType.CONTAMINATED_WATER:
		gs.contaminate_crystal()

	# A crouched step costs `protagonist_crouch_energy_cost`, i.e. that many ticks' worth of energy.
	var ticks_for_step: int = 1
	if gs.is_crouching:
		ticks_for_step = maxi(
			1,
			int(roundf(float(balance.protagonist_crouch_energy_cost) / float(maxi(1, balance.base_tick_energy_threshold))))
		)
	heroine.moved_with_protagonist = step.heroine_stepped_with_player
	spend_player_ticks(ticks_for_step)
	heroine.moved_with_protagonist = false
	return true


func command_wait() -> void:
	heroine.moved_with_protagonist = false
	spend_player_ticks(1)


func command_toggle_crouch() -> bool:
	return companion.toggle_synchronized_crouch()


func command_toggle_heroine_mode() -> bool:
	var changed: bool = companion.try_toggle_heroine_mode(map, protagonist.cell, heroine.cell, heroine.facing, pins.is_heroine_pinned())
	_commit_heroine_pace()
	return changed


## `[Hold Close]`. Returns whether it is active afterwards (always false while she is pinned).
func command_hold_close(enabled: bool) -> bool:
	if pins.is_heroine_pinned():
		return false
	return companion.set_hold_close(enabled, map, protagonist.cell, heroine.cell)


## `[F]` Dash-Strike onto the first valid target. Costs one tick.
func command_dash() -> bool:
	if pins.is_heroine_pinned():
		return false
	var target: PatrolEnemy = find_dash_target()
	if target == null:
		return false
	if not companion.execute_dash_strike(map, heroine.cell, target.cell, target.is_alerted(), not target.is_active(), false):
		return false
	heroine.face_and_watch(target.cell)
	heroine.cell = target.cell
	target.incapacitate()
	heroine.moved_with_protagonist = true # She does not also walk on the tick of the dash
	spend_player_ticks(1)
	heroine.moved_with_protagonist = false
	return true


## `[1]` Resonance Crystal: hand it over (within `crystal_contact_max_distance_tiles`) or throw it
## (within `crystal_throw_range_tiles` with clear line of sight). The charge flows into her mana; if that lifts
## her back to TIER_3 she breaks a pin herself. It is the protagonist's only way to help a pinned heroine.
## Costs one tick like any item.
func command_use_crystal() -> bool:
	if gs.crystal_charge <= 0.0 and not gs.crystal_is_contaminated:
		return false
	if pins.is_protagonist_restrained():
		return false
	var dist: float = map.grid_distance(protagonist.cell, heroine.cell)
	var in_hand_off_range: bool = dist <= balance.crystal_contact_max_distance_tiles + 0.01
	var in_throw_range: bool = (
		dist <= balance.crystal_throw_range_tiles + 0.01
		and map.has_line_of_sight(protagonist.cell, heroine.cell, gs.is_crouching, gs.is_crouching)
	)
	if not in_hand_off_range and not in_throw_range:
		return false
	if not gs.try_absorb_crystal(0.0):
		return false
	try_self_unpin_now()
	spend_player_ticks(1)
	return true


# ==============================================================================
# Queries
# ==============================================================================

func get_active_enemy_cells() -> Dictionary:
	var cells: Dictionary = {}
	for enemy in enemies:
		if enemy.is_active():
			cells[enemy.cell] = true
	return cells


## Union of the vision cones of every active enemy that is not holding someone.
func get_enemy_vision_cells() -> Dictionary:
	var cells: Dictionary = {}
	for enemy in enemies:
		if not enemy.is_active() or enemy.is_pinning():
			continue
		for c in map.compute_cone_cells(enemy.cell, enemy.facing, balance.enemy_vision_tiles, balance.vision_cone_angle_deg, false):
			cells[c] = true
	return cells


func find_dash_target() -> PatrolEnemy:
	var pinned: bool = pins.is_heroine_pinned()
	for enemy in enemies:
		if companion.can_execute_dash_strike(map, heroine.cell, enemy.cell, enemy.is_alerted(), not enemy.is_active(), pinned):
			return enemy
	return null


## Cells the heroine will walk next tick (`[] ` when she will not regroup).
func get_heroine_preview_cells() -> Array[Vector2i]:
	var actions: int = heroine.energy.actions_after_grant(balance.base_tick_energy_threshold)
	return companion.get_heroine_next_turn_preview_cells(
		map,
		heroine.cell,
		protagonist.cell,
		get_active_enemy_cells(),
		get_enemy_vision_cells(),
		actions,
		pins.is_heroine_pinned()
	)


func has_fog_ping_at(cell: Vector2i) -> bool:
	for ping in fog_pings:
		if ping.cell == cell:
			return true
	return false
