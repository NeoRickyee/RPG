# Room Authoring

Rooms are painted in the Godot editor, not coded, and the game shows what is painted. A combat area is two scenes:

- **A room scene** under `scenes/rooms/`, as [`SandboxRoom.tscn`](../../scenes/rooms/SandboxRoom.tscn): a `Node2D`
  root with the `RoomView` script, holding the painted `TileMapLayer`s, a `Props` node with the furniture, its wall
  cameras and one or more `Encounter` nodes (who is in the room).
- **A combat scene** that plays one encounter in that room: a scene inherited from
  [`CombatScene.tscn`](../../scenes/combat/CombatScene.tscn) with `room_scene` and `encounter_name` set. The sandbox,
  [`StealthSandbox.tscn`](../../scenes/combat/StealthSandbox.tscn), is one, with a loadout of its own.

At startup `RoomLoader` reads the room into the map the rules use, and `RoomBuilder` sets it up for the game. No code.

## A new combat area, step by step

1. **The room.** In the **FileSystem** dock right-click `SandboxRoom.tscn` → **Duplicate...** and name the copy
   (`scenes/rooms/Archive.tscn`, say). Open it. Or make one from scratch: a `Node2D` root with
   `scenes/rooms/RoomView.gd` attached, two `TileMapLayer` children (any names; the sandbox calls them `GroundLayer` and `PropsLayer`) using
   `res://assets/tilesets/stealth_room_tileset.tres`, and a `Node2D` child named `Props`.
2. **Paint it** (Painting a room, below): floor and a full wall border on `GroundLayer`, clutter on `PropsLayer`.
3. **Furniture** under `Props` (Furniture props, below) and **wall cameras** ([wall-authoring.md](wall-authoring.md)).
4. **Who is in it**: an `Encounter` node with its markers (Placing an encounter, below).
5. **The combat scene.** **Scene → New Inherited Scene...** → `scenes/combat/CombatScene.tscn` (or inherit
   `StealthSandbox.tscn` to keep its test loadout). Select the root and set **`Room Scene`** to your room and
   **`Encounter Name`** to the `Encounter` node to play. Save it under `scenes/combat/`.
6. **Play it**: open the combat scene and press **F6** (Run Current Scene). **F5** runs the project's main scene,
   which is `StealthSandbox.tscn`.

What he carries in is not part of the room: a plain `CombatScene` takes it from the campaign (`GameState.inventory`,
empty on a new game); `StealthSandbox` packs a crystal and Molotovs itself (`start_crystal_charge`,
`start_molotovs` in its Inspector).

## Painting a room

1. Open the room scene and select a layer node:
   - **`GroundLayer`**: floors, contaminated water, and the wall brush (walls get their own piece scenes, see
     [wall-authoring.md](wall-authoring.md)).
   - **`PropsLayer`**: floor clutter, art only (walkable, blocks nothing).
2. Pick tiles from the **TileMap** bottom panel (palette: `res://assets/tilesets/stealth_room_tileset.tres`) and paint.
3. Save (`Ctrl+S`).

Rules the loader applies:
- Room size = bounding box of everything painted on the layers and placed under `Props` (its top-left cell becomes
  grid `(0, 0)`). Paint a full wall border.
- Unpainted cells inside the box are plain floor.
- The layers are drawn in the game as painted, lit by the player's light. A cell painted with the wall brush is
  cleared and a wall piece scene stands on it instead.
- Everything that stands up (cabinets, lockers, tables, chair rows) is a `RoomProp` scene under `Props`, not a tile.
- Wall cameras are not tiles: each is a `WallCameraMarker` node in the room (see [wall-authoring.md](wall-authoring.md)).

## Furniture props (`RoomProp` scenes) — for all standing furniture

All cabinets, lockers, tables and chair rows are **prop scenes**, not TileMap tiles.
A prop is a small scene whose root is a `RoomProp` node. Ready-made props live in `res://scenes/rooms/props/`
(`TallCabinet1x2`, `LowLocker1x2`, etc.).

### A. Create a new prop

1. **Pick the art.** A prop's `Texture` defaults to `res://assets/tilesets/post_apoc_office/Post Apoc - Office 32x32 Grid/Office_Furniture_32x32_Shadow.png`;
   open it in an image viewer. The sheet is a 32px grid. Note the top-left cell `(col, row)` and the size in cells `(w, h)` of the item.
   Example: a 1-wide, 3-tall cabinet at col 9, row 0 → `Rect2(9, 0, 1, 3)`.
2. **Start from a copy (easiest).** In Godot's **FileSystem** dock open `res://scenes/rooms/props/`, right-click the closest
   existing prop (e.g. `TallCabinet1x3.tscn`) → **Duplicate...** → give it a new name → OK. Double-click the copy to open it.
   *From scratch instead:* **Scene → New Scene → Other Node**, search `RoomProp`, pick it, Create; then **Scene → Save Scene As...**
   into `res://scenes/rooms/props/`.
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
5. **Save** (`Ctrl+S`). In the game the prop itself is drawn, Y-sorted with the characters. Keep the whole footprint
   (and art) inside the room walls; props also expand the room bounds if they stick out. A prop's footprint
   overrides any tile painted under it, so there is no need to erase tiles first.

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
To add one, right-click the `Encounter` node → **Add Child Node...** → `Node2D`, then attach the marker's script
from `scenes/rooms/encounter/` (or duplicate a marker that is already there with `Ctrl+D`).

- **`Encounter`** (`Encounter.gd` on a `Node2D` under the room's root): holds the markers. A room can have several,
  each a different night in the same room; the combat scene's `encounter_name` picks one.
- **`UnitStart`**: where the protagonist or the heroine starts (`who`, `facing`). An encounter needs one of each.
- **`EnemySpawn`**: one enemy, starting on its cell with its `facing`. The node's name is the enemy's id, `type` is
  its `EnemyType` file from `data/enemies/` (empty for the standard patrol), and its `Marker2D` children are the
  patrol route in order, after its own cell. No children means it stands guard.
- **`RoomTrapMarker`**: a basic trap (`data/traps/basic_trap.tres`) that pins the heroine once. The node's name is
  the trap id story events match on (`TrapCondition`).

## The room in tests

Sim tests use the sandbox room's layout as text (`tests/SandboxRoomFixture.gd`, built with `SimGridMap.from_rows`).
`test_painted_sandbox_room_matches_the_test_fixture` checks that the painted `SandboxRoom.tscn` and the text agree, so
change both together. A new room needs no test of its own.
