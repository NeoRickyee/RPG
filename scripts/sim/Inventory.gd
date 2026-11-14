class_name Inventory
extends RefCounted
## What the protagonist carries: a count per `Item`, limited by heavy slots and each item's own cap
## (`docs/design/items.md`). `GameState` keeps it across days and hands it to `CombatSim`; a test gets a fresh one.
## The Resonance Crystal is the one item with state of its own, its charge, which is kept here.

signal changed()

var heavy_slots_max: int = 2
## Mana stored in the crystal (0 to `crystal_max_charge`).
var crystal_charge: float = 0.0
## A contaminated charge raises her instability instead of restoring mana.
var crystal_is_contaminated: bool = false

## Carried items in the order they were picked up (the hotkey order).
var _counts: Dictionary[Item, int] = {}


func _init(p_heavy_slots_max: int = 2) -> void:
	heavy_slots_max = p_heavy_slots_max


# ==============================================================================
# Carrying
# ==============================================================================

func count(item: Item) -> int:
	return _counts.get(item, 0)


## Carried items, in hotkey order.
func get_items() -> Array[Item]:
	var items: Array[Item] = []
	items.assign(_counts.keys())
	return items


func get_heavy_slots_used() -> int:
	var used: int = 0
	for item in _counts:
		if item.slot == Item.Slot.HEAVY:
			used += _counts[item]
	return used


func can_add(item: Item, amount: int = 1) -> bool:
	if item == null or amount <= 0:
		return false
	if item.max_carried > 0 and count(item) + amount > item.max_carried:
		return false
	return item.slot != Item.Slot.HEAVY or get_heavy_slots_used() + amount <= heavy_slots_max


## Returns false, and adds nothing, when it does not fit.
func add(item: Item, amount: int = 1) -> bool:
	if not can_add(item, amount):
		return false
	_counts[item] = count(item) + amount
	changed.emit()
	return true


## Returns false, and removes nothing, when he carries fewer than `amount`.
func remove(item: Item, amount: int = 1) -> bool:
	if amount <= 0 or count(item) < amount:
		return false
	if count(item) == amount:
		_counts.erase(item)
	else:
		_counts[item] -= amount
	changed.emit()
	return true


## Drops everything he carries. The crystal's charge is not an item and stays.
func clear() -> void:
	_counts.clear()
	changed.emit()


# ==============================================================================
# The crystal's charge
# ==============================================================================

## It has something to give her: a charge, or a contamination.
func is_crystal_loaded() -> bool:
	return crystal_charge > 0.0 or crystal_is_contaminated


func set_crystal_charge(charge: float) -> void:
	crystal_charge = maxf(0.0, charge)
	changed.emit()


## Contaminated water spoils a charged crystal he carries.
func contaminate_crystal() -> void:
	if crystal_charge <= 0.0 or count(Items.RESONANCE_CRYSTAL) <= 0:
		return
	crystal_is_contaminated = true
	changed.emit()


func empty_crystal() -> void:
	crystal_charge = 0.0
	crystal_is_contaminated = false
	changed.emit()


func get_crystal_tint(balance: BalanceConfig) -> Color:
	return balance.crystal_contaminated_tint if crystal_is_contaminated else balance.crystal_clean_tint


# ==============================================================================
# Saves
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	var items: Dictionary = {}
	for item in _counts:
		items[String(item.item_id)] = _counts[item]
	return {
		"heavy_slots_max": heavy_slots_max,
		"items": items,
		"crystal_charge": crystal_charge,
		"crystal_is_contaminated": crystal_is_contaminated,
	}


## Items the game no longer has are dropped.
func from_save_dictionary(data: Dictionary, default_heavy_slots_max: int) -> void:
	heavy_slots_max = int(data.get("heavy_slots_max", default_heavy_slots_max))
	crystal_charge = float(data.get("crystal_charge", 0.0))
	crystal_is_contaminated = bool(data.get("crystal_is_contaminated", false))
	_counts.clear()
	var items: Dictionary = data.get("items", {}) as Dictionary
	for id: String in items:
		var item: Item = Items.by_id(StringName(id))
		if item != null:
			_counts[item] = int(items[id])
	changed.emit()
