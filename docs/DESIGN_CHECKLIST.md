# Design Checklist (`docs/DESIGN_CHECKLIST.md`)

Tracks what changed in the design and code, which design questions are still open, where the design
documents contradict each other or the code, and what the combat demo still needs. Rule of thumb for every
item: **outcomes come from game state (instability, outfit tier, mana, HP, energy, line of sight), not from
special-case effects or timers.** Numbers are placeholders until a playable demo can be tuned. The game targets
a specific adult genre, so some goals intentionally differ from a conventional stealth game.

Design sources (working copies, edit these): [`docs/design/STORY_DESIGN_LIBRARY.md`](design/STORY_DESIGN_LIBRARY.md)
and [`docs/design/ARCHITECTURE_SPEC.md`](design/ARCHITECTURE_SPEC.md) (exported from the Google Docs on 2026-11-12;
the Google Docs are no longer updated).

---

## 1. Done

### Round 1–2 (2026-11-12) — committed in `e19251f`, pushed on branch `design/combat-rules-sync`
- [x] Pins end only through Peak or self-unpin; no stage timers. Grab state follows outfit tier live.
- [x] Self-unpin at `TIER_3`+ (spends `self_unpin_mana_cost`), attacker enters `HARD_FIGHT`; a new pin interrupts the fight.
- [x] Collapse then weakened after every Peak; SLG tick cost only for attacker-driven Peaks.
- [x] Shove rescue removed; Crystal hand-off/throw refills mana so self-unpin fires; crystal absorb bug fixed.
- [x] Crystal call, heroine solo speed, `ContentGate` + `ContentPolicy` (escalation ceilings, storefront portrait floor).
- [x] 35 tests pass headless.
- [x] Google Docs synced for rounds 1–2, then exported to `docs/design/*.md` (`54d6794`).

### Round 3 (2026-11-12) — docs only, no code yet
- [x] Combat Resolution Model added (Arch 5.7, Story 5.5): enemy HP, heroine damage, reduced damage vs alerted enemies, assassination damage vs strong enemies, mana cost per heroine attack and per enemy hit, Peak from exhaustion in any stance.
- [x] Peak order: attacker incapacitated at Peak → collapse with instability held at 100% (`TIER_0` by formula, no override) → reset when the collapse ends → weakened.
- [x] Target priority and contact pins for enemies and the Inspector; protagonist knock-aside; enemies drop the protagonist for a `TIER_0` heroine.
- [x] Enemy tracking to last-seen positions (heroine priority); internal exact positions allowed if behaviour matches spec.
- [x] Rescue tools outside boss arenas: Crystal and Molotov (`TIER_1`+). Boss arenas keep their four vectors.
- [x] Follow leash = free adjacent cell, pathfind, never teleport. Scent ring unchanged by camera light. Sprint about 2 tiles/tick.
- [x] Inspector lurks close behind cover, cheats to know her state, moves the instant she is unpinned.
- [x] Doc fixes: camera aura -30% removed, sprint "4 cells" fixed, 2-tile leash text fixed, Molotov Game Over now consistent (`mana_current == 0` during collapse), crystal absorb formula corrected, crystal no longer "always breaks a pin".
- [x] AGENTS.md section 5 round-3 decisions; index points at `docs/design/`.

---

## 2. Open design questions (affect the combat build)

Priority order. Answer these before the matching code is written.

1. **Pin or fight on contact?** "Enemies pin on contact" and "she counter-attacks enemies within 1.5 tiles / Hard Fight with `!` enemies" both apply when an alerted enemy reaches her. Which happens? Options: (a) turn order decides: if she acts first she attacks (fight), if the enemy acts first it pins; (b) facing decides: contact inside her 145° vision cone starts a fight, contact from her 215° blind spot or while she is mid-fight/collapsed pins her; (c) every contact pins, and fights only happen when she initiates (assassination, self-unpin).
2. **Peak from enemy hits (no pin).** When an enemy hit drains her to 0 mana during a fight, does her Peak discharge incapacitate that enemy (like a pin Peak), and does it cost the 30-minute SLG tick?
3. **Pin during the collapse.** Instability is held at 100%, so a re-pin during the collapse cannot raise it or trigger another Peak. Proposal: the pin holds through the collapse; when she stands up the reset (40%) applies and the pin continues under normal rules (self-unpin if `TIER_3`+, otherwise climb to the next Peak). Confirm. (This is where `GRAB_HARD_ESCALATION` content plays.)
4. **Crystal during the collapse.** Code currently ends the collapse early on a clean crystal. With the new order, the crystal would refill mana while instability is held at 100%. Should a crystal end the collapse (apply the reset immediately), or only take effect when she stands up?
5. **Knock-aside details.** 1 or 2 tiles; direction (perpendicular to the enemy's path, away from it?); what if both side cells are blocked (no knock-aside, enemy paths around, or he gets pinned)?
6. **A pinned protagonist.** He has no mana: is he simply held until the heroine frees him (by attacking the pinner under the HP model)? Can he still use items while held? What does an Inspector pin on the protagonist mean in story terms?
7. **Molotov on the pinner.** Proposal: fire deals damage per tick to enemies on burning tiles (HP model) and enemies refuse to stand in fire, so the pinner lets go and flees or burns. Confirm.
8. **Crystal hand-off range.** Arch 3.1 says `<= 1 tile`; `BalanceConfig.crystal_contact_max_distance_tiles = 2.0`.
9. **Unalerted kills and light.** Player-ordered Dash needs an illuminated target; `AUTONOMOUS_PURGE` / `HOLD_COVER` ambushes do not mention light. Should lighting matter for her autonomous kills?
10. **Self-suppression trigger.** When does her AI self-suppress (below 40%)? Keep or drop the manual "forced" command above 40% (no input exists)?
11. **Peak bloom effect.** Open 6-tile / muffled 4-tile bloom "draws enemies near the rim": a noise event, a one-off scent pulse, or both?
12. **Inspector details (Phase 4).** Grab mapping at `TIER_1` (L2 or L3?), what triggers each 1-tick light-harassment freeze, and the base for "2.5x mana drain".

### Answered this round (kept for reference)
- Peak in follow mode: yes, through mana exhaustion from attacks (Q1 old).
- HP/damage model (Q2 old), Hard Fight cost now per-attack mana (Q3 old), collapse tier override replaced by instability held at 100% (Q4 old), grab rules (Q5 old), Molotov rescues (Q6 old), boss vectors kept (Q7 old), Inspector lurk (Q9 old), enemy vision in follow mode replaced by target priority (Q10 old).

---

## 3. Remaining doc inconsistencies

- [ ] Tier table "Mechanical Triggers" (`TIER_3` "minor stats penalty", `TIER_1` "loses unlit 1v1 fights") are per-tier special cases; with the HP/mana model they should either come from mana or be removed.
- [ ] "3-tick smoke/adrenaline immunity window" after a protagonist rescue (Arch 4.2) is a hard-coded effect.
- [ ] Crystal brightness = `mana_total / distance` (Arch 3.1) vs "4 rings show `mana_total`".
- [ ] Story 5.4 boss text: "trading blows face-to-face drains `35–50` mana" should be restated in HP/damage terms.
- [ ] Story 5.2 "Preventing Deadlocks on Double-Defeat" still describes a "post-cooldown recovery surge" that frees the protagonist; align with target priority + HP model.
- [ ] Both docs still open with "Source Reference: Original Game Design Document" (no longer authoritative).
- [ ] Arch 1 stack table lists `PointLight2D` / LimboAI; the graybox uses grid raycasts and a hand-written state machine (note "target" vs "current").

---

## 4. Code to-do for the combat demo

### Code now behind the docs (round 3)
- [ ] Peak order: hold instability at 100% during the collapse, apply the reset when it ends; remove the `TIER_0` override (`GameState._recalculate_invariant_and_telemetry` uses `recovery_cooldown > 0`).
- [ ] Enemy HP per type, heroine damage, `alerted_damage_multiplier`, `assassination_damage`; replace fixed `hard_fight_ticks` with HP/damage.
- [ ] Mana cost per heroine attack and per enemy hit (`spend_mana`).
- [ ] Target priority + contact pins for the protagonist, knock-aside, release-for-`TIER_0` rule; `RESCUE_AUTO_TICK` becomes reachable.
- [ ] Molotov rescue (with fire on tiles) and Molotov Game Over at `TIER_0`.
- [ ] Enemy chase to last-seen position (code chases her live cell even out of sight), heroine priority.
- [ ] Follow leash: target a free adjacent cell, pathfind, never teleport (check current regroup code against this).

### Still to build
- [ ] Chase footstep ripples, 1-tick snarl after 6 chase ticks, friendly "Neck-Sense" 1-tile halo.
- [ ] Noise system: walk 1.5-tile, sprint 4-tile ripple, stone/doorbell lures, `STATE_INVESTIGATE_NOISE`.
- [ ] Sprint + `player_stamina`.
- [ ] Peak bloom effect on enemies (question 11). Heroine self-suppression AI (question 10).
- [ ] `AUTONOMOUS_PURGE` AI.
- [ ] Pocket items: stone, restraint trap, motion doorbell, spinning camera.
- [ ] Phase 3 HUD: portrait dock (`ContentGate.get_presented_outfit_tier`), crystal widget, observation controls.
- [ ] Move enemy spawns/patrols out of `StealthSandboxController._setup_sandbox()` into the editor.
- [ ] Re-try the in-editor MCP test run after an editor restart (crashed twice during hot reload).

### Deferred (not for the demo)
Playthrough 2 / NG+, `intimacy_level` progression, save-system changes, character ages, SLG daily loop, Inspector (Phase 4), bosses.
