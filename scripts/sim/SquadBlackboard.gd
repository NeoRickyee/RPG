class_name SquadBlackboard
extends RefCounted
## Parameters the enemy AIs of one combat share. Every enemy gets the same board (`Enemy.blackboard`).
## - Shared values: one value per key for the whole squad.
## - Posts: one value per enemy per key, readable by every enemy (`get_posts`).
## Today only the fire escape posts its target cell. Coordinating on those posts (so several burning enemies
## do not all run for one tile) is reserved for later; the data is already there to read.

## Cell an enemy standing in fire is running to (`Vector2i`).
const KEY_FIRE_ESCAPE_TARGET: StringName = &"fire_escape_target"

var _shared: Dictionary = {} ## StringName -> Variant
var _posts: Dictionary = {} ## StringName -> Dictionary (enemy_id -> Variant)


func set_shared(key: StringName, value: Variant) -> void:
	_shared[key] = value


func get_shared(key: StringName, default_value: Variant = null) -> Variant:
	return _shared.get(key, default_value)


func post(enemy_id: StringName, key: StringName, value: Variant) -> void:
	if not _posts.has(key):
		_posts[key] = {}
	(_posts[key] as Dictionary)[enemy_id] = value


func get_post(enemy_id: StringName, key: StringName, default_value: Variant = null) -> Variant:
	return (_posts.get(key, {}) as Dictionary).get(enemy_id, default_value)


## Every enemy's post under `key` (enemy_id -> value). Read-only copy.
func get_posts(key: StringName) -> Dictionary:
	return (_posts.get(key, {}) as Dictionary).duplicate()


func clear_post(enemy_id: StringName, key: StringName) -> void:
	if _posts.has(key):
		(_posts[key] as Dictionary).erase(enemy_id)


func clear() -> void:
	_shared.clear()
	_posts.clear()
