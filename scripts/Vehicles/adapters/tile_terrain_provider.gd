extends TerrainProvider
class_name TileTerrainProvider

var terrain_layer: TileMapLayer
var road_layer: TileMapLayer
var road_network: Node2D
var altitude_func: Callable
var noise_alt: Noise
var noise_moist: Noise
var height_scale_m: float = 100.0
var mud_wetness: float = 0.8
var max_grade: float = 0.30
var sea_level: float = -0.10

var _noise_cache: Dictionary = {}
var _mud_zones: Array[Rect2i] = []
var _grade_zones: Array[Rect2i] = []
var _grade_values: Array[Vector2] = []


func add_mud_zone(cells: Rect2i) -> void:
	_mud_zones.append(cells)


func add_grade_zone(cells: Rect2i, grade: Vector2) -> void:
	_grade_zones.append(cells)
	_grade_values.append(grade)


func sample(world_pos_m: Vector2, out: TerrainSample) -> void:
	var cell := Vector2i((world_pos_m * SimUnits.PX_PER_M / float(Global.TILE_SIZE)).floor())
	var info: Vector3 = _noise_info(cell)
	out.grade = Vector2(info.x, info.y)
	for i in _grade_zones.size():
		if _grade_zones[i].has_point(cell):
			out.grade = _grade_values[i]
	out.moisture = info.z
	out.vegetation = 0.0
	out.surface = _surface_at(cell, info.z)


func _surface_at(cell: Vector2i, wetness: float) -> SurfaceType:
	for zone in _mud_zones:
		if zone.has_point(cell):
			return SurfaceType.get_surface(&"mud")
	if road_network != null:
		var world_pos_px := (Vector2(cell) + Vector2(0.5, 0.5)) * float(Global.TILE_SIZE)
		var rtype = road_network.get_road_type_at(world_pos_px)
		match rtype:
			Tiles.SINGEL_ROAD_GRAVEL: return SurfaceType.get_surface(&"gravel")
			Tiles.SINGEL_ROAD_CEMENT: return SurfaceType.get_surface(&"concrete")
			Tiles.SINGEL_ROAD_ASPHALT: return SurfaceType.get_surface(&"asphalt")
	var id: StringName = &"dirt"
	if terrain_layer != null:
		var a: Vector2i = terrain_layer.get_cell_atlas_coords(cell)
		if a == Tiles.FORREST_ATLAS:
			id = &"forest"
		elif a == Tiles.GRASS_ATLAS or a == Tiles.GRASS_ALT_ATLAS:
			id = &"grass"
		elif a == Tiles.SAND_ATLAS or a == Tiles.COLD_SAND_ATLAS:
			id = &"sand"
		elif a == Tiles.SNOW_ATLAS:
			id = &"snow"
		elif a == Tiles.MOUNTAIN_ATLAS:
			id = &"rock"
	if wetness > mud_wetness and (id == &"grass" or id == &"forest" or id == &"dirt"):
		id = &"mud"
	return SurfaceType.get_surface(id)

func _raw_gradient(cell: Vector2i) -> Vector2:
	var cell_m: float = float(Global.TILE_SIZE) / SimUnits.PX_PER_M
	var x: float = float(cell.x)
	var y: float = float(cell.y)
	var k: float = height_scale_m / cell_m
	if altitude_func.is_valid():
		return Vector2(
			(altitude_func.call(x + 0.5, y) - altitude_func.call(x - 0.5, y)) * k,
			(altitude_func.call(x, y + 0.5) - altitude_func.call(x, y - 0.5)) * k)
	if noise_alt != null:
		return Vector2(
			(noise_alt.get_noise_2d(x + 0.5, y) - noise_alt.get_noise_2d(x - 0.5, y)) * k,
			(noise_alt.get_noise_2d(x, y + 0.5) - noise_alt.get_noise_2d(x, y - 0.5)) * k)
	return Vector2.ZERO


func _noise_info(cell: Vector2i) -> Vector3:
	if _noise_cache.has(cell):
		return _noise_cache[cell]
	var g: Vector2 = _raw_gradient(cell).limit_length(max_grade)
	var wet: float = 0.0
	if noise_moist != null:
		wet = clampf((noise_moist.get_noise_2d(float(cell.x), float(cell.y)) + 0.1) / 0.9, 0.0, 1.0)
	var info := Vector3(g.x, g.y, wet)
	_noise_cache[cell] = info
	return info

func measure_grade(area: Rect2i, step: int = 4) -> void:
	var grades := PackedFloat32Array()
	for cx in range(area.position.x, area.end.x, step):
		for cy in range(area.position.y, area.end.y, step):
			if altitude_func.is_valid() and altitude_func.call(float(cx), float(cy)) <= sea_level:
				continue
			grades.append(_raw_gradient(Vector2i(cx, cy)).length())
	if grades.is_empty():
		print("TileTerrainProvider: no land cells in the area")
		return
	grades.sort()
	var n: int = grades.size()
	var sum: float = 0.0
	var over: int = 0
	for g in grades:
		sum += g
		if g > max_grade:
			over += 1
	print("TileTerrainProvider (land, uncapped, %d cells): median %.1f %% | mean %.1f %% | p90 %.1f %% | p99 %.1f %% | max %.0f %% | %.1f %% of cells above %.0f %% | %.1f m per altitude unit" % [
		n, grades[n / 2] * 100.0, sum / float(n) * 100.0, grades[int(n * 0.9)] * 100.0,
		grades[int(n * 0.99)] * 100.0, grades[n - 1] * 100.0, 100.0 * float(over) / float(n),
		max_grade * 100.0, height_scale_m])
