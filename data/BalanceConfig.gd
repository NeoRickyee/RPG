@tool
class_name BalanceConfig
extends Resource
## Every tuning number that is the same for the whole game, grouped by system (`default_balance.tres`). All of
## them are playtest placeholders. What differs per kind of enemy is in its `EnemyType` file.

@export_group("Mana and Peak")
@export var mana_max: float = 100.0
@export_range(0.0, 1.0, 0.01) var spell_strain_factor: float = 0.35 ## k in spend_mana(M)
@export_range(0.0, 1.0, 0.01) var peak_total_mana_loss_ratio: float = 0.25 ## x: share of mana_total lost in the Peak reset
@export_range(0.0, 1.0, 0.01) var peak_max_mana_gain_ratio: float = 0.15 ## y: share of mana_max gained in the Peak reset
@export_range(0.0, 100.0, 0.5) var peak_instability_reset: float = 40.0 ## Instability after the reset (when she stands up)
@export var peak_recovery_cooldown_ticks: int = 6 ## Collapse after every Peak (incl. [Hold Close]): ticks on her knees, instability held at 100
@export var peak_weakened_ticks: int = 8 ## After the collapse she stands up weakened (low speed, low damage) for this many ticks
@export var weakened_move_cost_multiplier: float = 2.0 ## Movement energy cost multiplier while weakened (2.0 = half speed)
@export_range(0.05, 1.0, 0.05) var weakened_damage_multiplier: float = 0.5 ## Damage multiplier while weakened (fights last longer)
@export var peak_bloom_radius_open_tiles: float = 3.5 ## Bloom radius of an open Peak, and the radius of its noise
@export var peak_bloom_radius_muffled_tiles: float = 2.5 ## Bloom radius of a muffled [Hold Close] Peak, and of its noise

@export_group("Outfit Tiers (share of mana_max that is usable)")
@export_range(0.0, 1.0, 0.01) var tier_4_intact_min: float = 0.75
@export_range(0.0, 1.0, 0.01) var tier_3_compromised_min: float = 0.50
@export_range(0.0, 1.0, 0.01) var tier_2_exposed_min: float = 0.25
@export_range(0.0, 1.0, 0.01) var tier_1_critical_min: float = 0.01

@export_group("Scent and Suppression")
@export var aura_scent_radius_min: float = 3.5 ## Radius in tiles at 0 instability
@export var aura_scent_radius_max: float = 8.0 ## Radius in tiles at 100 instability
@export var hold_close_instability_per_tick: float = 2.5 ## Instability per tick during [Hold Close]

@export_group("Pins")
@export var pin_instability_per_tick: float = 15.0 ## Instability per tick while pinned. This rate alone sets the rescue window: ticks_to_peak = (100 - instability_gauge) / rate
## Pin ticks she endures before she may self-unpin. Whether she can is mechanical: only while her
## outfit_integrity_tier is TIER_3_COMPROMISED or better (tier_3_compromised_min).
@export var self_unpin_delay_ticks: int = 1
## Mana spent (spend_mana) to shove the attacker off; the attacker is then in an ordinary fight with her.
@export var self_unpin_mana_cost: float = 20.0
## Noise radii (stealth.md, Noise). A radius of 0 makes no noise.
@export var walking_step_noise_radius_tiles: float = 1.5 ## His or her walking step: the 8 tiles around the walker
@export var heroine_run_noise_radius_tiles: float = 0.0 ## Her running step
@export var enemy_attack_noise_radius_tiles: float = 4.0 ## Each hit an enemy lands on her
@export var molotov_noise_radius_tiles: float = 5.0 ## A Molotov impact
@export var chase_step_noise_radius_tiles: float = 3.0 ## A chasing enemy's step, heard by her only: the fastest chase move plus one tile
## Damage a self-unpin deals to every enemy holding her.
@export var self_unpin_damage: float = 20.0
## Damage her Peak discharge deals to an enemy kind that resists being knocked out by it (a boss); any other kind
## holding her is knocked out.
@export var peak_discharge_damage: float = 50.0
## Damage a clean crystal's release deals to every enemy holding her.
@export var crystal_unpin_damage: float = 40.0
## Damage a contaminated crystal's release deals to every enemy holding her, more than a boss takes from her Peak.
@export var contaminated_crystal_unpin_damage: float = 70.0

@export_group("Fights")
@export var heroine_attack_damage: float = 10.0 ## Damage per heroine attack in a fight
@export var heroine_attack_mana_cost: float = 0.0 ## spend_mana per heroine attack
@export_range(0.05, 1.0, 0.05) var alerted_damage_multiplier: float = 0.5 ## Damage multiplier against an alerted (!) target
@export_range(0.05, 1.0, 0.05) var frontal_hit_mana_multiplier: float = 0.5 ## Share of an enemy's attack_mana_cost a hit from her front tile costs her
@export var assassination_damage: float = 50.0 ## Damage of an attack on an unalerted target, including the strike of a Dash-Strike
@export var protagonist_knockaside_tiles: int = 1 ## How far an enemy shoves the protagonist off its path to her (1-2)
@export var protagonist_revive_mana_cost: float = 15.0 ## spend_mana when she brings a downed protagonist back

@export_group("Her Judgement of a Fight")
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

@export_group("Heroine Dash and Follow")
@export var heroine_dash_range_tiles: float = 4.0 ## Shorter than an enemy's sight, so a Dash-Strike from straight ahead starts inside its cone
@export var heroine_dash_mana_cost: float = 5.0
@export var heroine_dash_cooldown_ticks: int = 8
@export var companion_leash_tiles: int = 1 ## PASSIVE_FOLLOW regroups when farther than this (Manhattan) from him

@export_group("Ticks and Action Energy")
@export var base_tick_energy_threshold: int = 120 ## Energy every AI unit gains per tick; an action is paid from it. His key press is one tick
@export var auto_tick_interval_sec: float = 1.0 ## Hold Space / Play: 1 tick per second
@export var auto_tick_fast_interval_sec: float = 0.33 ## Fast: 3 ticks per second
@export var move_repeat_delay_sec: float = 0.3 ## A held direction key steps again after this
@export var move_repeat_interval_sec: float = 0.25 ## ...then every this, while it stays down
@export var heroine_walk_energy_cost: int = 120 ## 1 tile per tick
@export var heroine_run_energy_cost: int = 80 ## 1.5 tiles per tick: catching up with him, or coming to free him

@export_group("Vision and Detection")
@export var vision_cone_angle_deg: float = 145.0
@export var player_vision_tiles: float = 6.0 ## His cone, and hers
@export var player_sense_halo_tiles: float = 1.5 ## He also senses all around him out to this radius (1.5 = the 8 tiles around him; walls still block)
@export_range(0.05, 1.0, 0.05) var vision_tile_min_coverage: float = 0.25 ## Share of a tile a vision or light shape must cover for the tile to count as seen (every viewer and camera)
@export var enemy_alert_broadcast_tiles: float = 8.0 ## An alerted enemy alerts its allies within this range
@export var patrol_blocked_ticks: int = 2 ## A patrol blocked this many ticks in a row turns back to its previous waypoint
@export var wall_camera_radius_tiles: float = 7.0

@export_group("Protagonist")
@export var heavy_slots_max: int = 2
@export var player_stamina_max: int = 4

@export_group("Resonance Crystal")
@export var crystal_contamination_instability_spike: float = 50.0
@export var crystal_contact_max_distance_tiles: float = 2.0 ## Hand-off range
@export var crystal_throw_range_tiles: float = 4.0 ## Throw range

@export_group("Molotov")
@export var molotov_size_tiles: int = 3 ## A 3x3 area (1 tile around the impact)
@export var molotov_duration_ticks: int = 8
@export var molotov_throw_range_tiles: float = 6.0
@export var molotov_fire_damage_per_tick: float = 8.0 ## Damage to each enemy on a burning tile, every tick
@export var molotov_heroine_shield_mana_cost: float = 15.0 ## spend_mana when the impact reaches her
@export var molotov_heroine_burn_mana_per_tick: float = 4.0 ## spend_mana each tick she stands on a burning tile

@export_group("Calendar")
@export var daytime_instability_decay_per_tick: float = 0.5 ## Instability lost per 30-minute daytime tick (8 over 16 ticks)
@export_range(0.0, 1.0, 0.01) var overnight_instability_retention: float = 0.15 ## Share of the day's instability kept overnight
@export var morning_commute_ticks: int = 4 ## 07:00 - 09:00
@export var daytime_ticks: int = 16 ## 09:00 - 17:00
@export var evening_operations_ticks: int = 8 ## 17:00 - 21:00
@export var night_home_ticks: int = 6 ## 21:00 - 24:00
