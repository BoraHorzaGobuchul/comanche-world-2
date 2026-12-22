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
var hover_hex: Vector2i = Vector2i(-9999, -9999)  # set by mouse-motion picking

var map_offset: Vector2 = Vector2.ZERO  # centers the map on the world origin

var _hex_mesh: CylinderMesh
var _terrain_nodes: Dictionary = {}    # Terrain -> MultiMeshInstance3D
var _overlay: Node3D                   # dynamic visuals: units, cities, highlights
var _unit_mesh_cache: CylinderMesh = null
var _pyramid_mesh_cache: CylinderMesh = null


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


## Top-face world y of a tile: terrain height plus the same deterministic
## jitter _build_terrain applies, so overlay visuals sit exactly on the prism tops.
func surface_height(pos: Vector2i) -> float:
	var t: Terrain = tiles[pos]
	var h := terrain_height(t)
	if t == Terrain.GRASS or t == Terrain.FOREST or t == Terrain.DESERT:
		h += (hash(pos) % 100) / 100.0 * 1.5 - 0.75
	return h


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
	_draw_homelands()
	_draw_cities()
	_draw_units()
	_draw_hover()


## Homeland marker per faction: a faction-colored hex ring with the faction
## initial inside (drawn first, like the 2D original, so cities sit on top).
func _draw_homelands() -> void:
	for i in home_tiles.size():
		var faction: Faction = GameState.factions[i]
		var pos: Vector2i = home_tiles[i]
		var w := tile_world(pos)
		var y := surface_height(pos)
		_add_ring(w, y + 0.25, faction.color, 3.5)
		_add_label(w, y + 2.0, faction.name.substr(0, 1), 16,
			faction.color.lightened(0.5))


## Cities: a small house (box body + pyramid roof), yellow ring if selected.
func _draw_cities() -> void:
	for c in GameState.cities:
		var w := tile_world(c.position)
		var y := surface_height(c.position)
		if c == selected_city:
			_add_ring(w, y + 0.25, Color(1, 1, 0, 0.9), 2.5)
		var body := MeshInstance3D.new()
		body.mesh = BoxMesh.new()
		(body.mesh as BoxMesh).size = Vector3(12, 9, 12)
		body.material_override = _flat_material(Color(0.92, 0.88, 0.78))
		body.position = w + Vector3(0, y + 4.5, 0)
		_overlay.add_child(body)
		var roof := MeshInstance3D.new()
		roof.mesh = _pyramid_mesh()
		roof.material_override = _flat_material(Color(0.35, 0.26, 0.18))
		roof.transform = Transform3D(
			Basis().rotated(Vector3.UP, PI / 4.0), w + Vector3(0, y + 12.5, 0))
		_overlay.add_child(roof)


## Units: a low cylinder in the owner's color with the type initial above it.
## The selected unit gets a white ring; stacked units rise slightly so they
## don't z-fight (in 2D they simply overpainted each other).
func _draw_units() -> void:
	var stack_count: Dictionary = {}  # Vector2i -> units already drawn there
	for u in GameState.units:
		var w := tile_world(u.position)
		var y := surface_height(u.position)
		var n: int = int(stack_count.get(u.position, 0))
		stack_count[u.position] = n + 1
		var lift := n * 1.2
		if u == selected_unit:
			_add_ring(w, y + 0.25, Color(1, 1, 1, 0.9), 2.5)
		var mi := MeshInstance3D.new()
		mi.mesh = _unit_mesh()
		mi.material_override = _flat_material(u.owner.color.lightened(0.35))
		mi.position = w + Vector3(0, y + 1.5 + lift, 0)
		_overlay.add_child(mi)
		_add_label(w, y + 5.5 + lift, Unit.TYPE_NAMES[u.type].substr(0, 1),
			11, Color.WHITE)


## Subtle white ring under the hovered tile.
func _draw_hover() -> void:
	if not has_tile(hover_hex):
		return
	var w := tile_world(hover_hex)
	_add_ring(w, surface_height(hover_hex) + 0.25, Color(1, 1, 1, 0.35), 2.0)


## One shared round mesh for all unit tokens (the 2D circle, radius 7, height 3).
func _unit_mesh() -> CylinderMesh:
	if _unit_mesh_cache == null:
		_unit_mesh_cache = CylinderMesh.new()
		_unit_mesh_cache.radial_segments = 12
		_unit_mesh_cache.top_radius = 7.0
		_unit_mesh_cache.bottom_radius = 7.0
		_unit_mesh_cache.height = 3.0
	return _unit_mesh_cache


## One shared pyramid mesh for city roofs (a 4-segment cylinder with a zero
## top radius, rotated so its square base matches the box body's corners).
func _pyramid_mesh() -> CylinderMesh:
	if _pyramid_mesh_cache == null:
		_pyramid_mesh_cache = CylinderMesh.new()
		_pyramid_mesh_cache.radial_segments = 4
		_pyramid_mesh_cache.top_radius = 0.0
		_pyramid_mesh_cache.bottom_radius = 11.0
		_pyramid_mesh_cache.height = 7.0
	return _pyramid_mesh_cache


## Unlit flat material for overlay meshes (rings, units, cities).
func _flat_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m


## Hex highlight ring: six thin quad ribbons along the tile edges (this build
## has no Line3D), lying just above the tile top face.
func _add_ring(center: Vector3, y: float, col: Color, width: float) -> void:
	var corners := HexMath.hex_corners(Vector2.ZERO, TILE_SIZE)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	for i in 6:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 6]
		var d := (b - a).normalized()
		var mid := (a + b) * 0.5
		var mi := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(TILE_SIZE, width)
		mi.mesh = quad
		mi.material_override = m
		var x := Vector3(d.x, 0.0, d.y)      # along the edge
		var yv := Vector3(d.y, 0.0, -d.x)    # perpendicular, still horizontal
		mi.transform = Transform3D(Basis(x, yv, Vector3.UP),
			center + Vector3(mid.x, y, mid.y))
		_overlay.add_child(mi)


## Billboarded label (text, font_size, pixel_size, modulate exist in this build;
## there is no font_color and no billboard enum, so use modulate and raw int 1).
func _add_label(center: Vector3, y: float, text: String, font_size: int, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_size
	l.pixel_size = 0.4
	l.billboard = 1
	l.no_depth_test = true
	l.modulate = col
	l.position = center + Vector3(0, y, 0)
	_overlay.add_child(l)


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
		for i in positions.size():
			var pos: Vector2i = positions[i]
			var w := tile_world(pos)
			var h_i := surface_height(pos)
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
