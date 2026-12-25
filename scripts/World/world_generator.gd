extends Node
class_name WorldGenerator

@export var noiseHeigthText: NoiseTexture2D
@export var noiseContText: NoiseTexture2D
@export var noiseRidgText: NoiseTexture2D
@export var noiseRiverText: NoiseTexture2D
@export var noiseTempText: NoiseTexture2D
@export var noiseMoistText: NoiseTexture2D
@export var noiseCoalText: NoiseTexture2D
@export var noiseIronText: NoiseTexture2D
@export var noiseLimestoneText: NoiseTexture2D
@export var noiseCopperText: NoiseTexture2D
@export var noiseSilicaText: NoiseTexture2D
@export var noiseGoldText: NoiseTexture2D
@export var noiseOilText: NoiseTexture2D

@export var TerrainLayer: TileMapLayer
@export var TopoLayer: Node2D
@export var OreLayer: TileMapLayer
@export var RoadLayer: TileMapLayer
@export var VegitationLayer: Node2D
@export var AtlasVegitation: Texture2D
@export var camera: Camera2D

const SEA_LEVEL: float = -0.10
const CONTOUR_STEP: float = 0.05
const METERS_PER_CONTOUR: float = 2.0
const CHUNK_BUDGET_USE: int = 5000

var chunk_size: int = 16
var render_distance: int = 9
var world_size: int = 300

var noise_alt: Noise
var noise_cont: Noise
var noise_ridg: Noise
var noise_temp: Noise
var noise_moist: Noise
var noise_coal: Noise
var noise_iron: Noise
var noise_limestone: Noise
var noise_copper: Noise
var noise_silica: Noise
var noise_gold: Noise
var noise_oil: Noise
var noise_river: Noise

var river_cells: Dictionary = {}
var river_bank_cells: Dictionary = {}
var water_table_grid: Dictionary = {}
var ditch_cells: Dictionary = {}
const MAX_SATURATION_DEPTH: float = 0.12
var coastal_cells: Dictionary = {}
var loaded_chunks: Dictionary = {}
var _pending_chunks: Array[Vector2i] = []
var _last_cam_chunk := Vector2i(1 << 30, 1 << 30)
var _last_reach := Vector2i(-1, -1)

var overlay_material: ShaderMaterial

enum VegKind {
	PINE, SPRUCE, BIRCH, LARCH,
	OAK, MAPLE, BEECH, ASH,
	WILLOW, ALDER,
	SCRUB_PINE, DEAD_SNAG,
	HAZEL_BUSH, BRAMBLE, JUNIPER, HEATHER,
	BLUEBERRY_SHRUB, WILLOW_SCRUB, GORSE, FERN_CLUSTER,
	TALL_GRASS_TUFT, CLOVER_PATCH, MOSS_MAT, LICHEN_PATCH,
	REED_CLUMP, SEDGE_TUSSOCK, DRY_GRASS_TUFT, FALLEN_LEAVES,
	DANDELION_PATCH, WILDFLOWER_MEADOW,
	LILY_PAD, WATER_WEED, DUCKWEED, MUSHROOM_RING,
	LOG_WITH_MOSS, TREE_STUMP,
	PEBBLE_CLUSTER, BOULDER_SMALL, BOULDER_MOSSY, DRIFTWOOD
}

const VEGATLAS: Dictionary = {
	VegKind.PINE: Rect2i(Vector2i(0, 0), Vector2i(28, 27)),
	VegKind.HAZEL_BUSH: Rect2i(Vector2i(0, 29), Vector2i(12, 12)),
	VegKind.HEATHER: Rect2i(Vector2i(0, 42), Vector2i(8, 8)),
	VegKind.MOSS_MAT: Rect2i(Vector2i(0, 51), Vector2i(8, 8)),
	VegKind.LILY_PAD: Rect2i(Vector2i(0, 61), Vector2i(6, 6)),
	VegKind.MUSHROOM_RING: Rect2i(Vector2i(0, 68), Vector2i(8, 8)),
	VegKind.PEBBLE_CLUSTER: Rect2i(Vector2i(0, 77), Vector2i(8, 8)),
}

var _veg_textures: Dictionary = {}

func initialize(seed_value: int, p_overlay_material: ShaderMaterial) -> void:
	overlay_material = p_overlay_material

	noiseHeigthText.noise.seed = seed_value
	noiseContText.noise.seed = seed_value + 10
	noiseRidgText.noise.seed = seed_value + 20
	noiseTempText.noise.seed = seed_value + 30
	noiseMoistText.noise.seed = seed_value + 40
	noiseCoalText.noise.seed = seed_value + 50
	noiseIronText.noise.seed = seed_value + 60
	noiseLimestoneText.noise.seed = seed_value + 70
	noiseCopperText.noise.seed = seed_value + 80
	noiseSilicaText.noise.seed = seed_value + 90
	noiseGoldText.noise.seed = seed_value + 100
	noiseOilText.noise.seed = seed_value + 200
	noiseRiverText.noise.seed = seed_value + 300

	noise_alt = noiseHeigthText.noise
	noise_cont = noiseContText.noise
	noise_ridg = noiseRidgText.noise
	noise_temp = noiseTempText.noise
	noise_moist = noiseMoistText.noise
	noise_coal = noiseCoalText.noise
	noise_iron = noiseIronText.noise
	noise_limestone = noiseLimestoneText.noise
	noise_copper = noiseCopperText.noise
	noise_silica = noiseSilicaText.noise
	noise_gold = noiseGoldText.noise
	noise_oil = noiseOilText.noise
	noise_river = noiseRiverText.noise

	_build_veg_textures()
	generate_rivers()

	if camera:
		update_chunks_around_camera(-1)

func _build_veg_textures() -> void:
	_veg_textures.clear()
	if AtlasVegitation == null:
		return
	for kind in VEGATLAS:
		var atlas := AtlasTexture.new()
		atlas.atlas = AtlasVegitation
		atlas.region = VEGATLAS[kind]
		_veg_textures[kind] = atlas

func update_chunks_around_camera(budget_use: int = CHUNK_BUDGET_USE) -> void:
	if camera == null:
		return
	_queue_chunks_around_camera()
	_generate_pending_chunks(budget_use)

func _queue_chunks_around_camera() -> void:
	var cam_tile := TerrainLayer.local_to_map(camera.global_position)
	var cam_chunk := Vector2i(floori(float(cam_tile.x) / chunk_size), floori(float(cam_tile.y) / chunk_size))

	var chunk_px := float(chunk_size * Global.TILE_SIZE)
	var half_view: Vector2 = TerrainLayer.get_viewport_rect().size / camera.zoom / 2.0
	var reach := Vector2i(ceili(half_view.x / chunk_px) + 1, ceili(half_view.y / chunk_px) + 1)
	reach = reach.min(Vector2i(render_distance, render_distance))

	if cam_chunk == _last_cam_chunk and reach == _last_reach:
		return
	_last_cam_chunk = cam_chunk
	_last_reach = reach

	var limit: int = world_size / 2
	_pending_chunks.clear()
	for x in range(cam_chunk.x - reach.x, cam_chunk.x + reach.x + 1):
		for y in range(cam_chunk.y - reach.y, cam_chunk.y + reach.y + 1):
			if absi(x) >= limit or absi(y) >= limit:
				continue
			var key := Vector2i(x, y)
			if not loaded_chunks.has(key):
				_pending_chunks.append(key)

	_pending_chunks.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(cam_chunk) > b.distance_squared_to(cam_chunk))

func _generate_pending_chunks(budget_used: int) -> void:
	var start := Time.get_ticks_usec()
	while not _pending_chunks.is_empty():
		var key: Vector2i = _pending_chunks.pop_back()
		if loaded_chunks.has(key):
			continue
		generate_chunk(key.x, key.y)
		loaded_chunks[key] = true
		if budget_used >= 0 and Time.get_ticks_usec() - start > budget_used:
			break

func generate_chunk(chunk_x: int, chunk_y: int) -> void:
	var start_x: int = chunk_x * chunk_size
	var start_y: int = chunk_y * chunk_size

	var img := Image.create(chunk_size + 2, chunk_size + 2, false, Image.FORMAT_RGBAF)
	var veg_chunk := VegChunk.new()
	if VegitationLayer != null:
		VegitationLayer.add_child(veg_chunk)

	for x in range(-1, chunk_size + 1):
		for y in range(-1, chunk_size + 1):
			var wx: int = start_x + x
			var wy: int = start_y + y
			var altitude: float = get_altitude(wx, wy)
			var near_river: bool = river_bank_cells.has(Vector2i(wx, wy))
			var wet: float = get_wetness_at(wx, wy, altitude, near_river)
			var soil_kind: SoilType.Kind = SoilDatabase.get_soil_kind_at(wx, wy, altitude, wet, SEA_LEVEL, CONTOUR_STEP, near_river)

			if x >= 0 and x < chunk_size and y >= 0 and y < chunk_size:
				altitude = set_biome(wx, wy, altitude, wet, near_river, soil_kind)
				place_ores(wx, wy, altitude)
				place_vegetation(wx, wy, altitude, near_river, soil_kind, veg_chunk)

			img.set_pixel(x + 1, y + 1, Color(altitude, wet, 0.0, float(soil_kind) / 255.0))

	veg_chunk.queue_redraw()

	var tex := ImageTexture.create_from_image(img)
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.material = overlay_material
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.region_enabled = true
	sprite.region_rect = Rect2(1, 1, chunk_size, chunk_size)
	sprite.position = TerrainLayer.map_to_local(Vector2i(start_x, start_y)) - Vector2(Global.TILE_SIZE, Global.TILE_SIZE) * 0.5
	sprite.scale = Vector2(Global.TILE_SIZE, Global.TILE_SIZE)
	TopoLayer.add_child(sprite)

func set_biome(x: int, y: int, altitude: float, wet: float, near_river: bool, soil_kind: SoilType.Kind) -> float:
	var coords := Vector2i(x, y)

	var base_temp: float = noise_temp.get_noise_2d(x, y)
	const CLIMATE_HALF_HEIGHT = 6000.0
	var latitude: float = clampf(absf(float(y)) / CLIMATE_HALF_HEIGHT, 0.0, 1.0)
	var temperature: float = base_temp + (1.0 - latitude) * 0.30 - maxf(altitude, 0.0) * 0.65
	temperature += noise_temp.get_noise_2d(x + 4000, y + 4000) * 0.05

	var river_here: bool = is_river(x, y)
	var band: int = int(floor((altitude - SEA_LEVEL) / CONTOUR_STEP))

	if altitude <= SEA_LEVEL or river_here:
		if temperature < -0.50:
			TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COLD_WATER_ATLAS)
		else:
			TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)
		if river_here:
			GridManager.astar.set_point_solid(coords, true)
			return SEA_LEVEL - 0.02
	elif band >= 14 or (band >= 12 and temperature < -0.15):
		TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.SNOW_ATLAS)
	else:
		if band == 0 and altitude < SEA_LEVEL + 0.015:
			coastal_cells[coords] = true

		match soil_kind:
			SoilType.Kind.FINE_SAND:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE,
					Tiles.COLD_SAND_ATLAS if temperature < -0.45 else Tiles.SAND_ATLAS)
			SoilType.Kind.BEDROCK, SoilType.Kind.GRAVEL:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.MOUNTAIN_ATLAS)
			SoilType.Kind.PODZOL, SoilType.Kind.PEAT:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.FORREST_ATLAS)
			_:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE,
					Tiles.GRASS_ALT_ATLAS if _cell_rand(x, y, 1) <= 0.15 else Tiles.GRASS_ATLAS)

	_update_astar_cell(coords, altitude, wet, near_river)
	return altitude

func place_ores(x: int, y: int, altitude: float) -> void:
	if altitude <= 0.02:
		return
	var coords := Vector2i(x, y)
	if altitude > 0.25 and noise_gold.get_noise_2d(x, y) > 0.62:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GOLD_ORE_ATLAS)
	elif altitude > 0.14 and noise_copper.get_noise_2d(x, y) > 0.44:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COPPER_ORE_ATLAS)
	elif altitude > 0.08 and noise_iron.get_noise_2d(x, y) > 0.36:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.IRON_ORE_ATLAS)
	elif altitude > 0.04 and noise_coal.get_noise_2d(x, y) > 0.32:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COAL_ORE_ATLAS)

func place_vegetation(x: int, y: int, altitude: float, near_river: bool, soil_kind: SoilType.Kind, veg_chunk: VegChunk) -> void:
	if VegitationLayer == null or _veg_textures.is_empty():
		return
	var coords := Vector2i(x, y)
	if is_river(x, y):
		return
	if RoadLayer.get_cell_source_id(coords) != -1 or GridManager.occupied_cells.has(coords):
		return

	var r: float = _cell_rand(x, y, 77)
	var pick: int = -1

	if altitude <= SEA_LEVEL:
		if altitude > SEA_LEVEL - 0.03 and r < 0.08:
			var water_pool: Array[int] = [VegKind.LILY_PAD, VegKind.WATER_WEED, VegKind.DUCKWEED]
			pick = water_pool[int(_cell_rand(x, y, 78) * water_pool.size())]
		else:
			return
	else:
		var band: int = int(floor((altitude - SEA_LEVEL) / CONTOUR_STEP))
		if band >= 14:
			return

		if near_river:
			if r < 0.22:
				var bank_pool: Array[int] = [
					VegKind.REED_CLUMP, VegKind.SEDGE_TUSSOCK, VegKind.WILLOW_SCRUB,
					VegKind.WILLOW, VegKind.ALDER, VegKind.DRIFTWOOD
				]
				pick = bank_pool[int(_cell_rand(x, y, 79) * bank_pool.size())]
		else:
			match soil_kind:
				SoilType.Kind.PODZOL:
					if r < 0.38:
						var p: float = _cell_rand(x, y, 80)
						if p < 0.55:
							var trees: Array[int] = [VegKind.PINE, VegKind.SPRUCE, VegKind.BIRCH, VegKind.LARCH]
							pick = trees[int(_cell_rand(x, y, 81) * trees.size())]
						elif p < 0.85:
							var under: Array[int] = [VegKind.FERN_CLUSTER, VegKind.BLUEBERRY_SHRUB, VegKind.MOSS_MAT, VegKind.HEATHER]
							pick = under[int(_cell_rand(x, y, 82) * under.size())]
						else:
							var floor_items: Array[int] = [VegKind.MUSHROOM_RING, VegKind.LOG_WITH_MOSS, VegKind.TREE_STUMP, VegKind.FALLEN_LEAVES]
							pick = floor_items[int(_cell_rand(x, y, 83) * floor_items.size())]
				SoilType.Kind.PEAT:
					if r < 0.25:
						var peat_pool: Array[int] = [
							VegKind.SEDGE_TUSSOCK, VegKind.MOSS_MAT, VegKind.HEATHER,
							VegKind.DEAD_SNAG, VegKind.ALDER, VegKind.LOG_WITH_MOSS
						]
						pick = peat_pool[int(_cell_rand(x, y, 84) * peat_pool.size())]
				SoilType.Kind.CHERNOZEM, SoilType.Kind.ALLUVIAL_LOAM, SoilType.Kind.SILT_LOAM:
					if r < 0.16:
						var p: float = _cell_rand(x, y, 85)
						if p < 0.25:
							var trees: Array[int] = [VegKind.OAK, VegKind.MAPLE, VegKind.BEECH, VegKind.ASH]
							pick = trees[int(_cell_rand(x, y, 86) * trees.size())]
						elif p < 0.45:
							var shrubs: Array[int] = [VegKind.HAZEL_BUSH, VegKind.BRAMBLE]
							pick = shrubs[int(_cell_rand(x, y, 87) * shrubs.size())]
						else:
							var meadow: Array[int] = [VegKind.TALL_GRASS_TUFT, VegKind.CLOVER_PATCH, VegKind.DANDELION_PATCH, VegKind.WILDFLOWER_MEADOW]
							pick = meadow[int(_cell_rand(x, y, 88) * meadow.size())]
				SoilType.Kind.HEAVY_CLAY:
					if r < 0.14:
						var clay_pool: Array[int] = [VegKind.TALL_GRASS_TUFT, VegKind.BRAMBLE, VegKind.WILLOW_SCRUB, VegKind.ALDER, VegKind.MOSS_MAT]
						pick = clay_pool[int(_cell_rand(x, y, 89) * clay_pool.size())]
				SoilType.Kind.SANDY_LOAM:
					if r < 0.12:
						var sandy_pool: Array[int] = [VegKind.DRY_GRASS_TUFT, VegKind.GORSE, VegKind.JUNIPER, VegKind.SCRUB_PINE, VegKind.PEBBLE_CLUSTER]
						pick = sandy_pool[int(_cell_rand(x, y, 90) * sandy_pool.size())]
				SoilType.Kind.FINE_SAND:
					if r < 0.05:
						var beach_pool: Array[int] = [VegKind.DRIFTWOOD, VegKind.PEBBLE_CLUSTER, VegKind.DRY_GRASS_TUFT]
						pick = beach_pool[int(_cell_rand(x, y, 91) * beach_pool.size())]
				SoilType.Kind.GRAVEL:
					if r < 0.10:
						var gravel_pool: Array[int] = [VegKind.PEBBLE_CLUSTER, VegKind.BOULDER_SMALL, VegKind.LICHEN_PATCH, VegKind.DRY_GRASS_TUFT, VegKind.SCRUB_PINE]
						pick = gravel_pool[int(_cell_rand(x, y, 92) * gravel_pool.size())]
				SoilType.Kind.BEDROCK:
					if r < 0.08:
						var rock_pool: Array[int] = [VegKind.LICHEN_PATCH, VegKind.BOULDER_SMALL, VegKind.BOULDER_MOSSY, VegKind.PEBBLE_CLUSTER]
						pick = rock_pool[int(_cell_rand(x, y, 93) * rock_pool.size())]

	if pick == -1:
		return

	var base_kind: int = _get_veg_base_kind(pick)
	var tex: Texture2D = _veg_textures.get(base_kind)
	if tex == null:
		return

	var world_pos: Vector2 = TerrainLayer.map_to_local(coords)
	var jitter := Vector2(
		(_cell_rand(x, y, 94) - 0.5) * Global.TILE_SIZE * 0.65,
		(_cell_rand(x, y, 95) - 0.5) * Global.TILE_SIZE * 0.65
	)
	var rot: float = _cell_rand(x, y, 96) * TAU
	var sc: float = lerpf(0.82, 1.18, _cell_rand(x, y, 97))
	veg_chunk.items.append([tex, world_pos + jitter, rot, sc])

func _get_veg_base_kind(kind: int) -> int:
	if VEGATLAS.has(kind):
		return kind
	match kind:
		VegKind.PINE, VegKind.SPRUCE, VegKind.BIRCH, VegKind.LARCH, \
		VegKind.OAK, VegKind.MAPLE, VegKind.BEECH, VegKind.ASH, \
		VegKind.WILLOW, VegKind.ALDER, VegKind.SCRUB_PINE, VegKind.DEAD_SNAG:
			return VegKind.PINE
		VegKind.HAZEL_BUSH, VegKind.BRAMBLE, VegKind.JUNIPER, \
		VegKind.BLUEBERRY_SHRUB, VegKind.WILLOW_SCRUB, VegKind.GORSE, VegKind.FERN_CLUSTER:
			return VegKind.HAZEL_BUSH
		VegKind.HEATHER, VegKind.DANDELION_PATCH, VegKind.WILDFLOWER_MEADOW:
			return VegKind.HEATHER
		VegKind.TALL_GRASS_TUFT, VegKind.CLOVER_PATCH, VegKind.MOSS_MAT, \
		VegKind.LICHEN_PATCH, VegKind.REED_CLUMP, VegKind.SEDGE_TUSSOCK, \
		VegKind.DRY_GRASS_TUFT, VegKind.FALLEN_LEAVES:
			return VegKind.MOSS_MAT
		VegKind.LILY_PAD, VegKind.WATER_WEED, VegKind.DUCKWEED:
			return VegKind.LILY_PAD
		VegKind.MUSHROOM_RING, VegKind.TREE_STUMP, VegKind.LOG_WITH_MOSS:
			return VegKind.MUSHROOM_RING
		VegKind.PEBBLE_CLUSTER, VegKind.BOULDER_SMALL, VegKind.BOULDER_MOSSY, VegKind.DRIFTWOOD:
			return VegKind.PEBBLE_CLUSTER
	return VegKind.MOSS_MAT

func get_altitude(x: float, y: float) -> float:
	var cont: float = noise_cont.get_noise_2d(x, y) * 0.72
	var detail: float = noise_alt.get_noise_2d(x, y) * 0.14
	var base_alt: float = cont + detail
	if base_alt > 0.08:
		var ridge: float = 1.0 - abs(noise_ridg.get_noise_2d(x, y))
		var sharp_ridge: float = pow(clampf(ridge, 0.0, 1.0), 5.0)
		var mountain_mask: float = clampf((base_alt - 0.08) / 0.25, 0.0, 1.0)
		base_alt += sharp_ridge * 0.58 * mountain_mask
	return base_alt

func is_river(x: int, y: int) -> bool:
	return river_cells.has(Vector2i(x, y))

func generate_rivers(river_count: int = 40, max_steps: int = 2000) -> void:
	river_cells.clear()
	river_bank_cells.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = Global.world_seed + 500
	var half_span: int = (world_size * chunk_size) / 2

	var wiggle_noise := FastNoiseLite.new()
	wiggle_noise.seed = Global.world_seed + 777
	wiggle_noise.frequency = 0.04

	var river_starts: Array[Vector2i] = []
	const MIN_RIVER_SPACING: float = 160.0

	var attempts: int = 0
	var spawned: int = 0
	while spawned < river_count and attempts < river_count * 60:
		attempts += 1
		var search_range: int = 600 if spawned < 8 else half_span - 100
		var start := Vector2i(
			rng.randi_range(-search_range, search_range),
			rng.randi_range(-search_range, search_range)
		)
		if get_altitude(start.x, start.y) < 0.25:
			continue

		var too_close: bool = false
		for existing in river_starts:
			if start.distance_to(existing) < MIN_RIVER_SPACING:
				too_close = true
				break
		if too_close:
			continue

		var path: Array[Vector2i] = _trace_river_path(start, max_steps, wiggle_noise)
		if path.size() > 30:
			spawned += 1
			river_starts.append(start)
			_carve_river_path(path)

	print("Rivers generated: %d (core: %d, seasonal banks: %d)" % [spawned, river_cells.size(), river_bank_cells.size()])

func _trace_river_path(start: Vector2i, max_steps: int, wiggle_noise: FastNoiseLite) -> Array[Vector2i]:
	var pos := Vector2(start)
	var vel := Vector2.ZERO
	var path: Array[Vector2i] = []
	var reached_sea: bool = false

	for _step in range(max_steps):
		var cell := Vector2i(roundi(pos.x), roundi(pos.y))
		if path.is_empty() or path[-1] != cell:
			path.append(cell)

		var current_alt: float = get_altitude(pos.x, pos.y)
		if current_alt <= SEA_LEVEL - 0.005:
			if _is_big_sea(cell, 1500):
				reached_sea = true
				break

		var gx: float = get_altitude(pos.x + 6.0, pos.y) - get_altitude(pos.x - 6.0, pos.y)
		var gy: float = get_altitude(pos.x, pos.y + 6.0) - get_altitude(pos.x, pos.y - 6.0)
		var downhill := Vector2(-gx, -gy)

		var target_dir: Vector2
		if downhill.length_squared() < 0.000005 or current_alt <= -0.09:
			if vel == Vector2.ZERO:
				break
			target_dir = vel
		else:
			downhill = downhill.normalized()
			var perp := Vector2(-downhill.y, downhill.x)
			var wiggle: float = wiggle_noise.get_noise_2d(pos.x, pos.y) * 0.55
			target_dir = (downhill + perp * wiggle).normalized()

		vel = target_dir if vel == Vector2.ZERO else vel.lerp(target_dir, 0.25).normalized()
		pos += vel * 0.5

	if reached_sea:
		return path
	return []

func _carve_river_path(path: Array[Vector2i]) -> void:
	for p in path:
		var p_alt: float = get_altitude(p.x, p.y)
		var r: int = 1 if p_alt > 0.15 else 2
		var flood_r: int = r + 1
		for ox in range(-flood_r, flood_r + 1):
			for oy in range(-flood_r, flood_r + 1):
				var dist_sq: int = ox * ox + oy * oy
				var c := Vector2i(p.x + ox, p.y + oy)
				if dist_sq <= r * r + 1:
					river_cells[c] = true
				elif dist_sq <= flood_r * flood_r + 1 and not river_cells.has(c):
					river_bank_cells[c] = true

func _is_big_sea(start: Vector2i, min_tiles: int = 1500) -> bool:
	var queue: Array[Vector2i] = [start]
	var visited: Dictionary = {start: true}
	var head: int = 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if visited.size() >= min_tiles:
			return true
		for d in dirs:
			var np: Vector2i = cur + d
			if visited.has(np):
				continue
			if get_altitude(np.x, np.y) <= SEA_LEVEL:
				visited[np] = true
				queue.append(np)
	return false

func _update_astar_cell(coords: Vector2i, altitude: float, wet: float, near_river: bool) -> void:
	if altitude < SEA_LEVEL:
		GridManager.astar.set_point_solid(coords, true)
		return
	if RoadLayer.get_cell_source_id(coords) != -1 or GridManager.occupied_cells.has(coords):
		return

	var soil: SoilType = SoilDatabase.get_soil(
		SoilDatabase.get_soil_kind_at(coords.x, coords.y, altitude, wet, SEA_LEVEL, CONTOUR_STEP, near_river)
	)
	var strength: float = lerpf(soil.bearing_dry, soil.bearing_wet, wet)
	var soil_weight: float = clampf(3.0 / maxf(strength, 0.25), 1.8, 12.0)

	var gx: float = get_altitude(float(coords.x) + 1.0, float(coords.y)) - altitude
	var gy: float = get_altitude(float(coords.x), float(coords.y) + 1.0) - altitude
	var slope_penalty: float = Vector2(gx, gy).length() * 25.0

	GridManager.astar.set_point_weight_scale(coords, soil_weight + slope_penalty)

func _cell_rand(x: int, y: int, salt: int) -> float:
	return float(posmod(hash(Vector3i(x, y, Global.world_seed + salt)), 10000)) / 10000.0

func get_water_table(x: int, y: int, altitude: float, near_river: bool) -> float:
	var c := Vector2i(x, y)
	if water_table_grid.has(c):
		return water_table_grid[c]

	var base_wt: float = SEA_LEVEL + 0.02 + Global.global_water_table_offset

	if is_river(x, y) or near_river:
		base_wt = maxf(base_wt, altitude - 0.01)
	elif altitude <= SEA_LEVEL + 0.03:
		base_wt = maxf(base_wt, SEA_LEVEL + 0.01)
	else:
		var hill_drain: float = maxf(altitude - SEA_LEVEL, 0.0) * 0.55
		var local_moist: float = clampf((noise_moist.get_noise_2d(float(x), float(y)) + 0.1) / 0.9, 0.0, 1.0)
		base_wt = altitude - hill_drain + local_moist * 0.06

	if ditch_cells.has(c):
		base_wt = minf(base_wt, ditch_cells[c])

	return base_wt

func get_wetness_at(x: int, y: int, altitude: float, near_river: bool) -> float:
	var wt: float = get_water_table(x, y, altitude, near_river)
	var depth: float = altitude - wt
	return clampf(1.0 - (depth / MAX_SATURATION_DEPTH), 0.0, 1.0)
