@tool
class_name HeroineBalance
extends Resource
## How she moves (heroine.md): the Dash, the follow leash, and her walking and running pace.

@export var heroine_dash_range_tiles: float = 4.0 ## Shorter than an enemy's sight, so a Dash-Strike from straight ahead starts inside its cone
@export var heroine_dash_mana_cost: float = 5.0
@export var heroine_dash_cooldown_ticks: int = 8
@export var companion_leash_tiles: int = 1 ## PASSIVE_FOLLOW regroups when farther than this (Manhattan) from him
@export var heroine_walk_energy_cost: int = 120 ## 1 tile per tick
@export var heroine_run_energy_cost: int = 80 ## 1.5 tiles per tick: catching up with him, or coming to free him
