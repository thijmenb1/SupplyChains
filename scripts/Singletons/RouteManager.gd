extends Node

const ON_ROAD_CHAMFER_DISTANCE: float = 12.0

var routes: Array[Dictionary] = []
var route_color: Array[Color] = [Color(0.0, 0.404, 0.624, 1.0), Color(1.0, 0.0, 0.0, 1.0)]
var _routes_dirty: bool = false
var routes_revision: int = 0

func _process(_delta: float) -> void:
	if _routes_dirty:
		generate_route()
		_routes_dirty = false

func mark_dirty() -> void:
	_routes_dirty = true

func active_route_count() -> int:
	var count := 0
	for route in routes:
		if not route.is_empty():
			count += 1
	return count

func get_route_display_name(route_index: int) -> String:
	if route_index < 0 or route_index >= routes.size() or routes[route_index].is_empty():
		return "Route " + str(route_index + 1)
	var route: Dictionary = routes[route_index]
	if route.has("construction_type"):
		return "Construction (" + str(route["construction_type"]) + ")"
	return "%s > %s (%s)" % [
		Global.get_building_display_name(route.get("source"), true),
		Global.get_building_display_name(route.get("destination"), true),
		Global.get_resource_display_name(route.get("resource", "")),
	]

func remove_route(route_index: int) -> void:
	if route_index < 0 or route_index >= routes.size():
		return
	if routes[route_index].is_empty():
		return
	_unassign_vehicles_from_route(route_index)
	routes[route_index] = {}
	routes_revision += 1

func drop_routes_touching(building) -> void:
	for i in routes.size():
		var route: Dictionary = routes[i]
		if route.is_empty() or route.has("construction_type"):
			continue
		if route.get("source") == building or route.get("destination") == building:
			remove_route(i)

func _unassign_vehicles_from_route(route_index: int) -> void:
	for vehicle_type in VehicleManager.garage:
		for vehicle in VehicleManager.garage[vehicle_type]:
			if vehicle.get("movement") == null:
				continue
			if vehicle.movement.assigned_route_index == route_index:
				vehicle.movement.clear_route()

func restart_vehicles_heading_to_destination(route_index: int) -> void:
	for vehicle_type in VehicleManager.garage:
		for vehicle in VehicleManager.garage[vehicle_type]:
			if vehicle.get("movement") == null:
				continue
			var m = vehicle.movement
			if m.assigned_route_index == route_index and m.is_heading_to_destination():
				m.assign_route(route_index)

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
			load_dock = _get_factory_dock(source, "load", destination.anchor)

		var unload_dock: Dictionary = {}
		if not destination is ConstructionSite:
			unload_dock = _get_factory_dock(destination, "unload", source.grid_pos)

		route["load_dock"] = load_dock
		route["unload_dock"] = unload_dock

		var path_start: Vector2i = load_dock["corridor_tile"] if not load_dock.is_empty() else source.grid_pos
		var path_end: Vector2i = unload_dock["corridor_tile"] if not unload_dock.is_empty() else destination.anchor

		var raw_offroad: PackedVector2Array = GridManager.get_point_path_open_ends(path_start, path_end)
		var raw_onroad: Array[Vector2] = _get_road_only_path(path_start, path_end)

		var start_px: Vector2 = (Vector2(path_start) + Vector2(0.5, 0.5)) * Global.TILE_SIZE
		var end_px: Vector2 = (Vector2(path_end) + Vector2(0.5, 0.5)) * Global.TILE_SIZE
		var spline_onroad: Array[Vector2] = Global.road_network.get_road_path(start_px, end_px) if Global.road_network != null else []

		route["Offroad_route"] = smooth_path_corners(raw_offroad, ON_ROAD_CHAMFER_DISTANCE)
		route["Onroad_route"] = spline_onroad if not spline_onroad.is_empty() else smooth_path_corners(raw_onroad, ON_ROAD_CHAMFER_DISTANCE)

func update_path_reachability() -> void:
	if GridManager.baseTiles.is_empty():
		return
	var reference_tile: Vector2i = GridManager.baseTiles[0]
	for factory in FactoryManager.factorys:
		for key in factory.paths.keys():
			var data: Dictionary = factory.paths[key]
			var corridor_tile: Vector2i = _corridor_tile_for_path_data(data)
			var path: Array[Vector2] = _get_road_only_path(reference_tile, corridor_tile)
			data["corridor_tile"] = corridor_tile
			data["reachable"] = not path.is_empty()

func _corridor_tile_for_path_data(data: Dictionary) -> Vector2i:
	var staging_tile: Vector2i = Vector2i((data["points"][0] / Global.TILE_SIZE).floor())
	var tangent: Vector2 = data["start_tangent"]
	return staging_tile - Vector2i(round(tangent.x), round(tangent.y))

func _path_total_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total

func _get_factory_dock(factory: FactoryInstance, purpose: String, anchor_tile: Vector2i) -> Dictionary:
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
			best_data = {
				"points": (data["points"] as Array[Vector2]).duplicate(),
				"start_tangent": data["start_tangent"],
				"reverse_in": data["reverse_in"],
				"corridor_tile": corridor_tile,
			}
	return best_data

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
			result.append(omt * omt * p0 + 2.0 * omt * t * corner + t * t * p2)
	result.append(path[path.size() - 1])
	return result

func get_rerouted_path_px(from_pos_m: Vector2, route_index: int, heading_to_dest: bool) -> Array[Vector2]:
	if route_index < 0 or route_index >= routes.size():
		return []
	var route: Dictionary = routes[route_index]
	if route.is_empty():
		return []

	var start_cell := Vector2i((from_pos_m * SimUnits.PX_PER_M / Global.TILE_SIZE).floor())
	var dest_cell: Vector2i

	if heading_to_dest:
		var unload_dock: Dictionary = route.get("unload_dock", {})
		dest_cell = unload_dock["corridor_tile"] if not unload_dock.is_empty() else route["destination"].anchor
	else:
		var load_dock: Dictionary = route.get("load_dock", {})
		dest_cell = load_dock["corridor_tile"] if not load_dock.is_empty() else route["source"].grid_pos
	
	mark_dirty()
	
	var raw_offroad: PackedVector2Array = GridManager.get_point_path_open_ends(start_cell, dest_cell)
	if raw_offroad.is_empty():
		return []
	return smooth_path_corners(raw_offroad, ON_ROAD_CHAMFER_DISTANCE)
