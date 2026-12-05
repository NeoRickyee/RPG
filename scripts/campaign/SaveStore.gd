class_name SaveStore
extends RefCounted
## Save files (campaign.md, Saves): JSON in `directory`, each with the `version` of its layout, written to a temp
## file and renamed, so a crash mid-write never leaves a broken save. It saves anything with `to_save_dictionary`
## and loads into anything with `from_save_dictionary`. An older save is brought up to `version` on load, one
## upgrade step per version; a save older than the first step, or from a newer build, is refused.

var directory: String
## The layout written today.
var version: int
## `upgrade_steps[i]` takes a save of version `oldest_loadable + i` to the next one (`Dictionary -> Dictionary`).
## A layout change is one more step at the end.
var upgrade_steps: Array[Callable]
## The oldest version an upgrade step exists for.
var oldest_loadable: int:
	get:
		return version - upgrade_steps.size()


func _init(p_directory: String, p_version: int, p_upgrade_steps: Array[Callable] = []) -> void:
	directory = p_directory
	version = p_version
	upgrade_steps = p_upgrade_steps


## Writes what `source.to_save_dictionary()` returns, with its version, to `filename`.
func save(filename: String, source: Object) -> Error:
	var dir_err: Error = DirAccess.make_dir_recursive_absolute(directory)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err
	var data: Dictionary = source.call("to_save_dictionary")
	data["version"] = version
	var full_path: String = directory + filename
	var temp_path: String = full_path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return DirAccess.rename_absolute(temp_path, full_path)


## Reads `filename`, upgrades it and hands it to `target.from_save_dictionary`.
func load_into(filename: String, target: Object) -> Error:
	var full_path: String = directory + filename
	if not FileAccess.file_exists(full_path):
		return ERR_FILE_NOT_FOUND
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(full_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return ERR_PARSE_ERROR
	var data: Dictionary = upgrade(parsed as Dictionary)
	if data.is_empty():
		return ERR_FILE_UNRECOGNIZED
	target.call("from_save_dictionary", data)
	return OK


## `data` brought up to `version`, one step per version. `{}` when it is too old or newer than this build.
func upgrade(data: Dictionary) -> Dictionary:
	var from: int = int(data.get("version", 0))
	if from < oldest_loadable or from > version:
		return {}
	while from < version:
		data = upgrade_steps[from - oldest_loadable].call(data) as Dictionary
		from += 1
		data["version"] = from
	return data
