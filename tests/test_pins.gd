extends "res://tests/SimTest.gd"
## Pins (`PinSystem`, and contact in `CombatSim`): fight or pin on contact, the climb to a Peak, self-unpin,
## the crystal rescue, room traps, and what happens when he is the one held (`docs/design/combat.md`).


## Her instability at which she is TIER_2: too compromised to break free on her own.
const TIER_2_INSTABILITY: float = 55.0


## She is held by nothing in particular (as by a trap) at TIER_2, in the open room.
func _pin_her_at_tier_2() -> void:
	use_open_room()
	body.add_instability(TIER_2_INSTABILITY)
	pin_her()


## A hunter pins him while she is held elsewhere at TIER_2.
func _hunter_pins_him() -> Enemy:
	scene([
		"##############",
		"#............#",
		"#..&......@a.#",
		"#............#",
		"##############",
	], {"a": Vector2.LEFT})
	body.add_instability(TIER_2_INSTABILITY)
	pin_her()
	var hunter: Enemy = enemy(&"a")
	alert(hunter, sim.protagonist)
	remember(hunter, sim.heroine)
	pass_tick()
	return hunter


## A room trap on the only tile between them, with her at TIER_2.
func _a_trap_between_them() -> void:
	scene([
		"#####",
		"#&^@#",
		"#####",
		"#####",
	])
	body.add_instability(TIER_2_INSTABILITY)


## An enemy on her back tile (above her; she faces down) pins her at TIER_2 with him next to her.
func _pinned_from_her_blind_spot() -> Enemy:
	scene([
		"#######",
		"#.....#",
		"#..a..#",
		"#..&@.#",
		"#.....#",
		"#######",
	], {"&": Vector2.DOWN})
	body.add_instability(TIER_2_INSTABILITY)
	var pinner: Enemy = chaser(&"a")
	sim.detection.check_contact(pinner)
	return pinner


## She is let go, calm again, and goes for the enemy holding him until it lets go of him.
func _she_comes_for_him() -> void:
	free_her()
	body.add_instability(-body.instability_gauge)
	tick_until(func() -> bool: return not sim.pins.is_held(sim.protagonist))


# ==============================================================================
# Fight or pin
# ==============================================================================

## The enemy drawn as `id` has seen her and reaches her now.
func _contact(id: StringName) -> Enemy:
	var attacker: Enemy = chaser(id)
	sim.detection.check_contact(attacker)
	return attacker


func test_contact_on_her_front_tile_starts_a_fight() -> void:
	scene([
		"#####",
		"#.&a#",
		"#...#",
		"#.@.#",
		"#####",
	])
	var front: Enemy = _contact(&"a")
	assert_true(sim.fights.has(front), "In front of her: a fight")
	assert_false(sim.pins.is_held(sim.heroine), "No pin")


func test_contact_on_her_back_tile_pins_her() -> void:
	scene([
		"#####",
		"#a&.#",
		"#...#",
		"#.@.#",
		"#####",
	])
	var back: Enemy = _contact(&"a")
	assert_eq(her_holder(), back, "From behind: a pin")


func test_contact_on_her_side_tile_starts_a_fight() -> void:
	# The tile above her is outside her cone; contact reads the tile, not what she sees.
	scene([
		"#####",
		"#.a.#",
		"#.&.#",
		"#.@.#",
		"#####",
	])
	var beside: Enemy = _contact(&"a")
	assert_true(sim.fights.has(beside), "Beside her: a fight")
	assert_false(sim.pins.is_held(sim.heroine), "No pin")
	assert_eq(beside.facing, Vector2.DOWN, "It turns to her")


## A chaser at `speed` three tiles behind her, with him leading her down a long corridor.
func _chased_down_a_corridor(speed: EnemyType.ChaseSpeed) -> Enemy:
	scene([
		"####################",
		"#a..&@.............#",
		"####################",
		"####################",
	], {}, {"a": type_with_chase_speed(speed)})
	return chaser(&"a")


func test_a_chaser_no_faster_than_her_never_catches_her_while_she_keeps_moving() -> void:
	var behind: Enemy = _chased_down_a_corridor(EnemyType.ChaseSpeed.ONE_TILE)
	for _i in range(8):
		walk(Vector2i.RIGHT)
	assert_false(sim.pins.is_held(sim.heroine), "Never caught")
	assert_eq(sim.heroine.cell.x - behind.cell.x, 3, "It is as far behind as it started")


func test_a_faster_chaser_catches_her_and_pins_her_from_behind() -> void:
	var behind: Enemy = _chased_down_a_corridor(EnemyType.ChaseSpeed.TWO_TILES)
	for _i in range(6):
		if sim.pins.is_held(sim.heroine):
			break
		walk(Vector2i.RIGHT)
	assert_eq(her_holder(), behind, "It closed the gap while she walked away from it")
	assert_eq(sim.heroine.side_of(behind.cell), Unit.Side.BACK, "And reached her back tile")


func test_an_enemy_that_goes_alert_next_to_her_grabs_her_on_that_tick() -> void:
	scene([
		"#######",
		"#.a&@.#",
		"#.....#",
		"#######",
	], {"a": Vector2.RIGHT})
	hold_her_still()
	var noticing: Enemy = enemy(&"a")
	noticing.evaluate_vision(sim.world) # Its first sighting: `?`
	pass_tick()
	assert_eq(noticing.state, Enemy.State.ALERT, "Still in sight at the end of the tick: `!`")
	assert_eq(her_holder(), noticing, "And it grabs her from her back tile at once")


func test_collapsed_she_is_pinned_even_from_the_front() -> void:
	scene([
		"#####",
		"#.&a#",
		"#...#",
		"#.@.#",
		"#####",
	])
	body.trigger_peak()
	var front: Enemy = _contact(&"a")
	assert_eq(her_holder(), front, "She cannot fight, so contact pins her")


func test_a_second_enemy_behind_her_pins_her_mid_fight() -> void:
	scene([
		"######",
		"#.a..#",
		"#.&.@#",
		"#.b..#",
		"######",
	], {"&": Vector2.UP})
	var first: Enemy = _contact(&"a")
	assert_true(sim.fights.has(first), "The one in front fights her")
	_contact(&"b")
	assert_true(sim.pins.is_held(sim.heroine), "The one behind pins her")
	assert_eq(first.state, Enemy.State.ALERT, "The interrupted fighter is back to ALERT")
	assert_false(sim.world.is_heroine_fighting(), "The fight is over")


# ==============================================================================
# The pin itself
# ==============================================================================

func test_each_pinned_tick_adds_instability_until_the_peak_ends_the_pin() -> void:
	_pin_her_at_tier_2()
	pass_tick()
	assert_approx(body.instability_gauge, TIER_2_INSTABILITY + balance.pins.pin_instability_per_tick, "One tick of pin_instability_per_tick")
	assert_true(sim.pins.is_held(sim.heroine), "Still pinned below 100")
	pass_tick() # 85
	pass_tick() # 100: Peak
	assert_false(sim.pins.is_held(sim.heroine), "The pin ends when instability reaches 100")
	assert_eq(pin_resolutions(), [PinSystem.Resolution.PEAK], "It ended by her Peak")
	assert_approx(body.instability_gauge, 100.0, "Instability is held at 100 through the collapse")


func test_a_healthy_heroine_breaks_free_after_the_unpin_delay() -> void:
	use_open_room()
	pin_her()
	var total_before: float = body.mana_total
	pass_tick()
	assert_false(sim.pins.is_held(sim.heroine), "At TIER_4 she breaks free after one pinned tick")
	assert_eq(pin_resolutions(), [PinSystem.Resolution.SELF_UNPIN], "It ended by a self-unpin")
	assert_approx(body.mana_total, total_before - balance.pins.self_unpin_mana_cost, "Which costs self_unpin_mana_cost")


func test_below_tier_3_she_cannot_break_free() -> void:
	use_open_room()
	body.add_instability(45.0) # TIER_3 now, but the first pinned tick adds 15 and drops her to TIER_2
	pin_her()
	pass_tick()
	assert_true(sim.pins.is_held(sim.heroine), "She needs a rescue")
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_EXPOSED_CONTACT, "The grab state follows her tier")


func test_a_first_pin_never_reaches_hard_escalation() -> void:
	_pin_her_at_tier_2()
	var highest: int = 0
	while sim.pins.is_held(sim.heroine):
		highest = maxi(highest, int(sim.pins.grab_state(sim.heroine)))
		pass_tick()
	assert_true(highest < PinSystem.GrabState.GRAB_HARD_ESCALATION, "It resolves at the Peak first")


func test_a_pin_during_the_collapse_is_hard_escalation() -> void:
	use_open_room()
	body.trigger_peak()
	pin_her()
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_HARD_ESCALATION, "Pinned again at TIER_0")


func test_a_pin_holds_through_the_collapse_without_a_second_peak() -> void:
	use_open_room()
	body.add_instability(100.0)
	pin_her()
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks - 1):
		pass_tick()
		assert_true(sim.pins.is_held(sim.heroine), "The pin holds")
		assert_approx(body.instability_gauge, 100.0, "The pin cannot push her past 100 while she is collapsed")
	assert_eq(sim.log.of_kind(CombatEvents.Peak).size(), 1, "No second Peak")


func test_a_pin_carries_on_under_the_normal_rules_once_she_stands_up() -> void:
	use_open_room()
	body.add_instability(100.0)
	pin_her()
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks):
		pass_tick()
	assert_false(sim.condition.is_down, "She stood up")
	assert_approx(body.mana_total, 90.0, "The Peak reset applied: 100 * 0.75 + 15")
	assert_approx(body.instability_gauge, balance.mana.peak_instability_reset + balance.pins.pin_instability_per_tick, "The pin adds its tick on the same tick")
	assert_true(sim.pins.is_held(sim.heroine), "Below TIER_3 she cannot break free")
	tick_until(func() -> bool: return not sim.pins.is_held(sim.heroine))
	assert_eq(sim.log.of_kind(CombatEvents.Peak).size(), 2, "The pin climbs to the next Peak")


func test_the_rescue_window_is_her_instability_alone() -> void:
	use_open_room()
	body.add_instability(55.0)
	pin_her()
	assert_eq(sim.pins.ticks_to_peak(sim.heroine), 3, "ceil((100 - 55) / 15) ticks until the Peak")


func test_the_grab_state_follows_her_outfit_tier() -> void:
	use_open_room()
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_NONE, "Nobody holds her")
	pin_her()
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_OVER_CLOTHES, "Pinned at TIER_4")
	body.add_instability(55.0)
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_EXPOSED_CONTACT, "The same pin at TIER_2")


## She collapses and the enemy above her grabs her during the collapse: grab tier 0.
func _held_down() -> Enemy:
	scene([
		"######",
		"#.a..#",
		"#.&.@#",
		"#....#",
		"######",
	])
	body.trigger_peak()
	var holder: Enemy = enemy(&"a")
	alert(holder, sim.heroine)
	sim.pins.grab(holder, sim.heroine)
	return holder


func test_an_enemy_that_grabs_her_while_she_is_down_holds_her_down() -> void:
	_held_down()
	assert_true(sim.pins.holds_down(sim.heroine), "Grab tier 0")
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks):
		pass_tick()
	assert_eq(sim.log.of_kind(CombatEvents.CollapseEnded).size(), 1, "Her collapse ends and the reset applies")
	assert_true(sim.condition.is_down, "But she stays down")
	assert_eq(sim.log.of_kind(CombatEvents.StoodUp).size(), 0, "She has not stood up")
	assert_true(sim.pins.is_held(sim.heroine), "And she cannot break free at TIER_3")
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_HARD_ESCALATION, "It stays hard escalation")


func test_held_down_she_climbs_to_her_next_peak() -> void:
	_held_down()
	tick_until(func() -> bool: return sim.log.of_kind(CombatEvents.Peak).size() >= 2, 30)
	assert_eq(sim.log.of_kind(CombatEvents.Peak).size(), 2, "The hold Peaks her again")


func test_she_stands_up_at_once_when_what_held_her_down_lets_go() -> void:
	var holder: Enemy = _held_down()
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks):
		pass_tick()
	sim.pins.release(sim.pins.holds_on(sim.heroine)[0], PinSystem.Resolution.FIRE)
	assert_false(sim.condition.is_down, "Up on the same tick")
	assert_true(sim.condition.is_weakened(), "Weakened")
	assert_true(holder.is_active(), "Its holder is still up")


func test_pinned_she_stays_where_she_is_when_he_walks_away() -> void:
	scene([
		"######",
		"#..@.#",
		"#.a..#",
		"#.&..#",
		"#....#",
		"######",
	], {"&": Vector2.DOWN})
	var held_on: Vector2i = sim.heroine.cell
	body.add_instability(TIER_2_INSTABILITY)
	_contact(&"a")
	walk(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, held_on, "She does not follow")
	assert_true(sim.pins.is_held(sim.heroine), "Walking away does not end the pin")


func test_her_peak_drops_the_pinner_and_a_second_enemy_pins_her_at_once() -> void:
	# He is behind a wall, so the second enemy never goes for him while it waits.
	scene([
		"##########",
		"#..#...a.#",
		"#.@#...&.#",
		"#..#...b.#",
		"##########",
	], {"a": Vector2.LEFT, "b": Vector2.LEFT, "&": Vector2.DOWN}) # a is on her back tile, b on her front tile
	var second: Enemy = chaser(&"b")
	body.add_instability(TIER_2_INSTABILITY)
	var first: Enemy = _contact(&"a")
	assert_eq(her_holder(), first, "The first pins her from her blind spot")
	for _i in range(3):
		pass_tick()
	assert_false(first.is_active(), "Her Peak drops the enemy holding her")
	assert_true(second.is_active(), "The other is neither dropped nor pushed back")
	assert_eq(her_holder(), second, "It pins her during the collapse")


func test_an_enemy_going_for_her_never_restrains_him() -> void:
	scene([
		"########",
		"#......#",
		"#......#",
		"#..&@a.#",
		"#......#",
		"########",
	], {"&": Vector2.LEFT, "a": Vector2.LEFT})
	var pinner: Enemy = chaser(&"a")
	body.add_instability(TIER_2_INSTABILITY)
	pass_tick()
	assert_true(sim.pins.is_held(sim.heroine), "It reaches her and pins her from behind")
	assert_false(sim.pins.is_held(sim.protagonist), "He was in the way, not the target")
	tick_until(func() -> bool: return not sim.pins.is_held(sim.heroine), 5)
	assert_false(pinner.is_active(), "Her Peak drops it")
	assert_false(sim.pins.is_held(sim.protagonist), "He is still free")


# ==============================================================================
# Rescue
# ==============================================================================

func test_stepping_onto_her_does_not_shove_the_attacker_off() -> void:
	var pinner: Enemy = _pinned_from_her_blind_spot()
	walk(Vector2i.LEFT)
	assert_true(sim.pins.is_held(sim.heroine), "She is still pinned")
	assert_true(pinner.is_active(), "The attacker is untouched")


func test_the_crystal_frees_her_and_its_burst_drops_her_attacker() -> void:
	var pinner: Enemy = _pinned_from_her_blind_spot()
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "He hands her the crystal")
	assert_false(sim.pins.is_held(sim.heroine), "She is free")
	assert_eq(pin_resolutions(), [PinSystem.Resolution.CRYSTAL], "By the crystal")
	assert_false(pinner.is_active(), "The crystal's unpin_damage drops an enemy of the standard kind")
	assert_approx(inventory.crystal_charge, 0.0, "The charge is spent")


func test_a_room_trap_pins_her_once_under_the_normal_rules() -> void:
	_a_trap_between_them()
	pass_tick() # She walks back to him, onto the trap
	assert_true(sim.pins.is_held(sim.heroine), "The trap pins her")
	assert_eq(sim.pins.holds_on(sim.heroine)[0].trap_id, trap().trap_id, "PinSystem records the trap as the holder")
	assert_true(her_holder() == null, "No enemy holds her")
	assert_false(trap().armed, "A trap works once")


func test_freed_from_a_trap_she_has_nobody_to_fight() -> void:
	_a_trap_between_them()
	pass_tick()
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "He hands her the crystal")
	assert_false(sim.pins.is_held(sim.heroine), "She breaks free of the trap")
	assert_false(sim.world.is_heroine_fighting(), "A trap leaves no fight behind")


# ==============================================================================
# He is the one held
# ==============================================================================

func test_while_she_is_pinned_an_enemy_goes_for_him_and_holds_him() -> void:
	var hunter: Enemy = _hunter_pins_him()
	assert_eq(hunter.select_chase_target(sim.world), sim.protagonist, "She is pinned: he is the target")
	assert_true(sim.pins.is_held(sim.protagonist), "Contact pins him")
	assert_eq(his_holder(), hunter, "PinSystem records who holds him")


func test_she_frees_him_by_striking_his_attacker_from_beside_him() -> void:
	# He is between her and it: she reaches the tile next to him, which is next to the two of them.
	var hunter: Enemy = _hunter_pins_him()
	_she_comes_for_him()
	assert_false(sim.pins.is_held(sim.protagonist), "Her strike makes it let him go")
	assert_true(Grid.is_next_to(sim.heroine.cell, sim.protagonist.cell), "She struck from beside him")
	assert_lt(hunter.hp, hunter.type.max_hp, "It took her hit")
	assert_true(sim.protagonist.is_downed, "He stays down")
	var his: Vector2i = sim.protagonist.cell
	pass_tick()
	assert_true(sim.fights.has(hunter), "It comes for her over him and fights her")
	assert_eq(hunter.cell, his, "Standing on his tile")
	assert_eq(sim.protagonist.cell, his, "Stepped over, not shoved aside")


func test_downed_he_cannot_move_or_use_items_but_time_passes() -> void:
	_hunter_pins_him()
	_she_comes_for_him()
	var cell: Vector2i = sim.protagonist.cell
	var tick: int = sim.tick_count
	assert_false(walk(Vector2i.LEFT), "He cannot move")
	assert_eq(sim.protagonist.cell, cell, "He stays put")
	assert_eq(sim.tick_count, tick + 1, "The key still advanced one tick")
	assert_false(use_item(Items.RESONANCE_CRYSTAL), "He cannot use items")


func test_she_wins_the_fight_and_brings_him_back_for_mana() -> void:
	var hunter: Enemy = _hunter_pins_him()
	_she_comes_for_him()
	var mana_before_fight: float = body.mana_total
	tick_until(func() -> bool: return not hunter.is_active())
	assert_false(hunter.is_active(), "She wins the fight")
	assert_true(body.mana_total < mana_before_fight, "Its hits cost her mana")
	var mana_before_revive: float = body.mana_total
	tick_until(func() -> bool: return not sim.protagonist.is_downed, 20)
	assert_true(sim.log.last_of_kind(CombatEvents.ProtagonistRevived) != null and not sim.protagonist.is_downed, "She goes to him and brings him back")
	assert_eq(map.manhattan_distance(sim.heroine.cell, sim.protagonist.cell), 1, "From next to him")
	assert_approx(mana_before_revive - body.mana_total, balance.fights.protagonist_revive_mana_cost, "For protagonist_revive_mana_cost", 0.5)
	assert_true(walk(Vector2i.UP) or walk(Vector2i.DOWN), "He can move again")


func test_his_holder_lets_him_go_for_a_tier_0_heroine() -> void:
	scene([
		"##############",
		"#......&.....#",
		"#.........@a.#",
		"#............#",
		"##############",
	], {"a": Vector2.LEFT})
	var holder: Enemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.pins.grab(holder, sim.protagonist)
	body.trigger_peak() # Collapsed at TIER_0, inside its cone
	pass_tick()
	assert_false(sim.pins.is_held(sim.protagonist), "It lets him go when it sees her at TIER_0")
	assert_eq(holder.select_chase_target(sim.world), sim.heroine, "And goes for her")
	tick_until(func() -> bool: return sim.pins.is_held(sim.heroine), 10)
	assert_eq(her_holder(), holder, "It pins her during the collapse")
	assert_eq(sim.pins.grab_state(sim.heroine), PinSystem.GrabState.GRAB_HARD_ESCALATION, "Which is the TIER_0 grab")


func test_she_frees_him_from_its_side_and_fights_it_on_that_tick() -> void:
	scene([
		"##########",
		"#&....a@.#",
		"##########",
		"##########",
	], {"a": Vector2.RIGHT})
	body.add_instability(TIER_2_INSTABILITY)
	pin_her()
	var holder: Enemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.detection.check_contact(holder)
	assert_true(sim.pins.is_held(sim.protagonist), "It holds him")
	_she_comes_for_him()
	assert_true(Grid.is_next_to(sim.heroine.cell, holder.cell), "She reached it")
	assert_true(sim.fights.has(holder), "It let him go and fights her at once")


func test_only_kinds_that_say_so_grab_him_while_he_is_down() -> void:
	var grabber := type_with_hp(EnemyTypes.PATROL.max_hp)
	grabber.grabs_downed_protagonist = true
	scene([
		"########",
		"#.ab@..#",
		"########",
		"#&######",
		"########",
	], {"a": Vector2.RIGHT, "b": Vector2.RIGHT}, {"b": grabber})
	down_him()
	for id: StringName in [&"a", &"b"]:
		alert(enemy(id), sim.protagonist)
	sim.detection.check_contact(enemy(&"a"))
	assert_false(sim.pins.is_held(sim.protagonist), "Not a kind that grabs him lying down")
	sim.detection.check_contact(enemy(&"b"))
	assert_eq(his_holder(), enemy(&"b"), "This kind does")


func test_a_big_enemy_makes_contact_with_whichever_tile_reaches_her() -> void:
	scene([
		"########",
		"#.....&#",
		"#..@...#",
		"########",
	], {"&": Vector2.LEFT})
	var wide: Enemy = wide_chaser(Vector2i(4, 1)) # Its right tile is her front tile; its anchor is not next to her
	sim.detection.check_contact(wide)
	assert_true(sim.fights.has(wide), "A fight, from her front")


# ==============================================================================
# Holds: bursts, traps and how a hold ends
# ==============================================================================

## Her alone in an open room, with a guard above her (she faces down, so it is on her back tile), at full strength.
func _her_with_a_guard_behind(type: EnemyType = null) -> Enemy:
	scene([
		"#######",
		"#.....#",
		"#..a..#",
		"#..&..#",
		"#.....#",
		"#....@#",
		"#######",
	], {"&": Vector2.DOWN}, {"a": type} if type != null else {})
	return enemy(&"a")


func test_a_self_unpin_deals_self_unpin_damage_to_her_holder() -> void:
	var holder: Enemy = _her_with_a_guard_behind(type_with_hp(60.0))
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	pass_tick()
	assert_eq(pin_resolutions(), [PinSystem.Resolution.SELF_UNPIN], "She broke free")
	assert_true(holder.hp <= 60.0 - balance.pins.self_unpin_damage, "Its share of self_unpin_damage, at least")


func test_a_boss_takes_peak_discharge_damage_and_keeps_holding_her_if_it_survives() -> void:
	var boss_kind := type_with_hp(200.0)
	boss_kind.resists_peak_discharge = true
	var boss: Enemy = _her_with_a_guard_behind(boss_kind)
	alert(boss, sim.heroine)
	sim.detection.check_contact(boss)
	body.trigger_peak()
	assert_approx(boss.hp, 200.0 - balance.pins.peak_discharge_damage, "peak_discharge_damage")
	assert_eq(her_holder(), boss, "Still holding her")


func test_a_trap_lets_go_by_itself_after_its_hold_ticks() -> void:
	use_open_room()
	body.add_instability(55.0) # Too weak to matter: she cannot break free of a trap anyway
	trap_her()
	for _i in range(TrapTypes.BASIC.hold_ticks - 1):
		pass_tick()
	assert_true(sim.pins.is_held_by_trap(sim.heroine), "Held until the last tick")
	pass_tick()
	assert_false(sim.pins.is_held(sim.heroine), "Then it lets go")
	assert_eq(pin_resolutions(), [PinSystem.Resolution.EXPIRED], "By itself")


func test_she_cannot_break_free_of_a_trap_even_at_full_strength() -> void:
	use_open_room()
	trap_her()
	pass_tick()
	pass_tick()
	assert_true(sim.pins.is_held(sim.heroine), "Past the unpin delay at TIER_4, still held")


func test_the_basic_trap_adds_no_instability_and_an_enemy_with_it_adds_its_own() -> void:
	var holder: Enemy = _her_with_a_guard_behind()
	trap_her()
	assert_eq(sim.pins.instability_per_tick(sim.heroine), 0.0, "The basic trap alone: 0")
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	assert_eq(sim.pins.holders_of(sim.heroine), [holder] as Array[Enemy], "It holds her together with the trap")
	assert_eq(sim.pins.instability_per_tick(sim.heroine), balance.pins.pin_instability_per_tick, "With an enemy: its rate, once")


func test_held_by_a_trap_she_is_grabbed_from_any_side() -> void:
	var holder: Enemy = _her_with_a_guard_behind()
	put(sim.heroine, sim.heroine.cell, Vector2.UP) # It is on her front tile
	trap_her()
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	assert_eq(her_holder(), holder, "Grabbed from the front: no fight")


func test_a_trap_can_keep_every_enemy_off_her_and_set_its_own_rate_with_one() -> void:
	var holder: Enemy = _her_with_a_guard_behind()
	var lonely := TrapTypes.BASIC.duplicate() as TrapType
	lonely.joining = TrapType.Joining.NONE
	trap_her(lonely)
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	assert_true(sim.pins.holders_of(sim.heroine).is_empty(), "No enemy joins this trap")
	free_her()
	var harsh := TrapTypes.BASIC.duplicate() as TrapType
	harsh.sets_rate_with_enemy = true
	harsh.instability_with_enemy_per_tick = 30.0
	trap_her(harsh)
	sim.detection.check_contact(holder)
	assert_eq(sim.pins.instability_per_tick(sim.heroine), 30.0, "Its own rate with an enemy")


func test_a_trap_holds_on_through_her_peak() -> void:
	use_open_room()
	trap_her()
	body.trigger_peak()
	assert_true(sim.pins.is_held_by_trap(sim.heroine), "The discharge hits enemies only")


func test_the_crystal_frees_her_from_a_trap() -> void:
	use_open_room()
	put(sim.protagonist, sim.heroine.cell + Vector2i.RIGHT)
	trap_her()
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "He hands her the crystal")
	assert_false(sim.pins.is_held(sim.heroine), "Free, a trap's hold included")


func test_freed_by_the_crystal_she_turns_to_face_a_holder_that_survived() -> void:
	var holder: Enemy = _her_with_a_guard_behind(type_with_hp(200.0))
	put(sim.protagonist, sim.heroine.cell + Vector2i.RIGHT)
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	body.add_instability(TIER_2_INSTABILITY)
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "He hands her the crystal")
	assert_false(sim.pins.is_held(sim.heroine), "Free")
	assert_eq(sim.heroine.side_of_unit(holder), Unit.Side.FRONT, "It is on her front tile, not her back")


func test_a_contaminated_crystal_bursts_for_its_contaminated_unpin_damage() -> void:
	var holder: Enemy = _her_with_a_guard_behind(type_with_hp(200.0))
	put(sim.protagonist, sim.heroine.cell + Vector2i.RIGHT)
	alert(holder, sim.heroine)
	sim.detection.check_contact(holder)
	inventory.contaminate_crystal()
	assert_true(use_item(Items.RESONANCE_CRYSTAL), "He hands her the contaminated crystal")
	assert_false(sim.pins.is_held(sim.heroine), "It frees her too")
	var burst := sim.log.of_kind(CombatEvents.Hit)[0] as CombatEvents.Hit
	assert_eq(burst.target, holder, "The burst hits its holder")
	assert_approx(burst.amount, crystal().contaminated_unpin_damage, "For contaminated_unpin_damage")


func test_an_enemy_holding_him_notices_her_all_round_a_step_at_a_time() -> void:
	scene([
		"#########",
		"#.......#",
		"#.&..a@.#",
		"#.......#",
		"#########",
	], {"a": Vector2.RIGHT, "&": Vector2.RIGHT}) # It looks at him, away from her
	hold_her_still()
	var holder: Enemy = enemy(&"a")
	alert(holder, sim.protagonist)
	sim.detection.check_contact(holder)
	assert_eq(his_holder(), holder, "It holds him")
	pass_tick()
	assert_eq(holder.awareness_level(sim.heroine), Awareness.Level.SUSPICIOUS, "Behind it, she is seen: `?`")
	pass_tick()
	assert_true(holder.is_aware_of(sim.heroine), "Then `!`")


# ==============================================================================
# An enemy that cannot join the hold on her
# ==============================================================================

## A trap that lets no enemy join holds her; b is after her and cannot join. He stands at `him_at`.
func _held_with_a_chaser_that_cannot_join(him_at: Vector2i) -> Enemy:
	var rows: Array[String] = [
		"#########",
		"#.......#",
		"#.......#",
		"#..&...b#",
		"#.......#",
		"#.......#",
		"#########",
	]
	rows[him_at.y] = rows[him_at.y].substr(0, him_at.x) + "@" + rows[him_at.y].substr(him_at.x + 1)
	scene(rows, {"b": Vector2.LEFT})
	var lonely := TrapTypes.BASIC.duplicate() as TrapType
	lonely.joining = TrapType.Joining.NONE
	trap_her(lonely)
	return chaser(&"b")


func test_an_enemy_that_cannot_join_the_hold_waits_next_to_her_facing_her() -> void:
	var waiting: Enemy = _held_with_a_chaser_that_cannot_join(Vector2i(7, 5)) # Behind it: out of its sight
	tick_until(func() -> bool: return waiting.is_next_to(sim.heroine), 8)
	pass_tick()
	assert_true(waiting.is_next_to(sim.heroine), "It stands next to her")
	assert_false(sim.pins.is_holding(waiting), "Without holding her")
	assert_eq(waiting.cell + Vector2i(waiting.facing), sim.heroine.cell, "Facing her")


func test_waiting_by_her_it_goes_for_him_when_it_sees_him() -> void:
	var waiting: Enemy = _held_with_a_chaser_that_cannot_join(Vector2i(1, 4)) # In its sight once it reaches her
	tick_until(func() -> bool: return his_holder() == waiting, 8)
	assert_eq(his_holder(), waiting, "It saw him and went for him")


func test_waiting_by_her_it_looks_where_it_last_saw_him_until_it_sees_he_is_gone() -> void:
	var waiting: Enemy = _held_with_a_chaser_that_cannot_join(Vector2i(4, 5)) # Below it: out of its sight both ways it will face
	put(waiting, sim.heroine.cell + Vector2i.RIGHT, Vector2.LEFT)
	waiting.remember(sim.protagonist, Vector2i(6, 1)) # He is not there any more
	pass_tick()
	assert_eq(waiting.facing, Vector2.RIGHT, "It looks toward where it last saw him")
	assert_false(waiting.knows_of(sim.protagonist), "Sees that tile empty and forgets him")
	pass_tick()
	assert_eq(waiting.facing, Vector2.LEFT, "Then it faces her again")
