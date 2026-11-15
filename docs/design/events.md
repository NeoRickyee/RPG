# Events

Events are how story beats, genre scenes and one-off surprises get into the game. Adding one should never mean touching combat code: you add a data file and some art.

Two examples of what they cover:

- The heroine steps on a room trap, and a scene plays for that trap.
- She is pinned during the collapse after a `[Hold Close]` Peak, and a special scene plays instead of the usual pin animation.

## How an event works

An event is a resource (`GameEvent`, one `.tres` file per event) with five parts:

1. **Trigger.** What it listens for, such as a Peak, a pin starting, a trap tile stepped on, a tick, entering a room, or an SLG phase starting. In combat a trigger is a kind of event in the combat log; a signal from `GameState` or `TickManager` can be one too.
2. **Conditions.** A list of checks, all of which must pass, for example "is pinned", "Peak cause is Hold Close", "tier at most `TIER_2`", "a story flag is set", or "day ≥ 3". Conditions only read state, including the logged event that fired the trigger (which trap, which kind of Peak).
3. **Chance and limits.** A probability, a weight against other events on the same trigger, and optionally "once per night", "once per save" or a cooldown in ticks.
4. **Presentation.** A full-screen art cutaway (a still or a sequence), a portrait override, pixel animation or dialogue keys. It also names the `EscalationLevel` and `ConsentContext` it requests, and `ContentGate` decides what is actually shown.
5. **Effects (optional).** A list of changes made only through the existing state API (`add_instability`, `spend_mana`, set a story flag), with their values stored in the event file.

Each condition and each effect is a small resource added to the event's list in the Inspector. A new kind of check or change is one new script in `scripts/events/conditions/` or `scripts/events/effects/`; `GameEvent` and `EventDirector` do not change.

Story flags have names (`saw_first_peak`), kept in `GameState.event_flags`. The flags that are set and the once-per-save events that have played are part of the save.

An `EventDirector` autoload listens to the triggers. When one fires, it collects the events whose conditions pass and picks one by chance and weight. It plays that event's presentation, pausing the tick clock while a cutaway is on screen, and then applies the effects.

## Rules

- **Events present state; they don't invent outcomes.** A trap scene plays because a trap pinned her under the normal pin rules. The event decides how that looks, not whether it happens. Any effect goes through the same functions gameplay uses, so the mana and Peak rules always hold.
- **Hard escalation stays avoidable.** An L3+ event may only trigger from a state the player could have prevented, such as a re-pin during a collapse.
- **Gated art and text** go under `res://content/gated/` and need an `_L0` fallback, like every encounter (see `docs/tech/content-gating.md`).
- **Skippable and repeatable.** Any cutaway can be skipped, and viewed scenes can go into a gallery later.

The exact presentation format (a cutaway scene, a Dialogue Manager file, or both) will be settled when the first event is built.
