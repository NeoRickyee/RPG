# Combat and Pins

All numbers are `BalanceConfig` placeholders. Outcomes come from HP, mana, facing and line of sight, not from special-case rules.

## Damage

- Every enemy type has `enemy_hp`.
- Each heroine attack deals `heroine_attack_damage`, multiplied by `alerted_damage_multiplier` (below 1) against an alerted (`!`) target and by `weakened_damage_multiplier` while she is weakened.
- Assassinations (a Dash-Strike or a kill on an unalerted target) deal `assassination_damage`. Strong enemy types have more HP than that and survive.
- A fight lasts as long as it takes to bring `enemy_hp` to 0. An easy fight and a Hard Fight are the same system with different multipliers.
- A fight is one exchange per tick: she strikes first, then each enemy fighting her lands a hit.

## Every exchange costs her mana

Each of her attacks calls `spend_mana(heroine_attack_mana_cost)`, which is small. Each enemy hit that lands on her calls `spend_mana(enemy_attack_mana_cost)`, which is larger and set per enemy type. Spending raises instability, so a long fight drives her to a Peak in any stance, including `PASSIVE_FOLLOW`.

## Fight or pin: her facing decides

When an enemy reaches her, her facing decides what happens:

- If the enemy arrives inside her 145° cone, she sees it coming and a fight starts.
- If it arrives from her 215° blind spot, it pins her.
- While she is collapsed she cannot fight, so any contact pins her.

This is why fighting is risky: while she faces one enemy, her back is open to scent drifters and flankers.

## Target priority

Standard enemies and the Bureau Inspector use the same priority:

1. If the heroine is in sight and not already pinned, the enemy goes for her, and contact follows the facing rule above.
2. If the protagonist stands on the enemy's path to her, he is knocked aside `protagonist_knockaside_tiles` (1–2, tuning) to a random side, perpendicular to the enemy's path. If both side cells are blocked, he and the enemy swap places. Either way the enemy carries on.
3. If the heroine is already pinned or out of sight, the enemy goes for the protagonist and pins him on contact. She drops everything to come and free him: when she reaches his attacker, it lets go of him and fights her. He stays down until she has won and spent `protagonist_revive_mana_cost` next to him to bring him back. While he is held or down he cannot move or use items, but time keeps working as usual: a direction key advances a tick without moving him (see [stealth.md](stealth.md)).
4. An enemy holding the protagonist lets go of him as soon as it sees the heroine at `TIER_0_DEPLETED`, and goes for her.

## While she is pinned

- Each pinned tick adds `pin_instability_per_tick`. That alone sets the rescue window: `ceil((100 - instability_gauge) / pin_instability_per_tick)` ticks. There are no stage timers.
- The grab state follows her outfit tier every tick:

  | Tier | `GrabState` | Level |
  |---|---|---|
  | `TIER_4` / `TIER_3` | `GRAB_OVER_CLOTHES` | L1 |
  | `TIER_2` / `TIER_1` | `GRAB_EXPOSED_CONTACT` | L2 |
  | `TIER_0` | `GRAB_HARD_ESCALATION` | L3 |

- **Self-unpin.** At `TIER_3` or better, after `self_unpin_delay_ticks`, she spends `self_unpin_mana_cost` and breaks free (`PinSystem.Resolution.SELF_UNPIN`). The attacker is now in an ordinary fight with her (`HARD_FIGHT`). Another enemy that pins her ends that fight. The 20-mana drop is the player's warning on the crystal.
- **Escape dash.** A common case: she is fighting one enemy face-on when a second pins her from behind. When she breaks free, her AI may Dash on the same tick to a tile where all the engaged enemies are in front of her. It is a normal Dash, with the normal mana cost and cooldown; the only special part is the timing. Her AI decides whether to Dash and how far (see [heroine.md](heroine.md)).
- **Peak.** Below `TIER_3` she cannot break free. The pin climbs to a Peak (`PinSystem.Resolution.PEAK`), which incapacitates the attacker and starts her collapse.
- **Pinned during a collapse.** Instability is held at 100, so the pin cannot push her further. The pin holds through the collapse. When she stands up, the Peak reset applies and the pin continues under the normal rules: she self-unpins at `TIER_3` or better, and otherwise climbs to the next Peak. This is the only path to `TIER_0` grab content, so the player can always avoid it by preventing the second pin.
- **Peak from enemy hits.** If a fight drains her to a Peak while she is not pinned, nobody is incapacitated. She collapses, the enemy pins her, and the rule above applies.
- **Room traps.** Traps the game places before the player enters can pin her. The way a trap holds her may differ from an enemy pin; the details are pending. Each trap's scene comes from the event system ([events.md](events.md)). The player's own Restraint Traps never catch her (see [items.md](items.md)).

## Rescue

The protagonist cannot fight or shove an attacker off. Outside boss arenas he has two tools:

- **Resonance Crystal.** Its charge refills her mana. If that lifts her to `TIER_3`, she self-unpins on her own. A clean charge currently also ends a collapse early; that is under review.
- **Molotov.** Fire on the pinning enemy breaks the pin. Every enemy on a burning tile takes `molotov_fire_damage_per_tick` each tick and runs for the nearest tile out of the fire; one that cannot get out burns. An enemy standing in fire cannot grab anyone. Enemies share a squad blackboard (`SquadBlackboard`) where each posts the tile it is running to; using those posts to keep them from all running for the same tile is open question 3. Freed, she is up at once unless she is in a Peak collapse. Each tick she stands in fire costs her `molotov_heroine_burn_mana_per_tick`. While she still has her uniform (`TIER_1` or better), it shields her at the cost of `spend_mana(15.0)`. At `TIER_0` the fire injures her, which is the game's only Combat Game Over ("Critical Friendly-Fire Injury", load the pre-combat save).

Boss arenas add their own rescue options (see [bosses.md](bosses.md)).

## Fail forward

No fight ends in a Game Over screen. Each Peak takes one attacker out of the fight, so even the worst case resolves:

1. Both of them are pinned. She Peaks, her attacker goes down, and she collapses.
2. His attacker sees her at `TIER_0`, lets him go and pins her instead.
3. He is free to use the crystal. If he does nothing, the pin holds until she stands up and then runs its normal course, and the next Peak takes that attacker out too.

At the 21:00 curfew the couple extracts home automatically. Placed cameras and unlocked shortcuts stay in place for later nights.
