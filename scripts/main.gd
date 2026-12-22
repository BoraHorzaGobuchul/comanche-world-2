extends Node3D

## Comanche World 2 — root scene: camera, hex map, HUD, turn flow, input.

var map: HexMap
var turn_label: Label
var info_label: Label

var camera: Camera3D
var _fit_size := 1500.0  # ortho size that fits the whole map (set in _fit_camera)
var _panning := false
var _pan_last: Vector2 = Vector2.ZERO  # last cursor position while panning

const ZOOM_STEP := 1.2
const MIN_ZOOM := 80.0  # closest ortho size (a few tiles across)


func _ready() -> void:
	map = (preload("res://scenes/map/hex_map.tscn").instantiate()) as HexMap
	add_child(map)
	map.generate()
	map.place_factions()

	GameState.map = map
	GameState.setup_world(map.home_tiles)

	_build_camera()
	_build_hud()

	GameState.turn_started.connect(_on_turn_started)
	GameState.unit_moved.connect(_on_unit_changed)
	GameState.unit_destroyed.connect(_on_unit_changed)
	GameState.unit_produced.connect(_on_unit_changed)
	GameState.game_over.connect(_on_game_over)
	_on_turn_started(GameState.current_faction)


## 45-degree tilted orthographic camera aimed at the map center
## (HexMap._center_map puts the map center on the world origin),
## fitted so the whole map fits on screen.
func _build_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.1
	camera.far = 20000.0
	add_child(camera)
	var center := Vector3.ZERO
	var dist := 2500.0
	camera.position = center + Vector3(0, sin(PI / 4.0), cos(PI / 4.0)) * dist
	camera.look_at(center, Vector3.UP)
	_fit_camera()
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(30.0), 0.0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.02  # keep shadow edges off the tile tops
	sun.shadow_normal_bias = 0.05
	sun.directional_shadow_max_distance = 4000.0  # covers the whole map
	sun.light_color = Color(1.0, 0.96, 0.88)  # slightly warm sun
	add_child(sun)
	var fill := DirectionalLight3D.new()  # soft shadowless fill from the opposite side
	fill.rotation = Vector3(deg_to_rad(-30.0), deg_to_rad(210.0), 0.0)
	fill.shadow_enabled = false
	fill.light_energy = 0.3
	add_child(fill)


## Project the map onto the camera plane and size the ortho projection to fit it.
## For the 45-degree pitch used here, screen x = world x and
## screen y = cos45 * world.y - sin45 * world.z (camera basis derived from look_at).
func _fit_camera() -> void:
	var s := sin(PI / 4.0)
	var c := cos(PI / 4.0)
	var min_sx := INF
	var max_sx := -INF
	var min_sy := INF
	var max_sy := -INF
	for pos in map.tiles:
		var w := map.tile_world(pos)
		w.y += HexMap.terrain_height(map.tiles[pos])
		var sx := w.x
		var sy := c * w.y - s * w.z
		min_sx = minf(min_sx, sx)
		max_sx = maxf(max_sx, sx)
		min_sy = minf(min_sy, sy)
		max_sy = maxf(max_sy, sy)
	var width := max_sx - min_sx
	var height := max_sy - min_sy
	var rect := get_viewport().get_visible_rect()
	var aspect := rect.size.x / rect.size.y if rect.size.y > 0.0 else 16.0 / 9.0
	_fit_size = maxf(height, width / aspect) * 1.1
	camera.size = _fit_size


## Raycast the mouse position onto the y=0 plane and convert to axial coords.
## Returns an out-of-range hex if the ray never hits the plane.
func _pick_hex(screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 1e-6:
		return Vector2i(-9999, -9999)
	var t := -origin.y / dir.y
	if t < 0.0:
		return Vector2i(-9999, -9999)
	var w := origin + dir * t
	var local := Vector2(w.x - map.map_offset.x, w.z - map.map_offset.y)
	return HexMath.pixel_to_axial(local, HexMap.TILE_SIZE)


## Intersect a screen position with the y=0 ground plane. The tilted
## ortho camera's rays always hit the plane, so the zero fallback is
## only a guard.
func _ground_point(screen_pos: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 1e-6:
		return Vector3.ZERO
	var t := -origin.y / dir.y
	if t <= 0.0:
		return Vector3.ZERO
	return origin + dir * t


## Wheel zoom: scale the ortho size, keeping the ground point under the
## cursor fixed. Ortho screen<->world mapping is linear in the size, so
## when the size scales by f, the world offset of a screen point from
## the screen center scales by f too.
func _zoom(cursor: Vector2, factor: float) -> void:
	var new_size := clampf(camera.size * factor, MIN_ZOOM, _fit_size * 1.5)
	var f := new_size / camera.size
	if is_equal_approx(f, 1.0):
		return
	var center := _ground_point(get_viewport().get_visible_rect().size * 0.5)
	var anchor := _ground_point(cursor)
	camera.size = new_size
	camera.position += (anchor - center) * (1.0 - f)


## Middle-drag pan: "grab the ground" — shift the camera so the ground
## point under the previous cursor position lands under the current one.
func _pan_by(cursor: Vector2) -> void:
	var grabbed := _ground_point(_pan_last)
	var under := _ground_point(cursor)
	camera.position += Vector3(grabbed.x - under.x, 0.0, grabbed.z - under.z)
	_pan_last = cursor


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
	info_label.text = "Click one of your units to select it.\nMiddle-drag to pan, wheel to zoom."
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
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _panning:
			_pan_by(motion.position)
		else:
			var hex := _pick_hex(motion.position)
			if hex != map.hover_hex:  # only rebuild when the hovered tile changes
				map.hover_hex = hex
				map.queue_redraw()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_on_key(event as InputEventKey)
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_MIDDLE:  # middle drag grabs the ground
		_panning = mb.pressed
		if _panning:
			_pan_last = mb.position
		return
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom(mb.position, 1.0 / ZOOM_STEP)
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom(mb.position, ZOOM_STEP)
		return
	var hex := _pick_hex(mb.position)
	if not map.has_tile(hex):
		return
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
		info_label.text = "Click a unit or city to select it.\nMiddle-drag to pan, wheel to zoom."
