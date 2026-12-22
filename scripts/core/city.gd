class_name City
extends RefCounted

## A city controlled by a faction.

var id: int
var name: String
var owner: Faction
var position: Vector2i
var population: int = 1


func _init(p_id: int, p_name: String, p_owner: Faction, p_pos: Vector2i) -> void:
	id = p_id
	name = p_name
	owner = p_owner
	position = p_pos
