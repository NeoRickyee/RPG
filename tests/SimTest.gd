extends GutTest
## Base for tests that run a combat: a campaign (`gs`), her body, and a `CombatSim` with a charged crystal in
## his hands. A test draws the room it is about, with its units, by calling `scene`; a test that needs no
## particular room keeps the one it starts in, the sandbox room with the pair side by side.
## Tests set a combat up through the helpers here, not through the sim's fields, so a change to how the sim keeps
## its units is a change to this file only. Each test gets its own copy of the balance and may tune it freely.

## The units a `scene` can draw besides the tiles of `SimGridMap.from_rows`.
const SCENE_PROTAGONIST: String = "@"
const SCENE_HEROINE: String = "&"
const SCENE_TRAP: String = "^"
const SCENE_CAMERA: String = "*"

var gs: GameStateBus
var body: HeroineBody
var map: SimGridMap
var sim: CombatSim
var inventory: Inventory
var tm: TickManager


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance.duplicate() as BalanceConfig)
	gs.reset_to_new_game()
	body = gs.heroine
	use_room(SandboxRoomFixture.build_map())
	add_camera(SandboxRoomFixture.CAMERA_CELL)


## The combat goes with the test, and with it the nodes its enemies' behavior trees run on (`SimAgent`).
func after_each() -> void:
	sim = null


## Starts a fresh combat in `room`, both facing right.
func use_room(room: SimGridMap, protagonist_cell := Vector2i(3, 7), heroine_cell := Vector2i(2, 7)) -> void:
	map = room
	sim = CombatSim.new(map, body, gs.balance)
	sim.place_units(protagonist_cell, Vector2.RIGHT, heroine_cell, Vector2.RIGHT)
	inventory = sim.protagonist.inventory
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(100.0)
	tm = autofree(TickManager.new(sim)) as TickManager


## Starts a fresh combat drawn as text: the tiles of `SimGridMap.from_rows`, with the units standing on floor.
## `@` is him, `&` is her, a lower-case letter is an enemy standing guard with that letter as its id (`enemy("a")`),
## `^` is an armed room trap, and `*` is a wall camera, drawn in the wall it hangs on.
## Everyone faces right unless `facings` says otherwise, by the character drawn: `{"&": Vector2.UP, "a": Vector2.LEFT}`.
## An enemy is of the patrol type unless `types` names another: `{"a": type_with_hp(200.0)}`.
func scene(rows: Array[String], facings: Dictionary = {}, types: Dictionary = {}) -> CombatSim:
	var tiles: Array[String] = []
	var cells: Dictionary[String, Vector2i] = {}
	var traps: Array[Vector2i] = []
	var cameras: Array[Vector2i] = []
	for y in range(rows.size()):
		var row: String = ""
		for x in range(rows[y].length()):
			var drawn: String = rows[y][x]
			var is_enemy: bool = drawn >= "a" and drawn <= "z"
			if drawn == SCENE_TRAP:
				traps.append(Vector2i(x, y))
			elif drawn == SCENE_CAMERA:
				cameras.append(Vector2i(x, y))
				row += "#"
				continue
			elif drawn == SCENE_PROTAGONIST or drawn == SCENE_HEROINE or is_enemy:
				assert(not cells.has(drawn), "scene: '%s' is drawn twice" % drawn)
				cells[drawn] = Vector2i(x, y)
			else:
				row += drawn
				continue
			row += "."
		tiles.append(row)
	assert(cells.has(SCENE_PROTAGONIST) and cells.has(SCENE_HEROINE), "scene: draw both '@' and '&'")
	use_room(SimGridMap.from_rows(tiles), cells[SCENE_PROTAGONIST], cells[SCENE_HEROINE])
	for camera_cell in cameras:
		add_camera(camera_cell)
	for drawn: String in cells:
		var facing: Vector2 = facings.get(drawn, Vector2.RIGHT)
		if drawn == SCENE_PROTAGONIST or drawn == SCENE_HEROINE:
			put(sim.protagonist if drawn == SCENE_PROTAGONIST else sim.heroine, cells[drawn], facing)
		else:
			guard(StringName(drawn), cells[drawn], facing, types.get(drawn) as EnemyType)
	for i in range(traps.size()):
		sim.traps.add(StringName("trap_%d" % (i + 1)), traps[i])
	return sim


## The enemy with this id: the letter it was drawn with in `scene`.
func enemy(id: StringName) -> Enemy:
	for candidate in sim.enemies:
		if candidate.id == id:
			return candidate as Enemy
	assert(false, "No enemy '%s' in this combat" % id)
	return null


## A room trap of this combat, in the order they were added (`scene` adds them row by row).
func trap(index: int = 0) -> TrapSystem.RoomTrap:
	return sim.traps.room_traps[index]


## An empty 21x15 room with the pair far apart, for rules that need no room.
func use_open_room() -> void:
	use_room(SimGridMap.new(), Vector2i(12, 7), Vector2i(2, 7))


## Puts a unit on a cell without a step, keeping its facing unless one is given. For arranging a test only.
func put(unit: Unit, cell: Vector2i, facing := Vector2.ZERO) -> void:
	unit.place(cell, facing if facing != Vector2.ZERO else unit.facing)


# ==============================================================================
# His keys, through `CombatSim.perform` (the table is `CombatInput`)
# ==============================================================================

## `Space`: one tick passes.
func pass_tick() -> void:
	sim.perform(WaitAction.new())


## A direction key: he steps, or while he is held or down a tick passes (`CombatInput.direction_action`). Returns
## whether he moved.
func walk(direction: Vector2i) -> bool:
	var action: Action = CombatInput.direction_action(sim, direction, false)
	return sim.perform(action) and action is MoveAction


## `[Q]`. Returns whether the stance changed.
func toggle_stance() -> bool:
	return sim.perform(StanceOrder.new())


## `[E]`. Returns whether `[Hold Close]` is on afterwards.
func hold_close(enabled: bool) -> bool:
	return sim.perform(HoldCloseOrder.new(enabled)) and sim.condition.is_holding_close


## `[F]` on `target`, or on the enemy it is aimed at. Returns whether she struck.
func dash_strike(target: Enemy = null) -> bool:
	return sim.perform(DashStrikeOrder.new(target if target != null else sim.get_dash_target()))


## `[R]`. Returns whether he freed her.
func free_from_trap() -> bool:
	return sim.perform(FreeFromTrapOrder.new())


## An item hotkey, aimed at `target_cell`.
func use_item(item: Item, target_cell: Vector2i = Grid.NO_CELL) -> bool:
	return sim.perform(UseItemAction.new(item, target_cell))


## A wall camera of `wall_camera_radius_tiles` hung on `cell` and lighting the combat.
func add_camera(cell: Vector2i) -> WallCamera:
	var camera := WallCamera.mount(map, cell, Vector2i.ZERO, gs.balance.wall_camera_radius_tiles, 360.0)
	sim.light.add(CameraLight.new(camera))
	return camera


## A noise nobody made reaches `unit` on `cell`, outside the tick (`Senses.hear`).
func hear(unit: Unit, cell: Vector2i) -> void:
	unit.senses.hear(unit, sim.world, cell, null)


## Sets the energy a unit has saved up, which decides how many steps its next tick pays for.
func set_energy(unit: Unit, value: int) -> void:
	unit.energy.value = value


## An unalerted enemy standing guard on `cell`, of the patrol type unless one is given.
func guard(id: StringName, cell: Vector2i, facing := Vector2.LEFT, type: EnemyType = null) -> Enemy:
	var new_enemy := Enemy.new(id, cell, facing, [cell], type)
	sim.add_enemy(new_enemy)
	return new_enemy


## The enemy drawn as `id`, which has now seen the heroine where she stands and is chasing her.
func chaser(id: StringName) -> Enemy:
	var drawn: Enemy = enemy(id)
	alert(drawn, sim.heroine)
	return drawn


## `chaser` is alerted and after `target`, which it last saw on `seen_cell` (where the target stands, unless given).
func alert(chaser: Enemy, target: Unit, seen_cell := Grid.NO_CELL) -> void:
	chaser.alert_on(target, target.cell if seen_cell == Grid.NO_CELL else seen_cell)


## `watcher` remembers seeing `target` where it stands, without being alerted by it.
func remember(watcher: Enemy, target: Unit) -> void:
	watcher.remember(target, target.cell)


## Moves `unit` straight to `cell` in one go before the next tick, the way a Dash does (no cost, no cooldown), so
## enemies see the whole run (`Unit.moved_through`).
func dash(unit: Unit, cell: Vector2i) -> void:
	sim.place_unit(unit, cell)


## He is down, as after she fought his attacker off: he lies on his tile until she brings him back.
func down_him() -> void:
	sim.protagonist.is_downed = true


## She stays on her tile unless something makes her act (`HOLD_COVER`).
func hold_her_still() -> void:
	sim.heroine.stance = Heroine.Stance.HOLD_COVER


## The items, with the numbers their files give them.
func molotov() -> MolotovItem:
	return Items.MOLOTOV as MolotovItem


func crystal() -> CrystalItem:
	return Items.RESONANCE_CRYSTAL as CrystalItem


## Sets `cells` on fire for `ticks`, burning as hard as a Molotov.
func burn(cells: Array[Vector2i], ticks: int) -> void:
	var zone := FireSystem.Zone.new(cells, ticks)
	zone.damage_per_tick = molotov().fire_damage_per_tick
	zone.heroine_impact_mana_cost = molotov().heroine_shield_mana_cost
	zone.heroine_burn_mana_per_tick = molotov().heroine_burn_mana_per_tick
	sim.fires.ignite(zone)


## The patrol type chasing at another of the three speeds.
func type_with_chase_speed(speed: EnemyType.ChaseSpeed) -> EnemyType:
	var type := EnemyTypes.PATROL.duplicate() as EnemyType
	type.chase_speed = speed
	return type


## The patrol type with different HP.
func type_with_hp(max_hp: float) -> EnemyType:
	var type := EnemyTypes.PATROL.duplicate() as EnemyType
	type.max_hp = max_hp
	return type


## Waits tick by tick until `is_done` returns true, for `max_ticks` at most.
func tick_until(is_done: Callable, max_ticks: int = 40) -> void:
	for _i in range(max_ticks):
		if is_done.call():
			return
		pass_tick()


## How every pin on her ended so far, from the log.
func pin_resolutions() -> Array:
	var result: Array = []
	for event: CombatEvents.PinEnded in sim.log.of_kind(CombatEvents.PinEnded):
		result.append(event.resolution)
	return result


func assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])


## An enemy two tiles wide (its anchor and the tile to its right), for rules that must hold for big units.
class WideEnemy extends Enemy:
	func get_cells() -> Array[Vector2i]:
		return [cell, cell + Vector2i.RIGHT] as Array[Vector2i]


## A `WideEnemy` with its anchor on `cell`, alerted on her.
func wide_chaser(cell: Vector2i) -> Enemy:
	var wide := WideEnemy.new(&"wide", cell, Vector2.LEFT, [cell])
	sim.add_enemy(wide)
	alert(wide, sim.heroine)
	return wide


## The enemy holding her (the oldest hold, when there are several), or null.
func her_holder() -> Enemy:
	var holders: Array[Enemy] = sim.pins.holders_of(sim.heroine)
	return holders[0] if not holders.is_empty() else null


## The enemy holding him, or null.
func his_holder() -> Enemy:
	var holders: Array[Enemy] = sim.pins.holders_of(sim.protagonist)
	return holders[0] if not holders.is_empty() else null


## A scripted hold on her: nobody holds her, but she is held and the instability climbs as in a pin.
func pin_her() -> void:
	sim.pins.grab(null, sim.heroine)


## A scripted hold on him.
func hold_him() -> void:
	sim.pins.grab(null, sim.protagonist)


## Ends every hold on her.
func free_her() -> void:
	for hold in sim.pins.holds_on(sim.heroine):
		sim.pins.release(hold, PinSystem.Resolution.LET_GO)


## Ends every hold on him.
func free_him() -> void:
	for hold in sim.pins.holds_on(sim.protagonist):
		sim.pins.release(hold, PinSystem.Resolution.LET_GO)


## A room trap of `type` catches her where she stands.
func trap_her(type: TrapType = TrapTypes.BASIC) -> void:
	sim.pins.spring_trap(sim.heroine, type, &"test_trap", sim.heroine.cell)
