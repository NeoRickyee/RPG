class_name HeroineSenses
extends Senses
## What she notices (heroine.md, What she knows): her cone, and chase steps she hears (stealth.md, Noise). They fill
## her record of enemies (`Unit.awareness`, one `KnownEnemy` each), which her brain reads instead of the enemy list.
## Her cone is never drawn and is not the player's sight.


## Her look at the end of a tick, after the enemies have moved (`_see`).
func look(unit: Unit, world: WorldView) -> Enemy.VisionResult:
	_see(unit as Heroine, world, true)
	return Enemy.VisionResult.new()


## Her look before her turn, and when a combat is set up (`_see`).
func look_before_turn(unit: Unit, world: WorldView) -> Unit:
	_see(unit as Heroine, world, false)
	return null


## She looks through her cone: every enemy in it is a seen entry, as it stands now, and whether it stands still
## (`KnownEnemy.saw_on`); an enemy she sees down is forgotten. The others keep what she last knew of them, except a
## cone she sees has gone from where it was.
func _see(her: Heroine, world: WorldView, at_tick_end: bool) -> void:
	var eyes: Viewer = her.get_viewer(world)
	for enemy in world.enemies:
		var known: KnownEnemy = her.known(enemy)
		if not Sight.sees(world.map, eyes, enemy.cell, world.balance.vision.vision_tile_min_coverage):
			if known != null:
				known.in_sight = false
				if Sight.sees(world.map, eyes, known.last_cell, world.balance.vision.vision_tile_min_coverage):
					known.cone = null # Its tile is empty: it no longer looks from there
			continue
		if not enemy.is_active():
			her.forget(enemy)
			continue
		if known == null:
			known = KnownEnemy.new(enemy, enemy.cell)
			her.awareness[enemy] = known
		known.saw_on(enemy.cell, world.tick(), at_tick_end)
		known.type = enemy.type
		known.in_sight = true
		known.cone = enemy.get_viewer(world) if enemy.is_watching(world) else null
		known.after_her = (
			world.fights.has(enemy)
			or world.pins.is_holding_unit(enemy, her)
			or (enemy.is_alerted() and enemy.select_chase_target(world) == her)
		)


## A chase step reaches her (`source` made it): the enemy is on that tile. One she does not see stays a tile to her.
func hear(unit: Unit, _world: WorldView, noise_cell: Vector2i, source: Unit) -> void:
	var her := unit as Heroine
	if not source is Enemy:
		return
	var known: KnownEnemy = her.known(source as Enemy)
	if known == null:
		her.awareness[source] = KnownEnemy.new(source as Enemy, noise_cell)
	elif not known.in_sight:
		known.last_cell = noise_cell
		known.still = false
		known.cone = null # It has moved: she no longer knows where it looks
