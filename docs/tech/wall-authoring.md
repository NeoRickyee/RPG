# Wall and Camera Authoring

This guide explains how wall pieces are structured as visual `.tscn` prop scenes (`res://scenes/combat/walls/*.tscn`), how to inspect and edit their multi-sprite combinations in the Godot 2D editor, how automatic neighbor selection works when painting walls on `GroundLayer`, and how to mount wall cameras.

---

## 1. How Wall Pieces Work (`.tscn` Prop Scenes + Automatic Neighbor Selection)

In our 3/4 top-down perspective (`32×32 px` logical grid cells), a wall occupies **1 logical cell (`32×32 px`) of collision on the floor**, while its visual art is **2 tiles (`64 px`) tall** (`wy - 1 .. wy`) with a **top border / roof slice** (`wy - 2`) added on top.

Every wall piece configuration—including **standalone `1×1` pillars**, **1-thick South wall ends**, **L-corners**, **T-junctions**, **horizontal walls**, and **vertical walls**—is stored as a standalone, inspectable `.tscn` prop scene in `res://scenes/combat/walls/*.tscn` whose root is [`WallPiece`](../../scenes/combat/walls/WallPiece.gd) (`extends RoomProp`, `tile_type = TileType.WALL`) and whose visual parts are standard **`Sprite2D`** and **`ColorRect`** child nodes:

| `.tscn` Scene (`res://scenes/combat/walls/`) | `piece_id` | Neighbor Condition | Multi-Sprite Child Nodes (`Sprite2D` + `ColorRect`) |
| :--- | :--- | :--- | :--- |
| **[`WallPillar1x1.tscn`](../../scenes/combat/walls/WallPillar1x1.tscn)** | `pillar_1x1` | Standalone `1×1` pillar (`!N, !S, !L, !R`) | `RoofFill` (`20×20 px`) + `TopCapNorthLeft` `L(4,1)` + `TopCapNorthRight` `R(5,1)` + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(12,7)` + `RightFace` `R(11,7)` |
| **[`WallSouthEnd1x1.tscn`](../../scenes/combat/walls/WallSouthEnd1x1.tscn)** | `south_end_1x1` | South face of a 1-thick vertical wall (`N, !S, !L, !R`) | `RoofFill` (`20×26 px`) + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(12,7)` + `RightFace` `R(11,7)` |
| **[`WallNorthEnd1x1.tscn`](../../scenes/combat/walls/WallNorthEnd1x1.tscn)** | `north_end_1x1` | North cap of a 1-thick vertical wall (`!N, S, !L, !R`) | `RoofFill` (`20×26 px`) + `TopBorderLeft` `L(4,1)` + `TopBorderRight` `R(5,1)` |
| **[`WallHorizMiddle.tscn`](../../scenes/combat/walls/WallHorizMiddle.tscn)** | `horiz_middle` | 1-thick interior horizontal wall middle (`!N, !S, L, R`) | `RoofFill` (`32×20 px`) + `TopBorderNorth` `(2,2)` + `TopBorderSouth` `(2,0)` + `FrontFace` `(6,7)` |
| **[`WallHorizLeftEnd.tscn`](../../scenes/combat/walls/WallHorizLeftEnd.tscn)** | `horiz_left_end` | 1-thick interior horizontal wall left end (`!N, !S, !L, R`) | `RoofFill` (`26×20 px`) + `TopCapNorthLeft` `L(4,1)` + `TopBorderNorthRight` `R(2,2)` + `TopBorderLeft` `L(4,2)` + `TopBorderSouthRight` `R(2,0)` + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallHorizRightEnd.tscn`](../../scenes/combat/walls/WallHorizRightEnd.tscn)** | `horiz_right_end` | 1-thick interior horizontal wall right end (`!N, !S, L, !R`) | `RoofFill` (`26×20 px`) + `TopBorderNorthLeft` `L(2,2)` + `TopCapNorthRight` `R(5,1)` + `TopBorderSouthLeft` `L(2,0)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallCornerBL.tscn`](../../scenes/combat/walls/WallCornerBL.tscn)** | `corner_bl` | 1-thick Bottom-Left L-corner (`N, !S, !L, R`, `!NE`) | `RoofFill` (`26×26 px`) + `TopBorderLeft` `L(4,2)` + `InnerCornerNE` `R(1,2)` + `TopBorderSouthRight` `R(2,0)` + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallCornerBR.tscn`](../../scenes/combat/walls/WallCornerBR.tscn)** | `corner_br` | 1-thick Bottom-Right L-corner (`N, !S, L, !R`, `!NW`) | `RoofFill` (`26×26 px`) + `InnerCornerNW` `L(3,2)` + `TopBorderSouthLeft` `L(2,0)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallTJunctionSouth.tscn`](../../scenes/combat/walls/WallTJunctionSouth.tscn)** | `t_junction_south` | 1-thick Inverted-T junction (`N, !S, L, R`, `!NW, !NE`) | `RoofFill` (`32×26 px`) + `InnerCornerNW` `L(3,2)` + `InnerCornerNE` `R(1,2)` + `TopBorderSouth` `(2,0)` + `FrontFace` `(6,7)` |
| **[`WallBlockSouthLeft.tscn`](../../scenes/combat/walls/WallBlockSouthLeft.tscn)** | `block_south_left` | Thick wall block South-Left (`N, !S, !L, R`, `NE`) | `RoofFill` + `TopBorderLeft` `L(4,2)` + `TopBorderRight` `R(2,0)` + `LeftFace` `L(12,7)` + `RightFace` `R(6,7)` |
| **[`WallBlockSouthRight.tscn`](../../scenes/combat/walls/WallBlockSouthRight.tscn)** | `block_south_right` | Thick wall block South-Right (`N, !S, L, !R`, `NW`) | `RoofFill` + `TopBorderLeft` `L(2,0)` + `TopBorderRight` `R(5,2)` + `LeftFace` `L(6,7)` + `RightFace` `R(11,7)` |
| **[`WallBlockSouthMiddle.tscn`](../../scenes/combat/walls/WallBlockSouthMiddle.tscn)** | `block_south_middle` | Thick wall block South middle (`N, !S, L, R`, `NW/NE`) | `RoofFill` + `TopBorder` `(2,0)` + `FrontFace` `(6,7)` |
| **[`WallVertMiddle.tscn`](../../scenes/combat/walls/WallVertMiddle.tscn)** | `vert_middle` | 1-thick vertical wall middle (`N, S, !L, !R`) | `RoofFill` (`20×32 px`) + `TopBorderLeft` `L(3,1)` + `TopBorderRight` `R(1,1)` |
| **[`WallCornerTL.tscn`](../../scenes/combat/walls/WallCornerTL.tscn)** | `corner_tl` | 1-thick Top-Left L-corner (`!N, S, !L, R`) | `RoofFill` (`26×26 px`) + `TopBorderLeft` `L(4,1)` + `TopBorderNorthRight` `R(2,2)` + `InnerCornerSE` `R(1,0)` |
| **[`WallCornerTR.tscn`](../../scenes/combat/walls/WallCornerTR.tscn)** | `corner_tr` | 1-thick Top-Right L-corner (`!N, S, L, !R`) | `RoofFill` (`26×26 px`) + `TopBorderNorthLeft` `L(2,2)` + `TopBorderRight` `R(5,1)` + `InnerCornerSW` `L(3,0)` |
| **[`WallTJunctionNorth.tscn`](../../scenes/combat/walls/WallTJunctionNorth.tscn)** | `t_junction_north` | 1-thick South-branching T-junction (`!N, S, L, R`) | `RoofFill` (`32×26 px`) + `TopBorderNorth` `(2,2)` + `InnerCornerSW` `L(3,0)` + `InnerCornerSE` `R(1,0)` |
| **[`WallVertLeftEdge.tscn`](../../scenes/combat/walls/WallVertLeftEdge.tscn)** | `vert_left_edge` | East map perimeter (`x = gw - 1`) or thick wall block left edge (`N, S, !L, R`, `NE, SE`) | `RoofFill` (`26×32 px`) + `TopBorderLeft` `L(3,1)` |
| **[`WallVertRightEdge.tscn`](../../scenes/combat/walls/WallVertRightEdge.tscn)** | `vert_right_edge` | West map perimeter (`x = 0`) or thick wall block right edge (`N, S, L, !R`, `NW, SW`) | `RoofFill` (`26×32 px`) + `TopBorderRight` `R(1,1)` |
| **[`WallTJunctionEast.tscn`](../../scenes/combat/walls/WallTJunctionEast.tscn)** | `t_junction_east` | 1-thick East-branching T-junction (`N, S, !L, R`, `!NE` or `!SE`) | `RoofFill` (`26×32 px`) + `TopBorderLeft` `L(3,1)` + `InnerCornerNE` `R(1,2)` + `InnerCornerSE` `R(1,0)` |
| **[`WallTJunctionWest.tscn`](../../scenes/combat/walls/WallTJunctionWest.tscn)** | `t_junction_west` | 1-thick West-branching T-junction (`N, S, L, !R`, `!NW` or `!SW`) | `RoofFill` (`26×32 px`) + `InnerCornerNW` `L(3,2)` + `InnerCornerSW` `L(3,0)` + `TopBorderRight` `R(1,1)` |
| **[`WallVertInteriorFill.tscn`](../../scenes/combat/walls/WallVertInteriorFill.tscn)** | `vert_interior_fill` | 1-thick 4-way cross junction (`N, S, L, R`) | `RoofFill` (`32×32 px`) + `InnerCornerNW` `L(3,2)` + `InnerCornerNE` `R(1,2)` + `InnerCornerSW` `L(3,0)` + `InnerCornerSE` `R(1,0)` |
| **[`WallPerimeterNorth.tscn`](../../scenes/combat/walls/WallPerimeterNorth.tscn)** | `perimeter_north` | Flush North perimeter wall (`y = 0`) | `RoofFill` (`32×26 px`) + `TopBorder` `(2,0)` (`32×6 px`) + 2-tile-high `FrontFace` `(6,7)` (`32×64 px`) |
| **[`WallPerimeterSouth.tscn`](../../scenes/combat/walls/WallPerimeterSouth.tscn)** | `perimeter_south` | Flush South perimeter wall with 2-tile height & fade (`y = gh - 1`) | `TopBorder` `(2,0)` (`32×6 px`) + 2-tile-high `FrontFace` `(6,7)` (`32×64 px`, `5 px` solid baseboard + cutaway fade) |
| **[`WallPerimeterCornerTL.tscn`](../../scenes/combat/walls/WallPerimeterCornerTL.tscn)** | `perimeter_corner_tl` | Flush Top-Left map perimeter corner (`(0, 0)`) | `RoofFill` (`32×32 px`) + `InnerCornerSE` `R(1,0)` |
| **[`WallPerimeterCornerTR.tscn`](../../scenes/combat/walls/WallPerimeterCornerTR.tscn)** | `perimeter_corner_tr` | Flush Top-Right map perimeter corner (`(gw - 1, 0)`) | `RoofFill` (`32×32 px`) + `InnerCornerSW` `L(3,0)` |
| **[`WallPerimeterCornerBL.tscn`](../../scenes/combat/walls/WallPerimeterCornerBL.tscn)** | `perimeter_corner_bl` | Flush Bottom-Left map perimeter corner (`(0, gh - 1)`) | `RoofFill` (`26×96 px`) + `TopBorderRight` `R(1,1)` + `InnerCornerNE` `R(1,2)` + `LeftFaceTrim` `L(12,7)` |
| **[`WallPerimeterCornerBR.tscn`](../../scenes/combat/walls/WallPerimeterCornerBR.tscn)** | `perimeter_corner_br` | Flush Bottom-Right map perimeter corner (`(gw - 1, gh - 1)`) | `RoofFill` (`26×96 px`) + `TopBorderLeft` `L(3,1)` + `InnerCornerNW` `L(3,2)` + `RightFaceTrim` `R(11,7)` |

---

## 2. Inspecting & Editing Wall Pieces in the Godot 2D Editor

1. In the **FileSystem** dock, open `res://scenes/combat/walls/` and double-click any wall scene (for example, [`WallPillar1x1.tscn`](../../scenes/combat/walls/WallPillar1x1.tscn), [`WallSouthEnd1x1.tscn`](../../scenes/combat/walls/WallSouthEnd1x1.tscn), or [`WallCornerBL.tscn`](../../scenes/combat/walls/WallCornerBL.tscn)).
2. Switch to the **2D** workspace:
   - The **red `32×32 px` box** (`(0, 0)` to `(32, 32)`) shows the `1×1` logical floor cell that blocks movement and sight.
   - The **cyan horizontal line** at `y = 27` marks the top of the `5 px` wooden baseboard (`baseboard_height_px = 5.0`), which stays `100%` opaque when the upper wall fades.
   - The **two light-blue `32×32 px` boxes above** show `wy - 1` (`(0, -32)` to `(32, 0)`, upper front face) and `wy - 2` (`(0, -64)` to `(32, -32)`, top border / roof slice).
3. Click any child **`Sprite2D`** or **`ColorRect`** in the **Scene** dock:
   - Open the **Region** bottom panel (with a `Sprite2D` selected) to visually adjust its `region_rect` on `Office_Walls_32x32.png`.
   - Move, resize, reorder, or duplicate child `Sprite2D` nodes to add extra corner trim, wall cracks, windows, or decals.
4. Press **`Ctrl+S`** to save. The game shows the scene as you saved it: `RoomView` places an instance of it on every wall cell `WallAutotile` picks it for.

---

## 3. Painting Walls & Placing Custom `WallPiece` Props in a Room

### Method A: Fast Brush Painting + Automatic Neighbor Selection (Recommended)
1. Open [`res://scenes/combat/StealthSandbox.tscn`](../../scenes/combat/StealthSandbox.tscn) and select **`GroundLayer`** (`TileMapLayer`).
2. In the **TileMap** bottom panel, select **`Office_Walls_32x32.png`** (Source ID `2`) and click the **wall brush at `(6, 7)`**.
3. Paint the `1×1` floor cells where walls should stand:
   - Single isolated cell -> automatically selects [`WallPillar1x1.tscn`](../../scenes/combat/walls/WallPillar1x1.tscn).
   - Vertical 1-thick line -> Southmost cell selects [`WallSouthEnd1x1.tscn`](../../scenes/combat/walls/WallSouthEnd1x1.tscn), middle cells select [`WallVertMiddle.tscn`](../../scenes/combat/walls/WallVertMiddle.tscn), and Northmost cell selects [`WallNorthEnd1x1.tscn`](../../scenes/combat/walls/WallNorthEnd1x1.tscn).
   - Horizontal line -> ends select [`WallHorizLeftEnd.tscn`](../../scenes/combat/walls/WallHorizLeftEnd.tscn) / [`WallHorizRightEnd.tscn`](../../scenes/combat/walls/WallHorizRightEnd.tscn), middle cells select [`WallHorizMiddle.tscn`](../../scenes/combat/walls/WallHorizMiddle.tscn).
   - Intersections -> automatically select the matching L-corner or T-junction `.tscn` scene.

### Method B: Drag-and-Drop `WallPiece` Prop Override (`Props` Container)
If you want a specific cell to use a custom `WallPiece` `.tscn` scene (ignoring neighbor auto-selection for its art while still connecting to adjacent walls):
1. Drag the `.tscn` file from `res://scenes/combat/walls/` onto the **`Props`** node in [`StealthSandbox.tscn`](../../scenes/combat/StealthSandbox.tscn).
2. Snap its `position` to `(cell_x * 32, cell_y * 32)`.
3. At startup `RoomLoader` marks that cell as `TileType.WALL`, and `RoomView` shows your piece there instead of picking one.

---

## 4. Mounting Wall Cameras onto Walls

A wall camera is a `WallCameraMarker` node (`scenes/combat/room/WallCameraMarker.gd`), a child of the `Room` node like the props. Add a `Node2D`, attach the script, and snap it to the 32px grid on the wall cell it hangs on, or on the floor cell in front of a wall. In the Inspector:
- **`facing`**: which way it looks into the room. `AUTO` faces the free floor next to its wall.
- **`radius_tiles`**: how far it lights; 0 uses `wall_camera_radius_tiles` from `BalanceConfig`.
- **`cone_angle_deg`**: 360 lights all round it; less lights a cone along its facing.

In the editor it draws its cell, its facing and the reach of its light; walls do not cut that guide, the game's light does. It is not shown in the game. `RoomLoader` hangs a `WallCamera` on each marker, and the room adds them to a combat (`RoomView.add_lights_to`).

In code (tests, or a camera placed during a combat), hang one on the map and add it to the combat's light:
```gdscript
# Mounts on the South (front) face of wall (8, 6), projecting 6px into playable cell (8, 7):
var camera := WallCamera.mount(map, Vector2i(8, 6), Vector2i.DOWN, 7.0, 360.0)
sim.light.add(CameraLight.new(camera))

# `cone_angle_deg` 360.0 is a circle; below 360.0 it is a cone:
WallCamera.mount(map, Vector2i(8, 6), Vector2i.DOWN, 7.0, 145.0)
```
- **Mount Bracket & Light Origin**: `mount_edge` snaps flush to the wall surface, and `light_origin` sits **`0.1875` tiles (`6 px`) outside the wall** inside the playable floor cell.
