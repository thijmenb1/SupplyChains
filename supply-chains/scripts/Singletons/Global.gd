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

var routes: Array[Dictionary]
var route_color: Array[Color] = [Color(0.0, 0.404, 0.624, 1.0), Color(1.0, 0.0, 0.0, 1.0)]
var _routes_dirty: bool = false
var routes_revision: int = 0

func mark_routes_dirty() -> void:
	_routes_dirty = true

# Finace vars
var money: float = 200
var debt: float
const maxDebt: int = 100

var trade_orders: Array[Dictionary]

var save_games: Array[Dictionary]
var loaded_save_index: int

var world_seed: int = 0
var pending_load: Dictionary = {}

var garage := {
	"valtra_s416": [],
	"ford_7810": [],
	"liebherr_ta230_lintronic": [],
	"flatbedTruck": [],
	"cementMixerTruck": [],
	"Vögele_Super_1603-3i": [],
	"Komatsu_D65PXI": [],
	"Volvo_EC300DL": [],
	"flatbedTrailer": [],
	"bulkTrailer": []
}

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
	
	var tractor := spawn_vehicle(STARTER_TRACTOR)
	var trailer := spawn_vehicle(STARTER_TRAILER)
	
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
		for cell in get_building_stamp(box.factory_type):
			road_layer.erase_cell(box.grid_pos + cell["offset"])
	
	remove_factory(box)
	return true

func get_cargo_terminal_grid_pos() -> Vector2i:
	var terminal := get_warehouse()
	if terminal != null:
		return terminal.grid_pos
	for site in construction_sites:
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
		terminal_cells = GridManager.get_footprint_cells(terminal.grid_pos, terminal.size)
	else:
		for site in construction_sites:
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
var baseTiles : Array[Vector2i] = []
var baseBuild: bool = false
var factorys: Array[FactoryInstance] = []
var construction_sites: Array[ConstructionSite] = []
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

const BUILDING_CONSTRUCTION_COST: Dictionary = {
	"blast":		{"resources": {"ironBeam": 4, "gravel": 5},	"build_time": 20.0},
	"refinary":		{"resources": {"ironBeam": 6, "gravel": 5},	"build_time": 25.0},
	"coalpower":	{"resources": {"ironBeam": 8, "gravel": 5},	"build_time": 15.0},
	"solarpanels":	{"resources": {"ironBeam": 10},				"build_time": 12.0},
	"steelmill":	{"resources": {"ironBeam": 8, "gravel": 5},	"build_time": 18.0},
	"wiremill":		{"resources": {"ironBeam": 8},				"build_time": 15.0},
	"gaspower":		{"resources": {"ironBeam": 8},				"build_time": 12.0},
	"cementMixing":	{"resources": {"ironBeam": 5, "gravel": 5},	"build_time": 15.0},
	"cargoTerminal":{"resources": {"ironBeam": 10,},			"build_time": 30.0},
	"resourceBox":	{"resources": {},							"build_time": 0.0},
	"pumpjack":		{"resources": {"ironBeam": 8},				"build_time": 15.0}
}

const ROAD_CONSTRUCTION_COST: Dictionary = {
	Tiles.SINGEL_ROAD_GRAVEL: {"resources": {"gravel": 1}, "building_time": 3.0},
	Tiles.SINGEL_ROAD_CEMENT: {"resources": {"cement": 1}, "building_time": 4.0},
	Tiles.SINGEL_ROAD_ASPHALT: {"resources": {"asphalt": 1}, "building_time": 5.0}
}

const AIRSTRIP_COST: Dictionary = {
	"airstrip": {"resources": {}, "building_time": 5.0},
	"taxiway": {"resources": {}, "building_time": 5.0}
}

var free_buildings_left: Dictionary = {
	"base": 4,
	"resourceBox": 1,
}

func get_road_construction_cost(terrain: int) -> Dictionary:
	return ROAD_CONSTRUCTION_COST.get(terrain, {"resources": {}, "build_time": 2.0})

func get_area_construction_cost(per_tile_resources: Dictionary, build_time: float, tile_count: int) -> Dictionary:
	var resources: Dictionary = {}
	for res in per_tile_resources:
		resources[res] = per_tile_resources[res] * tile_count
	return {"resources": resources, "build_time": build_time}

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
	update_path_reachability()
	mark_routes_dirty()
	return new_factory

func get_factory_at(grid_pos: Vector2i) -> FactoryInstance:
	for factory_data in factorys:
		if factory_data["grid_pos"] == grid_pos:
			return factory_data
	return null

func get_construction_site_at(grid_pos: Vector2i) -> ConstructionSite:
	for site in construction_sites:
		if grid_pos in site.cells:
			return site
	return null

func get_building_or_site_at(grid_pos: Vector2i):
	var factory := get_factory_at(grid_pos)
	if factory != null:
		return factory
	return get_construction_site_at(grid_pos)

func start_construction(kind: String, cells: Array[Vector2i], cost_def: Dictionary, result: Dictionary) -> ConstructionSite:
	if not GridManager.can_place_on_cells(cells):
		show_popup("Cannot build here, a cell is already occupied")
		return null
	
	var site := ConstructionSite.new(kind, cells, cost_def, result)
	
	if kind == "factory":
		site.paths = _bake_factory_paths(result["factory_type"], site.anchor)
	
	GridManager.register_on_cells(site, cells)
	GridManager.set_cells_astar_weight(cells, 1.0)
	
	if construction_layer:
		_paint_ghost(site)
	
	construction_sites.append(site)
	update_path_reachability()
	mark_routes_dirty()
	_auto_route_construction_site(site)
	return site

func restore_construction_site(site: ConstructionSite) -> void:
	if site.kind == "factory":
		site.paths = _bake_factory_paths(site.result["factory_type"], site.anchor)
	GridManager.register_on_cells(site, site.cells)
	GridManager.set_cells_astar_weight(site.cells, 1.0)
	if construction_layer:
		_paint_ghost(site)
	construction_sites.append(site)

func _paint_ghost(site: ConstructionSite) -> void:
	if site.kind == "factory":
		for cell in get_building_stamp(site.result["factory_type"]):
			construction_layer.set_cell(site.anchor + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
	else:
		for cell in site.cells:
			construction_layer.set_cells_terrain_connect([cell], Tiles.ROAD_TERRAIN_SET, Tiles.CONSTRUCTION_MARKER)

func _clear_ghost(site: ConstructionSite) -> void:
	if site.kind == "factory":
		for cell in get_building_stamp(site.result["factory_type"]):
			construction_layer.erase_cell(site.anchor + cell["offset"])
	else:
		for cell in site.cells:
			construction_layer.erase_cell(cell)

func cancel_construction(site: ConstructionSite) -> void:
	construction_sites.erase(site)
	if construction_layer:
		_clear_ghost(site)
	GridManager.remove_from_cells(site.cells)
	GridManager.set_cells_astar_weight(site.cells, 5.0)
	_drop_routes_touching(site)
	update_path_reachability()
	mark_routes_dirty()

func _drop_routes_touching(building) -> void:
	for i in routes.size():
		var route: Dictionary = routes[i]
		if route.is_empty():
			continue
		if route.has("construction_type"):
			continue
		if route.get("source") == building or route.get("destination") == building:
			remove_route(i)
	_retarget_construction_routes()

func _finish_construction(site: ConstructionSite) -> void:
	construction_sites.erase(site)
	if construction_layer:
		_clear_ghost(site)
	GridManager.remove_from_cells(site.cells)
	_drop_routes_touching(site)
	_apply_construction_result(site)
	update_path_reachability()
	_retarget_construction_routes()

func _apply_construction_result(site: ConstructionSite) -> void:
	match site.kind:
		"factory":
			var new_factory := create_factory(site.result["factory_type"], site.anchor)
			if new_factory and new_factory.factory_type == "resourceBox":
				for resource in RESOURCE_BOX_STOCK:
					new_factory.outputResources[resource] = RESOURCE_BOX_STOCK[resource]
			if new_factory and new_factory.factory_type == "cargoTerminal" and site.result.get("starter_stock", false):
				for resource in STARTER_TERMINAL_STOCK:
					new_factory.outputResources[resource] = new_factory.outputResources.get(resource, 0) + STARTER_TERMINAL_STOCK[resource]
			if new_factory and road_layer:
				for cell in get_building_stamp(site.result["factory_type"]):
					road_layer.set_cell(site.anchor + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
		"road":
			if road_layer:
				road_layer.set_cells_terrain_connect(site.cells, site.result["terrain_set"], site.result["terrain"], false)
			GridManager.set_cells_astar_weight(site.cells, 1.0)
			if site.result.get("is_colored_road", false) and road_layer:
				GridManager.road_colors[site.anchor] = site.result["road_color"]
				GridManager.repaint_road_colors(road_layer, site.anchor)
		"airstrip":
			airstrips.append(site.result["footprint"])
			if road_layer:
				road_layer.set_cells_terrain_connect(site.cells, site.result["terrain_set"], site.result["terrain"], false)
			GridManager.set_cells_astar_weight(site.cells, 1.0)
			GridManager.set_cells_astar_solid(site.cells, true)
		"taxiway":
			taxiways.append(site.result["footprint"])
			if road_layer:
				road_layer.set_cells_terrain_connect(site.cells, site.result["terrain_set"], site.result["terrain"], false)
			GridManager.set_cells_astar_weight(site.cells, 1.0)
	mark_routes_dirty()

func get_building_stamp(building_type: String) -> Array:
	if building_type == "" or BUILDING_DEFS[building_type]["tile"] == null: return []
	var def: Dictionary = BUILDING_DEFS[building_type]
	var base_atlas: Vector2i = def["tile"]
	var size: Vector2i = def["size"]
	var stamp: Array = []
	for x in range(size.x):
		for y in range(size.y):
			stamp.append({"offset": Vector2i(x,y), "atlas": base_atlas + Vector2i(x,y)})
	return stamp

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

func _get_auto_route_source(site: ConstructionSite) -> FactoryInstance:
	var warehouse := get_warehouse()
	if warehouse != null:
		return warehouse
	if site.kind == "factory" and site.result.get("factory_type", "") == "cargoTerminal":
		return get_resource_box()
	return null

func _auto_route_construction_site(site: ConstructionSite) -> void:
	_retarget_construction_routes()

const CONSTRUCTION_ROUTE_TYPES: Array[String] = ["Bulk", "Flatbed"]

func _find_construction_route(cargo_type: String) -> int:
	for i in routes.size():
		if not routes[i].is_empty() and routes[i].get("construction_type", "") == cargo_type:
			return i
	return -1

func _pick_construction_target(cargo_type: String) -> Dictionary:
	for site in construction_sites:
		var source := _get_auto_route_source(site)
		if source == null:
			continue
		for resource in site.required_resources.keys():
			if getCargoProperties(resource).get("type", "") != cargo_type:
				continue
			var missing: int = site.required_resources[resource] - site.deliverd_resources.get(resource, 0)
			if missing > 0:
				return {"source": source, "destination": site, "resource": resource}
	return {}

func _construction_target_valid(route: Dictionary, cargo_type: String) -> bool:
	var site = route.get("destination")
	if not site is ConstructionSite or not construction_sites.has(site):
		return false
	var source = route.get("source")
	if not source is FactoryInstance or not factorys.has(source) or source != _get_auto_route_source(site):
		return false
	var resource: String = route.get("resource", "")
	if getCargoProperties(resource).get("type", "") != cargo_type:
		return false
	return site.required_resources.get(resource, 0) - site.deliverd_resources.get(resource, 0) > 0

func _restart_vehicles_heading_to_destination(route_index: int) -> void:
	for vehicle_type in garage:
		for vehicle in garage[vehicle_type]:
			if vehicle.get("movement") == null:
				continue
			var m = vehicle.movement
			if m.assigned_route_index == route_index and m.is_heading_to_destination():
				m.assign_route(route_index)

func _retarget_construction_routes() -> void:
	var changed := false
	for cargo_type in CONSTRUCTION_ROUTE_TYPES:
		var index := _find_construction_route(cargo_type)
		if index != -1 and _construction_target_valid(routes[index], cargo_type):
			continue
		var target := _pick_construction_target(cargo_type)
		if target.is_empty():
			if index != -1:
				remove_route(index)
				changed = true
			continue
		target["construction_type"] = cargo_type
		if index == -1:
			index = routes.size()
			for i in routes.size():
				if routes[i].is_empty():
					index = i
					break
			if index == routes.size():
				routes.append(target)
			else:
				routes[index] = target
			routes_revision += 1
		else:
			routes[index].merge(target, true)
			_restart_vehicles_heading_to_destination(index)
		changed = true
	if changed:
		mark_routes_dirty()

func get_resource_display_name(resource: String) -> String:
	return resource.capitalize()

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

func get_route_display_name(route_index: int) -> String:
	if route_index < 0 or route_index >= routes.size() or routes[route_index].is_empty():
		return "Route " + str(route_index + 1)
	var route: Dictionary = routes[route_index]
	if route.has("construction_type"):
		return "Construction (" + str(route["construction_type"]) + ")"
	return "%s > %s (%s)" % [
		get_building_display_name(route.get("source"), true),
		get_building_display_name(route.get("destination"), true),
		get_resource_display_name(route.get("resource", "")),
	]

func _unassign_vehicles_from_route(route_index: int) -> void:
	for vehicle_type in garage:
		for vehicle in garage[vehicle_type]:
			if vehicle.get("movement") == null:
				continue
			if vehicle.movement.assigned_route_index == route_index:
				vehicle.movement.clear_route()

func remove_route(route_index: int) -> void:
	if route_index < 0 or route_index >= routes.size():
		return
	if routes[route_index].is_empty():
		return
	_unassign_vehicles_from_route(route_index)
	routes[route_index] = {}
	routes_revision += 1

func active_route_count() -> int:
	var count := 0
	for route in routes:
		if not route.is_empty():
			count += 1
	return count

func remove_factory(factory: FactoryInstance) -> void:
	if factory.factory_type == "mine" and construction_layer:
		for cell in GridManager.get_footprint_cells(factory.grid_pos, factory.size):
			construction_layer.erase_cell(cell)
	GridManager.remove_building(factory.grid_pos, factory.size)
	GridManager.set_footprint_astar_solid(factory.grid_pos, factory.size, false)
	GridManager.set_footprint_astar_weight(factory.grid_pos, factory.size, 5.0)
	if factory.factory_type != "resourceBox":
		_drop_routes_touching(factory)
	mark_routes_dirty()
	update_path_reachability()
	factorys.erase(factory)
	if factory.factory_type != "resourceBox":
		_retarget_construction_routes()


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
	for site in construction_sites.duplicate():
		if site.is_fully_supplied():
			_drop_routes_touching(site)
		if site.update(sim_delta):
			_finish_construction(site)
	if _routes_dirty:
		generate_route()
		_routes_dirty = false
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

func getVehicleProperties(vehicle_type: String) -> VehicleData:
	var resource = load("res://scripts/Vehicles/VehicleTypes/%s.tres" % vehicle_type)
	if resource == null:
		push_error("Failed to load vehicle type: " + vehicle_type)
		return null
	return resource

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
	
const VEHICLE_SCENE := preload("res://scenes/Vehicles/vehicle.tscn")
const TRAILER_SCENE := preload("res://scenes/Vehicles/trailer.tscn")

var vehicle_layer: Node2D
var road_layer: TileMapLayer
var construction_layer: TileMapLayer
var occupied_base_tiles: Dictionary

func get_free_base_tile() -> Vector2i:
	for tile in baseTiles:
		if not occupied_base_tiles.has(tile):
			return tile
	return Vector2i(-1,-1)

func has_free_base_tile()-> bool:
	return get_free_base_tile() != Vector2i(-1,-1)

func spawn_vehicle(vehicle_type: String) -> Node:
	if vehicle_layer == null:
		push_error("Global.vehicle_layer not set, cant spawn vehicle")
		return null
	
	var spawn_tile: Vector2i = get_free_base_tile()
	if spawn_tile == Vector2i(-1, -1):
		push_error("No free base tile can't spawn vehicle")
		return null
	
	var props: VehicleData = getVehicleProperties(vehicle_type)
	var is_trailer: bool = props.general.is_trailer
	var scene: PackedScene = TRAILER_SCENE if is_trailer else VEHICLE_SCENE
	
	var instance := scene.instantiate()
	instance.vehicleType = vehicle_type
	instance.vehicleNumber = garage[vehicle_type].size() + 1
	instance.global_position = spawn_tile * TILE_SIZE + Vector2i(TILE_SIZE / 2, TILE_SIZE / 2)
	
	occupied_base_tiles[spawn_tile] = true
	vehicle_layer.add_child(instance)
	
	if instance.get("movement") != null:
		instance.movement.home_tile = spawn_tile
		instance.movement.has_home_tile = true
	
	if instance is Trailer:
		instance.set_base(instance.global_position)
	
	garage[vehicle_type].append(instance)
	return instance

func restore_vehicle(vehicle_type: String, vehicle_number: int, pos: Vector2, rot: float) -> Node:
	if vehicle_layer == null:
		return null
	var props: VehicleData = getVehicleProperties(vehicle_type)
	if props == null:
		return null
	var scene: PackedScene = TRAILER_SCENE if props.general.is_trailer else VEHICLE_SCENE
	var instance := scene.instantiate()
	instance.vehicleType = vehicle_type
	instance.vehicleNumber = vehicle_number
	vehicle_layer.add_child(instance)
	instance.global_position = pos
	instance.global_rotation = rot
	garage[vehicle_type].append(instance)
	return instance


var route_layer: Node2D
const ON_ROAD_CHAMFER_DISTANCE: float = 12.0

func _corridor_tile_for_path_data(data: Dictionary) -> Vector2i:
	var staging_tile: Vector2i = Vector2i((data["points"][0] / TILE_SIZE).floor())
	var tangent: Vector2 = data["start_tangent"]
	return staging_tile - Vector2i(round(tangent.x), round(tangent.y))

func _path_total_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total

func _get_factory_dock(factory: FactoryInstance, purpose: String, anchor_tile: Vector2i) -> Dictionary:
	var best_key: String = ""
	var best_data: Dictionary = {}
	var best_len: float = INF
	for key in factory.paths.keys():
		if not key.begins_with(purpose):
			continue
		var data: Dictionary = factory.paths[key]
		var corridor_tile: Vector2i = _corridor_tile_for_path_data(data)
		var path: PackedVector2Array = GridManager.get_point_path_open_ends(anchor_tile, corridor_tile)
		if path.is_empty():
			continue
		var length: float = _path_total_length(path)
		if length < best_len:
			best_len = length
			best_key = key
			best_data = {
				"points": (data["points"] as Array[Vector2]).duplicate(),
				"start_tangent": data["start_tangent"],
				"reverse_in": data["reverse_in"],
				"corridor_tile": corridor_tile,
			}
	return best_data

func _concat_points(a: Array[Vector2], b: Array[Vector2], c: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	result.append_array(a)
	result.append_array(b)
	result.append_array(c)
	return result

func generate_route() -> void:
	for route in routes:
		if route.is_empty():
			continue
		var source = route["source"]
		var destination = route["destination"]
		
		var load_dock: Dictionary = {}
		if source is ConstructionSite:
			push_warning("Route source is a construction site, construction sites cant be picked up from")
		else:
			load_dock = _get_factory_dock(source, "load", destination.grid_pos)
		
		var unload_dock: Dictionary = {}
		if not destination is ConstructionSite:
			unload_dock = _get_factory_dock(destination, "unload", source.grid_pos)

		route["load_dock"] = load_dock
		route["unload_dock"] = unload_dock
		
		var path_start: Vector2i = load_dock["corridor_tile"] if not load_dock.is_empty() else source.grid_pos
		var path_end: Vector2i = unload_dock["corridor_tile"] if not unload_dock.is_empty() else destination.grid_pos
		
		var raw_offroad: PackedVector2Array = GridManager.get_point_path_open_ends(path_start, path_end)
		var raw_onroad: Array[Vector2] = _get_road_only_path(path_start, path_end)
		
		route["Offroad_route"] = smooth_path_corners(raw_offroad, ON_ROAD_CHAMFER_DISTANCE)
		route["Onroad_route"] = smooth_path_corners(raw_onroad, ON_ROAD_CHAMFER_DISTANCE)

func _get_road_only_path(start: Vector2i, end: Vector2i) -> Array[Vector2]:
	var temp_path: Array[Vector2] = []
	var raw_points = GridManager.get_id_path_open_ends(start, end)
	if raw_points.is_empty():
		return temp_path
	for id in raw_points:
		if GridManager.astar.get_point_weight_scale(id) <= GridManager.ROAD_WEIGHT_THRESHOLD:
			temp_path.append(GridManager.astar.get_point_position(id))
		else:
			break
	return temp_path

func smooth_path_corners(path: Array[Vector2], turn_radius: float = 28.0, arc_steps: int = 4) -> Array[Vector2]:
	if path.size() < 3:
		return path

	var result: Array[Vector2] = [path[0]]

	for i in range(1, path.size() - 1):
		var prev: Vector2 = path[i - 1]
		var corner: Vector2 = path[i]
		var next: Vector2 = path[i + 1]

		var incoming: Vector2 = corner - prev
		var outgoing: Vector2 = next - corner
		var in_len: float = incoming.length()
		var out_len: float = outgoing.length()
		if in_len < 0.01 or out_len < 0.01:
			result.append(corner)
			continue

		var in_dir: Vector2 = incoming / in_len
		var out_dir: Vector2 = outgoing / out_len
		if in_dir.dot(out_dir) > 0.999:
			result.append(corner)
			continue

		var trim: float = minf(turn_radius, minf(in_len, out_len) * 0.48)
		var p0: Vector2 = corner - in_dir * trim
		var p2: Vector2 = corner + out_dir * trim

		for step in range(arc_steps + 1):
			var t: float = float(step) / float(arc_steps)
			var omt: float = 1.0 - t
			var pt: Vector2 = omt * omt * p0 + 2.0 * omt * t * corner + t * t * p2
			result.append(pt)

	result.append(path[path.size() - 1])
	return result

func update_path_reachability() -> void:
	if baseTiles.is_empty():
		return
	var reference_tile: Vector2i = baseTiles[0]
	var all_buildings: Array = []
	all_buildings.append_array(factorys)
	all_buildings.append_array(construction_sites)
	for factory in factorys:
		for key in factory.paths.keys():
			var data: Dictionary = factory.paths[key]
			var corridor_tile: Vector2i = _corridor_tile_for_path_data(data)
			var path: Array[Vector2] = _get_road_only_path(reference_tile, corridor_tile)
			data["corridor_tile"] = corridor_tile
			data["reachable"] = not path.is_empty()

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
	for type in garage:
		for v in garage[type]:
			if v == except_vehicle or not is_instance_valid(v): 
				continue
			var m = v.get("movement")
			if m != null and m.assigned_mine == mine:
				return true
	return false

func show_popup(message: String, duration: float = POPUP_DEFAULT_DURATION) -> void:
	popup_requested.emit(message, duration)

func show_factory_cost(factory_type: String) -> void:
	if not BUILDING_DEFS.has(factory_type):
		return
	var cost: Dictionary = BUILDING_CONSTRUCTION_COST.get(factory_type, {})
	var resources: Dictionary = cost.get("resources", {})
	var parts: Array[String] = []
	for res in resources:
		parts.append("%dx %s" % [resources[res], res])
	var cost_text: String = ", ".join(parts) if not parts.is_empty() else "Free"
	var display_name: String = BUILDING_DEFS[factory_type]["display"].strip_edges()
	show_popup("%s - Cost: %s - Build time: %ds" % [display_name, cost_text, int(cost.get("build_time", 0.0))], 4.0)
