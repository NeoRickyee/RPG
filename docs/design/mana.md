# Mana, Instability and Peak

Implemented in `scripts/sim/units/HeroineBody.gd` (what lasts from day to day) and `scripts/sim/units/CombatCondition.gd` (what lasts one fight). Defaults live in `scripts/balance/ManaBalance.gd` and `CollapseBalance.gd`.

## The three numbers

- `mana_max` (100): the ceiling. Nothing in combat changes it.
- `mana_total`: today's reserve. Sleep and the crystal restore it.
- `instability_gauge` (0–100): the share of `mana_total` that is locked away.

Usable mana follows from these three. There is no slack between them:

```
mana_current = mana_total * (1 - instability_gauge / 100)
```

Gaining instability therefore always costs usable mana, and the portrait always shows the true state.

## Changing them

**`add_instability(delta)`** clamps the gauge to 0–100 and recomputes `mana_current`.

**`spend_mana(M)`** with `k = spell_strain_factor` (0.35):

1. `mana_total -= M`
2. `mana_current -= M * ((1 - k) * (1 - instability_gauge / 100) + k)`
3. `instability_gauge = 100 * (1 - mana_current / mana_total)`

Spending while unstable costs proportionally more usable mana, so spending pushes instability up. Enemy hits, Dashes, self-unpins, the Molotov shield and crystal calls all go through `spend_mana`. Her own attacks do too, but `heroine_attack_mana_cost` is 0 by default.

When `mana_current` reaches 0 or `instability_gauge` reaches 100, she Peaks.

**Spending to zero.** An action that costs mana can run whenever `mana_current` is above 0, whatever it costs. The full cost comes off `mana_total`, `mana_current` stops at 0, and she Peaks at once. Anything else her AI planned for that tick is dropped and costs nothing. Her AI may still choose such a spend: a Dash out of a fight she cannot win, or one the player orders with `[F]` (the mark warns him, see [heroine.md](heroine.md)).

## Outfit tiers

The tier follows `effective_mana_ratio = mana_current / mana_max`:

| Tier | Ratio |
|---|---|
| `TIER_4_INTACT` | 0.75–1.00 |
| `TIER_3_COMPROMISED` | 0.50–0.74 |
| `TIER_2_EXPOSED` | 0.25–0.49 |
| `TIER_1_CRITICAL` | 0.01–0.24 |
| `TIER_0_DEPLETED` | 0 |

Tiers carry no stat bonuses or penalties. Whatever a tier means in combat already comes from the mana behind it. The pin rules read the tier directly (see [combat.md](combat.md)), and the portrait art for each tier is in [ui.md](ui.md).

## Peak

A Peak can come from a pin, from a long fight, from spending mana to zero, or from `[Hold Close]`. Every Peak runs the same sequence:

1. **Discharge.** Every enemy holding her is knocked out, except a boss: it takes `peak_discharge_damage` and, if it survives, keeps holding her through the collapse. A room trap holding her keeps holding her too. The discharge causes no knockback and affects no other enemy. A Peak while she is not pinned hits no one.
2. **Bloom.** An open Peak blooms 3.5 tiles. A muffled `[Hold Close]` Peak blooms 2.5 tiles. The bloom is both a burst of her scent and a noise of that radius, and lasts one tick: unalerted enemies inside it pick up her scent, and enemies that hear it come to investigate (see [stealth.md](stealth.md)).
3. **Collapse.** This is `collapse_ticks`, lasting `peak_recovery_cooldown_ticks` for every Peak, including `[Hold Close]`. Instability is held at 100, so `mana_current` is 0 and she is `TIER_0_DEPLETED` by the normal formula. She cannot move or act.
4. **Reset when the collapse ends.** `mana_total = clamp(mana_total * (1 - x) + y * mana_max, 0, mana_max)` with `x = 0.25` and `y = 0.15`. Instability resets to 40, so `mana_current = 0.6 * mana_total`. Repeated Peaks pull `mana_total` toward `(y / x) * mana_max`. She stands up, unless an enemy holds her at grab tier 0 (see [combat.md](combat.md)).
5. **Weakened** for `peak_weakened_ticks` once she is up. Movement cost is multiplied by `weakened_move_cost_multiplier` and damage by `weakened_damage_multiplier`.

If a combat ends during her collapse, she is still held at 100 when the next one starts, and it starts with a full collapse. Sleep clears it.

A Peak costs no extra calendar time. Time passes only as ticks pass.

A `[Hold Close]` Peak differs only in presentation: its collapse has its own pixel animation and portrait. The cause is passed with the Peak (`CombatEvents.Peak.is_muffled_hold`), so presenters and events can tell the two apart.

## Daily persistence

During the day (09:00–17:00), instability decays by only 0.5 per 30-minute tick, so a hard morning still weighs on the evening. Sleep restores `mana_total` to `mana_max` and keeps 15% of the day's instability.

## Resonance Crystal

- `crystal_charge` (0–150) is the crystal's stored mana. It is fully insulated while the protagonist carries it.
- **Transfer.** He hands it over when she is on one of the 8 tiles around him, or throws it within the crystal's `throw_range_tiles` with a clear line of sight. He cannot use it while he is held or down. Contact transfers the whole charge:
  - **Clean crystal.** `mana_total = min(mana_total + charge, mana_max)` and `mana_current = min(mana_current + charge, mana_total)`. Instability is re-derived from the invariant, so it drops. Three things also happen on the same tick:
    - A collapse ends at once, and the weakened ticks are cleared. The Peak reset does not apply; the charge takes its place.
    - If she is pinned, she breaks free, whatever her tier and however long she has been held. This is not her self-unpin: it costs her no mana, and it deals the crystal's `unpin_damage` to every enemy holding her, far more than `self_unpin_damage`. A room trap's hold ends too.
    - Once free, her AI may Dash away on that tick (see [heroine.md](heroine.md)).
  - **Contaminated crystal.** It transfers its charge the same way, collapse and pin included, but its burst deals `contaminated_unpin_damage`, more than a boss takes from her Peak. Then it adds +50 instability and applies `STATUS_AGITATED`. If that Peaks her, she Peaks after she is free, so the Peak hits nobody and she collapses where she stands.
  - Either way, the charge resets to 0.
- **Sensory call.** A call costs `spend_mana(crystal_call_mana_ratio * mana_total)` and makes no noise. See [ui.md](ui.md).
- **Recharging** happens at the apartment and in safe-zone events (see [campaign.md](campaign.md)).
