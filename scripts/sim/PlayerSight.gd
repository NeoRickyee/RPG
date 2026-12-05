class_name PlayerSight
extends RefCounted
## Fog of war (stealth.md, Vision): what the player sees and what he has sensed without seeing. He sees with his
## cone, his sense halo and his own tile, plus camera and fire light; her sight is never shared. `sees(unit)` is the
## one question for a unit, asked for enemies and for her alike: the pawns, the fades, her scent ring, the portrait
## and full-screen event art read it. Nothing out of sight is marked: there is no free radar (stealth.md).

## The combat it belongs to, held weakly (the combat owns this object).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef
## The last answer of `seen_cells` and what he looked like when it was computed.
var _seen_cells: Dictionary[Vector2i, bool] = {}
var _seen_key: Array = []


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## His vision cone (tile units). `into_blockers` extends it across the first wall or prop it hits (for lighting).
func cone_polygon(into_blockers: bool = false) -> PackedVector2Array:
	return Sight.shape(sim.map, sim.protagonist.get_viewer(sim.world), into_blockers)


## His sense halo all around him (tile units, a full circle of `player_sense_halo_tiles`; walls still block).
func halo_polygon(into_blockers: bool = false) -> PackedVector2Array:
	var halo := Viewer.new(sim.protagonist.cell, Vector2.ZERO, sim.balance.vision.player_sense_halo_tiles, 360.0)
	return Sight.shape(sim.map, halo, into_blockers)


## Walkable tiles he sees with his own eyes: his cone, his halo and his own tile (light not included). Kept until he
## moves or turns; read it, do not change it.
func seen_cells() -> Dictionary[Vector2i, bool]:
	var him: Protagonist = sim.protagonist
	var key: Array = [him.cell, him.facing]
	if key == _seen_key:
		return _seen_cells
	_seen_key = key
	_seen_cells = {him.cell: true}
	for c in Sight.covered_cells(sim.map, cone_polygon(), sim.balance.vision.vision_tile_min_coverage):
		_seen_cells[c] = true
	for c in Sight.covered_cells(sim.map, halo_polygon(), sim.balance.vision.vision_tile_min_coverage):
		_seen_cells[c] = true
	return _seen_cells


## The player sees a cell inside his own sight or in camera or fire light.
func sees_cell(cell: Vector2i) -> bool:
	return seen_cells().has(cell) or sim.world.is_cell_lit(cell)


## The player sees a unit when he sees any of its tiles. Out of sight it is hidden, whatever it is doing.
func sees(unit: Unit) -> bool:
	if unit == null:
		return false
	for cell in unit.get_cells():
		if sees_cell(cell):
			return true
	return false
