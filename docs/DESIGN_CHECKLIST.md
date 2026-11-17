# Design Checklist

Open questions and what the combat demo still needs. Rule for every item: outcomes come from game state, not from special-case effects or timers. When an item is built or decided, write the rule into its design doc and delete the item here; git keeps the history.

## Bugs from playtests

Diagnosed from the code, not yet fixed.

1. **Pinned "from two tiles away" while following.** He is at (0,0), she is at (0,1), an enemy is at (0,3). He steps left; she steps into (0,0) and the enemy pins her. Two things combine:
   - *She turns her back.* A step turns her to face it (`Unit.step_to`), so following him away from a chaser points her back straight at it. Any chaser that reaches her while she retreats pins her instead of fighting her.
   - *The chaser's burst step.* A chase costs 80 energy, so it moves 1, 1, 1, 2 tiles over four ticks (`ActionEnergy`). On the 2-tile tick it closes 3 tiles to 1 in one key press. The intent arrows show the next 3 path tiles, not how many it takes this tick, and only in camera light. Decided in stealth.md: three chase speeds on a 120-energy tick, and a chaser he sees marks the tiles it reaches next tick (code to-do below).
   - Still to decide: she keeps facing an alerted enemy she knows about while she follows (see open question 1).
2. **Seen from behind after a self-unpin.** After a self-unpin her facing is not turned toward the attacker until the fight resolves at the end of the tick, so an enemy arriving in that tick sees her back. Fix: on the tick she becomes free from any source, her AI can turn her and Dash, so she can fight the enemy or leap clear at once.

## Open questions

In priority order. Answer each before the matching code is written.

1. **How she knows about a chaser behind her.** The back grab stays, but a single enemy sneaking up on her at near full mana should be rare. A 1.5-tile sense halo like his does little: enemies move before her and contact is immediate, so she only gets a tick to turn when the chaser comes from a back diagonal at 1 tile per tick. A straight approach, or any 2-tile tick, arrives from outside the halo. Options: a halo of about 3.5 tiles (makes back grabs nearly impossible for a free heroine), or she hears chase steps as a noise of 3 to 4 tiles and turns toward them, so back grabs come from her being busy, following him, facing another enemy, or from a quiet enemy type. Decide together with bug 1.
2. **Fight numbers.** Target in combat.md: two enemies are fine, three are poor, four are hopeless. With a 30 HP enemy, 5 damage per tick, 6 mana per hit and a 50% frontal hit, one enemy costs about 15 mana and two (front and side) about 72. Raising `alerted_damage_multiplier` to 0.75 brings two enemies to about 48. Tune in playtests once the hit zones are built.
3. **Surprise damage on a `?` enemy.** combat.md counts an enemy on `?` because of her as aware of her. The other reading: `?` still takes `assassination_damage`, and only `!` is aware. Pick one.
4. **Molotov readability.** Fire on her below `TIER_2` can end the run (the shield and the burn can Peak her inside the fire), and with no bars the player cannot see how close she is. If the pinner stands between her and a wall, no aim spares her. Proposed: the aim preview shows the 3x3 footprint and marks her tile with the outcome (shielded or injured), in place of a tutorial segment.
5. **Noise details.** Does a newer noise replace the one an enemy is investigating (so a stone can pull investigators away from her collapse)? Which other actions make noise: a fight, a Dash landing, a Molotov impact, an unpin burst? During a collapse her scent ring is already 8 tiles, so the bloom's scent pulse may be redundant.
6. **Self-suppression.** Goal: drop the hard cap at 40 instability, and have her AI use it only when there is no clear escape path and she would lose a fight against the enemy on it. To decide: its cost above 40 (today +4 instability per tick), since the cap existed so she could not ruin the player's `[Hold Close]` plan, and how her AI predicts a lost fight (enemy HP, her mana, enemies engaged).
7. **Fire escape coordination.** Several enemies in one fire may all run for the same tile and burn. Their AIs share a `SquadBlackboard` and post their escape tiles on it; the rule for using those posts is still to be designed.
8. **Multi-pin details.** Only special enemy types, or a room trap together with an enemy, can hold her at the same time as another pinner. `pin_instability_per_tick` does not stack; the rate may depend on her stats, the enemy type and a multi-pin rate of its own. To design: which enemies, the rate, and whether ordinary enemies still turn to him while she is held.
9. **Evening clock tuning.** One combat tick is one minute today (campaign.md). Playtest the curfew pressure; two or three combat ticks per minute are the alternatives.
10. **Inspector (Phase 4).** Open: the grab level at `TIER_1`, what triggers each 1-tick harassment freeze, and what his "2.5x drain" is measured against. Also check that his hard pin stays avoidable (pillar 4).
11. **Peak discharge against strong enemies and bosses (pending, out of scope for the normal-area playtest).** Decided: the discharge deals a large amount of damage to every enemy pinning her instead of incapacitating one. Most enemies go down; really strong normal enemies survive it; a boss is not affected at all. To debate: whether a boss freezes for a moment and releases her when she Peaks.

## Code to-do for the combat demo

**Next:**
- Bugs 1–2 above.
- Low cover (stealth.md): remove the crouch key, `is_crouching`, the synchronised crouch, `protagonist_crouch_energy_cost` and `player_vision_crouching_tiles`. `Sight` hides a unit only behind low cover that shares an edge with its tile. Striped cone tiles, the side shields and the crouch pose.
- Speeds (stealth.md): `base_tick_energy_threshold` to 120 and every cost rescaled; a chase speed on `EnemyType` limited to the three values; a chaser's preview of its next tick, read from its `ActionEnergy`.
- `Alt` + a direction turns him in place for one tick (a new action through `CombatSim.perform`).
- Tick order (stealth.md): enemies act before her in `CombatSim.advance_tick`, and an alerted enemy makes contact when it arrives, not in the end-of-tick resolution.
- Her rules (heroine.md): run at 80 energy only when not next to him or coming to free him; no step into a cone she sees; a fight holds her; `heroine_dash_range_tiles` to 4 with a free facing on landing; turning in place costs her a tick.
- Awareness (combat.md, heroine.md): each enemy tracks him and her separately; surprise damage reads "unaware of her", not `PATROL`; alerted allies inherit the caller's target; the target pip on `?` and `!`; her protective Dash-Strike when a chaser's next move reaches him; all-round sight for an enemy holding him, with the cone opening into a circle.
- Hit zones (combat.md): `check_contact` pins only from her back tile; `frontal_hit_mana_multiplier` on hits from her front tile.
- The `[F]` mark (heroine.md): shown on enemies he sees, in light or leaving ripples, within reach of a Dash; her own Dashes also use her cone; the surprise-damage look and the pink-purple Peak warning.
- Crystal (mana.md): hand-off on the 8 tiles around him (`crystal_contact_max_distance_tiles` to 1.5); a charge ends a collapse without the reset, clears the weakened ticks, frees her at any tier at no mana cost with `crystal_unpin_damage` to every pinner, and allows the escape dash on that tick; a contaminated crystal does the same with `contaminated_crystal_unpin_damage`, then adds its instability (`HeroineBody.try_absorb_crystal`, `CombatSim.command_use_crystal`).
- Self-unpin deals `self_unpin_damage` to the attacker (`CombatSim._resolve_heroine_pin`).
- Peak (mana.md): the discharge deals `peak_discharge_damage` to every pinner in place of the incapacitation; `peak_bloom_radius_open_tiles` to 3.5 and `peak_bloom_radius_muffled_tiles` to 2.5.
- Spending to zero (mana.md): drop the rest of her planned actions for the tick once a spend Peaks her.
- He cannot use items while held or down (`UseItemAction.can_apply` does not check `is_protagonist_restrained`).
- A cutaway UI for `EventDirector.event_started` (it auto-finishes today).
- On-screen Play and Fast buttons (keys `P` and `O` for now).
- Molotov (items.md): free aiming within range with a footprint preview (key `2` throws on whoever holds one of them today), and light one tile past the fire.
- Crystal widget (ui.md): remove the distance dimming.

**Still to build:** split Dash and attack (heroine.md); the scripted tutorial beat where she holds a losing fight and he uses the crystal (heroine.md); chase ripples, the snarl pause; the noise system, `STATE_INVESTIGATE_NOISE` and the Peak bloom noise (low priority); a smooth scent ring animation; sprint and stamina; self-suppression (mana.md, open question 6); `AUTONOMOUS_PURGE`; the crystal's sensory call and `STATUS_AGITATED` (mana.md); pocket items; the evening clock; the Phase 3 HUD; moving enemy spawns out of `StealthSandboxController._setup_sandbox()` into the editor.

**Deferred:** Playthrough 2, `intimacy_level`, save-system changes, character ages, the SLG loop, the Inspector, bosses, multi-pin enemies.
