@tool
class_name PaceBalance
extends Resource
## Time in a fight (stealth.md, Time): the energy every unit gains per tick, and how long a blocked patrol waits.

@export var base_tick_energy_threshold: int = 120 ## Energy every AI unit gains per tick; an action is paid from it. His key press is one tick
@export var patrol_blocked_ticks: int = 2 ## A patrol blocked this many ticks in a row turns back to its previous waypoint
