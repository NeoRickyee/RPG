@tool
class_name ManaBalance
extends Resource
## Her body (`HeroineBody`, mana.md): the mana formulas, the Peak reset, the outfit tier thresholds, her scent, and
## what the day, the night and a contaminated charge do to her instability.

@export var mana_max: float = 100.0
@export_range(0.0, 1.0, 0.01) var spell_strain_factor: float = 0.35 ## k in spend_mana(M)
@export_range(0.0, 1.0, 0.01) var peak_total_mana_loss_ratio: float = 0.25 ## x: share of mana_total lost in the Peak reset
@export_range(0.0, 1.0, 0.01) var peak_max_mana_gain_ratio: float = 0.15 ## y: share of mana_max gained in the Peak reset
@export_range(0.0, 100.0, 0.5) var peak_instability_reset: float = 40.0 ## Instability after the reset (when she stands up)
@export_range(0.0, 1.0, 0.01) var tier_4_intact_min: float = 0.75
@export_range(0.0, 1.0, 0.01) var tier_3_compromised_min: float = 0.50
@export_range(0.0, 1.0, 0.01) var tier_2_exposed_min: float = 0.25
@export_range(0.0, 1.0, 0.01) var tier_1_critical_min: float = 0.01
@export var aura_scent_radius_min: float = 3.5 ## Radius in tiles at 0 instability
@export var aura_scent_radius_max: float = 8.0 ## Radius in tiles at 100 instability
@export var daytime_instability_decay_per_tick: float = 0.5 ## Instability lost per 30-minute daytime tick (8 over 16 ticks)
@export_range(0.0, 1.0, 0.01) var overnight_instability_retention: float = 0.15 ## Share of the day's instability kept overnight
## Instability a contaminated charge adds, from whichever crystal or shard it comes (mana.md). The crystal's own
## numbers are in its item file.
@export var crystal_contamination_instability_spike: float = 50.0
