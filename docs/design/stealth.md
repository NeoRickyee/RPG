# Stealth: Grid, Time, Sight and Scent

## Grid

- One tile is 32x32 px. Movement is 4-directional (no diagonals).
- Every human-sized character occupies one tile: a 32x32 collider, a 32x48 walk sprite and a 64x64 encounter sprite. Only the Shortcut Brute and the large bosses differ (see [bosses.md](bosses.md)).
- "Next to" a unit means the 4 tiles that share an edge with its tile: movement, contact and attacks use those. A target that covers several tiles, such as an enemy together with the unit it holds, is next to every tile that shares an edge with one of them (6 for a pair). A ring around a unit is a circle of 1.5 tiles, which covers all 8 neighbours under the quarter-tile rule (see Vision). The crystal hand-off uses those 8 tiles too.
- Rooms are 18x12 to 24x16 tiles, so a whole room fits on screen at 2x zoom.
- Close-contact moves such as a lunge or `[Hold Close]` play a 0.15–0.25 s sprite tween of 10–14 px across the tile edge. Logical positions never leave the grid.

## Time

Every key press of his is exactly one tick. Each tick adds energy to the accumulator of every other unit, and a unit acts once it has enough energy for it. Ticks advance in three ways:

1. **Acting.** Moving or using an item advances one tick. Orders to her (stance, `[Hold Close]`) are free. An item thrown at a tile (the Molotov) is aimed first, and aiming is free: its key opens the aim, the direction keys move it, the key again or `Enter` throws, and `Esc` puts it away. Auto-play stops while he aims. `Alt` + a direction turns him in place to look that way, and takes one tick.
2. **Waiting.** Pressing `Space` advances one tick with no action.
3. **Auto-play.** Holding `Space` advances 1 tick per second. Two on-screen buttons do the same hands-free: **Play** runs at 1 tick per second and **Fast** at 3 ticks per second. Pressing the active button again, or moving or using an item, stops auto-play.

The rates are `auto_tick_interval_sec` (1.0) and `auto_tick_fast_interval_sec` (0.33), in `ControlSettings`, with the key repeat below.

**Holding a direction key** walks him. The press steps at once, the key steps again after `move_repeat_delay_sec` (0.3), then every `move_repeat_interval_sec` (0.25) while it stays down. Each step is still one key press and one tick. With several keys down, the last one pressed wins, and releasing it falls back to one still down. A step into a wall passes no time, and the walk keeps trying. The walk stops, and needs a fresh press, when he is held or down, the combat ends, a cutaway pauses the game, or on a tick that needs the player's attention: an enemy he can see raises its `?` or `!`, she is pinned, he is grabbed, or she Peaks. `Alt` + a direction turns him once per press, and held `Space` keeps its own rate.

A tick adds 120 energy (`base_tick_energy_threshold`). The number is 120 so that every speed below repeats in a short, exact pattern.

| Mover | Energy per tile | Tiles per tick |
|---|---|---|
| Protagonist walk | 120 | 1 |
| Protagonist sprint | 60 | 2, costs 1 `player_stamina` |
| Heroine walk | 120 | 1 |
| Heroine run (catching up with him, or coming to free him) | 80 | 1.5 |
| Enemy patrol | 120 | 1 |
| Enemy scent drift | 240 | 0.5 |
| Enemy chase | 120, 80 or 60 | 1, 1.5 or 2 |

A mover at 1.5 steps 1, 2, 1, 2 tiles on successive ticks.

**Order inside a tick.** He acts, then she does, then every enemy. At the end of the tick enemy sight is checked, then contact, then fights exchange blows (see [combat.md](combat.md)), all from where everyone ended up and the way they face. A chase is a race: a chaser no faster than its target keeps its distance while the target keeps moving, and a faster one closes in and makes contact on the tick it ends next to the target. On screen everyone still slides at the same time.

**Enemies move together.** The enemies' moves of a tick come in rounds: the first round is every enemy's first action, the second the second action of those that have one. Each enemy looks, then picks its step from where everyone stood at the start of the round, toward the nearest of the tiles it wants: a chaser any free tile next to its target, so chasers surround a target instead of queueing behind each other, and an enemy in fire any tile that does not burn. The enemy closest to its goal steps first, so a line in a corridor moves as one and a group leaves a fire through one door without losing a tick; nobody swaps places with another. One left without a free step looks for another way around the units in its way, and otherwise waits. Two patrols that block each other head-on: one blocked for `patrol_blocked_ticks` (2) ticks in a row turns back and walks its route the other way. The order in which enemies were placed never changes the outcome.

**Turning.** A facing changes with the action that needs it: a step turns the mover to face it; an action aimed at a unit next to it (an attack, a grab, reviving him) turns the actor to face that unit; a Dash lets her choose her facing as she lands, and breaking free lets her turn (see [heroine.md](heroine.md)). He can also turn in place with `Alt`, which, like every key press of his, takes one tick. For every other unit a turn in place is free and does not end its turn: an enemy that has lost sight of a tile next to it turns and may still step or attack on that tick, and so may she. A unit turns in place at most once a tick, so nobody spins on the spot to search. Spotting someone does not turn an enemy; its next step or turn does.

Only a turn after a unit's last step of the tick shows, since a step or an attack sets the facing again, so a turn in place amounts to choosing where it looks at the end of the tick. To keep that readable, AIs turn only toward something the player can know about. An enemy turns toward a tile next to it that it is after and cannot step onto, toward the last tile of a target it has lost, or toward a noise. It never turns to scan, and a chaser that could step does not turn after its step: its choice of step keeps its target in view where it can (see Detection), and a pillar can still shake it. Her turns are listed in [heroine.md](heroine.md).

**Move, then attack.** A unit that can attack or grab may do it once on the same tick as its move, after the move. That holds for her and for every enemy: stepping next to a target and striking or grabbing it is one tick.

Each kind of enemy chases at one of the three speeds, set in its file in `data/enemies/`. No other chase speed is allowed.

Enemies draw dotted arrows on the tiles they will step onto next. A chasing enemy he can see marks the tiles it will reach on the next tick, so a 2-tile tick is shown before it happens.

While he is held or down, a direction key no longer moves him but still advances one tick. `Space`, Play and Fast work as usual. He cannot use items while he is held or down.

Full-screen event cutaways freeze the map (see [events.md](events.md)).

## Vision

- Every cone is 145°. Walls and tall props block it. A cone is an exact shape cut off by whatever blocks it, and a tile counts as seen once that shape covers at least a quarter of it (`vision_tile_min_coverage`). The same rule holds for every viewer (him, her, enemies), for camera light, and for the clear line of sight a throw needs: he can throw at a tile he could see from where he stands, looking any way, out to that item's throw range.
- Enemy cones reach 5 tiles. The player's cone reaches 6 tiles. He also senses a 1-tile halo around himself (`player_sense_halo_tiles` 1.5: the 8 tiles around him, walls still block), so an enemy or the heroine right behind him is never invisible. The halo lights the scene like his cone.
- **The player's light.** His cone and camera light are not drawn as tiles. They light the scene: everything they reach keeps its colour, and the rest of the map is grey, dark and cool. A wall, prop or character half inside the light is lit only on that half. A character's overlays (its cone, red borders, badges, her path) show only while it stands on a tile he sees.
- Enemy vision is drawn as a soft cone plus a crisp red border on every tile the enemy actually watches, so the edge of a cone is never ambiguous.
- **Holding him.** An enemy that holds the protagonist sees all around itself at its normal range. Its cone opens into a full circle when the grab starts and closes again when it lets go; the circle is drawn like a cone and does not sweep.
- **Busy with her.** An enemy that fights her or holds her looks for no one: it spots nobody new, its cone is not drawn and is nobody's danger, and its pawn shows no look line, so he can walk in front of it unseen. An enemy holding him, or later the Inspector, still looks.
- **Fog.** Without camera light, an enemy and its cone stay hidden until it enters the player's own cone. There is no free peeking around corners. The heroine follows the same rule: outside his cone and any light she is hidden, and her own sight never reveals anything to the player.
- **Camera light.** Inside a Wall Camera or Spinning Camera area, enemies show their red borders and 3-tick patrol arrows. Light does not change the scent ring.

## Low cover

Low cover is a desk, a crate or a half-wall. It blocks movement, and everyone sees over it, with one exception:

- **Hiding.** An enemy does not see him or her on a tile that shares an edge with low cover, when that cover lies between the enemy and the tile: the straight line between the two tile centres leaves their tile through the side the cover stands against. Seen from the side or from behind, they are in plain view. On an exact diagonal the line leaves through a corner, and both sides at that corner must be covered.
- **No crouch key.** There is no crouch state, speed or vision range. They crouch as a pose whenever they stand next to low cover, whether or not anyone is looking, so the pose never gives away a hidden enemy.
- **Their own sight** is not blocked by the cover they hide behind.
- **Reading it.** Inside an enemy's cone, the tiles hidden from it this way are striped instead of filled. His tile shows a bar on each side that is covered, which also helps against enemies he cannot see.

A chaser that loses its target heads for the last tile where it saw it, so it arrives beside the cover and sees behind it. Cover hides a body from one side only; one crate hides one of them, and a hiding spot for both needs cover two tiles long.

**3/4 view readability.** South walls are drawn as thin cutaways. Tall props fade to 45% when a character he sees stands behind them; nothing fades or opens over someone hidden, so the cutaway never gives anyone away. The camera looks ahead 2.5 tiles when you move north or south.

## Scent

The heroine gives off a mana scent ring:

```
aura_scent_radius = lerp(3.5, 8.0, instability_gauge / 100)
```

The ring works every tick. An enemy that is patrolling or already drifting and stands inside it goes to `SCENT_DRIFT` and drifts at half speed toward the tile she stands on now. Outside the ring a drifter keeps going to the last tile it smelled her on, and goes back to its patrol when it gets there. Because she walks at full speed, drifters fall behind while she moves and only catch up when she stops to fight. The `~` icon shows only over enemies the player can actually see; there is no free radar.

The ring is drawn as a pink circle with pink highlights on the affected floor tiles, only while she is in his sight, so it never gives away where she hides. Ripples cross it like rings on a pond. While nothing follows her scent they run outward from her. While at least one enemy, seen or not, drifts toward her they run inward to her, and they flare for a moment when an enemy picks the scent up. The inward ripple has no direction: it says that something is coming, never where from.

`[Hold Close]` and her self-suppression shrink the ring (see [heroine.md](heroine.md)).

## Detection

Enemy states are `PATROL`, `SCENT_DRIFT` (`~`), `SUSPICIOUS` (`?`, the one-tick freeze), `INVESTIGATE` (`?`, walking to a tile) and `ALERT` (`!`).

**Investigating.** An investigating enemy walks at its patrol pace, not the drift pace, to the tile of the newest noise it heard or sighting it lost, keeping its `?`. For a noise that is the source tile. For a lost sighting it is the last tile of the target's move that it saw, plus one more step in the direction of that move, as in Tracking. It gives up and goes back to its patrol once it sees that tile empty; if it is facing away when it arrives next to it, it turns first. Its `?` has no pip: a noise has no target, and a newer noise or sighting may change what it is after.

Scent moves only a patrolling or drifting enemy; anything else draws an enemy more. Between a noise and a sighting the newest wins: a noise sends a patrolling, drifting or investigating enemy to its source, replacing a lost sighting it was after.

- When a target enters the cone of a patrolling or drifting enemy, the enemy freezes on `?` for one tick. Breaking line of sight within that tick sends it to `INVESTIGATE` (see Investigating). Staying in sight raises `!`, which alerts allies within 8 tiles; they go after the same target and learn nothing about the other one. A small pip beside the `?` or `!` shows who the enemy is after, with one shape and colour for him and another for her.
- Chasing enemies move at their chase speed (see Time), pause one tick to snarl after every 6 ticks of chasing, and head for their target (see Tracking). Of the steps that bring it equally close, a chaser takes one after which its target is still in its cone. They leave red footstep ripples only while chasing, so blind corners stay tense. The ripples are a noise she hears (see Noise).
- An investigating enemy is already on `?`, so seeing a target raises `!` at once. Seen before its turn (the target walked into its cone), it chases on that tick at its chase pace, with the normal action rules. Seen during its turn (it walked into view), the rest of its turn is dropped and it chases from the next tick. Either `!` alerts allies within 8 tiles.
- **Tracking.** A chasing enemy goes for the heroine (who takes priority), the protagonist or the Inspector. It looks for its target before its turn, after each of its steps and at the end of the tick, with the normal sight rules. These looks are not shown. While it sees its target it knows the tile the target stands on. When the target leaves its sight, it knows the tiles of the target's move that it saw, a Dash included, and the direction of that move: it heads for the last of those tiles, takes one more step in that direction, and so looks that way. It does not follow a Dash out of sight to where she landed. It forgets the target once it can see that tile and the target is gone; if it is facing away, it turns toward the tile first. The AI may read exact positions internally, as long as its visible behaviour only reacts to what it could see, smell or hear.
- **A new target.** A chasing enemy that sees someone other than its target stops where it is and freezes on `?` for them, dropping the rest of its tick, in two cases: it is after him or the Inspector and sees the free heroine, who takes priority; or it has lost its target and sees someone else. Lost means it does not see its target now and will not see it at the end of the move it has planned for this tick, so a fast chaser whose first step looks to one side has not lost a target its second step faces. The freeze and the `!` that follows work as for a first sighting.

## Noise

A noise is a tile, a radius and what made it. Every radius is a `BalanceConfig` number.

| Source | Radius in tiles |
|---|---|
| His or her walking step | `walking_step_noise_radius_tiles` (1.5): the 8 tiles around the walker, so nobody slips past right behind an enemy |
| His sprinting step | 4 |
| Her running step | `heroine_run_noise_radius_tiles`, 0 for now |
| An enemy's attack: each hit it lands on her | `enemy_attack_noise_radius_tiles` (4) |
| A Molotov impact | the Molotov's `noise_radius_tiles` (5) |
| A stone | 4, for 2 ticks |
| A Motion Doorbell | 6 |
| Her Peak bloom | 3.5, or 2.5 for a `[Hold Close]` Peak, for one tick |
| A room trap springing | `TrapType.spring_noise_radius_tiles`, 6 for the basic one |
| A chase step | `chase_step_noise_radius_tiles` (3), heard by her only |

Nothing else makes noise. A noise reaches every enemy within its radius; walls do not stop it.

**Enemies.** One that is patrolling, drifting on her scent or already investigating and hears a noise goes to `INVESTIGATE` and heads for the source; one frozen on `?`, on `!`, fighting or holding someone ignores it. A newer noise replaces the tile it is investigating, a lost sighting included, so a stone can pull investigators away from her collapse or off her trail. It keeps going after the noise has ended, and gives up once it can see the source tile and nothing is there. Enemies do not investigate each other's chase steps: one chase would otherwise empty the room onto her.

**Her.** She hears chase steps, which are the ripples he sees. The radius is the fastest chase move plus one tile, so she hears a chaser at least one tick before it can reach her. A heard enemy is a tile to her and nothing more (see [heroine.md](heroine.md)).

Not built yet: the red ripples drawn for chase steps, his sprint, stones and the Motion Doorbell.
