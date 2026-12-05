@tool
class_name JudgementBalance
extends Resource
## Her judgement (`FightForecast`, `StandScore`, her brain; heroine.md): how she forecasts a fight, scores where to
## stand, and remembers cones.

@export var fight_mana_reserve: float = 20.0 ## Her fight forecast ends badly once her mana_current would fall below this
@export var fight_forecast_max_ticks: int = 40 ## How far ahead the forecast rolls a fight; one still going then ends badly
@export var cone_memory_ticks: int = 3 ## How long she goes around the cone of a moving enemy she has lost sight of (heroine.md, Cones she knows)
@export var unknown_enemy_caution_multiplier: float = 1.5 ## An enemy she has only heard: the default HP and hit cost times this
## How she scores a tile and a facing to stand on (`StandScore`), higher is better. How the fight forecast ends counts
## first: each step from her back taken, to her mana below the reserve, to every enemy down, is worth this.
@export var stand_score_outcome_weight: float = 1000.0
@export var stand_score_per_reacher: float = -10.0 ## Each enemy that can reach a tile next to her there
@export var stand_score_back_reachable: float = -30.0 ## One of them can reach her back tile
@export var stand_score_fought_in_front: float = 15.0 ## The enemy she fights stands on her front tile
