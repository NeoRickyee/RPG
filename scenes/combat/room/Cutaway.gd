class_name Cutaway
extends RefCounted
## Tall props and walls open up in front of whoever the player knows about. A tall prop fades while a known tile
## lies behind it (`RoomProp.get_fade_offsets`). Walls fade through the lit shader's lobes: a large one over every
## known tile (his and hers slightly larger), a small one over each intent waypoint, and one in front of every
## wall camera. A lobe fades only walls at or south of its own row, so someone in front of a wall never opens it.
## It reads only the `TacticalReadout`, so a fade never opens over someone hidden.

## The lit shader takes this many lobes.
const MAX_LOBES: int = 24


## A hole in the walls in front of someone or something worth seeing.
class Lobe:
	var cell: Vector2i ## Who or what it is for. Only walls at or south of this row fade
	var center_px: Vector2
	var r_inner_px: float
	var r_outer_px: float

	func _init(p_cell: Vector2i, p_center_px: Vector2, p_r_inner_px: float, p_r_outer_px: float) -> void:
		cell = p_cell
		center_px = p_center_px
		r_inner_px = p_r_inner_px
		r_outer_px = p_r_outer_px


## The lobes of the last `update`.
var lobes: Array[Lobe] = []

var _material: ShaderMaterial
var _prop_anchors: Dictionary[RoomProp, Vector2i]
var _cameras: Array[WallCamera]


func _init(material: ShaderMaterial, prop_anchors: Dictionary[RoomProp, Vector2i], cameras: Array[WallCamera]) -> void:
	_material = material
	_prop_anchors = prop_anchors
	_cameras = cameras


## Opens the room in front of everyone and everything `readout` knows about.
func update(readout: TacticalReadout) -> void:
	for prop: RoomProp in _prop_anchors:
		prop.set_faded(is_prop_occluding(prop, readout.known_cells))
	lobes = build_lobes(readout)
	var packed: Array[Vector4] = []
	var source_bottom_y: Array[float] = []
	for i in range(MAX_LOBES):
		if i < lobes.size():
			var lobe: Lobe = lobes[i]
			packed.append(Vector4(lobe.center_px.x, lobe.center_px.y, lobe.r_inner_px, lobe.r_outer_px))
			source_bottom_y.append(float(lobe.cell.y + 1) * Grid.TILE_PX)
		else:
			packed.append(Vector4.ZERO)
			source_bottom_y.append(999999.0)
	_material.set_shader_parameter("fade_lobe_count", mini(lobes.size(), MAX_LOBES))
	_material.set_shader_parameter("fade_lobes", packed)
	_material.set_shader_parameter("fade_lobe_source_bottom_y", source_bottom_y)


func is_prop_occluding(prop: RoomProp, known_cells: Array[Vector2i]) -> bool:
	for offset in prop.get_fade_offsets():
		if known_cells.has(_prop_anchors[prop] + offset):
			return true
	return false


func build_lobes(readout: TacticalReadout) -> Array[Lobe]:
	var result: Array[Lobe] = []
	var his: Vector2i = readout.known_cells[0] if not readout.known_cells.is_empty() else Grid.NO_CELL
	for cell in readout.known_cells:
		var is_friendly: bool = cell == his or cell == readout.heroine_cell
		result.append(Lobe.new(cell, _cell_center(cell) + Vector2(0.0, -10.0), 26.0 if is_friendly else 24.0, 58.0 if is_friendly else 54.0))
	var seen: Array[Vector2i] = readout.known_cells.duplicate()
	for cell in readout.intent_waypoints():
		if not seen.has(cell):
			seen.append(cell)
			result.append(Lobe.new(cell, _cell_center(cell) + Vector2(0.0, -6.0), 16.0, 38.0))
	for camera in _cameras:
		result.append(Lobe.new(camera.playable_cell, camera.light_origin * Grid.TILE_PX + Vector2(0.0, -8.0), 32.0, 70.0))
	return result


static func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * Grid.TILE_PX
