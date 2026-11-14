class_name FireSystem
extends RefCounted
## Single owner of what is burning: the fire zones and how long each has left. Burning cells block pathfinding
## and give light. What fire does to the units standing in it is applied by `CombatSim` (`_burn_fires`).


## One burning area (a Molotov's footprint).
class Zone:
	var cells: Array[Vector2i] = []
	var ttl_ticks: int


var zones: Array[Zone] = []
## Every burning cell, rebuilt when a zone starts or goes out.
var _burning: Dictionary[Vector2i, bool] = {}


## Sets `cells` on fire for `duration_ticks`.
func ignite(cells: Array[Vector2i], duration_ticks: int) -> void:
	var zone := Zone.new()
	zone.cells = cells
	zone.ttl_ticks = duration_ticks
	zones.append(zone)
	_rebuild()


func is_burning(cell: Vector2i) -> bool:
	return _burning.has(cell)


## The set itself, not a copy: read it, do not change it.
func get_burning_cells() -> Dictionary[Vector2i, bool]:
	return _burning


## One tick passes: every zone burns down, and spent zones go out.
func age() -> void:
	for i in range(zones.size() - 1, -1, -1):
		zones[i].ttl_ticks -= 1
		if zones[i].ttl_ticks <= 0:
			zones.remove_at(i)
	_rebuild()


func clear() -> void:
	zones.clear()
	_rebuild()


func _rebuild() -> void:
	_burning = {}
	for zone in zones:
		for c in zone.cells:
			_burning[c] = true
