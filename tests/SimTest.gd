extends GutTest
## Base for tests that run a combat: a campaign (`gs`), her body, and a `CombatSim` on the sandbox room with
## the pair side by side and a charged crystal in his hands. A test file extends this and arranges the rest.

var gs: GameStateBus
var body: HeroineBody
var map: SimGridMap
var sim: CombatSim
var inventory: Inventory
var tm: TickManagerBus


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()
	body = gs.heroine
	use_room(SandboxRoomFixture.build_map(gs.balance.wall_camera_radius_tiles))


## Starts a fresh combat in `room`, both facing right.
func use_room(room: SimGridMap, protagonist_cell := Vector2i(3, 7), heroine_cell := Vector2i(2, 7)) -> void:
	map = room
	sim = CombatSim.new(map, body, gs.balance)
	sim.place_units(protagonist_cell, Vector2.RIGHT, heroine_cell, Vector2.RIGHT)
	inventory = sim.protagonist.inventory
	inventory.add(Items.RESONANCE_CRYSTAL)
	inventory.set_crystal_charge(100.0)
	tm = autofree(TickManagerBus.new()) as TickManagerBus
	tm.bind_sim(sim)


## An empty 21x15 room with the pair far apart, for rules that need no room.
func use_open_room() -> void:
	use_room(SimGridMap.new(), Vector2i(12, 7), Vector2i(2, 7))


## Clears the enemies and puts the pair on these cells.
func place(protagonist_cell: Vector2i, heroine_cell: Vector2i, heroine_facing := Vector2.RIGHT) -> void:
	sim.enemies.clear()
	sim.protagonist.cell = protagonist_cell
	sim.heroine.cell = heroine_cell
	sim.heroine.facing = heroine_facing


## An unalerted enemy standing guard on `cell`.
func guard(id: StringName, cell: Vector2i, facing := Vector2.LEFT) -> PatrolEnemy:
	var enemy := PatrolEnemy.new(id, cell, facing, [cell])
	sim.add_enemy(enemy)
	return enemy


## An enemy that has seen the heroine where she stands now and is chasing her.
func alerted_enemy(id: StringName, cell: Vector2i) -> PatrolEnemy:
	var enemy: PatrolEnemy = guard(id, cell)
	enemy.alert_on(sim.heroine.cell, true)
	return enemy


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
		sim.command_wait()


## How every pin on her ended so far, from the log.
func pin_resolutions() -> Array:
	var result: Array = []
	for event: CombatEvents.PinEnded in sim.log.of_kind(CombatEvents.PinEnded):
		result.append(event.resolution)
	return result


func assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])
