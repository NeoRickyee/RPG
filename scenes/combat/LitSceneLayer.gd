class_name LitSceneLayer
extends Node2D
## The Y-sorted layer of walls, wall cameras, props and pawns. Each is drawn by its own small node with its own
## material that knows the thing's ground line (`base_y`), so `scene_lit.gdshader` lights it by its footprint:
## a guard or cabinet half inside the light is lit only on that half. The drawing itself stays in
## `SandboxRenderer` / `WallRenderer`. (The shader cannot read a node's position from `MODEL_MATRIX`, because the
## renderer may flatten transforms, so the ground line is passed as a uniform.)

const SHADER: Shader = preload("res://shaders/scene_lit.gdshader")
## Canvas px from an item's sort key (`DrawItem.y`) to the line its pixels read the light on.
const STRUCTURE_BASE_BIAS: float = -2.0 ## The key is the south edge of the footprint; read just inside it
const CHARACTER_BASE_BIAS: float = -14.0 ## The key is 14 px below the feet; read at the feet


## One drawn thing. `draw_fn(canvas)` draws in the parent's coordinates.
class DrawnItem:
	extends Node2D
	var draw_fn: Callable
	var light_version: int = -1

	func _init() -> void:
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("sample_at_base", true)
		material = mat

	func _draw() -> void:
		if draw_fn.is_valid():
			draw_set_transform(-position)
			draw_fn.call(self)


## Material for the floor (each pixel reads the light where it is).
var floor_material: ShaderMaterial = null
var _pool: Array[DrawnItem] = []
var _light_mask: Texture2D = null
var _light_version: int = 0
var _grid_origin := Vector2.ZERO
var _grid_size := Vector2.ONE
var _tile_canvas_px: float = 64.0


func _init() -> void:
	y_sort_enabled = true
	floor_material = ShaderMaterial.new()
	floor_material.shader = SHADER
	floor_material.set_shader_parameter("sample_at_base", false)


## Points every material at the light mask and the grid's canvas rectangle.
func set_light(mask: Texture2D, grid: TacticalGrid) -> void:
	_light_mask = mask
	_grid_origin = grid.position
	_tile_canvas_px = float(grid.tile_size) * grid.scale.y
	_grid_size = Vector2(grid.grid_width, grid.grid_height) * float(grid.tile_size) * grid.scale
	_light_version += 1
	_apply_light_uniforms(floor_material)


## Shows `items` (from `SandboxRenderer.build_items`), reusing nodes.
func show_items(items: Array[SandboxRenderer.DrawItem], grid: TacticalGrid, sim: CombatSim, show_telemetry: bool) -> void:
	var cutaway: Dictionary = WallRenderer.cutaway_shader_params(grid, grid.position, grid.scale)
	var no_cutaway := {"fade_lobe_count": 0}
	while _pool.size() < items.size():
		var node := DrawnItem.new()
		_pool.append(node)
		add_child(node)
	for i in range(_pool.size()):
		var node: DrawnItem = _pool[i]
		if i >= items.size():
			node.visible = false
			node.draw_fn = Callable()
			continue
		var item: SandboxRenderer.DrawItem = items[i]
		var mat := node.material as ShaderMaterial
		if node.light_version != _light_version:
			_apply_light_uniforms(mat)
			node.light_version = _light_version
		var is_structure: bool = item.footprint_rows > 0
		mat.set_shader_parameter("base_y", item.y + (STRUCTURE_BASE_BIAS if is_structure else CHARACTER_BASE_BIAS))
		mat.set_shader_parameter("footprint_depth", float(item.footprint_rows) * _tile_canvas_px - 4.0 if is_structure else 0.0)
		for key in (cutaway if is_structure else no_cutaway):
			mat.set_shader_parameter(key, (cutaway if is_structure else no_cutaway)[key])
		node.visible = true
		node.position = Vector2(0.0, item.y)
		node.draw_fn = SandboxRenderer.draw_item.bind(grid, sim, item, show_telemetry)
		node.queue_redraw()


func _apply_light_uniforms(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("light_mask", _light_mask)
	mat.set_shader_parameter("grid_origin", _grid_origin)
	mat.set_shader_parameter("grid_size", _grid_size)
