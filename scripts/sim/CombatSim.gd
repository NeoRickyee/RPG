class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; applies every action and
## decides every outcome. Units decide what to do (`Unit.decide`, reading `world`); the player's actions come in
## through `perform`. Views (`RoomView`, `CombatScene`) read this object and draw; `TickManager`
## only decides *when* a tick runs (auto-play); `EventDirector` presents what happened.
## Everything that happens is written to `log` as a `CombatEvent`, in order; that is how the outside hears of it.
## The rules are in `docs/design/combat.md`, `mana.md`, `heroine.md` and `stealth.md`.
##
## The protagonist acts between ticks: `perform` applies his action, then runs one tick unless the action is a
## free order. Every key press of his is exactly one tick. One combat tick (`advance_tick`) runs in this order:
##   0. She looks (`Heroine.look`): her record of enemies is what her brain reads all tick.
##   1. Her condition: `CombatCondition.tick()` (the Dash cooldown, the collapse and its reset, standing up, the
##      weakened ticks, `[Hold Close]` instability), told whether she is held and held down.
##   2. Holds: `PinSystem.tick()` adds the instability of the holds on her (a Peak discharges at once, `_on_peak`),
##      counts every hold's tick, lets a trap whose time is up go, and lets her break free if she can. Whatever
##      frees her, she may turn or escape-dash on the same tick (`on_heroine_freed`).
##   3. Actions: every AI unit gets `base_tick_energy_threshold` energy and acts while it can pay its current cost.
##      The heroine first, each action decided by her and applied here (`_take_action`); then the enemies, all
##      together in rounds (`EnemyMoves.run`), so the order of the enemy list changes nothing.
##   4. Resolution, system by system: fire burns and dies down (`FireSystem.tick`), enemies hear the
##      noises still going (`NoiseSystem.tick`), her scent spreads and enemies look and alert each other
##      (`DetectionSystem.tick`), every enemy on `!` next to her or him
##      makes contact (`DetectionSystem.make_contacts`; she looks again, so her record is current between ticks),
##      fights exchange blows, those that arrived this tick
##      included (`FightSystem.tick`), and contact is checked once more for a fighter now on her back tile.
##   5. `tick_completed` is emitted with the events logged since the last tick (his action included), and every
##      unit's `moved_through` and `turned_in_place` start over.

## A tick ended. `events` is what happened since the previous one, in order.
signal tick_completed(tick_index: int, events: Array[CombatEvent])
## His action passed no tick (a free order) and changed something: `events` is what it logged.
signal changed(events: Array[CombatEvent])

var map: SimGridMap
## The heroine's mana and Peak state (`GameState.heroine` in the game, a fresh one in tests).
var body: HeroineBody
## What lasts of her for this fight: collapse, standing up, weakened ticks, `[Hold Close]`, Dash cooldown.
var condition: CombatCondition
var balance: BalanceConfig
## Everything that happened, in order (`CombatEvents`).
var log := CombatLog.new()
## The systems that own the rules, each with its `tick()` in the tick order above.
var pins: PinSystem
var fights: FightSystem
var fires: FireSystem
## Every light: wall cameras, fire, and what the player places or throws.
var light: LightSystem
var traps: TrapSystem
var detection: DetectionSystem
var noise: NoiseSystem
var enemy_moves: EnemyMoves
## Fog of war: what the player sees and senses (`PlayerSight`). Views read it.
var player_sight: PlayerSight
var companion: CompanionController
var protagonist: Protagonist
var heroine: Heroine
## Every unit in the combat, him and her first, then the enemies as they are added: the list anything that is
## about units in general walks. `enemies` is the same enemies, typed, for what only enemies do.
var units: Array[Unit] = []
var enemies: Array[Enemy] = []
var tick_count: int = 0
var is_game_over: bool = false
## The enemy the player aimed `[F]` at (`get_dash_target`).
var _dash_target: Enemy = null
## Drives the random side of a knock-aside. Seed it for reproducible runs.
var rng := RandomNumberGenerator.new()
## What the units' brains read (`Unit.decide`). Views and tests read it too.
var world: WorldView



## `p_inventory` is what the protagonist carries in; without one he starts with empty hands.
func _init(p_map: SimGridMap, p_body: HeroineBody, p_balance: BalanceConfig, p_inventory: Inventory = null) -> void:
	map = p_map
	body = p_body
	balance = p_balance
	companion = CompanionController.new()
	protagonist = Protagonist.new()
	protagonist.inventory = p_inventory if p_inventory != null else Inventory.new(balance.campaign.heavy_slots_max)
	heroine = Heroine.new(companion)
	units = [protagonist, heroine]
	protagonist.bind_log(log)
	heroine.bind_log(log)
	condition = CombatCondition.new(body, balance, log)
	heroine.condition = condition
	pins = PinSystem.new(self)
	fights = FightSystem.new(self)
	fires = FireSystem.new(self)
	light = LightSystem.new(map, balance.vision.vision_tile_min_coverage)
	light.add(FireLight.new(fires))
	traps = TrapSystem.new(self)
	detection = DetectionSystem.new(self)
	noise = NoiseSystem.new(self)
	enemy_moves = EnemyMoves.new(self)
	world = WorldView.new(self)
	player_sight = PlayerSight.new(self)
	world.player_sight = player_sight
	log.logged.connect(_on_event_logged)


func place_units(p_cell: Vector2i, p_facing: Vector2, h_cell: Vector2i, h_facing: Vector2) -> void:
	protagonist.place(p_cell, p_facing)
	heroine.place(h_cell, h_facing)
	heroine.steps_this_tick = 0
	heroine.energy.clear()
	heroine.look(world)


## A new enemy in the combat; she looks, so she knows of it at once if it stands in her cone.
func add_enemy(enemy: Enemy) -> void:
	enemy.energy.clear()
	enemies.append(enemy)
	units.append(enemy)
	enemy.bind_log(log)
	heroine.look(world)


# ==============================================================================
# The player's action
# ==============================================================================

## Applies one action of the protagonist's, then runs one tick, or one `Order`, which passes no time. Returns false
## (and passes no time) when it is not possible.
func perform(action: Action) -> bool:
	if is_game_over or not action.can_apply(self, protagonist):
		return false
	action.apply(self, protagonist)
	if not action is Order and not is_game_over:
		advance_tick()
	else:
		_forget_lost_dash_target()
		changed.emit(log.take_new())
	return true


# ==============================================================================
# The combat tick
# ==============================================================================

## Runs one tick and returns what happened since the previous one.
func advance_tick() -> Array[CombatEvent]:
	tick_count += 1
	log.tick = tick_count
	heroine.steps_this_tick = 0

	# 0. What she knows.
	heroine.look(world)

	# 1. Her condition (may Peak and resolve the pin).
	condition.tick(pins.is_held(heroine), pins.holds_down(heroine))

	# 2. Holds.
	pins.tick()

	# 3. Actions: her, then the enemies.
	var grant: int = balance.pace.base_tick_energy_threshold
	heroine.energy.run_turn(grant, heroine.get_action_energy_cost(world), _take_action.bind(heroine))
	var fled_fire: Array[Enemy] = enemy_moves.run(grant)

	# 4. Resolution. Contact comes before the exchange, so an enemy that arrives fights on that tick, and again
	# after it, for a fighter her strike turned her back on (or a collapse from its hits).
	fires.tick()
	light.tick(tick_count)
	noise.tick()
	detection.tick()
	detection.make_contacts(fled_fire)
	fights.tick()
	detection.make_contacts(fled_fire)

	# 5. Views.
	var events: Array[CombatEvent] = log.take_new()
	for unit in units:
		unit.moved_through.clear()
		unit.turned_in_place = false
		unit.attacked_this_tick = false
	heroine.dashed_this_tick = false
	heroine.dash_strike = null
	heroine.turn_spent = false
	_forget_lost_dash_target()
	tick_completed.emit(tick_count, events)
	return events


## The most free actions an AI unit takes around one paid action (a turn, an attack).
const MAX_FREE_ACTIONS: int = 3


## What an AI unit does with its next paid action, after the free ones it decides first (`Action.free`: a turn in
## place, her attack before a Dash), which are applied as they come. Every action is checked here, for every actor
## (`checked`): a refused free action is dropped and the unit does nothing more now (null); a refused paid one is a
## wait.
func decide_for(unit: Unit) -> Action:
	for _i in range(MAX_FREE_ACTIONS + 1):
		var action: Action = checked(unit, unit.decide(world))
		if action == null or not action.free:
			return action
		action.apply(self, unit)
	return null


## `action` if `unit` may do it now (`Action.can_apply`); a wait for a refused paid action, null for a refused free one.
func checked(unit: Unit, action: Action) -> Action:
	if action == null or action.can_apply(self, unit):
		return action
	return null if action.free else WaitAction.new()


## One paid action of an AI unit, with the free ones around it (`decide_for`): after it, the free actions it decides
## next are applied too (her attack after a Dash). An action that Peaks her ends her turn (mana.md, Spending to zero).
func _take_action(unit: Unit) -> void:
	var action: Action = decide_for(unit)
	if action == null:
		return
	action.apply(self, unit)
	for _i in range(MAX_FREE_ACTIONS):
		if action.ends_turn or _has_peaked(unit):
			break
		var follow: Action = checked(unit, unit.decide(world))
		if follow == null or not follow.free:
			break
		follow.apply(self, unit)
	if action.ends_turn or _has_peaked(unit):
		unit.energy.clear()


## She acts only while she is up, so finding her down after her action means it Peaked her.
func _has_peaked(unit: Unit) -> bool:
	return unit == heroine and condition.is_down


# ==============================================================================
# Moving units
# ==============================================================================

## The one way an AI unit walks: a step onto the neighbouring `to_cell`. An enemy stepping onto the protagonist
## shoves him aside first, unless he is down (then it steps over him). Refused (returns false) when a unit that
## blocks its tile is still on the cell.
func move_unit(unit: Unit, to_cell: Vector2i) -> bool:
	if to_cell == unit.cell:
		return false
	if unit is Enemy and to_cell == protagonist.cell and protagonist.blocks_its_tile():
		_knock_aside_protagonist(unit as Enemy)
	if world.is_occupied(to_cell, unit):
		return false
	step_unit(unit, to_cell)
	return true


## A step onto the neighbouring `to_cell` the caller has already allowed, facing the step: `move_unit`, and his
## step with her swap or follow step (`MoveAction`), where the two of them trade cells. His and her steps make noise
## (`walking_step_noise_radius_tiles`, or `heroine_run_noise_radius_tiles` while she runs), and so does a chasing
## enemy's: a chase step (`chase_step_noise_radius_tiles`), heard by her only (stealth.md, Noise).
func step_unit(unit: Unit, to_cell: Vector2i) -> void:
	var from_cell: Vector2i = unit.cell
	unit.record_move([to_cell])
	unit.step_to(to_cell)
	log.add(CombatEvents.UnitMoved.new(unit, from_cell, to_cell, true))
	if unit == protagonist:
		noise.emit(to_cell, balance.noise.walking_step_noise_radius_tiles)
	elif unit == heroine:
		var running: bool = heroine.is_running(world)
		noise.emit(to_cell, balance.noise.heroine_run_noise_radius_tiles if running else balance.noise.walking_step_noise_radius_tiles)
	elif unit is Enemy and (unit as Enemy).state == Enemy.State.ALERT:
		noise.emit(to_cell, balance.noise.chase_step_noise_radius_tiles, 1, unit, [heroine] as Array[Unit])
	_on_unit_entered(unit)


## Puts a unit on a cell the caller has already chosen as free (a dash landing, a shove), keeping its facing.
func place_unit(unit: Unit, to_cell: Vector2i) -> void:
	if to_cell == unit.cell:
		return
	var from_cell: Vector2i = unit.cell
	unit.record_move(map.run_cells(from_cell, to_cell).slice(1))
	unit.cell = to_cell
	log.add(CombatEvents.UnitMoved.new(unit, from_cell, to_cell, false))
	_on_unit_entered(unit)


## What a cell does to whoever arrives on it: a room trap catches the free heroine (`TrapSystem`), contaminated water
## spoils the crystal he carries.
func _on_unit_entered(unit: Unit) -> void:
	traps.on_unit_entered(unit)
	if unit == protagonist and map.get_tile_type(protagonist.cell) == SimGridMap.TileType.CONTAMINATED_WATER:
		protagonist.inventory.contaminate_crystal()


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
		for _i in range(maxi(1, balance.fights.protagonist_knockaside_tiles)):
			var nxt: Vector2i = dest + side
			if not map.can_move_between(dest, nxt) or occupied.has(nxt):
				break
			dest = nxt
		if dest != protagonist.cell:
			place_unit(protagonist, dest)
			return
	place_unit(protagonist, enemy.cell) # Both sides blocked: swap


# ==============================================================================
# Damage and pins
# ==============================================================================

## The one way an enemy loses HP. `attacker` is null for fire. Returns true when this drops it.
func damage_enemy(enemy: Enemy, amount: float, attacker: Unit = null) -> bool:
	if not enemy.is_active():
		return false
	var dropped: bool = enemy.take_damage(amount)
	log.add(CombatEvents.Hit.new(attacker, enemy, amount))
	if dropped:
		log.add(CombatEvents.EnemyDown.new(enemy))
		if attacker == heroine:
			heroine.forget(enemy) # She knows it is down
	return dropped


## What her body reports into the log is acted on at once: a Peak resolves the pin in the middle of whatever
## spent the mana and its bloom is a noise for one tick, and fire on her at `TIER_0` ends the combat.
func _on_event_logged(event: CombatEvent) -> void:
	if event is CombatEvents.Peak:
		_on_peak()
		noise.emit(heroine.cell, (event as CombatEvents.Peak).bloom_radius_tiles)
	elif event is CombatEvents.GameOver:
		is_game_over = true


func _on_peak() -> void:
	pins.discharge_peak(heroine)
	fights.break_off()


## A crystal's charge reaches her (mana.md), from his crystal or the Inspector's shard: her body takes the charge, a
## clean one ends her collapse without the Peak reset and clears the weakened ticks, the burst frees her from every
## hold and deals `unpin_damage` to each enemy holding her, and then a contaminated one adds
## `crystal_contamination_instability_spike`, which, if it Peaks her, hits nobody.
func transfer_crystal(charge: float, is_contaminated: bool, unpin_damage: float) -> void:
	body.take_charge(charge)
	condition.end_collapse_with_crystal()
	pins.free_with_crystal(heroine, unpin_damage)
	if is_contaminated:
		body.add_instability(balance.mana.crystal_contamination_instability_spike)


## Nothing holds her any more, whatever freed her (`PinSystem.release`): she stands up if her collapse is over, and
## if she can act, her brain reacts once on this tick (`CompanionController.plan_when_freed`: an escape dash, or a turn to the enemy that held her last).
func on_heroine_freed(last_holder: Enemy) -> void:
	condition.stand_up_if_free(false)
	if not world.heroine_can_act():
		return
	var action: Action = checked(heroine, companion.plan_when_freed(world, last_holder))
	if action != null and not action is WaitAction:
		action.apply(self, heroine)


# ==============================================================================
# The `[F]` target
# ==============================================================================

## Every enemy the player could order a Dash-Strike on right now (`can_dash_strike`), nearest to her first, ties by id.
func dash_targets() -> Array[Enemy]:
	var targets: Array[Enemy] = []
	for enemy in enemies:
		if companion.can_dash_strike(world, enemy, true):
			targets.append(enemy)
	var her := Vector2(heroine.cell)
	targets.sort_custom(func(a: Enemy, b: Enemy) -> bool:
		var da: float = her.distance_squared_to(Vector2(a.cell))
		var db: float = her.distance_squared_to(Vector2(b.cell))
		return da < db or (da == db and String(a.id) < String(b.id)))
	return targets


## The enemy `[F]` is aimed at (heroine.md, the `[F]` mark): the one the player picked while she could still strike
## it, else the nearest she could. Null with none. Only reads: views ask it freely.
func get_dash_target() -> Enemy:
	var targets: Array[Enemy] = dash_targets()
	if targets.has(_dash_target):
		return _dash_target
	return targets[0] if not targets.is_empty() else null


## Before the sim announces a change: a pick she can no longer strike is forgotten, so it does not come back if
## she can strike that enemy again later.
func _forget_lost_dash_target() -> void:
	if _dash_target != null and not dash_targets().has(_dash_target):
		_dash_target = null


## `[Tab]`: aims `[F]` at the next enemy she could strike, nearest first, back to the first after the last. Takes
## no time. Returns the new target.
func cycle_dash_target() -> Enemy:
	var targets: Array[Enemy] = dash_targets()
	if targets.is_empty():
		_dash_target = null
	else:
		_dash_target = targets[(targets.find(get_dash_target()) + 1) % targets.size()]
	return _dash_target
