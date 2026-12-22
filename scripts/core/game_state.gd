extends Node

## Global 4X game state: factions + turn system.
## Registered as the "GameState" autoload in project.godot.

signal turn_started(faction: Faction)
signal turn_ended(faction: Faction)

var current_turn: int = 1
var current_faction: Faction
var factions: Array[Faction] = []


func _ready() -> void:
	_reset()


func _reset() -> void:
	current_turn = 1
	factions = _default_factions()
	current_faction = factions[0]
	turn_started.emit(current_faction)


func end_turn() -> void:
	turn_ended.emit(current_faction)
	var i := (factions.find(current_faction) + 1) % factions.size()
	if i == 0:
		current_turn += 1
	current_faction = factions[i]
	turn_started.emit(current_faction)


func _default_factions() -> Array[Faction]:
	return [
		Faction.new(0, "Comanche", Color("#d9622b")),
		Faction.new(1, "Apache", Color("#3b8f4e")),
		Faction.new(2, "Navajo", Color("#3b6fd4")),
		Faction.new(3, "Zuni", Color("#b03ba8")),
	]
