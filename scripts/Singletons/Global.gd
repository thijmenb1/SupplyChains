extends Node

# Consts
const TILE_SIZE = 32

signal popup_requested(message: String, duration: float)
const POPUP_DEFAULT_DURATION: float = 3.0

# General vars
var mouseIsOVerUI : bool = false
var vehicle_ui_selected: String
var vehicle_ui_open: bool = false
var factory_ui_selected: String
var factory_ui_open: bool = false

const EXCAVATOR_TYPES: Array[String] = ["Volvo_EC300DL"]
var mining_select_vehicle: String = ""

var road_network: RoadNetwork

# Finace vars
var money: float = 200
var debt: float
const maxDebt: int = 100

var trade_orders: Array[Dictionary]

var save_games: Array[Dictionary]
var loaded_save_index: int

var world_seed: int = 0
var pending_load: Dictionary = {}
var ground_deformation: GroundDeformation
var global_water_table_offset: float = 0.0
var rain_intesity: float = 0.0

enum BuildStage {
	PLACE_RESOURCE_BOX,
	PLACE_RUNWAY,
	PLACE_TERMINAL,
	PLACE_TAXIWAY,
	PLACE_BASE_TILES,
	READY
}

const BUILD_ORDER: Array = [
	BuildStage.PLACE_RUNWAY,
	BuildStage.PLACE_RESOURCE_BOX,
	BuildStage.PLACE_TERMINAL,
	BuildStage.PLACE_TAXIWAY,
	BuildStage.PLACE_BASE_TILES,
]
const BASE_TILES_REQUIRED: int = 4

var build_stage: BuildStage = BuildStage.PLACE_RUNWAY
var resource_box_placed: bool = false
var first_trade_done: bool = false
var starter_vehicles_spawned: bool = false

const RESOURCE_BOX_STOCK: Dictionary = {"ironBeam": 10}
const STARTER_TERMINAL_STOCK: Dictionary = {"ironBeam": 4}
const STARTER_TRACTOR: String = "ford_7810"
const STARTER_TRAILER: String = "flatbedTrailer"

func spawn_starter_vehicles() -> void:
	if starter_vehicles_spawned:
		return
	starter_vehicles_spawned = true
	
	var tractor := VehicleManager.spawn_vehicle(STARTER_TRACTOR)
	var trailer := VehicleManager.spawn_vehicle(STARTER_TRAILER)
	
	if tractor != null and trailer != null  and tractor.attachments != null:
		trailer.couple_to(tractor, tractor.rearAttatchmentPoint)


func advance_build_stage() -> void:
	match build_stage:
		BuildStage.PLACE_RUNWAY:
			if resource_box_placed:
				build_stage = BuildStage.PLACE_TERMINAL
			else:
				build_stage = BuildStage.PLACE_RESOURCE_BOX
		BuildStage.PLACE_RESOURCE_BOX:
			build_stage = BuildStage.PLACE_TERMINAL
		BuildStage.PLACE_TERMINAL:
			build_stage = BuildStage.PLACE_TAXIWAY
		BuildStage.PLACE_TAXIWAY:
			build_stage = BuildStage.PLACE_BASE_TILES
		BuildStage.PLACE_BASE_TILES:
			build_stage = BuildStage.READY

func get_tutorial_step() -> int:
	return BUILD_ORDER.find(build_stage) + 1

func check_resource_box_depleted() -> bool:
	var box := get_resource_box()
	if box == null:
		return false
	
	var total: int = 0
	for amount in box.outputResources.values():
		total += amount
	if total > 0:
		return false
	
	if road_layer:
		for cell in GridManager.get_building_stamp(box.factory_type):
			road_layer.erase_cell(box.grid_pos + cell["offset"])
	
	remove_factory(box)
	return true

func get_cargo_terminal_grid_pos() -> Vector2i:
	var terminal := get_warehouse()
	if terminal != null:
		return terminal.grid_pos
	for site in ConstructionManager.sites:
		if site.result.get("factory_type", "") == "cargoTerminal":
			return site.anchor
	return Vector2i(-9999, -9999)

func get_terminal_place_axis() -> Vector2i:
	var terminal_pos := get_cargo_terminal_grid_pos()
	if terminal_pos == Vector2i(-9999, -9999):
		return Vector2i(0,0)
	return terminal_pos

func has_taxiway_connection() -> bool:
	var terminal_cells: Array[Vector2i] = []
	var terminal := get_warehouse()
	if terminal != null:
		terminal_cells = GridManager.get_footprint_cells(terminal.anchor, terminal.size)
	else:
		for site in ConstructionManager.sites:
			if site.result.get("factory_type", "") == "cargoTerminal":
				terminal_cells = site.cells
	if terminal_cells.is_empty() or airstrips.is_empty():
		return false
	
	var runway_cells: Dictionary = {}
	for strip in airstrips:
		for cell in strip["cells"]:
			runway_cells[cell] = true
	
	return GridManager.paved_connected(terminal_cells, runway_cells)

# Tile tracking vars
var selcted_tile : Vector2i = Vector2i(1, 2)
var selected_factory_type: String = "gaspower"
var baseBuild: bool = false
var factorys: Array[FactoryInstance] = []
var airstrips: Array[Dictionary] = []
var occupied_airstrips: Array = []
var taxiways: Array[Dictionary] = []
var clickMode: String
var selected_terrain: int

# Time vars
const SECONDS_PER_MINUTE = 60
const MINUTES_PER_HOUR = 60
const HOURS_PER_DAY = 24
const MINUTES_PER_DAY = HOURS_PER_DAY * MINUTES_PER_HOUR
const START_HOURS: int = 8

const SPEED_TIERS: Array[float] = [0.0, 1.0, 4.0, 12.0]

var speed_index: int = 1
var speed_tier: float = SPEED_TIERS[speed_index]

var elapsed_game_seconds: float = START_HOURS * MINUTES_PER_HOUR * SECONDS_PER_MINUTE

var minute: int 
var hour: int
var day: int
var month: String
var current_month: int = 1
var year: int

func set_speed_index(new_index: int) -> void:
	speed_index = clampi(new_index, 0, SPEED_TIERS.size() -1)
	speed_tier = SPEED_TIERS[speed_index]

func speed_up() -> void:
	set_speed_index(speed_index + 1)

func slow_down() -> void:
	set_speed_index(speed_index -1)

var previous_speed: int = 1
func toggle_pause() -> void:
	if speed_index != 0:
		previous_speed = speed_index
		set_speed_index(0)
	else:
		set_speed_index(previous_speed)

const BUILDING_DEFS: Dictionary = {
	"blast":		{"display": "Blast furnace ",	"size": Vector2i(4,2),	"tile": Tiles.BLAST_FURANCE,	"paths": "res://scripts/Factories/paths/blast_path.tscn",			"dock_reverse": true},
	"refinary":		{"display": "Refinery ",		"size": Vector2i(4,2),	"tile": Tiles.REFINARY,			"paths": "res://scripts/Factories/paths/refinary_path.tscn",		"dock_reverse": false},
	"coalpower":	{"display": "Coal plant ",		"size": Vector2i(2,2),	"tile": Tiles.COAL_POWER,		"paths": "res://scripts/Factories/paths/coalpower_path.tscn",		"dock_reverse": true},
	"solarpanels":	{"display": "Solar panels ",	"size": Vector2i(2,2),	"tile": Tiles.SOLAR_FARM,		"paths": null,														"dock_reverse": true},
	"steelmill":	{"display": "Steel mill ",		"size": Vector2i(2,2),	"tile": Tiles.STEEL_MILL,		"paths": "res://scripts/Factories/paths/steelmill_path.tscn",		"dock_reverse": true},
	"wiremill":		{"display": "Wire mill ",		"size": Vector2i(2,2),	"tile": Tiles.WIRE_MILL,		"paths": "res://scripts/Factories/paths/wiremill_path.tscn",		"dock_reverse": true},
	"gaspower":		{"display": "Generators ",		"size": Vector2i(2,2),	"tile": Tiles.DIESEL_GENERATOR,	"paths": "res://scripts/Factories/paths/gaspower_path.tscn",		"dock_reverse": true},
	"cementMixing":	{"display": "Cement mixer ",	"size": Vector2i(2,2),	"tile": Tiles.CONCRETE_PLANT,	"paths": "res://scripts/Factories/paths/concreteplant_path.tscn",	"dock_reverse": true},
	"cargoTerminal":{"display": "Cargo terminal ",	"size": Vector2i(4,3),	"tile": Tiles.CARGO_TERMINAL,	"paths": "res://scripts/Factories/paths/terminal.tscn",				"dock_reverse": true},
	"resourceBox":	{"display": "Resource box ",	"size": Vector2i(1,1),	"tile": Tiles.START_BOX,		"paths": null,														"dock_reverse": false},
	"pumpjack":		{"display": "Pumpjack ",		"size": Vector2i(1,2),	"tile": Tiles.PUMPJACK,			"paths": "res://scripts/Factories/paths/pumpjack.tscn",				"dock_reverse": true},
	"mine":			{"display": "Mine ",			"size": Vector2i(1,1),	"tile": null,					"paths": null,														"dock_reverse": false},
}

var free_buildings_left: Dictionary = {
	"base": 4,
	"resourceBox": 1,
}

func _bake_factory_paths(factory_type: String, grid_pos: Vector2i) -> Dictionary:
	if not BUILDING_DEFS.has(factory_type):
		return {}
	if BUILDING_DEFS[factory_type].get("paths", null) == null:
		return {}
	var template: PackedScene = load(BUILDING_DEFS[factory_type]["paths"])
	var root: Node2D = template.instantiate()
	var world_offset: Vector2 = Vector2(grid_pos) * TILE_SIZE
	var reverse_in: bool = BUILDING_DEFS[factory_type].get("dock_reverse", true)
	
	var result: Dictionary= {}
	for child in root.get_children():
		if child is Path2D:
			var pts: Array[Vector2] = []
			for local_pt in child.curve.tessellate():
				pts.append(local_pt + world_offset)
			var key: String = child.name.to_lower().trim_prefix(root.name.to_lower() + "_")
			result[key] = {
				"points": pts,
				"start_tangent": (pts[1] - pts[0]).normalized(),
				"reverse_in": reverse_in
			}
	root.queue_free()
	return result


func create_factory(factory_type: String, grid_pos: Vector2i, size_override: Vector2i = Vector2i.ZERO) -> FactoryInstance:
	var same_type_count := 0
	for existing in factorys:
		if existing.factory_type == factory_type:
			same_type_count += 1
	
	if not BUILDING_DEFS.has(factory_type):
		push_error("Unknown factory type: " + factory_type)
		return null
	
	var def: Dictionary = BUILDING_DEFS[factory_type]
	var size: Vector2i = size_override if size_override != Vector2i.ZERO else def["size"]
	
	var factory_name := factory_type + "*" + str(same_type_count)
	var new_factory := FactoryInstance.new(factory_name, grid_pos, size)
	new_factory.paths = _bake_factory_paths(factory_type, grid_pos)
	
	GridManager.register_building(new_factory, grid_pos, size)
	if factory_type != "mine":
		GridManager.set_footprint_astar_solid(grid_pos, size, true)
	factorys.append(new_factory)
	RouteManager.update_path_reachability()
	RouteManager.mark_dirty()
	return new_factory

func get_factory_at(grid_pos: Vector2i) -> FactoryInstance:
	for factory_data in factorys:
		if factory_data["grid_pos"] == grid_pos:
			return factory_data
	return null

func get_construction_site_at(grid_pos: Vector2i) -> ConstructionSite:
	for site in ConstructionManager.sites:
		if grid_pos in site.cells:
			return site
	return null

func get_building_or_site_at(grid_pos: Vector2i):
	var factory := get_factory_at(grid_pos)
	if factory != null:
		return factory
	return get_construction_site_at(grid_pos)

func get_resource_box() -> FactoryInstance:
	for factory in factorys:
		if factory.factory_type == "resourceBox":
			return factory
	return null

func get_warehouse() -> FactoryInstance:
	for factory in factorys:
		if factory.factory_type == "cargoTerminal":
			return factory
	return null

func get_resource_source() -> FactoryInstance:
	var warehouse := get_warehouse()
	if warehouse != null:
		return warehouse
	return get_resource_box()

const BUILDING_SHORT_NAMES: Dictionary = {
	"mine": "Mine",
	"blast": "Blast",
	"refinary": "Refinery",
	"coalpower": "Coal",
	"solarpanels": "Solar",
	"steelmill": "Steel",
	"wiremill": "Wire",
	"gaspower": "Power",
	"cementMixing": "Cement",
	"cargoTerminal": "Terminal",
	"resourceBox": "Box",
	"pumpjack": "Pump",
	"chip": "Chip",
}

func get_building_display_name(building, short: bool = false) -> String:
	if building is ConstructionSite:
		return "Site" if short else "Construction site"
	if building is FactoryInstance:
		var base: String
		if short:
			base = BUILDING_SHORT_NAMES.get(building.factory_type, building.factory_type.capitalize())
		else:
			var def: Dictionary = BUILDING_DEFS.get(building.factory_type, {})
			base = String(def.get("display", building.factory_type.capitalize())).strip_edges()
		# only add a number when there is more than one of this type
		var same_type: Array = []
		for f in factorys:
			if f.factory_type == building.factory_type:
				same_type.append(f)
		var idx: int = same_type.find(building)
		if same_type.size() > 1 and idx != -1:
			return base + " " + str(idx + 1)
		return base
	return "?"

func remove_factory(factory: FactoryInstance) -> void:
	if factory.factory_type == "mine" and construction_layer:
		for cell in GridManager.get_footprint_cells(factory.grid_pos, factory.size):
			construction_layer.erase_cell(cell)
	GridManager.remove_building(factory.grid_pos, factory.size)
	GridManager.set_footprint_astar_solid(factory.grid_pos, factory.size, false)
	GridManager.set_footprint_astar_weight(factory.grid_pos, factory.size, 5.0)
	if factory.factory_type != "resourceBox":
		RouteManager.drop_routes_touching(factory)
	RouteManager.mark_dirty()
	RouteManager.update_path_reachability()
	factorys.erase(factory)
	if factory.factory_type != "resourceBox":
		ConstructionManager.retarget_construction_routes()


const FACTORY_ACCEPTED_RESOURCES: Dictionary = {
	"refinary": ["crudeOil"],
	"blast": ["ironOre", "copperOre", "goldOre", "coal"],
	"steelmill": ["ironBeam"],
	"wiremill": ["copperIngots", "goldBars"],
	"coalpower": ["coal"],
	"cementMixing": ["gravel", "sand", "water"],
	"gaspower": ["fuel"],
	"mine": [],
	"pumpjack": [],
	"cargoTerminal": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand", "concrete", "asphalt", "ironBeam", "copperIngots", "goldBars", "steelBeam", "copperWire", "goldWire", "crudeOil", "fuel"]
}

const FACTFACTORY_OUTPUT_RESOURCES: Dictionary = {
	"refinary": ["fuel", "asphalt"],
	"blast": ["ironBeam", "copperIngots", "goldBars"],
	"steelmill": ["steelBeam"],
	"wiremill": ["copperWire", "goldWire"],
	"coalpower": [],
	"cementMixing": ["concrete"],
	"gaspower": [],
	"mine": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand"],
	"pumpjack": ["crudeOil"],
	"cargoTerminal": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand", "concrete", "asphalt", "ironBeam", "copperIngots", "goldBars", "steelBeam", "copperWire", "goldWire", "crudeOil", "fuel"]
}

const SUITBEL_DILIVERY_FACTORYS: Dictionary = {
	"refinary": ["gaspower", "cargoTerminal"],
	"blast": ["steelmill", "wiremill", "cargoTerminal"],
	"steelmill": ["cargoTerminal"],
	"wiremill": ["chip", "cargoTerminal"],
	"coalpower": null,
	"cementMixing": ["cargoTerminal"],
	"chip": ["cargoTerminal"],
	"gaspower": null,
	"mine": ["blast", "cargoTerminal", "cementMixing"],
	"pumpjack": ["refinary"]
}

func factory_accepts_resouce(factory_type: String, resource: String) -> bool:
	if factory_type == "cargoTerminal":
		return true
	return resource in FACTORY_ACCEPTED_RESOURCES.get(factory_type, [])

func get_accepted_resources(factory_type: String) -> Array:
	return FACTORY_ACCEPTED_RESOURCES.get(factory_type, [])

func get_output_resources(factory_type: String) -> Array:
	return FACTFACTORY_OUTPUT_RESOURCES.get(factory_type, [])
	
func _process(delta):
	var sim_delta: float = delta * speed_tier
	for factory in factorys:
		factory.update(sim_delta)
	if get_resource_box() != null:
		check_resource_box_depleted()

func pay_cost(cost: float) -> bool:
	if money < cost:
		return false
	
	money -= cost
	
	return true
	
func addDebt(cost: float) -> bool:
	if debt + cost > maxDebt:
		return false
	
	debt += cost
	
	return true


enum  HitchType {NONE, PIN, BALL, FIFTH_WHEEL, THREE_POINT}

# cargo weight is set to 1 until i can fix the overweigth cargo
func getCargoProperties(cargo: String) -> Dictionary:
	match  cargo:
		"ironOre": 
			return {
				"type": "Bulk",
				"Weight": 1	#kg/m³
			}
		"copperOre":
			return {
				"type": "Bulk",
				"Weight": 1	#kg/m³
			}
		"goldOre":
			return {
				"type": "Bulk",
				"Weight": 1	#kg/m³
			}
		"coal":
			return {
				"type": "Bulk",
				"Weight": 1	#kg/m³
			}
		"gravel":
			return {
				"type": "Bulk",
				"Weight": 1	#kg/m³
			}
		"sand":
			return {
				"type": "Bulk",
				"Weight": 1
			}
		"topsoil":
			return {
				"type": "Bulk",
				"Weight": 1
			}
		"concrete":
			return {
				"type": "Cement",
				"Weight": 1
			}
		"asphalt":
			return {
				"type": "Bulk",
				"Weight": 1
			}
		"ironBeam":
			return {
				"type": "Flatbed",
				"Weigth": 1
			}
		"copperIngots":
			return {
				"type": "Flatbed",
				"Weigth": 1
			}
		"goldBars":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"steelBeam":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"copperWire":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"goldWire":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"PCBPallet":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"crudeOil":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		"fuel":
			return {
				"type": "Flatbed",
				"Weight": 1
			}
		_:
			return {}

const abilityAtlasRegions: Dictionary = {
	"hitch": Rect2(Vector2(0, 0), Vector2(16, 16)),
	"offroad": Rect2(Vector2(16, 0), Vector2(16, 16)),
	"flatbed": Rect2(Vector2(32, 0), Vector2(16, 16)),
	"bulk": Rect2(Vector2(48, 0), Vector2(16, 16)),
	"paving": Rect2(Vector2(64, 0), Vector2(16, 16)),
	"dozerblade": Rect2(Vector2(80, 0), Vector2(16, 16)),
	"cement": Rect2(Vector2(96, 0), Vector2(16, 16)),
	"digging": Rect2(Vector2(112, 0), Vector2(16, 16)),
}

var road_layer: TileMapLayer
var construction_layer: TileMapLayer

func _unhandled_input(event):
	if event.is_action_pressed("toggle_fullscreen"):
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

var ore_layer: TileMapLayer
var terrain_layer: TileMapLayer

const ORE_RESOURCE_BY_ATLAS: Dictionary = {
	Tiles.COAL_ORE_ATLAS: "coal",
	Tiles.IRON_ORE_ATLAS: "ironOre",
	Tiles.COPPER_ORE_ATLAS: "copperOre",
	Tiles.GOLD_ORE_ATLAS: "goldOre"
}

const TERRAIN_RESOURCE_BY_ATLAS: Dictionary = {
	Tiles.MOUNTAIN_ATLAS: "gravel",
	Tiles.SAND_ATLAS: "sand",
	Tiles.COLD_SAND_ATLAS: "sand",
}

func scan_area_for_ores(rect: Rect2i) -> Dictionary:
	var found: Dictionary = {}
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			var cell := Vector2i(x,y)
			var resource: String = ""
			if ore_layer:
				resource = ORE_RESOURCE_BY_ATLAS.get(ore_layer.get_cell_atlas_coords(cell), "")
			if resource == "" and terrain_layer:
				resource = TERRAIN_RESOURCE_BY_ATLAS.get(terrain_layer.get_cell_atlas_coords(cell), "")
			if resource != "":
				found[resource] = found.get(resource, 0) + 1
	return found

func create_mine_factory(grid_pos: Vector2i, size: Vector2i, resources: Dictionary) -> FactoryInstance:
	var mine := create_factory("mine", grid_pos, size)
	if mine == null:
		return null
	mine.mine_resources = resources.duplicate()
	for res in resources:
		mine.outputResources[res] = 0
	if construction_layer:
		construction_layer.set_cells_terrain_connect(GridManager.get_footprint_cells(grid_pos, size), Tiles.ROAD_TERRAIN_SET, Tiles.CONSTRUCTION_MARKER)
	return mine

func is_excavator(vehicle_type: String) -> bool:
	return vehicle_type in EXCAVATOR_TYPES

func is_mine_in_use(mine: FactoryInstance, except_vehicle = null) -> bool:
	for type in VehicleManager.garage:
		for v in VehicleManager.garage[type]:
			if v == except_vehicle or not is_instance_valid(v): 
				continue
			var m = v.get("movement")
			if m != null and m.assigned_mine == mine:
				return true
	return false

func show_popup(message: String, duration: float = POPUP_DEFAULT_DURATION) -> void:
	popup_requested.emit(message, duration)
