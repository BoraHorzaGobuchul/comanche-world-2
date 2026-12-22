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
	var f1: Faction = gs.factions[1]
	var u0: Unit = gs.units[0]  # f0 garrison at its city
	var u1: Unit = gs.units[1]  # f1 garrison at its city

	# Move u0 one hex away (map is null here, so any adjacent tile passes).
	var dest := u0.position + Vector2i(1, 0)
	_check(gs.can_move_to(u0, dest), "u0 can move")
	gs.move_unit(u0, dest)
	_check(u0.position == dest, "u0 moved")
	_check(u0.movement_points == 0, "u0 spent MP")

	# Attack u1's garrison from an adjacent hex until combat resolves.
	for i in 8:
		var t: Unit = gs.unit_at(u1.position)
		if t == null:
			break
		u0.position = u1.position + Vector2i(1, 0)
		gs.attack(u0, t)
	var city: City = gs.city_at(u1.position)
	_check(gs.unit_at(u1.position) != null or city.owner == f0,
		"combat resolved (unit died or city captured)")

	# End turn rotates factions and refreshes MP.
	gs.end_turn()
	_check(gs.current_faction == f1, "turn passed to faction 2")
	_check(gs.units[1].movement_points == gs.units[1].base_movement(),
		"new faction MP refreshed")
	gs.end_turn()
	gs.end_turn()
	gs.end_turn()
	_check(gs.current_turn == 2, "turn counter advanced")
	_check(gs.current_faction == f0, "back to faction 1")

	if _failures == 0:
		print("SMOKE TEST OK")
	else:
		printerr("SMOKE TEST FAILED: %d check(s)" % _failures)
	get_tree().quit(_failures)


func _check(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: " + label)
