class_name Encounter
extends Node2D
## Who and what is in a room tonight, as marker nodes placed in the room scene: a `UnitStart` for each of the
## two, an `EnemySpawn` per enemy, a `RoomTrapMarker` per trap. `populate` puts them into a `CombatSim`. A room
## with different encounters has several of these nodes and populates one.


func _ready() -> void:
	visible = false # Markers are editor guides


## Places the two of them, then adds the enemies and traps in the order of the markers.
func populate(sim: CombatSim) -> void:
	var his: UnitStart = _find_start(UnitStart.Who.PROTAGONIST)
	var hers: UnitStart = _find_start(UnitStart.Who.HEROINE)
	if his == null or hers == null:
		push_error("Encounter %s needs a UnitStart for the protagonist and one for the heroine." % name)
		return
	sim.place_units(
		his.get_cell(), EncounterMarker.FACING_VECTORS[his.facing], hers.get_cell(), EncounterMarker.FACING_VECTORS[hers.facing]
	)
	for child in get_children():
		if child is EnemySpawn:
			sim.add_enemy((child as EnemySpawn).create_enemy())
		elif child is RoomTrapMarker:
			sim.add_room_trap(StringName(child.name), (child as RoomTrapMarker).get_cell())


func _find_start(who: UnitStart.Who) -> UnitStart:
	for child in get_children():
		if child is UnitStart and (child as UnitStart).who == who:
			return child
	return null
