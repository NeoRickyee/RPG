class_name DashAction
extends Action
## Her Dash (heroine.md, Dash and attack): a straight run to `to_cell`, landing facing `facing`, any way she likes. It
## reaches `heroine_dash_range_tiles` with no wall or prop on the line, costs `heroine_dash_mana_cost` and starts the
## `heroine_dash_cooldown_ticks` cooldown. A mana cost never refuses it while she has usable mana (mana.md, Spending to
## zero). It is the one move of her turn: after it only an attack may follow (`strike`, for a Dash-Strike). Landing
## breaks off every fight she was in.

var to_cell: Vector2i
var facing: Vector2
## The enemy she strikes once she lands (a Dash-Strike), or null.
var strike: Enemy
## Paying for it Peaked her: whatever else she planned for the tick is dropped.
var peaked: bool = false


func _init(p_to_cell: Vector2i, p_facing: Vector2, p_strike: Enemy = null) -> void:
	to_cell = p_to_cell
	facing = p_facing
	strike = p_strike


## The Dash is ready: no cooldown, standing, and some usable mana.
static func is_ready(world: WorldView) -> bool:
	var body: HeroineBody = world.body
	return body.heroine_dash_cd <= 0 and not body.is_heroine_collapsed() and body.mana_current > 0.0


## A Dash can take her from `from_cell` to `cell`: within `heroine_dash_range_tiles`, in a straight run that no wall
## or prop blocks.
static func reaches(world: WorldView, from_cell: Vector2i, cell: Vector2i) -> bool:
	return Grid.within(from_cell, cell, world.balance.heroine_dash_range_tiles) and world.map.has_clear_run(from_cell, cell)


## She can land on `cell` from where she stands: another free floor tile a Dash reaches.
static func can_land_on(world: WorldView, cell: Vector2i) -> bool:
	var her: Vector2i = world.heroine.cell
	return (
		cell != her
		and world.map.is_walkable(cell)
		and not world.blockers_for(world.heroine).has(cell)
		and reaches(world, her, cell)
	)


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	return (
		actor == sim.heroine
		and not sim.heroine.dashed_this_tick
		and sim.world.heroine_can_act()
		and is_ready(sim.world)
		and can_land_on(sim.world, to_cell)
	)


## She lands and turns, then pays: a spend that Peaks her does so on the tile she landed on.
func apply(sim: CombatSim, actor: Unit) -> void:
	var her: Heroine = sim.heroine
	her.dashed_this_tick = true
	her.dash_strike = strike
	sim.place_unit(actor, to_cell)
	sim.fights.break_off()
	actor.turn_to(facing)
	sim.body.start_dash_cooldown()
	peaked = sim.body.spend_mana(sim.balance.heroine_dash_mana_cost)
