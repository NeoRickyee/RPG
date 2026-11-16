class_name SquadBlackboard
extends RefCounted
## What the enemy AIs of one combat tell each other. Every enemy gets the same board (`Enemy.blackboard`) and
## posts one value per key. Today only the fire escape posts its target cell. Coordinating on those posts (so
## several burning enemies do not all run for one tile) is reserved for later.

## Cell an enemy standing in fire is running to (`Vector2i`).
const KEY_FIRE_ESCAPE_TARGET: StringName = &"fire_escape_target"

var _posts: Dictionary = {} ## StringName -> Dictionary (enemy_id -> Variant)


func post(enemy_id: StringName, key: StringName, value: Variant) -> void:
	if not _posts.has(key):
		_posts[key] = {}
	(_posts[key] as Dictionary)[enemy_id] = value


func get_post(enemy_id: StringName, key: StringName, default_value: Variant = null) -> Variant:
	return (_posts.get(key, {}) as Dictionary).get(enemy_id, default_value)


func clear_post(enemy_id: StringName, key: StringName) -> void:
	if _posts.has(key):
		(_posts[key] as Dictionary).erase(enemy_id)
