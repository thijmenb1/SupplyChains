extends Node2D
@export var TerrainLayer: TileMapLayer
@export var TopoLayer: Node2D
@export var gd: Node2D
@export var ConstructionLayer: TileMapLayer
@export var OreLayer: TileMapLayer
@export var RoadLayer: TileMapLayer
@export var road_network: Node2D
@export var PreviewLayer: TileMapLayer

@export var world_gen: WorldGenerator
@export var build_tools: BuildToolController


var tide_level: float = 0.0
var _tide_time: float = 0.0
var _last_month: int = -1
var _last_tide_high: bool = false

var chunk_size: int = 16
var world_size : int = 300

const SEA_LEVEL: float = -0.10
const CONTOUR_STEP: float = 0.05
const METERS_PER_CONTOUR: float = 2.0
enum OverlayMode { NONE = 0, TOPO = 1, GROUND_TYPE = 2, RESOURCE = 3 }
var _overlay_material: ShaderMaterial
var current_overlay: OverlayMode = OverlayMode.NONE
var _terrain_provider: TileTerrainProvider

var selected_terrainSet: int = 0

var selectedCell

var drag_start_cell: Vector2i = Vector2i.ZERO
var is_dragging_mine: bool = false
const MINE_MAX_SIDE: int = 20


func _ready():
	var total_grid_span = world_size * chunk_size
	GridManager.setup_astar_grid(total_grid_span, total_grid_span)
	
	# Randomize seeds
	Global.world_seed = Global.pending_load.get("world_seed", randi() & 0x7fffffff)	
	set_overlay_mode(current_overlay)
	
	selected_terrainSet = 0
	Global.build_stage = Global.BuildStage.PLACE_RUNWAY
	Global.resource_box_placed = false
	Global.starter_vehicles_spawned = false
	Global.baseBuild = false
	Global.first_trade_done = false
	
	Global.road_network = road_network
	
	Save.apply_pending_load()
	
	VehicleManager.vehicle_layer = $VehicleLayer
	Global.road_layer = $RoadLayer
	Global.ore_layer = $OreLayer
	Global.terrain_layer = $TerrainLayer
	Global.construction_layer = $ConstructionLayer
	
	Global.ground_deformation = gd
	
	add_child(VehicleDebugOverlay.new())
	add_child(preload("res://scripts/Vehicles/adapters/sim_test_controller.gd").new())
	_overlay_material = ShaderMaterial.new()
	_overlay_material.shader = preload("res://shaders/overlay.gdshader")
	_overlay_material.set_shader_parameter("sea_level", SEA_LEVEL)
	_overlay_material.set_shader_parameter("contour_step", CONTOUR_STEP)
	_overlay_material.set_shader_parameter("overlay_mode", int(current_overlay))

	world_gen.initialize(Global.world_seed, _overlay_material)

	var tp = TileTerrainProvider.new()
	tp.terrain_layer = TerrainLayer
	tp.road_layer = RoadLayer
	tp.road_network = road_network
	tp.noise_alt = world_gen.noise_alt
	tp.noise_moist = world_gen.noise_moist
	tp.altitude_func = Callable(world_gen, "get_altitude")
	tp.height_scale_m = METERS_PER_CONTOUR / CONTOUR_STEP
	tp.sea_level = SEA_LEVEL
	tp.add_mud_zone(Rect2i(40, 30, 6, 4))
	tp.add_grade_zone(Rect2i(60, 30, 8, 4), Vector2(0.08, 0.0))
	tp.measure_grade(Rect2i(-500, -500, 1000, 1000))
	VehicleSimulator.set_terrain(tp)
	_terrain_provider = tp
	_overlay_material.set_shader_parameter("mud_wetness", tp.mud_wetness)


func _process(_delta):
	selectedCell = RoadLayer.local_to_map(RoadLayer.get_global_mouse_position())
	if world_gen:
		world_gen.update_chunks_around_camera()
	
	_update_water_systems(_delta)
	
	if Input.is_action_just_pressed("esc"):
		if Global.clickMode != "highlight":
			Global.clickMode = "highlight"
			Global.mining_select_vehicle = ""
			is_dragging_mine = false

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
	build_tools.handle_input(event)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5:
		var next_mode: int = (int(current_overlay) + 1) % 4
		set_overlay_mode(next_mode as OverlayMode)
		get_viewport().set_input_as_handled()
		return

func _update_water_systems(delta: float) -> void:
	_tide_time += delta
	tide_level = sin(_tide_time * 0.25) * 0.015
	var high_tide: bool = tide_level > 0.008
	if high_tide != _last_tide_high:
		_last_tide_high = high_tide
		for coords in world_gen.coastal_cells:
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
		for coords in world_gen.river_bank_cells:
			if TerrainLayer.get_cell_source_id(coords) == -1:
				continue
			if world_gen.river_cells.has(coords) or world_gen.coastal_cells.has(coords):
				continue
			if melt_season:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)
				GridManager.astar.set_point_solid(coords, true)
			else:
				TerrainLayer.set_cell(coords, Tiles.TERAIN_SOURCE, Tiles.GRASS_ATLAS)
				GridManager.astar.set_point_solid(coords, false)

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
		TopoLayer.visible = (mode == OverlayMode.TOPO or mode == OverlayMode.GROUND_TYPE)
	if OreLayer:
		OreLayer.visible = (mode == OverlayMode.RESOURCE)
