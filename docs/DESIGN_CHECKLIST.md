# Design Checklist

Open questions and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. When an item is built or decided, write the rule into its design doc and delete the item here; git keeps the history.

## Open questions

In priority order. Answer each before the matching code is written.

1. **Crystal during a collapse.** Should a clean charge end the collapse and apply the reset at once (current code), or take effect only when she stands up?
2. **A pinned protagonist.** Items work while he is held. Still open: what does an Inspector pin on him mean in story terms?
3. **Fire escape coordination.** Several enemies in one fire may all run for the same tile and burn. Their AIs share a `SquadBlackboard` and post their escape tiles on it; the rule for using those posts is still to be designed.
4. **Crystal hand-off range.** The design says adjacent; `crystal_contact_max_distance_tiles` is 2.0.
5. **Light and autonomous kills.** A player-ordered Dash needs a lit target. Should light matter for her ambushes in `HOLD_COVER` and `AUTONOMOUS_PURGE`?
6. **Self-suppression.** When exactly does her AI use it below 40? Keep or drop the forced command above 40?
7. **Peak bloom.** Is the 6-tile or 4-tile bloom a noise, a one-off scent pulse, or both?
8. **Evening clock.** How do combat ticks advance the SLG clock toward the 21:00 curfew?
9. **Fight tuning.** With the placeholder numbers (6 mana per enemy hit), two enemies drain her from full to `TIER_0` in about 10 ticks.
10. **Rescue immunity.** Only if playtests show instant re-pins after a rescue: solve it with a mechanic, not a timer.
11. **Inspector (Phase 4).** His "follow and only hard-pin at `TIER_1`/`TIER_0`" draft conflicts with the shared target priority. Also open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against.

## Known gaps in the docs

- Crystal brightness: the four rings show `mana_total`, but the old formula also divided by distance. Decide whether distance matters.

## Code to-do for the combat demo

**Next:**
- **1-tile sense halo.** He sees the 8 cells around him whatever way he faces (walls still block), so an enemy or the heroine right behind him is shown. Without it she disappears whenever she follows directly behind him.
- **Scent ring only in his sight.** Draw her scent ring and its floor highlights only while she is visible to the player (`TacticalGrid.is_heroine_visible_to_player`), so the ring never gives away where she hides.
- A cutaway UI for `EventDirector.event_started` (it auto-finishes today).
- On-screen Play and Fast buttons (keys `P` and `O` for now).
- Molotov targeting (key `2` throws on whoever holds one of them).

**Still to build:** chase ripples, the snarl pause; the noise system and `STATE_INVESTIGATE_NOISE`; sprint and stamina; the Peak bloom effect; self-suppression AI; `AUTONOMOUS_PURGE`; pocket items; the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor.

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses.
