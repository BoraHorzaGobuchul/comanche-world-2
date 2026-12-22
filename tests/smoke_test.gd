extends Node

## Headless smoke test: godot --headless res://tests/smoke_test.tscn

var _failures: int = 0


func _ready() -> void:
	var gs: Node = get_node("/root/GameState")
	var homes: Array[Vector2i] = [Vector2i(0, 0), Vector2i(40, 0), Vector2i(0, 40), Vector2i(40, 40)]
	gs.setup_world(homes)
	_check(gs.factions.size() == 4, "4 factions")
	_check(gs.cities.size() == 4, "4 cities")
	_check(gs.units.size() == 4, "4 units")
	_check(gs.current_faction == gs.factions[0], "first faction active")

	var f0: Faction = gs.factions[0]
	var u0: Unit = gs.units[0]  # f0 garrison at its city
	var u1: Unit = gs.units[1]  # f1 garrison at its city

	# Player move: u0 steps one hex (map is null here, so any tile passes).
	var dest := u0.position + Vector2i(1, 0)
	_check(gs.can_move_to(u0, dest), "u0 can move")
	gs.move_unit(u0, dest)
	_check(u0.position == dest, "u0 moved")
	_check(u0.movement_points == 1, "u0 spent 1 MP")

	# AI turn (mirrors the real flow: current faction is the AI's).
	gs.current_faction = gs.factions[1]
	var u1_start: Vector2i = u1.position
	UnitAI.take_turn(gs.factions[1])
	_check(HexMath.axial_distance(u1.position, u1_start) == 2,
		"AI marched full MP toward threat")
	_check(u1.movement_points == 0, "AI spent all MP")
	gs.current_faction = f0

	# Combat: u0 attacks u1's garrison from an adjacent hex until it resolves.
	for i in 8:
		if not gs.units.has(u0) or not gs.units.has(u1):
			break
		var t: Unit = gs.unit_at(u1.position)
		if t == null:
			break
		u0.position = u1.position + Vector2i(1, 0)
		gs.attack(u0, t)
	_check(not gs.units.has(u0) or not gs.units.has(u1),
		"combat resolved (one unit destroyed)")

	# Turn rotation: 4 end_turns bring us back to f0 and advance the turn.
	# Boost f0's city so it produces a warrior during this round.
	gs.cities[0].population = 3
	var units_before: int = gs.units.size()
	gs.end_turn()
	_check(gs.current_faction == gs.factions[1], "turn passed to faction 2")
	_check(gs.units[1].movement_points == gs.units[1].base_movement(),
		"new faction MP refreshed")
	gs.end_turn()
	gs.end_turn()
	gs.end_turn()
	_check(gs.current_turn == 2, "turn counter advanced")
	_check(gs.current_faction == f0, "back to faction 1")
	_check(gs.units.size() == units_before + 1, "city produced a unit")
	var fresh: Unit = gs.units[gs.units.size() - 1]
	_check(fresh.owner == f0 and fresh.position == gs.cities[0].position,
		"new unit is f0's in its city")
	_check(gs.cities[0].production == 1, "city kept leftover production")

	# Growth: on a multiple-of-4 turn, cities gain +1 population.
	# (The turn counter increments on the f3 -> f0 wrap, so run a full round.)
	gs.current_turn = 3
	for i in 4:
		gs.end_turn()
	_check(gs.current_turn == 4, "growth turn reached")
	_check(gs.current_faction == f0, "wrapped back to faction 1")
	_check(gs.cities[0].population == 4, "f0's city grew (3 -> 4)")

	# Victory: a faction wins when all others are out of cities.
	gs.cities[1].owner = f0
	gs.cities[2].owner = f0
	gs.cities[3].owner = f0
	_check(gs.check_victory() == f0, "f0 wins by conquest")
	_check(gs.winner == f0, "winner recorded")
	_check(gs.check_victory() == f0, "victory stays decided")

	if _failures == 0:
		print("SMOKE TEST OK")
	else:
		printerr("SMOKE TEST FAILED: %d check(s)" % _failures)
	get_tree().quit(_failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: " + label)
