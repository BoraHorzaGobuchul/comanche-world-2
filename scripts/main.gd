extends Node2D

## Comanche World 2 — root scene: camera, hex map, HUD, turn flow, input.

var map: HexMap
var turn_label: Label
var info_label: Label


func _ready() -> void:
	var cam := Camera2D.new()
	add_child(cam)

	map = (preload("res://scenes/map/hex_map.tscn").instantiate()) as HexMap
	add_child(map)
	map.generate()
	map.place_factions()

	GameState.map = map
	GameState.setup_world(map.home_tiles)

	_build_hud()

	GameState.turn_started.connect(_on_turn_started)
	GameState.unit_moved.connect(_on_unit_changed)
	GameState.unit_destroyed.connect(_on_unit_changed)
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
	info_label = Label.new()
	info_label.text = "Click one of your units to select it."
	vbox.add_child(info_label)
	var btn := Button.new()
	btn.text = "End Turn"
	btn.pressed.connect(_on_end_turn)
	vbox.add_child(btn)


func _on_end_turn() -> void:
	GameState.end_turn()
	# Run every AI faction in a row until the player's turn comes back.
	while GameState.current_faction.is_ai:
		UnitAI.take_turn(GameState.current_faction)
		GameState.end_turn()
		map.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var mb := event as InputEventMouseButton
	var mouse_pos := mb.position
	var world_pos := map.to_local(mouse_pos)
	var hex := HexMath.pixel_to_axial(world_pos, HexMap.TILE_SIZE)

	if mb.button_index == MOUSE_BUTTON_LEFT:
		_on_click_select(hex)
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		_on_click_act(hex)


func _on_click_select(hex: Vector2i) -> void:
	var unit := GameState.unit_at(hex)
	if unit != null and unit.owner == GameState.current_faction:
		map.selected_unit = unit
	elif map.selected_unit != null:
		map.selected_unit = null
	else:
		map.selected_unit = unit  # inspect an enemy unit
	map.queue_redraw()
	_update_info()


func _on_click_act(hex: Vector2i) -> void:
	var u: Unit = map.selected_unit
	if u == null or u.owner != GameState.current_faction:
		return
	var target := GameState.unit_at(hex)
	if target != null and target != u:
		if target.owner == u.owner:
			map.selected_unit = target
			map.queue_redraw()
			_update_info()
			return
		GameState.attack(u, target)
	else:
		GameState.move_unit(u, hex)
	_update_info()


func _on_turn_started(faction: Faction) -> void:
	turn_label.text = "Turn %d — %s" % [GameState.current_turn, faction.name]
	turn_label.add_theme_color_override("font_color", faction.color)
	map.selected_unit = null
	map.queue_redraw()
	_update_info()


func _on_unit_changed(_a, _b = null) -> void:
	map.queue_redraw()
	_update_info()


func _update_info() -> void:
	var u: Unit = map.selected_unit
	if u != null and not GameState.units.has(u):  # selected unit died
		map.selected_unit = null
		u = null
	if u == null:
		info_label.text = "Click one of your units to select it."
		return
	var city: City = GameState.city_at(u.position)
	var loc := "" if city == null else "  (city: %s)" % city.name
	info_label.text = "%s — %s | atk %d, def %d, move %d%s" % [
		u.type_name(), u.owner.name, u.attack, u.effective_defense(),
		u.movement_points, loc,
	]
