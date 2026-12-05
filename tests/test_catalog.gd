extends GutTest
## `Catalog`: content found by scanning its folder, indexed by id.


func test_every_item_file_is_found_by_its_id() -> void:
	assert_eq(Catalog.items().find(&"ITEM_MOLOTOV"), Items.MOLOTOV, "The Molotov")
	assert_eq(Catalog.items().find(&"ITEM_RESONANCE_CRYSTAL"), Items.RESONANCE_CRYSTAL, "The crystal")
	assert_eq(Catalog.items().all.size(), 2, "Both files, nothing else")


func test_enemy_types_traps_and_events_are_found_the_same_way() -> void:
	assert_eq(Catalog.enemy_types().find(&"patrol"), EnemyTypes.PATROL, "The patrol")
	assert_eq(Catalog.trap_types().find(&"basic"), TrapTypes.BASIC, "The basic trap")
	assert_not_null(Catalog.story_events().find(&"room_trap_basic"), "The basic trap's event")


func test_scripts_in_the_folder_are_not_content() -> void:
	for resource in Catalog.enemy_types().all:
		assert_true(resource is EnemyType, "Only enemy types, not EnemyTypes.gd")


func test_an_unknown_id_finds_nothing() -> void:
	assert_null(Catalog.items().find(&"ITEM_NONE"), "No such item")


func test_a_catalog_is_made_once() -> void:
	assert_same(Catalog.items(), Catalog.items(), "The same catalog every time")
