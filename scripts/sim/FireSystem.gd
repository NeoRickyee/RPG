class_name FireSystem
extends RefCounted
## What is burning, and what fire does (items.md, combat.md): the fire zones and how long each has left, and what
## they do to whoever stands in them. Burning cells block pathfinding and give light.


## One burning area (a Molotov's footprint) and what it does, as its source sets it.
class Zone:
	var cells: Array[Vector2i] = []
	var ttl_ticks: int
	var damage_per_tick: float = 0.0 ## To each enemy on it, every tick
	var heroine_impact_mana_cost: float = 0.0 ## spend_mana when it starts on her
	var heroine_burn_mana_per_tick: float = 0.0 ## spend_mana each tick she stands on it

	func _init(p_cells: Array[Vector2i], p_ttl_ticks: int) -> void:
		cells = p_cells
		ttl_ticks = p_ttl_ticks


var zones: Array[Zone] = []
## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef
## Every burning cell, rebuilt when a zone starts or goes out.
var _burning: Dictionary[Vector2i, bool] = {}


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## Sets `zone` on fire. An enemy holding someone in it lets go. If she is in it, her uniform shields her
## (`TIER_1`+) for the zone's impact cost or, at `TIER_0`, it is the Combat Game Over (`HeroineBody.apply_fire_to_heroine`).
func ignite(zone: Zone) -> void:
	zones.append(zone)
	_rebuild()
	sim.log.add(CombatEvents.FireStarted.new(zone.cells, zone.ttl_ticks))
	if _covers(zone, sim.heroine):
		sim.body.apply_fire_to_heroine(zone.heroine_impact_mana_cost)
	sim.pins.release_holders_in_fire()


## One tick of fire: holders in it let go, every enemy in it takes the zone's damage, she pays its burn if she is in
## it (Game Over at `TIER_0`), then the fires burn down. Where zones overlap, the strongest one counts.
func tick() -> void:
	sim.pins.release_holders_in_fire()
	for enemy in sim.enemies:
		if enemy.is_active() and sim.world.is_in_fire(enemy):
			sim.damage_enemy(enemy, _strongest(enemy, func(z: Zone) -> float: return z.damage_per_tick))
	if sim.world.is_in_fire(sim.heroine):
		sim.body.apply_fire_to_heroine(_strongest(sim.heroine, func(z: Zone) -> float: return z.heroine_burn_mana_per_tick))
	_age()


func is_burning(cell: Vector2i) -> bool:
	return _burning.has(cell)


## The set itself, not a copy: read it, do not change it.
func get_burning_cells() -> Dictionary[Vector2i, bool]:
	return _burning


## Every zone burns down a tick, and spent zones go out.
func _age() -> void:
	for i in range(zones.size() - 1, -1, -1):
		zones[i].ttl_ticks -= 1
		if zones[i].ttl_ticks <= 0:
			zones.remove_at(i)
	_rebuild()


## The highest `value` of the zones `unit` stands in.
func _strongest(unit: Unit, value: Callable) -> float:
	var best: float = 0.0
	for zone in zones:
		if _covers(zone, unit):
			best = maxf(best, value.call(zone))
	return best


func _covers(zone: Zone, unit: Unit) -> bool:
	for cell in unit.get_cells():
		if zone.cells.has(cell):
			return true
	return false


func _rebuild() -> void:
	_burning = {}
	for zone in zones:
		for c in zone.cells:
			_burning[c] = true
