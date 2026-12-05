@tool
class_name CollapseBalance
extends Resource
## What a Peak does to her in a fight (`CombatCondition`, mana.md): the collapse, the weakened ticks, the bloom, and
## `[Hold Close]`.

@export var peak_recovery_cooldown_ticks: int = 6 ## Collapse after every Peak (incl. [Hold Close]): ticks on her knees, instability held at 100
@export var peak_weakened_ticks: int = 8 ## After the collapse she stands up weakened (low speed, low damage) for this many ticks
@export var weakened_move_cost_multiplier: float = 2.0 ## Movement energy cost multiplier while weakened (2.0 = half speed)
@export_range(0.05, 1.0, 0.05) var weakened_damage_multiplier: float = 0.5 ## Damage multiplier while weakened (fights last longer)
@export var peak_bloom_radius_open_tiles: float = 3.5 ## Bloom radius of an open Peak, and the radius of its noise
@export var peak_bloom_radius_muffled_tiles: float = 2.5 ## Bloom radius of a muffled [Hold Close] Peak, and of its noise
@export var hold_close_instability_per_tick: float = 2.5 ## Instability per tick during [Hold Close]
