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

**Round 5** (docs only):
- Time controls: act, `Space` for one tick, hold `Space` or **Play** for 1 tick/s, **Fast** for 3 ticks/s. These replace the separate observation controls. A pinned protagonist uses the same controls (a direction key advances a tick without moving him), so there is no auto-tick rescue mode.
- Escape dash: on the tick she self-unpins, her AI may fire a normal Dash (normal mana, cooldown and range) to a tile where every engaged enemy is in front of her. The AI decides whether and how far.
- A `[Hold Close]` Peak has the same collapse and weakened ticks as any Peak, plus its 4-tile muffled bloom. Only its art differs.
- Contaminated crystals add +50 instability (`BalanceConfig` updated).
- Event system: `GameEvent` resources fired by game signals, with conditions, chance and full-screen cutaways. Two trap kinds: player Restraint Traps (enemies and Inspector only) and game-placed room traps (the only ones that can pin her; details pending).

**Round 6** (code): every item of the code to-do list below is built, with 54 tests passing headless. Calls made where the docs left room:
- A fight is one exchange per tick in the resolution step: she strikes first, then each enemy fighting her lands a hit.
- An enemy standing in fire cannot grab anyone.
- Enemies forget a last-seen cell only once they can see it and the target is gone; facing away, they turn toward it first.
- `OBSERVATION_LOOP` is presentation only: she is pinned and he is unspotted. Time controls are the same in every mode.
- Room traps pin her with no enemy attached; a Peak or a self-unpin ends the pin. Traps are drawn as a dim marker until their reveal is designed.
- Fixed: on the tick she stood up, the old cached energy cost let her take one normal-speed step. Costs are now read live.

**Round 7** (code and docs):
- Freeing him: when she reaches his attacker it lets go and fights her. He stays down (no moving, no items) until she wins and spends `protagonist_revive_mana_cost` (15) next to him. A release for a `TIER_0` heroine (fail-forward step 2) or by fire leaves him standing.
- Fire deals `molotov_fire_damage_per_tick` to enemies on it each tick, and they take the shortest path out.
- Enemy AIs share a `SquadBlackboard` (shared values and per-enemy posts); only the fire escape posts to it so far.
- Play and Fast work through `TickManager` (`toggle_play`, `toggle_fast`, `set_auto_play`, `auto_play_changed`) and the keys `P` and `O`; the on-screen buttons wait for the UI stage.

**Round 8** (code and docs):
- Fire drains her `molotov_heroine_burn_mana_per_tick` (4, needs tuning) every tick she stands in it, on top of the impact cost; at `TIER_0` it is the Game Over. Free, she walks out by the shortest way.
- He never throws a Molotov whose 3x3 area covers his own tile, and cannot step into fire.
- Freed from a pin, she is up at once unless she is in a Peak collapse.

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

**Code behind the docs:**
- [x] Peak order: hold instability at 100 during the collapse and reset when it ends; remove the `TIER_0` override in `GameState._recalculate_invariant_and_telemetry`.
- [x] Remove `peak_slg_tick_cost` and any Peak time cost.
- [x] Peak without a pin incapacitates nobody.
- [x] A pin during a collapse holds, then resumes normal rules after the reset.
- [x] Fight or pin by facing on contact.
- [x] Enemy HP per type, heroine damage, `alerted_damage_multiplier`, `assassination_damage`; replace the fixed `hard_fight_ticks`.
- [x] Mana cost per heroine attack and per enemy hit.
- [x] Target priority, protagonist pins, knock-aside (random side, swap when blocked), release for a `TIER_0` heroine. A pinned protagonist uses normal time controls (a direction key advances a tick); remove `RESCUE_AUTO_TICK`.
- [x] Molotov rescue with fire tiles, and the `TIER_0` Game Over.
- [x] Enemies chase the last-seen position (code currently chases her live cell).
- [x] Time controls: hold-`Space`, Play and Fast; replace `observation_tick_interval_sec` and `rescue_auto_tick_interval_sec` with `auto_tick_interval_sec` / `auto_tick_fast_interval_sec`.
- [x] Escape dash: the AI may fire a normal Dash (mana, cooldown, range) on the same tick as a self-unpin.
- [x] `[Hold Close]` Peak uses `peak_recovery_cooldown_ticks`; remove `peak_bloom_freeze_ticks`.
- [x] `EventDirector` + `GameEvent` resource, and one test event (a room trap).
- [x] Follow leash: target a free adjacent cell (`companion_leash_tiles` is now 1), pathfind, never teleport.
- [x] Split `GameState`: the heroine's mana, Peak and crystal move to `HeroineBody` (`scripts/sim/`); stance moves to `Heroine`, crouch to `Unit`. `GameState` keeps the calendar, progression and versioned saves. `mana_max` and `spell_strain_factor` are no longer saved (they come from `BalanceConfig`).

**Next:** a cutaway UI for `EventDirector.event_started` (it auto-finishes today); on-screen Play and Fast buttons (keys `P` and `O` for now); Molotov targeting (key `2` throws on whoever holds one of them).

**Still to build:** chase ripples, the snarl pause, the 1-tile sense halo; the noise system and `STATE_INVESTIGATE_NOISE`; sprint and stamina; the Peak bloom effect; self-suppression AI; `AUTONOMOUS_PURGE`; pocket items; the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor; retrying the in-editor MCP test run (it crashed twice during hot reload).

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses.
