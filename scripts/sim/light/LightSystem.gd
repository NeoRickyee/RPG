class_name LightSystem
extends RefCounted
## Every light in the combat (stealth.md, Vision): wall cameras, fire, and later placed cameras, thrown lights and
## arena floodlights, each a `LightSource`. Enemies in light count as detected (`PlayerSight.sees_cell`), and the
## view draws `get_shapes`. A new kind of light is a new `LightSource`.

var map: SimGridMap
## Share of a tile a light shape must cover to light it (`vision_tile_min_coverage`).
var min_coverage: float
var _sources: Array[LightSource] = []


func _init(p_map: SimGridMap, p_min_coverage: float) -> void:
	map = p_map
	min_coverage = p_min_coverage


func add(source: LightSource) -> LightSource:
	_sources.append(source)
	return source


func remove(source: LightSource) -> void:
	_sources.erase(source)


## The sources, in the order they were added; read it, do not change it.
func get_sources() -> Array[LightSource]:
	return _sources


func is_lit(cell: Vector2i) -> bool:
	for source in _sources:
		if source.is_lit(map, cell, min_coverage):
			return true
	return false


func get_shapes() -> Array[LightSource.Shape]:
	var shapes: Array[LightSource.Shape] = []
	for source in _sources:
		shapes.append_array(source.get_shapes(map))
	return shapes


## The end of tick `tick_count`: a source whose last tick it was goes out.
func tick(tick_count: int) -> void:
	for source in _sources.duplicate():
		if source.last_tick >= 0 and source.last_tick <= tick_count:
			_sources.erase(source)
