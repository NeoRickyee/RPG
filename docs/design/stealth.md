# Stealth: Grid, Time, Sight and Scent

## Grid

- One tile is 32x32 px. Movement is 4-directional (no diagonals).
- Every human-sized character occupies one tile: a 32x32 collider, a 32x48 walk sprite and a 64x64 encounter sprite. Only the Shortcut Brute and the large bosses differ (see [bosses.md](bosses.md)).
- Rooms are 18x12 to 24x16 tiles, so a whole room fits on screen at 2x zoom.
- Close-contact moves such as a lunge or `[Hold Close]` play a 0.15–0.25 s sprite tween of 10–14 px across the tile edge. Logical positions never leave the grid.

## Time

Each tick adds energy to every entity's accumulator, and an action runs once the entity has enough energy for it. Ticks advance in three ways:

1. **Acting.** Moving or using an item advances time by the energy that action costs.
2. **Waiting.** Pressing `Space` advances one tick with no action.
3. **Auto-play.** Holding `Space` advances 1 tick per second. Two on-screen buttons do the same hands-free: **Play** runs at 1 tick per second and **Fast** at 3 ticks per second. Pressing the active button again, or moving or using an item, stops auto-play.

The rates are `auto_tick_interval_sec` (1.0) and `auto_tick_fast_interval_sec` (0.33).

| Mover | Energy per tile | Tiles per tick |
|---|---|---|
| Protagonist walk | 100 | 1 |
| Protagonist crouch | 200 (tuning) | 0.5, silent |
| Protagonist sprint | 50 | 2, costs 1 `player_stamina` |
| Heroine regroup (`PASSIVE_FOLLOW`) | 80 | 1.25 |
| Heroine alone (`HOLD_COVER`, `AUTONOMOUS_PURGE`) | 100 | 1 |
| Enemy patrol | 100 | 1 |
| Enemy scent drift | 200 | 0.5 |
| Enemy chase | 80 | 1.25 |

Enemies draw dotted arrows on the tiles they will step onto next.

`TickManager` has three modes:

- **`STEP_DRIVEN`.** The normal mode. All three ways of advancing work.
- **Protagonist pinned.** A direction key no longer moves him but still advances one tick. `Space`, Play and Fast work as usual. He cannot use items while he is held or down.
- **`OBSERVATION_LOOP`.** While the heroine is pinned and the protagonist is unspotted, the encounter fills the screen and the same time controls apply: Play, Fast, `Space` to step, and pause, which loops the current grab animation. Moving or using an item leaves the presentation, but the pin keeps running. If he is spotted or chased, play stays `STEP_DRIVEN`.

Full-screen event cutaways pause the clock (see [events.md](events.md)).

## Vision

- Every cone is 145°. Walls and tall props block it. A cone is an exact shape cut off by whatever blocks it, and a tile counts as seen once that shape covers at least a quarter of it (`vision_tile_min_coverage`). The same rule holds for every viewer (him, her, enemies), for camera light, and for the clear line of sight a throw needs: he can throw at a tile he could see from where he stands, looking any way, at any distance.
- Enemy cones reach 5 tiles. The player's cone reaches 6 tiles standing and 3.5 crouching. He also senses a 1-tile halo around himself (`player_sense_halo_tiles` 1.5: the 8 tiles around him, walls still block), so an enemy or the heroine right behind him is never invisible. The halo lights the scene like his cone.
- **The player's light.** His cone and camera light are not drawn as tiles. They light the scene: everything they reach keeps its colour, and the rest of the map is grey, dark and cool. A wall, prop or character half inside the light is lit only on that half. A character's overlays (its cone, red borders, badges, her path) show only while it stands on a tile he sees.
- Enemy vision is drawn as a soft cone plus a crisp red border on every tile the enemy actually watches, so the edge of a cone is never ambiguous.
- **Fog.** Without camera light, an enemy and its cone stay hidden until it enters the player's own cone. There is no free peeking around corners. The heroine follows the same rule: outside his cone and any light she is hidden, and her own sight never reveals anything to the player.
- **Camera light.** Inside a Wall Camera or Spinning Camera area, enemies show their red borders and 3-tick patrol arrows. Light does not change the scent ring.

## Crouch and low cover

`[Ctrl / C]` crouches the protagonist, and the heroine too while she is in `PASSIVE_FOLLOW`.

- On open floor, enemies see standing and crouching characters equally, so enemy cones need only one colour.
- Standing, you see over low cover (desks, crates, half-walls) and your steps make a 1.5-tile noise.
- Crouching, low cover blocks sight both ways and shows a blue Hidden shield on your tile. Your steps are silent and movement is slower.

**3/4 view readability.** South walls are drawn as thin cutaways. Tall props fade to 45% when a detected character stands behind them. The camera looks ahead 2.5 tiles when you move north or south.

## Scent

The heroine gives off a mana scent ring:

```
aura_scent_radius = lerp(3.5, 8.0, instability_gauge / 100)
```

The ring is drawn as a static pink circle with pink highlights on the affected floor tiles, only while she is in his sight, so it never gives away where she hides. It pulses every 3 ticks. An enemy inside the ring switches to `SCENT_DRIFT` and drifts toward her at half speed. Because she walks at full speed, drifters fall behind while she moves and only catch up when she stops to fight. The `~` icon shows only over enemies the player can actually see; there is no free radar.

`[Hold Close]` and her self-suppression shrink the ring (see [heroine.md](heroine.md)).

## Detection

Enemy states are `PATROL`, `SCENT_DRIFT` (`~`), `SUSPICIOUS` (`?`) and `ALERT` (`!`).

- When a target enters an enemy's cone, the enemy freezes on `?` for one tick. Breaking line of sight within that tick drops the enemy back to a quiet check of a single cell. Staying in sight raises `!`, which alerts allies within 8 tiles.
- Chasing enemies move at 1.25x, pause one tick to snarl after every 6 ticks of chasing, and head for the last tile where they saw the target. They leave red footstep ripples only while chasing, so blind corners stay tense.
- **Tracking.** Enemies go to the last place they saw the heroine (who takes priority), the protagonist or the Inspector. The AI may read exact positions internally, as long as its visible behaviour only reacts to what it could see, smell or hear. An enemy forgets a last-seen tile only once it can see that tile and the target is gone; if it is facing away, it turns toward the tile first.

## Noise

Noise sources: a walking step (1.5 tiles), a sprinting step (4), a stone (4 tiles for 2 ticks), a Motion Doorbell (6) and her Peak bloom (6, or 4 for a `[Hold Close]` Peak). Noise draws enemies: one that hears it goes to `STATE_INVESTIGATE_NOISE` and heads for the source. The noise system is not built yet.
