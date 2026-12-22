class_name HexMap
extends Node2D

## Generates and draws the hex terrain map and places faction homelands.

enum Terrain { GRASS, FOREST, DESERT, MOUNTAIN, WATER }

const SIZE := 60
const TILE_SIZE := 22.0

const TERRAIN_COLORS: Dictionary = {
	Terrain.GRASS: Color("#5a8f3c"),
	Terrain.FOREST: Color("#2e5d2a"),
	Terrain.DESERT: Color("#d8b45a"),
	Terrain.MOUNTAIN: Color("#7d7d85"),
	Terrain.WATER: Color("#2b5d8f"),
}

@export var seed_value: int = 20261222

var tiles: Dictionary = {}            # Vector2i -> Terrain
var home_tiles: Array[Vector2i] = []  # parallel to GameState.factions
var selected_unit: Unit = null        # drawn with a highlight
var selected_city: City = null        # drawn with a highlight


func generate() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var e1 := _value_noise(rng, 10)
	var e2 := _value_noise(rng, 4)
	var moist := _value_noise(rng, 8)
	for y in SIZE:
		for x in SIZE:
			var pos := Vector2i(x, y)
			var e: float = 0.65 * e1[pos] + 0.35 * e2[pos]
			if e < 0.42:
				tiles[pos] = Terrain.WATER
			elif e > 0.78:
				tiles[pos] = Terrain.MOUNTAIN
			elif moist[pos] < 0.35:
				tiles[pos] = Terrain.DESERT
			elif moist[pos] > 0.62:
				tiles[pos] = Terrain.FOREST
			else:
				tiles[pos] = Terrain.GRASS
	_center_map()
	queue_redraw()


func place_factions() -> void:
	home_tiles.clear()
	var candidates: Array[Vector2i] = []
	for pos in tiles:
		if tiles[pos] == Terrain.GRASS or tiles[pos] == Terrain.FOREST:
			candidates.append(pos)
	if candidates.is_empty():
		return
	# First homeland in the middle of the list, then greedily pick the
	# candidate farthest from every previously placed homeland.
	var placed: Array[Vector2i] = [candidates[candidates.size() / 2]]
	for i in range(1, GameState.factions.size()):
		var best := placed[0]
		var best_score := -1
		for c in candidates:
			var score := _min_axial_distance(c, placed)
			if score > best_score:
				best_score = score
				best = c
		placed.append(best)
	home_tiles = placed
	queue_redraw()


func has_tile(pos: Vector2i) -> bool:
	return tiles.has(pos)


## Water and out-of-bounds tiles are impassable.
func is_passable(pos: Vector2i) -> bool:
	if not tiles.has(pos):
		return false
	return tiles[pos] != Terrain.WATER


func _min_axial_distance(pos: Vector2i, placed: Array[Vector2i]) -> int:
	var d := 9999
	for p in placed:
		d = mini(d, HexMath.axial_distance(pos, p))
	return d


func _center_map() -> void:
	var min_p := Vector2.INF
	var max_p := -Vector2.INF
	for pos in tiles:
		var p := HexMath.axial_to_pixel(pos, TILE_SIZE)
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	position = -(min_p + max_p) / 2.0


func _value_noise(rng: RandomNumberGenerator, cell: int) -> Dictionary:
	# Coarse random grid, smoothstep-interpolated bilinear value noise.
	var gw := SIZE / cell + 2
	var gh := SIZE / cell + 2
	var grid: Array[float] = []
	for i in gw * gh:
		grid.append(rng.randf())
	var out: Dictionary = {}
	for y in SIZE:
		for x in SIZE:
			var gx := float(x) / cell
			var gy := float(y) / cell
			var x0 := int(gx)
			var y0 := int(gy)
			var fx := gx - x0
			var fy := gy - y0
			fx = fx * fx * (3.0 - 2.0 * fx)
			fy = fy * fy * (3.0 - 2.0 * fy)
			var v00: float = grid[y0 * gw + x0]
			var v10: float = grid[y0 * gw + x0 + 1]
			var v01: float = grid[(y0 + 1) * gw + x0]
			var v11: float = grid[(y0 + 1) * gw + x0 + 1]
			out[Vector2i(x, y)] = lerpf(lerpf(v00, v10, fx), lerpf(v01, v11, fx), fy)
	return out


func _draw() -> void:
	for pos in tiles:
		var center := HexMath.axial_to_pixel(pos, TILE_SIZE)
		var corners := HexMath.hex_corners(center, TILE_SIZE)
		draw_colored_polygon(corners, TERRAIN_COLORS[tiles[pos]])
		draw_polyline(corners, Color(0, 0, 0, 0.25), 1.0, true)
	var font := ThemeDB.fallback_font
	for i in home_tiles.size():
		var faction: Faction = GameState.factions[i]
		var center := HexMath.axial_to_pixel(home_tiles[i], TILE_SIZE)
		var corners := HexMath.hex_corners(center, TILE_SIZE)
		draw_polyline(corners, faction.color, 3.5, true)
		draw_string(font, center + Vector2(0, 5), faction.name.substr(0, 1),
			HORIZONTAL_ALIGNMENT_CENTER, -1, 16, faction.color.lightened(0.5))
	_draw_cities(font)
	_draw_units(font)


func _draw_cities(font: Font) -> void:
	for c in GameState.cities:
		var center := HexMath.axial_to_pixel(c.position, TILE_SIZE)
		if c == selected_city:
			var corners := HexMath.hex_corners(center, TILE_SIZE)
			draw_polyline(corners, Color(1, 1, 0, 0.9), 2.5, true)
		# Small house: roof triangle over a body square.
		var body := PackedVector2Array([
			center + Vector2(-6, -2), center + Vector2(6, -2),
			center + Vector2(6, 7), center + Vector2(-6, 7),
		])
		var roof := PackedVector2Array([
			center + Vector2(-8, -2), center + Vector2(0, -9), center + Vector2(8, -2),
		])
		draw_colored_polygon(roof, Color(0.35, 0.26, 0.18))
		draw_colored_polygon(body, Color(0.92, 0.88, 0.78))
		draw_polyline(body, Color(0, 0, 0, 0.5), 1.0, true)


func _draw_units(font: Font) -> void:
	for unit in GameState.units:
		var center := HexMath.axial_to_pixel(unit.position, TILE_SIZE)
		var col: Color = unit.owner.color
		if unit == selected_unit:
			var corners := HexMath.hex_corners(center, TILE_SIZE)
			draw_polyline(corners, Color(1, 1, 1, 0.9), 2.5, true)
		draw_circle(center, 7.0, col.lightened(0.35))
		draw_arc(center, 7.0, 0, TAU, 32, Color(0, 0, 0, 0.6), 1.5)
		var letter: String = Unit.TYPE_NAMES[unit.type].substr(0, 1)
		draw_string(font, center + Vector2(0, 4.5), letter,
			HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color.WHITE)
