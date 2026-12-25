extends Node

const CONSTRUCTION_ROUTE_TYPES: Array[String] = ["Bulk", "Flatbed", "Cement"]

const BUILDING_CONSTRUCTION_COST: Dictionary = {
	"blast":         {"resources": {"ironBeam": 4, "gravel": 5}, "build_time": 20.0},
	"refinary":      {"resources": {"ironBeam": 6, "gravel": 5}, "build_time": 25.0},
	"coalpower":     {"resources": {"ironBeam": 8, "gravel": 5}, "build_time": 15.0},
	"solarpanels":   {"resources": {"ironBeam": 10},             "build_time": 12.0},
	"steelmill":     {"resources": {"ironBeam": 8, "gravel": 5}, "build_time": 18.0},
	"wiremill":      {"resources": {"ironBeam": 8},              "build_time": 15.0},
	"gaspower":      {"resources": {"ironBeam": 8},              "build_time": 12.0},
	"cementMixing":  {"resources": {"ironBeam": 5, "gravel": 5}, "build_time": 15.0},
	"cargoTerminal": {"resources": {"ironBeam": 10},             "build_time": 30.0},
	"resourceBox":   {"resources": {},                           "build_time": 0.0},
	"pumpjack":      {"resources": {"ironBeam": 8},              "build_time": 15.0},
}

const AIRSTRIP_COST: Dictionary = {
	"airstrip": {"resources": {}, "building_time": 5.0},
	"taxiway":  {"resources": {}, "building_time": 5.0},
}

var ROAD_PHASE_TEMPLATES: Dictionary = {
	Tiles.SINGEL_ROAD_DIRT: [
		{"id": "grade",         "tool": "dozerblade", "resources": {}, "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.GRADED_PILES},
		{"id": "clear_topsoil", "tool": "digging",    "resources": {}, "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.TOPSOIL_CLEARED},
		{"id": "compact",       "tool": "compact",    "resources": {}, "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.COMPACTED},
	],
	Tiles.SINGEL_ROAD_GRAVEL: [
		{"id": "grade",         "tool": "dozerblade", "resources": {},            "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.GRADED_PILES},
		{"id": "clear_topsoil", "tool": "digging",    "resources": {},            "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.TOPSOIL_CLEARED},
		{"id": "compact",       "tool": "compact",    "resources": {},            "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.COMPACTED},
		{"id": "gravel_base",   "tool": "",           "resources": {"gravel": 1}, "build_time": 3.0, "road_stage": RoadNetwork.RoadStage.GRAVEL_DUMPED},
	],
	Tiles.SINGEL_ROAD_CEMENT: [
		{"id": "grade",         "tool": "dozerblade", "resources": {},              "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.GRADED_PILES},
		{"id": "clear_topsoil", "tool": "digging",    "resources": {},              "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.TOPSOIL_CLEARED},
		{"id": "compact",       "tool": "compact",    "resources": {},              "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.COMPACTED},
		{"id": "gravel_base",   "tool": "",           "resources": {"gravel": 1},   "build_time": 3.0, "road_stage": RoadNetwork.RoadStage.GRAVEL_DUMPED},
		{"id": "pour_concrete", "tool": "cement",     "resources": {"concrete": 1}, "build_time": 5.0, "road_stage": RoadNetwork.RoadStage.GRAVEL_DUMPED},
	],
	Tiles.SINGEL_ROAD_ASPHALT: [
		{"id": "grade",         "tool": "dozerblade", "resources": {},             "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.GRADED_PILES},
		{"id": "clear_topsoil", "tool": "digging",    "resources": {},             "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.TOPSOIL_CLEARED},
		{"id": "compact",       "tool": "compact",    "resources": {},             "build_time": 4.0, "road_stage": RoadNetwork.RoadStage.COMPACTED},
		{"id": "gravel_base",   "tool": "",           "resources": {"gravel": 1},  "build_time": 3.0, "road_stage": RoadNetwork.RoadStage.GRAVEL_DUMPED},
		{"id": "pave",          "tool": "paving",     "resources": {"asphalt": 1}, "build_time": 5.0, "road_stage": RoadNetwork.RoadStage.GRAVEL_DUMPED},
	],
}

var sites: Array[ConstructionSite] = []

func _process(delta: float) -> void:
	var sim_delta: float = delta * Global.speed_tier
	for site in sites.duplicate():
		if site.is_fully_supplied():
			RouteManager.drop_routes_touching(site)
		if site.update(sim_delta):
			finish_construction(site)

func get_area_cost(per_tile_resources: Dictionary, build_time: float, tile_count: int) -> Dictionary:
	var resources: Dictionary = {}
	for res in per_tile_resources:
		resources[res] = per_tile_resources[res] * tile_count
	return {"resources": resources, "build_time": build_time}

func get_site_at(grid_pos: Vector2i) -> ConstructionSite:
	for site in sites:
		if grid_pos in site.cells:
			return site
	return null

func find_site_needing_tool(tool_name: String) -> ConstructionSite:
	for site in sites:
		if site.requires_tool() == tool_name and site.is_fully_supplied() and site.active_workers.is_empty():
			return site
	return null

func start_construction(kind: String, cells: Array[Vector2i], cost_def: Dictionary, result: Dictionary) -> ConstructionSite:
	if not GridManager.can_place_on_cells(cells):
		Global.show_popup("Cannot build here, a cell is already occupied")
		return null

	var site_phases: Array[Dictionary] = []
	if result.get("is_spline_road", false):
		var road_type: int = result.get("road_type", Tiles.SINGEL_ROAD_GRAVEL)
		site_phases.assign(ROAD_PHASE_TEMPLATES.get(road_type, []))

	var site := ConstructionSite.new(kind, cells, cost_def, result, site_phases)
	site.phase_changed.connect(_on_site_phase_changed)

	if kind == "factory":
		site.paths = Global._bake_factory_paths(result["factory_type"], site.anchor)

	GridManager.register_on_cells(site, cells)
	GridManager.set_cells_astar_weight(cells, 1.0)

	if Global.construction_layer:
		_paint_ghost(site)

	sites.append(site)
	RouteManager.update_path_reachability()
	RouteManager.mark_dirty()
	retarget_construction_routes()
	return site

func restore_site(site: ConstructionSite) -> void:
	if site.kind == "factory":
		site.paths = Global._bake_factory_paths(site.result["factory_type"], site.anchor)
	GridManager.register_on_cells(site, site.cells)
	GridManager.set_cells_astar_weight(site.cells, 1.0)
	if Global.construction_layer:
		_paint_ghost(site)
	sites.append(site)

func cancel_construction(site: ConstructionSite) -> void:
	if site.result.get("is_spline_road", false) and Global.road_network != null:
		Global.road_network.remove_edge(site.result["edge_id"])
	sites.erase(site)
	if Global.construction_layer:
		_clear_ghost(site)
	GridManager.remove_from_cells(site.cells)
	GridManager.set_cells_astar_weight(site.cells, 5.0)
	RouteManager.drop_routes_touching(site)
	RouteManager.update_path_reachability()
	RouteManager.mark_dirty()

func finish_construction(site: ConstructionSite) -> void:
	sites.erase(site)
	if Global.construction_layer:
		_clear_ghost(site)
	GridManager.remove_from_cells(site.cells)
	RouteManager.drop_routes_touching(site)
	_apply_result(site)
	RouteManager.update_path_reachability()
	retarget_construction_routes()

func _on_site_phase_changed(site: ConstructionSite, _phase_index: int, phase_data: Dictionary) -> void:
	if site.result.get("is_spline_road", false) and Global.road_network != null:
		if phase_data.has("road_stage"):
			Global.road_network.advance_road_stage(site.result["edge_id"], phase_data["road_stage"])
	retarget_construction_routes()

func _paint_ghost(site: ConstructionSite) -> void:
	if site.result.get("is_spline_road", false):
		return
	if site.kind == "factory":
		for cell in GridManager.get_building_stamp(site.result["factory_type"]):
			Global.construction_layer.set_cell(site.anchor + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
	else:
		for cell in site.cells:
			Global.construction_layer.set_cells_terrain_connect([cell], Tiles.ROAD_TERRAIN_SET, Tiles.CONSTRUCTION_MARKER)

func _clear_ghost(site: ConstructionSite) -> void:
	if site.result.get("is_spline_road", false):
		return
	if site.kind == "factory":
		for cell in GridManager.get_building_stamp(site.result["factory_type"]):
			Global.construction_layer.erase_cell(site.anchor + cell["offset"])
	else:
		for cell in site.cells:
			Global.construction_layer.erase_cell(cell)

func _apply_result(site: ConstructionSite) -> void:
	match site.kind:
		"factory":
			var new_factory := Global.create_factory(site.result["factory_type"], site.anchor)
			if new_factory and new_factory.factory_type == "resourceBox":
				for resource in Global.RESOURCE_BOX_STOCK:
					new_factory.outputResources[resource] = Global.RESOURCE_BOX_STOCK[resource]
			if new_factory and new_factory.factory_type == "cargoTerminal" and site.result.get("starter_stock", false):
				for resource in Global.STARTER_TERMINAL_STOCK:
					new_factory.outputResources[resource] = new_factory.outputResources.get(resource, 0) + Global.STARTER_TERMINAL_STOCK[resource]
			if new_factory and Global.road_layer:
				for cell in GridManager.get_building_stamp(site.result["factory_type"]):
					Global.road_layer.set_cell(site.anchor + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
		"road":
			GridManager.set_cells_astar_weight(site.cells, 1.0)
			if site.result.get("is_colored_road", false) and Global.road_layer:
				GridManager.road_colors[site.anchor] = site.result["road_color"]
				GridManager.repaint_road_colors(Global.road_layer, site.anchor)
			if site.result.get("is_spline_road", false):
				if Global.road_network != null:
					Global.road_network.complete_road_edge(site.result["edge_id"])
				RouteManager.mark_dirty()
				return
		"airstrip":
			Global.airstrips.append(site.result["footprint"])
			if Global.road_layer:
				Global.road_layer.set_cells_terrain_connect(site.cells, site.result["terrain_set"], site.result["terrain"], false)
			GridManager.set_cells_astar_weight(site.cells, 1.0)
			GridManager.set_cells_astar_solid(site.cells, true)
		"taxiway":
			Global.taxiways.append(site.result["footprint"])
			if Global.road_layer:
				Global.road_layer.set_cells_terrain_connect(site.cells, site.result["terrain_set"], site.result["terrain"], false)
			GridManager.set_cells_astar_weight(site.cells, 1.0)
	RouteManager.mark_dirty()

func _get_auto_route_source(site: ConstructionSite) -> FactoryInstance:
	var warehouse := Global.get_warehouse()
	if warehouse != null:
		return warehouse
	if site.kind == "factory" and site.result.get("factory_type", "") == "cargoTerminal":
		return Global.get_resource_box()
	return null

func _find_construction_route(cargo_type: String) -> int:
	for i in RouteManager.routes.size():
		if not RouteManager.routes[i].is_empty() and RouteManager.routes[i].get("construction_type", "") == cargo_type:
			return i
	return -1

func _pick_construction_target(cargo_type: String) -> Dictionary:
	for site in sites:
		var source := _get_auto_route_source(site)
		if source == null:
			continue
		for resource in site.required_resources.keys():
			if Global.getCargoProperties(resource).get("type", "") != cargo_type:
				continue
			var missing: int = site.required_resources[resource] - site.deliverd_resources.get(resource, 0)
			if missing > 0:
				return {"source": source, "destination": site, "resource": resource}
	return {}

func _construction_target_valid(route: Dictionary, cargo_type: String) -> bool:
	var site = route.get("destination")
	if not site is ConstructionSite or not sites.has(site):
		return false
	var source = route.get("source")
	if not source is FactoryInstance or not Global.factorys.has(source) or source != _get_auto_route_source(site):
		return false
	var resource: String = route.get("resource", "")
	if Global.getCargoProperties(resource).get("type", "") != cargo_type:
		return false
	return site.required_resources.get(resource, 0) - site.deliverd_resources.get(resource, 0) > 0

func retarget_construction_routes() -> void:
	var changed := false
	for cargo_type in CONSTRUCTION_ROUTE_TYPES:
		var index := _find_construction_route(cargo_type)
		if index != -1 and _construction_target_valid(RouteManager.routes[index], cargo_type):
			continue
		var target := _pick_construction_target(cargo_type)
		if target.is_empty():
			if index != -1:
				RouteManager.remove_route(index)
				changed = true
			continue
		target["construction_type"] = cargo_type
		if index == -1:
			index = RouteManager.routes.size()
			for i in RouteManager.routes.size():
				if RouteManager.routes[i].is_empty():
					index = i
					break
			if index == RouteManager.routes.size():
				RouteManager.routes.append(target)
			else:
				RouteManager.routes[index] = target
			RouteManager.routes_revision += 1
		else:
			RouteManager.routes[index].merge(target, true)
			RouteManager._restart_vehicles_heading_to_destination(index)
		changed = true
	if changed:
		RouteManager.mark_dirty()

func show_factory_cost(factory_type: String) -> void:
	if not Global.BUILDING_DEFS.has(factory_type):
		return
	var cost: Dictionary = BUILDING_CONSTRUCTION_COST.get(factory_type, {})
	var resources: Dictionary = cost.get("resources", {})
	var parts: Array[String] = []
	for res in resources:
		parts.append("%dx %s" % [resources[res], res])
	var cost_text: String = ", ".join(parts) if not parts.is_empty() else "Free"
	var display_name: String = Global.BUILDING_DEFS[factory_type]["display"].strip_edges()
	Global.show_popup("%s - Cost: %s - Build time: %ds" % [display_name, cost_text, int(cost.get("build_time", 0.0))], 4.0)
