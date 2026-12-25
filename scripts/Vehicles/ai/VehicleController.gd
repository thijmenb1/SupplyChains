extends Node
class_name VehicleController

enum ROUTE_STAGE { NONE, TO_SOURCE, AT_SOURCE, TO_DEST, AT_DEST }
enum MINING_STATE { NONE, TO_MINE, DIGGING }
enum PATHPHASE { NONE, TO_CORRIDOR, TO_STAGING }

const ROUTE_DOCK_WAIT_DURATION: float = 5.0
const DIG_CYCLE_SECONDS: float = 10.0
const MINE_OUTPUT_LIMIT: int = 500
const DOCK_SPEED_PX: float = 20.0

var vehicle: VehicleBody
var driver: VehicleDriver
var attachments: AttachmentComponent

# Home / deployment
var home_tile: Vector2i = Vector2i.ZERO
var has_home_tile: bool = false
var returning_to_base: bool = false
var target_deploy_cell: Vector2i = Vector2i(-9999, -9999)
var target_deploy_factory_type: String = ""

# Route state
var assigned_route_index: int = -1
var route_stage: ROUTE_STAGE = ROUTE_STAGE.NONE
var route_waiting: bool = false
var route_wait_timer: float = 0.0

# Mining state
var mining_state: MINING_STATE = MINING_STATE.NONE
var assigned_mine: FactoryInstance = null
var dig_timer: float = 0.0

# Docking state
var path_phase: PATHPHASE = PATHPHASE.NONE
var _pending_path_data: Dictionary = {}
var docking_active: bool = false
var docking_points: Array[Vector2] = []
var dock_distance: float = 0.0
var docking_direction: int = 1
var dock_hitch_gap: float = 24.0

var construction_task: ConstructionTask

func setup(t_vehicle: VehicleBody, t_driver: VehicleDriver, t_attachments: AttachmentComponent) -> void:
	vehicle = t_vehicle
	driver = t_driver
	attachments = t_attachments
	driver.arrived.connect(_on_driver_arrived)
	driver.repath_requested.connect(_on_repath_requested)
	construction_task = ConstructionTask.new()
	add_child(construction_task)
	construction_task.setup(self)

func tick(delta: float) -> void:
	if vehicle.parked or (vehicle.drivetrain != null and vehicle.drivetrain.fuel <= 0.0):
		driver.stop()
		return

	if route_waiting:
		_tick_route_wait(delta)
		return
	if docking_active:
		_tick_docking(delta)
		return
	if mining_state == MINING_STATE.DIGGING:
		_tick_digging(delta)
		return
	
	if assigned_route_index == -1 and assigned_mine == null and construction_task.assigned_site == null and not returning_to_base and driver.state == VehicleDriver.State.IDLE:
		var my_tool := _get_my_tool()
		if my_tool != "":
			var site := ConstructionManager.find_site_needing_tool(my_tool)
			if site != null:
				construction_task.assign_construction_site(site)
				return
		if has_home_tile:
			_maybe_start_return_to_base()
	
	if construction_task != null and construction_task.is_working():
		construction_task.tick(delta)
		return


func navigate_to_tile(destination_tile: Vector2i) -> void:
	var current_tile := Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	var can_go_offroad: bool = float(vehicle.vehicleSpecs.mobility.offroad_capability) > 0.6
	var pts: Array[Vector2] = []
	if can_go_offroad:
		pts.assign(GridManager.get_point_path_open_ends(current_tile, destination_tile))
		pts = RouteManager.smooth_path_corners(pts, RouteManager.ON_ROAD_CHAMFER_DISTANCE)
	else:
		var dest_px: Vector2 = (Vector2(destination_tile) + Vector2(0.5, 0.5)) * Global.TILE_SIZE
		pts = Global.road_network.get_road_path(vehicle.global_position, dest_px)
		if pts.is_empty():
			pts.assign(GridManager.get_point_path_open_ends(current_tile, destination_tile))
	if pts.size() >= 2:
		driver.set_path_px(pts)


func _on_driver_arrived() -> void:
	if target_deploy_cell != Vector2i(-9999, -9999) and target_deploy_factory_type != "":
		_transform_into_factory(target_deploy_factory_type, target_deploy_cell)
		target_deploy_cell = Vector2i(-9999, -9999)
		target_deploy_factory_type = ""
		return
	if construction_task != null and construction_task.on_arrived():
		return
	if mining_state == MINING_STATE.TO_MINE:
		mining_state = MINING_STATE.DIGGING
		dig_timer = 0.0
		return
	if path_phase == PATHPHASE.TO_CORRIDOR:
		_begin_docking(_pending_path_data)
		return
	if assigned_route_index != -1:
		_handle_route_arrival()
		return
	if returning_to_base:
		returning_to_base = false


func _handle_route_arrival() -> void:
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	if route_stage == ROUTE_STAGE.TO_DEST:
		var dock: Dictionary = route_data.get("unload_dock", {})
		if dock.is_empty():
			_arrive_no_dock(ROUTE_STAGE.AT_DEST)
		else:
			_begin_docking(dock)
	elif route_stage == ROUTE_STAGE.TO_SOURCE:
		var dock: Dictionary = route_data.get("load_dock", {})
		if dock.is_empty():
			_arrive_no_dock(ROUTE_STAGE.AT_SOURCE)
		else:
			_begin_docking(dock)


func _arrive_no_dock(stage: ROUTE_STAGE) -> void:
	route_stage = stage
	route_waiting = true
	route_wait_timer = 0.0


func _begin_docking(dock_data: Dictionary) -> void:
	driver.stop()
	_pending_path_data = dock_data
	docking_points = (dock_data["points"] as Array[Vector2]).duplicate()
	dock_distance = 0.0
	docking_direction = 1
	docking_active = true
	path_phase = PATHPHASE.NONE
	var hitch = attachments.get_hitch() if attachments else null
	if hitch != null and hitch.is_coupled:
		dock_hitch_gap = vehicle.global_position.distance_to(hitch.global_position)
		hitch.set_physics_process(false)


func _tick_docking(delta: float) -> void:
	var reverse_in: bool = _pending_path_data.get("reverse_in", true)
	var path_len: float = _path_length(docking_points)
	dock_distance = clampf(dock_distance + DOCK_SPEED_PX * delta * docking_direction, 0.0, path_len)
	vehicle.global_position = _sample_along(docking_points, dock_distance)
	var tangent: Vector2 = _tangent_along(docking_points, dock_distance)
	vehicle.rotation = tangent.angle() + (PI if reverse_in else 0.0)

	vehicle.sync_external_pose()

	if vehicle.articulation:
		var rl: float = vehicle.articulation.rear_length
		var rear_dist: float = clampf(dock_distance + (rl if reverse_in else -rl), 0.0, path_len)
		vehicle.articulation.set_rear_heading(_tangent_along(docking_points, rear_dist).angle() + (PI if reverse_in else 0.0))

	var hitched = attachments.get_hitch() if attachments else null
	if hitched != null and hitched.is_coupled:
		var t_dist: float = dock_distance + (dock_hitch_gap if reverse_in else -dock_hitch_gap)
		hitched.global_position = _sample_along_extended(docking_points, t_dist)
		hitched.rotation = _tangent_along(docking_points, clampf(t_dist, 0.0, path_len)).angle() + (PI if reverse_in else 0.0)

	var finished: bool = (docking_direction > 0 and dock_distance >= path_len) or (docking_direction < 0 and dock_distance <= 0.0)
	if finished:
		docking_active = false
		if hitched != null:
			hitched.set_physics_process(true)
		if docking_direction > 0 and assigned_route_index != -1:
			route_stage = ROUTE_STAGE.AT_SOURCE if route_stage == ROUTE_STAGE.TO_SOURCE else ROUTE_STAGE.AT_DEST
			route_waiting = true
			route_wait_timer = 0.0
		elif docking_direction < 0 and assigned_route_index != -1:
			docking_points.clear()
			_start_middle_leg(route_stage == ROUTE_STAGE.AT_SOURCE)


func _tick_route_wait(delta: float) -> void:
	route_wait_timer += delta
	if route_wait_timer < ROUTE_DOCK_WAIT_DURATION:
		return
	route_waiting = false
	route_wait_timer = 0.0
	_handle_route_transfer()
	if docking_points.is_empty():
		_start_middle_leg(route_stage == ROUTE_STAGE.AT_SOURCE)
	else:
		docking_direction = -1
		docking_active = true
		var hitch = attachments.get_hitch() if attachments else null
		if hitch != null and hitch.is_coupled:
			hitch.set_physics_process(false)


func _start_middle_leg(forward: bool) -> void:
	route_stage = ROUTE_STAGE.TO_DEST if forward else ROUTE_STAGE.TO_SOURCE
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	var can_go_offroad: bool = float(vehicle.vehicleSpecs.mobility.offroad_capability) > 0.6
	var middle: Array = route_data.get("Offroad_route" if can_go_offroad else "Onroad_route", [])
	if middle.is_empty():
		middle = route_data.get("Offroad_route", [])
	var pts: Array[Vector2] = []
	if forward:
		for p in middle: pts.append(p)
	else:
		for i in range(middle.size() - 1, -1, -1): pts.append(middle[i])
	if pts.size() >= 2:
		driver.set_path_px(pts)


func assign_route(route_index: int) -> void:
	clear_route()
	construction_task.clear_construction_site()
	clear_mine()
	assigned_route_index = route_index
	returning_to_base = false
	if route_index == -1:
		return
	var route_data: Dictionary = RouteManager.routes[route_index]
	var dock_data: Dictionary = route_data.get("load_dock", {})
	route_stage = ROUTE_STAGE.TO_SOURCE
	if dock_data.is_empty():
		path_phase = PATHPHASE.NONE
		navigate_to_tile(route_data["source"].grid_pos)
	else:
		_pending_path_data = dock_data
		path_phase = PATHPHASE.TO_CORRIDOR
		navigate_to_tile(Vector2i(dock_data["corridor_tile"]))


func clear_route() -> void:
	driver.stop()
	var hitch = attachments.get_hitch() if attachments else null
	if hitch != null:
		hitch.set_physics_process(true)
	assigned_route_index = -1
	route_stage = ROUTE_STAGE.NONE
	route_waiting = false
	route_wait_timer = 0.0
	docking_active = false
	docking_points.clear()
	path_phase = PATHPHASE.NONE


func is_heading_to_destination() -> bool:
	return assigned_route_index != -1 and (route_stage == ROUTE_STAGE.TO_DEST or route_stage == ROUTE_STAGE.AT_DEST)


func assign_mine(mine: FactoryInstance, discard_on_fail: bool = false) -> bool:
	var prev := assigned_mine
	if not _start_mining(mine):
		if discard_on_fail:
			FactoryManager.remove_factory(mine)
		if prev != null and prev != mine and FactoryManager.factorys.has(prev):
			_start_mining(prev)
		return false
	if prev != null and prev != mine and FactoryManager.factorys.has(prev) and not Global.is_mine_in_use(prev, vehicle):
		FactoryManager.remove_factory(prev)
	return true


func _start_mining(mine: FactoryInstance) -> bool:
	clear_route()
	construction_task.clear_construction_site()
	assigned_mine = mine
	returning_to_base = false
	var work_tile := _find_work_tile(mine)
	if work_tile == Vector2i(-9999, -9999):
		Global.show_popup("No reachable tile next to mine")
		clear_mine()
		return false
	mining_state = MINING_STATE.TO_MINE
	navigate_to_tile(work_tile)
	return true


func clear_mine() -> void:
	assigned_mine = null
	mining_state = MINING_STATE.NONE
	dig_timer = 0.0


func is_digging() -> bool:
	return mining_state == MINING_STATE.DIGGING

func _get_my_tool() -> String:
	match vehicle.vehicleType:
		"Komatsu_D65PXI":
			return "dozerblade"
		"Volvo_EC300DL":
			return "digging"
		"Vögele_Super_1603-3i":
			return "paving"
		"cementMixerTruck":
			return "cement"
		_:
			return ""

func _tick_digging(delta: float) -> void:
	if assigned_mine == null or not FactoryManager.factorys.has(assigned_mine):
		clear_mine()
		return
	dig_timer += delta
	while dig_timer >= DIG_CYCLE_SECONDS:
		dig_timer -= DIG_CYCLE_SECONDS
		assigned_mine.mine_resource(int(vehicle.vehicleSpecs.equipment.capacity), MINE_OUTPUT_LIMIT)


func _maybe_start_return_to_base() -> void:
	var current_tile := Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	if current_tile == home_tile:
		return
	returning_to_base = true
	navigate_to_tile(home_tile)


func _handle_route_transfer() -> void:
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	var resource: String = route_data["resource"]
	var cargo_comp: CargoComponent = vehicle.cargo
	if cargo_comp == null and attachments and attachments.get_hitch() and "cargo" in attachments.get_hitch():
		cargo_comp = attachments.get_hitch().cargo
	if cargo_comp == null:
		return
	if route_stage == ROUTE_STAGE.AT_SOURCE:
		var free_vol: float = cargo_comp.transport.cargo_volume_capacity - cargo_comp.cargoVolume
		var amount: int = route_data["source"].withdraw_resource(resource, int(free_vol))
		if amount > 0:
			cargo_comp.load_vehicle(resource, amount)
	elif route_stage == ROUTE_STAGE.AT_DEST:
		var dest = route_data["destination"]
		var to_unload: Array = [resource]
		if route_data.has("construction_type"):
			to_unload = []
			for item in cargo_comp.cargo.keys():
				if dest.required_resources.has(item):
					to_unload.append(item)
		for item in to_unload:
			var amt: float = cargo_comp.cargo.get(item, 0.0)
			if amt > 0:
				cargo_comp.unload_vehicle(item, amt)
				dest.deposit_resource(item, int(amt))


func _find_work_tile(mine: FactoryInstance) -> Vector2i:
	var here := Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	var mine_cells := GridManager.get_footprint_cells(mine.grid_pos, mine.size)
	var best := _nearest_walkable(mine_cells, here)
	if best != Vector2i(-9999, -9999):
		return best
	var ring: Array[Vector2i] = []
	for cell in GridManager.get_footprint_cells(mine.grid_pos - Vector2i.ONE, mine.size + Vector2i(2, 2)):
		if not cell in mine_cells:
			ring.append(cell)
	return _nearest_walkable(ring, here)


func _nearest_walkable(cells: Array[Vector2i], from: Vector2i) -> Vector2i:
	var best := Vector2i(-9999, -9999)
	var best_dist: int = 1 << 60
	for cell in cells:
		if GridManager.astar.is_in_boundsv(cell) and GridManager.astar.is_point_solid(cell):
			continue
		var d: int = (cell - from).length_squared()
		if d < best_dist:
			best_dist = d
			best = cell
	return best


func _transform_into_factory(factory_type: String, grid_pos: Vector2i) -> void:
	var def: Dictionary = FactoryManager.BUILDING_DEFS.get(factory_type, {})
	if not GridManager.can_place_building(grid_pos, def.get("size", Vector2i.ONE)):
		Global.show_popup("Cannot deploy factory: Position %s is blocked!" % grid_pos)
		return
	FactoryManager.create_factory(factory_type, grid_pos)
	if Global.road_layer:
		for cell in GridManager.get_building_stamp(factory_type):
			Global.road_layer.set_cell(grid_pos + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
	VehicleManager.garage.get(vehicle.vehicleType, []).erase(vehicle)
	VehicleManager.remove_vehicle(vehicle.vehicleID)
	vehicle.queue_free()


func mining_to_dict() -> Dictionary:
	if assigned_mine == null: return {}
	return {"mine_pos": assigned_mine.grid_pos, "state": mining_state, "dig_timer": dig_timer}


func mining_from_dict(d: Dictionary) -> void:
	if d.is_empty(): return
	var mine := FactoryManager.get_factory_at(d["mine_pos"])
	if mine == null or mine.factory_type != "mine": return
	if d["state"] == MINING_STATE.DIGGING:
		assigned_mine = mine
		mining_state = MINING_STATE.DIGGING
		dig_timer = d.get("dig_timer", 0.0)
		returning_to_base = false
	else:
		_start_mining(mine)


func _path_length(pts: Array[Vector2]) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total


func _sample_along(pts: Array[Vector2], dist: float) -> Vector2:
	var remaining := dist
	for i in range(pts.size() - 1):
		var seg: float = pts[i].distance_to(pts[i + 1])
		if remaining <= seg:
			return pts[i].lerp(pts[i + 1], remaining / seg) if seg > 0.001 else pts[i]
		remaining -= seg
	return pts[pts.size() - 1]


func _tangent_along(pts: Array[Vector2], dist: float) -> Vector2:
	var a := _sample_along(pts, maxf(dist - 1.0, 0.0))
	var b := _sample_along(pts, minf(dist + 1.0, _path_length(pts)))
	return (b - a).normalized() if a != b else Vector2.RIGHT


func _sample_along_extended(pts: Array[Vector2], dist: float) -> Vector2:
	var path_len := _path_length(pts)
	if dist < 0.0: return pts[0] + _tangent_along(pts, 0.0) * dist
	if dist > path_len: return pts[pts.size() - 1] + _tangent_along(pts, path_len) * (dist - path_len)
	return _sample_along(pts, dist)

func _on_repath_requested(from_pos_m: Vector2) -> void:
	if assigned_route_index < 0:
		return
	var new_path: Array[Vector2] = RouteManager.get_rerouted_path_px(
		from_pos_m, assigned_route_index, is_heading_to_destination()
	)
	if new_path.size() >= 2:
		driver.set_path_px(new_path)
