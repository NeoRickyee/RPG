# Code Structure Checklist

The steps that take the code from where it is to where Phase 4 can be built on it, in the order to do them. Each step says why it is needed, what it buys and what to change. Game rules are not decided here: where a step implements a rule, the rule is in `docs/design/` and its to-do is in [DESIGN_CHECKLIST.md](DESIGN_CHECKLIST.md); this file says how and when it lands in the code.

When a step lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the step. Every step deletes the code it replaces in the same change and ports or deletes that code's tests.

What works and stays: the sim is headless and takes its dependencies through `_init`, views only read it, every unit decides an `Action`, everything that happens is in one `CombatLog`, and the room is shown as it is painted. Also kept as they are: the exact vision polygons and the mask shader, `AStar2D` for paths, JSON saves, the mana math and the energy accumulator.

## The order in short

| Stage | Steps | Why here |
|---|---|---|
| A. Clear the ground | 2 | New code of the shapes the later steps remove is flagged as it is written |
| B. Rule changes that delete or move code | 5–7 | One tick per key press, the new tick order, contact by tile and "move, then attack" change the lines the later steps would otherwise move twice |
| C. Who is in the room | 8–11 | The code assumes two heroes and one kind of enemy; Phase 4 breaks that, and awareness per target, her own record of enemies and traps that hold her already do |
| D. Break up `CombatSim` | 12–15 | Same lines as stage C, so do them back to back. Noise is built here, as a system |
| E. Units, brains and actions | 16–20 | Easier once systems exist; needed for new enemy kinds, the chase preview, the fight forecast and her new rules |
| F. Light | 21–22 | Before the first new light item |
| G. Scene, input and views | 23–28 | Before a second room, the HUD and hold-to-move |
| H. Data and campaign | 29–34 | Independent of each other; before Phase 4 items and Phase 5 |
| I. Folders | 35 | Last, when files have stopped moving |

Stages C and D are the core. A and B are short and make C and D smaller. G and H can be taken in any order once D is done.

## B. Rule changes that delete or move code

These three are design to-dos, placed here because each removes or reorders something the refactors after them would otherwise have to carry.

### 5. One tick per key press, and the 120 tick

**Why.** stealth.md: every key press of his is exactly one tick, a tick adds 120 energy, and speeds are 120, 80 or 60 per tile (1, 1.5 or 2 tiles per tick). Today `CombatSim.perform` loops ticks until his energy is positive, he has an accumulator of his own with a capped grant, and `ActionEnergy.wait_for` ties her next turn to his energy.

**Gain.** `perform` is "apply, then one tick" (or no tick for a free order). His accumulator, `grant_capped` and the loop go. An action's cost for him becomes one yes-or-no (`takes_a_tick`), not a number.

**Do.**
- [ ] `base_tick_energy_threshold` to 120 and every cost rescaled, in `BalanceConfig` and `data/enemies/patrol.tres` (patrol 120, scent drift 240).
- [ ] `EnemyType`: the chase speed is an enum of the three allowed values (120, 80, 60), so a file cannot hold a fourth.
- [ ] Her cost: she walks at 120 and runs at 80 while she is catching up with him (not next to him) or coming to free him. `heroine_move_energy_cost` and `heroine_solo_energy_cost` become `heroine_walk_energy_cost` and `heroine_run_energy_cost`. Her cost then depends on what she is doing, not on her stance; until step 18 gives brains a pace, `Heroine.get_action_energy_cost` asks those two questions.
- [ ] `perform`: replace the loop with one `advance_tick()` when the action takes a tick. Replace `Action.get_energy_cost` with `takes_a_tick`. Delete `ActionEnergy.grant_capped`; `wait_for` becomes `skip_next_turn()`.
- [ ] Her run is 1, 2, 1, 2 tiles on successive ticks, so `Heroine.steps_this_tick`, `1T` and `2T>>` stay. The brake before a second step is replaced by a rule for every step (step 19).
- [ ] To decide when sprint is built: it is two tiles in one tick (60 energy). Suggested: one key press moves him two tiles, so the one-tick rule holds and he still needs no accumulator.
- [ ] The chaser's next-tick preview is step 17; it needs `decide` to be free of side effects first.

### 6. The order inside a tick, and contact by tile

**Why.** stealth.md now fixes the order: he acts, then every enemy, then she does, and enemy sight is checked once at the end. An alerted enemy that ends its move next to its target makes contact at once. Today `advance_tick` runs her before the enemies, and contact for every enemy is one loop in the end-of-tick resolution, after sight. combat.md also changed what contact reads: the tile the enemy stands on relative to her facing (front, side or back), not her cone. Only an arrival on her back tile pins, and a hit from her front tile costs her less. Today `check_contact` asks `world.heroine_sees(enemy.cell)`.

**Gain.** She decides knowing where the enemies ended up, which her new rules need (no step into a cone she sees, the protective Dash-Strike; step 19). Contact has one moment, so "nobody escapes a chaser by moving after it" is true by construction. "Which side of her" is one function, read by contact, by the fight every tick and later by her brain (step 19). Done before stage D, the systems are cut along the final order, not the old one.

**Do.**
- [ ] `advance_tick`: the enemies' turns, then hers.
- [ ] `check_contact(enemy)` runs at the end of that enemy's turn (in `_take_action`), whether or not it stepped. Delete the loop in the resolution.
- [ ] `Unit.side_of(cell) -> Side` (`FRONT`, `SIDE`, `BACK`, or `NONE` for a tile that shares no edge), from its facing. `Grid.is_next_to(a, b)` for the 4 tiles that share an edge, replacing the `manhattan_distance(...) <= 1` checks.
- [ ] `check_contact` pins on `BACK`, or from any side while she is collapsed or a trap holds her, and starts a fight otherwise. It no longer asks her cone. When she is already pinned and the enemy cannot join the hold, contact does nothing and the enemy waits (step 11).
- [ ] The fight exchange reads `side_of` for each enemy every tick and applies `frontal_hit_mana_multiplier` (new in `BalanceConfig`) on `FRONT`. An enemy already fighting her that ends up behind her keeps fighting. An enemy that arrives on a tick lands its hit in that tick's exchange, after her strike; it gets no second attack on its own turn.
- [ ] Fights, fire, scent and sight stay in the end-of-tick resolution, in the order they have.
- [ ] Port the tests that assert the old order, and update the tick order in architecture.md.
- [ ] She moves after the enemies, so she can end her own step next to an alerted enemy. Nothing special happens: she may strike it on that tick (step 7), and its own contact comes on its next turn.

### 7. Turn in place

**Why.** stealth.md: `Alt` + a direction turns him to look that way and takes one tick. A facing otherwise changes with the action that needs it: a step, an attack (which turns the attacker to its target) or a Dash landing. A turn with no action attached takes the tick, for everyone. A unit may attack once on the same tick as its move, after it.

**Gain.** The first action added under the new one-tick rule, which checks that step 5 left adding an action as cheap as it should be. A facing changes in four named places and nowhere else.

**Do.**
- [ ] `TurnAction` (sets the actor's facing, takes a tick), through `CombatSim.perform`. Her brain and the enemies' return the same action, and it is their whole turn.
- [ ] Find every other write to `facing` outside `Unit.step_to`, `TurnAction`, an attack and a Dash landing, and route it through one of the four. The turns an enemy makes today when it pins or starts a fight become the attack's own turn.
- [ ] A unit's turn is one move, then at most one attack: the loop that runs a brain's actions allows exactly that (and for her a Dash on either side of the attack, step 20).
- [ ] Input: four `turn_*` actions, or `Alt` read as a modifier on the move actions. It maps in `StealthSandboxController` for now and moves to `CombatInput` in step 24.

## C. Who is in the room

The largest change in this file. The code is written around `protagonist`, `heroine` and `enemies`. Phase 4 adds the Inspector (a third kind of unit, who can be grabbed himself), 2x2 bosses and traps that hold enemies. Steps 8 to 11 belong together.

### 8. One list of units

**Why.** `WorldView.blockers_for`, `is_occupied`, `RoomView._ensure_pawns` and `CombatEvent.unit_name` each walk the three kinds by hand, and "out of it" is spelled three ways (`Enemy.is_active()`, `Protagonist.is_downed`, `body.is_heroine_collapsed()`).

**Gain.** Occupancy, pawns and log names need no type checks. A new kind of unit is added in one place.

**Do.**
- [ ] `CombatSim.units: Array[Unit]`, the list everything iterates. The two named references stay.
- [ ] `Unit.id` (today only `Enemy.enemy_id`) and `Unit.is_standing()`.
- [ ] Rewrite the four walkers above over `units`.

### 9. A unit occupies cells

**Why.** About ninety places in the sim read a unit's `cell` directly. A 2x2 boss cannot be expressed.

**Gain.** Nothing changes for today's units; a boss overrides one method.

**Do.**
- [ ] `Unit.get_cells()` (one cell by default).
- [ ] Occupancy, contact (adjacency), fire and the pawn's footprint ask it. Paths still start from `cell`, its anchor.

### 10. A pin is a record of who holds whom, and `PinSystem` owns its rules

**Why.** `PinSystem` keeps one set of fields for her and another for him, and every caller picks a set (`MolotovItem.default_target`, `_release_pinners_in_fire`, `EnemyPawn._pose_offset` each have both branches). The rules about pins are not in it at all: starting, resolving and releasing are six functions in `CombatSim`. Bug 2 in DESIGN_CHECKLIST.md is a symptom: her reaction after breaking free is called from two of the ways a pin ends and missing from the others. The rules have also moved past one pinner: the Peak discharge and the crystal's burst each damage every enemy holding her, a strong enemy survives the discharge and keeps holding her, and special enemy types or a trap can hold her together with another pinner (mana.md, combat.md).

**Gain.** One path by which any hold ends, so "she may turn and dash on the tick she is freed, whatever freed her" is one call. "Every enemy holding her" is a loop over a list that has one entry today. A monster grabbing the Inspector, a Restraint Trap holding an enemy and a boss pin need no new fields.

**Do.**
- [ ] `Hold` (`holder: Unit` or null, `held: Unit`, `trap_id`, `ticks`) and a list of them. Questions take a unit: `holds_on(unit)`, `held_by(unit)`, `is_held(unit)`. Nothing assumes one hold per unit. `can_join(enemy, held)` is the one place that says whether another holder fits: never for an ordinary kind today, and by a number on `EnemyType` when multi-pin kinds are built.
- [ ] Move into `PinSystem`: `_pin_heroine`, `_resolve_heroine_pin`, `_release_protagonist`, `_release_pinners_in_fire`, `_tick_heroine_pin`, `try_self_unpin_now`. It takes the sim in `_init` and has a `tick()`.
- [ ] One `release(hold, resolution)`. Once a unit has no hold left on it, its brain is asked once for a reaction (today `_escape_dash`, after a self-unpin only). This fixes bug 2.
- [ ] One `burst(held, damage)`: `damage_enemy` on every holder. The Peak calls it with `peak_discharge_damage`, the self-unpin with `self_unpin_damage`, the crystal with `crystal_unpin_damage` or `contaminated_crystal_unpin_damage`. A holder that drops releases its hold; one that survives a Peak keeps it. The Peak no longer calls `attacker.incapacitate()` itself.
- [ ] A trap's hold has no holder and reads its numbers from the kind of trap: a duration after which it releases itself, an instability rate, and no self-unpin. "Can she break free" is asked of the holds on her, not of her tier alone. His release is a free `Order` (step 20), valid while he is next to her. While a trap holds her, contact pins from any side, the same branch as a collapse. The enemy's hold is its own entry in the list and outlasts the trap's. Undecided: what a Peak does to a trap's hold; `burst` finds no holder, so as written it stays.
- [ ] The crystal's release is its own `Resolution` (`CRYSTAL`): any tier, no mana, every hold on her including a trap's.
- [ ] The instability a pin adds per tick is asked of `PinSystem` once per tick for all holds on her, so it does not stack. The rate rule for several holds is open question 5.
- [ ] `HeroineBody` no longer reads the pin state through a weak reference; see step 32.

### 11. Every unit keeps a record of who it knows about

**Why.** `Enemy` has `last_seen_heroine_cell` and `last_seen_protagonist_cell`, `alert_on(cell, target_is_heroine: bool)`, `ChaseTarget { HEROINE, PROTAGONIST }` and `VisionResult.target_is_heroine`. stealth.md already lists the Inspector as a third target. combat.md now also needs awareness per target: an enemy chasing him is unaware of her, she can surprise it for `assassination_damage`, and alerted allies learn about the caller's target only. Today one `state` covers both, and `is_alerted()` decides the surprise damage (`FightSystem`) and the Dash-Strike target (`CompanionController`).

**Gain.** "Aware of her" is one question asked of the enemy, not a reading of its state. Target priority is one ordered rule over what an enemy knows, which is where the Inspector's "goes only for her" and a boss's own priority plug in. She gets the same record of enemies, which lets her act on a chaser she has only heard and keeps her forecast to what she knows.

**Do.**
- [ ] `Enemy.awareness: Dictionary[Unit, Awareness]`, where an `Awareness` is a level (`?` or `!`) and the last tile it saw that unit on. `is_aware_of(unit)`, `alert_on(target, cell)`, `select_chase_target() -> Unit`, `VisionResult.target: Unit`. `state` keeps what the enemy is doing; the views read its target for the pip.
- [ ] Surprise damage asks `is_aware_of(heroine)`, and nothing else does: combat.md makes it the only thing her attack's damage depends on. `is_alerted()` stays for "is chasing someone". Whether `?` counts as aware (open question 2) is decided inside `is_aware_of` and nowhere else.
- [ ] `_broadcast_alert(source, target)` gives allies that target only. `is_protagonist_spotted` passes a unit.
- [ ] `select_chase_target` follows the five rules of combat.md, among them the enemy that waits: she is pinned, `PinSystem.can_join` (step 10) says no, so it stands next to her and faces her, looks toward the last tile it saw him on until it sees that tile empty, and chases him if it sees him. This is a choice over the record, not a new state.
- [ ] The record belongs to `Unit`, not `Enemy`: she keeps one for every enemy she has seen or heard. An entry says how she knows (seen or heard). A heard enemy has a tile and no known type, and becomes a seen one when it enters her cone. Her brain, the fight forecast (step 19) and her own Dashes read only this record, never the enemy list.

## D. Break up `CombatSim`

`CombatSim` is 711 lines: the tick order, contact, pins, fights, fire damage, traps, fog pings, the player's sight, the tick mode, seven `command_*` wrappers and two dash helpers. The answer to "where is that rule" is always "in `CombatSim`, somewhere".

### 12. Systems own their rules

**Why.** `FightSystem` and `FireSystem` are called systems but only keep records, as `PinSystem` did before step 10. Noise, which stealth.md now puts in the demo, Restraint Traps and boss arena switches would each add another block to `CombatSim`.

**Gain.** `CombatSim` is the unit list, `perform`, `move_unit` and `advance_tick` as a list of about ten calls in the documented order. A new mechanic is a new system and one line in that list.

**Do.**
- [ ] `FightSystem`: `start_fight`, `leave_fight`, `break_off_fights`, `_end_fight`, `_resolve_fights`, `_engage_protagonist_holder`.
- [ ] `FightSystem.strike(enemy)` is her one attack: `heroine_attack_damage` or `assassination_damage` by whether the enemy is aware of her, times the weakened multiplier. The fight exchange, an ambush and a Dash-Strike all call it, at most once a tick between them.
- [ ] `FireSystem`: `ignite`, `_burn_fires`.
- [ ] `TrapSystem` (new): `RoomTrap`, `add_room_trap`, `_spring_trap_under_heroine`. Restraint Traps will share it. What differs per kind of trap (its duration, its instability per tick, the radius of its spring noise) is a `TrapType` resource (`@tool`, like `EnemyType`), and the basic trap is one file. Springing emits the noise and starts the hold (step 10).
- [ ] `DetectionSystem` (new): `_emit_scent_pulse`, `_evaluate_enemy_vision`, `_broadcast_alert`, `check_contact`.
- [ ] `NoiseSystem` (new): a `Noise` is a tile, a radius, a lifetime in ticks and a kind, and `emit(noise)` is the one way to make one. The sources and radii are the table in stealth.md; each radius is read from where that source's numbers live (`BalanceConfig`, the item, the kind of trap). The kind says who hears it: chase steps reach her record (step 11) and no enemy; the rest reach enemies, and the newest replaces the one an enemy is investigating. `STATE_INVESTIGATE_NOISE` is a goal in the enemy's brain that ends like a last-seen tile. Stones and the Doorbell are two more `emit` calls when those items are built.
- [ ] `FightSystem` exposes what one hit costs her and what one strike deals as functions of the units and tiles involved, with no side effects, so the forecast in step 19 calls the real rules.
- [ ] Each takes the sim in `_init` and has a `tick()`. `damage_enemy` and `move_unit` stay on the sim as the one way to do each.

### 13. Move "what the player sees" out

**Why.** `get_player_cone_polygon`, `get_player_halo_polygon`, `get_player_seen_cells`, `is_cell_visible_to_player`, `is_enemy_visible_to_player`, `is_enemy_detected_by_player`, `fog_pings` and `has_fog_ping_at` are one topic, fog of war, with one cache.

**Gain.** One class to read for "why can I see that". It is the home for the Inspector's tracker blip and the camera tag, and the source for step 26.

**Do.**
- [ ] `PlayerSight`, held as `sim.player_sight`. Views and `VisionMask` call it.

### 14. Move the tick mode out

**Why.** `TickMode`, `_update_tick_mode`, `is_protagonist_spotted` and `tick_mode_changed` are presentation ("the encounter fills the screen"); the file says so. `TickManager` re-emits the signal and nothing listens.

**Gain.** The sim holds no presentation state. `PinSystem.changed` loses its only listener and goes too.

**Do.**
- [ ] A question the view asks, `ObservationMode.is_active(sim)`. Delete the stored mode and both signals.

### 15. Everything that changes is logged where it changes

**Why.** Two gaps in the log. Brains change `enemy.state` silently, so `CombatSim` keeps `_logged_states` and calls `_log_awareness_changes()` in three places to find out afterwards. Orders (stance, `[Hold Close]`) change state with no event, so the controller calls `room.refresh()` by hand after every key.

**Gain.** The log is complete, which lets the view follow one signal (step 27) and hold-to-move read its stop conditions from events (step 25).

**Do.**
- [ ] `Enemy.set_state()` reports the change into the log the sim hands it in `add_enemy` (as it already hands over the blackboard). Delete `_logged_states` and the three calls.
- [ ] Events for a stance change, `[Hold Close]` on and off, and a turn. `perform` emits `changed` when it ends no tick.

## E. Units, brains and actions

### 16. Sight calls take a viewer

**Why.** `Sight.is_cell_in_cone(map, cell, facing, target, range, angle)` is six positional arguments in five places, and the range comes from three sources (`type.vision_tiles`, `Heroine.get_vision_range`, `sim.get_player_cone_polygon`).

**Gain.** A sight check reads as one sentence, and a unit's eyes are defined once.

**Do.**
- [ ] `Viewer` (origin, facing, range, angle) and `Unit.get_viewer(balance)`.
- [ ] `Sight.sees(map, viewer, target_cell)`, `Sight.cells(map, viewer)`, `Sight.shape(map, viewer, into_blockers)`.
- [ ] The angle belongs to the viewer, which is how an enemy holding him sees all around (stealth.md): its viewer is 360° while it has a `Hold` on him. Today `WorldView.get_enemy_vision_cells` leaves a holder out altogether; with this it is drawn and checked like any other cone.

### 17. Deciding changes nothing

**Why.** `PatrolEnemy.decide_goal` advances the waypoint and drops the scent trail while deciding (there is a second function named `_goal_without_side_effects` so the preview can ask safely), and `CompanionController.decide` increments `heroine.steps_this_tick`. stealth.md now asks for a preview of where a chaser will be after its next tick, and heroine.md has her act on the same answer: she Dash-Strikes a chaser that will reach him on its next move. Both mean running an enemy's decision ahead of time.

**Gain.** A preview, a test or a debugger can call `decide` freely. The drawn preview and her protective Dash read one answer, so what the player is shown is what she reacts to.

**Do.**
- [ ] Move those changes into the action's `apply` or the arrival hook (`step_to`). Delete `_goal_without_side_effects`.
- [ ] `WorldView.cells_reached_next_tick(enemy)`: `energy.actions_after_grant` steps of its real decision. Drawn for chasers he can see (step 26) and read by her brain (step 19), where the forecast also uses it for the tick each enemy arrives.

### 18. Every AI unit has a brain; a kind of enemy is data

**Why.** `Heroine` has a `brain`. `PatrolEnemy` is instead a 220-line subclass mixing behaviour (`decide`), senses (`evaluate_vision`, `receive_mana_scent_pulse`) and its route, and `EnemyType.behaviour` is a `Script` that must accept `(id, cell, facing, waypoints, type)`. The Brute, the Inspector and the bosses each differ from a patrol in one of those three parts, not in all of them.

**Gain.** New kinds mix parts instead of copying the subclass. A brain object is also the slot a LimboAI tree fits into (planned for the Inspector and bosses; check first that its trees can be stepped from a `RefCounted` sim).

**Do.**
- [ ] `Brain` with `decide(unit, world) -> Action` and `pace(unit, world) -> int` (the energy per action; this is where her run at 80 lives).
- [ ] `PatrolEnemy` becomes `PatrolBrain` plus a `Senses` object (sight, scent, hearing); `Enemy` keeps HP, state and memory. She has senses of the same shape: her cone, and hearing for chase steps.
- [ ] `EnemyType` names the brain and the senses. `create` no longer depends on a constructor signature.
- [ ] Two things combat.md leaves to the kind of enemy are data on `EnemyType`, read by the brain: whether a fight holds it in place (every kind but bosses), and whether it paths to her back tile or takes the shortest route (special kinds only). The fight forecast (step 19) reads the same two.

### 19. `CompanionController` is her brain only

**Why.** Half of it is rule checks that actions reach through two hops (`sim.companion.can_hold_close(sim.world)`): `can_toggle_stance`, `can_hold_close`, `joins_protagonist_step`, `can_dash_now`, `can_dash_to`, `pay_for_dash`. The last one spends mana through `WorldView`, which is documented as changing nothing. heroine.md meanwhile gives the brain itself more to decide: no step into a cone she sees, a protective Dash-Strike, what a chaser behind her changes in each stance, and when to Dash out of a fight, which she judges by rolling the fight forward. All three Dashes choose where to land and which way to face, and only the escape dash has that scoring today (`plan_escape_dash`).

**Gain.** A rule is in the action it belongs to, and `WorldView` is read-only in fact. The brain is only decisions, and "is this a better place to stand" is written once.

**Do.**
- [ ] `HoldCloseAction.can_apply` holds the cover rule, `ToggleStanceAction` the sight rule, `MoveAction` the swap-and-follow rule and "a fight holds her", and a `DashAction` holds range, cost and cooldown.
- [ ] The controller keeps `decide`, the follow step and the Dash plans.
- [ ] `StandScore`: one scoring of a tile and a facing. It counts the enemies that can reach her there, whether any of them can step onto her back tile, and whether the enemy she fights is on her front tile (`Unit.side_of`, step 6). The escape dash, the Dash out of a fight (only to a tile that scores better than where she stands) and the protective landing all pick by it. The weights are in `BalanceConfig`.
- [ ] `FightForecast`: rolls a fight forward tick by tick from a tile and a facing, with the functions of step 12, over the enemies in her awareness record (step 11) that are after her or inside the fight's noise radius, each joining on the tick it can arrive. It ends in one of three results: every enemy down (with the mana she has left), mana below a reserve in `BalanceConfig`, or an enemy on her back tile. `StandScore` reads it, so the Dash out of a fight is "staying ends badly and a tile in reach ends better". It is run again each tick with what she knows then.
- [ ] An enemy she has only heard enters the forecast with the default enemy numbers times `unknown_enemy_caution_multiplier`, at the fastest chase speed.
- [ ] The forecast never refuses an order: she obeys `[F]` whatever it says. It feeds her own choices and the look of the mark (step 26).
- [ ] What a known chaser behind her changes, by stance: in `PASSIVE_FOLLOW` nothing (she keeps following, and the `[F]` mark on the chaser is the player's answer); in `HOLD_COVER` she holds her tile and turns to it; in `AUTONOMOUS_PURGE` her brain decides. Her ambush from cover is a step and an attack on one tick (step 7).
- [ ] Her turn stops when a spend Peaks her: whatever else she planned for the tick is dropped and costs nothing (mana.md, "Spending to zero"). The loop that runs her actions checks what `spend_mana` returns (step 32).
- [ ] The follow step refuses a tile inside a cone she sees, for every step. This replaces the `step_index` brake in `plan_follow_step`.
- [ ] The protective Dash-Strike is the first thing `decide` checks, in every stance: a chaser whose next tick reaches him (step 17) and that she could Dash-Strike (step 20).

### 20. Orders, actions, and one validity rule

**Why.** `DashStrikeAction`, `ToggleStanceAction` and `HoldCloseAction` run with the protagonist as `actor` and act on the heroine. `can_apply` is checked for the player only; a brain's action is applied unchecked. heroine.md now splits the Dash from the attack: she can do one of each on a tick, in either order, and the Dash-Strike is the first order. It has four users of "could she Dash-Strike this enemy": the player's `[F]`, the mark on every enemy she could strike, her protective Dash and later `AUTONOMOUS_PURGE`. The answer is no longer "unaware, lit, in range" but "detected, and within reach of a Dash". Today `DashStrikeAction` is one action that picks the first valid target itself and refuses an aware one.

**Gain.** The player's `[F]` and her own AI use the same Dash and the same attack, and hit-and-run (attack, then Dash) is those two actions in the other order. An action that is not possible is refused the same way for everyone.

**Do.**
- [ ] `Order`: what the player does that takes no tick (her stance, hold, a dash target, freeing her from a trap he stands next to). Free, logged, applied through `perform`.
- [ ] `DashAction(to_cell, facing)` and `AttackAction(target)` are two `Action`s her unit performs, from an order or from her brain. She lands facing any way she likes, on any tile a straight run allows, lit or not. `heroine_dash_range_tiles` to 4. Delete `DashStrikeAction`.
- [ ] Her turn may hold one move (a step or a Dash) and one attack, and `AttackAction` turns her to its target. The `[F]` order is Dash, then attack. Attack first is allowed only before a Dash, and only her brain plans it.
- [ ] `can_dash_strike(enemy, for_player)` is one function, asked by all four users: the enemy is detected and a Dash can land next to it. Detected is `PlayerSight.is_detected(enemy)` (step 13: he sees it, it stands in light, or it leaves chase ripples); for a Dash she chooses herself, her own cone counts too. Awareness is not part of it: it only decides the damage (step 12).
- [ ] A mana cost never refuses an action while `mana_current` is above 0 (mana.md, "Spending to zero"). `would_peak(cost)` is a question on her body, which the `[F]` mark reads for its warning.
- [ ] `can_apply` is checked for every actor in one place; a refused AI action is a wait.

## F. Light

### 21. Light is its own system

**Why.** `SimGridMap` holds the wall cameras, their lit cells and a copy of `vision_tile_min_coverage`. `WorldView.is_cell_lit` adds fire. `VisionMask` separately collects his cone, his halo, cameras and fire. Three places know the list of things that give light, and items.md and bosses.md add three more: placed Wall Cameras, the Spinning Camera's ten-tick cone and arena floodlights.

**Gain.** A new light is a `LightSource`. The map goes back to tiles and paths: the copied number and the sight cache kept on the map for the cameras' sake both go.

**Do.**
- [ ] `LightSystem` holding `LightSource`s (a shape, an optional lifetime, an owner), answering `is_lit(cell)` and `get_shapes()`.
- [ ] A fire registers a source one tile wider than its burning cells (items.md), so light is no longer "the cells that burn"; cameras are sources; a thrown light is a source that expires.
- [ ] `VisionMask` draws `get_shapes()` plus `PlayerSight`.
- [ ] `Sight` takes the coverage threshold as an argument, and owns its shape cache per map.

### 22. Wall cameras are placed like everything else

**Why.** Enemies, traps and starts are marker nodes; cameras are an `Array[Vector2i]` typed into the Inspector (`RoomView.wall_camera_cells`), and the two authoring docs disagree about which node it is on.

**Gain.** A camera is seen and dragged in the editor, with its facing and cone.

**Do.**
- [ ] `WallCameraMarker` (facing, radius, cone), read in `RoomLoader`. Fix both authoring docs.

## G. Scene, input and views

### 23. A combat scene that loads a room

**Why.** `StealthSandbox.tscn` is the room, the encounter, the camera and the HUD in one file, and `StealthSandboxController` finds autoloads by name and binds the sim to `TickManager`, `EventDirector`, the room, the camera and the HUD one by one. Chapters need many rooms.

**Gain.** A second room is a new scene file and nothing else. The sandbox is the combat scene opened with a test room.

**Do.**
- [ ] Each room is its own scene under `scenes/rooms/` (tiles, props, encounters, camera markers).
- [ ] `CombatScene` takes a room and an encounter, creates the sim, and owns everything that follows one combat.
- [ ] `TickManager` becomes a child of it instead of an autoload: it holds no state, matters only during a combat, and tests already create their own. `bind_sim` and `reset_tick_manager` go.

### 24. Input in one place

**Why.** Input is an `if` chain in the sandbox controller, and `CombatSim` has seven `command_*` wrappers, six of which are `perform(XAction.new())`. The seventh, `command_move`, hides a rule (a direction key while he is held passes a tick) that is input policy.

**Gain.** One table says which key does what. The sim's public surface is `perform`.

**Do.**
- [ ] `CombatInput` node: a table from input action to `Action` or `Order`, the held-passes-a-tick rule, and "moving stops auto-play".
- [ ] Delete the `command_*` wrappers; tests call `sim.perform(...)`.
- [ ] The scene keeps the debug toggles.

### 25. Hold to move

A feature, not a refactor: holding a direction key keeps him walking. It is a convenience and does not change how long a step takes. The plan is a draft to agree on before any code.

**Why.** Crossing a room is one key press per tile.

**Gain.** Comfortable movement with no change to any rule: each repeat is the same input as a tap, one `MoveAction` through `perform`, and the sim does not know the key is held.

**What the player gets.** The first press steps at once. If the key stays down for `move_repeat_delay_sec` he steps again, then every `move_repeat_interval_sec` until release. The key pressed last wins, and releasing it falls back to an earlier key still down, so rolling from `W` to `D` turns a corner without a pause.

**It stops by itself** when:
- he is held or down (a direction key then passes a tick, and a held key must not fast-forward his own pin);
- the combat is over, or a cutaway has paused the clock;
- something the player should react to happened on the last tick: an enemy he can see went to `?` or `!`, she was pinned, he was grabbed, she Peaked. The key must be pressed again. Only what the player can see or already knows may stop him, or the stop itself becomes free radar.

**Do.**
- [ ] `MoveRepeater`, a small headless class: `press(dir)`, `release(dir)`, `cancel()`, and `advance(delta) -> Vector2i`, the step due now or zero. It knows nothing about the sim.
- [ ] `CombatInput` feeds it from input and calls `advance` each frame.
- [ ] The stop list is one function that reads the tick's events and names the kinds that stop him (it relies on step 15 for a complete log and step 13 for "he can see").
- [ ] `move_repeat_delay_sec` and `move_repeat_interval_sec` in `BalanceConfig`, next to the auto-play intervals.
- [ ] Tests (`tests/test_move_repeater.gd`): a tap gives no repeat; a hold repeats after the delay, then at the interval; a long frame gives one step, not a burst; the last key wins and release falls back; `cancel` needs a fresh press. One test at the input level that a visible enemy raising `?` stops the walk and an unseen one does not.
- [ ] Write the rule into the Time section of stealth.md.

**To decide.**
- [ ] The pace. A pawn slides for 0.12 s, so the interval cannot be shorter. Suggested: delay 0.25 s, interval 0.18 s (about 5.5 tiles per second).
- [ ] A blocked step. Keep trying while the key is down, so he walks on when a patrol clears the door, or stop and ask for a fresh press. Suggested: keep trying; a refused step costs no time.
- [ ] Whether the stop list is right, and whether a scent pickup (`~` on a visible enemy) belongs on it.
- [ ] Whether held `Space` should use the same repeater instead of its own timer in `TickManager`.
- [ ] Whether `Alt` + a held direction repeats (suggested: no; a turn is a single decision).

### 26. One snapshot of what the player knows

**Why.** `RoomOverlay.refresh` works out which enemies are visible, their cones, intent paths, her next steps and the dash target. `HeroinePawn` then reads `overlay.heroine_intent_cells`, the wall cutaway reads `overlay.get_intent_waypoints()`, and `RoomView.get_known_cells` works out the visible enemies again. The new rules add more of the same: striped cone tiles and side shields for low cover, a target pip beside `?` and `!`, an `[F]` mark on every enemy she could strike (not one target) in one of three looks, and the circle of an enemy holding him.

**Gain.** Views stop depending on each other, the snapshot is testable without a scene, and the Phase 3 HUD reads the same data as the room.

**Do.**
- [ ] `TacticalReadout`, built once per refresh from `PlayerSight`: visible enemies with their cones (or circles) and who each is after, watched tiles, the tiles in each cone that low cover hides (striped), his covered sides (shields), intent paths, the chase preview and chase ripples, her next steps, the enemies she could Dash-Strike with the look of each mark (a normal hit, surprise damage, or a Dash that would Peak her), known cells.
- [ ] The overlay, pawns, cutaway and HUD take it as their only input.

### 27. `RoomView` in three parts, refreshed on change

**Why.** `RoomView` (347 lines) builds the room from painted nodes, owns the pawns, plays events and computes the cutaway. It is refreshed by hand after every key, and `SandboxHud`, `RoomOverlay`, `FloorMarks` and `WallCameraView` redraw every frame whether or not anything changed.

**Gain.** Each part is readable alone, and a view that did not change does no work.

**Do.**
- [ ] `RoomBuilder` (the one-time build), `Cutaway` (lobes and prop fades), and `RoomView` as the node that holds them and reacts to ticks. `_play_event` becomes a table from event class to method.
- [ ] The view refreshes on `tick_completed` and on `changed` (step 15). Delete the manual `room.refresh()`.
- [ ] Ripples and pulses run from the shader's `TIME` or an `AnimationPlayer`, not `_process`.

### 28. Pixel helpers and the screen layout

**Why.** `const TILE: float = Grid.TILE_PX` is redeclared in five files and `_cell_center` and `_cell_rect` are written out in three. The size of the tactical view is written twice (`RoomCamera.VIEW_SIZE_PX`, `SandboxHud.DOCK_RECT`).

**Gain.** One place for cell-to-pixel maths, and a layout that follows the window.

**Do.**
- [ ] `Grid.cell_center_px(cell)` and `Grid.cell_rect_px(cell)`.
- [ ] With the Phase 3 HUD: the room in a `SubViewportContainer` beside a `Control` dock with a `Theme`, so neither constant exists.

## H. Data and campaign

### 29. An item's numbers live in its file

**Why.** A new item today is a script, a `.tres`, a line in `Items.ALL` and a group of fields in `BalanceConfig`. items.md specifies five more.

**Gain.** A new item is a script and a file, as `Item.gd` already claims.

**Do.**
- [ ] Move `molotov_*` and `crystal_*` onto `MolotovItem` and `CrystalItem` as `@export`s, the new `crystal_unpin_damage` and `contaminated_crystal_unpin_damage` among them. `BalanceConfig` keeps what is global.
- [ ] The crystal transfer is one function of a charge, whether it is contaminated, and her: refill, end the collapse, release every hold with the burst, then the contamination. `CrystalItem` calls it with his charge. The Inspector's shard (campaign.md) calls the same function, so it must not read his inventory or assume he is the giver.

### 30. One way to find content

**Why.** Events are found by scanning `data/events/`, items are `static var`s loaded one by one, and enemy types are a `const preload`. Each explains its own load-order workaround.

**Gain.** Adding a file is enough for it to exist in the game and in saves.

**Do.**
- [ ] A `Catalog` that scans a folder and indexes by id, used for all three. Named constants stay only where code needs a specific one.

### 31. Group `BalanceConfig`

**Why.** About 100 flat fields whose names carry the group (`peak_*`, `aura_*`). Every system receives all of them.

**Gain.** A system takes only its own group, and a test swaps one group.

**Do.**
- [ ] After step 29, split what is left into sub-resources: `balance.mana`, `balance.vision`, `balance.noise`, `balance.pace`, `balance.calendar`.

### 32. `HeroineBody` is what lasts; a fight adds the rest

**Why.** Its 413 lines hold the mana model (kept across days, saved) together with per-combat condition (`recovery_cooldown`, `weakened_ticks`, `heroine_dash_cd`, `is_holding_close`), and it reaches back into the combat through two weak references to ask whether she is pinned and to write to the log.

**Gain.** SLG events can use her body without a combat. A save stores only what lasts. The weak references go.

**Do.**
- [ ] `HeroineBody`: mana, instability, tier and Peak. `CombatCondition`: the rest, created by the sim per encounter and told the pin state (`tick(is_pinned)`).
- [ ] `try_absorb_crystal` splits along the same line: the body takes the charge, the condition ends the collapse without the Peak reset and clears the weakened ticks, and `PinSystem` releases her (step 10).
- [ ] Drop the type name from members (`is_collapsed()`, `damage_multiplier()`), and `spend_mana` returns whether it caused a Peak, replacing the `peak_count` comparison.

### 33. Split `GameState`

**Why.** It is the calendar, the campaign's variables, the balance holder and the save files (paths, versions, upgrades, atomic writes). Phase 5 grows all four.

**Gain.** Each part can be read and tested alone, and `SimTest` no longer builds an autoload to get a balance.

**Do.**
- [ ] `Calendar` and `SaveStore` as plain classes it owns. `SaveStore` saves anything with `to_save_dictionary` and keeps upgrade steps as a list of callables, not `call("_upgrade_save_from_v%d")`.
- [ ] `SimTest` takes a `BalanceConfig` and a `HeroineBody` directly.

### 34. Story events: a new name and separate sources

**Why.** Two things are called events. `CombatEvent` is a log entry; `GameEvent` is a story beat; they meet in `EventDirector._on_event_logged(event)`, which fires an event whose context holds an event. The director also reads the combat log itself, so a trigger outside combat (an SLG phase, entering a room) has no way in.

**Gain.** The two can be told apart on sight, and Phase 5 adds a source without touching the picker.

**Do.**
- [ ] Rename the story side: `StoryEvent`, `StoryCondition`, `StoryEffect`, `StoryDirector`, in `scripts/story/`.
- [ ] The director keeps picking, chance and limits. Small sources call `fire(trigger, context)`: `CombatStorySource` today, a calendar source in Phase 5.
- [ ] The cutaway presentation is Dialogue Manager 3's job when it is added; the director only picks.

## I. Folders

### 35. Sort the folders

**Why.** `scripts/sim/` has nineteen files flat beside three subfolders. Resource scripts are in `data/` (`BalanceConfig.gd`, `EnemyType.gd`, `GameEvent.gd`) or under `scripts/` (`Item.gd`, the conditions) with no rule. `scenes/combat/` holds one scene and over twenty scripts.

**Gain.** A file's folder says what it is. Done last because every step above moves or renames files.

**Do.**
- [ ] `scripts/sim/`: `units/`, `systems/`, `map/`, with the existing `actions/`, `events/`, `items/`.
- [ ] `data/` holds `.tres` and `.csv` only; resource scripts go under `scripts/`.
- [ ] `scenes/combat/` (the scene and its nodes), `scenes/rooms/` (rooms, `props/`, `walls/`), `scripts/view/` for classes that are not scenes.

## Waiting for their feature

Not steps: each lands with the feature that needs it.

- **Targeting.** Hotkeys aim an item with `Item.default_target`. items.md now has him aim the Molotov at any tile in range that is not a wall, a pillar or a full-height prop, with a preview of the 3x3 footprint. That is an aim mode in `CombatInput` (after step 24) that asks the item `can_target(sim, cell)` and `get_area(sim, cell)`, and a footprint in the readout (step 26); `default_target` goes. The readout also says what the fire would do to her tile (shielded or injured), which is a question the item answers without throwing.
- **Several pinners at once.** Deferred with the enemy types that do it. Step 10's list of holds and `can_join` are what they need; the per-tick rate is open question 5.
- **Shouting enemies.** Open question 9. If it lands as suggested, a shout is `_broadcast_alert` (step 11) over a noise radius to enemies of the caller's kind, and needs no follower state.
- **A camera rig.** `RoomCamera` is a 30-line clamp-and-follow. Look-ahead, shake and room transitions are what Phantom Camera is planned for.
- **Pawns as scenes.** The three pawns draw graybox figures in code. With art each becomes a `.tscn` with sprites and animations; `PawnView` stays.
- **The tutorial beat.** heroine.md wants one scripted fight she holds and loses until he uses the crystal. It is a story event over an ordinary combat (step 34); what it may script (a room, an encounter, or her brain's choice) is decided when the tutorial is built.
- **Fire escape coordination.** The `SquadBlackboard` post is written and not read until open question 4 is answered.
