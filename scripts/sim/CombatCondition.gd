class_name CombatCondition
extends RefCounted
## What lasts of the heroine for one fight, on top of her `HeroineBody`: her collapse after a Peak, standing up, the
## weakened ticks, `[Hold Close]` and the Dash cooldown. The combat creates one per encounter; it hears her body
## Peak (`HeroineBody.peaked`), writes what happens into the combat's log, and is told the pin state each tick.
## The rules are in `docs/design/mana.md` (Peak) and `combat.md` (grab tier 0).

var body: HeroineBody
var balance: BalanceConfig
var _log: CombatLog

## Ticks left of the collapse after a Peak: on her knees, instability held at 100.
var collapse_ticks: int = 0
## Down since a Peak: through the collapse, and after it while an enemy holds her at grab tier 0.
var is_down: bool = false
## Weakened ticks after she stands up: slow and dealing less damage.
var weakened_ticks: int = 0
## Dash-Strike cooldown (ticks).
var dash_cooldown: int = 0
var is_holding_close: bool = false


## She is in one combat at a time: a new condition takes her body over from the last one. A body that is still
## peaked (a combat that ended in her collapse) starts this one collapsed.
func _init(p_body: HeroineBody, p_balance: BalanceConfig, p_log: CombatLog) -> void:
	body = p_body
	balance = p_balance
	_log = p_log
	for connection: Dictionary in body.peaked.get_connections():
		body.peaked.disconnect(connection["callable"])
	body.peaked.connect(_on_peaked)
	if body.is_peaked:
		collapse_ticks = balance.collapse.peak_recovery_cooldown_ticks
		is_down = true


func is_collapsed() -> bool:
	return collapse_ticks > 0


func is_weakened() -> bool:
	return not is_down and weakened_ticks > 0


## Movement energy cost multiplier (1.0 normally, higher while weakened).
func move_cost_multiplier() -> float:
	return balance.collapse.weakened_move_cost_multiplier if is_weakened() else 1.0


## Damage multiplier (1.0 normally, lower while weakened).
func damage_multiplier() -> float:
	return balance.collapse.weakened_damage_multiplier if is_weakened() else 1.0


## Her scent ring in tiles: her body's, or 0 while `[Hold Close]` hides it.
func scent_radius() -> float:
	return 0.0 if is_holding_close else body.aura_scent_radius


# ==============================================================================
# The tick
# ==============================================================================

## One combat tick, before the holds add their instability (`PinSystem.tick`). `is_held` and `is_held_down` (an
## enemy holds her at grab tier 0) are the pin state now. The Dash cooldown counts down; the collapse counts down
## and, as it ends, the Peak reset applies; she stands up once it is over and nothing holds her down; the weakened
## ticks count down once she is up; and `[Hold Close]` adds its instability while nothing holds her.
func tick(is_held: bool, is_held_down: bool) -> void:
	if dash_cooldown > 0:
		dash_cooldown -= 1
	if is_collapsed():
		collapse_ticks -= 1
		if not is_collapsed():
			body.reset_after_peak()
			_log.add(CombatEvents.CollapseEnded.new())
	if is_down:
		stand_up_if_free(is_held_down)
	elif weakened_ticks > 0:
		weakened_ticks -= 1
	if is_holding_close and not is_held:
		body.add_instability(balance.collapse.hold_close_instability_per_tick, true)


## She stands up, weakened, once her collapse is over and no enemy holds her at grab tier 0: on a tick, or at
## once when what held her down lets go (`CombatSim.on_heroine_freed`).
func stand_up_if_free(is_held_down: bool) -> void:
	if not is_down or is_collapsed() or is_held_down:
		return
	is_down = false
	weakened_ticks = balance.collapse.peak_weakened_ticks
	_log.add(CombatEvents.StoodUp.new())


## A clean crystal's charge reached her (`CombatSim.transfer_crystal`): the collapse ends at once, without the Peak
## reset, and she stands up with no weakened ticks. Her body has taken the charge.
func end_collapse_with_crystal() -> void:
	weakened_ticks = 0
	if not is_down:
		return
	collapse_ticks = 0
	is_down = false
	_log.add(CombatEvents.StoodUp.new())


# ==============================================================================
# What happens to her
# ==============================================================================

## Every Peak starts the same collapse, for `peak_recovery_cooldown_ticks`. It ends `[Hold Close]` and the weakened
## ticks, and is logged with its bloom, which the combat acts on at once (`CombatSim._on_event_logged`).
func _on_peaked(is_muffled_hold: bool) -> void:
	weakened_ticks = 0
	set_holding_close(false)
	collapse_ticks = balance.collapse.peak_recovery_cooldown_ticks
	is_down = true
	var bloom_radius: float = balance.collapse.peak_bloom_radius_muffled_tiles if is_muffled_hold else balance.collapse.peak_bloom_radius_open_tiles
	_log.add(CombatEvents.Peak.new(is_muffled_hold, bloom_radius))


## Fire touching her: her uniform absorbs it for `spend_mana(mana_cost)`, or at `TIER_0_DEPLETED` it is the
## Combat Game Over. Used for the impact and for every tick she stands on a burning tile. Returns false on Game Over.
func burn(mana_cost: float) -> bool:
	if body.outfit_integrity_tier == HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED:
		_log.add(CombatEvents.GameOver.new())
		return false
	body.spend_mana(mana_cost)
	return true


## The one write of `is_holding_close`: a change is logged.
func set_holding_close(enabled: bool) -> void:
	if enabled == is_holding_close:
		return
	is_holding_close = enabled
	_log.add(CombatEvents.HoldCloseChanged.new(enabled))


## Starts the Dash-Strike cooldown.
func start_dash_cooldown() -> void:
	dash_cooldown = balance.heroine.heroine_dash_cooldown_ticks
