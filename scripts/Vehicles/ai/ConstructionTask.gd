extends Node
class_name ConstructionTask

enum CONSTRUCTION_STATE { NONE, TO_SITE, WORKING }
enum EXCAVATOR_STATE { IDLE, FIND_PILE, DRIVE_TO_PILE, SWING_TO_PILE, DIGGING, WAIT_FOR_TRUCK, SWING_TO_TRUCK, DUMPING }

const PUSH_DIST_TO_FULL: float = 48.0
const BLADE_ANGLE_MAX: float = 0.35
const SPILL_RATE: float = 0.45
const PILE_DROP_THRESHOLD: float = 0.30

const DIG_DURATION: float = 1.6
const DUMP_DURATION: float = 1.2
const TURRET_SWING_SPEED: float = 2.8
const LOADING_SIDE_OFFSET_PX: float = 52.0
const CARRIER_ARRIVE_DIST_PX: float = 18.0
const EXCAVATOR_SCOOP_VOLUME: float = 2.0

var assigned_site: ConstructionSite = null

var blade_load: float = 0.0
var blade_angle: float = 0.0
var _last_grade_offset: float = 0.0
var _spill_accum: float = 0.0
var _angling_out: bool = false

var ex_state: EXCAVATOR_STATE = EXCAVATOR_STATE.IDLE
var target_pile: Node = null
var target_truck: VehicleBody = null
var bucket_full: bool = false
var ex_timer: float = 0.0
var _target_pile_pos: Vector2 = Vector2.ZERO
var _assigned_carrier: Node2D = null

var controller: VehicleController
var vehicle: VehicleBody
var driver: VehicleDriver
var construction_state: CONSTRUCTION_STATE = CONSTRUCTION_STATE.NONE

func setup(ctrl: VehicleController) -> void:
	controller = ctrl
	vehicle = ctrl.vehicle
	driver = ctrl.driver

func is_working() -> bool:
	return construction_state == CONSTRUCTION_STATE.WORKING

func tick(delta: float) -> void:
	_tick_construction_work(delta)
	

func on_arrived() -> bool:
	if construction_state == CONSTRUCTION_STATE.TO_SITE:
		if assigned_site != null and ConstructionManager.sites.has(assigned_site):
			construction_state = CONSTRUCTION_STATE.WORKING
			assigned_site.register_worker(vehicle)
			var phase: Dictionary = assigned_site.get_current_phase()
			if phase.get("tool", "") == "digging":
				driver.stop()
				ex_state = EXCAVATOR_STATE.FIND_PILE
				return true
			if assigned_site.result.get("is_spline_road", false) and Global.road_network != null:
				var edge_id: int = assigned_site.result["edge_id"]
				if Global.road_network.edges.has(edge_id):
					var curve: Curve2D = Global.road_network.edges[edge_id]["curve"]
					var raw: PackedVector2Array = curve.get_baked_points()
					if raw.size() >= 2:
						var pts: Array[Vector2] = []
						var start_idx: int = 0
						var best_d2: float = INF
						for i in raw.size():
							var d2: float = raw[i].distance_squared_to(vehicle.global_position)
							if d2 < best_d2:
								best_d2 = d2
								start_idx = mini(i + 2, raw.size() - 2)
						for i in range(start_idx, raw.size()):
							pts.append(raw[i])
						if pts.size() >= 2:
							driver.set_path_px(pts)
		else:
			clear_construction_site()
		return true

	if construction_state == CONSTRUCTION_STATE.WORKING:
		var phase: Dictionary = assigned_site.get_current_phase() if assigned_site else {}
		if phase.get("tool", "") == "digging":
			return true
		if assigned_site != null and ConstructionManager.sites.has(assigned_site):
			assigned_site.complete_current_phase()
		clear_construction_site()
		return true

	return false

func assign_construction_site(site: ConstructionSite) -> void:
	controller.clear_route()
	controller.clear_mine()
	clear_construction_site()
	assigned_site = site
	controller.returning_to_base = false
	construction_state = CONSTRUCTION_STATE.TO_SITE
	var target_tile: Vector2i = site.anchor
	if site.result.get("is_spline_road", false) and Global.road_network != null:
		var edge_id: int = site.result["edge_id"]
		if Global.road_network.edges.has(edge_id):
			var start_px: Vector2 = Global.road_network.edges[edge_id]["curve"].sample_baked(0.0)
			target_tile = Vector2i((start_px / Global.TILE_SIZE).floor())
	controller.navigate_to_tile(target_tile)


func clear_construction_site() -> void:
	if assigned_site != null:
		assigned_site.unregister_worker(vehicle)
	blade_load = 0.0
	blade_angle = 0.0
	_last_grade_offset = 0.0
	_spill_accum = 0.0
	_angling_out = false
	ex_state = EXCAVATOR_STATE.IDLE
	driver.max_speed = 100.0
	assigned_site = null
	construction_state = CONSTRUCTION_STATE.NONE


func _tick_construction_work(delta: float) -> void:
	if assigned_site == null or not ConstructionManager.sites.has(assigned_site) or not assigned_site.active_workers.has(vehicle):
		clear_construction_site()
		return

	if not assigned_site.result.get("is_spline_road", false) or Global.road_network == null:
		return

	var edge_id: int = assigned_site.result["edge_id"]
	if not Global.road_network.edges.has(edge_id):
		return

	var phase: Dictionary = assigned_site.get_current_phase()
	var needed_tool: String = phase.get("tool", "")

	if needed_tool == "dozerblade":
		_tick_dozer_grading(delta, edge_id, phase)
	elif needed_tool == "digging":
		_tick_excavator_work(delta, edge_id)
	else:
		var curve: Curve2D = Global.road_network.edges[edge_id]["curve"]
		var offset: float = curve.get_closest_offset(vehicle.global_position)
		var t: float = clampf(offset / maxf(curve.get_baked_length(), 1.0), 0.0, 1.0)
		var stage: int = phase.get("road_stage", RoadNetwork.RoadStage.GRADED_PILES)
		Global.road_network.set_edge_progress(edge_id, offset, stage)
		assigned_site.set_work_progress(t)


func _tick_dozer_grading(delta: float, edge_id: int, phase: Dictionary) -> void:
	var curve: Curve2D = Global.road_network.edges[edge_id]["curve"]
	var offset: float = curve.get_closest_offset(vehicle.global_position)
	var length: float = maxf(curve.get_baked_length(), 1.0)
	var t: float = clampf(offset / length, 0.0, 1.0)

	var dist_moved: float = maxf(offset - _last_grade_offset, 0.0)
	_last_grade_offset = offset
	blade_load = clampf(blade_load + dist_moved / PUSH_DIST_TO_FULL, 0.0, 1.0)
	
	if Global.ground_deformation != null:
		Global.ground_deformation.smooth_area(vehicle.global_position, 2.5, delta * 1.5)
	
	if blade_load >= 0.9:
		_angling_out = true
	elif blade_load <= 0.12:
		_angling_out = false

	var target_angle: float = BLADE_ANGLE_MAX if _angling_out else 0.0
	blade_angle = lerpf(blade_angle, target_angle, clampf(delta * 4.0, 0.0, 1.0))

	if absf(blade_angle) > 0.15 and blade_load > 0.0:
		var shed: float = minf(blade_load, SPILL_RATE * delta)
		blade_load -= shed
		_spill_accum += shed
		if _spill_accum >= PILE_DROP_THRESHOLD:
			_spill_accum = 0.0
			var ahead: Vector2 = curve.sample_baked(minf(offset + 4.0, length))
			var pos: Vector2 = curve.sample_baked(offset)
			var tangent: Vector2 = (ahead - pos).normalized()
			var normal: Vector2 = Vector2(-tangent.y, tangent.x)
			var drop_pos: Vector2 = pos + normal * (RoadNetwork.ROAD_WIDTH_PX * 0.5 + 4.0)
			Global.road_network.spawn_topsoil_pile(edge_id, drop_pos)

	var angle_relief: float = 1.0 - (absf(blade_angle) / BLADE_ANGLE_MAX) * 0.45
	var resistance_load: float = blade_load * angle_relief
	driver.max_speed = lerpf(4.0, 1.35, resistance_load)

	var blade_node := vehicle.get_node_or_null("VehicleSprite/Blade") as Node2D
	if blade_node:
		blade_node.visible = true
		blade_node.rotation = blade_angle
	var mound_node := vehicle.get_node_or_null("VehicleSprite/Blade/DirtMound") as Control
	if mound_node:
		mound_node.visible = blade_load > 0.05
		mound_node.pivot_offset = Vector2(mound_node.size.x * 0.5, mound_node.size.y)
		mound_node.scale = Vector2(lerpf(0.35, 1.0, blade_load), lerpf(0.25, 1.0, blade_load))

	var stage: int = phase.get("road_stage", RoadNetwork.RoadStage.GRADED_PILES)
	Global.road_network.set_edge_progress(edge_id, offset, stage)
	assigned_site.set_work_progress(t)

func _tick_excavator_work(delta: float, edge_id: int) -> void:
	var turret := vehicle.get_node_or_null("VehicleSprite/TurretPivot") as Node2D
	var anim := vehicle.get_node_or_null("VehicleSprite/TurretPivot/UpperHouse") as AnimatedSprite2D

	match ex_state:
		EXCAVATOR_STATE.IDLE, EXCAVATOR_STATE.FIND_PILE:
			target_pile = Global.road_network.get_nearest_pile(edge_id, vehicle.global_position)
			if target_pile == null:
				print("EXCAVATOR: No piles found on edge ", edge_id, " — completing phase")
				ex_state = EXCAVATOR_STATE.IDLE
				assigned_site.complete_current_phase()
				clear_construction_site()
				return
			var p_pos: Vector2 = target_pile.get_meta("world_pos", target_pile.global_position)
			var dist: float = vehicle.global_position.distance_to(p_pos)
			if dist > 48.0:
				var stop_pos: Vector2 = p_pos + (vehicle.global_position - p_pos).normalized() * 36.0
				var pts: Array[Vector2] = [vehicle.global_position, stop_pos]
				driver.set_path_px(pts)
				ex_state = EXCAVATOR_STATE.DRIVE_TO_PILE
			else:
				driver.stop()
				ex_state = EXCAVATOR_STATE.SWING_TO_PILE
			if _assigned_carrier == null or not is_instance_valid(_assigned_carrier):
				_assigned_carrier = find_available_bulk_carrier()
			send_carrier_to_loading_spot(_assigned_carrier)

		EXCAVATOR_STATE.DRIVE_TO_PILE:
			if driver.state == VehicleDriver.State.ARRIVED or driver.state == VehicleDriver.State.IDLE:
				ex_state = EXCAVATOR_STATE.SWING_TO_PILE
			if _assigned_carrier == null or not is_instance_valid(_assigned_carrier):
				_assigned_carrier = find_available_bulk_carrier()
			send_carrier_to_loading_spot(_assigned_carrier)

		EXCAVATOR_STATE.SWING_TO_PILE:
			if not is_instance_valid(target_pile):
				ex_state = EXCAVATOR_STATE.FIND_PILE
				return
			var p_pos: Vector2 = target_pile.get_meta("world_pos", target_pile.global_position)
			if _swing_turret_toward(turret, p_pos, delta):
				ex_timer = 0.0
				if anim:
					anim.play("dig")
				ex_state = EXCAVATOR_STATE.DIGGING

		EXCAVATOR_STATE.DIGGING:
			ex_timer += delta
			if ex_timer >= DIG_DURATION:
				Global.road_network.remove_pile(edge_id, target_pile)
				target_pile = null
				bucket_full = true
				if anim:
					anim.play("dig")
				ex_state = EXCAVATOR_STATE.WAIT_FOR_TRUCK

		EXCAVATOR_STATE.WAIT_FOR_TRUCK:
			if _assigned_carrier == null or not is_instance_valid(_assigned_carrier):
				_assigned_carrier = find_available_bulk_carrier()
				if _assigned_carrier != null:
					send_carrier_to_loading_spot(_assigned_carrier)
				return

			if not is_carrier_in_position(_assigned_carrier):
				send_carrier_to_loading_spot(_assigned_carrier)
				return

			ex_state = EXCAVATOR_STATE.SWING_TO_TRUCK

		EXCAVATOR_STATE.SWING_TO_TRUCK:
			if _assigned_carrier == null or not is_instance_valid(_assigned_carrier):
				ex_state = EXCAVATOR_STATE.WAIT_FOR_TRUCK
				return
			if _swing_turret_toward(turret, _assigned_carrier.global_position, delta):
				ex_timer = 0.0
				if anim:
					anim.play("dig")
				ex_state = EXCAVATOR_STATE.DUMPING

		EXCAVATOR_STATE.DUMPING:
			ex_timer += delta
			if ex_timer >= DUMP_DURATION:
				if is_instance_valid(_assigned_carrier):
					transfer_scoop_to_carrier(_assigned_carrier, "topsoil")
					var specs: VehicleData = VehicleManager.getVehicleProperties(_assigned_carrier.vehicleType)
					if specs != null and specs.transport != null and _assigned_carrier.cargo.cargoVolume >= float(specs.transport.cargo_volume_capacity):
						_assigned_carrier = null
				bucket_full = false
				if anim:
					anim.play("dig")
				ex_state = EXCAVATOR_STATE.FIND_PILE

func _swing_turret_toward(turret: Node2D, world_target: Vector2, delta: float) -> bool:
	if turret == null:
		return true
	var desired: float = (world_target - turret.global_position).angle() - vehicle.global_rotation
	var diff: float = wrapf(desired - turret.rotation, -PI, PI)
	var step: float = TURRET_SWING_SPEED * delta
	if absf(diff) <= step:
		turret.rotation = desired
		return true
	turret.rotation += signf(diff) * step
	return false

func _find_nearby_dump_truck(origin: Vector2, max_dist: float) -> VehicleBody:
	var best: VehicleBody = null
	var best_d2: float = max_dist * max_dist
	for type_key in ["liebherr_ta230_lintronic", "ford_7810", "valtra_s416"]:
		for v in VehicleManager.garage.get(type_key, []):
			if not is_instance_valid(v) or not (v is VehicleBody):
				continue
			var d2: float = v.global_position.distance_squared_to(origin)
			if d2 <= best_d2:
				best_d2 = d2
				best = v
	return best

func _dispatch_idle_truck(to_pos: Vector2) -> VehicleBody:
	var best: VehicleBody = null
	var best_d2: float = INF
	for type_key in ["liebherr_ta230_lintronic", "ford_7810", "valtra_s416"]:
		for v in VehicleManager.garage.get(type_key, []):
			if not is_instance_valid(v) or not (v is VehicleBody) or v.movement == null:
				continue
			if v.movement.assigned_route_index != -1 or v.movement.assigned_site != null:
				continue
			var d2: float = v.global_position.distance_squared_to(to_pos)
			if d2 < best_d2:
				best_d2 = d2
				best = v
	if best != null:
		var stop_tile := Vector2i(((to_pos + Vector2(36, 0)) / Global.TILE_SIZE).floor())
		best.movement.navigate_to_tile(stop_tile)
	return best

func get_loading_spot() -> Vector2:
	var side_offset := Vector2(0.0, LOADING_SIDE_OFFSET_PX).rotated(vehicle.global_rotation)
	return vehicle.global_position + side_offset

func find_available_bulk_carrier() -> Node2D:
	for vehicle_type in VehicleManager.garage:
		for v in VehicleManager.garage[vehicle_type]:
			if not is_instance_valid(v) or v == vehicle:
				continue
			if v.get("cargo") == null:
				continue
			var specs: VehicleData = VehicleManager.getVehicleProperties(v.vehicleType)
			if specs == null or specs.transport == null:
				continue
			# Must be a bulk carrier with remaining space
			if v.cargo.cargoVolume < float(specs.transport.cargo_volume_capacity):
				return v
	return null

func send_carrier_to_loading_spot(carrier: Node2D) -> void:
	if carrier == null or not is_instance_valid(carrier):
		return
	var m = carrier.get("movement")
	if m == null or m.driver == null:
		return
	var spot: Vector2 = get_loading_spot()
	if carrier.global_position.distance_to(spot) > CARRIER_ARRIVE_DIST_PX:
		var pts: Array[Vector2] = [carrier.global_position, spot]
		m.driver.set_path_px(pts)

func is_carrier_in_position(carrier: Node2D) -> bool:
	if carrier == null or not is_instance_valid(carrier):
		return false
	return carrier.global_position.distance_to(get_loading_spot()) <= CARRIER_ARRIVE_DIST_PX

func transfer_scoop_to_carrier(carrier: Node2D, fill_type: String = "topsoil") -> bool:
	if carrier == null or not is_instance_valid(carrier) or carrier.get("cargo") == null:
		return false
	var specs: VehicleData = VehicleManager.getVehicleProperties(carrier.vehicleType)
	if specs == null or specs.transport == null:
		return false
	var cap: float = float(specs.transport.cargo_volume_capacity)
	var current: float = float(carrier.cargo.cargoVolume)
	if current >= cap:
		return false
	var added: float = minf(EXCAVATOR_SCOOP_VOLUME, cap - current)
	var cargo_props: Dictionary = Global.getCargoProperties(fill_type)
	var density: float = float(cargo_props.get("Weight", 1.0))

	carrier.cargo.cargo[fill_type] = carrier.cargo.cargo.get(fill_type, 0.0) + added
	carrier.cargo.cargoVolume = current + added
	carrier.cargo.cargoWeight += added * density
	carrier.cargo.cargo_changed.emit()
	return true
