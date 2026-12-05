@tool
class_name TrapCondition
extends StoryCondition
## The trap that was sprung, or that started the pin, is this one (the name of its `RoomTrapMarker`).

@export var trap_id: StringName = &""


func passes(ctx: StoryEvent.Context) -> bool:
	if ctx.event is CombatEvents.TrapSprung:
		return (ctx.event as CombatEvents.TrapSprung).trap_id == trap_id
	if ctx.event is CombatEvents.PinStarted:
		return (ctx.event as CombatEvents.PinStarted).trap_id == trap_id
	return false
