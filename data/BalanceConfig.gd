@tool
class_name BalanceConfig
extends Resource
## Centralized balancing and tuning configuration for all core game systems.
## Designed for rapid playtesting iteration in the Godot Inspector (`default_balance.tres`).

@export_group("Mana & Instability Math")
@export var mana_max: float = 100.0
@export_range(0.0, 1.0, 0.01) var spell_strain_factor: float = 0.35 ## k slider in spend_mana(M)
@export_range(0.0, 1.0, 0.01) var peak_total_mana_loss_ratio: float = 0.25 ## x% of current mana_total lost in the Peak reset
@export_range(0.0, 1.0, 0.01) var peak_max_mana_gain_ratio: float = 0.15 ## y% of mana_max gained in the Peak reset
@export_range(0.0, 100.0, 0.5) var peak_instability_reset: float = 40.0 ## Instability after the reset (when she stands up)
@export var peak_recovery_cooldown_ticks: int = 6 ## Collapse after every Peak (incl. [Hold Close]): ticks on her knees, instability held at 100
@export var peak_weakened_ticks: int = 8 ## After the collapse she stands up weakened (low speed, low damage) for this many ticks
@export var weakened_move_cost_multiplier: float = 2.0 ## Movement energy cost multiplier while weakened (2.0 = half speed)
@export_range(0.05, 1.0, 0.05) var weakened_damage_multiplier: float = 0.5 ## Damage multiplier while weakened (fights last longer)

@export_group("Outfit Integrity Thresholds (effective_mana_ratio)")
@export_range(0.0, 1.0, 0.01) var tier_4_intact_min: float = 0.75
@export_range(0.0, 1.0, 0.01) var tier_3_compromised_min: float = 0.50
@export_range(0.0, 1.0, 0.01) var tier_2_exposed_min: float = 0.25
@export_range(0.0, 1.0, 0.01) var tier_1_critical_min: float = 0.01

@export_group("Aura Scent & Suppression (1x1 Logical Tiles)")
@export var aura_scent_radius_min: float = 3.5 ## Radius in tiles at 0% instability
@export var aura_scent_radius_max: float = 8.0 ## Radius in tiles at 100% instability
@export var aura_pulse_interval_ticks: int = 3 ## Emits scent pulse every N combat ticks
@export_range(0.0, 1.0, 0.05) var camera_light_aura_reduction: float = 0.0 ## 0% reduction (camera-lit and unlit areas use the same aura radius)
@export_range(0.0, 1.0, 0.05) var crouch_aura_reduction: float = 0.0 ## 0% reduction (crouching uses standing aura radius)
@export var hold_close_instability_per_tick: float = 2.5 ## +2.5 instability/tick during [Hold Close]
@export var pin_instability_per_tick: float = 15.0 ## +15.0 instability/tick while pinned. This rate alone sets the rescue window: ticks_to_peak = (100 - instability_gauge) / rate
@export var self_suppress_safe_threshold: float = 40.0 ## Safe threshold below which heroine AI self-suppresses
@export_range(0.0, 1.0, 0.05) var self_suppress_aura_reduction: float = 0.70 ## -70% radius when self-suppressing
@export var forced_self_suppress_instability_per_tick: float = 4.0 ## Cost if forced above 40% threshold
@export var peak_bloom_radius_open_tiles: float = 6.0 ## Open Peak bloom radius in tiles
@export var peak_bloom_radius_muffled_tiles: float = 4.0 ## Muffled [Hold Close] Peak bloom radius in tiles

@export_group("Pin Encounter & Self-Unpin")
## Pin ticks the heroine endures before she may self-unpin. Eligibility itself is mechanical:
## she self-unpins only while her outfit_integrity_tier is TIER_3_COMPROMISED or better (tier_3_compromised_min).
@export var self_unpin_delay_ticks: int = 1
## Mana spent (via spend_mana) to shove the attacker off; the attacker is then in an ordinary fight with her.
@export var self_unpin_mana_cost: float = 20.0
## Damage dealt by sel-unpin to all pinning enemies
@export var self_unpin_damage: float = 20.0

@export_group("Fights (HP and damage)")
@export var patrol_enemy_hp: float = 30.0 ## Standard patrol enemy HP
@export var patrol_enemy_attack_mana_cost: float = 6.0 ## spend_mana per patrol-enemy hit that lands on her
@export var heroine_attack_damage: float = 10.0 ## Damage per heroine attack in a fight
@export var heroine_attack_mana_cost: float = 0.0 ## spend_mana per heroine attack
@export_range(0.05, 1.0, 0.05) var alerted_damage_multiplier: float = 0.5 ## Damage multiplier against an alerted (!) target
@export var assassination_damage: float = 50.0 ## attack damage on an unalerted target, including the attack portion of a dash strick
@export var protagonist_knockaside_tiles: int = 1 ## How far an enemy shoves the protagonist off its path to her (1-2)
@export var protagonist_revive_mana_cost: float = 15.0 ## spend_mana when she brings a downed protagonist back

@export_group("Diegetic Crystal Telemetry")
@export var crystal_max_charge: float = 150.0
@export var crystal_contamination_instability_spike: float = 50.0
@export var crystal_contact_max_distance_tiles: float = 2.0 ## Hand-off range
@export var crystal_throw_range_tiles: float = 4.0 ## Throw range
@export_range(0.0, 1.0, 0.01) var crystal_call_mana_ratio: float = 0.10 ## Sensory Resonance Call cost: spend_mana(ratio * mana_total)
@export var crystal_flicker_min_hz: float = 0.5
@export var crystal_flicker_max_hz: float = 12.0
@export var crystal_clean_tint: Color = Color("#00E5FF")
@export var crystal_contaminated_tint: Color = Color("#D500F9")

@export_group("SLG Daily Schedule & Persistence")
@export var daytime_instability_decay_per_tick: float = 0.5 ## -0.5% per 30-min daytime tick (-8.0% over 16 ticks)
@export_range(0.0, 1.0, 0.01) var overnight_instability_retention: float = 0.15 ## Retains 15% (clears 85%) overnight
@export var morning_commute_ticks: int = 4 ## 07:00 - 09:00
@export var daytime_ticks: int = 16 ## 09:00 - 17:00
@export var evening_operations_ticks: int = 8 ## 17:00 - 21:00
@export var night_home_ticks: int = 6 ## 21:00 - 24:00

@export_group("Step-Tick & Action Energy (100-Point Accumulator)")
@export var base_tick_energy_threshold: int = 100
@export var auto_tick_interval_sec: float = 1.0 ## Hold Space / Play: 1 tick per second
@export var auto_tick_fast_interval_sec: float = 0.33 ## Fast: 3 ticks per second
@export var protagonist_walk_energy_cost: int = 100 ## 1.0 tile/tick (1 tick per step)
@export var protagonist_crouch_energy_cost: int = 200 ## 0.5 tiles/tick (2 ticks per crouched step) — to be tuned in playtest
@export var protagonist_sprint_energy_cost: int = 50 ## 2.0 tiles/tick
@export var heroine_move_energy_cost: int = 80 ## 1.25 tiles/tick — PASSIVE_FOLLOW regroup speed
@export var heroine_solo_energy_cost: int = 100 ## 1.0 tile/tick — operating alone (HOLD_COVER / AUTONOMOUS_PURGE)
@export var enemy_patrol_energy_cost: int = 100 ## 1.0 tile/tick
@export var enemy_scent_drift_energy_cost: int = 200 ## 0.5 tiles/tick
@export var enemy_alert_chase_energy_cost: int = 80 ## 1.25 tiles/tick

@export_group("Stealth, Vision & Tactical Gadgets (1x1 Logical Tiles)")
@export var logical_tile_size_px: int = 32
@export var vision_cone_angle_deg: float = 145.0
@export var player_vision_standing_tiles: float = 6.0
@export var player_vision_crouching_tiles: float = 3.5
@export var player_sense_halo_tiles: float = 1.5 ## He also senses all around him out to this radius (1.5 = the 8 tiles around him; walls still block)
@export var enemy_vision_tiles: float = 5.0
@export_range(0.05, 1.0, 0.05) var vision_tile_min_coverage: float = 0.25 ## Share of a tile a vision or light shape must cover for the tile to count as seen (every viewer and camera)
@export var enemy_alert_broadcast_tiles: float = 8.0
@export var companion_leash_tiles: int = 1 ## PASSIVE_FOLLOW regroups when farther than this (Manhattan) from him
@export var heroine_dash_range_tiles: float = 6.0
@export var heroine_dash_mana_cost: float = 5.0
@export var heroine_dash_cooldown_ticks: int = 8
@export var heavy_slots_max: int = 2
@export var player_stamina_max: int = 4
@export var wall_camera_radius_tiles: float = 7.0
@export var spinning_camera_cone_tiles: float = 5.0
@export var spinning_camera_duration_ticks: int = 10
@export var molotov_size_tiles: int = 3 ## 3x3 tile area (1 tile around the impact)
@export var molotov_duration_ticks: int = 8
@export var molotov_heroine_shield_mana_cost: float = 15.0
@export var molotov_fire_damage_per_tick: float = 8.0 ## Damage to each enemy on a burning tile, every tick
@export var molotov_heroine_burn_mana_per_tick: float = 4.0 ## spend_mana each tick she stands on a burning tile (tuning)
@export var molotov_throw_range_tiles: float = 6.0
@export var restraint_trap_pin_ticks: int = 5
@export var doorbell_noise_radius_tiles: float = 6.0
@export var stone_throw_range_tiles: float = 6.0
@export var stone_noise_radius_tiles: float = 4.0
