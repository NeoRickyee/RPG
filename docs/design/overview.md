# Game Overview

A tactical stealth RPG in the NTR genre, with a light life-sim (SLG) layer. NTR stories are built on the fear of losing a partner to someone else. The player is a non-magical young man who escorts and supports his girlfriend, a magical girl, through monster quarantine zones at night. Both move on a grid of 1x1 tiles, and time only moves when he acts. The combat model is Klei's *Invisible, Inc.*

## Design goal

Make the player care about her, then put that bond under a threat he can only partly control.

- **The bond comes first.** Chapter 1 and the SLG days build the relationship before the stakes rise.
- **She stays loyal.** The threat always comes from outside the couple. She resists and is distressed by contact; her feelings for him never drift, in the story, the dialogue or the portrait art.
- **She is strong, he is not.** She holds her own against one or two enemies. Danger comes from places the level makes hard, such as dense rooms and traps. He cannot fight; he scouts, lures, disarms and rescues.
- **Helplessness has a place.** He feels it when he can only hide from an enemy, when she is fighting and he cannot step in, and when he is pinned himself.
- **Protecting her is rewarding.** Tuning and story aim to make most players want to protect her. Steering her out of a 1v3, clearing a trap before she reaches it and keeping her out of hard grabs are the wins the player should feel.
- **Watching is never punished.** Some players come for the genre content. Letting it happen never blocks progress (see consequences in [campaign.md](campaign.md)).

## Fair, not transparent

The rules are clear; the state may be hidden. Mechanics behave the way players expect, and every failure shows why it happened. What the player knows at a given moment is limited on purpose: her vision cone is never drawn, and outside his sight she is hidden (see [heroine.md](heroine.md)). Not knowing where she is creates tension. Not knowing what the rules will do is a bug.

## Premise

**The couple.** She is a reserved, dignified honours student at a women's university. He is her working-class high-school sweetheart. They have just moved into their first apartment together in Okachimachi, Tokyo. Because it is their first time living together, she starts out shy, and trust grows through play.

**The Mana-Mimic Uniform.** Her everyday clothes are woven from her usable mana, so she has no transformation costume: entering combat only summons a weapon. As usable mana falls, the outfit shortens, thins and finally dissolves. Her portrait is therefore the mana display, and the game needs only one outfit's worth of art.

**The Resonance Crystal.** She entrusts her crystal to him so he can see that she is safe. His non-magical body insulates its charge, so he carries it as a status readout and as a mana reserve he can give back to her.

**The Quarantine Law.** Her Chapter 2 boss purge shows up on official sensors and the Anomaly Quarantine Bureau registers her. Handing a crystal to a civilian, or bringing one into a zone, means expulsion for her and prison for him. No other magical girl appears in the story, so the player has no baseline for normal Bureau oversight. That makes the Bureau Inspector believable.

## Design pillars

1. **Mechanism over rules.** Outcomes come from game state: `instability_gauge`, outfit tier, mana, HP, action energy and line of sight. Thresholds are `BalanceConfig` values. Avoid scripted timers and one-off effects; when one seems necessary, raise it first.
2. **No bars.** Status is shown through the heroine's portrait and the crystal (see [ui.md](ui.md)).
3. **Fail forward.** There is no Game Over screen, with one exception: fire from his Molotov reaching her when she has no uniform left (`TIER_0`), whether she was already collapsed or the fire itself Peaked her.
4. **Hard escalation is always avoidable.** Surface contact (L1–L2) can happen naturally and sets the stakes. Hard escalation (L3+) must always be preventable through play: cameras, traps, lures, escorts and rescues. Story beats can be scripted, but a script never decides hard escalation: no cutscene takes that outcome out of the player's hands.
5. **Player intent is free.** Protector, watcher and saboteur are all valid ways to play. Default tuning targets the protector's emotional arc.
6. **Numbers are placeholders.** Every value is tuned in playtests toward "tough but fair". `BalanceConfig` holds the current defaults, in its groups in `scripts/balance/`.

## When the spec is silent

The system docs are the spec. When they don't cover a case, or two rules conflict, choose in this order:

1. Hard escalation stays avoidable, and no script decides it.
2. The protector could have seen it coming and prevented it.
3. The rules are predictable; hidden state is fine.
4. She wins fair fights; danger comes from the level, not from her being weak.
5. Use a mechanism that already exists before adding a new one.

If none of these settles it, ask, and add the answer to the owning doc.
