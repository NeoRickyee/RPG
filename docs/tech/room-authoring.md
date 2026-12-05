# Room Authoring

Rooms are painted in the Godot editor, not coded, and the game shows what is painted. Each room is its own scene
under `scenes/rooms/`, as [`SandboxRoom.tscn`](../../scenes/rooms/SandboxRoom.tscn): a root node with the `RoomView`
script holding the painted layers, a `Props` node, its wall cameras and its encounters. A `CombatScene` plays one
encounter in a room (`room_scene`, `encounter_name`); the sandbox
([`StealthSandbox.tscn`](../../scenes/combat/StealthSandbox.tscn)) is the combat scene with the sandbox room. At
startup `RoomLoader` reads the room into the map the rules use, and `RoomBuilder` puts a wall piece on every wall cell.

A new room: duplicate `SandboxRoom.tscn`, repaint it, and set it as the `room_scene` of a combat scene. No code.

## Painting a room

1. Open the room scene (`res://scenes/rooms/SandboxRoom.tscn`) and select a layer node:
   - **`GroundLayer`** — floors, cracked floors, contaminated water, walls.
   - **`PropsLayer`** — tall cabinets (block movement + all sight), waist-high lockers (low cover: block movement, hide whoever stands right behind them), floor clutter (decals).
2. Pick tiles from the **TileMap** bottom panel (palette: `res://assets/tilesets/stealth_room_tileset.tres`) and paint.
3. Tall props are 2 cells tall in the palette: **paint the bottom cell** — that is the cell that blocks movement.
4. Save (`Ctrl+S`) and press **F5**. No code changes needed.

Rules the loader applies:
- Room size = bounding box of everything painted on both layers and placed under `Props` (top-left cell becomes grid `(0, 0)`). Paint a full wall border.
- Unpainted cells inside the box are plain floor.
- The layers and `Props` container are authoring-only: hidden at runtime. The grid redraws the room with night lighting, fog and Y-sorting.
- All standing furniture (including 1x2 cabinets and lockers) is placed as `RoomProp` scenes under `Props`.
- Wall cameras are not tiles: each is a `WallCameraMarker` node under the room's root node (see [wall-authoring.md](wall-authoring.md)).
- For walls (auto-tiling, cutaway fading), see [wall-authoring.md](wall-authoring.md).
- Who is in the room (the two starts, enemies and their routes, room traps) is the `Encounter` (see Placing an encounter below).

## Furniture props (`RoomProp` scenes) — for all standing furniture

All cabinets, lockers, tables and chair rows are **prop scenes**, not TileMap tiles.
A prop is a small scene whose root is a `RoomProp` node. Ready-made props live in `res://scenes/combat/props/`
(`TallCabinet1x2`, `LowLocker1x2`, etc.).

### A. Create a new prop

1. **Pick the art.** Open `res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Furniture_32x32_Shadow.png`
   in an image viewer. The sheet is a 32px grid. Note the top-left cell `(col, row)` and the size in cells `(w, h)` of the item.
   Example: a 1-wide, 3-tall cabinet at col 9, row 0 → `Rect2(9, 0, 1, 3)`.
2. **Start from a copy (easiest).** In Godot's **FileSystem** dock open `res://scenes/combat/props/`, right-click the closest
   existing prop (e.g. `TallCabinet1x3.tscn`) → **Duplicate...** → give it a new name → OK. Double-click the copy to open it.
   *From scratch instead:* **Scene → New Scene → Other Node**, search `RoomProp`, pick it, Create; then **Scene → Save Scene As...**
   into `res://scenes/combat/props/`.
3. **Root node name auto-syncs:** Opening or saving (`Ctrl+S`) a duplicated prop scene automatically renames its root `RoomProp` node to match the `.tscn` filename (or press `F2` on the root node to rename it manually).
4. **Select the root node and fill in the Inspector:**
   - `Region` — the `Rect2` in 32px grid cells from step 1 (`Position = col, row`; `Size = w, h`). The art appears in the 2D view.
   - `Tile Type` — **Tall** (blocks movement and all sight, fades when a detected character is behind it) or
     **Low Cover** (blocks movement; hides whoever stands right behind it, see [stealth.md](../design/stealth.md); never fades).
   - `Pass Axis` — **Solid** for normal furniture; **Horizontal Row** / **Vertical Row** for chair rows
     (walkable only along that direction).
   - `Footprint` — which cells actually block (or squeeze, for chair rows). Each entry is a `Vector2i(x, y)` offset from the
     **anchor cell = the bottom-left cell of the art**. `x` grows to the right, `y` is **negative going up**.
     Leave it empty for "the whole bottom row of the art". Set the array size, then fill each element.
     Examples: 1x3 cabinet with a 1x1 base → empty; sideways cabinet with a 1x2 base → `(0,0)`, `(0,-1)`;
     2x2 table whose bottom-left cell is walkable → `(0,-1)`, `(1,-1)`, `(1,0)`.
   - `Fade When Occluding` — leave on for tall props.
5. **Check the preview.** Red squares = blocking cells, green = chair-row cells. Every art cell without a square is walkable
   (for tall props the ones above the footprint are where a detected character fades the prop).
6. **Save** (`Ctrl+S`). Keep the node's `position` at `(0, 0)` in the prop scene itself.

### B. Put a prop into a room (e.g. `SandboxRoom.tscn`)

1. **One-time setup — add the `Props` node.** Open the room scene. In the **Scene** dock
   (top-left) right-click its root node → **Add Child Node...** → choose **Node2D** → **Create**.
   Select it, press `F2` and rename it exactly **`Props`** (the loader looks for this name). Leave its position at `(0, 0)`
   and scale at `(1, 1)`. It must be a direct child of the root, next to `GroundLayer` and `PropsLayer`.
2. **Add the prop.** Drag the prop's `.tscn` from the **FileSystem** dock onto the `Props` node in the Scene dock
   (or right-click `Props` → **Instantiate Child Scene...**, pick the file).
3. **Place it on the grid.** Select the new prop node.
   - Easiest: set **Inspector → Node2D → Transform → Position** to `(cell_x * 32, cell_y * 32)`, where `(cell_x, cell_y)` is the
     anchor cell (the **bottom-left cell of the art**) in the same cell coordinates the **TileMap** panel shows when you hover a
     cell on `GroundLayer`. Example: anchor cell `(4, 5)` → Position `(128, 160)`.
   - Or drag it in the 2D view with snapping on: toolbar **Use Snap** (magnet) + **Configure Snap...** → Grid Step `32 x 32`, Offset `0, 0`.
   Do not rotate or scale the prop.
4. **Repeat** for more furniture (duplicate a placed prop with `Ctrl+D`, then change its position).
5. **Save** (`Ctrl+S`) and press **F5**. Props are hidden in game as authoring previews and are drawn Y-sorted with characters.
   Keep the whole footprint (and art) inside the room walls; props also expand the room bounds if they stick out.

> [!NOTE]
> A prop's footprint overrides any tile painted under it, so no need to erase tiles first.
> Adding props changes the room layout, so `test_painted_room_layers_load_into_grid_with_tileset_art` (which compares the
> painted room to the code-built reference room) must be updated once you add props to `SandboxRoom.tscn`.

Behaviour: a character the player sees (his sight or camera and fire light) in any art cell north of a tall prop's footprint fades the whole prop
to 45%. Undetected characters never fade anything. The tile palette (below) only holds 1-cell-wide tiles; it has no multi-tile stamps.
## Adding new tiles to the palette

Each palette tile carries custom data: `tile_type` (`SimGridMap.TileType`), `variant`, `is_decal`, `pass_axis`.
Add a line to [`tools/build_room_tileset.gd`](../../tools/build_room_tileset.gd) and regenerate:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tools/build_room_tileset.gd
```

You can also edit the `.tres` in Godot's TileSet editor (set the custom data on the tile), but regenerating keeps the palette reproducible.

## Placing an encounter

Who is in the room is a set of marker nodes under the room's `Encounter` node. Snap each to the 32px grid; the cell
it stands on is where the thing goes. Markers show only in the editor.

- **`UnitStart`**: where the protagonist or the heroine starts (`who`, `facing`). An encounter needs one of each.
- **`EnemySpawn`**: one enemy. The node's name is the enemy's id, `type` is its `EnemyType` file (empty for the standard patrol), and its `Marker2D`
  children are the patrol route in order, after its own cell. No children means it stands guard.
- **`RoomTrapMarker`**: a trap that pins the heroine once. The node's name is the trap id events match on.

What he carries in is not part of the encounter: it comes from the campaign (`GameState.inventory`). The sandbox
packs a loadout itself.

## The room in tests

Sim tests use the same layout as text (`tests/SandboxRoomFixture.gd`, built with `SimGridMap.from_rows`).
`test_painted_sandbox_room_matches_the_test_fixture` checks that the painted room and the text agree, so change both
together.
