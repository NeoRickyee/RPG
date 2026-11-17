extends GutTest
## `Inventory`: what he carries, its slots, and the crystal's charge (`docs/design/items.md`).


func test_heavy_items_fill_the_heavy_slots() -> void:
	var inv := Inventory.new(2)
	assert_true(inv.add(Items.RESONANCE_CRYSTAL), "The crystal takes a heavy slot")
	assert_true(inv.add(Items.MOLOTOV), "A Molotov takes the second")
	assert_false(inv.add(Items.MOLOTOV), "No heavy slot left")
	assert_eq(inv.get_heavy_slots_used(), 2, "Both are used")


func test_he_carries_one_crystal_at_most() -> void:
	var inv := Inventory.new(3)
	inv.add(Items.RESONANCE_CRYSTAL)
	assert_false(inv.add(Items.RESONANCE_CRYSTAL), "A second crystal is refused")


func test_items_keep_the_order_he_picked_them_up_in() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.add(Items.MOLOTOV)
	assert_eq(inv.get_items(), [Items.RESONANCE_CRYSTAL, Items.MOLOTOV] as Array[Item], "Hotkey order is pick-up order")


func test_a_used_item_frees_its_slot() -> void:
	var inv := Inventory.new(1)
	inv.add(Items.MOLOTOV)
	assert_true(inv.remove(Items.MOLOTOV), "Used up")
	assert_false(inv.remove(Items.MOLOTOV), "He has none left to remove")
	assert_true(inv.add(Items.MOLOTOV), "The slot is free again")


func test_only_a_charged_crystal_can_be_spoiled() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.contaminate_crystal()
	assert_false(inv.crystal_is_contaminated, "An empty crystal cannot be spoiled")
	inv.set_crystal_charge(40.0)
	inv.contaminate_crystal()
	assert_true(inv.crystal_is_contaminated, "A charged one can")


func test_an_inventory_survives_a_save() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.add(Items.MOLOTOV)
	inv.set_crystal_charge(40.0)
	inv.contaminate_crystal()
	var copy := Inventory.new(1)
	copy.from_save_dictionary(inv.to_save_dictionary(), 1)
	assert_eq(copy.heavy_slots_max, 2, "Its slots")
	assert_eq(copy.count(Items.MOLOTOV), 1, "Its items")
	assert_true(copy.crystal_is_contaminated, "The crystal's state")
