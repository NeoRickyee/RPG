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
- Tile props are 1 cell wide (use `RoomProp` scenes below for anything wider).
- Wall cameras are not tiles: edit `wall_camera_cells` on the `StealthSandbox` root node in the Inspector.
- Enemy spawns and patrol routes are still in `StealthSandboxController._setup_sandbox()`.

## Multi-cell props (`RoomProp` scenes) — preferred for furniture

Anything bigger than one cell (3-tall cabinets, wide cabinets, sideways cabinets, tables with a walkable corner,
chair rows) should be a prop scene instead of stamped tiles.

1. In `StealthSandbox.tscn` add a plain `Node2D` named **`Props`** under the root (once).
2. Drag a scene from `res://scenes/combat/props/` into `Props`:
   `TallCabinet1x2`, `TallCabinet1x3`, `TallCabinet1x3Side` (1x2 base), `DoubleCabinet2x2` (2x1 base),
   `LowTable2x2OpenCorner` (1 walkable cell), `ChairRowHorizontal`, `ChairRowVertical`.
3. Move it with grid snap (32px). **`position` = top-left corner of the anchor cell = the bottom-left cell of the art.**
   The art rises north and extends east from there. The editor preview shows the art; red cells = blocking footprint,
   green = directional chair-row cells.
4. Tune in the Inspector: `region` (sprite-sheet rectangle, multiples of 32), `tile_type` (Tall / Low Cover),
   `pass_axis`, `footprint` (offsets from the anchor, `dy <= 0` is north; empty = whole bottom row),
   `fade_when_occluding`.

Behaviour: footprint cells block (or squeeze, for chair rows) exactly like tiles. Art cells outside the footprint are
walkable and, for tall props, form the **behind zone**: a *detected* character (vision, camera or ping) standing in
any of them fades the whole prop to 45%. Undetected characters never fade anything. Props are Y-sorted with
characters by the bottom of the anchor row, drawn at native size (no stretching), and hidden at authoring time like the tile layers.
Props also grow the room bounding box and are applied after the tile layers.

Make a new prop type by duplicating a scene under `scenes/combat/props/` and editing `region` / `footprint`.

The tile palette only holds 1-cell-wide tiles (floors, walls, 1x1 / 1x2 props, decals, single chairs); it has no multi-tile stamps.

## Adding new tiles to the palette

Each palette tile carries custom data: `tile_type` (`TacticalGrid.TileType`), `variant`, `is_decal`, `pass_axis`.
Add a line to [`tools/build_room_tileset.gd`](../tools/build_room_tileset.gd) and regenerate:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tools/build_room_tileset.gd
```

You can also edit the `.tres` in Godot's TileSet editor (set the custom data on the tile), but regenerating keeps the palette reproducible.

## Fallback

If neither layer has painted cells, `build_default_sandbox_room()` builds the same room in code (used by unit tests;
`test_painted_room_layers_load_into_grid_with_tileset_art` asserts the painted room matches it).
