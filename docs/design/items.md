# Items

The protagonist carries **2 heavy slots** (`heavy_slots_max`) plus a pocket. Heavy slots are the main bottleneck in a chapter. Early nights go to carrying cameras in and wiring the route; the boss run trades the cameras for Molotovs and a charged crystal.

| Item | Slot | Effect |
|---|---|---|
| `ITEM_WALL_CAMERA` | Heavy | Mounted on a wall, it stays for the rest of the chapter. It lights a 7-tile radius blocked by walls and reveals enemy cones and patrol arrows inside it. Illuminated targets enable her Dash-Strike. The Inspector cannot disable it; walking through it tags him. |
| `ITEM_MOLOTOV` | Heavy | A 3x3 fire with light for 8 ticks. The burning cells block pathfinding. Fire on a monster pinning her breaks the pin. Fire on the Inspector makes him let go and leave for the night. While she is `TIER_1` or better, her uniform shields her for `spend_mana(15.0)`. At `TIER_0` it is the only Combat Game Over. |
| `ITEM_RESONANCE_CRYSTAL` | Heavy | Status readout, sensory calls, and a mana transfer by hand-off or 4-tile throw. See [mana.md](mana.md). |
| `ITEM_RESTRAINT_TRAP` | Pocket, max 2 | An invisible 1x1 floor trap that holds whoever steps on it, enemy or Inspector, for 5 ticks. |
| `ITEM_SPINNING_CAMERA` | Pocket, max 2 | Thrown temporary light: a 5-tile cone for 10 ticks. Aimed at the Inspector, it makes him back off at once. |
| `ITEM_MOTION_DOORBELL` | Pocket, max 3 | A wall tripwire that makes a 6-tile noise when crossed. |
| `ITEM_STONE` | Pocket, unlimited | Thrown up to 6 tiles; makes a 4-tile noise for 2 ticks. |
