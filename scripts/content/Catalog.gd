class_name Catalog
extends RefCounted
## Content found by scanning a folder: every resource file in it, indexed by its id. Adding a file is enough for it
## to exist in the game and in saves, which store ids. There is one catalog per kind of content (`items`,
## `enemy_types`, `trap_types`, `story_events`), made the first time it is asked for. The files are loaded then, never
## preloaded: content files name scripts that name the catalogs, and a preload would close that circle while it
## compiles. Code that needs one specific file names it in `Items`, `EnemyTypes` or `TrapTypes`.

const ITEMS_DIR: String = "res://data/items/"
const ENEMY_TYPES_DIR: String = "res://data/enemies/"
const TRAP_TYPES_DIR: String = "res://data/traps/"
const STORY_EVENTS_DIR: String = "res://data/story/"

static var _made: Dictionary[String, Catalog] = {}

## The folder it scanned and the property each file's id is in.
var directory: String
var id_property: StringName
## Every file it found, in file name order.
var all: Array[Resource] = []
var _by_id: Dictionary[StringName, Resource] = {}


## Every `Item` (`item_id`).
static func items() -> Catalog:
	return _catalog(ITEMS_DIR, &"item_id")


## Every `EnemyType` (`type_id`).
static func enemy_types() -> Catalog:
	return _catalog(ENEMY_TYPES_DIR, &"type_id")


## Every `TrapType` (`trap_kind`).
static func trap_types() -> Catalog:
	return _catalog(TRAP_TYPES_DIR, &"trap_kind")


## Every `StoryEvent` (`event_id`).
static func story_events() -> Catalog:
	return _catalog(STORY_EVENTS_DIR, &"event_id")


static func _catalog(dir: String, id: StringName) -> Catalog:
	if not _made.has(dir):
		_made[dir] = Catalog.new(dir, id)
	return _made[dir]


## Scans `p_directory` for resource files that have `p_id_property`. Two files with one id is an error; the first
## one stays.
func _init(p_directory: String, p_id_property: StringName) -> void:
	directory = p_directory
	id_property = p_id_property
	var names: Array[String] = []
	for file_name in ResourceLoader.list_directory(directory):
		if file_name.ends_with(".tres") or file_name.ends_with(".res"):
			names.append(file_name)
	names.sort()
	for file_name in names:
		var resource: Resource = load(directory + file_name)
		if resource == null or not id_property in resource:
			continue
		var id := StringName(resource.get(id_property))
		if _by_id.has(id):
			push_error("Catalog %s: %s has the id %s of another file." % [directory, file_name, id])
			continue
		_by_id[id] = resource
		all.append(resource)


## The file with this id, or null.
func find(id: StringName) -> Resource:
	return _by_id.get(id)
