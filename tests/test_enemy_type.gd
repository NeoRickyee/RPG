extends GutTest
## `EnemyType`: the numbers and the behaviour of one kind of enemy (`data/enemies/`).


func test_an_enemys_numbers_come_from_its_type() -> void:
	var type := EnemyTypes.PATROL.duplicate() as EnemyType
	type.max_hp = 77.0
	type.chase_speed = EnemyType.ChaseSpeed.TWO_TILES
	var enemy := PatrolEnemy.new(&"fast", Vector2i(3, 3), Vector2.LEFT, [], type)
	assert_almost_eq(enemy.hp, 77.0, 0.01, "Its HP")
	enemy.state = Enemy.State.ALERT
	assert_eq(enemy.get_action_energy_cost(null), 60, "Its speed when chasing")


func test_an_enemy_without_a_type_is_the_standard_patrol() -> void:
	assert_almost_eq(PatrolEnemy.new(&"standard").hp, EnemyTypes.PATROL.max_hp, 0.01, "The patrol's HP")


func test_a_type_builds_an_enemy_of_its_behaviour() -> void:
	var enemy: Enemy = EnemyTypes.PATROL.create(&"made", Vector2i(2, 2), Vector2.DOWN, [Vector2i(2, 2)])
	assert_true(enemy is PatrolEnemy, "The behaviour script named in the type file")
	assert_eq(enemy.type, EnemyTypes.PATROL, "It keeps its type")
