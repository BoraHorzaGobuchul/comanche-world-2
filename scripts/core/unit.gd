class_name Unit
extends RefCounted

## A military unit belonging to a faction.

enum Type { WARRIOR, CAVALRY, ARCHER }

const TYPE_NAMES := ["Warrior", "Cavalry", "Archer"]

const STATS: Dictionary = {
	Type.WARRIOR: { "attack": 4, "defense": 3, "movement": 2 },
	Type.CAVALRY: { "attack": 5, "defense": 2, "movement": 4 },
	Type.ARCHER: { "attack": 3, "defense": 1, "movement": 2 },
}

## Production cost in points per unit type.
const COST: Dictionary = {
	Type.WARRIOR: 2,
	Type.CAVALRY: 3,
	Type.ARCHER: 2,
}


static func cost_of(p_type: int) -> int:
	return int(COST[p_type])

var id: int
var type: int
var owner: Faction
var position: Vector2i
var movement_points: int
var attack: int
var defense: int


static func create(p_id: int, p_type: int, p_owner: Faction, p_pos: Vector2i) -> Unit:
	var u := Unit.new()
	u.id = p_id
	u.type = p_type
	u.owner = p_owner
	u.position = p_pos
	var s: Dictionary = STATS[p_type]
	u.attack = int(s["attack"])
	u.defense = int(s["defense"])
	u.movement_points = int(s["movement"])
	return u


func type_name() -> String:
	return TYPE_NAMES[type]


func base_movement() -> int:
	var s: Dictionary = STATS[type]
	return int(s["movement"])


## Defense bonus while standing on a city hex.
func effective_defense() -> int:
	if GameState.city_at(position) != null:
		return defense + 2
	return defense
