class_name Faction
extends RefCounted

## A 4X faction (player or AI).

var id: int
var name: String
var color: Color
var home: Vector2i = Vector2i.ZERO  # axial hex coordinate of the homeland


func _init(p_id: int, p_name: String, p_color: Color) -> void:
	id = p_id
	name = p_name
	color = p_color
