class_name HexMath

## Static helpers for pointy-top axial hex coordinates.

const SQRT3: float = sqrt(3.0)

const NEIGHBORS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]


static func axial_to_pixel(axial: Vector2i, size: float) -> Vector2:
	return Vector2(
		size * SQRT3 * (axial.x + axial.y / 2.0),
		size * 1.5 * axial.y
	)


static func pixel_to_axial(pixel: Vector2, size: float) -> Vector2i:
	var q := (SQRT3 / 3.0 * pixel.x - 1.0 / 3.0 * pixel.y) / size
	var r := (2.0 / 3.0 * pixel.y) / size
	return _cube_round(q, r)


static func axial_distance(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return (absi(d.x) + absi(d.y) + absi(d.x + d.y)) / 2


static func hex_corners(center: Vector2, size: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var angle := PI / 180.0 * (60.0 * i - 30.0)
		pts.append(center + size * Vector2(cos(angle), sin(angle)))
	return pts


static func _cube_round(q: float, r: float) -> Vector2i:
	var x := q
	var z := r
	var y := -x - z
	var rx := roundf(x)
	var ry := roundf(y)
	var rz := roundf(z)
	var dx := absf(rx - x)
	var dy := absf(ry - y)
	var dz := absf(rz - z)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(int(rx), int(rz))
