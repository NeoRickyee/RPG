# Game Overview

A tactical stealth RPG with a light life-sim (SLG) layer. The player is a non-magical young man who escorts and supports his girlfriend, a magical girl, through monster quarantine zones at night. Both move on a grid of 1x1 tiles, and time only moves when he acts. The model is Klei's *Invisible, Inc.* and *Mark of the Ninja*: information is fun, ambiguity is frustrating.

## Premise

**The couple.** She is a reserved, dignified honours student at a women's university. He is her working-class high-school sweetheart. They have just moved into their first apartment together in Okachimachi, Tokyo. Because it is their first time living together, she starts out shy, and trust grows through play.

**The Mana-Mimic Uniform.** Her everyday clothes are woven from her usable mana, so she has no transformation costume: entering combat only summons a weapon. As usable mana falls, the outfit shortens, thins and finally dissolves. Her portrait is therefore the mana display, and the game needs only one outfit's worth of art.

**The Resonance Crystal.** She entrusts her crystal to him so he can see that she is safe. His non-magical body insulates its charge, so he carries it as a status readout and as a mana reserve he can give back to her.

**The Quarantine Law.** Her Chapter 2 boss purge shows up on official sensors and the Anomaly Quarantine Bureau registers her. Handing a crystal to a civilian, or bringing one into a zone, means expulsion for her and prison for him. No other magical girl appears in the story, so the player has no baseline for normal Bureau oversight. That makes the Bureau Inspector believable.

## Design pillars

1. **Mechanism over rules.** Outcomes come from game state: `instability_gauge`, outfit tier, mana, HP, action energy and line of sight. Thresholds are `BalanceConfig` values. Avoid scripted timers and one-off effects.
2. **No bars.** Status is shown through the heroine's portrait and the crystal (see [ui.md](ui.md)).
3. **Fail forward.** There is no Game Over screen, with one exception: throwing a Molotov on her while she is collapsed.
4. **Hard escalation is always avoidable.** Surface contact (L1–L2) can happen naturally and sets the stakes. Hard escalation (L3+) must always be preventable through play: cameras, traps, lures, escorts and rescues.
5. **Player intent is free.** Protector, watcher and saboteur are all valid ways to play. Default tuning targets the protector's emotional arc.
6. **Numbers are placeholders.** Every value is tuned in playtests toward "tough but fair". `data/BalanceConfig.gd` holds the current defaults.

## Terminology

The old "Stage N" wording is retired. These are four separate ideas:

| Term | Meaning |
|---|---|
| `outfit_integrity_tier` | `TIER_4_INTACT` to `TIER_0_DEPLETED`. How `mana_current` is presented. |
| `GrabState` | What an active pin depicts: `GRAB_OVER_CLOTHES`, `GRAB_EXPOSED_CONTACT`, `GRAB_HARD_ESCALATION`. Derived live from the outfit tier. |
| `EscalationLevel` | The content level an encounter requests from `ContentGate`, `L0_NONE` to `L5_HARD_ESCALATION_MAX`. L1–L2 is surface contact, L3+ is hard escalation. |
| Peak | An event (`trigger_peak`), not a stage. See [mana.md](mana.md). |
| Collapse | The `recovery_cooldown` after every Peak. |
| Weakened | The few ticks after a collapse when she moves and hits at reduced strength. |
| Hard Fight | Any fight against an alerted (`!`) enemy. It is the normal fight system with a damage penalty, not a separate mode. |
