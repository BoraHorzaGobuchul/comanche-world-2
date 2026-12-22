extends Node3D

## Comanche World 2 — root scene: camera, hex map, HUD, turn flow, input.

var map: HexMap
var turn_label: Label
var info_label: Label


func _ready() -> void:
	_build_camera()
	_build_test_prism()

	map = (preload("res://scenes/map/hex_map.tscn").instantiate()) as HexMap
	add_child(map)
	map.visible = false  # M1: 2D overlay hidden; M2 replaces it with a 3D MultiMesh
	map.generate()
	map.place_factions()

	GameState.map = map
	GameState.setup_world(map.home_tiles)

	_build_hud()

	GameState.turn_started.connect(_on_turn_started)
	GameState.unit_moved.connect(_on_unit_changed)
	GameState.unit_destroyed.connect(_on_unit_changed)
	GameState.unit_produced.connect(_on_unit_changed)
	GameState.game_over.connect(_on_game_over)
	_on_turn_started(GameState.current_faction)


## M1: 45-degree tilted orthographic camera aimed at the map center
## (HexMap._center_map puts the map center on the world origin).
func _build_camera() -> void:
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 120.0  # M1: zoomed onto the test prism; M2/M4 fit the full map
	cam.near = 0.1
	cam.far = 20000.0
	add_child(cam)
	var center := Vector3.ZERO
	var dist := 2500.0
	cam.position = center + Vector3(0, sin(PI / 4.0), cos(PI / 4.0)) * dist
	cam.look_at(center, Vector3.UP)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(30.0), 0.0)
	add_child(sun)


## M1: single hex prism to verify the camera tilt.
## M2 replaces it with the full MultiMesh terrain map.
func _build_test_prism() -> void:
	var prism := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.radial_segments = 6
	cyl.top_radius = HexMap.TILE_SIZE
	cyl.bottom_radius = HexMap.TILE_SIZE
	cyl.height = 10.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = HexMap.TERRAIN_COLORS[HexMap.Terrain.GRASS]
	prism.material_override = mat
	prism.rotation.y = PI / 6.0  # pointy-top: corners at 60*i - 30 degrees
	prism.position = Vector3(0, cyl.height / 2.0, 0)
	add_child(prism)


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
	if GameState.winner != null:  # game is over, ignore input
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_on_key(event as InputEventKey)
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


## 1/2/3 over a selected own city set what it builds next.
func _on_key(key: InputEventKey) -> void:
	var c: City = map.selected_city
	if c == null or c.owner != GameState.current_faction:
		return
	match key.keycode:
		KEY_1: c.production_target = Unit.Type.WARRIOR
		KEY_2: c.production_target = Unit.Type.CAVALRY
		KEY_3: c.production_target = Unit.Type.ARCHER
		_: return
	map.queue_redraw()
	_update_info()


func _on_click_select(hex: Vector2i) -> void:
	var unit := GameState.unit_at(hex)
	var city := GameState.city_at(hex)
	if unit != null and unit.owner == GameState.current_faction:
		map.selected_unit = unit
		map.selected_city = null
	elif unit != null:
		map.selected_unit = unit  # inspect an enemy unit
		map.selected_city = null
	elif city != null:
		map.selected_city = city
		map.selected_unit = null
	else:
		map.selected_unit = null
		map.selected_city = null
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


func _on_game_over(winner: Faction) -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 10
	add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)
	var label := Label.new()
	label.text = "%s wins!" % winner.name
	label.add_theme_font_size_override("font_size", 40)
	label.add_theme_color_override("font_color", winner.color.lightened(0.3))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(label)
	var btn := Button.new()
	btn.text = "Play Again"
	btn.pressed.connect(_on_play_again)
	vbox.add_child(btn)


func _on_play_again() -> void:
	get_tree().reload_current_scene()


func _on_turn_started(faction: Faction) -> void:
	turn_label.text = "Turn %d — %s" % [GameState.current_turn, faction.name]
	turn_label.add_theme_color_override("font_color", faction.color)
	map.selected_unit = null
	map.selected_city = null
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
	var c: City = map.selected_city
	if u != null:
		var city: City = GameState.city_at(u.position)
		var loc := "" if city == null else "  (city: %s)" % city.name
		info_label.text = "%s — %s | atk %d, def %d, move %d%s" % [
			u.type_name(), u.owner.name, u.attack, u.effective_defense(),
			u.movement_points, loc,
		]
	elif c != null:
		info_label.text = "%s — %s | pop %d | building %s (%d/%d) — 1/2/3 to change" % [
			c.name, c.owner.name, c.population, Unit.TYPE_NAMES[c.production_target],
			c.production, Unit.cost_of(c.production_target),
		]
	else:
		info_label.text = "Click a unit or city to select it."
