extends TerrainProvider
class_name TileTerrainProvider

var terrain_layer: TileMapLayer
var road_layer: TileMapLayer
var altitude_func: Callable
var noise_alt: Noise
var noise_moist: Noise
var height_scale_m: float = 100.0
var mud_wetness: float = 0.8
var max_grade: float = 0.15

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
	if road_layer != null and road_layer.get_cell_source_id(cell) != -1:
		match road_layer.get_cell_atlas_coords(cell).y:
			5, 6: return SurfaceType.get_surface(&"gravel")
			7, 8: return SurfaceType.get_surface(&"concrete")
			9, 10: return SurfaceType.get_surface(&"asphalt")
			_: return SurfaceType.get_surface(&"dirt")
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

func _noise_info(cell: Vector2i) -> Vector3:
	if _noise_cache.has(cell):
		return _noise_cache[cell]
	var gx: float = 0.0
	var gy: float = 0.0
	var wet: float = 0.0
	
	if altitude_func.is_valid() or noise_alt != null:
		var cell_m: float = float(Global.TILE_SIZE) / SimUnits.PX_PER_M
		var x: float = float(cell.x)
		var y: float = float(cell.y)
		var k: float = height_scale_m / cell_m
		
		if altitude_func.is_valid():
			gx = (altitude_func.call(x + 0.5, y) - altitude_func.call(x - 0.5, y)) * k
			gy = (altitude_func.call(x, y + 0.5) - altitude_func.call(x, y - 0.5)) * k
		else:
			gx = (noise_alt.get_noise_2d(x + 0.5, y) - noise_alt.get_noise_2d(x - 0.5, y)) * k
			gy = (noise_alt.get_noise_2d(x, y + 0.5) - noise_alt.get_noise_2d(x, y - 0.5)) * k
			
		var g := Vector2(gx, gy).limit_length(max_grade)
		gx = g.x
		gy = g.y
		
	if noise_moist != null:
		wet = clampf((noise_moist.get_noise_2d(float(cell.x), float(cell.y)) + 0.1) / 0.9, 0.0, 1.0)
	var info := Vector3(gx, gy, wet)
	_noise_cache[cell] = info
	return info


func measure_grade(area: Rect2i) -> void:
	var steepest: float = 0.0
	var sum: float = 0.0
	var n: int = 0
	for cx in range(area.position.x, area.end.x):
		for cy in range(area.position.y, area.end.y):
			var info: Vector3 = _noise_info(Vector2i(cx, cy))
			var g: float = Vector2(info.x, info.y).length()
			steepest = maxf(steepest, g)
			sum += g
			n += 1
	print("TileTerrainProvider: steepest %.1f %%, average %.1f %% (height_scale_m = %.1f)" % [
		steepest * 100.0, sum / maxf(float(n), 1.0) * 100.0, height_scale_m])
