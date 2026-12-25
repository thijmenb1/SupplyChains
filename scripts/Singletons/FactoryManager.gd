extends Node

const BUILDING_DEFS: Dictionary = {
	"blast":         {"display": "Blast furnace ",  "size": Vector2i(4,2), "tile": Tiles.BLAST_FURANCE,    "paths": "res://scripts/Factories/paths/blast_path.tscn",        "dock_reverse": true},
	"refinary":      {"display": "Refinery ",       "size": Vector2i(4,2), "tile": Tiles.REFINARY,         "paths": "res://scripts/Factories/paths/refinary_path.tscn",     "dock_reverse": false},
	"coalpower":     {"display": "Coal plant ",     "size": Vector2i(2,2), "tile": Tiles.COAL_POWER,       "paths": "res://scripts/Factories/paths/coalpower_path.tscn",    "dock_reverse": true},
	"solarpanels":   {"display": "Solar panels ",   "size": Vector2i(2,2), "tile": Tiles.SOLAR_FARM,       "paths": null,                                                   "dock_reverse": true},
	"steelmill":     {"display": "Steel mill ",     "size": Vector2i(2,2), "tile": Tiles.STEEL_MILL,       "paths": "res://scripts/Factories/paths/steelmill_path.tscn",    "dock_reverse": true},
	"wiremill":      {"display": "Wire mill ",      "size": Vector2i(2,2), "tile": Tiles.WIRE_MILL,        "paths": "res://scripts/Factories/paths/wiremill_path.tscn",     "dock_reverse": true},
	"gaspower":      {"display": "Generators ",     "size": Vector2i(2,2), "tile": Tiles.DIESEL_GENERATOR, "paths": "res://scripts/Factories/paths/gaspower_path.tscn",     "dock_reverse": true},
	"cementMixing":  {"display": "Cement mixer ",   "size": Vector2i(2,2), "tile": Tiles.CONCRETE_PLANT,   "paths": "res://scripts/Factories/paths/concreteplant_path.tscn","dock_reverse": true},
	"cargoTerminal": {"display": "Cargo terminal ", "size": Vector2i(4,3), "tile": Tiles.CARGO_TERMINAL,   "paths": "res://scripts/Factories/paths/terminal.tscn",          "dock_reverse": true},
	"resourceBox":   {"display": "Resource box ",   "size": Vector2i(1,1), "tile": Tiles.START_BOX,        "paths": null,                                                   "dock_reverse": false},
	"pumpjack":      {"display": "Pumpjack ",       "size": Vector2i(1,2), "tile": Tiles.PUMPJACK,         "paths": "res://scripts/Factories/paths/pumpjack.tscn",          "dock_reverse": true},
	"mine":          {"display": "Mine ",           "size": Vector2i(1,1), "tile": null,                   "paths": null,                                                   "dock_reverse": false},
}

const BUILDING_SHORT_NAMES: Dictionary = {
	"mine": "Mine", "blast": "Blast", "refinary": "Refinery", "coalpower": "Coal",
	"solarpanels": "Solar", "steelmill": "Steel", "wiremill": "Wire", "gaspower": "Power",
	"cementMixing": "Cement", "cargoTerminal": "Terminal", "resourceBox": "Box",
	"pumpjack": "Pump", "chip": "Chip",
}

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
	"cargoTerminal": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand", "concrete", "asphalt", "ironBeam", "copperIngots", "goldBars", "steelBeam", "copperWire", "goldWire", "crudeOil", "fuel"],
}

const FACTORY_OUTPUT_RESOURCES: Dictionary = {
	"refinary": ["fuel", "asphalt"],
	"blast": ["ironBeam", "copperIngots", "goldBars"],
	"steelmill": ["steelBeam"],
	"wiremill": ["copperWire", "goldWire"],
	"coalpower": [],
	"cementMixing": ["concrete"],
	"gaspower": [],
	"mine": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand"],
	"pumpjack": ["crudeOil"],
	"cargoTerminal": ["ironOre", "copperOre", "goldOre", "coal", "gravel", "sand", "concrete", "asphalt", "ironBeam", "copperIngots", "goldBars", "steelBeam", "copperWire", "goldWire", "crudeOil", "fuel"],
}

var factorys: Array[FactoryInstance] = []
var selected_factory_type: String = "gaspower"

func _process(delta: float) -> void:
	var sim_delta: float = delta * Global.speed_tier
	for factory in factorys:
		factory.update(sim_delta)

func _bake_factory_paths(factory_type: String, grid_pos: Vector2i) -> Dictionary:
	if not BUILDING_DEFS.has(factory_type) or BUILDING_DEFS[factory_type].get("paths", null) == null:
		return {}
	var template: PackedScene = load(BUILDING_DEFS[factory_type]["paths"])
	var root: Node2D = template.instantiate()
	var world_offset: Vector2 = Vector2(grid_pos) * Global.TILE_SIZE
	var reverse_in: bool = BUILDING_DEFS[factory_type].get("dock_reverse", true)
	var result: Dictionary = {}
	for child in root.get_children():
		if child is Path2D:
			var pts: Array[Vector2] = []
			for local_pt in child.curve.tessellate():
				pts.append(local_pt + world_offset)
			var key: String = child.name.to_lower().trim_prefix(root.name.to_lower() + "_")
			result[key] = {
				"points": pts,
				"start_tangent": (pts[1] - pts[0]).normalized(),
				"reverse_in": reverse_in,
			}
	root.queue_free()
	return result

func create_factory(factory_type: String, grid_pos: Vector2i, size_override: Vector2i = Vector2i.ZERO) -> FactoryInstance:
	if not BUILDING_DEFS.has(factory_type):
		push_error("Unknown factory type: " + factory_type)
		return null
	var same_type_count := 0
	for existing in factorys:
		if existing.factory_type == factory_type:
			same_type_count += 1
	var size: Vector2i = size_override if size_override != Vector2i.ZERO else BUILDING_DEFS[factory_type]["size"]
	var new_factory := FactoryInstance.new(factory_type + "*" + str(same_type_count), grid_pos, size)
	new_factory.paths = _bake_factory_paths(factory_type, grid_pos)
	GridManager.register_building(new_factory, grid_pos, size)
	if factory_type != "mine":
		GridManager.set_footprint_astar_solid(grid_pos, size, true)
	factorys.append(new_factory)
	RouteManager.update_path_reachability()
	RouteManager.mark_dirty()
	return new_factory

func remove_factory(factory: FactoryInstance) -> void:
	if factory.factory_type == "mine" and Global.construction_layer:
		for cell in GridManager.get_footprint_cells(factory.grid_pos, factory.size):
			Global.construction_layer.erase_cell(cell)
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

func get_factory_at(grid_pos: Vector2i) -> FactoryInstance:
	for f in factorys:
		if f.grid_pos == grid_pos:
			return f
	return null

func get_resource_box() -> FactoryInstance:
	for f in factorys:
		if f.factory_type == "resourceBox":
			return f
	return null

func get_warehouse() -> FactoryInstance:
	for f in factorys:
		if f.factory_type == "cargoTerminal":
			return f
	return null

func get_resource_source() -> FactoryInstance:
	var warehouse := get_warehouse()
	return warehouse if warehouse != null else get_resource_box()

func factory_accepts_resource(factory_type: String, resource: String) -> bool:
	if factory_type == "cargoTerminal":
		return true
	return resource in FACTORY_ACCEPTED_RESOURCES.get(factory_type, [])

func get_accepted_resources(factory_type: String) -> Array:
	return FACTORY_ACCEPTED_RESOURCES.get(factory_type, [])

func get_output_resources(factory_type: String) -> Array:
	return FACTORY_OUTPUT_RESOURCES.get(factory_type, [])

func get_building_display_name(building, short: bool = false) -> String:
	if building is ConstructionSite:
		return "Site" if short else "Construction site"
	if building is FactoryInstance:
		var base: String = BUILDING_SHORT_NAMES.get(building.factory_type, building.factory_type.capitalize()) if short \
			else String(BUILDING_DEFS.get(building.factory_type, {}).get("display", building.factory_type.capitalize())).strip_edges()
		var same_type := factorys.filter(func(f): return f.factory_type == building.factory_type)
		var idx := same_type.find(building)
		return base + " " + str(idx + 1) if same_type.size() > 1 and idx != -1 else base
	return "?"
