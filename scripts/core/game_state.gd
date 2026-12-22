extends Node

## Global 4X game state: factions, cities, units, turn system.
## Registered as the "GameState" autoload in project.godot.

signal turn_started(faction: Faction)
signal turn_ended(faction: Faction)
signal unit_moved(unit: Unit)
signal unit_destroyed(unit: Unit, by: Unit)
signal unit_produced(unit: Unit, city: City)
signal city_captured(city: City, by: Faction)
signal game_over(winner: Faction)

var current_turn: int = 1
var current_faction: Faction
var winner: Faction = null
var factions: Array[Faction] = []
var cities: Array[City] = []
var units: Array[Unit] = []

var map: HexMap  # set by the main scene after world generation

var _next_unit_id: int = 0
var _next_city_id: int = 0


func _ready() -> void:
	_reset()


func _reset() -> void:
	current_turn = 1
	winner = null
	factions = _default_factions()
	cities.clear()
	units.clear()
	current_faction = factions[0]
	turn_started.emit(current_faction)


## Create a city + garrison at every faction homeland (after map gen).
func setup_world(homes: Array[Vector2i]) -> void:
	for i in factions.size():
		var home: Vector2i = homes[i]
		cities.append(City.new(_next_city_id, factions[i].name, factions[i], home))
		_next_city_id += 1
		units.append(Unit.create(_next_unit_id, Unit.Type.WARRIOR, factions[i], home))
		_next_unit_id += 1


func end_turn() -> void:
	turn_ended.emit(current_faction)
	var i := (factions.find(current_faction) + 1) % factions.size()
	if i == 0:
		current_turn += 1
	current_faction = factions[i]
	_refresh_units(current_faction)
	_develop(current_faction)
	check_victory()
	turn_started.emit(current_faction)


func city_at(pos: Vector2i) -> City:
	for c in cities:
		if c.position == pos:
			return c
	return null


func unit_at(pos: Vector2i) -> Unit:
	for u in units:
		if u.position == pos:
			return u
	return null


func can_move_to(u: Unit, pos: Vector2i) -> bool:
	if u.owner != current_faction:
		return false
	if u.movement_points < HexMath.axial_distance(u.position, pos):
		return false
	if map != null and not map.is_passable(pos):
		return false
	var occupant := unit_at(pos)
	return occupant == null or occupant == u


func move_unit(u: Unit, pos: Vector2i) -> void:
	if not can_move_to(u, pos):
		return
	var dist := HexMath.axial_distance(u.position, pos)
	u.position = pos
	u.movement_points -= dist
	unit_moved.emit(u)
	if map != null:
		map.queue_redraw()


func can_attack(attacker: Unit, target: Unit) -> bool:
	return attacker.owner == current_faction \
		and HexMath.axial_distance(attacker.position, target.position) == 1


## Dice combat: higher of attack+roll vs defense+roll destroys the loser.
func attack(attacker: Unit, target: Unit) -> void:
	if not can_attack(attacker, target):
		return
	var a := attacker.attack + randi_range(0, 5)
	var d := target.effective_defense() + randi_range(0, 5)
	if a > d:
		units.erase(target)
		unit_destroyed.emit(target, attacker)
		var city: City = city_at(target.position)
		if city != null and city.owner != attacker.owner:
			city.owner = attacker.owner
			city_captured.emit(city, attacker.owner)
	else:
		units.erase(attacker)
		unit_destroyed.emit(attacker, target)
	check_victory()
	if map != null:
		map.queue_redraw()


func _refresh_units(faction: Faction) -> void:
	for u in units:
		if u.owner == faction:
			u.movement_points = u.base_movement()


## A faction wins once every other faction has lost all of its cities.
## Returns the winner (or null) and emits game_over once.
func check_victory() -> Faction:
	if winner != null:
		return winner
	var alive: Array[Faction] = []
	for f in factions:
		for c in cities:
			if c.owner == f:
				alive.append(f)
				break
	if alive.size() == 1:
		winner = alive[0]
		game_over.emit(winner)
	return winner


## The faction's cities gain production (1 point per population) and spawn
## finished units; on a multiple-of-4 turn they also grow by +1 population.
func _develop(faction: Faction) -> void:
	for c in cities:
		if c.owner != faction:
			continue
		c.production += c.population
		var cost := Unit.cost_of(c.production_target)
		while c.production >= cost:
			c.production -= cost
			var u := Unit.create(_next_unit_id, c.production_target, faction, c.position)
			_next_unit_id += 1
			units.append(u)
			unit_produced.emit(u, c)
		if current_turn % 4 == 0 and c.population < 10:
			c.population += 1


func _default_factions() -> Array[Faction]:
	return [
		Faction.new(0, "Comanche", Color("#d9622b")),
		Faction.new(1, "Apache", Color("#3b8f4e"), true),
		Faction.new(2, "Navajo", Color("#3b6fd4"), true),
		Faction.new(3, "Zuni", Color("#b03ba8"), true),
	]
