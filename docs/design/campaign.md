# Campaign, Calendar and Story

The SLG layer is deferred until after the combat demo, but the combat rules are built to feed it.

## Chapters

The base game has three chapters. Day counts are pacing targets, not deadlines. Days keep advancing until the player beats the chapter boss.

| Chapter | Days | Scope | Arc |
|---|---|---|---|
| 1. Our Secret in Okachimachi | ~3–4 | 2–3 flat rooms: patrols, stone lures, the `[Hold Close]` tutorial, outfit tiers, the first crystal hand-off. | Moving in together, her shy personality, the uniform, and her decision to trust him with her crystal. |
| 2. The Deepening Rift | ~5–6 | 5–6 rooms with elevation, traps, contaminated water and a high-HP boss. | Early crystal charging at home; the work-versus-sweep loop. Her boss purge draws the Bureau's attention. |
| 3. The Quarantine Audit | ~15 | A multi-sector complex: the 2-slot carry limit, camera wiring, train events and the Inspector. | The main campaign: slow-burn intimacy, money and gear, and a rival the player can foil or let run. |

**Why Chapter 3 takes about 15 days.** Unlit rooms are expensive. Cones are short, drifters find her, and alerted fights drain her, so she has to retreat after 2–3 rooms. Wall Cameras stay up for the rest of the chapter, though. Over Days 1–12, the player alternates work shifts (cash for gear) with setup runs that carry two cameras each and open shortcuts. By Days 14–15 the route is lit, and both heavy slots go to Molotovs and the charged crystal for the boss.

**Clean-room reward.** If a room is crossed while spending less than 15 mana, its exit seal stays cyan, and on later nights that door offers a free fast-traverse. Spending 15 or more breaks the seal.

**Two playthroughs (deferred).** In Playthrough 1, players who try their best should still fail to protect her completely, in a fair way. In Playthrough 2, full protection comes from understanding the systems, not from memorising levels.

## Consequences (draft)

What happens in the evening is never taken away as a penalty: no lost chapter, save, item or money. The game remembers it instead, as content: her portrait and dialogue the next day, morning and night events, side stories. To a protector that memory is the loss; to a watcher it is what they came for.

Good nights are remembered the same way. She names what he did ("you cleared that trap before I reached it"), and nights without hard escalation build trust (`intimacy_level`, deferred). Every memory is a flag set by a game event in combat, never by a script.

## A day

One SLG tick is 30 minutes.

| Phase | Hours | Ticks |
|---|---|---|
| Morning commute | 07:00–09:00 | 4 |
| Daytime: work shift or recon | 09:00–17:00 | 16 |
| Evening operations: combat, ends at the 21:00 curfew | 17:00–21:00 | 8 |
| Night at home | 21:00–24:00 | 6 |

During evening operations, each combat tick advances the clock by one minute (placeholder), so 17:00–21:00 is 240 combat ticks. A combat tick and an SLG tick are different units: 30 combat ticks make one SLG tick.

Morning and night events change instability (see [mana.md](mana.md) for decay and sleep), so they shape the evening's fight. If the protagonist works late, he arrives at 19:30 (see [heroine.md](heroine.md)). On nights he works overtime, he only sees the crystal's telemetry log, and works out what happened from her state and behaviour when she gets home at 21:30.

Some events key off her outfit tier. At `TIER_2` the morning escort option unlocks, and an unescorted 20:30 train ride becomes risky.

## Saves

The game never overwrites a single autosave in the middle of a run. It keeps `autosave_pre_combat.sav` (written on entering an evening map), `autosave_day_start.sav` (07:00) and `history_day_01..15.sav` (one per morning). That way a player can always rewind out of a money or gear dead end.

A save carries the version of its layout. When the layout changes, the game upgrades an older save one version at a time on load (`GameState.upgrade_save`), so a player's history survives an update. A save from a newer build is refused.

## The Bureau Inspector arc

He is a national Bureau official assigned to her after Chapter 2, with the power to send the protagonist to prison and get her expelled. His gameplay is in [inspector.md](inspector.md).

**Morning trains.** He rides the Yamanote Line with her. Escalation grows over the chapter from brief surface contact (L1) to longer contact at `TIER_2` (L2) to contact under her clothes until she Peaks (L3), which raises her evening instability. Train scenes are capped at L3. In a packed rush-hour car he shields her from other commuters with his back; only the protagonist, on the parallel Keihin-Tohoku train, can see through the glass. Anything beyond L3 happens only in isolated rooms in the evening zone. This keeps him a single villain, so no second rival needs art, and it avoids the plot hole of a public witness.

**Ending.** Clearing the Chapter 3 anomaly earns her public attention. The couple exposes him with camera footage (a single still image is enough), and he loses his post.

## Side stories

**The chipped crystal.** If a crystal throw is intercepted, or he recharges it outdoors where someone can see, a shard falls into contaminated water and the Inspector picks it up. The existing crystal rules carry the rest: touching her with the shard is a contaminated crystal transfer in full (see [mana.md](mana.md)), so it refills her, ends a collapse and frees her from a pin before the instability and `STATUS_AGITATED` land; he recharges the empty shard from her and re-contaminates it in the zone at night. The player breaks the loop by lining a Restraint Trap up on his escape route and flushing him onto it with a lured monster, which frees 5 ticks to take the shard back.

**The forgotten camera.** If the player leaves a Wall Camera behind at the end of Chapter 2, he watches its recording and learns who she is and how her uniform works. Collecting every camera before the Chapter 2 boss run prevents this.
