class_name TrapSystem
extends RefCounted
## The room traps the game placed before the player entered (combat.md, Room traps): where they are, whether they are
## still armed, and springing one when she steps on it. What its hold does is `PinSystem`'s; its numbers are its kind
## (`TrapType`).


## A game-placed trap that holds the heroine when she steps on it (one use).
class RoomTrap:
	var trap_id: StringName
	var cell: Vector2i
	var type: TrapType
	var armed: bool = true

	func _init(p_id: StringName, p_cell: Vector2i, p_type: TrapType) -> void:
		trap_id = p_id
		cell = p_cell
		type = p_type


var room_traps: Array[RoomTrap] = []

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## Places a trap of kind `type` (the basic trap when none is given) on `cell`.
func add(trap_id: StringName, cell: Vector2i, type: TrapType = null) -> RoomTrap:
	var trap := RoomTrap.new(trap_id, cell, type if type != null else TrapTypes.BASIC)
	room_traps.append(trap)
	return trap


## `unit` arrived on its tile: an armed trap there catches her, if nothing holds her yet, and makes its noise.
func on_unit_entered(unit: Unit) -> void:
	if unit != sim.heroine or sim.pins.is_held(unit):
		return
	for trap in room_traps:
		if trap.armed and trap.cell == unit.cell:
			trap.armed = false
			sim.pins.spring_trap(unit, trap.type, trap.trap_id, trap.cell)
			sim.noise.emit(trap.cell, trap.type.spring_noise_radius_tiles)
			return
