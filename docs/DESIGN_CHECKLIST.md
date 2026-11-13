# Design Checklist

Open questions and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. When an item is built or decided, write the rule into its design doc and delete the item here; git keeps the history.

Debug
the enemy could pin the heroine some times from 2 tiles away when experienced by the player. When in escort mode, the player is at position 0,0, heroine at position 0,1 (1 tile up from the player), and an enemy at position (0,3). The player move left one tile, then the enemy pins the heroine. Can you see the bug here?
Is there a better way to address movement when the player is crouching? Enemies seems to be able to move much further in 1 tick perceived by the player. If the heroine is autonomous, she is also more likely to get caught. 

while an enemy is fighting the heroine, another enemy can overlap with the fighting enemy, and seems to be able to pin the heroine directly.

## Open questions

In priority order. Answer each before the matching code is written.

1. **Crystal during a collapse.** Should a clean charge end the collapse and apply the reset at once (current code), or take effect only when she stands up?
Crystal always result in available mana += crystal stored mana and total_mana += crystal stored mana capped by maximum. Instability guage adjusts with it. With the additional effect of immediately unpinning the heroine on the same tick, use the same heroine spend mana to unpin mechanism. It ends clothing tier 0 collapse immediately and removes weakened state.
2. **A pinned protagonist.** Items work while he is held. Still open: what does an Inspector pin on him mean in story terms?
Items hold by the player does not work when the player is pinned. Inspector does not pin the player. Why this confusion?
3. **Fire escape coordination.** Several enemies in one fire may all run for the same tile and burn. Their AIs share a `SquadBlackboard` and post their escape tiles on it; the rule for using those posts is still to be designed.
4. **Crystal hand-off range.** The design says adjacent; `crystal_contact_max_distance_tiles` is 2.0.
hand off is adjacent only
5. **Light and autonomous kills.** A player-ordered Dash needs a lit target. Should light matter for her ambushes in `HOLD_COVER` and `AUTONOMOUS_PURGE`?
Light does not matter for hold cover. When heroine is in autonomous purge mode, enemy engagement rule stays the same
6. **Self-suppression.** When exactly does her AI use it below 40? Keep or drop the forced command above 40?
This is open discussion. Ideally I want a smart AI to use it when it knows fighting now wouldn't win and escaping would be difficult. I also want to remove the 40 hard cap. But the heroine AI should be smart enough to use it only when fighting and escaping won't work.
7. **Peak bloom.** Is the 6-tile or 4-tile bloom a noise, a one-off scent pulse, or both?
Let's put it as both a scent pulse and a noise pulse. Pending implementation checklist low priority. I want the scent ring animation to be smooth. Noise mechanism pending design and implementation. But the core idea is noise attracts enemy.
8. **Evening clock.** How do combat ticks advance the SLG clock toward the 21:00 curfew?
Each tick is like 1 minute? Pending tuning.
9. **Fight tuning.** With the placeholder numbers (6 mana per enemy hit), two enemies drain her from full to `TIER_0` in about 10 ticks.
Good call out. Pending design review. Maybe introduce mechanism to set frontal enemy hit to 50% of full damage
10. **Rescue immunity.** Only if playtests show instant re-pins after a rescue: solve it with a mechanic, not a timer.
Good call out, the added unpin damage should alleviate this issue. Also allows the heroine to dash away on the same tick of the rescue. Split dash and attack mechanism. Make attack and dash order inter-changable, and allow them to happen on the same tick. This should also improve boss fights.
11. **Inspector (Phase 4).** His "follow and only hard-pin at `TIER_1`/`TIER_0`" draft conflicts with the shared target priority. Also open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against.
Good call out. Pending discussion. But my basic idea is to make normal enemies (except any kind of bosses) avoid seeing them. Make them turn around on their patrol route when they were about to see them when inspector is hard pinning the heroine at tier 1 and tier 0 clothing.

## Known gaps in the docs

- Crystal brightness: the four rings show `mana_total`, but the old formula also divided by distance. Decide whether distance matters.
There is no four rings. Only crystal brightness. Crystal brightness is affected by both distance and mana total.

## Code to-do for the combat demo

**Next:**
- A cutaway UI for `EventDirector.event_started` (it auto-finishes today).
- On-screen Play and Fast buttons (keys `P` and `O` for now).
- Molotov targeting (key `2` throws on whoever holds one of them).

**Still to build:** chase ripples, the snarl pause; the noise system and `STATE_INVESTIGATE_NOISE`; sprint and stamina; the Peak bloom effect; self-suppression AI; `AUTONOMOUS_PURGE`; pocket items; the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor.

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses.
