# Design Checklist

Open questions and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. When an item is built or decided, write the rule into its design doc and delete the item here; git keeps the history.

## Bugs from playtests

Diagnosed from the code, not yet fixed.

1. **Pinned "from two tiles away" while following.** He is at (0,0), she is at (0,1), an enemy is at (0,3). He steps left; she steps into (0,0) and the enemy pins her. Two things combine:
   - *She turns her back.* A step turns her to face it (`Unit.step_to`), so following him away from a chaser points her blind spot straight at it. Any chaser that reaches her while she retreats pins her instead of fighting her.
   - *The chaser's burst step.* A chase costs 80 energy, so it moves 1, 1, 1, 2 tiles over four ticks (`ActionEnergy`). On the 2-tile tick it closes 3 tiles to 1 in one key press. The intent arrows show the next 3 path tiles, not how many it takes this tick, and only in camera light. Decided in stealth.md: three chase speeds on a 120-energy tick, and a chaser he sees marks the tiles it reaches next tick (code to-do below).
   - Still to decide: she keeps facing an alerted enemy she has seen while she follows (her own last-seen memory, like the enemies').
2. **Seen from behind after a self-unpin.** After a self-unpin her facing is not turned toward the attacker until the fight resolves at the end of the tick, so an enemy arriving in that tick sees her back. Fix: her AI can rotate her direction and dash on the same tick that she becomes unpinned from any source. So that she could choose to fight the enemy or dash away on the same tick to improve her situation.

## Open questions

In priority order. Answer each before the matching code is written.

1. **Fight tuning.** Contact only happens with an `ALERT` enemy, so every fight is a Hard Fight. With the placeholders, she deals 10 x 0.5 = 5 per tick against a 30 HP patrol enemy: 6 ticks per kill, while each hit on her costs 6 mana. One fight costs about 36 mana (about 1.5 outfit tiers). Against two enemies she takes 12 per tick and Peaks before the first one drops, which misses the target in combat.md (two is fine, three is poor, four is hopeless). The new `self_unpin_damage` (20) shortens the fight after an unpin to 2 ticks. Idea to review: an enemy hit from inside her front cone costs 50% (`frontal_hit_mana_multiplier`), so facing matters in a fight as well as on contact. Also decide whether the "easy fight" in combat.md still exists, since no fight starts against an unalerted enemy.
2. **The Molotov rescue can end the run.** Her pinner is next to her, so a 3x3 fire on the pinner always covers her tile too. She pays `spend_mana(15)` for the shield. The rescue is needed when she is below `TIER_3`; at `TIER_1` that 15 can Peak her, she collapses inside the fire, and on the next tick the fire meets her at `TIER_0`: Combat Game Over. That is wider than pillar 3 in overview.md ("throwing a Molotov on her while she is collapsed"). Options: aiming matters (centre the fire one tile past the pinner so it misses her; the sandbox `[2]` key aims at the pinner itself), or the shield is checked before the spend can Peak her. Decide the rule and fix the pillar's wording to match.
3. **Peak bloom and the collapse.** The bloom is now a scent pulse and a noise (written into mana.md). It fires at the start of a 6-tick collapse, and pinning her during a collapse is the only path to `TIER_0` (L3) content. A noise draws an enemy 6 tiles away in about 6 ticks at patrol speed, plus one `?` tick: right at the end of the collapse. If investigators move faster than patrol, or the collapse gets longer, L3 becomes the normal result of any open Peak in a busy room. Keep `bloom radius / investigate speed` above `peak_recovery_cooldown_ticks` (the crystal is now the counter if it is not). Low priority, together with the noise system. The scent ring animation should also be smooth.
4. **Crystal details to confirm.** The rule is in mana.md. Still to confirm:
   - The Peak reset is skipped when the crystal ends a collapse (written so, from "available += charge, total += charge"). The current code applies the reset first.
   - The unpin costs `self_unpin_mana_cost`. With a small charge (under about 20 after a collapse) that spend Peaks her again at once. Should the crystal unpin be free, or should the charge pay for it?
   - Does it free her from a room trap too?
   - A contaminated crystal (+50 instability) is unchanged and does not free her. Confirm.
   - Throw: this commit dropped "requires clear line of sight" from the `crystal_throw_range_tiles` comment, but mana.md and the code still require it. Keep it or drop it?
   - "Adjacent" means the 4 tiles that share an edge (movement is 4-directional). Confirm, or allow diagonals.
   - `self_unpin_damage` says "all pinning enemies", but only one enemy can hold her at a time. Is a multi-pinner case planned (bosses, traps)?
5. **Dash and attack split.** Written into heroine.md. Still open: does the light requirement belong to the Dash or to the attack (can she Dash to an unlit tile, or Dash next to an alerted enemy and hit it for 5)? Can the player order attack-then-Dash, or only her AI? Does the attack of a Dash-Strike replace her normal fight attack on that tick?
6. **Self-suppression.** Goal: drop the hard cap at 40 instability, and have her AI use it only when it judges that fighting would not win and escaping would be hard. To decide: its cost above 40 (today +4 instability per tick), since the cap existed so she could not ruin the player's `[Hold Close]` plan, and what "would not win" reads from (enemy HP, her mana, enemies engaged, escape paths).
7. **Fire escape coordination.** Several enemies in one fire may all run for the same tile and burn. Their AIs share a `SquadBlackboard` and post their escape tiles on it; the rule for using those posts is still to be designed.
8. **Crystal brightness readability.** Brightness is `mana_total / mana_max` divided by distance (minimum 1). At 6 tiles full mana looks like 17%, the same as low mana next to him. Decide a gentler falloff, or let the rim spark carry distance so brightness can carry mana.
9. **Evening clock tuning.** One combat tick is one minute (in campaign.md). Check that the curfew pressure feels right now that every step is one tick. The 19:30 late arrival is tick 150.
10. **Inspector (Phase 4).** Open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against. Idea from review: while he hard-pins her at `TIER_1`/`TIER_0`, normal patrols (not bosses) turn back before they would see them. That is a special case on every monster. A mechanism version: he uses his existing route cheat to pick a spot no patrol will see, and anything the player lures still walks in. Also check that his hard pin stays avoidable (pillar 4).

## Code to-do for the combat demo

**Next:**
- Bugs 1–2 above.
- Low cover (stealth.md): remove the crouch key, `is_crouching`, the synchronised crouch, `protagonist_crouch_energy_cost` and `player_vision_crouching_tiles`. `Sight` hides a unit only behind low cover that shares an edge with its tile. Striped cone tiles, the side shields and the crouch pose.
- Speeds (stealth.md): `base_tick_energy_threshold` to 120 and every cost rescaled; a chase speed on `EnemyType` limited to the three values; a chaser's preview of its next tick, read from its `ActionEnergy`.
- `Alt` + a direction turns him in place for one tick (a new action through `CombatSim.perform`).
- Tick order (stealth.md): enemies act before her in `CombatSim.advance_tick`, and an alerted enemy makes contact when it arrives, not in the end-of-tick resolution.
- Her rules (heroine.md): run at 80 energy only when not next to him or coming to free him; no step into a cone she sees; a fight holds her; `heroine_dash_range_tiles` to 4 with a free facing on landing; turning in place costs her a tick.
- Awareness (combat.md, heroine.md): each enemy tracks him and her separately; surprise damage reads "unaware of her", not `PATROL`; alerted allies inherit the caller's target; the target pip on `?` and `!`; the Dash-Strike mark on every enemy she could surprise; her protective Dash-Strike when a chaser's next move reaches him; all-round sight for an enemy holding him, with the cone opening into a circle.
- Crystal: hand-off only on an adjacent tile (`crystal_contact_max_distance_tiles` to 1); a clean charge ends a collapse without the reset, clears the weakened ticks, frees her through the self-unpin at any tier, and allows the escape dash on that tick (`HeroineBody.try_absorb_crystal`, `CombatSim.command_use_crystal`).
- Self-unpin deals `self_unpin_damage` to the attacker (`CombatSim._resolve_heroine_pin`).
- He cannot use items while held or down (`UseItemAction.can_apply` does not check `is_protagonist_restrained`).
- A cutaway UI for `EventDirector.event_started` (it auto-finishes today).
- On-screen Play and Fast buttons (keys `P` and `O` for now).
- Molotov targeting (key `2` throws on whoever holds one of them; see open question 2).

**Still to build:** split Dash and attack (heroine.md); the scripted tutorial beat where she holds a losing fight and he uses the crystal (heroine.md); chase ripples, the snarl pause; the noise system and `STATE_INVESTIGATE_NOISE`; the Peak bloom as a scent pulse and a noise (low priority); a smooth scent ring animation; sprint and stamina; self-suppression (mana.md, open question 6); `AUTONOMOUS_PURGE`; the crystal's sensory call and `STATUS_AGITATED` (mana.md); pocket items; the evening clock (one minute per combat tick); the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor.

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses.
