# Design Checklist

What changed, which questions are still open, and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. Update this file whenever a decision lands.

## Done

**Rounds 1–2** (`e19251f`): pins end only through Peak or self-unpin; grab state follows the outfit tier; collapse and then weakened after every Peak; crystal rescue through mana refill; crystal call; heroine solo speed; `ContentGate`. 35 tests pass headless.

**Round 3** (docs only): HP and damage model; mana cost per attack and per hit; Peak order (collapse at 100% instability, reset when it ends); target priority and knock-aside; last-seen tracking; Crystal and Molotov as the rescue tools; 1-tile follow leash.

**Round 4** (docs only):
- The design docs were split by system into `docs/design/` and `docs/tech/`, with each rule kept in one place. All Google Docs references are gone.
- Fight or pin is decided by her facing: contact from inside her cone starts a fight, contact from her blind spot pins her, and any contact during a collapse pins her.
- A pin during a collapse holds until she stands up, then continues under the normal rules.
- A Peak from enemy hits incapacitates nobody; the enemy then pins her.
- Peaks no longer cost a 30-minute SLG tick. Time passes only as ticks pass.
- Knock-aside is 1–2 tiles to a random side; if both sides are blocked, the protagonist and the enemy swap places.
- Dropped as hard-coded effects: per-tier stat penalties, the 3-tick immunity after a protagonist rescue, and the automatic emergency retreat after a double defeat (the fail-forward chain in `combat.md` replaces it).

## Open questions

In priority order. Answer each before the matching code is written.

1. **Crystal during a collapse.** Should a clean charge end the collapse and apply the reset at once (current code), or take effect only when she stands up?
2. **A pinned protagonist.** Can he use items while held? Does she free him by fighting the pinner under the HP model? What does an Inspector pin on him mean in story terms?
3. **Molotov on the pinner.** Proposal: fire damages enemies on burning tiles each tick and enemies refuse to stand in fire, so the pinner lets go and flees or burns.
4. **Crystal hand-off range.** The design says adjacent; `crystal_contact_max_distance_tiles` is 2.0.
5. **Light and autonomous kills.** A player-ordered Dash needs a lit target. Should light matter for her ambushes in `HOLD_COVER` and `AUTONOMOUS_PURGE`?
6. **Self-suppression.** When exactly does her AI use it below 40? Keep or drop the forced command above 40?
7. **Peak bloom.** Is the 6-tile or 4-tile bloom a noise, a one-off scent pulse, or both?
8. **Evening clock.** How do combat ticks advance the SLG clock toward the 21:00 curfew?
9. **Rescue immunity.** Only if playtests show instant re-pins after a rescue: solve it with a mechanic, not a timer.
10. **Inspector (Phase 4).** His "follow and only hard-pin at `TIER_1`/`TIER_0`" draft conflicts with the shared target priority. Also open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against.

## Known gaps in the docs

- Crystal brightness: the four rings show `mana_total`, but the old formula also divided by distance. Decide whether distance matters.

## Code to-do for the combat demo

**Code behind the docs:**
- [ ] Peak order: hold instability at 100 during the collapse and reset when it ends; remove the `TIER_0` override in `GameState._recalculate_invariant_and_telemetry`.
- [ ] Remove `peak_slg_tick_cost` and any Peak time cost.
- [ ] Peak without a pin incapacitates nobody.
- [ ] A pin during a collapse holds, then resumes normal rules after the reset.
- [ ] Fight or pin by facing on contact.
- [ ] Enemy HP per type, heroine damage, `alerted_damage_multiplier`, `assassination_damage`; replace the fixed `hard_fight_ticks`.
- [ ] Mana cost per heroine attack and per enemy hit.
- [ ] Target priority, protagonist pins, knock-aside (random side, swap when blocked), release for a `TIER_0` heroine; this makes `RESCUE_AUTO_TICK` reachable.
- [ ] Molotov rescue with fire tiles, and the `TIER_0` Game Over.
- [ ] Enemies chase the last-seen position (code currently chases her live cell).
- [ ] Follow leash: target a free adjacent cell (`companion_leash_tiles` is still 2.0), pathfind, never teleport.

**Still to build:** chase ripples, the snarl pause, the 1-tile sense halo; the noise system and `STATE_INVESTIGATE_NOISE`; sprint and stamina; the Peak bloom effect; self-suppression AI; `AUTONOMOUS_PURGE`; pocket items; the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor; retrying the in-editor MCP test run (it crashed twice during hot reload).

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses.
