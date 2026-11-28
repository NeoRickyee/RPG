# Design Checklist

Open questions and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. When an item is built or decided, write the rule into its design doc and delete the item here; git keeps the history.

## Bugs from playtests

Diagnosed from the code, not yet fixed.

1. **Pinned "from two tiles away" while following.** He is at (0,0), she is at (0,1), an enemy is at (0,3). He steps left; she steps into (0,0) and the enemy pins her. Two things combine:
   - *She turns her back.* A step turns her to face it (`Unit.step_to`), so following him away from a chaser points her back straight at it. Any chaser that reaches her while she retreats pins her instead of fighting her.
   - *The chaser's burst step.* A chase costs 80 of a 120-energy tick, so it moves 1, 2, 1, 2 tiles on successive ticks (`ActionEnergy`). On a 2-tile tick it closes 3 tiles to 1 in one key press. The intent arrows show the next 3 path tiles, not how many it takes this tick, and only in camera light. Decided in stealth.md: a chaser he sees marks the tiles it reaches next tick (code to-do below).
   - Decided in heroine.md: in `PASSIVE_FOLLOW` she keeps following and does not turn by herself. She hears the chaser, so it carries an `[F]` mark once it is in reach, and the strike is the player's call.

## Open questions

In priority order. Answer each before the matching code is written.

1. **Fight numbers.** Target in combat.md: two enemies are fine, three are poor, four are hopeless. With a 25 HP enemy, 5 damage per tick, 6 mana per hit and a 50% frontal hit, one enemy costs about 15 mana and two (front and side) about 72. Raising `alerted_damage_multiplier` to 0.75 brings two enemies to about 48. Tune in playtests.
2. **Self-suppression.** Goal: drop the hard cap at 40 instability, and have her AI use it only when there is no clear escape path and she would lose a fight against the enemy on it. To decide: its cost above 40 (today +4 instability per tick), since the cap existed so she could not ruin the player's `[Hold Close]` plan, and whether "she would lose" is the forecast in heroine.md as it stands.
3. **Fire escape coordination.** Several enemies in one fire may all run for the same tile and burn. Their AIs share a `SquadBlackboard` and post their escape tiles on it; the rule for using those posts is still to be designed. Suggested: the enemy-move resolver (CODE_STRUCTURE_CHECKLIST.md, step 18) treats the fire escape as one more goal, which may answer it.
4. **Multi-pin details.** Only special enemy types can hold her at the same time as another enemy, up to a number set per type (a room trap and an enemy are decided in combat.md). An enemy that cannot join waits next to her (combat.md). The grab tier rates (combat.md) do not stack; with two enemies the rate may depend on her stats, the enemy types and a multi-pin rate of its own. To design: which enemies, how many, and the rate.
5. **Evening clock tuning.** One combat tick is one minute today (campaign.md). Playtest the curfew pressure; two or three combat ticks per minute are the alternatives.
6. **Inspector (Phase 4).** Open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against. Also check that his hard pin stays avoidable (pillar 4).
7. **Peak discharge against bosses (pending, out of scope for the normal-area playtest).** Decided (mana.md): the discharge knocks out every enemy holding her, and a boss takes `peak_discharge_damage` instead. To debate: whether a boss freezes for a moment and releases her when she Peaks.
8. **Shouting enemies.** Some kinds shout on `!` and gather enemies of their own kind within the shout's noise radius. Suggested: the hearers take the caller's target and go to its last known tile by their own path, with no follower state. The exact mechanism is pending.

## Code to-do for the combat demo

**Next:**
- Bugs 1–2 above.
- Low cover (stealth.md): the striped cone tiles for what an enemy's cone cannot see behind cover.
- A chaser's preview of the tiles it reaches on its next tick, read from its `ActionEnergy` (stealth.md).
- Her rules (heroine.md): no step into a cone she sees; a fight holds her; `heroine_dash_range_tiles` to 4 with a free facing on landing; her AI turns her in place (free, once a tick).
- Noise (stealth.md): chase steps she hears (with her record of enemies, CODE_STRUCTURE_CHECKLIST.md step 20), his sprint.
- What she knows and the fight forecast (heroine.md): her record of enemies seen or heard, `unknown_enemy_caution_multiplier`, `fight_mana_reserve`; the Dash out of a fight chooses by the forecast; `HOLD_COVER` turns her to a chaser she sees or hears.
- Room traps (combat.md): the spring noise per kind of trap (with the noise system); his free release from next to her (an `Order`, CODE_STRUCTURE_CHECKLIST.md step 21).
- Awareness (combat.md, heroine.md): the target pip on `?` and `!`; her protective Dash-Strike when a chaser's next move reaches him; an enemy holding him drawn with its cone opened into a circle (it already watches all round).
- The `[F]` mark (heroine.md): shown on enemies he sees, in light or leaving ripples, within reach of a Dash; her own Dashes also use her cone; the surprise-damage look and the pink-purple Peak warning.
- Crystal (mana.md): hand-off on the 8 tiles around him (`crystal_contact_max_distance_tiles` to 1.5); a charge ends a collapse without the reset and clears the weakened ticks; a contaminated crystal transfers its charge too before its instability (`HeroineBody.absorb_crystal`).
- Spending to zero (mana.md): drop the rest of her planned actions for the tick once a spend Peaks her.
- He cannot use items while held or down (`UseItemAction.can_apply` does not check `is_protagonist_restrained`).
- Grab tiers (combat.md): a grab tier on each enemy `Hold`, stepping every `grab_tier_step_ticks` and floored by her tier; grab tier 0 when she is collapsed, kept until her Peak, with no self-unpin; `grab_tier_instability_per_tick` replaces `pin_instability_per_tick`; the reset at the end of the collapse while she stays down (mana.md); `GrabState` and `HeroinePresenter.grab_escalation_level` read the grab tier.
- Full-screen event art in combat (events.md): a cutaway UI for `EventDirector.event_started` (it auto-finishes today) that freezes the map; the sight condition, the effects and the recording land with CODE_STRUCTURE_CHECKLIST.md step 35.
- On-screen Play and Fast buttons (keys `P` and `O` for now).
- Molotov (items.md): free aiming within range with a footprint preview that marks her tile as shielded or injured (key `2` throws on whoever holds one of them today), and light one tile past the fire.
- Crystal widget (ui.md): remove the distance dimming.

**Still to build:** split Dash and attack (heroine.md); the scripted tutorial beat where she holds a losing fight and he uses the crystal (heroine.md); chase ripples, the snarl pause; stones and the Motion Doorbell; shouting enemies (open question 8); a smooth scent ring animation; sprint and stamina; self-suppression (mana.md, open question 2); `AUTONOMOUS_PURGE`; the crystal's sensory call and `STATUS_AGITATED` (mana.md); pocket items; the evening clock; the Phase 3 HUD, with the portrait in and out of his sight and the crystal menu (ui.md); moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor.

**Deferred:** Playthrough 2, the crystal replay (events.md), `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses, multi-pin enemies.
