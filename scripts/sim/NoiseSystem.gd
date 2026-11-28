class_name NoiseSystem
extends RefCounted
## Noise (stealth.md, Noise): a tile, a radius and how many ticks it lasts. `emit` is the one way to make one; each
## source reads its radius from where its numbers live (`BalanceConfig`, the item, `TrapType`). Every tick, each
## noise still going reaches the enemies within its radius (walls do not stop it), oldest first, so the newest one
## an enemy hears is the one it investigates (`Enemy.hear`).


## One noise still going.
class Sound:
	var cell: Vector2i
	var radius_tiles: float
	var ticks_left: int

	func _init(p_cell: Vector2i, p_radius: float, p_ticks: int) -> void:
		cell = p_cell
		radius_tiles = p_radius
		ticks_left = p_ticks


var sounds: Array[Sound] = []

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## A noise on `cell` reaching `radius_tiles`, heard for `ticks` ticks (1: only on the tick it is made). A radius of 0
## makes no noise.
func emit(cell: Vector2i, radius_tiles: float, ticks: int = 1) -> void:
	if radius_tiles <= 0.0 or ticks <= 0:
		return
	sounds.append(Sound.new(cell, radius_tiles, ticks))
	sim.log.add(CombatEvents.NoiseMade.new(cell, radius_tiles))


## Every noise still going reaches the enemies in its radius, then counts down a tick.
func tick() -> void:
	for sound in sounds:
		for enemy in sim.enemies:
			if Grid.within(enemy.cell, sound.cell, sound.radius_tiles):
				enemy.hear(sim.world, sound.cell)
	for i in range(sounds.size() - 1, -1, -1):
		sounds[i].ticks_left -= 1
		if sounds[i].ticks_left <= 0:
			sounds.remove_at(i)
