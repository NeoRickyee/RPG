# Combat and Pins

All numbers are `BalanceConfig` placeholders. Outcomes come from HP, mana, facing and line of sight, not from special-case rules.

## Damage

- Every enemy type has `enemy_hp`.
- She makes one attack per tick. It turns her to face its target and may follow her move on the same tick (see Time in [stealth.md](stealth.md)). Its damage depends only on whether the target is aware of her, not on how she got next to it (a walk, a Dash or an ambush).
- Each heroine attack deals `heroine_attack_damage`, multiplied by `alerted_damage_multiplier` (below 1) against a target that is aware of her and by `weakened_damage_multiplier` while she is weakened.
- Any attack on a target that is unaware of her deals `assassination_damage` instead. That covers the attack half of a Dash-Strike and her ambushes from cover. Strong enemy types have more HP than that and survive.
- **Aware of her** means the enemy is on `!` because of her. One on `?` for her has not placed her yet and still takes her surprise damage. An enemy that is patrolling, drifting, or chasing him is unaware of her until it sees her, so he can lead a chaser past her and she can surprise it.
- Breaking free from a pin deals `self_unpin_damage` to every enemy holding her.
- A fight lasts as long as it takes to bring `enemy_hp` to 0. There is one kind of fight. An easy fight is one she opens with a surprise strike; an enemy that survives it is aware of her and fights on as a Hard Fight.
- A fight is one exchange per tick: she strikes first, then each enemy fighting her lands a hit.

## Fights cost her mana

Each enemy hit that lands on her calls `spend_mana(enemy_attack_mana_cost)`, set per enemy type and reduced for a hit from her front (see below). Her own attacks call `spend_mana(heroine_attack_mana_cost)`, which is 0 by default. Spending raises instability, so a long fight drives her to a Peak in any stance, including `PASSIVE_FOLLOW`.

Tuning target: against two enemies at once she wins at a clear mana cost. Against three she does poorly and needs his help. Against four she cannot win. Dense rooms are where the danger comes from.

## Fight or pin: her facing decides

Contact is checked once, at the end of the tick, after the enemies look (see the tick order in [stealth.md](stealth.md)). An enemy on `!` that stands on one of the 4 tiles that share an edge with hers turns to her and makes contact, including one that went `!` in that look. Only `!` enemies make contact. Which tile it stands on, relative to her facing, decides what happens:

- **Front tile.** A fight starts, and each of its hits costs her only `frontal_hit_mana_multiplier` of `enemy_attack_mana_cost`.
- **Side tile.** A fight starts, and its hits cost the full amount.
- **Back tile.** It pins her. This holds for an enemy already fighting her too: if she turns her back on it, for example by striking an enemy on her other side, it pins her at the end of that tick.
- While she is collapsed she cannot fight, so any contact pins her.

The tile is read again every tick, so turning to face an enemy changes what its hits cost. A fight starts on the tick the enemy arrives, and that tick's exchange includes it: every unit that can attack may move and attack on the same tick. Since she moves before the enemies, a chaser no faster than her never reaches her while she keeps moving; a faster one does, and as she is moving away from it, it arrives on her back tile.

A fight holds the enemy too: while it is fighting her it does not move, so it cannot walk round to her back tile. Bosses are the exception (see [bosses.md](bosses.md)).

An enemy takes the shortest route to her and makes contact on whichever tile that route ends. Only certain special kinds head for her back tile on purpose.

This is why fighting is risky: she can face only one enemy, and her back is open to scent drifters and flankers.

## Target priority

Monsters use this priority. The Bureau Inspector never goes for the protagonist (see [inspector.md](inspector.md)).

1. If the heroine is in sight and not already pinned, the enemy goes for her, and contact follows the facing rule above.
2. If the protagonist stands on the enemy's path to her and is not down, he is knocked aside `protagonist_knockaside_tiles` (1–2, tuning) to a random side, perpendicular to the enemy's path. If both side cells are blocked, he and the enemy swap places. Either way the enemy carries on. The player state becomes Tripped, and the player automatically spends 1 tick to stand up, before being able to move again.
3. If she is already pinned and the enemy cannot join the hold, it stands next to her and faces her. This holds for every kind of enemy. If it remembers a last-seen tile for the protagonist, it first turns that way, and turns back to her once it sees he is gone. Sight and noise still reach it as on patrol; when it loses what it went after, it comes back to her.
4. If it sees the protagonist while she is pinned, or she is out of sight, the enemy goes for him and pins him on contact. While it holds him it watches all around (see Vision in [stealth.md](stealth.md)), so she can rarely surprise it. She drops everything to come and free him. An enemy holding him counts as one target together with him, so she strikes it from any tile next to either of them, from behind him in a corridor too. The hit makes it let go of him. Next to it, the fight goes on from there; from beside him, it comes for her over him. He stays down until she has won and spent `protagonist_revive_mana_cost` next to him or on his tile to bring him back; until then she holds her ground. While he is down he lies on his tile: anyone may step over him or stop on it, nobody shoves him aside, and only kinds of enemy whose file says so (`grabs_downed_protagonist`) go for him and hold him. While he is held or down he cannot move or use items, but time keeps working as usual: a direction key advances a tick without moving him (see [stealth.md](stealth.md)).
5. An enemy holding the protagonist lets go of him as soon as it sees the heroine at `TIER_0_DEPLETED`, and goes for her.

## While she is pinned

- **Grab tier.** Every enemy's hold on her has a grab tier, from 4 down to 0. It sets the instability each held tick adds (`grab_tier_instability_per_tick`), and what the hold shows, for every kind of enemy:

  | Grab tier | Instability per tick | Level |
  |---|---|---|
  | 4 | 3 | L1 |
  | 3 | 4 | L1 |
  | 2 | 5 | L2 |
  | 1 | 6 | L3 |
  | 0 | 15 | L3 |

  A hold starts at grab tier 4, or at 0 when she is collapsed. Every `grab_tier_step_ticks` (2) it may step down one tier, but never below her outfit tier: while her tier holds it waits, and it steps on the tick her tier falls if the step time has passed. It never steps back up.
- **Grab tier 0** is the exception to that floor. It stays at 0 until her next Peak, even after her collapse ends and the reset brings her outfit back to `TIER_3`: she stays down and cannot break free. Whatever frees her, the normal rules resume at once, so she is up unless her collapse is still running.
- **The rescue window** is the time to the grab tier he must prevent. Tuning targets: a grab at the top of `TIER_1` passes through grab tier 1 before her Peak (2 × (3 + 4 + 5) = 24 of the 25 points left), so every hold shows its progress before it reaches hard escalation; and grab tier 0 Peaks her within 4 ticks of the reset, so a failure does not drag on.
- **Self-unpin.** At `TIER_3` or better, after `self_unpin_delay_ticks`, unless a grab tier 0 holds her, she spends `self_unpin_mana_cost`, deals `self_unpin_damage` to every enemy holding her and breaks free (`PinSystem.Resolution.SELF_UNPIN`). An attacker that survives is now in an ordinary fight with her (`HARD_FIGHT`). On the same tick she turns to face it, or Dashes (see Escape dash below), so it is not left on her back tile. The crystal frees her in its own way, at any tier and at no mana cost (see [mana.md](mana.md)).
- **Escape dash.** A common case: she is fighting one enemy face-on when a second pins her from behind. When she breaks free, her AI may Dash on the same tick unless affected by `heroine_dash_cooldown_ticks`. Her AI could choose to dash to a tile where all the engaged enemies are in front of her (after changing facing direction at the same tick after the dash). It is a normal Dash, with the normal mana cost and cooldown; the only special part is the timing. Her AI decides whether to Dash and how far (see [heroine.md](heroine.md)).
- **Peak.** Below `TIER_3` she cannot break free. The pin climbs to a Peak (`PinSystem.Resolution.PEAK`), which hits every enemy holding her with the discharge (see [mana.md](mana.md)) and starts her collapse.
- **Pinned during a collapse.** An enemy that reaches her while she is collapsed, or a boss that survives the discharge, holds her at grab tier 0 until her next Peak. The player prevents it by keeping enemies off her collapse, and ends it with a clean crystal.
- **Peak from enemy hits.** If a fight drains her to a Peak while she is not pinned, the discharge hits nobody. She collapses and the enemy pins her at grab tier 0.
- **Room traps.** Traps the game places before the player enters can pin her. A trap holds her like a pin with nobody holding, and each kind of trap sets its own numbers:
  - It lets go by itself after its duration (6 ticks for the basic trap). She cannot self-unpin from it at any tier, which is what lets a trap bring down a heroine at full strength. Her Peak does not end it.
  - Its hold has no grab tiers: it is one stage with its own instability per tick. The basic trap adds none; one that does can Peak her by itself.
  - Springing it makes a noise of its own radius (6 tiles for the basic trap), so enemies come because they heard it.
  - He frees her from next to her, at once and without spending a tick. The crystal frees her too.
  - Which enemies may hold her as well is set by the kind of trap: any (the basic trap), only some kinds, or none. One that may grabs her from any side, as in a collapse; its pin then runs by the normal rules and outlasts the trap. While an enemy holds her together with the trap, the rate of the enemy's grab tier applies, unless the kind of trap sets its own rate for that case. Holds never add up.

  Each trap's scene comes from the event system ([events.md](events.md)). The player's own Traps never catch her (see [items.md](items.md)).

## Rescue

The protagonist cannot fight or shove an attacker off. Outside boss arenas he has two tools:

- **Resonance Crystal.** A clean charge refills her mana, ends a collapse at once, and frees her from a pin on the same tick with a burst that damages every enemy holding her (see [mana.md](mana.md)).
- **Molotov.** Fire on the pinning enemy breaks the pin. The pinner stands next to her, so a fire centred on it covers her tile too; centred one tile past it, the fire misses her. Every enemy on a burning tile takes the Molotov's `fire_damage_per_tick` each tick and runs for the nearest tile out of the fire; An enemy standing in fire cannot grab or attack. Several enemies in one fire run for the nearest tiles out of it together, the one closest to safety first (stealth.md, Enemies move together), so they never all run for one tile. Freed, she is up at once unless she is in a Peak collapse. She could dash on the same tick unless affected by `heroine_dash_cooldown_ticks`. Each tick she stands in fire costs her the Molotov's `heroine_burn_mana_per_tick`. While she still has her uniform (`TIER_1` or better), it shields her at the cost of `spend_mana(15.0)`. At `TIER_0` the fire injures her, which is the game's only Combat Game Over ("Critical Friendly-Fire Injury", load the pre-combat save). That includes a shield or a burn that Peaks her while she stands in the fire.

Boss arenas add their own rescue options (see [bosses.md](bosses.md)).

## Fail forward

No fight ends in a Game Over screen. Each Peak hits whoever is holding her, so even the worst case resolves:

1. Both of them are pinned. She Peaks, her attacker goes down (a strong one may take a second Peak), and she collapses.
2. His attacker sees her at `TIER_0`, lets him go and pins her instead.
3. He is free to use the crystal. If he does nothing, the attacker holds her at grab tier 0 until her next Peak, which hits it too.

At the 21:00 curfew the couple extracts home automatically. Placed cameras and unlocked shortcuts stay in place for later nights.
