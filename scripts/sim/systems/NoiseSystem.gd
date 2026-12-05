class_name NoiseSystem
extends RefCounted
## Noise (stealth.md, Noise): a tile, a radius, how many ticks it lasts and what made it. `emit` is the one way to
## make one; each source reads its radius from where its numbers live (`BalanceConfig`, the item, `TrapType`). Every
## tick, each noise still going reaches its hearers within its radius (walls do not stop it), oldest first, so the
## newest one an enemy hears is the one it investigates (`Senses.hear`). Its hearers are every enemy, or the units it
## names: a chase step is heard by her only.


## One noise still going.
class Sound:
	var cell: Vector2i
	var radius_tiles: float
	var ticks_left: int
	## The unit that made it, or null (an item, a trap, her bloom).
	var source: Unit
	## Who can hear it; empty for every enemy.
	var hearers: Array[Unit]

	func _init(p_cell: Vector2i, p_radius: float, p_ticks: int, p_source: Unit, p_hearers: Array[Unit]) -> void:
		cell = p_cell
		radius_tiles = p_radius
		ticks_left = p_ticks
		source = p_source
		hearers = p_hearers


var sounds: Array[Sound] = []

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## A noise on `cell` reaching `radius_tiles`, heard for `ticks` ticks (1: only on the tick it is made), made by
## `source` and heard by `hearers` (every enemy when empty). A radius of 0 makes no noise.
func emit(cell: Vector2i, radius_tiles: float, ticks: int = 1, source: Unit = null, hearers: Array[Unit] = []) -> void:
	if radius_tiles <= 0.0 or ticks <= 0:
		return
	sounds.append(Sound.new(cell, radius_tiles, ticks, source, hearers))
	sim.log.add(CombatEvents.NoiseMade.new(cell, radius_tiles))


## Every noise still going reaches its hearers in its radius, then counts down a tick.
func tick() -> void:
	for sound in sounds:
		var hearers: Array = sound.hearers if not sound.hearers.is_empty() else sim.enemies
		for hearer: Unit in hearers:
			if hearer != sound.source and hearer.senses != null and Grid.within(hearer.cell, sound.cell, sound.radius_tiles):
				hearer.senses.hear(hearer, sim.world, sound.cell, sound.source)
	for i in range(sounds.size() - 1, -1, -1):
		sounds[i].ticks_left -= 1
		if sounds[i].ticks_left <= 0:
			sounds.remove_at(i)
