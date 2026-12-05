class_name Hold
extends RefCounted
## One unit held: by an enemy (`holder`), by a room trap (`trap`), or by a scripted hold with neither. `PinSystem`
## keeps the list of them; a unit can be under several at once (a trap and an enemy).

## The enemy holding, or null for a trap or a scripted hold.
var holder: Enemy
var held: Unit
## The kind of trap holding, or null.
var trap: TrapType
## The room trap's own id, for story events (`TrapCondition`).
var trap_id: StringName
## Ticks this hold has lasted.
var ticks: int = 0
## Grab tier 0 (combat.md): an enemy that took her while she was down, or one that outlasted her Peak. It keeps her
## down after her collapse and she cannot break free, until her next Peak or until it lets go.
var holds_down: bool = false


func _init(p_holder: Enemy, p_held: Unit, p_trap: TrapType = null, p_trap_id: StringName = &"") -> void:
	holder = p_holder
	held = p_held
	trap = p_trap
	trap_id = p_trap_id
