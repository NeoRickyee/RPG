extends GutTest
## `SaveStore`: save files with a layout version, written whole or not at all, and upgraded step by step on load.

const DIR: String = "user://test_saves/"

var store: SaveStore
## Which upgrade steps ran, in order.
var steps_run: Array[int] = []


## Something to save: one number.
class Saved:
	var value: int = 0

	func to_save_dictionary() -> Dictionary:
		return {"value": value}

	func from_save_dictionary(data: Dictionary) -> void:
		value = int(data.get("value", 0))


func before_each() -> void:
	steps_run = []
	store = SaveStore.new(DIR, 4, [_step.bind(2), _step.bind(3)] as Array[Callable])


func _step(data: Dictionary, from: int) -> Dictionary:
	steps_run.append(from)
	data["value"] = int(data.get("value", 0)) + 1
	return data


func test_a_save_loads_back() -> void:
	var saved := Saved.new()
	saved.value = 7
	assert_eq(store.save("one.sav", saved), OK, "Written")
	var loaded := Saved.new()
	assert_eq(store.load_into("one.sav", loaded), OK, "Read")
	assert_eq(loaded.value, 7, "The same value")
	assert_eq(steps_run, [] as Array[int], "No upgrade for the current version")


func test_an_older_save_runs_every_step_from_its_version_in_order() -> void:
	var upgraded: Dictionary = store.upgrade({"version": 2, "value": 0})
	assert_eq(steps_run, [2, 3] as Array[int], "From 2 to 3, then 3 to 4")
	assert_eq(int(upgraded["version"]), 4, "At the current version")
	assert_eq(int(upgraded["value"]), 2, "Each step applied")


func test_a_save_with_no_step_or_from_a_newer_build_is_refused() -> void:
	assert_eq(store.upgrade({"version": 1}), {}, "Older than the first step")
	assert_eq(store.upgrade({"version": 5}), {}, "Newer than this build")


func test_a_missing_file_is_reported() -> void:
	assert_eq(store.load_into("none.sav", Saved.new()), ERR_FILE_NOT_FOUND, "No file")
