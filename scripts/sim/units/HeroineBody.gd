class_name HeroineBody
extends RefCounted
## What lasts of the heroine from day to day: mana and instability, her outfit tier and her Peak. `GameState` keeps
## one and saves it; SLG events change it with no combat around. A combat drives it through its `CombatCondition`,
## which also holds what lasts one fight (the collapse, the weakened ticks, `[Hold Close]`, the Dash cooldown).
## How it looks on screen is `HeroinePresenter`'s business. The rules are in `docs/design/mana.md`.

enum OutfitIntegrityTier {
	TIER_0_DEPLETED = 0,
	TIER_1_CRITICAL = 1,
	TIER_2_EXPOSED = 2,
	TIER_3_COMPROMISED = 3,
	TIER_4_INTACT = 4,
}

## She Peaked. `is_muffled_hold` is a `[Hold Close]` Peak. A combat she is in starts her collapse
## (`CombatCondition`).
signal peaked(is_muffled_hold: bool)

## Where every number comes from. Swapping it (tests, the Inspector) takes effect at once.
var balance: BalanceConfig:
	set(value):
		balance = value if value != null else BalanceConfig.new()
		_derive_state()

## Ceiling of her mana pool (`BalanceConfig.mana_max`).
var mana_max: float:
	get:
		return balance.mana.mana_max
## Share of `mana_total` locked away (0 to 100).
var instability_gauge: float = 0.0
## Today's reserve (0 to `mana_max`).
var mana_total: float = 100.0
## Always `mana_total * (1 - instability_gauge / 100)`.
var mana_current: float = 100.0
## From her last Peak until its reset (`reset_after_peak`) or a clean crystal: instability is held at 100, so
## `mana_current` is 0 and nothing but a spend of `mana_total` changes her.
var is_peaked: bool = false

## `mana_current` as a share of `mana_max`, in five steps.
var outfit_integrity_tier: OutfitIntegrityTier = OutfitIntegrityTier.TIER_4_INTACT
## Her scent ring in tiles, from her instability. `[Hold Close]` hides it (`CombatCondition.scent_radius`).
var aura_scent_radius: float = 3.5


func _init(p_balance: BalanceConfig = null) -> void:
	balance = p_balance
	reset()


## Fresh Day 1 body.
func reset() -> void:
	mana_total = mana_max
	instability_gauge = 0.0
	mana_current = mana_max
	is_peaked = false
	_derive_state()


# ==============================================================================
# Mana, instability and Peak
# ==============================================================================

## `mana_current = mana_total * (1 - instability_gauge / 100)`.
func get_mana_available_ceiling() -> float:
	return mana_total * (1.0 - instability_gauge / 100.0)


## Adds or subtracts instability and syncs `mana_current`. Peaks when `instability_gauge` reaches 100 or
## `mana_current` reaches 0, and returns true then. While she is peaked nothing changes.
func add_instability(delta: float, is_muffled_hold: bool = false) -> bool:
	if is_peaked:
		return false
	instability_gauge = clampf(instability_gauge + delta, 0.0, 100.0)
	mana_current = get_mana_available_ceiling()
	if instability_gauge >= 100.0 or mana_current <= 0.0:
		trigger_peak(is_muffled_hold)
		return true
	_derive_state()
	return false


## `spend_mana(M)` with `k = spell_strain_factor`:
## 1. `mana_total = max(0, mana_total - M)`
## 2. `delta_current = M * ((1 - k) * (1 - instability_gauge / 100) + k)`
## 3. `mana_current = max(0, mana_current - delta_current)`
## 4. `instability_gauge = 100 * (1 - mana_current / mana_total)`, or Peak.
## While she is peaked only `mana_total` drops. Returns true when this spend Peaked her.
func spend_mana(amount: float) -> bool:
	if amount <= 0.0:
		return false
	if is_peaked:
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
	if amount <= 0.0 or is_peaked:
		return false
	var after: Vector2 = mana_after_spend(mana_total, mana_current, instability_gauge, amount)
	return after.x <= 0.0 or after.y <= 0.0


## `mana_total` and `mana_current` (as x and y) after spending `amount` at that `instability`, by the formula above,
## for a body that is not peaked. Changes nothing: the fight forecast rolls her mana forward with it.
func mana_after_spend(total: float, current: float, instability: float, amount: float) -> Vector2:
	var k: float = balance.mana.spell_strain_factor
	var instab_ratio: float = instability / 100.0
	var delta_current: float = amount * ((1.0 - k) * (1.0 - instab_ratio) + k)
	return Vector2(maxf(0.0, total - amount), maxf(0.0, current - delta_current))


## Peak: open or `[Hold Close]`, it is the same. Instability is held at 100 until the reset, so `mana_current` is 0
## and the tier is `TIER_0_DEPLETED` by the normal formula. Whoever listens to `peaked` acts on it (a combat
## collapses her, discharges and blooms).
func trigger_peak(is_muffled_hold: bool = false) -> void:
	is_peaked = true
	instability_gauge = 100.0
	mana_current = 0.0
	_derive_state()
	peaked.emit(is_muffled_hold)


## The Peak reset, when her collapse ends: `mana_total = clamp(total * (1 - x) + y * mana_max)` and instability to
## `peak_instability_reset`.
func reset_after_peak() -> void:
	is_peaked = false
	var x: float = balance.mana.peak_total_mana_loss_ratio
	var y: float = balance.mana.peak_max_mana_gain_ratio
	mana_total = clampf(mana_total * (1.0 - x) + (y * mana_max), 0.0, mana_max)
	instability_gauge = balance.mana.peak_instability_reset
	_derive_state()


## A clean crystal's charge (mana.md): it refills `mana_total` (up to `mana_max`) and restores usable mana directly
## (up to the new `mana_total`); instability is then re-derived from the invariant, so it drops. It takes the place
## of the Peak reset.
func take_charge(charge: float) -> void:
	is_peaked = false
	mana_total = clampf(mana_total + charge, 0.0, mana_max)
	mana_current = minf(mana_current + charge, mana_total)
	if mana_total > 0.0:
		instability_gauge = clampf(100.0 * (1.0 - (mana_current / mana_total)), 0.0, 100.0)
	_derive_state()


# ==============================================================================
# Calendar hooks (called by `GameState`)
# ==============================================================================

## Daytime passive decay.
func decay_instability(amount: float) -> void:
	if is_peaked:
		return
	instability_gauge = maxf(0.0, instability_gauge - amount)
	_derive_state()


## Overnight sleep: `mana_total` back to `mana_max`, instability scaled by `overnight_instability_retention`.
func rest_overnight() -> void:
	is_peaked = false
	mana_total = mana_max
	instability_gauge = clampf(instability_gauge * balance.mana.overnight_instability_retention, 0.0, 100.0)
	_derive_state()


# ==============================================================================
# Derived state
# ==============================================================================

## `mana_current` as a share of `mana_max` (0..1): what the outfit tier is read from.
func get_effective_mana_ratio() -> float:
	if mana_max <= 0.0:
		return 0.0
	return clampf(mana_current / mana_max, 0.0, 1.0)


## Everything that follows from `mana_total` and `instability_gauge`: `mana_current`, her scent radius and her
## outfit tier. Called after each change to those.
func _derive_state() -> void:
	instability_gauge = clampf(instability_gauge, 0.0, 100.0)
	mana_total = clampf(mana_total, 0.0, mana_max)
	mana_current = get_mana_available_ceiling()
	aura_scent_radius = maxf(0.0, lerpf(balance.mana.aura_scent_radius_min, balance.mana.aura_scent_radius_max, instability_gauge / 100.0))

	var ratio: float = get_effective_mana_ratio()
	if ratio < balance.mana.tier_1_critical_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_0_DEPLETED
	elif ratio >= balance.mana.tier_4_intact_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_4_INTACT
	elif ratio >= balance.mana.tier_3_compromised_min:
		outfit_integrity_tier = OutfitIntegrityTier.TIER_3_COMPROMISED
	elif ratio >= balance.mana.tier_2_exposed_min:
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
		"is_peaked": is_peaked,
	}


func from_save_dictionary(data: Dictionary) -> void:
	instability_gauge = float(data.get("instability_gauge", 0.0))
	mana_total = float(data.get("mana_total", mana_max))
	is_peaked = bool(data.get("is_peaked", false))
	_derive_state()
