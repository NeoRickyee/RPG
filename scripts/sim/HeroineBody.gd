class_name HeroineBody
extends RefCounted
## The heroine's body: mana and instability, outfit tier, Peak and collapse, dash cooldown and her aura.
## Headless, like the rest of `scripts/sim/`. `GameState` keeps one across days and saves it; `CombatSim` is
## handed it and drives it tick by tick. How it looks on screen is `HeroinePresenter`'s business.
## The rules are in `docs/design/mana.md`.

enum OutfitIntegrityTier {
	TIER_0_DEPLETED = 0,
	TIER_1_CRITICAL = 1,
	TIER_2_EXPOSED = 2,
	TIER_3_COMPROMISED = 3,
	TIER_4_INTACT = 4,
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

## Where every number comes from. Swapping it (tests, the Inspector) takes effect at once.
var balance: BalanceConfig:
	set(value):
		balance = value if value != null else BalanceConfig.new()
		_derive_state()

## Ceiling of her mana pool (`BalanceConfig.mana_max`).
var mana_max: float:
	get:
		return balance.mana_max
## Share of `mana_total` locked away (0 to 100).
var instability_gauge: float = 0.0
## Today's reserve (0 to `mana_max`).
var mana_total: float = 100.0
## Always `mana_total * (1 - instability_gauge / 100)`.
var mana_current: float = 100.0

## `mana_current` as a share of `mana_max`, in five steps.
var outfit_integrity_tier: OutfitIntegrityTier = OutfitIntegrityTier.TIER_4_INTACT
## Her scent ring in tiles (0 while `[Hold Close]` is active).
var aura_scent_radius: float = 3.5

## Collapse after a Peak (combat ticks): on her knees, `TIER_0_DEPLETED`, unable to move or act.
var recovery_cooldown: int = 0
## Weakened ticks after the collapse: standing, but slow and dealing less damage.
var weakened_ticks: int = 0
## Dash-Strike cooldown (combat ticks).
var heroine_dash_cd: int = 0

var is_holding_close: bool = false
## Peaks triggered so far (lets callers detect a Peak caused by a spend).
var peak_count: int = 0

## The combat she is in (`bind_combat`): its pin state, which she only reads, and its log, where she reports a
## Peak, standing up and the Game Over. Both are held weakly, so when the combat is dropped she is in none.
var _pins_ref: WeakRef = null
var _log_ref: WeakRef = null


func _init(p_balance: BalanceConfig = null) -> void:
	balance = p_balance
	reset()


## Fresh Day 1 body.
func reset() -> void:
	mana_total = mana_max
	instability_gauge = 0.0
	mana_current = mana_max
	recovery_cooldown = 0
	weakened_ticks = 0
	heroine_dash_cd = 0
	_set_hold_close_flag(false)
	_derive_state()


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
		_derive_state()


## `spend_mana(M)` with `k = spell_strain_factor`:
## 1. `mana_total = max(0, mana_total - M)`
## 2. `delta_current = M * ((1 - k) * (1 - instability_gauge / 100) + k)`
## 3. `mana_current = max(0, mana_current - delta_current)`
## 4. `instability_gauge = 100 * (1 - mana_current / mana_total)`, or Peak.
## During a collapse only `mana_total` drops; instability stays held at 100. Returns true when this spend Peaked her.
func spend_mana(amount: float) -> bool:
	if amount <= 0.0:
		return false
	if is_heroine_collapsed():
		mana_total = maxf(0.0, mana_total - amount)
		_derive_state()
		return false
	var after: Vector2 = mana_after_spend(mana_total, mana_current, instability_gauge, amount)
	mana_total = after.x
	mana_current = after.y
	if mana_total <= 0.0 or mana_current <= 0.0:
		trigger_peak(false)
		return true
	instability_gauge = clampf(100.0 * (1.0 - (mana_current / mana_total)), 0.0, 100.0)
	_derive_state()
	return false


## Spending `amount` now would Peak her (the `[F]` mark's warning, heroine.md).
func would_peak(amount: float) -> bool:
	if amount <= 0.0 or is_heroine_collapsed():
		return false
	var after: Vector2 = mana_after_spend(mana_total, mana_current, instability_gauge, amount)
	return after.x <= 0.0 or after.y <= 0.0


## `mana_total` and `mana_current` (as x and y) after spending `amount` at that `instability`, by the formula above,
## for a body that is standing. Changes nothing: the fight forecast rolls her mana forward with it.
func mana_after_spend(total: float, current: float, instability: float, amount: float) -> Vector2:
	var k: float = balance.spell_strain_factor
	var instab_ratio: float = instability / 100.0
	var delta_current: float = amount * ((1.0 - k) * (1.0 - instab_ratio) + k)
	return Vector2(maxf(0.0, total - amount), maxf(0.0, current - delta_current))


## Peak: every Peak, open or `[Hold Close]`, starts the same collapse. Instability is held at 100 for
## `peak_recovery_cooldown_ticks`, so `mana_current` is 0 and the tier is `TIER_0_DEPLETED` by the normal formula.
## The reset runs when she stands up (`_stand_up`). The combat reads `CombatEvents.Peak` and runs the discharge.
func trigger_peak(is_muffled_hold: bool = false) -> void:
	peak_count += 1
	weakened_ticks = 0
	_set_hold_close_flag(false)
	instability_gauge = 100.0
	mana_current = 0.0
	recovery_cooldown = balance.peak_recovery_cooldown_ticks
	var bloom_radius: float = (
		balance.peak_bloom_radius_muffled_tiles
		if is_muffled_hold
		else balance.peak_bloom_radius_open_tiles
	)
	_derive_state()
	_report(CombatEvents.Peak.new(is_muffled_hold, bloom_radius))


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
	_derive_state()
	_report(CombatEvents.StoodUp.new())


# ==============================================================================
# Pins (the rescue window is instability alone)
# ==============================================================================

## Puts her in a combat: `pins` is its pin state (the only owner of "is she pinned") and `log` is where she
## reports what her body does. A new combat replaces the old one.
func bind_combat(pins: PinSystem, log: CombatLog) -> void:
	_pins_ref = weakref(pins) if pins != null else null
	_log_ref = weakref(log) if log != null else null


## True while something holds her. Read from the combat's `PinSystem`.
func is_heroine_pinned() -> bool:
	var pins := _pins_ref.get_ref() as PinSystem if _pins_ref != null else null
	return pins != null and pins.is_held(pins.sim.heroine)


## The instability per tick the holds on her add (`PinSystem.instability_per_tick`), 0 while nothing holds her.
func _hold_instability_per_tick() -> float:
	var pins := _pins_ref.get_ref() as PinSystem if _pins_ref != null else null
	return pins.instability_per_tick(pins.sim.heroine) if pins != null else 0.0


func _report(event: CombatEvent) -> void:
	var log := _log_ref.get_ref() as CombatLog if _log_ref != null else null
	if log != null:
		log.add(event)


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


## Ticks left before the holds on her reach Peak at their current instability rate (the rescue window).
## -1 while collapsed (instability is held) or when the holds add no instability.
func get_pin_ticks_to_peak() -> int:
	var rate: float = _hold_instability_per_tick()
	if rate <= 0.0 or is_heroine_collapsed():
		return -1
	return int(ceilf((100.0 - instability_gauge) / rate))


func is_heroine_collapsed() -> bool:
	return recovery_cooldown > 0


func is_heroine_weakened() -> bool:
	return not is_heroine_collapsed() and weakened_ticks > 0


## Movement energy cost multiplier (1.0 normally, higher while weakened).
func get_heroine_move_cost_multiplier() -> float:
	return balance.weakened_move_cost_multiplier if is_heroine_weakened() else 1.0


## Damage multiplier (1.0 normally, lower while weakened).
func get_heroine_damage_multiplier() -> float:
	return balance.weakened_damage_multiplier if is_heroine_weakened() else 1.0


## Self-unpin: after `self_unpin_delay_ticks` pinned, she breaks free on her own while her outfit is still
## `TIER_3_COMPROMISED` or better and she is not collapsed.
func can_heroine_self_unpin(pin_ticks: int) -> bool:
	if pin_ticks < balance.self_unpin_delay_ticks or is_heroine_collapsed():
		return false
	return get_effective_mana_ratio() >= balance.tier_3_compromised_min


## Spends `self_unpin_mana_cost` to shove the attacker off. Returns false if the spend itself triggered Peak.
func perform_self_unpin() -> bool:
	var peaks_before: int = peak_count
	spend_mana(balance.self_unpin_mana_cost)
	return peak_count == peaks_before


## One combat tick: dash cooldown, collapse / weakened countdown, then `[Hold Close]` instability. On the tick she
## stands up the Peak reset applies first; the instability of a hold that lasted through the collapse is added right
## after this, by `PinSystem.tick`, under the normal rules.
func process_combat_tick() -> void:
	if heroine_dash_cd > 0:
		heroine_dash_cd -= 1

	if is_heroine_collapsed():
		recovery_cooldown -= 1
		if is_heroine_collapsed():
			return # Still down: instability is held at 100
		_stand_up()
	elif weakened_ticks > 0:
		weakened_ticks -= 1

	if is_holding_close and not is_heroine_pinned():
		add_instability(balance.hold_close_instability_per_tick, true)


## Molotov impact: her uniform shields her for `molotov_heroine_shield_mana_cost`, or at `TIER_0` it is
## the Combat Game Over.
func apply_molotov_to_heroine() -> bool:
	return apply_fire_to_heroine(balance.molotov_heroine_shield_mana_cost)


## Fire touching her: her uniform absorbs it for `spend_mana(mana_cost)`, or at `TIER_0_DEPLETED` it is the
## Combat Game Over. Used for the impact and for every tick she stands on a burning tile. Returns false on Game Over.
func apply_fire_to_heroine(mana_cost: float) -> bool:
	if outfit_integrity_tier == OutfitIntegrityTier.TIER_0_DEPLETED:
		_report(CombatEvents.GameOver.new())
		return false
	spend_mana(mana_cost)
	return true


## A crystal's charge reaches her (`CrystalItem`).
## A clean charge also ends a collapse at once: the Peak reset applies, she stands up weakened, and then the
## charge flows in (the crystal item in the code to-do of `DESIGN_CHECKLIST.md` replaces this). A contaminated one
## adds `crystal_contamination_instability_spike` instead.
func absorb_crystal(charge: float, is_contaminated: bool) -> void:
	if not is_contaminated:
		if is_heroine_collapsed():
			_stand_up()
		# The charge refills mana_total (up to mana_max) and restores usable mana directly (up to the new
		# mana_total); instability_gauge is then re-derived from the invariant, so it drops.
		mana_total = clampf(mana_total + charge, 0.0, mana_max)
		mana_current = minf(mana_current + charge, mana_total)
		if mana_total > 0.0:
			instability_gauge = clampf(100.0 * (1.0 - (mana_current / mana_total)), 0.0, 100.0)
	else:
		add_instability(balance.crystal_contamination_instability_spike, false)
	_derive_state()


# ==============================================================================
# Calendar hooks (called by `GameState`)
# ==============================================================================

## Daytime passive decay.
func decay_instability(amount: float) -> void:
	instability_gauge = maxf(0.0, instability_gauge - amount)
	_derive_state()


## Overnight sleep: `mana_total` back to `mana_max`, instability scaled by `overnight_instability_retention`.
func rest_overnight() -> void:
	mana_total = mana_max
	instability_gauge = clampf(instability_gauge * balance.overnight_instability_retention, 0.0, 100.0)
	recovery_cooldown = 0
	weakened_ticks = 0
	heroine_dash_cd = 0
	_derive_state()


# ==============================================================================
# Derived state
# ==============================================================================

## `mana_current` as a share of `mana_max` (0..1): what the outfit tier is read from.
func get_effective_mana_ratio() -> float:
	if mana_max <= 0.0:
		return 0.0
	return clampf(mana_current / mana_max, 0.0, 1.0)


func set_holding_close(enabled: bool) -> void:
	_set_hold_close_flag(enabled)
	_derive_state()


## The one write of `is_holding_close`: a change is reported into the combat's log.
func _set_hold_close_flag(enabled: bool) -> void:
	if enabled == is_holding_close:
		return
	is_holding_close = enabled
	_report(CombatEvents.HoldCloseChanged.new(enabled))


## Starts the Dash-Strike cooldown.
func start_dash_cooldown() -> void:
	heroine_dash_cd = balance.heroine_dash_cooldown_ticks


## Everything that follows from `mana_total`, `instability_gauge` and what she is doing: `mana_current`, her
## scent radius and her outfit tier. Called after each change to those.
func _derive_state() -> void:
	instability_gauge = clampf(instability_gauge, 0.0, 100.0)
	mana_total = clampf(mana_total, 0.0, mana_max)
	mana_current = get_mana_available_ceiling()

	if is_holding_close:
		aura_scent_radius = 0.0
	else:
		aura_scent_radius = maxf(0.0, lerpf(balance.aura_scent_radius_min, balance.aura_scent_radius_max, instability_gauge / 100.0))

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


# ==============================================================================
# Saves (`mana_current` is not saved: it is derived)
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	return {
		"instability_gauge": instability_gauge,
		"mana_total": mana_total,
		"recovery_cooldown": recovery_cooldown,
		"weakened_ticks": weakened_ticks,
		"heroine_dash_cd": heroine_dash_cd,
	}


func from_save_dictionary(data: Dictionary) -> void:
	instability_gauge = float(data.get("instability_gauge", 0.0))
	mana_total = float(data.get("mana_total", mana_max))
	recovery_cooldown = int(data.get("recovery_cooldown", 0))
	weakened_ticks = int(data.get("weakened_ticks", 0))
	heroine_dash_cd = int(data.get("heroine_dash_cd", 0))
	_derive_state()
