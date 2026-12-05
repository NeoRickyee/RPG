@tool
class_name FightBalance
extends Resource
## Fights (`FightSystem`, combat.md): her strikes and what enemies' hits cost her, shoving him aside, and bringing
## him back.

@export var heroine_attack_damage: float = 10.0 ## Damage per heroine attack in a fight
@export var heroine_attack_mana_cost: float = 0.0 ## spend_mana per heroine attack
@export_range(0.05, 1.0, 0.05) var alerted_damage_multiplier: float = 0.5 ## Damage multiplier against an alerted (!) target
@export_range(0.05, 1.0, 0.05) var frontal_hit_mana_multiplier: float = 0.5 ## Share of an enemy's attack_mana_cost a hit from her front tile costs her
@export var assassination_damage: float = 50.0 ## Damage of an attack on an unalerted target, including the strike of a Dash-Strike
@export var protagonist_knockaside_tiles: int = 1 ## How far an enemy shoves the protagonist off its path to her (1-2)
@export var protagonist_revive_mana_cost: float = 15.0 ## spend_mana when she brings a downed protagonist back
