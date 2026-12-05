# Items

The protagonist carries **2 heavy slots** (`heavy_slots_max`) plus a pocket. Heavy slots are the main bottleneck in a chapter. Early nights go to carrying cameras in and wiring the route; the boss run trades the cameras for Molotovs and a charged crystal.

| Item | Slot | Effect |
|---|---|---|
| `ITEM_WALL_CAMERA` | Heavy | Mounted on a wall, it stays for the rest of the chapter. It lights a 7-tile radius blocked by walls and reveals enemy cones and patrol arrows inside it. Enemies in its light count as detected, so they can be marked for her Dash-Strike. The Inspector cannot disable it; walking through it tags him. |
| `ITEM_MOLOTOV` | Heavy | He aims it at any tile within its `throw_range_tiles` that is not a wall, a pillar or a full-height prop. It flies over low props and needs no light, but a wall, a pillar or a full-height prop in the way stops it. The aim opens on whoever holds her if it can land there, else on the nearest tile it can, the one he faces first. While he aims, the 3x3 footprint is shown (grey where it cannot land), and her tile inside it is marked with what the fire would do to her (shielded or injured). A 3x3 fire (1 tile around the impact) burns for 8 ticks and lights its own area plus 1 tile, never round a wall corner. He never throws it where it would cover his own tile, and he cannot walk into fire. The burning cells block pathfinding. Enemies on burning tiles take damage every tick and run for the nearest way out. Fire on a monster pinning her breaks the pin. Every tick she stands in fire costs her `heroine_burn_mana_per_tick`, and once free she walks out. Fire on the Inspector makes him let go and leave for the night. While she is `TIER_1` or better, her uniform shields her for `spend_mana(15.0)`. At `TIER_0` it is the only Combat Game Over, and the shield or the burn can Peak her inside the fire, so aim it to cover her pinner and not her (see [combat.md](combat.md)). |
| `ITEM_RESONANCE_CRYSTAL` | Heavy | Status readout, sensory calls, and a mana transfer by hand-off or 4-tile throw. See [mana.md](mana.md). |
| `ITEM_RESTRAINT_TRAP` | Pocket, max 2 | An invisible 1x1 floor trap that holds the enemy or Inspector that steps on it for 5 ticks. It never catches the heroine. |
| `ITEM_SPINNING_CAMERA` | Pocket, max 2 | Thrown temporary light: a 5-tile cone for 10 ticks. If light cone touches the Inspector, it makes him back off at once. |
| `ITEM_MOTION_DOORBELL` | Pocket, max 3 | A wall tripwire that makes a 6-tile noise when crossed. |
| `ITEM_STONE` | Pocket, unlimited | Thrown up to 6 tiles; makes a 4-tile noise for 2 ticks. |

Each heavy item he carries takes one heavy slot. A pocket item takes no slot and is limited only by its own maximum. Using an item uses it up, except the crystal: he keeps it empty. Items are kept between days and saved.

## Trap tiles

There are two kinds of trap, and only the second can catch the heroine:

- **Player traps** are the Restraint Traps above. The player places them, and they hold enemies and the Inspector.
- **Room traps** are placed by the game in a room before the player enters. They can pin the heroine, and the way they hold her may differ from an enemy pin. Each one has its own scene through the event system ([events.md](events.md)). How they are revealed, triggered and released is still to be designed.
