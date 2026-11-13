class_name HeroineBody
extends RefCounted
## The heroine's body: mana and instability, outfit tier, Peak and collapse, dash cooldown, the crystal and
## her aura. Headless, like the rest of `scripts/sim/`. `GameState` keeps one across days and saves it;
## `CombatSim` is handed it and drives it tick by tick. The rules are in `docs/design/mana.md`.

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

## Content of an active pin, derived live from `outfit_integrity_tier` (never from a timer).
## Hard escalation is only reachable at `TIER_0_DEPLETED`, i.e. when she is pinned again during
## `recovery_cooldown` after a Peak, so it is always avoidable through gameplay.
enum GrabState {
	GRAB_NONE = 0,
	GRAB_OVER_CLOTHES = 1, ## TIER_4 / TIER_3: she can still self-unpin
	GRAB_EXPOSED_CONTACT = 2, ## TIER_2 / TIER_1: needs player rescue before Peak
	GRAB_HARD_ESCALATION = 3, ## TIER_0: re-pinned during recovery_cooldown
}

signal mana_state_changed(mana_total: float, mana_current: float, instability_gauge: float)
signal outfit_tier_changed(new_tier: OutfitIntegrityTier, fabric_opacity: float)
signal peak_triggered(is_muffled_hold: bool, bloom_radius_tiles: float)
signal recovery_cooldown_changed(remaining_ticks: int)
## The collapse ended and the Peak reset applied.
signal heroine_stood_up()
signal crystal_state_changed(charge: float, is_contaminated: bool)
signal combat_friendly_fire_game_over()

var balance: BalanceConfig

## Ceiling of her mana pool. Never changes.
var mana_max: float = 100.0
## Share of `mana_total` locked away (0 to 100).
var instability_gauge: float = 0.0
## Today's reserve (0 to `mana_max`).
var mana_total: float = 100.0
## Always `mana_total * (1 - instability_gauge / 100)`.
var mana_current: float = 100.0
## How much spending while unstable raises instability.
var spell_strain_factor: float = 0.35

## Presentation of `mana_current`.
var outfit_integrity_tier: OutfitIntegrityTier = OutfitIntegrityTier.TIER_4_INTACT
## Her scent ring in tiles (0 while `[Hold Close]` is active).
var aura_scent_radius: float = 3.5
## Set after contact with a contaminated crystal.
var status_effect: StatusEffect = StatusEffect.STATUS_NONE

## Mana stored in the crystal (0 to `crystal_max_charge`).
var crystal_charge: float = 0.0
## Contaminated crystals raise instability instead of restoring mana.
var crystal_is_contaminated: bool = false

## Collapse after a Peak (combat ticks): on her knees, `TIER_0_DEPLETED`, unable to move or act.
var recovery_cooldown: int = 0
## Weakened ticks after the collapse: standing, but slow and dealing less damage.
var weakened_ticks: int = 0
## Dash-Strike cooldown (combat ticks).
var heroine_dash_cd: int = 0

var is_holding_close: bool = false
var is_self_suppressing: bool = false
## Telemetry: whether she stands in camera light, and her distance to the crystal carrier.
var is_in_camera_light: bool = false
var grid_distance_to_heroine: float = 1.0
## Peaks triggered so far (lets callers detect a Peak caused by a spend).
var peak_count: int = 0

## Pin state is owned by the combat sim's `PinSystem`; this holds a read-only reference to it.
var _pins: PinSystem = null


func _init(p_balance: BalanceConfig = null) -> void:
	balance = p_balance if p_balance != null else BalanceConfig.new()
	reset()


## Applies a `BalanceConfig` (can be hot-swapped in tests or the Inspector).
func apply_balance_config(cfg: BalanceConfig) -> void:
	if cfg == null:
		return
	balance = cfg
	mana_max = balance.mana_max
	spell_strain_factor = balance.spell_strain_factor
	_recalculate_invariant_and_telemetry()


## Fresh Day 1 body.
func reset() -> void:
	mana_max = balance.mana_max
	spell_strain_factor = balance.spell_strain_factor
	mana_total = mana_max
	instability_gauge = 0.0
	mana_current = mana_max
	status_effect = StatusEffect.STATUS_NONE
	crystal_charge = 0.0
	crystal_is_contaminated = false
	recovery_cooldown = 0
	weakened_ticks = 0
	heroine_dash_cd = 0
	is_holding_close = false
	is_self_suppressing = false
	is_in_camera_light = false
	grid_distance_to_heroine = 1.0
	_recalculate_invariant_and_telemetry()


# ==============================================================================
# Mana, instability and Peak
# ==============================================================================

## `mana_current = mana_total * (1 - instability_gauge / 100)`.
func get_mana_available_ceiling() -> float:
	return mana_total * (1.0 - instability_gauge / 100.0)


## Adds or subtracts instability and syncs `mana_current`.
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


## `spend_mana(M)` with `k = spell_strain_factor`:
## 1. `mana_total = max(0, mana_total - M)`
## 2. `delta_current = M * ((1 - k) * (1 - instability_gauge / 100) + k)`
## 3. `mana_current = max(0, mana_current - delta_current)`
## 4. `instability_gauge = 100 * (1 - mana_current / mana_total)`, or Peak.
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


## Peak: every Peak, open or `[Hold Close]`, starts the same collapse. Instability is held at 100 for
## `peak_recovery_cooldown_ticks`, so `mana_current` is 0 and the tier is `TIER_0_DEPLETED` by the normal formula.
## The reset runs when she stands up (`_stand_up`). Listeners of `peak_triggered` run the discharge.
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
# Pins (the rescue window is instability alone)
# ==============================================================================

## Binds the combat sim's pin state (the only owner of "is she pinned"). Pass null to unbind.
func bind_pin_system(pins: PinSystem) -> void:
	_pins = pins
	_recalculate_invariant_and_telemetry()


func get_pin_system() -> PinSystem:
	return _pins


## True while something holds her. Read from the bound `PinSystem`.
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


## Maps the current grab state to the escalation level presenters must request from `ContentGate`.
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


## Movement energy cost multiplier (1.0 normally, higher while weakened).
func get_heroine_move_cost_multiplier() -> float:
	return balance.weakened_move_cost_multiplier if is_heroine_weakened() else 1.0


## Damage multiplier (1.0 normally, lower while weakened).
func get_heroine_damage_multiplier() -> float:
	return balance.weakened_damage_multiplier if is_heroine_weakened() else 1.0


## Sensory Resonance Call: spends `crystal_call_mana_ratio * mana_total` through `spend_mana`.
func perform_crystal_call() -> void:
	spend_mana(balance.crystal_call_mana_ratio * mana_total)


## Self-unpin: after `self_unpin_delay_ticks` pinned, she breaks free on her own while her outfit is still
## `TIER_3_COMPROMISED` or better and she is not collapsed.
func can_heroine_self_unpin(pin_ticks: int) -> bool:
	if pin_ticks < balance.self_unpin_delay_ticks or recovery_cooldown > 0:
		return false
	return get_effective_mana_ratio() >= balance.tier_3_compromised_min


## Spends `self_unpin_mana_cost` to shove the attacker off. Returns false if the spend itself triggered Peak.
func perform_self_unpin() -> bool:
	var peaks_before: int = peak_count
	spend_mana(balance.self_unpin_mana_cost)
	return peak_count == peaks_before


## One combat tick: dash cooldown, collapse / weakened countdown, then pin, hold or suppress instability.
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


## Her AI never self-suppresses at or above `self_suppress_safe_threshold`.
func can_ai_self_suppress() -> bool:
	return instability_gauge < balance.self_suppress_safe_threshold and recovery_cooldown <= 0


## Molotov impact: her uniform shields her for `molotov_heroine_shield_mana_cost`, or at `TIER_0` it is
## the Combat Game Over.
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


## Crystal contact (`distance <= crystal_contact_max_distance_tiles`).
## A clean charge also ends a collapse at once: the Peak reset applies, she stands up weakened, and then the
## charge flows in (open question 1 in `DESIGN_CHECKLIST.md` keeps this behaviour for now).
func try_absorb_crystal(distance_tiles: float) -> bool:
	if distance_tiles > balance.crystal_contact_max_distance_tiles:
		return false
	if crystal_charge <= 0.0 and not crystal_is_contaminated:
		return false

	if not crystal_is_contaminated:
		if is_heroine_collapsed():
			_stand_up()
		# The charge refills mana_total (up to mana_max) and restores usable mana directly (up to the new
		# mana_total); instability_gauge is then re-derived from the invariant, so it drops.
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
# Calendar hooks (called by `GameState`)
# ==============================================================================

## Daytime passive decay.
func decay_instability(amount: float) -> void:
	instability_gauge = maxf(0.0, instability_gauge - amount)
	_recalculate_invariant_and_telemetry()


## Overnight sleep: `mana_total` back to `mana_max`, instability scaled by `overnight_instability_retention`.
func rest_overnight() -> void:
	mana_total = mana_max
	instability_gauge = clampf(instability_gauge * balance.overnight_instability_retention, 0.0, 100.0)
	recovery_cooldown = 0
	weakened_ticks = 0
	status_effect = StatusEffect.STATUS_NONE
	heroine_dash_cd = 0
	_recalculate_invariant_and_telemetry()


# ==============================================================================
# Telemetry for the diegetic HUD
# ==============================================================================

func get_effective_mana_ratio() -> float:
	if mana_max <= 0.0:
		return 0.0
	return clampf(mana_current / mana_max, 0.0, 1.0)


func get_crystal_brightness() -> float:
	var dist: float = maxf(grid_distance_to_heroine, 1.0)
	return clampf((mana_total / mana_max) * (1.0 / dist), 0.05, 1.0)


## Crystal facet ring count (0 to 4) representing `mana_total`.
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


## Crystal heartbeat in Hz, or 0.0 for the flatline hum while she is pinned.
func get_crystal_flicker_hz() -> float:
	if is_heroine_pinned():
		return 0.0
	return lerpf(
		balance.crystal_flicker_min_hz,
		balance.crystal_flicker_max_hz,
		clampf(instability_gauge / 100.0, 0.0, 1.0)
	)


func get_crystal_tint() -> Color:
	return balance.crystal_contaminated_tint if crystal_is_contaminated else balance.crystal_clean_tint


## Shader parameters for `portrait_status.gdshader`.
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
# Setters (each re-derives the invariant and telemetry)
# ==============================================================================

## Re-derives `mana_current`, aura radius and outfit tier from the stored state and emits telemetry.
func refresh_telemetry() -> void:
	_recalculate_invariant_and_telemetry()


func set_holding_close(enabled: bool) -> void:
	is_holding_close = enabled
	_recalculate_invariant_and_telemetry()


## Position telemetry: crystal distance and whether she stands in camera light.
func set_heroine_position_telemetry(distance_tiles: float, in_camera_light: bool) -> void:
	grid_distance_to_heroine = distance_tiles
	is_in_camera_light = in_camera_light
	_recalculate_invariant_and_telemetry()


func set_in_camera_light(in_camera_light: bool) -> void:
	is_in_camera_light = in_camera_light
	_recalculate_invariant_and_telemetry()


## Starts the Dash-Strike cooldown.
func start_dash_cooldown() -> void:
	heroine_dash_cd = balance.heroine_dash_cooldown_ticks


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

	# Scent radius (standing, crouching and camera-lit use the same radius).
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
# Saves (`mana_max`, `spell_strain_factor` and `mana_current` are not saved: the first two come from
# `BalanceConfig`, the last is derived)
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	return {
		"instability_gauge": instability_gauge,
		"mana_total": mana_total,
		"status_effect": int(status_effect),
		"crystal_charge": crystal_charge,
		"crystal_is_contaminated": crystal_is_contaminated,
		"recovery_cooldown": recovery_cooldown,
		"weakened_ticks": weakened_ticks,
		"heroine_dash_cd": heroine_dash_cd,
	}


func from_save_dictionary(data: Dictionary) -> void:
	mana_max = balance.mana_max
	spell_strain_factor = balance.spell_strain_factor
	instability_gauge = float(data.get("instability_gauge", 0.0))
	mana_total = float(data.get("mana_total", mana_max))
	status_effect = int(data.get("status_effect", 0)) as StatusEffect
	crystal_charge = float(data.get("crystal_charge", 0.0))
	crystal_is_contaminated = bool(data.get("crystal_is_contaminated", false))
	recovery_cooldown = int(data.get("recovery_cooldown", 0))
	weakened_ticks = int(data.get("weakened_ticks", 0))
	heroine_dash_cd = int(data.get("heroine_dash_cd", 0))
	_recalculate_invariant_and_telemetry()
