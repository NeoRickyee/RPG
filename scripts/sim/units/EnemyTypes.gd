class_name EnemyTypes
extends RefCounted
## The kinds of enemy code names by hand: the standard patrol, which an enemy built without a type is. Every kind is
## in `Catalog.enemy_types()`. Treat this as a constant.

static var PATROL: EnemyType = Catalog.enemy_types().find(&"patrol") as EnemyType
