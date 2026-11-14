class_name FireSystem
extends RefCounted
## Single owner of what is burning: the fire zones and how long each has left. Burning cells block pathfinding
## and give light. What fire does to the units standing in it is applied by `CombatSim` (`_burn_fires`).


## One burning area (a Molotov's footprint).
class Zone:
	var cells: Array[Vector2i] = []
	var ttl_ticks: int


var zones: Array[Zone] = []


## Sets `cells` on fire for `duration_ticks`.
func ignite(cells: Array[Vector2i], duration_ticks: int) -> void:
	var zone := Zone.new()
	zone.cells = cells
	zone.ttl_ticks = duration_ticks
	zones.append(zone)


func is_burning(cell: Vector2i) -> bool:
	for zone in zones:
		if zone.cells.has(cell):
			return true
	return false


func get_burning_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for zone in zones:
		for c in zone.cells:
			cells[c] = true
	return cells


## One tick passes: every zone burns down, and spent zones go out.
func age() -> void:
	for i in range(zones.size() - 1, -1, -1):
		zones[i].ttl_ticks -= 1
		if zones[i].ttl_ticks <= 0:
			zones.remove_at(i)


func clear() -> void:
	zones.clear()
