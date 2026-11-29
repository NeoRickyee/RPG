class_name CombatSim
extends RefCounted
## Headless combat simulation. Owns the units, the pin state and the tick order; applies every action and
## decides every outcome. Units decide what to do (`Unit.decide`, reading `world`); the player's actions come in
## through `perform`. Views (`RoomView`, `StealthSandboxController`) read this object and draw; `TickManager`
## only decides *when* a tick runs (auto-play); `EventDirector` presents what happened.
## Everything that happens is written to `log` as a `CombatEvent`, in order; that is how the outside hears of it.
## The rules are in `docs/design/combat.md`, `mana.md`, `heroine.md` and `stealth.md`.
##
## The protagonist acts between ticks: `perform` applies his action, then runs one tick unless the action is a
## free order. Every key press of his is exactly one tick. One combat tick (`advance_tick`) runs in this order:
##   1. Heroine body: `HeroineBody.process_combat_tick()` (cooldowns, collapse and stand-up, hold-close and
##      suppress instability).
##   2. Holds: `PinSystem.tick()` adds the instability of the holds on her (a Peak discharges at once, `_on_peak`),
##      counts every hold's tick, lets a trap whose time is up go, and lets her break free if she can. Whatever
##      frees her, she may turn or escape-dash on the same tick (`on_heroine_freed`).
##   3. Actions: every AI unit gets `base_tick_energy_threshold` energy. The heroine, then the enemies in list
##      order, act while they can pay their current cost: each action is decided by the unit and applied here
##      (`_take_action`). An investigating enemy looks before its turn and may go to `!` and chase at once
##      (`Enemy.look_before_turn`); a chasing or investigating one looks before each of its actions
##      (`Enemy.look_mid_turn`), which may stop its turn.
##   4. Resolution, system by system: fire burns and dies down (`FireSystem.tick`), enemies hear the
##      noises still going (`NoiseSystem.tick`), her scent spreads and enemies look and alert each other
##      (`DetectionSystem.tick`), every enemy on `!` next to her or him
##      makes contact (`DetectionSystem.make_contacts`), fights exchange blows, those that arrived this tick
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
var balance: BalanceConfig
## Everything that happened, in order (`CombatEvents`).
var log := CombatLog.new()
## The systems that own the rules, each with its `tick()` in the tick order above.
var pins: PinSystem
var fights: FightSystem
var fires: FireSystem
var traps: TrapSystem
var detection: DetectionSystem
var noise: NoiseSystem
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
## Drives the random side of a knock-aside. Seed it for reproducible runs.
var rng := RandomNumberGenerator.new()
## Parameters the enemy AIs share (`Enemy.blackboard`).
var blackboard := SquadBlackboard.new()
## What the units' brains read (`Unit.decide`). Views and tests read it too.
var world: WorldView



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
	units = [protagonist, heroine]
	protagonist.bind_log(log)
	heroine.bind_log(log)
	pins = PinSystem.new(self)
	fights = FightSystem.new(self)
	fires = FireSystem.new(self)
	traps = TrapSystem.new(self)
	detection = DetectionSystem.new(self)
	noise = NoiseSystem.new(self)
	world = WorldView.new(self)
	player_sight = PlayerSight.new(self)
	log.logged.connect(_on_event_logged)
	body.bind_combat(pins, log)


func place_units(p_cell: Vector2i, p_facing: Vector2, h_cell: Vector2i, h_facing: Vector2) -> void:
	protagonist.place(p_cell, p_facing)
	heroine.place(h_cell, h_facing)
	heroine.steps_this_tick = 0
	heroine.energy.clear()


func add_enemy(enemy: Enemy) -> void:
	enemy.energy.clear()
	enemy.blackboard = blackboard
	enemies.append(enemy)
	units.append(enemy)
	enemy.bind_log(log)


# ==============================================================================
# The player's action
# ==============================================================================

## Applies one action of the protagonist's, then runs one tick unless it is a free order. Returns false (and
## passes no time) when the action is not possible.
func perform(action: Action) -> bool:
	if is_game_over or not action.can_apply(self, protagonist):
		return false
	action.apply(self, protagonist)
	if action.takes_a_tick and not is_game_over:
		advance_tick()
	else:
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

	# 1. Heroine body (may Peak and resolve the pin).
	body.process_combat_tick()

	# 2. Holds.
	pins.tick()

	# 3. Actions: her, then the enemies.
	var grant: int = balance.base_tick_energy_threshold
	heroine.energy.run_turn(grant, heroine.get_action_energy_cost(world), _take_action.bind(heroine))
	var fled_fire: Array[Enemy] = []
	for enemy in enemies.duplicate():
		if world.is_in_fire(enemy):
			fled_fire.append(enemy)
		else:
			blackboard.clear_post(enemy.id, SquadBlackboard.KEY_FIRE_ESCAPE_TARGET) # Out of the fire, its post goes
		_take_enemy_turn(enemy, grant)

	# 4. Resolution. Contact comes before the exchange, so an enemy that arrives fights on that tick, and again
	# after it, for a fighter her strike turned her back on (or a collapse from its hits).
	fires.tick()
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
	tick_completed.emit(tick_count, events)
	return events


## One enemy's turn. First a look that may put it on `!`, which alerts its allies and sets its pace for this turn.
## Before each action a chasing or investigating enemy looks again; if that look stops its turn (it freezes on `?`
## for someone new, or an investigator spots someone and chases from the next tick), the rest of the turn is
## dropped. Contact comes at the end of the tick, except for an enemy that started its turn in fire: it spends the
## tick getting out and grabs nobody.
func _take_enemy_turn(enemy: Enemy, grant: int) -> void:
	var spotted: Unit = enemy.look_before_turn(world)
	if spotted != null:
		detection.broadcast_alert(enemy, spotted, spotted.cell)
	var cost: int = enemy.get_action_energy_cost(world)
	var turn := {"first": true}
	enemy.energy.run_turn(grant, cost, func() -> void:
		var steps_left: int = 1 + enemy.energy.value / maxi(1, cost)
		var was_alerted: bool = enemy.is_alerted()
		var stops: bool = enemy.look_mid_turn(world, steps_left, turn.first)
		turn.first = false
		if not was_alerted and enemy.is_alerted():
			var target: Unit = enemy.select_chase_target(world)
			detection.broadcast_alert(enemy, target, enemy.last_seen_cell(target))
		if stops:
			enemy.energy.clear()
			return
		_take_action(enemy)
	)


## One action of an AI unit: the unit decides, the sim applies. A turn in place is free: it is applied, and the
## unit decides again on the same energy; a second turn in place on the same tick is refused
## (`TurnAction.can_apply`) and does nothing.
func _take_action(unit: Unit) -> void:
	var action: Action = unit.decide(world)
	if action is TurnAction:
		if action.can_apply(self, unit):
			action.apply(self, unit)
			action = unit.decide(world)
		if action is TurnAction:
			action = null
	if action != null:
		action.apply(self, unit)
		if action.ends_turn:
			unit.energy.clear()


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
## (`walking_step_noise_radius_tiles`, or `heroine_run_noise_radius_tiles` while she runs).
func step_unit(unit: Unit, to_cell: Vector2i) -> void:
	var from_cell: Vector2i = unit.cell
	unit.record_move([to_cell])
	unit.step_to(to_cell)
	log.add(CombatEvents.UnitMoved.new(unit, from_cell, to_cell, true))
	if unit == protagonist:
		noise.emit(to_cell, balance.walking_step_noise_radius_tiles)
	elif unit == heroine:
		var running: bool = heroine.is_running(world)
		noise.emit(to_cell, balance.heroine_run_noise_radius_tiles if running else balance.walking_step_noise_radius_tiles)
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
		for _i in range(maxi(1, balance.protagonist_knockaside_tiles)):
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


## Nothing holds her any more, whatever freed her (`PinSystem.release`): if she can act, her brain reacts once on
## this tick (`CompanionController.plan_when_freed`: an escape dash, or a turn to the enemy that held her last).
func on_heroine_freed(last_holder: Enemy) -> void:
	if not world.heroine_can_act():
		return
	var action: Action = companion.plan_when_freed(world, last_holder)
	if action != null:
		action.apply(self, heroine)


# ==============================================================================
# Player commands: one call per input, each a thin wrapper around `perform`
# ==============================================================================

## Moves him one tile. While he is held or down, a direction key passes a tick without moving him.
func command_move(move_delta: Vector2i) -> bool:
	if pins.is_held(protagonist) or protagonist.is_downed:
		perform(WaitAction.new())
		return false
	return perform(MoveAction.new(move_delta))


func command_wait() -> void:
	perform(WaitAction.new())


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
# The dash target (for the views)
# ==============================================================================

## The first enemy a Dash-Strike could hit right now, or null.
func find_dash_target() -> Enemy:
	for enemy in enemies:
		if companion.can_dash_strike(world, enemy):
			return enemy
	return null
