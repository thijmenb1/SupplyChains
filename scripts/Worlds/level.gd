extends Node2D
@export var noiseHeigthText : NoiseTexture2D
@export var noiseContText: NoiseTexture2D
@export var noiseRidgText: NoiseTexture2D
@export var noiseRiverText: NoiseTexture2D
@export var noiseTempText: NoiseTexture2D
@export var noiseMoistText: NoiseTexture2D
@export var noiseCoalText : NoiseTexture2D
@export var noiseIronText: NoiseTexture2D
@export var noiseLimestoneText: NoiseTexture2D
@export var noiseCopperText: NoiseTexture2D
@export var noiseSilicaText: NoiseTexture2D
@export var noiseGoldText: NoiseTexture2D
@export var noiseOilText: NoiseTexture2D

@export var TerrainLayer: TileMapLayer
@export var TopoLayer: Node2D
@export var ConstructionLayer: TileMapLayer
@export var OreLayer: TileMapLayer
@export var RoadLayer: TileMapLayer
@export var PreviewLayer: TileMapLayer
@export var camera: Camera2D

@export var TreeScene: PackedScene
@export var TreeLayer: Node2D

#generation vars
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
var coastal_cells: Dictionary = {}

var tide_level: float = 0.0
var _tide_time: float = 0.0
var _last_month: int = -1
var _last_tide_high: bool = false

var chunk_size: int = 16
var render_distance: int = 9
const CHUNK_BUDGET_USE: int = 5000
var loaded_chunks: Dictionary = {}
var world_size : int = 300

var _pending_chunks: Array[Vector2i] = []
var _last_cam_chunk := Vector2i(1 << 30, 1 << 30)
var _last_reach := Vector2i(-1,-1)
 
const SEA_LEVEL: float = -0.10
const CONTOUR_STEP: float = 0.05
enum OverlayMode { NONE = 0, TOPO = 1, MOISTURE = 2, RESOURCE = 3 }
var _overlay_material: ShaderMaterial
var current_overlay: OverlayMode = OverlayMode.NONE
var _terrain_provider: TileTerrainProvider

var selected_terrainSet: int = 0

var selectedCell

var is_dragging_left: bool = false
var is_dragging_right: bool = false
var last_drag_cell: Vector2i = Vector2i(-9999, -9999)

var drag_start_cell: Vector2i = Vector2i.ZERO
var is_dragging_mine: bool = false
const MINE_MAX_SIDE: int = 20

var airstrip_start: Vector2i = Vector2i(-9999, -9999)
var airstrip_dragging: bool = false
var airstrip_edit_index: int = -1
var airstrip_edit_axis: String = ""
const AIRSTRIP_GRAB_TOLERANCE: int = 2
const AIRSTRIP_MIN_LENGTH: int = 30
const AIRSTRIP_WIDTH: int = 3
const AIRSTRIP_MIN_DRAG: int = 5

var taxiway_start: Vector2i = Vector2i(-9999, -9999)
var taxiway_dragging: bool = false
const TAXIWAY_WIDTH: int = 2

func _ready():
	var total_grid_span = world_size * chunk_size
	GridManager.setup_astar_grid(total_grid_span, total_grid_span)
	
	# Randomize seeds
	Global.world_seed = Global.pending_load.get("world_seed", randi() & 0x7fffffff)
	noiseHeigthText.noise.seed = Global.world_seed
	noiseContText.noise.seed = Global.world_seed +10
	noiseRidgText.noise.seed = Global.world_seed + 20
	noiseTempText.noise.seed = Global.world_seed + 30
	noiseMoistText.noise.seed = Global.world_seed + 40
	noiseCoalText.noise.seed = Global.world_seed + 50
	noiseIronText.noise.seed = Global.world_seed + 60
	noiseLimestoneText.noise.seed = Global.world_seed + 70
	noiseCopperText.noise.seed = Global.world_seed + 80
	noiseSilicaText.noise.seed = Global.world_seed + 90
	noiseGoldText.noise.seed = Global.world_seed + 100
	noiseOilText.noise.seed = Global.world_seed + 200
	noiseRiverText.noise.seed = Global.world_seed + 300
	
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
	
	generate_rivers()
	
	set_overlay_mode(current_overlay)
	
	selected_terrainSet = 0
	Global.build_stage = Global.BuildStage.PLACE_RUNWAY
	Global.resource_box_placed = false
	Global.starter_vehicles_spawned = false
	Global.baseBuild = false
	Global.first_trade_done = false

	Global.vehicle_layer = $VehicleLayer
	Global.route_layer = $RouteLayer
	Global.road_layer = $RoadLayer
	Global.ore_layer = $OreLayer
	Global.terrain_layer = $TerrainLayer
	Global.construction_layer = $ConstructionLayer
	
	Save.apply_pending_load()
	
	var tp = TileTerrainProvider.new()
	tp.terrain_layer = TerrainLayer
	tp.road_layer = RoadLayer
	tp.noise_alt = noise_alt
	tp.noise_moist = noise_moist
	tp.altitude_func = Callable(self, "get_altitude")
	tp.add_mud_zone(Rect2i(40, 30, 6, 4))
	tp.add_grade_zone(Rect2i(60, 30, 8, 4), Vector2(0.08, 0.0))
	tp.measure_grade(Rect2i(-500, -500, 1000, 1000))
	VehicleSimulator.set_terrain(tp)
	add_child(VehicleDebugOverlay.new())
	add_child(preload("res://scripts/Vehicles/adapters/sim_test_controller.gd").new())
	_overlay_material = ShaderMaterial.new()
	_overlay_material.shader = preload("res://shaders/overlay.gdshader")
	_terrain_provider = tp
	if _overlay_material:
		_overlay_material.set_shader_parameter("sea_level", SEA_LEVEL)
		_overlay_material.set_shader_parameter("contour_step", CONTOUR_STEP)
		_overlay_material.set_shader_parameter("mud_wetness", tp.mud_wetness)
		_overlay_material.set_shader_parameter("overlay_mode", int(current_overlay))
	
	if camera:
		update_chunks_around_camera(-1)

func _apply_build_stage_tool() -> void:
	match Global.build_stage:
		Global.BuildStage.PLACE_RESOURCE_BOX:
			Global.selected_factory_type = "resourceBox"
			Global.clickMode = "place_factory"
			Global.baseBuild = false
		Global.BuildStage.PLACE_RUNWAY:
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.AIRSTRIP_DIRT
			Global.clickMode = "place_airstrip"
			Global.baseBuild = false
		Global.BuildStage.PLACE_TERMINAL:
			Global.selected_factory_type = "cargoTerminal"
			Global.clickMode = "place_factory"
			Global.baseBuild = false
		Global.BuildStage.PLACE_TAXIWAY:
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.AIRSTRIP_DIRT
			Global.clickMode = "place_taxiway"
			Global.baseBuild = false
			if Global.has_taxiway_connection():
				Global.advance_build_stage()
		Global.BuildStage.PLACE_BASE_TILES:
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.BASE
			Global.clickMode = "place_terrainSet"
			Global.baseBuild = false
		Global.BuildStage.READY:
			Global.baseBuild = true


func _process(_delta):
	selectedCell = RoadLayer.local_to_map(RoadLayer.get_global_mouse_position())
	if camera:
		update_chunks_around_camera()
	
	if PreviewLayer:
		PreviewLayer.clear()
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			previewTile()
	
		_apply_build_stage_tool()
	
	_update_water_systems(_delta)
	
	if Global.build_stage == Global.BuildStage.READY:
		if Input.is_action_just_pressed("select_1"):
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.SINGEL_ROAD_GRAVEL
			Global.selcted_tile = Vector2i(1,5)
			Global.clickMode = "place_terrainSet"
		if Input.is_action_just_pressed("select_2"):
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.SINGEL_ROAD_CEMENT
			Global.selcted_tile = Vector2i(1,7)
			Global.clickMode = "place_terrainSet"
		if Input.is_action_just_pressed("select_3"):
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.SINGEL_ROAD_ASPHALT
			Global.selcted_tile = Vector2i(1,9)
			Global.clickMode = "place_terrainSet"
		if Input.is_action_just_pressed("select_4"):
			selected_terrainSet = 0
			Global.selected_terrain = Tiles.BASE
			Global.selcted_tile = Vector2i(0,19)
			Global.clickMode = "place_terrainSet"
		if Input.is_action_just_pressed("select_5"):
			Global.selcted_tile = Vector2i(0,0)
			Global.selected_factory_type = "blast"
			Global.show_factory_cost("blast")
			Global.clickMode = "place_factory"
	if Input.is_action_just_pressed("esc"):
		if Global.clickMode != "highlight":
			Global.clickMode = "highlight"
			Global.mining_select_vehicle = ""
			is_dragging_mine = false
		else:
			pass
	if Input.is_action_just_pressed("speedUpTime"):
		Global.speed_up()
	if Input.is_action_just_pressed("slowDownTime"):
		Global.slow_down()
	if Input.is_action_just_pressed("pause"):
		Global.toggle_pause()


func _unhandled_input(event: InputEvent) -> void:
	selectedCell = RoadLayer.local_to_map(RoadLayer.get_global_mouse_position())	
	
	if Global.clickMode == "select_mining_area":
		_handle_mining_area_input(event)
		return
	
	if Input.is_action_just_pressed("cycle_overlay"):
		set_overlay_mode((int(current_overlay) + 1) % 4 as OverlayMode)
	
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			Global.factory_ui_open = false
			Global.vehicle_ui_open = false
			
			if event.button_index == MOUSE_BUTTON_LEFT and Global.clickMode != "place_factory":
				var building = GridManager.get_building_at(selectedCell)
				if building is FactoryInstance:
					Global.factory_ui_selected = building.factory_name
					Global.factory_ui_open = true
		
		if event.button_index == MOUSE_BUTTON_LEFT:
			if Global.clickMode == "place_airstrip":
				if event.pressed:
					start_airstrip_drag()
				else:
					commit_airstrip_drag()
					
			elif Global.clickMode == "place_taxiway":
				if event.pressed:
					start_taxiway_drag()
				else:
					commit_taxiway_drag()
			if Global.clickMode == "place_factory":
				place_factory()
			else:
				paint_road()
				last_drag_cell = selectedCell
				is_dragging_left = event.pressed
				
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if Global.clickMode == "place_factory":
				demolish_factory()
				return
			
			erase_road()
			last_drag_cell = selectedCell
			is_dragging_right = event.pressed

	elif event is InputEventMouseMotion:
		if selectedCell != last_drag_cell:
			last_drag_cell = selectedCell
			
			if is_dragging_left:
				paint_road()
			elif is_dragging_right:
				erase_road()

	elif event is InputEventMouseMotion:
		var current_cell = RoadLayer.local_to_map(RoadLayer.get_global_mouse_position())
		
		if current_cell != last_drag_cell:
			last_drag_cell = current_cell
			
			if is_dragging_left:
				paint_road()
			elif is_dragging_right:
				erase_road()
	
func paint_road():
	if Global.clickMode == "highlight":
		return
	if Global.mouseIsOVerUI: return
	if GridManager.get_building_at(selectedCell) != null: return
	if selectedCell in Global.baseTiles:
		if not selectedCell in Global.occupied_base_tiles:
			Global.baseTiles.erase(selectedCell)
		else:
			return
	
	for existing in Global.factorys:
		if existing["grid_pos"] == selectedCell:
			Global.factorys.erase(existing)

	if Global.clickMode == "place_terrainSet":
		if Global.selected_terrain in [Tiles.SINGEL_ROAD_GRAVEL, Tiles.SINGEL_ROAD_CEMENT, Tiles.SINGEL_ROAD_ASPHALT]:
			var cost: Dictionary = Global.get_road_construction_cost(Global.selected_terrain)
			var result: Dictionary = {
				"terrain_set": selected_terrainSet,
				"terrain": Tiles.ROAD_TERRAIN,
				"is_colored_road": true,
				"road_color": Global.selected_terrain
			}
			Global.start_construction("road", [selectedCell], cost, result)
		else:
			RoadLayer.set_cells_terrain_connect([selectedCell], selected_terrainSet, Global.selected_terrain, false)
			GridManager.astar.set_point_weight_scale(selectedCell, 1.0)
			if Global.selected_terrain == Tiles.BASE && !Global.baseTiles.has(selectedCell):
				Global.baseTiles.append(selectedCell)
				if Global.build_stage == Global.BuildStage.PLACE_BASE_TILES and Global.baseTiles.size() >= Global.BASE_TILES_REQUIRED:
					Global.advance_build_stage()
					Global.spawn_starter_vehicles()
	
	elif Global.clickMode == "place_tile":
		RoadLayer.set_cell(selectedCell, Tiles.ROAD_SOURCE, Global.selcted_tile)
#		GridManeger.astar.set_point_weight_scale(selectedCell, 1.0)

	Global.update_path_reachability()
	Global.mark_routes_dirty()

func erase_road():
	var site = Global.get_construction_site_at(selectedCell)
	if site != null:
		Global.cancel_construction(site)
		return
	
	if GridManager.get_building_at(selectedCell) != null: return
	
	if selectedCell in Global.baseTiles:
		if not selectedCell in Global.occupied_base_tiles:
			Global.baseTiles.erase(selectedCell)
		else:
			return
	
	GridManager.road_colors.erase(selectedCell)
	RoadLayer.erase_cell(selectedCell)
	GridManager.astar.set_point_weight_scale(selectedCell, 5.0)
	Global.update_path_reachability()
	Global.mark_routes_dirty()

func start_airstrip_drag():
	if Global.mouseIsOVerUI: return
	
	var grab = find_airstrip_end_grab(selectedCell)
	if grab["index"] != -1:
		airstrip_edit_index = grab["index"]
		airstrip_edit_axis = grab["axis"]
		airstrip_start = grab["anchor"]
	else:
		airstrip_edit_index = -1
		airstrip_edit_axis = ""
		airstrip_start = selectedCell
	
	airstrip_dragging = true

func commit_airstrip_drag():
	if not airstrip_dragging: return
	airstrip_dragging = false
	
	var raw_footprint = get_airstrip_footprint(airstrip_start, selectedCell, false)
	
	if airstrip_edit_index == -1 and raw_footprint["length"] < AIRSTRIP_MIN_DRAG:
		Global.show_popup("Drag at least %s tiles to place an airstrip" % AIRSTRIP_MIN_DRAG)
		reset_airstrip_drag_state()
		return
	
	var footprint = get_airstrip_footprint(airstrip_start, selectedCell, true, airstrip_edit_axis)
	var own_cells: Array = []
	if airstrip_edit_index != -1:
		own_cells = Global.airstrips[airstrip_edit_index]["cells"]
	if not is_airstrip_valid(footprint["cells"], own_cells):
		Global.show_popup("Airstrip placement rejected incaid cell in footprint")
		reset_airstrip_drag_state()
		return
	
	if airstrip_edit_index != -1:
		var old_strip = Global.airstrips[airstrip_edit_index]
		GridManager.set_cells_astar_solid(old_strip["cells"], false)
		for cell in old_strip["cells"]:
			RoadLayer.erase_cell(cell)
			GridManager.astar.set_point_weight_scale(cell, 5.0)
		Global.airstrips[airstrip_edit_index] = footprint
		RoadLayer.set_cells_terrain_connect(footprint["cells"], selected_terrainSet, Global.selected_terrain, false)
		for cell in footprint["cells"]:
			GridManager.astar.set_point_weight_scale(cell, 1.0)
		GridManager.set_cells_astar_solid(footprint["cells"], true)
		Global.mark_routes_dirty()
		Global.show_popup("Airstrip extended: %s tiles" % footprint["length"])
	else:
		var cost: Dictionary = Global.get_area_construction_cost(Global.AIRSTRIP_COST.airstrip["resources"], Global.AIRSTRIP_COST.airstrip["building_time"], footprint["cells"].size())
		var result: Dictionary = {
			"terrain_set": selected_terrainSet,
			"terrain": Global.selected_terrain,
			"footprint": footprint,
		}
		var site = Global.start_construction("airstrip", footprint["cells"], cost, result)
		if site != null and Global.build_stage == Global.BuildStage.PLACE_RUNWAY:
			Global.advance_build_stage()
		Global.show_popup("Airstrip construction started: %s tiles" % footprint["length"])
	
	reset_airstrip_drag_state()

func reset_airstrip_drag_state():
	airstrip_start = Vector2i(-9999, -9999)
	airstrip_edit_index = -1
	airstrip_edit_axis = ""

func get_airstrip_footprint(start: Vector2i, end: Vector2i, enforce_min: bool, forced_axis: String = "") -> Dictionary:
	return _get_strip_footprint(start, end, enforce_min, forced_axis, AIRSTRIP_WIDTH, AIRSTRIP_MIN_LENGTH)

func get_taxiway_footprint(start: Vector2i, end: Vector2i) -> Dictionary:
	return _get_strip_footprint(start, end, false, "", TAXIWAY_WIDTH, 1)

func _get_strip_footprint(start: Vector2i, end: Vector2i, enforce_min: bool, forced_axis: String, width: int, min_length: int) -> Dictionary:
	var diff: Vector2i = end - start
	var direction: Vector2i
	var raw_length: int
	
	var use_x_axis: bool
	if forced_axis == "x":
		use_x_axis = true
	elif forced_axis == "y":
		use_x_axis = false
	else:
		use_x_axis = abs(diff.x) >= abs(diff.y)
	
	if use_x_axis:
		direction = Vector2i(1 if diff.x >= 0 else -1, 0)
		raw_length = abs(diff.x) + 1
	else:
		direction = Vector2i(0, 1 if diff.y >= 0 else -1)
		raw_length = abs(diff.y) + 1
	
	var length: int = max(raw_length, min_length) if enforce_min else raw_length
	var perp: Vector2i = Vector2i(-direction.y, direction.x)
	var half: int = width / 2
	var cells: Array[Vector2i] = []
	for i in range(length):
		for w in range(width):
			cells.append(start + direction * i + perp * (w - half))
	return {
		"start": start,
		"direction": direction,
		"length": length,
		"width": width,
		"cells": cells
	}

func find_airstrip_end_grab(cell: Vector2i) -> Dictionary:
	for i in range(Global.airstrips.size()):
		var strip: Dictionary = Global.airstrips[i]
		var dir: Vector2i = strip["direction"]
		var perp: Vector2i = Vector2i(-dir.y, dir.x)
		var local: Vector2i = cell - strip["start"]
		var along: int = local.x * dir.x + local.y * dir.y
		var across: int = local.x * perp.x + local.y * perp.y
		
		if abs(across) > 1:
			continue
		var length: int = strip["length"]
		var axis: String = "x" if dir.x != 0 else "y"
		
		if along <= AIRSTRIP_GRAB_TOLERANCE:
			return{"index": i, "anchor": strip["start"] + dir * (length - 1), "axis": axis}
		elif along >= length - 1 - AIRSTRIP_GRAB_TOLERANCE:
			return{"index": i, "anchor": strip["start"], "axis": axis}
	return {"index": -1, "anchor": Vector2i(-9999, -9999), "axis": ""}

func is_airstrip_valid(cells: Array, ignore_cells: Array = []) -> bool:
	for cell in cells:
		if cell in Global.baseTiles:
			return false
		if cell in ignore_cells:
			continue
		if GridManager.astar.is_in_boundsv(cell) and GridManager.astar.is_point_solid(cell):
			return false
	return true
	
func start_taxiway_drag():
	if Global.mouseIsOVerUI: return
	taxiway_start = selectedCell
	taxiway_dragging = true

func commit_taxiway_drag():
	if not taxiway_dragging: return
	taxiway_dragging = false
	
	var footprint = get_taxiway_footprint(taxiway_start, selectedCell)
	if not is_airstrip_valid(footprint["cells"]):
		Global.show_popup("Cannot place taxiway here: invalid cell in the area")
		reset_taxiway_drag_state()
		return
	
	var cost: Dictionary = Global.get_area_construction_cost(Global.AIRSTRIP_COST["taxiway"]["resources"], Global.AIRSTRIP_COST["taxiway"]["building_time"], footprint["cells"].size())
	var result: Dictionary = {
		"terrain_set": selected_terrainSet,
		"terrain": Global.selected_terrain,
		"footprint": footprint,
	}
	Global.start_construction("taxiway", footprint["cells"], cost, result)
	
	Global.show_popup("Taxiway construction started: %s tiles" % footprint["length"])
	reset_taxiway_drag_state()

func reset_taxiway_drag_state():
	taxiway_start = Vector2i(-9999, -9999)

func start_placing_factory(factory_type: String) -> void:
	Global.selected_factory_type = factory_type
	Global.show_factory_cost(factory_type)
	Global.clickMode = "place_factory"

func place_factory() -> void:
	if Global.mouseIsOVerUI: return
	var def: Dictionary = Global.BUILDING_DEFS[Global.selected_factory_type]
	var cells: Array[Vector2i] = GridManager.get_footprint_cells(selectedCell, def["size"])
	var cost: Dictionary = Global.BUILDING_CONSTRUCTION_COST.get(Global.selected_factory_type, {})
	var result: Dictionary = {"factory_type": Global.selected_factory_type}
	if Global.selected_factory_type == "cargoTerminal" and Global.build_stage == Global.BuildStage.PLACE_TERMINAL:
		result["starter_stock"] = true
	var site = Global.start_construction("factory", cells, cost, result)
	if site == null:
		return
	
	if Global.selected_factory_type == "resourceBox" and Global.build_stage == Global.BuildStage.PLACE_RESOURCE_BOX:
		Global.resource_box_placed = true
		Global.advance_build_stage()
	elif Global.selected_factory_type == "cargoTerminal" and Global.build_stage == Global.BuildStage.PLACE_TERMINAL:
		Global.advance_build_stage()
	

func demolish_factory() -> void:
	if Global.mouseIsOVerUI: return
	
	var site = Global.get_construction_site_at(selectedCell)
	if site != null:
		Global.cancel_construction(site)
		return
	
	var factory = Global.get_factory_at(selectedCell)
	if factory == null or not (factory is FactoryInstance): return

	for cell in Global.get_building_stamp(factory.factory_type):
		RoadLayer.erase_cell(factory.grid_pos + cell["offset"])
	
	Global.remove_factory(factory)

func update_chunks_around_camera(budget_use: int = CHUNK_BUDGET_USE) -> void:
	_queue_chunks_around_camera()
	_generate_pending_chunks(budget_use)

func _queue_chunks_around_camera() -> void:
	var cam_tile := TerrainLayer.local_to_map(camera.global_position)
	var cam_chunk := Vector2i(floori(float(cam_tile.x) / chunk_size), floori(float(cam_tile.y / chunk_size)))
	
	var chunk_px := float(chunk_size * Global.TILE_SIZE)
	var half_view: Vector2 = get_viewport_rect().size / camera.zoom / 2.0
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

func generate_chunk(chuck_x: int, chunk_y: int) -> void:
	var start_x = chuck_x * chunk_size
	var start_y = chunk_y * chunk_size
	
	var img := Image.create(chunk_size + 2, chunk_size + 2, false, Image.FORMAT_RGBAF)
	var cell_m: float = float(Global.TILE_SIZE) / SimUnits.PX_PER_M
	var k: float = _terrain_provider.height_scale_m / cell_m
	var max_g: float = _terrain_provider.max_grade
	
	for x in range(-1, chunk_size + 1):
		for y in range(-1, chunk_size + 1):
			var wx = start_x + x
			var wy = start_y + y
			var altitude: float
			if x >= 0 and x < chunk_size and y >= 0 and y < chunk_size:
				altitude = setBiome(wx, wy)
				placeOres(wx, wy, altitude)
			else:
				altitude = get_altitude(wx, wy)
			
			var wet: float = clampf((noise_moist.get_noise_2d(float(wx), float(wy)) + 0.1) / 0.9, 0.0, 1.0)
			var gx: float = (get_altitude(float(wx) + 0.5, float(wy)) - get_altitude(float(wx) - 0.5, float(wy))) * k
			var gy: float = (get_altitude(float(wx), float(wy) + 0.5) - get_altitude(float(wx), float(wy) - 0.5)) * k
			var slope_norm: float = clampf(Vector2(gx, gy).length() / max_g, 0.0, 1.0)
			
			img.set_pixel(x + 1, y + 1, Color(altitude, wet, slope_norm, 1.0))
	
	var tex := ImageTexture.create_from_image(img)
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.material = _overlay_material
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.region_enabled = true
	sprite.region_rect = Rect2(1, 1, chunk_size, chunk_size)
	sprite.position = TerrainLayer.map_to_local(Vector2i(start_x, start_y)) - Vector2(Global.TILE_SIZE, Global.TILE_SIZE) * 0.5
	sprite.scale = Vector2(Global.TILE_SIZE, Global.TILE_SIZE)
	TopoLayer.add_child(sprite)

func setBiome(x: int, y: int) -> float:
	var altitude: float = get_altitude(x, y)
	var coords := Vector2i(x, y)

	var base_temp: float = noise_temp.get_noise_2d(x, y)
	var moisture: float = noise_moist.get_noise_2d(x, y)

	const CLIMATE_HALF_HEIGHT = 6000.0
	var latitude: float = clamp(abs(y) / CLIMATE_HALF_HEIGHT, 0.0, 1.0)
	var temperature: float = base_temp + (1.0 - latitude) * 0.30 - max(altitude, 0.0) * 0.65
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
	elif band == 0:
		if altitude < SEA_LEVEL + 0.015:
			coastal_cells[coords] = true
		if temperature < -0.45:
			TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COLD_SAND_ATLAS)
		else:
			TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.SAND_ATLAS)
	elif band >= 14 or (band >= 12 and temperature < -0.15):
		TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.SNOW_ATLAS)
	elif band >= 11:
		TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.MOUNTAIN_ATLAS)
	else:
		if moisture < 0.08:
			if _cell_rand(x, y, 1) <= 0.15:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GRASS_ALT_ATLAS)
			else:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GRASS_ATLAS)
		else:
			TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.FORREST_ATLAS)

	update_astar_cell_from_biome(coords, altitude)
	return altitude

func placeOres(x: int, y: int, altitude: float) -> void:
	if altitude <= 0.02:
		return
	
	var coords := Vector2i(x, y)
	
	if altitude > 0.25 and noise_gold.get_noise_2d(x, y) > 0.62:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GOLD_ORE_ATLAS)
	elif altitude > 0.14 and noise_copper.get_noise_2d(x, y) > 0.44:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COPPER_ORE_ATLAS)
#	elif altitude > 0.10 and noise_silica.get_noise_2d(x, y) > 0.42:
#		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.SILICA_ORE_ATLAS)
	elif altitude > 0.08 and noise_iron.get_noise_2d(x, y) > 0.36:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.IRON_ORE_ATLAS)
#	elif altitude > 0.05 and noise_limestone.get_noise_2d(x, y) > 0.34:
#		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.LIMESTONE_ORE_ATLAS)
	elif altitude > 0.04 and noise_coal.get_noise_2d(x, y) > 0.32:
		OreLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.COAL_ORE_ATLAS)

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
		var alt: float = get_altitude(start.x, start.y)
		if alt < 0.25:
			continue
		
		# Keep river systems spread across the continent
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
	var empty: Array[Vector2i] = []
	return empty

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

func _update_water_systems(delta: float) -> void:
	_tide_time += delta
	tide_level = sin(_tide_time * 0.25) * 0.015
	var high_tide: bool = tide_level > 0.008
	if high_tide != _last_tide_high:
		_last_tide_high = high_tide
		for coords in coastal_cells:
			if TerrainLayer.get_cell_source_id(coords) == -1:
				continue
			if high_tide:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)
			else:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.SAND_ATLAS)
	
	var month: int = Global.get("current_month") if Global.get("current_month") != null else 1
	if month != _last_month:
		_last_month = month
		var melt_season: bool = month >= 4 and month <= 8 # April–August
		for coords in river_bank_cells:
			if TerrainLayer.get_cell_source_id(coords) == -1:
				continue
			if river_cells.has(coords) or coastal_cells.has(coords):
				continue
			if melt_season:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)
				GridManager.astar.set_point_solid(coords, true)
			else:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GRASS_ATLAS)
				GridManager.astar.set_point_solid(coords, false)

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

func between(val : float, start: float, end: float) -> bool:
	if val >= start and val < end:
		return true
	return false

func previewTile():
	if not PreviewLayer: return
	if Global.clickMode == "place_terrainSet":
		if Global.selected_terrain in [Tiles.SINGEL_ROAD_GRAVEL, Tiles.SINGEL_ROAD_CEMENT, Tiles.SINGEL_ROAD_ASPHALT]:
			PreviewLayer.set_cells_terrain_connect([selectedCell], selected_terrainSet, Tiles.ROAD_TERRAIN, false)
			var atlas = GridManager.road_atlas_for_color(PreviewLayer, selectedCell, Global.selected_terrain)
			if atlas.x >= 0:
				PreviewLayer.set_cell(selectedCell, Tiles.ROAD_SOURCE, atlas)
		else:
			PreviewLayer.set_cells_terrain_connect([selectedCell], selected_terrainSet, Global.selected_terrain, false)
	elif Global.clickMode == "place_tile":
		PreviewLayer.set_cell(selectedCell, Tiles.ROAD_SOURCE, Global.selcted_tile)
	elif Global.clickMode == "place_airstrip":
		var start = airstrip_start if airstrip_dragging else selectedCell
		var axis = airstrip_edit_axis if airstrip_dragging else ""
		var footprint = get_airstrip_footprint(start, selectedCell, false, axis)
		PreviewLayer.set_cells_terrain_connect(footprint["cells"], selected_terrainSet, Global.selected_terrain, false)
	elif Global.clickMode == "place_taxiway":
		var start = taxiway_start if taxiway_dragging else selectedCell
		var footprint = get_taxiway_footprint(start, selectedCell)
		PreviewLayer.set_cells_terrain_connect(footprint["cells"], selected_terrainSet, Global.selected_terrain, false)
	elif Global.clickMode == "place_factory":
		for cell in Global.get_building_stamp(Global.selected_factory_type):
			PreviewLayer.set_cell(selectedCell + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
	elif Global.clickMode == "select_mining_area":
		var start: Vector2i = drag_start_cell if is_dragging_mine else selectedCell
		var rect := _get_mine_rect(start, selectedCell)
		PreviewLayer.set_cells_terrain_connect(GridManager.get_footprint_cells(rect.position, rect.size), Tiles.ROAD_TERRAIN_SET, Tiles.CONSTRUCTION_MARKER, false)
	elif Global.clickMode == "highlight":
		PreviewLayer.set_cell(selectedCell, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)

func update_astar_cell_from_biome(coords: Vector2i, altitude: float) -> void:
	if altitude < -0.10:
		GridManager.astar.set_point_solid(coords, true)
	elif RoadLayer.get_cell_source_id(coords) == -1 and not GridManager.occupied_cells.has(coords):
		GridManager.astar.set_point_weight_scale(coords, 5.0)

func _cell_rand(x: int, y: int, salt: int) -> float:
	return float(posmod(hash(Vector3i(x, y, Global.world_seed + salt)), 10000)) / 10000.0

func _get_mine_rect(a: Vector2i, b: Vector2i) -> Rect2i:
	var max_offset := Vector2i(MINE_MAX_SIDE - 1, MINE_MAX_SIDE -1)
	var clamped_b := a + (b - a).clamp(-max_offset, max_offset)
	var top_left := Vector2i(mini(a.x, clamped_b.x), mini(a.y, clamped_b.y))
	var bottom_right := Vector2i(maxi(a.x, clamped_b.x), maxi(a.y, clamped_b.y))
	return Rect2i(top_left, bottom_right - top_left + Vector2i.ONE)

func _handle_mining_area_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if Global.mouseIsOVerUI: return
			drag_start_cell = selectedCell
			is_dragging_mine = true
		elif is_dragging_mine:
			is_dragging_mine = false
			_finalize_mining_area(drag_start_cell, selectedCell)
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_cancel_mining_area_selection()

func _cancel_mining_area_selection() -> void:
	is_dragging_mine = false
	Global.mining_select_vehicle = ""
	Global.clickMode = "highlight"

func _finalize_mining_area(start_cell: Vector2i, end_cell: Vector2i) -> void:
	var vehicle: VehicleBody = VehicleManager.vehicles.get(Global.mining_select_vehicle)
	if vehicle == null or vehicle.movement == null:
		_cancel_mining_area_selection()
		return
	
	var existing = GridManager.get_building_at(start_cell)
	if start_cell == end_cell and existing is FactoryInstance and existing.factory_type == "mine":
		var previous_mine: FactoryInstance = vehicle.movement.assigned_mine
		vehicle.movement.assign_mine(existing)
		if vehicle.movement.assigned_mine != existing and previous_mine != null \
				and Global.factorys.has(previous_mine):
			vehicle.movement.assign_mine(previous_mine)
		_cancel_mining_area_selection()
		return
	
	var rect := _get_mine_rect(start_cell, end_cell)
	if not GridManager.can_place_building(rect.position, rect.size):
		Global.show_popup("Cannot place mine: area is obstructed")
		return
	var resources: Dictionary = Global.scan_area_for_ores(rect)
	if resources.is_empty():
		Global.show_popup("Cannot place mine: no ores, sand or gravel in selected area")
		return
	
	var mine = Global.create_mine_factory(rect.position, rect.size, resources)
	if mine == null:
		return
	if not vehicle.movement.assign_mine(mine, true):
		Global.show_popup("Mine removed: excavator can't reach that area")
	_cancel_mining_area_selection()

func set_overlay_mode(mode: OverlayMode) -> void:
	current_overlay = mode
	if _overlay_material:
		_overlay_material.set_shader_parameter("overlay_mode", int(mode))
	if TopoLayer:
		TopoLayer.visible = (mode == OverlayMode.TOPO or mode == OverlayMode.MOISTURE)
	if OreLayer:
		OreLayer.visible = (mode == OverlayMode.RESOURCE)
