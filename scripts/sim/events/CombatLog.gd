class_name CombatLog
extends RefCounted
## Everything that happened in one combat, in order. `CombatSim` owns it and adds to it wherever it changes
## state; `HeroineBody` adds what her body does (a Peak, standing up). Read it three ways: listen to `logged` to
## react at once, take a tick's events from `CombatSim.tick_completed`, or look through `history` afterwards
## (`print(sim.log)` is the story of the fight).

signal logged(event: CombatEvent)

## The tick new events are stamped with.
var tick: int = 0
var history: Array[CombatEvent] = []

var _taken: int = 0


func add(event: CombatEvent) -> void:
	event.tick = tick
	history.append(event)
	logged.emit(event)


## The events added since the last call.
func take_new() -> Array[CombatEvent]:
	var events: Array[CombatEvent] = history.slice(_taken)
	_taken = history.size()
	return events


## Events of one kind, oldest first: `log.of_kind(CombatEvents.PinStarted)`.
func of_kind(kind: Script) -> Array[CombatEvent]:
	var events: Array[CombatEvent] = []
	for event in history:
		if is_instance_of(event, kind):
			events.append(event)
	return events


## The latest event of one kind, or null.
func last_of_kind(kind: Script) -> CombatEvent:
	for i in range(history.size() - 1, -1, -1):
		if is_instance_of(history[i], kind):
			return history[i]
	return null


func clear() -> void:
	history.clear()
	_taken = 0
	tick = 0


func _to_string() -> String:
	var lines: PackedStringArray = []
	for event in history:
		lines.append("[%d] %s" % [event.tick, event])
	return "\n".join(lines)
