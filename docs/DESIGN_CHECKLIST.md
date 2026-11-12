# Design Checklist (`docs/DESIGN_CHECKLIST.md`)

Tracks what changed in the design and code, which design questions are still open, where the design
documents contradict each other or the code, and what the combat demo still needs. Rule of thumb for every
item: **outcomes come from game state (instability, outfit tier, mana, energy, line of sight), not from
special-case effects or timers.** Numbers are placeholders until a playable demo can be tuned.

Sources: Story doc = *Story, Worldbuilding, and Gameplay Design Library*; Arch doc = *System Architecture and
State Specification*; code = this repo.

---

## 1. Done (2026-11-12)

### Code
- [x] Pin ends only through Peak (instability 100%) or self-unpin; no stage timers (`TickManager`).
- [x] Grab state follows outfit tier live (`GameState.get_grab_state()`); hard escalation only at `TIER_0`.
- [x] Self-unpin at `TIER_3`+ after `self_unpin_delay_ticks`, spends `self_unpin_mana_cost`, attacker enters `HARD_FIGHT`; another pin interrupts the fight.
- [x] Every Peak: reset at the moment of Peak, collapse (`peak_recovery_cooldown_ticks`), then weakened (`peak_weakened_ticks`, slower, lower damage). SLG tick cost only when an attacker caused the Peak.
- [x] No shove rescue. Crystal (`[1]`) is the only rescue: hand-off or throw, refills mana, self-unpin does the rest; a clean charge ends a collapse.
- [x] Crystal absorb bug fixed (restored mana was capped by the instability-locked ceiling, so a crystal did nothing at full `mana_total`).
- [x] Crystal call `perform_crystal_call()` = `spend_mana(0.10 * mana_total)`.
- [x] Heroine solo speed 1 tile/tick (`heroine_solo_energy_cost`).
- [x] `ContentGate` autoload + `ContentPolicy` (full vs storefront), escalation levels, portrait floor (`min_presented_outfit_tier`).
- [x] Translations registered in Project Settings; observation UI keys renamed.
- [x] 35 tests pass headless. (The in-editor MCP test run crashed Godot twice; not yet re-tried.)

### Docs
- [x] AGENTS.md section 5 (terms, decisions), DEVELOPMENT_PLAN.md, CONTENT_GATING.md.
- [x] Both Google Docs: "Stage" wording removed, grab states, rescue window, self-unpin, crouch scent, Inspector cheat and draft follow behaviour, collapse + weakened Peak, crystal-only rescue, crystal call, late-arrival summary, spotted-protagonist rule, portrait cap, Camera Voyeurism removed, Arch section 7.

---

## 2. Open design questions (affect the combat build)

Priority order. Answer these before the matching code is written.

1. **Pin vs. melee self-defense.** Arch 5.4 says that in `PASSIVE_FOLLOW` she "counter-attacks enemies within 1.5 tiles". Code: any alerted enemy that reaches her pins her. If she always counter-attacks, a pin can never start while she follows the player. Proposed mechanism: an enemy reaching her **inside her 145° vision cone** starts a Hard Fight; one reaching her from her **215° blind spot**, or while she is in a Hard Fight or collapsed, pins her (matches Arch 5.4 "ambushed from her 215-degree rear/flank blind spot").
2. **Enemy HP and heroine damage.** "Low damage while weakened", "3–4 tick Hard Fight", "1-tick unalerted kill" and boss fights all imply damage, but no HP exists. Proposed mechanism: `enemy_hp` per enemy type, `heroine_damage_per_tick` x damage multiplier, so fight length = `ceil(hp / damage)` instead of a fixed tick count.
3. **Hard Fight cost.** Three different numbers: Arch 5.4 "3–4 ticks, 15–20 mana"; Arch Dash line "20–30 mana and 5 ticks"; Story 2.1 "20–30 mana". Code: self-unpin pays 20, the Hard Fight itself costs nothing. Should the fight drain mana per tick (mechanism) and should self-unpin be just the entry into that fight?
4. **Outfit tier during the collapse.** Peak resets instability to 40% at once, so `mana_current` is about 60% of `mana_total` (normally `TIER_2`/`TIER_3`), yet the docs and code force `TIER_0` for the whole collapse. That is an override, not a mechanism, and it decides when hard escalation and the Molotov Game Over can happen. Keep the override, or make the collapse itself drive mana (e.g. instability stays 100% during collapse and the reset happens when she stands up)? The latter conflicts with "reset at the moment of Peak".
5. **Who can grab whom.** Code: monsters only pin the heroine; nobody restrains the protagonist, so `RESCUE_AUTO_TICK` and the Double-Pin never happen. Docs need monsters to grab the Inspector (his 4-tick exit) and something to restrain the protagonist. What does a monster do when it sees only the protagonist or only the Inspector?
6. **Molotov fire on monsters.** Fire makes tiles solid and shields/dislodges the Inspector, but does fire hurt or scare monsters? If it does, it rescues the heroine mechanically, which contradicts "crystal only".
7. **Boss rescue vectors.** Arch 5.5 still lists four (Molotov/flash, arena switch, weak-point strike, crystal) against "crystal only". Bosses are out of the demo, but the rule should be settled.
8. **Inspector grab mapping.** Draft: he hard-pins at `TIER_1` or `TIER_0`. Monster pins map `TIER_1` to `GRAB_EXPOSED_CONTACT` (L2). Is an Inspector pin at `TIER_1` L3 content? "Light harassment freezes her 1 tick": what triggers each one, and is it a short pin (instability per tick) or only a movement freeze? "Latched Shield 2.5x mana drain": 2.5x of what base?
9. **Inspector return timing.** Vulture return requires her to be collapsed when the last monster drops, but he lurks 6–8 tiles away at ~1 tile/tick and the collapse lasts 6 ticks, and a crystal can end it early. Should his approach speed or lurk distance derive from the collapse length, or is beating him the player's counterplay?
10. **Enemy vision in follow mode.** Arch 5.4: "enemy vision cones only check the lead player cell" in `PASSIVE_FOLLOW`. Code checks both characters and prefers the heroine. Which is intended?
11. **Unalerted kills.** Player-ordered Dash needs an illuminated target (camera). Arch 5.4 lets `AUTONOMOUS_PURGE` kill any unalerted enemy in 1 tick for 5 mana, lit or not, and `HOLD_COVER` "auto-ambushes" within 2 cells. Should lighting matter for her autonomous kills?
12. **Self-suppression trigger.** When does her AI self-suppress (below 40%)? Arch 3.1 also mentions "forced manually by player command" above 40%, but there is no input for it. Keep or drop the manual command?
13. **Peak bloom effect.** Open Peak 6-tile / muffled 4-tile bloom "draws enemies near the rim". Is it a noise event, a scent pulse at a fixed radius, or both?
14. **Crystal hand-off range.** Arch 3.1 says hand-off at distance <= 1 tile; `BalanceConfig.crystal_contact_max_distance_tiles = 2.0`.
15. **Crystal rescue guarantee.** Arch 3.1 / 5.3 still say the crystal "breaks an active enemy pin". The current mechanism only breaks it if the refilled mana lifts her to `TIER_3`+ (a contaminated or small charge may not). Confirm the mechanism version.

---

## 3. Inconsistencies inside the docs (fix after the questions above)

- [ ] Wall Camera aura: Arch 3.1 and 5.3 say camera light shrinks `aura_scent_radius` by 30%; AGENTS, DEVELOPMENT_PLAN and `camera_light_aura_reduction = 0.0` say camera-lit and unlit radius are identical.
- [ ] Sprint: Arch glossary `player_stamina` "sprint 4 cells/tick" vs 2 tiles/tick everywhere else.
- [ ] Follow leash: Arch 5.4 "strict 2-tile leash" vs AGENTS "1-tile follow into the vacated cell" (code follows adjacent, `companion_leash_tiles = 2.0`).
- [ ] Molotov Game Over: Arch 5.3 says "recovery_cooldown (TIER_0_DEPLETED, mana_current == 0.0)", but after a Peak `mana_current` is about 60% of `mana_total` (see question 4).
- [ ] Crystal absorb text: Arch glossary and 3.1 still say charge is absorbed "into mana_available_ceiling" / capped by it (old buggy formula).
- [ ] Crystal brightness = `mana_total / distance` (Arch 3.1) vs "4 rings show mana_total": distance makes brightness ambiguous as a mana readout.
- [ ] Tier table "Mechanical Triggers" (`TIER_3` "minor stats penalty", `TIER_1` "loses unlit 1v1 fights") are per-tier special cases; they should come from mana/damage (question 2) or be dropped.
- [ ] "3-tick smoke/adrenaline immunity window" after a protagonist rescue (Arch 4.2) is a hard-coded effect; decide if it stays.
- [ ] Arch header still says "Source Reference: Original Game Design Document" (no longer authoritative); same line in the Story doc.
- [ ] Arch 1 stack table lists `PointLight2D`/LimboAI; the graybox currently uses grid raycasts and a hand-written state machine. Note as "target" vs "current".

---

## 4. Code to-do for the combat demo

Mechanics described in the docs but not yet in code (graybox order):

- [ ] Enemy chase uses `last_seen_tile` (code chases the heroine's live cell even out of sight), drops back to `?` on arrival, 1-tick snarl after 6 chase ticks.
- [ ] Chase footstep ripples; friendly "Neck-Sense" 1-tile halo.
- [ ] Noise system: walk 1.5-tile, sprint 4-tile ripple, stone/doorbell lures, `STATE_INVESTIGATE_NOISE`.
- [ ] Sprint + `player_stamina`.
- [ ] Heroine melee self-defense / Hard Fight entry rules (question 1) and enemy HP (question 2).
- [ ] Peak bloom effect on enemies (question 13).
- [ ] Heroine AI self-suppression below 40% when alone (question 12).
- [ ] `AUTONOMOUS_PURGE` AI (currently only a stance value).
- [ ] Pocket items: stone, restraint trap, motion doorbell, spinning camera; heavy: Molotov (fire tiles, uniform shield, Game Over at collapse).
- [ ] Protagonist restraint source (question 5) so `RESCUE_AUTO_TICK` and the Double-Pin can occur.
- [ ] Phase 3 HUD: portrait dock (uses `ContentGate.get_presented_outfit_tier`), crystal widget, observation controls, F1 overlay already exists.
- [ ] Move enemy spawns/patrols out of `StealthSandboxController._setup_sandbox()` into the editor.
- [ ] Re-try the in-editor MCP test run after an editor restart (crashed twice during this session's hot reload).
- [ ] Commit the current work.

### Deferred (not for the demo)
Playthrough 2 / NG+, `intimacy_level` progression, save-system changes, character ages, SLG daily loop, Inspector (Phase 4), bosses.
