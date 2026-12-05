@tool
class_name ControlSettings
extends Resource
## How the controls feel, not the balance of the game: the auto-play rates and how a held direction key repeats.
## The combat scene has one (`data/control_settings.tres`); a player options menu can change it later.

@export var auto_tick_interval_sec: float = 1.0 ## Hold Space / Play: 1 tick per second
@export var auto_tick_fast_interval_sec: float = 0.33 ## Fast: 3 ticks per second
@export var move_repeat_delay_sec: float = 0.3 ## A held direction key steps again after this
@export var move_repeat_interval_sec: float = 0.25 ## ...then every this, while it stays down
