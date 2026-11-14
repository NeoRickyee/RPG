class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; applies every action and
## decides every outcome. Units decide what to do (`Unit.decide`, reading `world`); the player's actions come in
## through `perform`. Views (`RoomView`, `StealthSandboxController`) read this object and draw; `TickManager`
## only decides *when* a tick runs (auto-play); `EventDirector` presents what happened.
## Everything that happens is written to `log` as a `CombatEvent`, in order; that is how the outside hears of it.
## The rules are in `docs/design/combat.md`, `mana.md`, `heroine.md` and `stealth.md`.
##
## The protagonist acts between ticks: `perform` applies his action, he pays its energy, and ticks run until he
## can act again (a crouched step costs two ticks' worth). One combat tick (`advance_tick`) runs in this order:
##   1. Heroine body: `HeroineBody.process_combat_tick()` (cooldowns, collapse and stand-up, pin / hold / suppress
##      instability). A Peak resolves the pin at once (`_on_peak`).
##   2. Pin clock: count the pinned tick; she self-unpins if `HeroineBody.can_heroine_self_unpin` allows it,
##      and may escape-dash on the same tick.
##   3. Actions: every unit gets `base_tick_energy_threshold` energy. The heroine, then the enemies in list order,
##      act while they can pay their current cost: each action is decided by the unit and applied here
##      (`_take_action`). After an enemy's action it checks contact (fight or pin by her facing).
##   4. Resolution: fire burns (pinners let go, enemies take damage) and dies down, fog pings age, fights exchange
##      blows, the scent pulse fires, enemies look (and remember), alerts spread, and every alerted enemy checks
##      contact.
##   5. `tick_completed` is emitted with the events logged since the last tick (his action included).

## Presentation mode, derived from pin state (time controls are the same in both).
enum TickMode {
	STEP_DRIVEN = 0, ## Normal play, including when the protagonist is pinned
	OBSERVATION_LOOP = 1, ## She is pinned and he is unspotted: the encounter fills the screen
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


## A game-placed trap that pins the heroine when she steps on it (one use).
class RoomTrap:
	var trap_id: StringName
	var cell: Vector2i
	var armed: bool = true

	func _init(p_id: StringName, p_cell: Vector2i) -> void:
		trap_id = p_id
		cell = p_cell


## A tick ended. `events` is what happened since the previous one, in order.
signal tick_completed(tick_index: int, events: Array[CombatEvent])
signal tick_mode_changed(new_mode: TickMode)

## Ticks a scent ping stays on the map.
const SCENT_PING_TTL_TICKS: int = 2

var map: SimGridMap
## The heroine's mana and Peak state (`GameState.heroine` in the game, a fresh one in tests).
var body: HeroineBody
var balance: BalanceConfig
var pins: PinSystem
## Everything that happened, in order (`CombatEvents`).
var log := CombatLog.new()
var fights := FightSystem.new()
var fires := FireSystem.new()
var companion: CompanionController
var protagonist: Protagonist
var heroine: Heroine
var enemies: Array[Enemy] = []
var fog_pings: Array[FogPing] = []
var room_traps: Array[RoomTrap] = []
var tick_count: int = 0
var is_game_over: bool = false
## Drives the random side of a knock-aside. Seed it for reproducible runs.
var rng := RandomNumberGenerator.new()
## Parameters the enemy AIs share (`Enemy.blackboard`).
var blackboard := SquadBlackboard.new()
## What the units' brains read (`Unit.decide`). Views and tests read it too.
var world: WorldView

var _tick_mode: TickMode = TickMode.STEP_DRIVEN
## The last answer of `get_player_seen_cells` and what he looked like when it was computed.
var _seen_cells: Dictionary[Vector2i, bool] = {}
var _seen_key: Array = []
## Each enemy's `State` when it was last logged (`_log_awareness_changes`).
var _logged_states: Dictionary[Enemy, Enemy.State] = {}


## `p_inventory` is what the protagonist carries in; without one he starts with empty hands.
func _init(p_map: SimGridMap, p_body: HeroineBody, p_balance: BalanceConfig, p_inventory: Inventory = null) -> void:
	map = p_map
	body = p_body
	balance = p_balance
	map.set_vision_min_coverage(balance.vision_tile_min_coverage)
	companion = CompanionController.new()
	protagonist = Protagonist.new()
	protagonist.inventory = p_inventory if p_inventory != null else Inventory.new(balance.heavy_slots_max)
	heroine = Heroine.new(body, companion)
	pins = PinSystem.new()
	world = WorldView.new(self)
	protagonist.energy.value = balance.base_tick_energy_threshold
	pins.changed.connect(_on_pins_changed)
	log.logged.connect(_on_event_logged)
	body.bind_combat(pins, log)


func place_units(p_cell: Vector2i, p_facing: Vector2, h_cell: Vector2i, h_facing: Vector2) -> void:
	protagonist.cell = p_cell
	protagonist.facing = p_facing
	protagonist.energy.value = balance.base_tick_energy_threshold
	heroine.cell = h_cell
	heroine.facing = h_facing
	heroine.steps_this_tick = 0
	heroine.energy.clear()


func add_enemy(enemy: Enemy) -> void:
	enemy.energy.clear()
	enemy.blackboard = blackboard
	enemies.append(enemy)
	_logged_states[enemy] = enemy.state


func add_room_trap(trap_id: StringName, cell: Vector2i) -> RoomTrap:
	var trap := RoomTrap.new(trap_id, cell)
	room_traps.append(trap)
	return trap


## Clears enemies, pins, fires, traps, pings, the log and the tick counter.
func reset_encounter() -> void:
	enemies.clear()
	_logged_states.clear()
	log.clear()
	fog_pings.clear()
	fires.clear()
	room_traps.clear()
	tick_count = 0
	is_game_over = false
	protagonist.is_downed = false
	blackboard.clear()
	fights.clear()
	pins.reset()


# ==============================================================================
# Tick mode
# ==============================================================================

func get_tick_mode() -> TickMode:
	return _tick_mode


## He counts as spotted while held or while any alerted enemy is going for him.
func is_protagonist_spotted() -> bool:
	if pins.is_protagonist_restrained():
		return true
	var heroine_pinned: bool = pins.is_heroine_pinned()
	for enemy in enemies:
		if enemy.is_alerted() and not world.is_engaged(enemy):
			if enemy.select_chase_target(heroine_pinned) == Enemy.ChaseTarget.PROTAGONIST:
				return true
	return false


func _on_pins_changed() -> void:
	body.refresh_telemetry()
	_update_tick_mode()


func _update_tick_mode() -> void:
	var mode: TickMode = TickMode.STEP_DRIVEN
	if pins.is_heroine_pinned() and not is_protagonist_spotted():
		mode = TickMode.OBSERVATION_LOOP
	if mode != _tick_mode:
		_tick_mode = mode
		tick_mode_changed.emit(mode)


# ==============================================================================
# The player's action
# ==============================================================================

## Applies one action of the protagonist's. He pays its energy, then ticks run until he can act again, so every
## action takes as long as it costs. Returns false (and spends nothing) when the action is not possible.
func perform(action: Action) -> bool:
	if is_game_over or not action.can_apply(self, protagonist):
		return false
	protagonist.energy.value -= action.get_energy_cost(self, protagonist)
	action.apply(self, protagonist)
	_log_awareness_changes()
	while protagonist.energy.value <= 0 and not is_game_over:
		advance_tick()
	return true


# ==============================================================================
# The combat tick
# ==============================================================================

## Runs one tick and returns what happened since the previous one.
func advance_tick() -> Array[CombatEvent]:
	tick_count += 1
	log.tick = tick_count
	heroine.steps_this_tick = 0

	# 1. Heroine body (may Peak and resolve the pin).
	body.process_combat_tick()

	# 2. Pin clock.
	_tick_heroine_pin()

	# 3. Actions.
	var grant: int = balance.base_tick_energy_threshold
	protagonist.energy.grant_capped(grant)
	heroine.energy.run_turn(grant, heroine.get_action_energy_cost(balance), _take_action.bind(heroine))
	for enemy in enemies.duplicate():
		enemy.energy.run_turn(grant, enemy.get_action_energy_cost(balance), _take_action.bind(enemy))
	_log_awareness_changes()

	# 4. Resolution.
	_burn_fires()
	_age_fog_pings()
	_resolve_fights()
	_emit_scent_pulse()
	_evaluate_enemy_vision()
	for enemy in enemies:
		check_contact(enemy)
	_log_awareness_changes()
	_update_tick_mode()

	# 5. Views.
	var events: Array[CombatEvent] = log.take_new()
	tick_completed.emit(tick_count, events)
	return events


func _tick_heroine_pin() -> void:
	if not pins.is_heroine_pinned():
		return
	var pinned_ticks: int = pins.count_pinned_tick()
	if body.can_heroine_self_unpin(pinned_ticks) and body.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
		_escape_dash()
	# A spend that triggers Peak has already resolved the pin through `_on_peak`.


## One action of an AI unit: the unit decides, the sim applies. Afterwards an enemy checks contact (unless it
## spent the action getting out of fire), and the heroine engages the enemy holding him if she is now next to it.
func _take_action(unit: Unit) -> void:
	var started_in_fire: bool = world.is_burning(unit.cell)
	var action: Action = unit.decide(world)
	if action != null:
		action.apply(self, unit)
		if action.ends_turn:
			unit.energy.clear()
	if unit is Enemy:
		if not started_in_fire:
			check_contact(unit as Enemy)
	elif unit == heroine:
		_engage_protagonist_holder()


# ==============================================================================
# Moving units
# ==============================================================================

## The one way a unit walks: a step onto the neighbouring `to_cell`. An enemy stepping onto the protagonist
## shoves him aside first. Refused (returns false) when another standing unit is still on the cell.
func move_unit(unit: Unit, to_cell: Vector2i) -> bool:
	if to_cell == unit.cell:
		return false
	if unit is Enemy and to_cell == protagonist.cell:
		_knock_aside_protagonist(unit as Enemy)
	if world.is_occupied(to_cell, unit):
		return false
	var from_cell: Vector2i = unit.cell
	unit.step_to(to_cell)
	log.add(CombatEvents.UnitMoved.new(unit, from_cell, to_cell, true))
	_on_unit_entered(unit)
	return true


## Puts a unit on a cell the caller has already chosen as free (a swap, a dash landing, a shove). The caller
## sets the facing.
func place_unit(unit: Unit, to_cell: Vector2i) -> void:
	if to_cell == unit.cell:
		return
	var from_cell: Vector2i = unit.cell
	unit.cell = to_cell
	log.add(CombatEvents.UnitMoved.new(unit, from_cell, to_cell, false))
	_on_unit_entered(unit)


## What a cell does to whoever arrives on it: a room trap catches the free heroine, contaminated water spoils
## the crystal he carries.
func _on_unit_entered(unit: Unit) -> void:
	if unit == heroine:
		_spring_trap_under_heroine()
	elif unit == protagonist and map.get_tile_type(protagonist.cell) == SimGridMap.TileType.CONTAMINATED_WATER:
		protagonist.inventory.contaminate_crystal()
	if unit == heroine or unit == protagonist:
		body.set_heroine_position_telemetry(
			maxf(1.0, map.grid_distance(protagonist.cell, heroine.cell)), map.is_cell_camera_lit(heroine.cell)
		)


## She reached the enemy holding him: it lets him go (he stays down) and fights her.
func _engage_protagonist_holder() -> void:
	var holder: Enemy = pins.protagonist_pinner
	if holder == null or not holder.is_active() or not world.heroine_can_act():
		return
	if map.manhattan_distance(holder.cell, heroine.cell) > 1:
		return
	_release_protagonist(true)
	start_fight(holder)


## The protagonist stands on the path of an enemy going for her: he is pushed `protagonist_knockaside_tiles`
## to a random side, perpendicular to the enemy's step. If both sides are blocked, they swap places.
func _knock_aside_protagonist(enemy: Enemy) -> void:
	var step: Vector2i = protagonist.cell - enemy.cell
	var sides: Array[Vector2i] = [Vector2i(-step.y, step.x), Vector2i(step.y, -step.x)]
	if rng.randi_range(0, 1) == 1:
		sides.reverse()
	var occupied: Dictionary[Vector2i, bool] = world.blockers_for(protagonist)
	for side in sides:
		var dest: Vector2i = protagonist.cell
		for _i in range(maxi(1, balance.protagonist_knockaside_tiles)):
			var nxt: Vector2i = dest + side
			if not map.can_move_between(dest, nxt) or occupied.has(nxt):
				break
			dest = nxt
		if dest != protagonist.cell:
			place_unit(protagonist, dest)
			return
	place_unit(protagonist, enemy.cell) # Both sides blocked: swap


## Pinners in fire let go, every enemy on a burning tile takes `molotov_fire_damage_per_tick`, the heroine on a
## burning tile pays `molotov_heroine_burn_mana_per_tick` (Game Over at `TIER_0`), then fires age.
func _burn_fires() -> void:
	_release_pinners_in_fire()
	var burning: Dictionary[Vector2i, bool] = world.get_burning_cells()
	for enemy in enemies:
		if enemy.is_active() and burning.has(enemy.cell):
			damage_enemy(enemy, balance.molotov_fire_damage_per_tick)
	if burning.has(heroine.cell):
		body.apply_fire_to_heroine(balance.molotov_heroine_burn_mana_per_tick)
	fires.age()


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
		if enemy.receive_mana_scent_pulse(world):
			fog_pings.append(FogPing.new(enemy.cell, FogPing.Kind.SCENT, SCENT_PING_TTL_TICKS))
			log.add(CombatEvents.ScentPicked.new(enemy))


func _evaluate_enemy_vision() -> void:
	for enemy in enemies:
		if enemy.is_active() and enemy == pins.protagonist_pinner:
			_check_release_protagonist_for_heroine(enemy)
			continue
		var seen: Enemy.VisionResult = enemy.evaluate_vision(world)
		if seen.transitioned_to_alert:
			_broadcast_alert(enemy, seen.target_cell, seen.target_is_heroine)


## Target priority rule 4: an enemy holding him lets go as soon as it sees her at `TIER_0_DEPLETED`.
func _check_release_protagonist_for_heroine(enemy: Enemy) -> void:
	if pins.is_heroine_pinned() or body.outfit_integrity_tier != HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED:
		return
	if not map.is_cell_in_vision_cone(enemy.cell, enemy.facing, heroine.cell, enemy.type.vision_tiles, balance.vision_cone_angle_deg, false, heroine.is_crouching):
		return
	_release_protagonist()
	enemy.alert_on(heroine.cell, true)


func _broadcast_alert(source: Enemy, target_cell: Vector2i, target_is_heroine: bool) -> void:
	for other in enemies:
		if other == source or not other.is_active() or world.is_engaged(other):
			continue
		if Grid.within(source.cell, other.cell, balance.enemy_alert_broadcast_tiles):
			other.alert_on(target_cell, target_is_heroine)


## Logs every enemy whose `State` changed since the last call (it noticed someone, raised the alarm, lost the
## trail). Brains change their own state while deciding, so the sim compares instead of logging at each place.
func _log_awareness_changes() -> void:
	for enemy in enemies:
		var before: Enemy.State = _logged_states.get(enemy, enemy.state)
		if before != enemy.state and enemy.is_active():
			log.add(CombatEvents.AwarenessChanged.new(enemy, before, enemy.state))
		_logged_states[enemy] = enemy.state


# ==============================================================================
# Contact, fights and pins
# ==============================================================================

## An ALERT enemy next to the free heroine makes contact: inside her cone she sees it coming and a fight
## starts; from her blind spot, or while she is collapsed, it pins her. An ALERT enemy going for the
## protagonist pins him on contact. Enemies standing in fire cannot grab anyone.
func check_contact(enemy: Enemy) -> void:
	if not enemy.is_alerted() or world.is_engaged(enemy) or world.is_burning(enemy.cell):
		return
	if not pins.is_heroine_pinned() and map.manhattan_distance(enemy.cell, heroine.cell) <= 1:
		if body.is_heroine_collapsed() or not world.heroine_sees(enemy.cell):
			_pin_heroine(enemy)
		else:
			start_fight(enemy)
		return
	if pins.is_protagonist_restrained() or map.manhattan_distance(enemy.cell, protagonist.cell) > 1:
		return
	if enemy.select_chase_target(pins.is_heroine_pinned()) == Enemy.ChaseTarget.PROTAGONIST:
		enemy.face_toward_cell(protagonist.cell)
		pins.set_protagonist_restrained(true, enemy)
		log.add(CombatEvents.ProtagonistHeld.new(enemy))


func _pin_heroine(enemy: Enemy) -> void:
	break_off_fights()
	enemy.face_toward_cell(heroine.cell)
	body.set_holding_close(false)
	pins.start_heroine_pin(enemy)
	log.add(CombatEvents.PinStarted.new(enemy))


## `enemy` is now in an ordinary fight with her. A fighter is always `ALERT`.
func start_fight(enemy: Enemy) -> void:
	enemy.state = Enemy.State.ALERT
	enemy.face_toward_cell(heroine.cell)
	if not fights.has(enemy):
		fights.start(enemy)
		log.add(CombatEvents.FightStarted.new(enemy))


## `unit` walks out of the fight: the heroine breaks off every fight, an enemy goes back to chasing her.
func leave_fight(unit: Unit) -> void:
	if unit == heroine:
		break_off_fights()
	elif unit is Enemy and fights.has(unit as Enemy):
		_end_fight(unit as Enemy)


## Every enemy fighting her goes back to chasing her (she was pinned, she collapsed, or she moved away).
func break_off_fights() -> void:
	for enemy in world.get_fighting_enemies():
		_end_fight(enemy)


func _end_fight(enemy: Enemy) -> void:
	fights.end(enemy)
	enemy.alert_on(heroine.cell, true)
	log.add(CombatEvents.FightEnded.new(enemy))


## The one way an enemy loses HP. `attacker` is null for fire. Returns true when this drops it.
func damage_enemy(enemy: Enemy, amount: float, attacker: Unit = null) -> bool:
	if not enemy.is_active():
		return false
	var dropped: bool = enemy.take_damage(amount)
	log.add(CombatEvents.Hit.new(attacker, enemy, amount))
	if dropped:
		log.add(CombatEvents.EnemyDown.new(enemy))
	return dropped


## The fights of this tick. Fighters she has left behind chase again; she takes on the enemy holding him once
## she is next to it; then one exchange of blows (`FightSystem.exchange_blows`). A Peak from the hits
## incapacitates nobody: the fighters let go and the contact rule pins her.
func _resolve_fights() -> void:
	for enemy in world.get_fighting_enemies():
		if map.manhattan_distance(enemy.cell, heroine.cell) > 1:
			_end_fight(enemy) # She is gone (dash, knock-back): chase again
	if not world.heroine_can_act():
		break_off_fights()
		return
	_engage_protagonist_holder()
	fights.exchange_blows(self)
	if body.is_heroine_collapsed():
		break_off_fights()


## What her body reports into the log is acted on at once: a Peak resolves the pin in the middle of whatever
## spent the mana, and fire on her at `TIER_0` ends the combat.
func _on_event_logged(event: CombatEvent) -> void:
	if event is CombatEvents.Peak:
		_on_peak()
	elif event is CombatEvents.GameOver:
		is_game_over = true


func _on_peak() -> void:
	if pins.is_heroine_pinned():
		_resolve_heroine_pin(PinSystem.Resolution.PEAK)
	break_off_fights()


## Ends the heroine pin and applies its consequences.
## - PEAK: the discharge incapacitates the pinning enemy (zero knockback; a trap is simply spent).
##   While she is collapsed, the next enemy to make contact pins her (`check_contact`).
## - SELF_UNPIN: the attacker is now in an ordinary fight with her.
## - FIRE: the attacker lets go and stays alerted.
func _resolve_heroine_pin(resolution: PinSystem.Resolution) -> void:
	var attacker: Enemy = pins.end_heroine_pin()
	if attacker != null and attacker.is_active():
		match resolution:
			PinSystem.Resolution.PEAK:
				attacker.incapacitate()
				log.add(CombatEvents.EnemyDown.new(attacker))
			PinSystem.Resolution.SELF_UNPIN:
				start_fight(attacker)
			PinSystem.Resolution.FIRE:
				attacker.alert_on(heroine.cell, true)
	log.add(CombatEvents.PinEnded.new(resolution, attacker))


## Re-checks self-unpin right away (after a crystal restored her mana). Returns true if she was eligible.
func try_self_unpin_now() -> bool:
	if not pins.is_heroine_pinned() or not body.can_heroine_self_unpin(pins.heroine_pin_ticks):
		return false
	if body.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
		_escape_dash()
	return true


## Right after a self-unpin her AI may turn or dash so every engaged enemy is in front of her
## (`CompanionController.plan_escape_dash`, `docs/design/heroine.md`).
func _escape_dash() -> void:
	var action: Action = companion.plan_escape_dash(world)
	if action != null:
		action.apply(self, heroine)


## Ends his pin. `leaves_him_down` (she fought his attacker off) keeps him incapacitated until she revives him.
func _release_protagonist(leaves_him_down: bool = false) -> void:
	var holder: Enemy = pins.protagonist_pinner
	protagonist.is_downed = protagonist.is_downed or leaves_him_down
	pins.set_protagonist_restrained(false)
	if holder != null and holder.is_active():
		holder.alert_on(protagonist.cell, false)
	log.add(CombatEvents.ProtagonistReleased.new(holder, leaves_him_down))


## A pinning enemy standing in fire lets go.
func _release_pinners_in_fire() -> void:
	if pins.is_heroine_pinned() and pins.heroine_pinner != null and world.is_burning(pins.heroine_pinner.cell):
		_resolve_heroine_pin(PinSystem.Resolution.FIRE)
	if pins.is_protagonist_restrained() and pins.protagonist_pinner != null and world.is_burning(pins.protagonist_pinner.cell):
		_release_protagonist()


## Room traps catch her when she enters their cell while she is free.
func _spring_trap_under_heroine() -> void:
	if pins.is_heroine_pinned():
		return
	for trap in room_traps:
		if trap.armed and trap.cell == heroine.cell:
			trap.armed = false
			break_off_fights()
			body.set_holding_close(false)
			pins.start_heroine_pin(null, trap.trap_id)
			log.add(CombatEvents.TrapSprung.new(trap.trap_id, trap.cell))
			log.add(CombatEvents.PinStarted.new(null, trap.trap_id))
			return


# ==============================================================================
# Player commands: one call per input, each a thin wrapper around `perform`
# ==============================================================================

## Moves him one tile. While he is held or down, a direction key passes a tick without moving him.
func command_move(move_delta: Vector2i) -> bool:
	if pins.is_protagonist_restrained() or protagonist.is_downed:
		perform(WaitAction.new())
		return false
	return perform(MoveAction.new(move_delta))


func command_wait() -> void:
	perform(WaitAction.new())


## Returns whether they are crouching afterwards.
func command_toggle_crouch() -> bool:
	perform(ToggleCrouchAction.new())
	return protagonist.is_crouching


## Returns whether the stance changed.
func command_toggle_heroine_mode() -> bool:
	return perform(ToggleStanceAction.new())


## Returns whether `[Hold Close]` is active afterwards (always false while she is pinned).
func command_hold_close(enabled: bool) -> bool:
	return perform(HoldCloseAction.new(enabled)) and body.is_holding_close


func command_dash() -> bool:
	return perform(DashStrikeAction.new())


func command_use_item(item: Item, target_cell: Vector2i = Grid.NO_CELL) -> bool:
	return perform(UseItemAction.new(item, target_cell))


# ==============================================================================
# Fire and dash helpers used by the actions
# ==============================================================================

## Sets `cells` on fire for `duration_ticks`. Burning cells block pathfinding, give light and deal
## `molotov_fire_damage_per_tick` to enemies on them, who run for the nearest tile out; a pinning enemy in fire
## lets go. If she is in it, her uniform shields her (`TIER_1`+) or, at `TIER_0`, it is the Combat Game Over.
func ignite(cells: Array[Vector2i], duration_ticks: int) -> void:
	fires.ignite(cells, duration_ticks)
	log.add(CombatEvents.FireStarted.new(cells, duration_ticks))
	if world.is_burning(heroine.cell):
		body.apply_molotov_to_heroine()
	_release_pinners_in_fire()


## The free cell next to `target_cell` closest to her (her own cell if none is free).
func landing_next_to(target_cell: Vector2i) -> Vector2i:
	var solid: Dictionary[Vector2i, bool] = world.blockers_for(heroine)
	var best: Vector2i = heroine.cell
	var best_dist: float = INF
	for d in Grid.CARDINALS:
		var cand: Vector2i = target_cell + d
		if cand != heroine.cell and (not map.is_walkable(cand) or solid.has(cand)):
			continue
		var dist: float = map.grid_distance(cand, heroine.cell)
		if dist < best_dist:
			best = cand
			best_dist = dist
	return best


# ==============================================================================
# What the player sees (for the views)
# ==============================================================================

## His vision cone (tile units). `into_blockers` extends it across the first wall or prop it hits (for lighting).
func get_player_cone_polygon(into_blockers: bool = false) -> PackedVector2Array:
	var p: Protagonist = protagonist
	var range_tiles: float = balance.player_vision_crouching_tiles if p.is_crouching else balance.player_vision_standing_tiles
	return map.get_vision_polygon(map.cell_center(p.cell), p.facing, range_tiles, balance.vision_cone_angle_deg, p.is_crouching, into_blockers)


## His sense halo all around him (tile units, a full circle of `player_sense_halo_tiles`; walls still block).
func get_player_halo_polygon(into_blockers: bool = false) -> PackedVector2Array:
	var p: Protagonist = protagonist
	return map.get_vision_polygon(map.cell_center(p.cell), Vector2.ZERO, balance.player_sense_halo_tiles, 360.0, p.is_crouching, into_blockers)


## Walkable tiles he sees with his own eyes: his cone, his halo and his own tile (camera and fire light not
## included; see `WorldView.is_cell_lit`). Kept until he moves, turns or crouches; read it, do not change it.
func get_player_seen_cells() -> Dictionary[Vector2i, bool]:
	var key: Array = [protagonist.cell, protagonist.facing, protagonist.is_crouching]
	if key == _seen_key:
		return _seen_cells
	_seen_key = key
	_seen_cells = {protagonist.cell: true}
	for c in map.compute_covered_cells(get_player_cone_polygon()):
		_seen_cells[c] = true
	for c in map.compute_covered_cells(get_player_halo_polygon()):
		_seen_cells[c] = true
	return _seen_cells


## Fog of war: the player sees a cell inside his own sight or in camera or fire light. Her sight is never shared.
func is_cell_visible_to_player(cell: Vector2i) -> bool:
	return get_player_seen_cells().has(cell) or world.is_cell_lit(cell)


## An enemy shows only when the player sees its cell, or while it holds someone. In unlit fog it is hidden
## (only its `~` ping shows).
func is_enemy_visible_to_player(enemy: Enemy) -> bool:
	return enemy != null and (pins.is_pinner(enemy) or is_cell_visible_to_player(enemy.cell))


## Visible, or marked by a fog ping on its cell.
func is_enemy_detected_by_player(enemy: Enemy) -> bool:
	return enemy != null and (is_enemy_visible_to_player(enemy) or has_fog_ping_at(enemy.cell))


## The first enemy a Dash-Strike could hit right now, or null.
func find_dash_target() -> Enemy:
	for enemy in enemies:
		if companion.can_dash_strike(world, enemy):
			return enemy
	return null


func has_fog_ping_at(cell: Vector2i) -> bool:
	for ping in fog_pings:
		if ping.cell == cell:
			return true
	return false
