# Events

Events are how story beats, genre scenes and one-off surprises get into the game. Adding one should never mean touching combat code: you add a data file and some art.

Two examples of what they cover:

- The heroine steps on a room trap, and a scene plays for that trap.
- She is pinned during the collapse after a `[Hold Close]` Peak, and a special scene plays instead of the usual pin animation.

## How an event works

An event is a resource (`StoryEvent`, one `.tres` file per event) with five parts:

1. **Trigger.** What it listens for, such as a Peak, a pin starting, a trap tile stepped on, a tick, entering a room, or an SLG phase starting. In combat a trigger is a kind of event in the combat log, or a tick.
2. **Conditions.** A list of checks, all of which must pass, for example "is pinned", "Peak cause is Hold Close", "tier at most `TIER_2`", "a story flag is set", or "day ≥ 3". Conditions only read state, including the logged event that fired the trigger (which trap, which kind of Peak).
3. **Chance and limits.** A probability, a weight against other events on the same trigger, and optionally "once per night", "once per save" or a cooldown in ticks.
4. **Presentation.** A full-screen art cutaway (a still or a sequence), a portrait override, pixel animation or dialogue keys. It also names the `EscalationLevel` and `ConsentContext` it requests, and `ContentGate` decides what is actually shown.
5. **Effects (optional).** A list of changes made only through the existing state API (`add_instability`, `spend_mana`, set a story flag), with their values stored in the event file.

Each condition and each effect is a small resource added to the event's list in the Inspector. A new kind of check or change is one new script in `scripts/story/conditions/` or `scripts/story/effects/`; `StoryEvent` and `StoryDirector` do not change.

Story flags have names (`saw_first_peak`), kept in `GameState.event_flags`. The flags that are set and the once-per-save events that have played are part of the save.

Triggers come from sources. The combat is one (`CombatStorySource`); the calendar and locations (where he stands) come with Phase 5. A source tells the `StoryDirector` autoload what happened (`fire(trigger, context)`). The director collects the events whose conditions and limits pass, rolls each one's chance and picks one by weight. Whoever presents events shows the one it picks, and the combat pauses its tick clock while it is on screen; then its effects apply.

## Rules

- **Events present state; they don't invent outcomes.** A trap scene plays because a trap pinned her under the normal pin rules. The event decides how that looks, not whether it happens. Any effect goes through the same functions gameplay uses, so the mana and Peak rules always hold.
- **Hard escalation stays avoidable.** An L3+ event may only trigger from a state the player could have prevented, such as a re-pin during a collapse.
- **Gated art and text** go under `res://content/gated/` and need an `_L0` fallback, like every encounter (see `docs/tech/content-gating.md`).
- **Skippable.** Any cutaway can be skipped.
- **Don't skip past a choice.** A cutaway should not cover ticks in which the player could still have changed the outcome it shows. This is an authoring rule, not something the code checks.

## Full-screen art in combat

A full-screen cutaway in combat plays only while she is in his sight (his cone, or camera or fire light): the event has the `InHisSightCondition`. An event may add its own conditions, such as him being unspotted or down.

While it plays, the map is frozen. When it ends, its effects set her state and the state of whoever holds her to match how the art ends (for example, the Peak a hold would have reached), and the clock moves on by the ticks the art stands for. The map does not play those ticks; play resumes from the state the effects set.

If she is out of his sight when the event triggers, it still happens, unseen: it does not play and has no effects, the rules run on as usual, and the event is recorded for the replay. It is picked like any other, so an unseen event that wins the pick is not replaced by one he would see. It does not count for its limits (once per save, cooldown): the next time it triggers in his sight, it plays live.

Outside combat there is no sight to check. A scene only he can witness is triggered by where he stands, such as a door he looks through.

Examples: he is down and she is grabbed at `TIER_1` or lower while coming to free him; `[Hold Close]` under the conditions of a specific scene; the Inspector grabs her while he is down; she recharges the crystal, with him or alone while he looks through a door.

## Replay through the crystal

The crystal is charged with her mana and learns what happened to her. Every full-screen event since the last recharge, seen or not, each once (`GameState.replay_events`, saved), becomes viewable at the next recharge (see [mana.md](mana.md)), from the replay entry of the crystal menu (see [ui.md](ui.md)). Viewing a once-per-save event there counts as having seen it: from then on it does not play live. This is the game's gallery, and it gives the player a reason to spend time with her in the SLG part.

The exact presentation format (a cutaway scene, a Dialogue Manager file, or both) will be settled when the first event is built.
