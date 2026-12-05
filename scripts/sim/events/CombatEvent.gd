class_name CombatEvent
extends RefCounted
## One thing that happened in the combat. `CombatSim` writes these to its `CombatLog` as it applies actions and
## resolves a tick; views, `StoryDirector`, `TickManager` and tests read them. The kinds are in `CombatEvents`.

## The combat tick it happened on (set by the log). The player's action is logged on the tick it leads into.
var tick: int = 0


## A short name for a unit in log lines.
static func unit_name(unit: Unit) -> String:
	return "nobody" if unit == null else String(unit.id)
