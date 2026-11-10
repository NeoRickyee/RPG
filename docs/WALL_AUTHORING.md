# Wall & Camera Authoring Guide (`docs/WALL_AUTHORING.md`)

This guide explains how wall pieces are structured as visual `.tscn` prop scenes (`res://scenes/combat/walls/*.tscn`), how to inspect and edit their multi-sprite combinations in the Godot 2D editor, how automatic neighbor selection works when painting walls on `GroundLayer`, and how to mount wall cameras.

---

## 1. How Wall Pieces Work (`.tscn` Prop Scenes + Automatic Neighbor Selection)

In our 3/4 top-down perspective (`32×32 px` logical grid cells), a wall occupies **1 logical cell (`32×32 px`) of collision on the floor**, while its visual art is **2 tiles (`64 px`) tall** (`wy - 1 .. wy`) with a **top border / roof slice** (`wy - 2`) added on top.

Every wall piece configuration—including **standalone `1×1` pillars**, **1-thick South wall ends**, **L-corners**, **T-junctions**, **horizontal walls**, and **vertical walls**—is stored as a standalone, inspectable `.tscn` prop scene in `res://scenes/combat/walls/*.tscn` whose root is [`WallPiece`](../scenes/combat/walls/WallPiece.gd) (`extends RoomProp`, `tile_type = TileType.WALL`) and whose visual parts are standard **`Sprite2D`** and **`ColorRect`** child nodes:

| `.tscn` Scene (`res://scenes/combat/walls/`) | `piece_id` | Neighbor Condition | Multi-Sprite Child Nodes (`Sprite2D` + `ColorRect`) |
| :--- | :--- | :--- | :--- |
| **[`WallPillar1x1.tscn`](../scenes/combat/walls/WallPillar1x1.tscn)** | `pillar_1x1` | Standalone `1×1` pillar (`!N, !S, !L, !R`) | `RoofFill` (`20×20 px`) + `TopCapNorthLeft` `L(4,1)` + `TopCapNorthRight` `R(5,1)` + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(12,7)` + `RightFace` `R(11,7)` |
| **[`WallSouthEnd1x1.tscn`](../scenes/combat/walls/WallSouthEnd1x1.tscn)** | `south_end_1x1` | South face of a 1-thick vertical wall (`N, !S, !L, !R`) | `RoofFill` (`20×26 px`) + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(12,7)` + `RightFace` `R(11,7)` |
| **[`WallNorthEnd1x1.tscn`](../scenes/combat/walls/WallNorthEnd1x1.tscn)** | `north_end_1x1` | North cap of a 1-thick vertical wall (`!N, S, !L, !R`) | `RoofFill` (`20×26 px`) + `TopBorderLeft` `L(4,1)` + `TopBorderRight` `R(5,1)` |
| **[`WallHorizMiddle.tscn`](../scenes/combat/walls/WallHorizMiddle.tscn)** | `horiz_middle` | Horizontal wall middle (`!N, !S, L, R`) | `TopBorder` `(2,0)` + `FrontFace` `(6,7)` |
| **[`WallHorizLeftEnd.tscn`](../scenes/combat/walls/WallHorizLeftEnd.tscn)** | `horiz_left_end` | Horizontal wall open left end (`!N, !S, !L, R`) | `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(2,0)` + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallHorizRightEnd.tscn`](../scenes/combat/walls/WallHorizRightEnd.tscn)** | `horiz_right_end` | Horizontal wall open right end (`!N, !S, L, !R`) | `TopBorderLeft` `L(2,0)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallCornerBL.tscn`](../scenes/combat/walls/WallCornerBL.tscn)** | `corner_bl` | Bottom-Left L-corner (`N, !S, !L, R`, `!NE`) | `RoofFill` + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(9,3)` (inner corner turn) + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallCornerBR.tscn`](../scenes/combat/walls/WallCornerBR.tscn)** | `corner_br` | Bottom-Right L-corner (`N, !S, L, !R`, `!NW`) | `RoofFill` + `TopBorderLeft` `L(10,3)` (inner corner turn) + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallTJunctionSouth.tscn`](../scenes/combat/walls/WallTJunctionSouth.tscn)** | `t_junction_south` | Inverted-T junction (`N, !S, L, R`, `!NW, !NE`) | `RoofFill` + `TopBorderLeft` `L(10,3)` + `TopBorderRight` `R(9,3)` + `FrontFace` `(6,7)` |
| **[`WallBlockSouthLeft.tscn`](../scenes/combat/walls/WallBlockSouthLeft.tscn)** | `block_south_left` | Thick wall block South-Left (`N, !S, !L, R`, `NE`) | `RoofFill` + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(2,0)` + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallBlockSouthRight.tscn`](../scenes/combat/walls/WallBlockSouthRight.tscn)** | `block_south_right` | Thick wall block South-Right (`N, !S, L, !R`, `NW`) | `RoofFill` + `TopBorderLeft` `L(2,0)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallBlockSouthMiddle.tscn`](../scenes/combat/walls/WallBlockSouthMiddle.tscn)** | `block_south_middle` | Thick wall block South middle (`N, !S, L, R`, `NW/NE`) | `RoofFill` + `TopBorder` `(2,0)` + `FrontFace` `(6,7)` |
| **[`WallVertMiddle.tscn`](../scenes/combat/walls/WallVertMiddle.tscn)** | `vert_middle` | 1-thick vertical wall middle (`N, S, !L, !R`) | `RoofFill` (`20×32 px`) + `TopBorderLeft` `L(3,1)` + `TopBorderRight` `R(1,1)` |
| **[`WallCornerTL.tscn`](../scenes/combat/walls/WallCornerTL.tscn)** | `corner_tl` | Top-Left L-corner (`!N, S, !L, R`) | `RoofFill` + `TopCapNorthLeft` `L(4,1)` + `TopBorderRight` `R(5,1)` + `InnerCornerRight` `R(9,3)` |
| **[`WallCornerTR.tscn`](../scenes/combat/walls/WallCornerTR.tscn)** | `corner_tr` | Top-Right L-corner (`!N, S, L, !R`) | `RoofFill` + `TopBorderLeft` `L(4,1)` + `InnerCornerLeft` `L(10,3)` + `TopCapNorthRight` `R(5,1)` |
| **[`WallTJunctionNorth.tscn`](../scenes/combat/walls/WallTJunctionNorth.tscn)** | `t_junction_north` | South-branching T-junction (`!N, S, L, R`) | `RoofFill` + `TopCapNorth` `(2,0)` + `InnerCornerLeft` `L(10,3)` + `InnerCornerRight` `R(9,3)` |
| **[`WallVertLeftEdge.tscn`](../scenes/combat/walls/WallVertLeftEdge.tscn)** | `vert_left_edge` | Vertical wall left edge (`N, S, !L, R`) | `RoofFill` (`26×32 px`) + `TopBorderLeft` `L(3,1)` |
| **[`WallVertRightEdge.tscn`](../scenes/combat/walls/WallVertRightEdge.tscn)** | `vert_right_edge` | Vertical wall right edge (`N, S, L, !R`) | `RoofFill` (`26×32 px`) + `TopBorderRight` `R(1,1)` |
| **[`WallVertInteriorFill.tscn`](../scenes/combat/walls/WallVertInteriorFill.tscn)** | `vert_interior_fill` | Thick wall interior roof (`N, S, L, R`) | `RoofFill` (`32×32 px`) |
| **[`WallPerimeterSide.tscn`](../scenes/combat/walls/WallPerimeterSide.tscn)** | `perimeter_side` | Outer West/East perimeter wall (`x = 0` or `gw - 1`) | `RoofFill` (`20×32 px`) + `LeftBorder` `L(3,1)` + `RightBorder` `R(1,1)` |
| **[`WallPerimeterSouth.tscn`](../scenes/combat/walls/WallPerimeterSouth.tscn)** | `perimeter_south` | Outer South perimeter wall (`y = gh - 1`) | `CutawayFill` (`32×10 px`) + `TopBorderStrip` `(2,0)` |

---

## 2. Inspecting & Editing Wall Pieces in the Godot 2D Editor

1. In the **FileSystem** dock, open `res://scenes/combat/walls/` and double-click any wall scene (for example, [`WallPillar1x1.tscn`](../scenes/combat/walls/WallPillar1x1.tscn), [`WallSouthEnd1x1.tscn`](../scenes/combat/walls/WallSouthEnd1x1.tscn), or [`WallCornerBL.tscn`](../scenes/combat/walls/WallCornerBL.tscn)).
2. Switch to the **2D** workspace:
   - The **red `32×32 px` box** (`(0, 0)` to `(32, 32)`) shows the `1×1` logical floor cell that blocks movement and sight.
   - The **cyan horizontal line** at `y = 27` marks the top of the `5 px` wooden baseboard (`baseboard_height_px = 5.0`), which stays `100%` opaque when the upper wall fades.
   - The **two light-blue `32×32 px` boxes above** show `wy - 1` (`(0, -32)` to `(32, 0)`, upper front face) and `wy - 2` (`(0, -64)` to `(32, -32)`, top border / roof slice).
3. Click any child **`Sprite2D`** or **`ColorRect`** in the **Scene** dock:
   - Open the **Region** bottom panel (with a `Sprite2D` selected) to visually adjust its `region_rect` on `Office_Walls_32x32.png`.
   - Move, resize, reorder, or duplicate child `Sprite2D` nodes to add extra corner trim, wall cracks, windows, or decals.
4. Press **`Ctrl+S`** to save. At runtime, [`WallRenderer`](../scenes/combat/WallRenderer.gd) automatically reads all child `ColorRect` and `Sprite2D` layers from your saved `.tscn` scene.

---

## 3. Painting Walls & Placing Custom `WallPiece` Props in a Room

### Method A: Fast Brush Painting + Automatic Neighbor Selection (Recommended)
1. Open [`res://scenes/combat/StealthSandbox.tscn`](../scenes/combat/StealthSandbox.tscn) and select **`GroundLayer`** (`TileMapLayer`).
2. In the **TileMap** bottom panel, select **`Office_Walls_32x32.png`** (Source ID `2`) and click the **wall brush at `(6, 7)`**.
3. Paint the `1×1` floor cells where walls should stand:
   - Single isolated cell -> automatically selects [`WallPillar1x1.tscn`](../scenes/combat/walls/WallPillar1x1.tscn).
   - Vertical 1-thick line -> Southmost cell selects [`WallSouthEnd1x1.tscn`](../scenes/combat/walls/WallSouthEnd1x1.tscn), middle cells select [`WallVertMiddle.tscn`](../scenes/combat/walls/WallVertMiddle.tscn), and Northmost cell selects [`WallNorthEnd1x1.tscn`](../scenes/combat/walls/WallNorthEnd1x1.tscn).
   - Horizontal line -> ends select [`WallHorizLeftEnd.tscn`](../scenes/combat/walls/WallHorizLeftEnd.tscn) / [`WallHorizRightEnd.tscn`](../scenes/combat/walls/WallHorizRightEnd.tscn), middle cells select [`WallHorizMiddle.tscn`](../scenes/combat/walls/WallHorizMiddle.tscn).
   - Intersections -> automatically select the matching L-corner or T-junction `.tscn` scene.

### Method B: Drag-and-Drop `WallPiece` Prop Override (`Props` Container)
If you want a specific cell to use a custom `WallPiece` `.tscn` scene (ignoring neighbor auto-selection for its art while still connecting to adjacent walls):
1. Drag the `.tscn` file from `res://scenes/combat/walls/` onto the **`Props`** node in [`StealthSandbox.tscn`](../scenes/combat/StealthSandbox.tscn).
2. Snap its `position` to `(cell_x * 32, cell_y * 32)`.
3. At startup, [`TacticalGrid.load_from_tile_map_layers()`](../scenes/combat/TacticalGrid.gd#L209-L246) marks that cell as `TileType.WALL` and registers your `WallPiece` scene in `_wall_piece_overrides` so `WallRenderer` renders your exact prop scene at that cell.

---

## 4. Mounting Wall Cameras onto Walls

Wall cameras can be mounted via the Inspector (`wall_camera_cells` on `StealthSandbox`) or in code via [`TacticalGrid.add_wall_camera()`](../scenes/combat/TacticalGrid.gd#L733-L746):
```gdscript
# Mounts on the South (front) face of wall (8, 6), projecting 6px into playable cell (8, 7):
grid.add_wall_camera(Vector2i(8, 6), 7.0, Vector2i.DOWN)

# Optional 4th parameter `cone_angle_deg` defaults to 360.0 (current circle) and supports < 360.0 for future vision cones:
grid.add_wall_camera(Vector2i(8, 6), 7.0, Vector2i.DOWN, 145.0)
```
- **Mount Bracket & Light Origin**: `mount_edge_px` snaps flush to the wall surface, and `light_origin_px` sits **`6 px` (`0.1875` tiles) outside the wall** inside the playable floor cell.
