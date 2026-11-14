class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; decides every outcome.
## Views (`TacticalGrid`, `StealthSandboxController`) read this object and draw; `TickManager` only decides
## *when* a tick runs (auto-play); `EventDirector` presents what happened.
## The rules are in `docs/design/combat.md`, `mana.md`, `heroine.md` and `stealth.md`.
##
## One combat tick (`advance_tick`) always runs in this order:
##   1. Heroine body: `HeroineBody.process_combat_tick()` (cooldowns, collapse and stand-up, pin / hold / suppress
##      instability). A Peak resolves the pin at once (`_on_peak_triggered`).
##   2. Pin clock: count the pinned tick; she self-unpins if `HeroineBody.can_heroine_self_unpin` allows it,
##      and may escape-dash on the same tick.
##   3. Actions: every unit gets `base_tick_energy_threshold` energy and acts while it can pay its current
##      cost. Heroine first, then enemies in list order. Enemies standing in fire run out of it; other enemy
##      moves can knock the protagonist aside and make contact (fight or pin by her facing).
##   4. Resolution: fire burns (pinners let go, enemies take damage) and dies down, fog pings age, fights exchange blows, the scent pulse
##      fires, enemies look (and remember), alerts spread, and every alerted enemy checks contact.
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
var enemies: Array[PatrolEnemy] = []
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

var _tick_mode: TickMode = TickMode.STEP_DRIVEN


func _init(p_map: SimGridMap, p_body: HeroineBody, p_balance: BalanceConfig) -> void:
	map = p_map
	body = p_body
	balance = p_balance
	map.set_vision_min_coverage(balance.vision_tile_min_coverage)
	protagonist = Protagonist.new()
	heroine = Heroine.new()
	companion = CompanionController.new(heroine, body, balance)
	pins = PinSystem.new()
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
	protagonist.energy.clear()
	heroine.cell = h_cell
	heroine.facing = h_facing
	heroine.steps_this_tick = 0
	heroine.moved_with_protagonist = false
	heroine.energy.clear()


func add_enemy(enemy: PatrolEnemy) -> void:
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


## Spends the combat ticks a player action costs. Time works the same in every mode.
func spend_player_ticks(count: int) -> void:
	for _i in range(maxi(1, count)):
		if is_game_over:
			return
		advance_tick()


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
	heroine.energy.run_turn(grant, companion.get_heroine_move_energy_cost(), _heroine_action)
	for enemy in enemies.duplicate():
		enemy.energy.run_turn(grant, enemy.get_action_energy_cost(balance), _enemy_action.bind(enemy))

	# 4. Resolution.
	_burn_fires()
	_age_fog_pings()
	_resolve_fights()
	_emit_scent_pulse()
	_evaluate_enemy_vision()
	for enemy in enemies:
		_check_contact(enemy)
	_update_tick_mode()

	# 5. Views.
	tick_completed.emit(tick_count)


func _tick_heroine_pin() -> void:
	if not pins.is_heroine_pinned():
		return
	var pinned_ticks: int = pins.count_pinned_tick()
	if body.can_heroine_self_unpin(pinned_ticks) and body.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
		_try_escape_dash()
	# A spend that triggers Peak has already resolved the pin through `_on_peak_triggered`.


func _heroine_action() -> void:
	if heroine.moved_with_protagonist or not _heroine_can_act():
		heroine.energy.clear()
		return

	# Standing in fire: get out first, even mid-fight (the fighters follow and re-engage).
	if is_burning(heroine.cell):
		var units: Dictionary[Vector2i, bool] = get_active_enemy_cells()
		units[protagonist.cell] = true
		var exit: Array[Vector2i] = map.find_exit_path(heroine.cell, get_burning_cells(), units)
		if exit.size() >= 2:
			_disengage_fighters()
			_move_heroine(exit[1])
			return

	if is_heroine_fighting():
		heroine.energy.clear()
		return

	# He is held: she drops everything and goes for his attacker; reaching it turns it into a fight.
	if pins.is_protagonist_restrained() and pins.protagonist_pinner != null:
		_step_heroine_toward(pins.protagonist_pinner.cell)
		_engage_protagonist_holder()
		return

	# He is down: she goes to him and brings him back.
	if protagonist.is_downed:
		if map.manhattan_distance(heroine.cell, protagonist.cell) <= 1:
			_revive_protagonist()
			heroine.energy.clear()
		else:
			_step_heroine_toward(protagonist.cell)
		return

	if heroine.stance != Heroine.Stance.PASSIVE_FOLLOW or map.manhattan_distance(protagonist.cell, heroine.cell) <= balance.companion_leash_tiles:
		heroine.energy.clear() # Not regrouping: the 1,1,1,2 cadence starts cleanly when she separates
		return

	var prev_cell: Vector2i = heroine.cell
	var next_cell: Vector2i = companion.step_heroine_follow_ai(
		map, prev_cell, protagonist.cell, get_active_enemy_cells(), false, get_enemy_vision_cells(),
		heroine.steps_this_tick, true, get_burning_cells()
	)
	if next_cell != prev_cell:
		_move_heroine(next_cell)
		heroine.steps_this_tick += 1
		if map.manhattan_distance(protagonist.cell, heroine.cell) <= balance.companion_leash_tiles:
			heroine.energy.clear()
	elif heroine.steps_this_tick >= 1:
		heroine.energy.clear() # Braked before the 2nd step


## Free and standing (not pinned, not collapsed).
func _heroine_can_act() -> bool:
	return not pins.is_heroine_pinned() and not body.is_heroine_collapsed()


func _move_heroine(next_cell: Vector2i) -> void:
	if next_cell == heroine.cell:
		return
	heroine.facing = Vector2(next_cell - heroine.cell).normalized()
	heroine.cell = next_cell
	_on_heroine_entered_cell()


## One step toward a free cell next to `target_cell`; ends her turn when she is there or has no way there.
func _step_heroine_toward(target_cell: Vector2i) -> void:
	var next: Vector2i = companion.step_toward_contact(map, heroine.cell, target_cell, _solid_for_heroine())
	if next != heroine.cell:
		_move_heroine(next)
	else:
		heroine.energy.clear()


## She reached the enemy holding him: it lets him go (he stays down) and fights her.
func _engage_protagonist_holder() -> void:
	var holder: Enemy = pins.protagonist_pinner
	if holder == null or not holder.is_active() or not _heroine_can_act():
		return
	if map.manhattan_distance(holder.cell, heroine.cell) > 1:
		return
	_release_protagonist(true)
	_start_fight(holder)


func _revive_protagonist() -> void:
	heroine.face_cell(protagonist.cell)
	body.spend_mana(balance.protagonist_revive_mana_cost)
	protagonist.is_downed = false
	protagonist_revived.emit()


func _solid_for_heroine() -> Dictionary[Vector2i, bool]:
	var solid: Dictionary[Vector2i, bool] = get_active_enemy_cells()
	solid.merge(get_burning_cells())
	solid[protagonist.cell] = true
	return solid


func _enemy_action(enemy: PatrolEnemy) -> void:
	if enemy.is_active() and not enemy.is_pinning() and is_burning(enemy.cell):
		_flee_fire(enemy)
		return
	blackboard.clear_post(enemy.enemy_id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	var goal: Vector2i = enemy.decide_goal(pins.is_heroine_pinned(), body.aura_scent_radius <= 0.01)
	if goal == Grid.NO_CELL:
		return
	var target: Enemy.ChaseTarget = enemy.select_chase_target(pins.is_heroine_pinned()) if enemy.state == Enemy.State.ALERT else Enemy.ChaseTarget.NONE
	var solid: Dictionary[Vector2i, bool] = get_burning_cells()
	solid[heroine.cell] = true
	if target != Enemy.ChaseTarget.HEROINE and goal != protagonist.cell:
		solid[protagonist.cell] = true # Only an enemy going for her shoves him aside
	solid.erase(goal)
	var next: Vector2i = enemy.next_step_toward(map, goal, solid)
	if next == enemy.cell or next == heroine.cell:
		_check_contact(enemy)
		return
	if next == protagonist.cell:
		if target != Enemy.ChaseTarget.HEROINE:
			_check_contact(enemy)
			return
		_knock_aside_protagonist(enemy)
	enemy.move_to(next)
	enemy.after_move(goal)
	_check_contact(enemy)


## The protagonist stands on the path of an enemy going for her: he is pushed `protagonist_knockaside_tiles`
## to a random side, perpendicular to the enemy's step. If both sides are blocked, they swap places.
func _knock_aside_protagonist(enemy: Enemy) -> void:
	var step: Vector2i = protagonist.cell - enemy.cell
	var sides: Array[Vector2i] = [Vector2i(-step.y, step.x), Vector2i(step.y, -step.x)]
	if rng.randi_range(0, 1) == 1:
		sides.reverse()
	var occupied: Dictionary[Vector2i, bool] = get_active_enemy_cells()
	occupied.merge(get_burning_cells())
	occupied[heroine.cell] = true
	for side in sides:
		var dest: Vector2i = protagonist.cell
		for _i in range(maxi(1, balance.protagonist_knockaside_tiles)):
			var nxt: Vector2i = dest + side
			if not map.can_move_between(dest, nxt) or occupied.has(nxt):
				break
			dest = nxt
		if dest != protagonist.cell:
			protagonist.cell = dest
			return
	protagonist.cell = enemy.cell # Both sides blocked: swap


## An enemy in fire stops whatever it was doing and runs for the nearest tile out of it.
func _flee_fire(enemy: PatrolEnemy) -> void:
	if enemy.state == Enemy.State.HARD_FIGHT:
		enemy.alert_on(heroine.cell, true)
	var solid: Dictionary[Vector2i, bool] = get_active_enemy_cells()
	solid.erase(enemy.cell)
	solid[heroine.cell] = true
	solid[protagonist.cell] = true
	var next: Vector2i = enemy.plan_fire_escape(map, get_burning_cells(), solid)
	if next != enemy.cell:
		enemy.move_to(next)


## Pinners in fire let go, every enemy on a burning tile takes `molotov_fire_damage_per_tick`, the heroine on a
## burning tile pays `molotov_heroine_burn_mana_per_tick` (Game Over at `TIER_0`), then fires age.
func _burn_fires() -> void:
	_release_pinners_in_fire()
	var burning: Dictionary[Vector2i, bool] = get_burning_cells()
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
		if enemy.receive_mana_scent_pulse(map, heroine.cell, body.aura_scent_radius):
			fog_pings.append(FogPing.new(enemy.cell, FogPing.Kind.SCENT, SCENT_PING_TTL_TICKS))


func _evaluate_enemy_vision() -> void:
	for enemy in enemies:
		if enemy.is_active() and enemy.state == Enemy.State.PINNING_PROTAGONIST:
			_check_release_protagonist_for_heroine(enemy)
			continue
		var seen: PatrolEnemy.VisionResult = enemy.evaluate_vision(
			map, protagonist.cell, heroine.cell, heroine.is_crouching, balance.enemy_vision_tiles, balance.vision_cone_angle_deg
		)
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
func _check_contact(enemy: Enemy) -> void:
	if not enemy.is_active() or enemy.state != Enemy.State.ALERT or is_burning(enemy.cell):
		return
	if not pins.is_heroine_pinned() and map.manhattan_distance(enemy.cell, heroine.cell) <= 1:
		if body.is_heroine_collapsed() or not heroine_sees(enemy.cell):
			_pin_heroine(enemy)
		else:
			_start_fight(enemy)
		return
	if pins.is_protagonist_restrained() or map.manhattan_distance(enemy.cell, protagonist.cell) > 1:
		return
	if enemy.select_chase_target(pins.is_heroine_pinned()) == Enemy.ChaseTarget.PROTAGONIST:
		enemy.state = Enemy.State.PINNING_PROTAGONIST
		enemy.face_toward_cell(protagonist.cell)
		pins.set_protagonist_restrained(true, enemy)
		protagonist_pin_changed.emit(true)


## True when `cell` is inside her vision cone (with line of sight).
func heroine_sees(cell: Vector2i) -> bool:
	return map.is_cell_in_vision_cone(
		heroine.cell, heroine.facing, cell, companion.get_heroine_vision_range(), balance.vision_cone_angle_deg, heroine.is_crouching, false
	)


func _pin_heroine(enemy: Enemy) -> void:
	_disengage_fighters()
	enemy.state = Enemy.State.PINNING_HEROINE
	enemy.face_toward_cell(heroine.cell)
	body.set_holding_close(false)
	pins.start_heroine_pin(enemy)
	heroine_pin_started.emit(enemy, &"")


func _start_fight(enemy: Enemy) -> void:
	enemy.state = Enemy.State.HARD_FIGHT
	enemy.face_toward_cell(heroine.cell)


## Every enemy fighting her goes back to `ALERT` (she was pinned, she collapsed, or she dashed away).
func _disengage_fighters() -> void:
	for enemy in enemies:
		if enemy.is_active() and enemy.state == Enemy.State.HARD_FIGHT:
			enemy.alert_on(heroine.cell, true)


func get_fighting_enemies() -> Array[Enemy]:
	var result: Array[Enemy] = []
	for enemy in enemies:
		if enemy.is_active() and enemy.state == Enemy.State.HARD_FIGHT:
			result.append(enemy)
	return result


func is_heroine_fighting() -> bool:
	return not get_fighting_enemies().is_empty()


## Pinned or fighting: she cannot move with the protagonist.
func is_heroine_anchored() -> bool:
	return pins.is_heroine_pinned() or is_heroine_fighting()


## One exchange per tick. She strikes first (her target: the first enemy fighting her; his attacker becomes one
## once she reaches it), then every enemy fighting her lands a hit. Each of her attacks costs
## `heroine_attack_mana_cost`, each hit on her costs the enemy's `attack_mana_cost`, so a long fight drives her
## to a Peak. A Peak from hits incapacitates nobody: the fighters let go and the contact rule pins her.
func _resolve_fights() -> void:
	for enemy in get_fighting_enemies():
		if map.manhattan_distance(enemy.cell, heroine.cell) > 1:
			enemy.alert_on(heroine.cell, true) # She is gone (dash, knock-back): chase again
	if not _heroine_can_act():
		_disengage_fighters()
		return
	_engage_protagonist_holder()

	var fighters: Array[Enemy] = get_fighting_enemies()
	if fighters.is_empty():
		return
	var target: Enemy = fighters[0]
	heroine.face_cell(target.cell)
	var damage: float = balance.heroine_attack_damage * body.get_heroine_damage_multiplier()
	if target.is_alerted():
		damage *= balance.alerted_damage_multiplier
	body.spend_mana(balance.heroine_attack_mana_cost)
	target.take_damage(damage)

	for enemy in get_fighting_enemies():
		if body.is_heroine_collapsed():
			break
		body.spend_mana(enemy.attack_mana_cost)
	if body.is_heroine_collapsed():
		_disengage_fighters()


func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	if pins.is_heroine_pinned():
		_resolve_heroine_pin(PinSystem.Resolution.PEAK)
	_disengage_fighters()


## Ends the heroine pin and applies its consequences.
## - PEAK: the discharge incapacitates the pinning enemy (zero knockback; a trap is simply spent).
##   While she is collapsed, the next enemy to make contact pins her (`_check_contact`).
## - SELF_UNPIN: the attacker is now in an ordinary fight with her.
## - FIRE: the attacker lets go and stays alerted.
func _resolve_heroine_pin(resolution: PinSystem.Resolution) -> void:
	var attacker: Enemy = pins.end_heroine_pin()
	if attacker != null and attacker.is_active():
		match resolution:
			PinSystem.Resolution.PEAK:
				attacker.incapacitate()
			PinSystem.Resolution.SELF_UNPIN:
				_start_fight(attacker)
			PinSystem.Resolution.FIRE:
				attacker.alert_on(heroine.cell, true)
	pin_resolved.emit(resolution)


## Re-checks self-unpin right away (after a crystal restored her mana). Returns true if she was eligible.
func try_self_unpin_now() -> bool:
	if not pins.is_heroine_pinned() or not body.can_heroine_self_unpin(pins.heroine_pin_ticks):
		return false
	if body.perform_self_unpin():
		_resolve_heroine_pin(PinSystem.Resolution.SELF_UNPIN)
		_try_escape_dash()
	return true


## Escape dash (`docs/design/heroine.md`): right after a self-unpin, if an engaged enemy is outside her front
## cone, her AI fires a normal Dash (mana, cooldown, range) to the nearest free tile from which every engaged
## enemy is in front of her. Engaged = fighting her, or alerted and next to her.
func _try_escape_dash() -> void:
	var engaged: Array[Vector2i] = []
	for enemy in enemies:
		if enemy.is_active() and (enemy.state == Enemy.State.HARD_FIGHT or (enemy.state == Enemy.State.ALERT and map.manhattan_distance(enemy.cell, heroine.cell) <= 1)):
			engaged.append(enemy.cell)
	if engaged.size() < 2 or not companion.can_dash_now():
		return
	var facing_here: Vector2 = _all_in_front_from(heroine.cell, engaged)
	if facing_here != Vector2.ZERO:
		heroine.facing = facing_here # Turning is enough; no dash needed
		return
	var occupied: Dictionary[Vector2i, bool] = _solid_for_heroine()
	var best: Vector2i = Grid.NO_CELL
	var best_facing := Vector2.ZERO
	var best_dist: float = INF
	var r: int = int(ceilf(balance.heroine_dash_range_tiles))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cand: Vector2i = heroine.cell + Vector2i(dx, dy)
			var dist: float = map.grid_distance(cand, heroine.cell)
			if cand == heroine.cell or not Grid.within(cand, heroine.cell, balance.heroine_dash_range_tiles) or dist >= best_dist:
				continue
			if not map.is_walkable(cand) or occupied.has(cand):
				continue
			var facing: Vector2 = _all_in_front_from(cand, engaged)
			if facing != Vector2.ZERO:
				best = cand
				best_facing = facing
				best_dist = dist
	if best == Grid.NO_CELL:
		return
	companion.pay_for_dash(is_cell_lit(best))
	heroine.cell = best
	heroine.facing = best_facing
	_disengage_fighters()
	_on_heroine_entered_cell()


## Facing (toward the centroid) from `from_cell` that puts every cell in `targets` inside her cone,
## or `Vector2.ZERO` when no such facing exists.
func _all_in_front_from(from_cell: Vector2i, targets: Array[Vector2i]) -> Vector2:
	var centroid := Vector2.ZERO
	for t in targets:
		centroid += Vector2(t)
	var dir: Vector2 = centroid / float(targets.size()) - Vector2(from_cell)
	if dir.length_squared() < 0.01:
		return Vector2.ZERO
	var facing: Vector2 = dir.normalized()
	for t in targets:
		if not map.is_cell_in_vision_cone(from_cell, facing, t, companion.get_heroine_vision_range(), balance.vision_cone_angle_deg, false, false):
			return Vector2.ZERO
	return facing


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
	if pins.is_heroine_pinned() and pins.heroine_pinner != null and is_burning(pins.heroine_pinner.cell):
		_resolve_heroine_pin(PinSystem.Resolution.FIRE)
	if pins.is_protagonist_restrained() and pins.protagonist_pinner != null and is_burning(pins.protagonist_pinner.cell):
		_release_protagonist()


## Room traps catch her when she enters their cell while she is free.
func _on_heroine_entered_cell() -> void:
	if pins.is_heroine_pinned():
		return
	for trap in room_traps:
		if trap.armed and trap.cell == heroine.cell:
			trap.armed = false
			_disengage_fighters()
			body.set_holding_close(false)
			pins.start_heroine_pin(null, trap.trap_id)
			trap_triggered.emit(trap)
			heroine_pin_started.emit(null, trap.trap_id)
			return


func _on_friendly_fire_game_over() -> void:
	is_game_over = true
	game_over.emit()


# ==============================================================================
# Player commands (each returns whether it did anything)
# ==============================================================================

## Moves him one tile. While he is held or down, a direction key advances a tick without moving him.
func command_move(move_delta: Vector2i) -> bool:
	if is_game_over:
		return false
	if pins.is_protagonist_restrained() or protagonist.is_downed:
		spend_player_ticks(1)
		return false
	var prev_heroine: Vector2i = heroine.cell
	var step: CompanionController.StepResult = companion.resolve_protagonist_step(
		map, protagonist.cell, heroine.cell, move_delta, _blocked_for_protagonist(), is_heroine_anchored() or body.is_heroine_collapsed()
	)
	if not step.moved:
		return false

	protagonist.cell = step.protagonist_cell
	protagonist.facing = Vector2(move_delta)
	if step.heroine_cell != prev_heroine:
		_move_heroine(step.heroine_cell)

	if map.get_tile_type(protagonist.cell) == SimGridMap.TileType.CONTAMINATED_WATER:
		body.contaminate_crystal()

	# A crouched step costs `protagonist_crouch_energy_cost`, i.e. that many ticks' worth of energy.
	var ticks_for_step: int = 1
	if protagonist.is_crouching:
		ticks_for_step = maxi(
			1,
			int(roundf(float(balance.protagonist_crouch_energy_cost) / float(maxi(1, balance.base_tick_energy_threshold))))
		)
	heroine.moved_with_protagonist = step.heroine_stepped_with_player
	spend_player_ticks(ticks_for_step)
	heroine.moved_with_protagonist = false
	return true


func _blocked_for_protagonist() -> Dictionary[Vector2i, bool]:
	var blocked: Dictionary[Vector2i, bool] = get_active_enemy_cells()
	blocked.merge(get_burning_cells())
	return blocked


func command_wait() -> void:
	if is_game_over:
		return
	heroine.moved_with_protagonist = false
	spend_player_ticks(1)


## `[Ctrl / C]`: both crouch or both stand. Crouching keeps the standing aura radius.
func command_toggle_crouch() -> bool:
	var crouch: bool = not protagonist.is_crouching
	protagonist.is_crouching = crouch
	heroine.is_crouching = crouch
	return crouch


func command_toggle_heroine_mode() -> bool:
	return companion.try_toggle_heroine_mode(map, protagonist.cell, heroine.cell, pins.is_heroine_pinned())


## `[Hold Close]`. Returns whether it is active afterwards (always false while she is pinned).
func command_hold_close(enabled: bool) -> bool:
	if pins.is_heroine_pinned() or protagonist.is_downed:
		return false
	return companion.set_hold_close(enabled, map, protagonist.cell, heroine.cell)


## `[F]` Dash-Strike onto the first valid target: `assassination_damage`. If it drops, she lands on its cell;
## a strong enemy that survives is now fighting her and she lands next to it. Costs one tick.
func command_dash() -> bool:
	if is_game_over or pins.is_heroine_pinned():
		return false
	var target: PatrolEnemy = find_dash_target()
	if target == null:
		return false
	companion.pay_for_dash(is_cell_lit(target.cell))
	heroine.face_cell(target.cell)
	if target.take_damage(balance.assassination_damage):
		heroine.cell = target.cell
	else:
		heroine.cell = _landing_next_to(target.cell)
		_start_fight(target)
	_on_heroine_entered_cell()
	heroine.moved_with_protagonist = true # She does not also walk on the tick of the dash
	spend_player_ticks(1)
	heroine.moved_with_protagonist = false
	return true


## The free cell next to `target_cell` closest to her (her own cell if none is free).
func _landing_next_to(target_cell: Vector2i) -> Vector2i:
	var solid: Dictionary[Vector2i, bool] = _solid_for_heroine()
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


## `[1]` Resonance Crystal: hand it over (within `crystal_contact_max_distance_tiles`) or throw it
## (within `crystal_throw_range_tiles` with clear line of sight). Works while he is held. The charge flows
## into her mana; if that lifts her back to TIER_3 she breaks a pin herself. Costs one tick.
func command_use_crystal() -> bool:
	if is_game_over or protagonist.is_downed or (body.crystal_charge <= 0.0 and not body.crystal_is_contaminated):
		return false
	var in_hand_off_range: bool = Grid.within(protagonist.cell, heroine.cell, balance.crystal_contact_max_distance_tiles)
	var in_throw_range: bool = (
		Grid.within(protagonist.cell, heroine.cell, balance.crystal_throw_range_tiles)
		and map.has_line_of_sight(protagonist.cell, heroine.cell, protagonist.is_crouching, heroine.is_crouching)
	)
	if not in_hand_off_range and not in_throw_range:
		return false
	if not body.try_absorb_crystal(0.0):
		return false
	try_self_unpin_now()
	spend_player_ticks(1)
	return true


## Molotov: a `molotov_size_tiles` square of fire around `target_cell` for `molotov_duration_ticks`, thrown
## within `molotov_throw_range_tiles` with clear line of sight. Fire blocks pathfinding, gives light and deals
## `molotov_fire_damage_per_tick` to enemies on it, who run for the nearest tile out; a pinning enemy in it lets go. If she is in it, her uniform shields her (`TIER_1`+) or, at `TIER_0`, it is the
## Combat Game Over. Costs one tick.
func command_throw_molotov(target_cell: Vector2i) -> bool:
	if is_game_over or protagonist.is_downed or molotov_count <= 0 or not map.is_in_bounds(target_cell):
		return false
	if not Grid.within(protagonist.cell, target_cell, balance.molotov_throw_range_tiles):
		return false
	if not map.has_line_of_sight(protagonist.cell, target_cell, false, false):
		return false
	var zone := FireZone.new()
	zone.ttl_ticks = balance.molotov_duration_ticks
	zone.cells = get_molotov_area(target_cell)
	if zone.cells.has(protagonist.cell):
		return false # He will not throw it where it would burn himself
	molotov_count -= 1
	fires.append(zone)
	if is_burning(heroine.cell):
		body.apply_molotov_to_heroine()
	_release_pinners_in_fire()
	if not is_game_over:
		spend_player_ticks(1)
	return true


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
# Queries
# ==============================================================================

func get_active_enemy_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for enemy in enemies:
		if enemy.is_active():
			cells[enemy.cell] = true
	return cells


func get_burning_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for zone in fires:
		for c in zone.cells:
			cells[c] = true
	return cells


func is_burning(cell: Vector2i) -> bool:
	for zone in fires:
		if zone.cells.has(cell):
			return true
	return false


## Lit by a wall camera or by fire.
func is_cell_lit(cell: Vector2i) -> bool:
	return map.is_cell_camera_lit(cell) or is_burning(cell)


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
## included; see `is_cell_lit`).
func get_player_seen_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {protagonist.cell: true}
	for c in map.compute_covered_cells(get_player_cone_polygon()):
		cells[c] = true
	for c in map.compute_covered_cells(get_player_halo_polygon()):
		cells[c] = true
	return cells


## Union of the vision cones of every active enemy that is not holding someone.
func get_enemy_vision_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for enemy in enemies:
		if not enemy.is_active() or enemy.is_pinning():
			continue
		for c in map.compute_cone_cells(enemy.cell, enemy.facing, balance.enemy_vision_tiles, balance.vision_cone_angle_deg, false):
			cells[c] = true
	return cells


func find_dash_target() -> PatrolEnemy:
	var pinned: bool = pins.is_heroine_pinned()
	for enemy in enemies:
		if companion.can_execute_dash_strike(map, heroine.cell, enemy.cell, enemy.is_alerted(), not enemy.is_active(), pinned, is_cell_lit(enemy.cell)):
			return enemy
	return null


## Cells the heroine will walk next tick (`[]` when she will not regroup).
func get_heroine_preview_cells() -> Array[Vector2i]:
	if is_heroine_fighting() or pins.is_protagonist_restrained() or protagonist.is_downed:
		return []
	var actions: int = heroine.energy.actions_after_grant(balance.base_tick_energy_threshold, companion.get_heroine_move_energy_cost())
	return companion.get_heroine_next_turn_preview_cells(
		map, heroine.cell, protagonist.cell, get_active_enemy_cells(), get_enemy_vision_cells(), actions,
		pins.is_heroine_pinned(), get_burning_cells()
	)


func has_fog_ping_at(cell: Vector2i) -> bool:
	for ping in fog_pings:
		if ping.cell == cell:
			return true
	return false
