class_name FireSystem
extends RefCounted
## What is burning, and what fire does (items.md, combat.md): the fire zones and how long each has left, and what
## they do to whoever stands in them. Burning cells block pathfinding and give light.


## One burning area (a Molotov's footprint).
class Zone:
	var cells: Array[Vector2i] = []
	var ttl_ticks: int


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


## Sets `cells` on fire for `duration_ticks`. An enemy holding someone in it lets go. If she is in it, her uniform
## shields her (`TIER_1`+) or, at `TIER_0`, it is the Combat Game Over (`HeroineBody.apply_molotov_to_heroine`).
func ignite(cells: Array[Vector2i], duration_ticks: int) -> void:
	var zone := Zone.new()
	zone.cells = cells
	zone.ttl_ticks = duration_ticks
	zones.append(zone)
	_rebuild()
	sim.log.add(CombatEvents.FireStarted.new(cells, duration_ticks))
	if sim.world.is_in_fire(sim.heroine):
		sim.body.apply_molotov_to_heroine()
	sim.pins.release_holders_in_fire()


## One tick of fire: holders in it let go, every enemy in it takes `molotov_fire_damage_per_tick`, she pays
## `molotov_heroine_burn_mana_per_tick` if she is in it (Game Over at `TIER_0`), then the fires burn down.
func tick() -> void:
	sim.pins.release_holders_in_fire()
	for enemy in sim.enemies:
		if enemy.is_active() and sim.world.is_in_fire(enemy):
			sim.damage_enemy(enemy, sim.balance.molotov_fire_damage_per_tick)
	if sim.world.is_in_fire(sim.heroine):
		sim.body.apply_fire_to_heroine(sim.balance.molotov_heroine_burn_mana_per_tick)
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


func _rebuild() -> void:
	_burning = {}
	for zone in zones:
		for c in zone.cells:
			_burning[c] = true
