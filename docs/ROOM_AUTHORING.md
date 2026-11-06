# Room Authoring (`docs/ROOM_AUTHORING.md`)

Rooms are painted in the Godot editor, not coded. The painted data lives in
[`StealthSandbox.tscn`](../scenes/combat/StealthSandbox.tscn) and is read by
`TacticalGrid.load_from_tile_map_layers()` at startup.

## Painting a room

1. Open `res://scenes/combat/StealthSandbox.tscn` and select a layer node:
   - **`GroundLayer`** — floors, cracked floors, contaminated water, walls.
   - **`PropsLayer`** — tall cabinets (block movement + all sight), waist-high lockers (block sight only when crouching), floor clutter (decals).
2. Pick tiles from the **TileMap** bottom panel (palette: `res://assets/tilesets/stealth_room_tileset.tres`) and paint.
3. Tall props are 2 cells tall in the palette: **paint the bottom cell** — that is the cell that blocks movement.
4. Save (`Ctrl+S`) and press **F5**. No code changes needed.

Rules the loader applies:
- Room size = bounding box of everything painted on both layers (top-left painted cell becomes grid `(0, 0)`). Paint a full wall border.
- Unpainted cells inside the box are plain floor.
- The layers are authoring-only: hidden at runtime. The grid redraws the room with night lighting, fog and Y-sorting.
- Props are 1 cell wide; a prop's art is stretched to the cell width.
- Wall cameras are not tiles: edit `wall_camera_cells` on the `StealthSandbox` root node in the Inspector.
- Enemy spawns and patrol routes are still in `StealthSandboxController._setup_sandbox()`.

## Adding new props to the palette

Each palette tile carries custom data: `tile_type` (`TacticalGrid.TileType`), `variant`, `is_decal`.
Add a line to [`tools/build_room_tileset.gd`](../tools/build_room_tileset.gd) and regenerate:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tools/build_room_tileset.gd
```

You can also edit the `.tres` in Godot's TileSet editor (set the custom data on the tile), but regenerating keeps the palette reproducible.

## Fallback

If neither layer has painted cells, `build_default_sandbox_room()` builds the same room in code (used by unit tests;
`test_painted_room_layers_load_into_grid_with_tileset_art` asserts the painted room matches it).
