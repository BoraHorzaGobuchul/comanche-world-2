extends Node2D

## Comanche World 2 — root scene: camera, hex map, HUD, turn flow.

var map: HexMap
var turn_label: Label


func _ready() -> void:
	var cam := Camera2D.new()
	add_child(cam)

	map = (preload("res://scenes/map/hex_map.tscn").instantiate()) as HexMap
	add_child(map)
	map.generate()
	map.place_factions()

	_build_hud()

	GameState.turn_started.connect(_on_turn_started)
	_on_turn_started(GameState.current_faction)


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	hud.add_child(panel)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)
	turn_label = Label.new()
	turn_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(turn_label)
	var btn := Button.new()
	btn.text = "End Turn"
	btn.pressed.connect(func() -> void: GameState.end_turn())
	vbox.add_child(btn)


func _on_turn_started(faction: Faction) -> void:
	turn_label.text = "Turn %d — %s" % [GameState.current_turn, faction.name]
	turn_label.add_theme_color_override("font_color", faction.color)
