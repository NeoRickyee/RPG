class_name GameStateBus
extends Node
## Global State Bus (`GameState.gd` Autoload).
## Implements the Zero-Gap Mana/Instability invariant, Complex Peak Recovery,
## Diegetic HUD telemetry calculations, SLG 30-minute scheduler, and 3-Tier Rolling Auto-Save.

# ==============================================================================
# Enums
# ==============================================================================

enum OutfitIntegrityTier {
	TIER_0_DEPLETED = 0,
	TIER_1_CRITICAL = 1,
	TIER_2_EXPOSED = 2,
	TIER_3_COMPROMISED = 3,
	TIER_4_INTACT = 4,
}

enum StatusEffect {
	STATUS_NONE = 0,
	STATUS_AGITATED = 1,
}

enum DailyPhase {
	PHASE_MORNING_COMMUTE = 0,
	PHASE_DAYTIME = 1,
	PHASE_EVENING_OPERATIONS = 2,
	PHASE_NIGHT_HOME = 3,
}

## Content of an active pin, derived live from `outfit_integrity_tier` (never from a timer).
## Hard escalation is only reachable at `TIER_0_DEPLETED`, i.e. when she is pinned again during
## `recovery_cooldown` after a Peak — so it is always avoidable through gameplay.
enum GrabState {
	GRAB_NONE = 0,
	GRAB_OVER_CLOTHES = 1, ## TIER_4 / TIER_3 — she can still self-unpin
	GRAB_EXPOSED_CONTACT = 2, ## TIER_2 / TIER_1 — needs player rescue before Peak
	GRAB_HARD_ESCALATION = 3, ## TIER_0 — re-pinned during recovery_cooldown
}

enum HeroineStance {
	PASSIVE_FOLLOW = 0,
	HOLD_COVER = 1,
	AUTONOMOUS_PURGE = 2,
}

# ==============================================================================
# Signals
# ==============================================================================

signal mana_state_changed(mana_total: float, mana_current: float, instability_gauge: float)
signal outfit_tier_changed(new_tier: OutfitIntegrityTier, fabric_opacity: float)
signal peak_triggered(is_muffled_hold: bool, bloom_radius_tiles: float)
signal recovery_cooldown_changed(remaining_ticks: int)
## The collapse ended and the Peak reset applied.
signal heroine_stood_up()
signal crystal_state_changed(charge: float, is_contaminated: bool)
signal slg_tick_advanced(day_index: int, phase: DailyPhase, tick_in_day: int)
signal combat_curfew_reached()
signal combat_friendly_fire_game_over()

# ==============================================================================
# Configuration & Canonical State Variables (See Core Variable Glossary)
# ==============================================================================

const DEFAULT_BALANCE_PATH: String = "res://data/default_balance.tres"
const SAVE_DIR: String = "user://saves/"
const SAVE_PRE_COMBAT: String = "autosave_pre_combat.sav"
const SAVE_DAY_START: String = "autosave_day_start.sav"

var balance: BalanceConfig = preload(DEFAULT_BALANCE_PATH)

## Base maximum capacity of the heroine's mana pool.
var mana_max: float = 100.0
## Locks away `instability_gauge %` of `mana_total` (0.0 to 100.0).
var instability_gauge: float = 0.0
## Total daily mana reserve stored in the heroine's body (0.0 to mana_max).
var mana_total: float = 100.0
## Strictly calculated as `mana_total * (1.0 - instability_gauge / 100.0)`.
var mana_current: float = 100.0
## Tuning slider controlling how much spending mana while unstable nudges instability upward.
var spell_strain_factor: float = 0.35

## Diegetic HUD state replacing a traditional mana bar.
var outfit_integrity_tier: OutfitIntegrityTier = OutfitIntegrityTier.TIER_4_INTACT
## Circular mana-scent detection ring in logical tiles (3.5 to 8.0 tiles).
var aura_scent_radius: float = 3.5
## Status effect flag (e.g., STATUS_AGITATED after contaminated crystal contact).
var status_effect: StatusEffect = StatusEffect.STATUS_NONE

## Gates home SLG interactions and unlocks higher-efficiency crystal-charging tiers.
var intimacy_level: float = 0.0
## Insulated mana reserve carried by the crystal object (0.0 to 150.0).
var crystal_charge: float = 0.0
## Set to true when exposed to contaminated water.
var crystal_is_contaminated: bool = false

## Collapse after a Peak (in combat ticks): she is on her knees, TIER_0_DEPLETED, unable to move or act.
var recovery_cooldown: int = 0
## Weakened state (in combat ticks) after the collapse: standing, but with low movement speed and low damage.
var weakened_ticks: int = 0
## Maximum number of heavy items (Wall Camera, Molotov, Resonance Crystal) per run.
var heavy_slots_max: int = 2
## Consumed (1 per step) to sprint 2 tiles/tick; regenerates when waiting/walking unalerted.
var player_stamina: int = 4
## Cooldown timer (0 to 8 ticks) after executing a 6-tile Dash-Assassination.
var heroine_dash_cd: int = 0

## Tracks open-ended daily progression within a chapter (Day 1, Day 2 ... Day N).
var chapter_day_index: int = 1
## Current discrete 30-min SLG tick within the day (0 to 33).
var current_slg_tick_in_day: int = 0
## Current daily phase derived from `current_slg_tick_in_day`.
var current_daily_phase: DailyPhase = DailyPhase.PHASE_MORNING_COMMUTE

## Increments when the heroine patrols the same combat area.
var enemy_adaptation_tier: int = 0
## Tracks rival harassment escalation on the heroine (0 to 5).
var rival_interference_level: int = 0
## Bitmask tracking story and side-story events (e.g. forgotten camera, chipped shard).
var event_flags: int = 0

# Runtime tactical modifiers
var heroine_stance: HeroineStance = HeroineStance.PASSIVE_FOLLOW
var is_crouching: bool = false
var is_holding_close: bool = false
var is_self_suppressing: bool = false
var is_in_camera_light: bool = false
var grid_distance_to_heroine: float = 1.0
## Pin state is owned by the combat sim's `PinSystem`; this holds a read-only reference to it.
var _pins: PinSystem = null
## Number of Peaks triggered this session (telemetry; lets callers detect a Peak caused by a spend).
var peak_count: int = 0


func _ready() -> void:
	apply_balance_config(balance)
	reset_to_new_game()


## Applies a BalanceConfig resource (can be hot-swapped in tests or Inspector).
func apply_balance_config(cfg: BalanceConfig) -> void:
	if cfg == null:
		return
	balance = cfg
	mana_max = balance.mana_max
	spell_strain_factor = balance.spell_strain_factor
	heavy_slots_max = balance.heavy_slots_max
	player_stamina = mini(player_stamina, balance.player_stamina_max)
	_recalculate_invariant_and_telemetry()


## Resets all state variables to clean Day 1 defaults.
func reset_to_new_game() -> void:
	mana_max = balance.mana_max
	spell_strain_factor = balance.spell_strain_factor
	mana_total = mana_max
	instability_gauge = 0.0
	mana_current = mana_max
	status_effect = StatusEffect.STATUS_NONE
	intimacy_level = 0.0
	crystal_charge = 0.0
	crystal_is_contaminated = false
	recovery_cooldown = 0
	weakened_ticks = 0
	heavy_slots_max = balance.heavy_slots_max
	player_stamina = balance.player_stamina_max
	heroine_dash_cd = 0
	chapter_day_index = 1
	current_slg_tick_in_day = 0
	current_daily_phase = DailyPhase.PHASE_MORNING_COMMUTE
	enemy_adaptation_tier = 0
	rival_interference_level = 0
	event_flags = 0
	heroine_stance = HeroineStance.PASSIVE_FOLLOW
	is_crouching = false
	is_holding_close = false
	is_self_suppressing = false
	is_in_camera_light = false
	grid_distance_to_heroine = 1.0
	_recalculate_invariant_and_telemetry()


# ==============================================================================
# Core Mana, Instability & Peak Recovery Formulas (Section 3.1)
# ==============================================================================

## Strict Usable Mana Invariant (Zero Slack Gap):
## `mana_current = mana_total * (1.0 - instability_gauge / 100.0)`
func get_mana_available_ceiling() -> float:
	return mana_total * (1.0 - instability_gauge / 100.0)


## Adds or subtracts instability and strictly syncs `mana_current`.
## Peaks when `instability_gauge` reaches 100 or `mana_current` reaches 0.
## During a collapse instability is held at 100 and nothing changes it.
func add_instability(delta: float, is_muffled_hold: bool = false) -> void:
	if is_heroine_collapsed():
		return
	instability_gauge = clampf(instability_gauge + delta, 0.0, 100.0)
	mana_current = get_mana_available_ceiling()
	if instability_gauge >= 100.0 or mana_current <= 0.0:
		trigger_peak(is_muffled_hold)
	else:
		_recalculate_invariant_and_telemetry()


## Spending Mana in Combat (`spend_mana(M)` with tuning slider `k = spell_strain_factor`):
## 1. `mana_total = maxf(0.0, mana_total - M)`
## 2. `delta_current = M * ((1.0 - k) * (1.0 - instability_gauge / 100.0) + k)`
## 3. `mana_current = maxf(0.0, mana_current - delta_current)`
## 4. Sync `instability_gauge = 100.0 * (1.0 - mana_current / mana_total)` or trigger Peak.
## During a collapse only `mana_total` drops; instability stays held at 100.
func spend_mana(amount: float) -> void:
	if amount <= 0.0:
		return
	if is_heroine_collapsed():
		mana_total = maxf(0.0, mana_total - amount)
		_recalculate_invariant_and_telemetry()
		return
	var k: float = spell_strain_factor
	var instab_ratio: float = instability_gauge / 100.0
	mana_total = maxf(0.0, mana_total - amount)
	var delta_current: float = amount * ((1.0 - k) * (1.0 - instab_ratio) + k)
	mana_current = maxf(0.0, mana_current - delta_current)

	if mana_total <= 0.0 or mana_current <= 0.0:
		trigger_peak(false)
	else:
		instability_gauge = clampf(100.0 * (1.0 - (mana_current / mana_total)), 0.0, 100.0)
		_recalculate_invariant_and_telemetry()


## Peak (see `docs/design/mana.md`): every Peak, open or `[Hold Close]`, starts the same collapse.
## Instability is held at 100 for `peak_recovery_cooldown_ticks`, so `mana_current` is 0 and the tier is
## `TIER_0_DEPLETED` by the normal formula. The reset runs when she stands up (`_stand_up`).
## Listeners of `peak_triggered` run the discharge (the combat sim incapacitates a pinning enemy).
## A Peak costs no calendar time.
func trigger_peak(is_muffled_hold: bool = false) -> void:
	peak_count += 1
	weakened_ticks = 0
	is_holding_close = false
	instability_gauge = 100.0
	mana_current = 0.0
	recovery_cooldown = balance.peak_recovery_cooldown_ticks
	var bloom_radius: float = (
		balance.peak_bloom_radius_muffled_tiles
		if is_muffled_hold
		else balance.peak_bloom_radius_open_tiles
	)
	recovery_cooldown_changed.emit(recovery_cooldown)
	peak_triggered.emit(is_muffled_hold, bloom_radius)
	_recalculate_invariant_and_telemetry()


## End of the collapse: the Peak reset (`mana_total = clamp(total * (1 - x) + y * mana_max)`, instability to
## `peak_instability_reset`), then the weakened ticks.
func _stand_up() -> void:
	recovery_cooldown = 0
	var x: float = balance.peak_total_mana_loss_ratio
	var y: float = balance.peak_max_mana_gain_ratio
	mana_total = clampf(mana_total * (1.0 - x) + (y * mana_max), 0.0, mana_max)
	instability_gauge = balance.peak_instability_reset
	mana_current = get_mana_available_ceiling()
	weakened_ticks = balance.peak_weakened_ticks
	recovery_cooldown_changed.emit(recovery_cooldown)
	heroine_stood_up.emit()
	_recalculate_invariant_and_telemetry()


# ==============================================================================
# Pin Encounter Rules (rescue window = instability_gauge only)
# ==============================================================================

## Binds the combat sim's pin state (the only owner of "is she pinned"). Pass null to unbind.
func bind_pin_system(pins: PinSystem) -> void:
	_pins = pins
	_recalculate_invariant_and_telemetry()


func get_pin_system() -> PinSystem:
	return _pins


## True while an enemy holds her. Read from the bound `PinSystem`.
func is_heroine_pinned() -> bool:
	return _pins != null and _pins.is_heroine_pinned()


## Current grab state while pinned, derived from `outfit_integrity_tier`.
func get_grab_state() -> GrabState:
	if not is_heroine_pinned():
		return GrabState.GRAB_NONE
	match outfit_integrity_tier:
		OutfitIntegrityTier.TIER_4_INTACT, OutfitIntegrityTier.TIER_3_COMPROMISED:
			return GrabState.GRAB_OVER_CLOTHES
		OutfitIntegrityTier.TIER_0_DEPLETED:
			return GrabState.GRAB_HARD_ESCALATION
		_:
			return GrabState.GRAB_EXPOSED_CONTACT


## Maps the current grab state to the content escalation level presenters must request from `ContentGate`.
func get_grab_escalation_level() -> int:
	match get_grab_state():
		GrabState.GRAB_OVER_CLOTHES:
			return ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT
		GrabState.GRAB_EXPOSED_CONTACT:
			return ContentGateBus.EscalationLevel.L2_EXPOSED_CONTACT
		GrabState.GRAB_HARD_ESCALATION:
			return ContentGateBus.EscalationLevel.L3_HARD_ESCALATION
		_:
			return ContentGateBus.EscalationLevel.L0_NONE


## Ticks left before an active pin reaches Peak at the current instability rate (the rescue window).
## -1 while collapsed (instability is held) or when pins add no instability.
func get_pin_ticks_to_peak() -> int:
	var rate: float = balance.pin_instability_per_tick
	if rate <= 0.0 or is_heroine_collapsed():
		return -1
	return int(ceilf((100.0 - instability_gauge) / rate))


func is_heroine_collapsed() -> bool:
	return recovery_cooldown > 0


func is_heroine_weakened() -> bool:
	return recovery_cooldown <= 0 and weakened_ticks > 0


## Movement energy cost multiplier for the heroine (1.0 normally, higher while weakened).
func get_heroine_move_cost_multiplier() -> float:
	return balance.weakened_move_cost_multiplier if is_heroine_weakened() else 1.0


## Damage multiplier for the heroine (1.0 normally, lower while weakened).
func get_heroine_damage_multiplier() -> float:
	return balance.weakened_damage_multiplier if is_heroine_weakened() else 1.0


## Sensory Resonance Call: spends `crystal_call_mana_ratio * mana_total` through `spend_mana`, so usable mana
## drops and `mana_total` / `instability_gauge` update with it. `mana_max` (the ceiling) never changes.
func perform_crystal_call() -> void:
	spend_mana(balance.crystal_call_mana_ratio * mana_total)


## Self-unpin rule: after `self_unpin_delay_ticks` pinned, she breaks free on her own while her outfit
## is still `TIER_3_COMPROMISED` or better and she is not collapsed. No timers or stage counters.
func can_heroine_self_unpin(pin_ticks: int) -> bool:
	if pin_ticks < balance.self_unpin_delay_ticks or recovery_cooldown > 0:
		return false
	return get_effective_mana_ratio() >= balance.tier_3_compromised_min


## Spends `self_unpin_mana_cost` to shove the attacker off. Returns false if the spend itself triggered Peak.
func perform_self_unpin() -> bool:
	var peaks_before: int = peak_count
	spend_mana(balance.self_unpin_mana_cost)
	return peak_count == peaks_before


## Processes 1 combat tick: dash cooldown, collapse / weakened countdown, then pin, hold or suppress instability.
## On the tick she stands up the Peak reset applies first, and a pin that held through the collapse
## continues under the normal rules on that same tick.
func process_combat_tick() -> void:
	if heroine_dash_cd > 0:
		heroine_dash_cd -= 1

	if recovery_cooldown > 0:
		recovery_cooldown -= 1
		if recovery_cooldown == 0:
			_stand_up()
		else:
			recovery_cooldown_changed.emit(recovery_cooldown)
			_recalculate_invariant_and_telemetry()
			return # Collapsed: instability is held at 100
	elif weakened_ticks > 0:
		weakened_ticks -= 1

	if is_heroine_pinned():
		add_instability(balance.pin_instability_per_tick, false)
	elif is_holding_close:
		add_instability(balance.hold_close_instability_per_tick, true)
	elif is_self_suppressing and instability_gauge >= balance.self_suppress_safe_threshold:
		add_instability(balance.forced_self_suppress_instability_per_tick, false)
	else:
		_recalculate_invariant_and_telemetry()


## Evaluates whether the heroine AI is allowed to autonomously self-suppress her aura.
## Rule: Never autonomously self-suppress at or above the 40% safe threshold.
func can_ai_self_suppress() -> bool:
	return instability_gauge < balance.self_suppress_safe_threshold and recovery_cooldown <= 0


## Applies Molotov fire to the heroine:
## - `TIER_1_CRITICAL` or better: her uniform shields her for `spend_mana(molotov_heroine_shield_mana_cost)`.
## - `TIER_0_DEPLETED` (which includes every collapse): the game's only Combat Game Over.
func apply_molotov_to_heroine() -> bool:
	return apply_fire_to_heroine(balance.molotov_heroine_shield_mana_cost)


## Fire touching her: her uniform absorbs it for `spend_mana(mana_cost)`, or at `TIER_0_DEPLETED` it is the
## Combat Game Over. Used for the impact and for every tick she stands on a burning tile. Returns false on Game Over.
func apply_fire_to_heroine(mana_cost: float) -> bool:
	if outfit_integrity_tier == OutfitIntegrityTier.TIER_0_DEPLETED:
		combat_friendly_fire_game_over.emit()
		return false
	spend_mana(mana_cost)
	return true


## Contact Absorption Rule (`distance <= crystal_contact_max_distance_tiles`).
## A clean charge also ends a collapse at once: the Peak reset applies, she stands up weakened, and then the
## charge flows in (open question 1 in `DESIGN_CHECKLIST.md` keeps this current behaviour for now).
func try_absorb_crystal(distance_tiles: float) -> bool:
	if distance_tiles > balance.crystal_contact_max_distance_tiles:
		return false
	if crystal_charge <= 0.0 and not crystal_is_contaminated:
		return false

	if not crystal_is_contaminated:
		if is_heroine_collapsed():
			_stand_up()
		# The charge refills mana_total (up to mana_max) and restores usable mana directly (up to the new
		# mana_total); instability_gauge is then re-derived from the zero-gap invariant, so it drops.
		mana_total = clampf(mana_total + crystal_charge, 0.0, mana_max)
		mana_current = minf(mana_current + crystal_charge, mana_total)
		if mana_total > 0.0:
			instability_gauge = clampf(100.0 * (1.0 - (mana_current / mana_total)), 0.0, 100.0)
	else:
		status_effect = StatusEffect.STATUS_AGITATED
		add_instability(balance.crystal_contamination_instability_spike, false)

	crystal_charge = 0.0
	crystal_is_contaminated = false
	crystal_state_changed.emit(crystal_charge, crystal_is_contaminated)
	_recalculate_invariant_and_telemetry()
	return true


# ==============================================================================
# Diegetic HUD & Telemetry Calculations (Zero UI Bars — Section 3.1 & 3.2)
# ==============================================================================

func get_effective_mana_ratio() -> float:
	if mana_max <= 0.0:
		return 0.0
	return clampf(mana_current / mana_max, 0.0, 1.0)


func get_crystal_brightness() -> float:
	var dist: float = maxf(grid_distance_to_heroine, 1.0)
	return clampf((mana_total / mana_max) * (1.0 / dist), 0.05, 1.0)


## Returns crystal facet ring count (1 to 4) representing `mana_total`.
func get_crystal_active_ring_count() -> int:
	var ratio: float = mana_total / maxf(mana_max, 1.0)
	if ratio >= 0.75:
		return 4
	elif ratio >= 0.50:
		return 3
	elif ratio >= 0.25:
		return 2
	elif ratio > 0.0:
		return 1
	return 0


## Returns crystal heartbeat pulse frequency in Hz (0.5 to 12.0 Hz), or 0.0 when locked in a flatline hum.
func get_crystal_flicker_hz() -> float:
	if is_heroine_pinned():
		return 0.0 # Continuous flatline hum
	return lerpf(
		balance.crystal_flicker_min_hz,
		balance.crystal_flicker_max_hz,
		clampf(instability_gauge / 100.0, 0.0, 1.0)
	)


func get_crystal_tint() -> Color:
	return balance.crystal_contaminated_tint if crystal_is_contaminated else balance.crystal_clean_tint


## Returns shader parameters for `portrait_status.gdshader`.
func get_portrait_shader_params() -> Dictionary:
	var fabric_opacity: float = 1.0
	var tremor_px: float = 0.0
	match outfit_integrity_tier:
		OutfitIntegrityTier.TIER_4_INTACT:
			fabric_opacity = 1.0
			tremor_px = 0.0
		OutfitIntegrityTier.TIER_3_COMPROMISED:
			fabric_opacity = 0.75
			tremor_px = 0.0
		OutfitIntegrityTier.TIER_2_EXPOSED:
			fabric_opacity = 0.35
			tremor_px = 1.0
		OutfitIntegrityTier.TIER_1_CRITICAL:
			fabric_opacity = 0.50
			tremor_px = 3.0
		OutfitIntegrityTier.TIER_0_DEPLETED:
			fabric_opacity = 0.0
			tremor_px = 4.0

	if is_heroine_pinned():
		tremor_px = maxf(tremor_px, 3.0)

	return {
		"outfit_integrity_tier": outfit_integrity_tier,
		"fabric_opacity": fabric_opacity,
		"flush_intensity": clampf(instability_gauge / 100.0, 0.0, 1.0),
		"tremor_px": tremor_px,
	}


# ==============================================================================
# Public setters for runtime modifiers (each re-derives the invariant and telemetry)
# ==============================================================================

## Re-derives `mana_current`, aura radius and outfit tier from the stored state and emits telemetry.
func refresh_telemetry() -> void:
	_recalculate_invariant_and_telemetry()


func set_crouching(enabled: bool) -> void:
	is_crouching = enabled
	_recalculate_invariant_and_telemetry()


func set_holding_close(enabled: bool) -> void:
	is_holding_close = enabled
	_recalculate_invariant_and_telemetry()


## Position-derived telemetry: crystal distance and whether she stands in camera light.
func set_heroine_position_telemetry(distance_tiles: float, in_camera_light: bool) -> void:
	grid_distance_to_heroine = distance_tiles
	is_in_camera_light = in_camera_light
	_recalculate_invariant_and_telemetry()


func set_crystal_charge(charge: float) -> void:
	crystal_charge = charge
	crystal_state_changed.emit(crystal_charge, crystal_is_contaminated)


## Contaminated water spoils a charged crystal: it will raise instability instead of restoring mana.
func contaminate_crystal() -> void:
	if crystal_charge <= 0.0:
		return
	crystal_is_contaminated = true
	crystal_state_changed.emit(crystal_charge, crystal_is_contaminated)


func _recalculate_invariant_and_telemetry() -> void:
	instability_gauge = clampf(instability_gauge, 0.0, 100.0)
	mana_total = clampf(mana_total, 0.0, mana_max)
	mana_current = mana_total * (1.0 - instability_gauge / 100.0)

	# Calculate Dynamic Mana Scent Radius (1x1 Logical Tiles — standing, crouching, and camera-lit use identical radius)
	if is_holding_close:
		aura_scent_radius = 0.0
	else:
		var radius: float = lerpf(
			balance.aura_scent_radius_min,
			balance.aura_scent_radius_max,
			instability_gauge / 100.0
		)
		if is_self_suppressing:
			radius *= (1.0 - balance.self_suppress_aura_reduction)
		aura_scent_radius = maxf(0.0, radius)

	# Update Outfit Integrity Tier
	var prev_tier: OutfitIntegrityTier = outfit_integrity_tier
	var ratio: float = get_effective_mana_ratio()
	if ratio < balance.tier_1_critical_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_0_DEPLETED
	elif ratio >= balance.tier_4_intact_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_4_INTACT
	elif ratio >= balance.tier_3_compromised_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_3_COMPROMISED
	elif ratio >= balance.tier_2_exposed_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_2_EXPOSED
	else:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_1_CRITICAL

	mana_state_changed.emit(mana_total, mana_current, instability_gauge)
	if prev_tier != outfit_integrity_tier:
		var params: Dictionary = get_portrait_shader_params()
		outfit_tier_changed.emit(outfit_integrity_tier, float(params["fabric_opacity"]))


# ==============================================================================
# Discrete SLG 30-Minute Scheduler & Daily Persistence (Section 4.1)
# ==============================================================================

func get_total_slg_ticks_per_day() -> int:
	return (
		balance.morning_commute_ticks
		+ balance.daytime_ticks
		+ balance.evening_operations_ticks
		+ balance.night_home_ticks
	)


func advance_slg_ticks(ticks: int = 1) -> void:
	for _i in range(ticks):
		_advance_single_slg_tick()


func _advance_single_slg_tick() -> void:
	var prev_phase: DailyPhase = current_daily_phase
	current_slg_tick_in_day += 1

	var total_day_ticks: int = get_total_slg_ticks_per_day()
	if current_slg_tick_in_day >= total_day_ticks:
		_process_overnight_sleep()
		chapter_day_index += 1
		current_slg_tick_in_day = 0
		current_daily_phase = DailyPhase.PHASE_MORNING_COMMUTE
		save_day_start_and_history()
		slg_tick_advanced.emit(chapter_day_index, current_daily_phase, current_slg_tick_in_day)
		return

	current_daily_phase = _resolve_phase_for_tick(current_slg_tick_in_day)

	# Daytime passive decay: -0.5% instability per 30-min daytime tick
	if current_daily_phase == DailyPhase.PHASE_DAYTIME:
		instability_gauge = maxf(0.0, instability_gauge - balance.daytime_instability_decay_per_tick)
		_recalculate_invariant_and_telemetry()

	# Curfew transition at 21:00 (end of Evening Operations)
	if prev_phase == DailyPhase.PHASE_EVENING_OPERATIONS and current_daily_phase == DailyPhase.PHASE_NIGHT_HOME:
		combat_curfew_reached.emit()

	slg_tick_advanced.emit(chapter_day_index, current_daily_phase, current_slg_tick_in_day)


func _resolve_phase_for_tick(tick_index: int) -> DailyPhase:
	var t_morning: int = balance.morning_commute_ticks
	var t_daytime: int = t_morning + balance.daytime_ticks
	var t_evening: int = t_daytime + balance.evening_operations_ticks
	if tick_index < t_morning:
		return DailyPhase.PHASE_MORNING_COMMUTE
	elif tick_index < t_daytime:
		return DailyPhase.PHASE_DAYTIME
	elif tick_index < t_evening:
		return DailyPhase.PHASE_EVENING_OPERATIONS
	return DailyPhase.PHASE_NIGHT_HOME


## Overnight sleep (24:00 - 07:00):
## Restores `mana_total = mana_max (100.0)` and clears 85% of instability (`* 0.15`).
func _process_overnight_sleep() -> void:
	mana_total = mana_max
	instability_gauge = clampf(instability_gauge * balance.overnight_instability_retention, 0.0, 100.0)
	recovery_cooldown = 0
	weakened_ticks = 0
	status_effect = StatusEffect.STATUS_NONE
	player_stamina = balance.player_stamina_max
	heroine_dash_cd = 0
	_recalculate_invariant_and_telemetry()


# ==============================================================================
# 3-Tier Rolling Auto-Save System (Section 4.2)
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	return {
		"mana_max": mana_max,
		"instability_gauge": instability_gauge,
		"mana_total": mana_total,
		"mana_current": mana_current,
		"spell_strain_factor": spell_strain_factor,
		"status_effect": int(status_effect),
		"intimacy_level": intimacy_level,
		"crystal_charge": crystal_charge,
		"crystal_is_contaminated": crystal_is_contaminated,
		"recovery_cooldown": recovery_cooldown,
		"weakened_ticks": weakened_ticks,
		"heavy_slots_max": heavy_slots_max,
		"player_stamina": player_stamina,
		"heroine_dash_cd": heroine_dash_cd,
		"chapter_day_index": chapter_day_index,
		"current_slg_tick_in_day": current_slg_tick_in_day,
		"current_daily_phase": int(current_daily_phase),
		"enemy_adaptation_tier": enemy_adaptation_tier,
		"rival_interference_level": rival_interference_level,
		"event_flags": event_flags,
	}


func from_save_dictionary(data: Dictionary) -> void:
	mana_max = float(data.get("mana_max", balance.mana_max))
	instability_gauge = float(data.get("instability_gauge", 0.0))
	mana_total = float(data.get("mana_total", mana_max))
	spell_strain_factor = float(data.get("spell_strain_factor", balance.spell_strain_factor))
	status_effect = int(data.get("status_effect", 0)) as StatusEffect
	intimacy_level = float(data.get("intimacy_level", 0.0))
	crystal_charge = float(data.get("crystal_charge", 0.0))
	crystal_is_contaminated = bool(data.get("crystal_is_contaminated", false))
	recovery_cooldown = int(data.get("recovery_cooldown", 0))
	weakened_ticks = int(data.get("weakened_ticks", 0))
	heavy_slots_max = int(data.get("heavy_slots_max", balance.heavy_slots_max))
	player_stamina = int(data.get("player_stamina", balance.player_stamina_max))
	heroine_dash_cd = int(data.get("heroine_dash_cd", 0))
	chapter_day_index = int(data.get("chapter_day_index", 1))
	current_slg_tick_in_day = int(data.get("current_slg_tick_in_day", 0))
	current_daily_phase = int(data.get("current_daily_phase", 0)) as DailyPhase
	enemy_adaptation_tier = int(data.get("enemy_adaptation_tier", 0))
	rival_interference_level = int(data.get("rival_interference_level", 0))
	event_flags = int(data.get("event_flags", 0))
	_recalculate_invariant_and_telemetry()


func save_pre_combat() -> Error:
	return _write_save_file(SAVE_PRE_COMBAT)


func save_day_start_and_history() -> Error:
	var err_start: Error = _write_save_file(SAVE_DAY_START)
	var history_slot: int = ((chapter_day_index - 1) % 15) + 1
	var history_filename: String = "history_day_%02d.sav" % history_slot
	var err_hist: Error = _write_save_file(history_filename)
	return err_start if err_start != OK else err_hist


func load_save_slot(filename: String) -> Error:
	var full_path: String = SAVE_DIR + filename
	if not FileAccess.file_exists(full_path):
		return ERR_FILE_NOT_FOUND
	var file: FileAccess = FileAccess.open(full_path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var json_text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(json_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return ERR_PARSE_ERROR
	from_save_dictionary(parsed as Dictionary)
	return OK


func _write_save_file(filename: String) -> Error:
	var dir_err: Error = DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err
	var full_path: String = SAVE_DIR + filename
	var file: FileAccess = FileAccess.open(full_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var json_text: String = JSON.stringify(to_save_dictionary(), "\t")
	file.store_string(json_text)
	file.close()
	return OK
