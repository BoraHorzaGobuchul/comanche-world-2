class_name HexMap
extends Node3D

## Generates the hex terrain map and renders it as 3D hex prisms: one
## MultiMesh per terrain, each instance scaled to that terrain's height.
## The 2D axial math in HexMath is reused unchanged — a tile's world position
## is Vector3(pixel.x + map_offset.x, 0, pixel.y + map_offset.y), so the map
## stays centered on the world origin exactly as it was in 2D.

enum Terrain { GRASS, FOREST, DESERT, MOUNTAIN, WATER }

const SIZE := 60
const TILE_SIZE := 22.0
const HEX_ROT := PI / 6.0  # pointy-top: corners at 60*i - 30 degrees

const TERRAIN_COLORS: Dictionary = {
	Terrain.GRASS: Color("#5a8f3c"),
	Terrain.FOREST: Color("#2e5d2a"),
	Terrain.DESERT: Color("#d8b45a"),
	Terrain.MOUNTAIN: Color("#7d7d85"),
	Terrain.WATER: Color("#2b5d8f"),
}

## Top-face world y of each terrain — gives the map its 3D relief.
const TERRAIN_HEIGHTS: Dictionary = {
	Terrain.WATER: 0.0,
	Terrain.DESERT: 3.0,
	Terrain.GRASS: 3.0,
	Terrain.FOREST: 3.5,
	Terrain.MOUNTAIN: 14.0,
}

@export var seed_value: int = 20261222

var tiles: Dictionary = {}            # Vector2i -> Terrain
var home_tiles: Array[Vector2i] = []  # parallel to GameState.factions
var selected_unit: Unit = null        # highlighted in the overlay
var selected_city: City = null        # highlighted in the overlay
var hover_hex: Vector2i = Vector2i(-9999, -9999)  # set by picking (M4)

var map_offset: Vector2 = Vector2.ZERO  # centers the map on the world origin

var _hex_mesh: CylinderMesh
var _terrain_nodes: Dictionary = {}    # Terrain -> MultiMeshInstance3D
var _overlay: Node3D                   # dynamic visuals: units, cities, highlights


static func terrain_height(t: Terrain) -> float:
	return TERRAIN_HEIGHTS[t]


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
	_build_terrain()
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


## World position of a tile center (the map is centered on the origin).
func tile_world(pos: Vector2i) -> Vector3:
	var p := HexMath.axial_to_pixel(pos, TILE_SIZE)
	return Vector3(p.x + map_offset.x, 0.0, p.y + map_offset.y)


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
	map_offset = -(min_p + max_p) / 2.0


## Rebuild the dynamic 3D overlay (units, cities, highlights).
## Keeps the old queue_redraw() name so existing GameState/main call sites
## work unchanged; the static terrain MultiMeshes are built once in generate().
func queue_redraw() -> void:
	_rebuild_overlay()


func _rebuild_overlay() -> void:
	if _overlay == null:
		_overlay = Node3D.new()
		_overlay.name = "Overlay"
		add_child(_overlay)
	for c in _overlay.get_children():
		c.queue_free()
	# M2: terrain only. M3 adds units, cities and selection/hover highlights.


## M2: one MultiMesh per terrain. Each instance's transform places a unit-height
## hex (rotated pointy-top) and scales it to the terrain's height.
func _build_terrain() -> void:
	for n in _terrain_nodes.values():
		n.queue_free()
	_terrain_nodes.clear()

	var by_terrain: Dictionary = {}
	for t in Terrain.values():
		by_terrain[t] = []
	for pos in tiles:
		by_terrain[tiles[pos]].append(pos)

	_hex_mesh = CylinderMesh.new()
	_hex_mesh.radial_segments = 6
	_hex_mesh.top_radius = TILE_SIZE
	_hex_mesh.bottom_radius = TILE_SIZE
	_hex_mesh.height = 1.0

	for t in by_terrain:
		var positions: Array = by_terrain[t]
		if positions.is_empty():
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_color = TERRAIN_COLORS[t]
		var mm := MultiMesh.new()
		mm.mesh = _hex_mesh
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = positions.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		add_child(mmi)
		_terrain_nodes[t] = mmi
		var h := terrain_height(t)
		for i in positions.size():
			var pos: Vector2i = positions[i]
			var w := tile_world(pos)
			# Small deterministic jitter so land tiles don't look machine-flat.
			var h_i := h
			if t == Terrain.GRASS or t == Terrain.FOREST or t == Terrain.DESERT:
				h_i += (hash(pos) % 100) / 100.0 * 1.5 - 0.75
			var b := Basis().rotated(Vector3.UP, HEX_ROT).scaled(Vector3(1.0, h_i, 1.0))
			mm.set_instance_transform(i, Transform3D(b, Vector3(w.x, h_i / 2.0, w.z)))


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
