class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; applies every action and
## decides every outcome. Units decide what to do (`Unit.decide`, reading `world`); the player's actions come in
## through `perform`. Views (`TacticalGrid`, `StealthSandboxController`) read this object and draw; `TickManager`
## only decides *when* a tick runs (auto-play); `EventDirector` presents what happened.
## The rules are in `docs/design/combat.md`, `mana.md`, `heroine.md` and `stealth.md`.
##
## The protagonist acts between ticks: `perform` applies his action, he pays its energy, and ticks run until he
## can act again (a crouched step costs two ticks' worth). One combat tick (`advance_tick`) runs in this order:
##   1. Heroine body: `HeroineBody.process_combat_tick()` (cooldowns, collapse and stand-up, pin / hold / suppress
##      instability). A Peak resolves the pin at once (`_on_peak_triggered`).
##   2. Pin clock: count the pinned tick; she self-unpins if `HeroineBody.can_heroine_self_unpin` allows it,
##      and may escape-dash on the same tick.
##   3. Actions: every unit gets `base_tick_energy_threshold` energy. The heroine, then the enemies in list order,
##      act while they can pay their current cost: each action is decided by the unit and applied here
##      (`_take_action`). After an enemy's action it checks contact (fight or pin by her facing).
##   4. Resolution: fire burns (pinners let go, enemies take damage) and dies down, fog pings age, fights exchange
##      blows, the scent pulse fires, enemies look (and remember), alerts spread, and every alerted enemy checks
##      contact.
##   5. `tick_completed` is emitted for the views.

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


## A burning Molotov area. Burning cells block pathfinding and give light.
class FireZone:
	var cells: Array[Vector2i] = []
	var ttl_ticks: int


## A game-placed trap that pins the heroine when she steps on it (one use).
class RoomTrap:
	var trap_id: StringName
	var cell: Vector2i
	var armed: bool = true

	func _init(p_id: StringName, p_cell: Vector2i) -> void:
		trap_id = p_id
		cell = p_cell


signal tick_completed(tick_index: int)
signal tick_mode_changed(new_mode: TickMode)
signal heroine_pin_started(attacker: Enemy, trap_id: StringName)
signal pin_resolved(resolution: PinSystem.Resolution)
signal protagonist_pin_changed(is_pinned: bool)
signal protagonist_revived()
signal trap_triggered(trap: RoomTrap)
signal game_over()

## Ticks a scent ping stays on the map.
const SCENT_PING_TTL_TICKS: int = 2

var map: SimGridMap
## The heroine's mana, Peak and crystal state (`GameState.heroine` in the game, a fresh one in tests).
var body: HeroineBody
var balance: BalanceConfig
var pins: PinSystem
var companion: CompanionController
var protagonist: Protagonist
var heroine: Heroine
var enemies: Array[Enemy] = []
var fog_pings: Array[FogPing] = []
var fires: Array[FireZone] = []
var room_traps: Array[RoomTrap] = []
var tick_count: int = 0
var is_game_over: bool = false
## Molotovs the protagonist carries.
var molotov_count: int = 0
## Drives the random side of a knock-aside. Seed it for reproducible runs.
var rng := RandomNumberGenerator.new()
## Parameters the enemy AIs share (`Enemy.blackboard`).
var blackboard := SquadBlackboard.new()
## What the units' brains read (`Unit.decide`). Views and tests read it too.
var world: WorldView

var _tick_mode: TickMode = TickMode.STEP_DRIVEN


func _init(p_map: SimGridMap, p_body: HeroineBody, p_balance: BalanceConfig) -> void:
	map = p_map
	body = p_body
	balance = p_balance
	map.set_vision_min_coverage(balance.vision_tile_min_coverage)
	companion = CompanionController.new()
	protagonist = Protagonist.new()
	heroine = Heroine.new(body, companion)
	pins = PinSystem.new()
	world = WorldView.new(self)
	protagonist.energy.value = balance.base_tick_energy_threshold
	pins.changed.connect(_on_pins_changed)
	body.bind_pin_system(pins)
	body.peak_triggered.connect(_on_peak_triggered)
	body.combat_friendly_fire_game_over.connect(_on_friendly_fire_game_over)


## Disconnects from the `HeroineBody`. Call before dropping a sim whose body lives on (`GameState.heroine`).
func release() -> void:
	if body.peak_triggered.is_connected(_on_peak_triggered):
		body.peak_triggered.disconnect(_on_peak_triggered)
	if body.combat_friendly_fire_game_over.is_connected(_on_friendly_fire_game_over):
		body.combat_friendly_fire_game_over.disconnect(_on_friendly_fire_game_over)
	if body.get_pin_system() == pins:
		body.bind_pin_system(null)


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
	enemy.apply_type_stats(balance)
	enemies.append(enemy)


func add_room_trap(trap_id: StringName, cell: Vector2i) -> RoomTrap:
	var trap := RoomTrap.new(trap_id, cell)
	room_traps.append(trap)
	return trap


## Clears enemies, pins, fires, traps, pings and the tick counter.
func reset_encounter() -> void:
	enemies.clear()
	fog_pings.clear()
	fires.clear()
	room_traps.clear()
	tick_count = 0
	is_game_over = false
	protagonist.is_downed = false
	blackboard.clear()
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
		if enemy.is_active() and enemy.state == Enemy.State.ALERT:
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
	while protagonist.energy.value <= 0 and not is_game_over:
		advance_tick()
	return true


# ==============================================================================
# The combat tick
# ==============================================================================

func advance_tick() -> void:
	tick_count += 1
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

	# 4. Resolution.
	_burn_fires()
	_age_fog_pings()
	_resolve_fights()
	_emit_scent_pulse()
	_evaluate_enemy_vision()
	for enemy in enemies:
		check_contact(enemy)
	_update_tick_mode()

	# 5. Views.
	tick_completed.emit(tick_count)


func _tick_heroine_pin() -> void:
	if not pins.is_heroine_pinned():
		return
	var pinned_ticks: int = pins.count_pinned_tick()
	if body.can_heroine_self_unpin(pinned_ticks) and body.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
		_escape_dash()
	# A spend that triggers Peak has already resolved the pin through `_on_peak_triggered`.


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
	unit.step_to(to_cell)
	_on_unit_entered(unit)
	return true


## Puts a unit on a cell the caller has already chosen as free (a swap, a dash landing, a shove). The caller
## sets the facing.
func place_unit(unit: Unit, to_cell: Vector2i) -> void:
	if to_cell == unit.cell:
		return
	unit.cell = to_cell
	_on_unit_entered(unit)


## What a cell does to whoever arrives on it: a room trap catches the free heroine, contaminated water spoils
## the crystal he carries.
func _on_unit_entered(unit: Unit) -> void:
	if unit == heroine:
		_spring_trap_under_heroine()
	elif unit == protagonist and map.get_tile_type(protagonist.cell) == SimGridMap.TileType.CONTAMINATED_WATER:
		body.contaminate_crystal()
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
			enemy.take_damage(balance.molotov_fire_damage_per_tick)
	if burning.has(heroine.cell):
		body.apply_fire_to_heroine(balance.molotov_heroine_burn_mana_per_tick)
	for i in range(fires.size() - 1, -1, -1):
		fires[i].ttl_ticks -= 1
		if fires[i].ttl_ticks <= 0:
			fires.remove_at(i)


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


func _evaluate_enemy_vision() -> void:
	for enemy in enemies:
		if enemy.is_active() and enemy.state == Enemy.State.PINNING_PROTAGONIST:
			_check_release_protagonist_for_heroine(enemy)
			continue
		var seen: Enemy.VisionResult = enemy.evaluate_vision(world)
		if seen.transitioned_to_alert:
			_broadcast_alert(enemy, seen.target_cell, seen.target_is_heroine)


## Target priority rule 4: an enemy holding him lets go as soon as it sees her at `TIER_0_DEPLETED`.
func _check_release_protagonist_for_heroine(enemy: Enemy) -> void:
	if pins.is_heroine_pinned() or body.outfit_integrity_tier != HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED:
		return
	if not map.is_cell_in_vision_cone(enemy.cell, enemy.facing, heroine.cell, balance.enemy_vision_tiles, balance.vision_cone_angle_deg, false, heroine.is_crouching):
		return
	_release_protagonist()
	enemy.alert_on(heroine.cell, true)


func _broadcast_alert(source: Enemy, target_cell: Vector2i, target_is_heroine: bool) -> void:
	for other in enemies:
		if other == source or not other.is_active() or other.is_engaged():
			continue
		if Grid.within(source.cell, other.cell, balance.enemy_alert_broadcast_tiles):
			other.alert_on(target_cell, target_is_heroine)


# ==============================================================================
# Contact, fights and pins
# ==============================================================================

## An ALERT enemy next to the free heroine makes contact: inside her cone she sees it coming and a fight
## starts; from her blind spot, or while she is collapsed, it pins her. An ALERT enemy going for the
## protagonist pins him on contact. Enemies standing in fire cannot grab anyone.
func check_contact(enemy: Enemy) -> void:
	if not enemy.is_active() or enemy.state != Enemy.State.ALERT or world.is_burning(enemy.cell):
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
		enemy.state = Enemy.State.PINNING_PROTAGONIST
		enemy.face_toward_cell(protagonist.cell)
		pins.set_protagonist_restrained(true, enemy)
		protagonist_pin_changed.emit(true)


func _pin_heroine(enemy: Enemy) -> void:
	break_off_fights()
	enemy.state = Enemy.State.PINNING_HEROINE
	enemy.face_toward_cell(heroine.cell)
	body.set_holding_close(false)
	pins.start_heroine_pin(enemy)
	heroine_pin_started.emit(enemy, &"")


func start_fight(enemy: Enemy) -> void:
	enemy.state = Enemy.State.HARD_FIGHT
	enemy.face_toward_cell(heroine.cell)


## Every enemy fighting her goes back to `ALERT` (she was pinned, she collapsed, or she moved away).
func break_off_fights() -> void:
	for enemy in world.get_fighting_enemies():
		enemy.alert_on(heroine.cell, true)


## One exchange per tick. She strikes first (her target: the first enemy fighting her; his attacker becomes one
## once she reaches it), then every enemy fighting her lands a hit. Each of her attacks costs
## `heroine_attack_mana_cost`, each hit on her costs the enemy's `attack_mana_cost`, so a long fight drives her
## to a Peak. A Peak from hits incapacitates nobody: the fighters let go and the contact rule pins her.
func _resolve_fights() -> void:
	for enemy in world.get_fighting_enemies():
		if map.manhattan_distance(enemy.cell, heroine.cell) > 1:
			enemy.alert_on(heroine.cell, true) # She is gone (dash, knock-back): chase again
	if not world.heroine_can_act():
		break_off_fights()
		return
	_engage_protagonist_holder()

	var fighters: Array[Enemy] = world.get_fighting_enemies()
	if fighters.is_empty():
		return
	var target: Enemy = fighters[0]
	heroine.face_cell(target.cell)
	var damage: float = balance.heroine_attack_damage * body.get_heroine_damage_multiplier()
	if target.is_alerted():
		damage *= balance.alerted_damage_multiplier
	body.spend_mana(balance.heroine_attack_mana_cost)
	target.take_damage(damage)

	for enemy in world.get_fighting_enemies():
		if body.is_heroine_collapsed():
			break
		body.spend_mana(enemy.attack_mana_cost)
	if body.is_heroine_collapsed():
		break_off_fights()


func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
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
			PinSystem.Resolution.SELF_UNPIN:
				start_fight(attacker)
			PinSystem.Resolution.FIRE:
				attacker.alert_on(heroine.cell, true)
	pin_resolved.emit(resolution)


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
	if holder != null and holder.is_active() and holder.state == Enemy.State.PINNING_PROTAGONIST:
		holder.alert_on(protagonist.cell, false)
	protagonist_pin_changed.emit(false)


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
			trap_triggered.emit(trap)
			heroine_pin_started.emit(null, trap.trap_id)
			return


func _on_friendly_fire_game_over() -> void:
	is_game_over = true
	game_over.emit()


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


func command_use_crystal() -> bool:
	return perform(UseCrystalAction.new())


func command_throw_molotov(target_cell: Vector2i) -> bool:
	return perform(ThrowMolotovAction.new(target_cell))


# ==============================================================================
# Fire and dash helpers used by the actions
# ==============================================================================

## Sets `cells` on fire for `duration_ticks`. Burning cells block pathfinding, give light and deal
## `molotov_fire_damage_per_tick` to enemies on them, who run for the nearest tile out; a pinning enemy in fire
## lets go. If she is in it, her uniform shields her (`TIER_1`+) or, at `TIER_0`, it is the Combat Game Over.
func ignite(cells: Array[Vector2i], duration_ticks: int) -> void:
	var zone := FireZone.new()
	zone.cells = cells
	zone.ttl_ticks = duration_ticks
	fires.append(zone)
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


## Walkable cells a Molotov landing on `target_cell` would set on fire.
func get_molotov_area(target_cell: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var half: int = balance.molotov_size_tiles / 2
	for dy in range(-half, half + 1):
		for dx in range(-half, half + 1):
			var c: Vector2i = target_cell + Vector2i(dx, dy)
			if map.is_walkable(c):
				cells.append(c)
	return cells


## Where `[2]` throws in the sandbox: on whoever holds one of them, else nowhere (`Grid.NO_CELL`).
func default_molotov_target() -> Vector2i:
	if pins.heroine_pinner != null:
		return pins.heroine_pinner.cell
	if pins.protagonist_pinner != null:
		return pins.protagonist_pinner.cell
	return Grid.NO_CELL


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
## included; see `WorldView.is_cell_lit`).
func get_player_seen_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {protagonist.cell: true}
	for c in map.compute_covered_cells(get_player_cone_polygon()):
		cells[c] = true
	for c in map.compute_covered_cells(get_player_halo_polygon()):
		cells[c] = true
	return cells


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
