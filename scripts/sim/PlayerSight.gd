class_name PlayerSight
extends RefCounted
## Fog of war (stealth.md, Vision): what the player sees and what he has sensed without seeing. He sees with his
## cone, his sense halo and his own tile, plus camera and fire light; her sight is never shared. `sees(unit)` is the
## one question for a unit, asked for enemies and for her alike: the pawns, her scent ring, the portrait and
## full-screen event art read it. Fog pings are the `~` an enemy leaves where it picks up her scent
## (`CombatEvents.ScentPicked`), shown in the fog for `SCENT_PING_TTL_TICKS`.

## Ticks a scent ping stays on the map.
const SCENT_PING_TTL_TICKS: int = 2


## A `~` left where an enemy picked up her scent.
class FogPing:
	var cell: Vector2i
	var ttl_ticks: int

	func _init(p_cell: Vector2i, p_ttl: int) -> void:
		cell = p_cell
		ttl_ticks = p_ttl


var pings: Array[FogPing] = []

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
	p_sim.log.logged.connect(_on_event_logged)


## Pings age by one tick.
func tick() -> void:
	for i in range(pings.size() - 1, -1, -1):
		pings[i].ttl_ticks -= 1
		if pings[i].ttl_ticks <= 0:
			pings.remove_at(i)


## His vision cone (tile units). `into_blockers` extends it across the first wall or prop it hits (for lighting).
func cone_polygon(into_blockers: bool = false) -> PackedVector2Array:
	var him: Protagonist = sim.protagonist
	var balance: BalanceConfig = sim.balance
	return Sight.polygon(sim.map, sim.map.cell_center(him.cell), him.facing, balance.player_vision_tiles, balance.vision_cone_angle_deg, into_blockers)


## His sense halo all around him (tile units, a full circle of `player_sense_halo_tiles`; walls still block).
func halo_polygon(into_blockers: bool = false) -> PackedVector2Array:
	var him: Protagonist = sim.protagonist
	return Sight.polygon(sim.map, sim.map.cell_center(him.cell), Vector2.ZERO, sim.balance.player_sense_halo_tiles, 360.0, into_blockers)


## Walkable tiles he sees with his own eyes: his cone, his halo and his own tile (light not included). Kept until he
## moves or turns; read it, do not change it.
func seen_cells() -> Dictionary[Vector2i, bool]:
	var him: Protagonist = sim.protagonist
	var key: Array = [him.cell, him.facing]
	if key == _seen_key:
		return _seen_cells
	_seen_key = key
	_seen_cells = {him.cell: true}
	for c in Sight.covered_cells(sim.map, cone_polygon()):
		_seen_cells[c] = true
	for c in Sight.covered_cells(sim.map, halo_polygon()):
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


## He sees it, or a fog ping marks one of its tiles.
func is_detected(enemy: Enemy) -> bool:
	if sees(enemy):
		return true
	for cell in enemy.get_cells():
		if has_ping_at(cell):
			return true
	return false


func has_ping_at(cell: Vector2i) -> bool:
	for ping in pings:
		if ping.cell == cell:
			return true
	return false


func _on_event_logged(event: CombatEvent) -> void:
	if event is CombatEvents.ScentPicked:
		pings.append(FogPing.new((event as CombatEvents.ScentPicked).enemy.cell, SCENT_PING_TTL_TICKS))
