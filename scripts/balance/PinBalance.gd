@tool
class_name PinBalance
extends Resource
## Holds (`PinSystem`, combat.md): the instability a pin adds, her self-unpin, and the Peak discharge.

@export var pin_instability_per_tick: float = 15.0 ## Instability per tick while pinned. This rate alone sets the rescue window: ticks_to_peak = (100 - instability_gauge) / rate
## Pin ticks she endures before she may self-unpin. Whether she can is mechanical: only while her
## outfit_integrity_tier is TIER_3_COMPROMISED or better (tier_3_compromised_min).
@export var self_unpin_delay_ticks: int = 1
## Mana spent (spend_mana) to shove the attacker off; the attacker is then in an ordinary fight with her.
@export var self_unpin_mana_cost: float = 20.0
## Damage a self-unpin deals to every enemy holding her.
@export var self_unpin_damage: float = 20.0
## Damage her Peak discharge deals to an enemy kind that resists being knocked out by it (a boss); any other kind
## holding her is knocked out.
@export var peak_discharge_damage: float = 50.0
