extends Node
class_name PathMovementComponent

const ON_ROAD_ARRIVAL_RADIUS: float = 12.0
const OFFROAD_ARRIVAL_RADIUS: float = 32.0
const SHIFT_DURATION: float = 0.5
const GEAR_SHIFT_SPEED_THRESHOLD: float = 4.0

var vehicle: VehicleBody
var drivetrain: DrivetrainComponent
var attachments: AttachmentComponent
var pathfinding: VehicleDimensions
var mobility: VehicleMobility

var front_left_wheel: Node2D
var front_rigth_wheel: Node2D
var pathDebugLine: Line2D

var home_tile: Vector2i = Vector2i.ZERO
var has_home_tile: bool = false
var returning_to_base: bool = false

var max_steer_angle_deg: float = 35.0
var steer_speed: float = 5.0
var current_steer_angle: float = 0.0
var current_speed: float = 0.0
var desired_reversing := false
var is_reversing := false
var is_shifting := false
var shift_timer: float = 0.0
var prev_articulation: float = 0.0
var lookahead_distance: float = 48.0
var on_road_lookahead_distance: float = 14.0
var trailer_reverse_baseline: float = 0.0

const APPROACH_CREEP_SPEED: float = 15.0

var current_path: Array[Vector2] = []
var path_index: int = 0
var assigned_route_index: int = -1
var targetTile: Vector2i
var firstLocationTile: Vector2i
var secondLocationTile: Vector2i
var target_deploy_cell: Vector2i = Vector2i(-9999, -9999)
var target_deploy_factory_type: String = ""

enum ROUTE_STAGE {NONE, TO_SOURCE, AT_SOURCE, TO_DEST, AT_DEST}
var route_stage: ROUTE_STAGE = ROUTE_STAGE.NONE
var route_waiting: bool = false
var route_wait_timer: float = 0.0
const ROUTE_DOCK_WAIT_DURATION: float = 5.0


enum MINING_STATE {NONE, TO_MINE, DIGGING}
var mining_state: MINING_STATE = MINING_STATE.NONE
var assigned_mine: FactoryInstance = null
var dig_timer: float = 0.0
const DIG_CYCLE_SECONDS: float = 10.0
const MINE_OUTPUT_LIMIT: int = 500

enum PATHPHASE {NONE, TO_CORRIDOR, TO_STAGING}
var path_phase: PATHPHASE = PATHPHASE.NONE
var _pending_path_key: String = ""
var _pending_path_data: Dictionary = {}
var _stage_brake_latched: bool = false

var docking_active: bool = false
var docking_points: Array[Vector2] = []
var dock_distance: float = 0.0
var docking_direction: int = 1  
const DOCK_SPEED: float = 20
const HITCH_OFFSET: float = 24
var dock_hitch_gap: float = HITCH_OFFSET

const DOCK_POS_TOLETANCE: float = 6.0
const DOCK_ANGLE_TOLERANCE: float = deg_to_rad(8.0)

func setup(t_vehicle: VehicleBody, t_pathfinding: VehicleDimensions, t_mobility: VehicleMobility, t_drivetrain: DrivetrainComponent, t_attachments: AttachmentComponent, t_left_wheel: Node2D, t_right_wheel: Node2D, t_debug_line: Line2D) -> void:
	vehicle = t_vehicle
	pathfinding = t_pathfinding
	mobility = t_mobility
	drivetrain = t_drivetrain
	attachments = t_attachments
	front_left_wheel = t_left_wheel
	front_rigth_wheel = t_right_wheel
	pathDebugLine = t_debug_line

func _is_on_road() -> bool:
	return _is_tile_on_road(vehicle.global_position)

func _is_tile_on_road(world_pos: Vector2) -> bool:
	var tile: Vector2i = Vector2i((world_pos / Global.TILE_SIZE).floor())
	return GridManager.astar.get_point_weight_scale(tile) <= GridManager.ROAD_WEIGHT_THRESHOLD

func _arrival_radius_for(pos: Vector2) -> float:
	return ON_ROAD_ARRIVAL_RADIUS if _is_tile_on_road(pos) else OFFROAD_ARRIVAL_RADIUS

func _waypoint_pass_direction(i: int) -> Vector2:
	if i + 1 < current_path.size():
		return (current_path[i + 1] - current_path[i]).normalized()
	elif i > 0:
		return (current_path[i] - current_path[i - 1]).normalized()
	return Vector2.ZERO

func _has_crossed_waypoint(i: int) -> bool:
	var pass_dir: Vector2 = _waypoint_pass_direction(i)
	if pass_dir == Vector2.ZERO:
		return false
	return (vehicle.global_position - current_path[i]).dot(pass_dir) >= 0.0

func start_docking_job(factory: FactoryInstance, purpose: String) -> bool:
	var can_go_offroad: bool = float(mobility.offroad_capability) > 0.6
	var best_key: String = ""
	var best_data: Dictionary = {}
	var best_dist: float = INF

	for key in factory.paths.keys():
		if not key.begins_with(purpose):
			continue
		var data: Dictionary = factory.paths[key]
		if not can_go_offroad and not data.get("reachable", false):
			continue
		var corridor_tile: Vector2i = RouteManager._corridor_tile_for_path_data(data)
		var dist: float = vehicle.global_position.distance_to(Vector2(corridor_tile) * Global.TILE_SIZE)
		if dist < best_dist:
			best_dist = dist
			best_key = key
			best_data = data
	
	print(best_key)
	
	if best_key == "":
		Global.show_popup("Cannot reach destination")
		return false

	_pending_path_key = best_key
	_pending_path_data = best_data
	path_phase = PATHPHASE.TO_CORRIDOR
	navigate_to_tile(Vector2i(best_data["corridor_tile"]))
	return true


func _advance_path_index() -> void:
	var advanced := false
	var max_index: int = current_path.size() - 1 if path_phase == PATHPHASE.TO_STAGING else current_path.size()
	while path_index < max_index:
		var wp: Vector2 = current_path[path_index]
		var dist: float = vehicle.global_position.distance_to(wp)
		var radius: float = _arrival_radius_for(wp)

		if dist <= radius or _has_crossed_waypoint(path_index):
			path_index += 1
			advanced = true
			continue

		break

	if advanced:
		update_debug_path_line()

func _get_lookahead_target() -> Vector2:
	var last_index: int = current_path.size() - 1
	if last_index < 0:
		return vehicle.global_position
	if path_index > last_index:
		return current_path[last_index]

	var effective_lookahead: float = on_road_lookahead_distance if _is_on_road() else lookahead_distance
	var remaining: float = effective_lookahead
	var from_pos: Vector2 = vehicle.global_position
	for idx in range(path_index, current_path.size()):
		var wp: Vector2 = current_path[idx]
		var seg_len: float = from_pos.distance_to(wp)
		if seg_len >= remaining:
			if seg_len <= 0.001:
				return wp
			return from_pos.lerp(wp, remaining / seg_len)
		remaining -= seg_len
		from_pos = wp

	return current_path[last_index]

func tick(delta: float) -> void:
	if route_waiting:
		_tick_route_wait(delta)
		return
	if docking_active:
		_tick_docking(delta)
		return
	if mining_state == MINING_STATE.DIGGING:
		_tick_digging(delta)
		return
	if assigned_route_index == -1 and assigned_mine == null and not returning_to_base and current_path.is_empty() and path_phase == PATHPHASE.NONE and has_home_tile:
		_maybe_start_return_to_base()
	if path_phase == PATHPHASE.TO_STAGING:
		if _ready_for_dock_handoff():
			docking_points = (_pending_path_data["points"] as Array[Vector2]).duplicate()
			dock_distance = 0.0
			docking_direction = 1
			docking_active = true
			path_phase = PATHPHASE.NONE
			_stage_brake_latched = false
			var dock_hitch = attachments.get_hitch() if attachments else null
			if dock_hitch != null and dock_hitch.is_coupled:
				dock_hitch_gap = vehicle.global_position.distance_to((dock_hitch as Node2D).global_position)
				dock_hitch.set_physics_process(false)
			return
		elif _stage_brake_latched and abs(current_speed) <= DOCK_HANDOFF_SPEED_THRESHOLD:
			var target_pos: Vector2 = _pending_path_data["points"][0]
			var to_target: Vector2 = target_pos - vehicle.global_position
			if to_target.length() > 0.5:
				vehicle.global_position += to_target.normalized() * min(20.0 * delta, to_target.length())
			return
 
	if not current_path.is_empty() and drivetrain.fuel > 0 and not vehicle.parked:
		_advance_path_index()

	if current_path.is_empty() or path_index >= current_path.size() or drivetrain.fuel <= 0 or vehicle.parked:
		current_speed = move_toward(current_speed, 0.0, drivetrain.get_braking_rate() * delta)
		vehicle.velocity = Vector2.RIGHT.rotated(vehicle.rotation) * current_speed * Global.speed_tier
		vehicle.move_and_slide()
		if vehicle.articulation:
			vehicle.articulation.tick(delta, 0.0)
		if not current_path.is_empty() and path_index >= current_path.size() and path_phase != PATHPHASE.TO_STAGING:
			current_path.clear()
			handelArival()
		return
	
	var target_pos: Vector2 = _get_lookahead_target()
	var local_target: Vector2 = vehicle.to_local(target_pos)
	var desired_angle: float = local_target.angle()
	var max_steer_rad: float = deg_to_rad(max_steer_angle_deg)
	
	var can_reverse: bool = not Global.is_excavator(vehicle.vehicleType)
	if not can_reverse:
		desired_reversing = false
		is_reversing = false
		is_shifting = false

		if local_target.length() > 2.0:
			var max_turn: float = deg_to_rad(90.0) * delta
			vehicle.rotation += clampf(desired_angle, -max_turn, max_turn)

		var align: float = clampf(1.0 - abs(desired_angle) / deg_to_rad(60.0), 0.0, 1.0)
		var target_speed: float = drivetrain.get_calculated_speed() * align
		var rate: float = drivetrain.get_acceleration_rate() if target_speed > current_speed else drivetrain.get_braking_rate()
		current_speed = move_toward(current_speed, target_speed, rate * delta)

		vehicle.velocity = Vector2.RIGHT.rotated(vehicle.rotation) * current_speed * Global.speed_tier
		vehicle.move_and_slide()
		return
	
	var reverse_threshold_high: float = deg_to_rad(105.0)
	var reverse_threshold_low: float = deg_to_rad(75.0)

	if path_phase == PATHPHASE.TO_STAGING:
		desired_reversing = _pending_path_data.get("reverse_in", false)
	else:
		if can_reverse:
			if not desired_reversing and abs(desired_angle) > reverse_threshold_high:
				desired_reversing = true
			elif desired_reversing and abs(desired_angle) < reverse_threshold_low:
				desired_reversing = false

	var shifting_gears: bool = is_shifting or (desired_reversing != is_reversing)

	if is_shifting:
		current_speed = move_toward(current_speed, 0.0, drivetrain.get_braking_rate() * delta)
		shift_timer += delta
		if shift_timer >= SHIFT_DURATION:
			is_reversing = desired_reversing
			is_shifting = false
			shift_timer = 0.0
			shifting_gears = false
			var shift_hitch = attachments.get_hitch() if attachments else null
			if is_reversing and shift_hitch != null and shift_hitch.is_coupled:
				trailer_reverse_baseline = 0.0
				prev_articulation = wrapf(vehicle.rotation - (shift_hitch as CharacterBody2D).rotation - trailer_reverse_baseline, -PI, PI)
	elif desired_reversing != is_reversing:
		current_speed = move_toward(current_speed, 0.0, drivetrain.get_braking_rate() * delta)
		if abs(current_speed) <= GEAR_SHIFT_SPEED_THRESHOLD:
			var aligned: bool = attachments.trailer_aligned_enough() if attachments else true
			if desired_reversing and not aligned:
				current_speed = move_toward(current_speed, 30.0, drivetrain.get_acceleration_rate() * delta)
				current_steer_angle = move_toward(current_steer_angle, 0.0, steer_speed * delta)
			else:
				is_shifting = true
				shift_timer = 0.0
				current_speed = 0.0

	if is_reversing:
		desired_angle = wrapf(desired_angle + PI, -PI, PI)

	var target_steer: float = clamp(desired_angle, -max_steer_rad, max_steer_rad)

	var hitched_trailer = attachments.get_hitch() if attachments else null
	var has_coupled_trailer: bool = hitched_trailer != null and hitched_trailer.is_coupled


	if path_phase == PATHPHASE.TO_STAGING:
		target_steer = 0.0
	elif is_reversing and has_coupled_trailer:
		var trailer_node: CharacterBody2D = hitched_trailer as CharacterBody2D
		var trailer_local_target: Vector2 = trailer_node.to_local(target_pos)
		var trailer_heading_error: float = 0.0
		if trailer_local_target.x < 0.0:
			trailer_heading_error = wrapf(trailer_local_target.angle() + PI, -PI, PI)
		var max_articulation_cmd: float = deg_to_rad(40.0)
		var target_articulation: float = clamp(-trailer_heading_error * 0.6, -max_articulation_cmd, max_articulation_cmd)
		var current_articulation: float = wrapf(vehicle.rotation - trailer_node.rotation - trailer_reverse_baseline, -PI, PI)
		var articulation_rate: float = wrapf(current_articulation - prev_articulation, -PI, PI) / delta

		prev_articulation = current_articulation
		var articulation_error: float = wrapf(target_articulation - current_articulation, -PI, PI)
		var counter_steer: float = -(articulation_error * 2.5) + (articulation_rate * 0.3)
		target_steer = clamp(counter_steer, -max_steer_rad, max_steer_rad)
	elif has_coupled_trailer:
		target_steer = clamp(desired_angle, -max_steer_rad, max_steer_rad)

	var effective_steer_speed: float = steer_speed
	if is_reversing and not has_coupled_trailer:
		effective_steer_speed = steer_speed * 0.4
	elif has_coupled_trailer and not is_reversing:
		var trailer_node2: CharacterBody2D = hitched_trailer as CharacterBody2D
		var swing_severity: float = clamp(abs(wrapf(vehicle.rotation - trailer_node2.rotation, -PI, PI)) / deg_to_rad(85.0), 0.0, 1.0)
		effective_steer_speed = lerp(steer_speed, steer_speed * 0.35, swing_severity)
	current_steer_angle = move_toward(current_steer_angle, target_steer, effective_steer_speed * delta)

	if front_left_wheel:
		front_left_wheel.rotation = current_steer_angle
	if front_rigth_wheel:
		front_rigth_wheel.rotation = current_steer_angle
	
	if vehicle.articulation:
		vehicle.articulation.tick(delta, current_steer_angle / max_steer_rad)
	
	if not shifting_gears:
		var target_max_speed: float = drivetrain.get_calculated_speed()
		if is_reversing:
			target_max_speed *= 0.5

		var steer_ratio: float = abs(target_steer) / max_steer_rad
		var corner_speed_factor: float = lerp(1.0, 0.35, clamp(steer_ratio, 0.0, 1.0))
		target_max_speed *= corner_speed_factor

		var corner_braking_mult: float = 1.0

		if not is_reversing and path_index + 1 < current_path.size():
			const CORNER_SCAN_WAYPOINTS: int = 8
			var scan_prev_pos: Vector2 = vehicle.global_position
			var cumulative_dist: float = 0.0
			var tightest_corner_target_speed: float = target_max_speed
			var tightest_corner_severity: float = 0.0
			var tightest_corner_dist: float = 0.0

			var scan_end: int = min(path_index + CORNER_SCAN_WAYPOINTS, current_path.size() - 1)
			for c in range(path_index, scan_end):
				var corner_pos: Vector2 = current_path[c]
				cumulative_dist += scan_prev_pos.distance_to(corner_pos)
				scan_prev_pos = corner_pos

				var incoming_dir: Vector2 = corner_pos - (current_path[c - 1] if c > path_index else vehicle.global_position)
				var outgoing_dir: Vector2 = current_path[c + 1] - corner_pos
				if incoming_dir.length() > 0.01 and outgoing_dir.length() > 0.01:
					var turn_angle: float = abs(incoming_dir.normalized().angle_to(outgoing_dir.normalized()))
					var turn_severity: float = clamp(turn_angle / deg_to_rad(90.0), 0.0, 1.0)
					var this_corner_speed: float = lerp(target_max_speed, target_max_speed * 0.3, turn_severity)
					if this_corner_speed < tightest_corner_target_speed:
						tightest_corner_target_speed = this_corner_speed
						tightest_corner_severity = turn_severity
						tightest_corner_dist = cumulative_dist

			if tightest_corner_severity > 0.0:
				const CORNER_BRAKING_BOOST: float = 2.0
				const MIN_BRAKING_LEAD_DISTANCE: float = ON_ROAD_ARRIVAL_RADIUS * 4
				const BRAKING_SAFETY_MARGIN: float = 3.0
				corner_braking_mult = lerp(1.0, CORNER_BRAKING_BOOST, tightest_corner_severity)
				var braking_distance: float = max((max(current_speed * current_speed - tightest_corner_target_speed * tightest_corner_target_speed, 0.0) / (2.0 * drivetrain.get_braking_rate())) * BRAKING_SAFETY_MARGIN, MIN_BRAKING_LEAD_DISTANCE * tightest_corner_severity)
				if tightest_corner_dist <= braking_distance:
					target_max_speed = min(target_max_speed, tightest_corner_target_speed)

		if path_phase == PATHPHASE.TO_STAGING and not current_path.is_empty():
			var stage_target: Vector2 = current_path[current_path.size() - 1]
			var dist_to_stage: float = vehicle.global_position.distance_to(stage_target)
			var stage_braking_distance: float = ((current_speed * current_speed) / (2.0 * drivetrain.get_braking_rate())) * 1.05
			var crossed_stage: bool = _has_crossed_waypoint(current_path.size() - 1)
			if not _stage_brake_latched and (dist_to_stage <= stage_braking_distance or crossed_stage):
				_stage_brake_latched = true
			if _stage_brake_latched:
				target_max_speed = 0.0
		
		var approaching_dock: bool = (path_phase == PATHPHASE.TO_CORRIDOR) or (path_phase == PATHPHASE.NONE and assigned_route_index != -1 and not route_waiting and not docking_active)
		if approaching_dock and not current_path.is_empty():
			var final_wp: Vector2 = current_path[current_path.size() - 1]
			var dist_to_final: float = vehicle.global_position.distance_to(final_wp)
			var final_arrival_radius: float = _arrival_radius_for(final_wp)
			var approach_braking_distance: float = (current_speed * current_speed) / (2.0 * drivetrain.get_braking_rate()) + final_arrival_radius
			if dist_to_final <= approach_braking_distance:
				if path_index >= current_path.size() - 1:
					target_max_speed = 0.0
				else:
					target_max_speed = minf(target_max_speed, APPROACH_CREEP_SPEED)

		var rate: float = drivetrain.get_acceleration_rate() if target_max_speed > current_speed else drivetrain.get_braking_rate() * corner_braking_mult
		current_speed = move_toward(current_speed, target_max_speed, rate * delta)

	var speed_direction: float = -1.0 if is_reversing else 1.0
	vehicle.velocity = Vector2.RIGHT.rotated(vehicle.rotation) * (current_speed * speed_direction) * Global.speed_tier
	vehicle.move_and_slide()
	
	if abs(current_steer_angle) > 0.001:
		var wheel_base: float = pathfinding.wheelbase_pixel
		var angular_velocity: float = (current_speed / wheel_base) * tan(current_steer_angle) * speed_direction
		vehicle.rotation += angular_velocity * delta

func handelArival() -> void:
	if target_deploy_cell != Vector2i(-9999, -9999) and target_deploy_factory_type != "":
		_transform_into_factory(target_deploy_factory_type, target_deploy_cell)
		target_deploy_cell = Vector2i(-9999, -9999)
		target_deploy_factory_type = ""
		return
	if mining_state == MINING_STATE.TO_MINE:
		mining_state = MINING_STATE.DIGGING
		dig_timer = 0.0
		return
	if path_phase == PATHPHASE.TO_CORRIDOR:
		_begin_staging(_pending_path_data)
		return
	if assigned_route_index != -1:
		_handel_route_arrival()
		return
	if returning_to_base:
		returning_to_base = false
		current_speed = 0.0
		return
	if targetTile == firstLocationTile:
		targetTile = secondLocationTile
	elif targetTile == secondLocationTile:
		targetTile = firstLocationTile
	else:
		print("Error: something wrong with nav coords")
	navigate_to_tile(targetTile)

func _maybe_start_return_to_base() -> void:
	var current_tile: Vector2i = Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	if current_tile == home_tile:
		return
	returning_to_base = true
	navigate_to_tile(home_tile)

func _handel_route_arrival() -> void:
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	if route_stage == ROUTE_STAGE.TO_DEST:
		var unload_dock: Dictionary = route_data["unload_dock"]
		if unload_dock.is_empty():
			_arrive_no_dock(ROUTE_STAGE.AT_DEST)
		else:
			_route_dock_at(unload_dock)
	elif route_stage == ROUTE_STAGE.TO_SOURCE:
		var load_dock: Dictionary = route_data.get("load_dock", {})
		if load_dock.is_empty():
			_arrive_no_dock(ROUTE_STAGE.AT_SOURCE)
		else:
			_route_dock_at(load_dock)

func _route_dock_at(dock_data: Dictionary) -> void:
	if dock_data.is_empty():
		push_error("Route " + str(assigned_route_index) + " has no dock data for stage " + str(route_stage))
		path_phase = PATHPHASE.NONE
		return
	_begin_staging(dock_data)

func _begin_staging(dock_data: Dictionary) -> void:
	_pending_path_data = dock_data
	path_phase = PATHPHASE.TO_STAGING
	var stage_point: Vector2 = dock_data["points"][0]
	var tangent: Vector2 = dock_data["start_tangent"]
	var reverse_in: bool = dock_data.get("reverse_in", false)

	var along: float = minf((vehicle.global_position - stage_point).dot(tangent), 0.0)
	vehicle.global_position = stage_point + tangent * along

	current_path = [stage_point - tangent * 40.0, stage_point]
	path_index = 0
	vehicle.rotation = tangent.angle() + (PI if reverse_in else 0.0)
	is_reversing = reverse_in
	desired_reversing = reverse_in
	is_shifting = false
	shift_timer = 0.0
	current_steer_angle = 0.0
	_stage_brake_latched = false
	current_speed = 0.0

	var hitch = attachments.get_hitch() if attachments else null
	if hitch != null and hitch.is_coupled:
		var tow_point_node = hitch.get_node_or_null("TowPoint")
		var tow_offset: Vector2 = tow_point_node.position if tow_point_node else Vector2(-20, 0)
		hitch.rotation = vehicle.rotation
		hitch.global_position = hitch.hitch_marker.global_position - tow_offset.rotated(vehicle.rotation)
		trailer_reverse_baseline = 0.0
		prev_articulation = 0.0
	update_debug_path_line()

func _start_middle_leg(forward: bool) -> void:
	route_stage = ROUTE_STAGE.TO_DEST if forward else ROUTE_STAGE.TO_SOURCE
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	var can_go_offroad: bool = float(mobility.offroad_capability) > 0.6
	var middle_path: Array = route_data.get("Onroad_route", []) if not can_go_offroad else route_data.get("Offroad_route", [])
	if can_go_offroad and middle_path.is_empty():
		middle_path = route_data.get("Offroad_route", [])
	current_path.clear()
	if forward:
		for p in middle_path:
			current_path.append(p)
	else:
		for i in range(middle_path.size() - 1, -1, -1):
			current_path.append(middle_path[i])
	path_index = 0
	update_debug_path_line()

func assign_route(route_index: int) -> void:
	clear_route()
	is_shifting = false
	shift_timer = 0.0
	assigned_route_index = route_index
	returning_to_base = false
	if route_index == -1:
		return
	clear_mine()
	var route_data: Dictionary = RouteManager.routes[route_index]
	var dock_data: Dictionary = route_data.get("load_dock", {})
	if dock_data.is_empty():
		RouteManager.mark_dirty()
		route_data = RouteManager.routes[route_index]
		dock_data = route_data.get("load_dock", {})
	route_stage = ROUTE_STAGE.TO_SOURCE
	if dock_data.is_empty():
		path_phase = PATHPHASE.NONE
		navigate_to_tile(route_data["source"].grid_pos)
	else:
		_pending_path_data = dock_data
		path_phase = PATHPHASE.TO_CORRIDOR
		navigate_to_tile(Vector2(dock_data["corridor_tile"]))

func _arrive_no_dock(stage: ROUTE_STAGE) -> void:
	current_speed = 0.0
	route_stage = stage
	route_waiting = true
	route_wait_timer = 0.0

func is_heading_to_destination() -> bool:
	return assigned_route_index != -1 and (route_stage == ROUTE_STAGE.TO_DEST or route_stage == ROUTE_STAGE.AT_DEST)

func clear_route() -> void:
	var hitch = attachments.get_hitch() if attachments else null
	if hitch != null:
		hitch.set_physics_process(true)
	assigned_route_index = -1
	route_stage = ROUTE_STAGE.NONE
	route_waiting = false
	route_wait_timer = 0.0
	docking_active = false
	docking_direction = 1
	docking_points.clear()
	dock_distance = 0.0
	_pending_path_data = {}
	path_phase = PATHPHASE.NONE
	current_path.clear()
	path_index = 0
	_stage_brake_latched = false

func navigate_to_tile(destination_tile: Vector2i) -> void:
	targetTile = destination_tile
	var current_tile: Vector2i = Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	var offroad_capability: float = float(mobility.offroad_capability)
	var can_go_offroad: bool = offroad_capability > 0.6
	if can_go_offroad:
		current_path.assign(GridManager.get_point_path_open_ends(current_tile, destination_tile))
	else:
		current_path = _get_road_only_path(current_tile, destination_tile)
		if current_path.is_empty():
			current_path.assign(GridManager.get_point_path_open_ends(current_tile, destination_tile))
	current_path = RouteManager.smooth_path_corners(current_path, RouteManager.ON_ROAD_CHAMFER_DISTANCE)
	path_index = 0
	update_debug_path_line()

func _get_road_only_path(start: Vector2i, end: Vector2i) -> Array[Vector2]:
	var temp_path: Array[Vector2] = []
	var raw_points = GridManager.get_id_path_open_ends(start, end)
	if raw_points.is_empty():
		return temp_path
	for id in raw_points:
		if GridManager.astar.get_point_weight_scale(id) <= GridManager.ROAD_WEIGHT_THRESHOLD:
			temp_path.append(GridManager.astar.get_point_position(id))
		else:
			Global.show_popup("No road path available")
			return []
	return temp_path

func update_debug_path_line() -> void:
	if not pathDebugLine:
		return
	pathDebugLine.clear_points()
	if current_path.is_empty() or path_index >= current_path.size():
		return
	pathDebugLine.add_point(vehicle.global_position)
	for i in range(path_index, current_path.size()):
		pathDebugLine.add_point(current_path[i])

const DOCK_HANDOFF_SPEED_THRESHOLD: float = 2.0

func _ready_for_dock_handoff() -> bool:
	if _pending_path_data.is_empty():
		return false
	var target_pos: Vector2 = _pending_path_data["points"][0]
	var pos_ok: bool = vehicle.global_position.distance_to(target_pos) <= DOCK_POS_TOLETANCE
	var stopped: bool = abs(current_speed) <= DOCK_HANDOFF_SPEED_THRESHOLD
	return pos_ok and stopped

func _tick_docking(delta: float) -> void:
	var reverse_in: bool = _pending_path_data.get("reverse_in", true)
	var path_len: float = _path_length(docking_points)
	dock_distance = clamp(dock_distance + DOCK_SPEED * delta * docking_direction, 0.0, path_len)
	var vehicle_pos: Vector2 = _sample_along(docking_points, dock_distance)
	var vehicle_tangent: Vector2 = _tangent_along(docking_points, dock_distance)
	vehicle.global_position = vehicle_pos
	vehicle.rotation = vehicle_tangent.angle() + (PI if reverse_in else 0.0)
	
	if vehicle.articulation:
		var rl: float = vehicle.articulation.rear_length
		var rear_dist: float = dock_distance + (rl if reverse_in else -rl)
		var rear_tangenet: Vector2 = _tangent_along(docking_points, clampf(rear_dist, 0.0, path_len))
		vehicle.articulation.set_rear_heading(rear_tangenet.angle() + (PI if reverse_in else 0.0))
	
	var hitched = attachments.get_hitch() if attachments else null
	if hitched != null and hitched.is_coupled:
		var trailer_dist: float = dock_distance + (dock_hitch_gap if reverse_in else -dock_hitch_gap)
		var trailer_tangent: Vector2 = _tangent_along(docking_points, clampf(trailer_dist, 0.0, path_len))
		(hitched as Node2D).global_position = _sample_along_extended(docking_points, trailer_dist)
		(hitched as Node2D).rotation = trailer_tangent.angle() + (PI if reverse_in else 0.0)
	
	var finished: bool = (docking_direction > 0 and dock_distance >= path_len) or (docking_direction < 0 and dock_distance <= 0.0)
	if finished:
		docking_active = false
		var dock_hitch = attachments.get_hitch() if attachments else null
		if dock_hitch != null:
			dock_hitch.set_physics_process(true)
		_on_dock_leg_complete()

func _on_dock_leg_complete() -> void:
	if docking_direction > 0:
		if assigned_route_index != -1:
			route_stage = ROUTE_STAGE.AT_SOURCE if route_stage == ROUTE_STAGE.TO_SOURCE else ROUTE_STAGE.AT_DEST
			route_waiting = true
			route_wait_timer = 0.0
		else:
			docking_points.clear()
			dock_distance = 0.0
			_pending_path_data = {}
	else:
		docking_points.clear()
		dock_distance = 0.0
		_pending_path_data = {}
		if assigned_route_index != -1:
			_start_middle_leg(route_stage == ROUTE_STAGE.AT_SOURCE)

func _tick_route_wait(delta: float) -> void:
	current_speed = move_toward(current_speed, 0.0, drivetrain.get_braking_rate() * delta)
	vehicle.velocity = Vector2.ZERO
	vehicle.move_and_slide()

	route_wait_timer += delta
	if route_wait_timer < ROUTE_DOCK_WAIT_DURATION:
		return

	route_waiting = false
	route_wait_timer = 0.0
	_handle_route_transfer()
	
	if docking_points.is_empty():
		_start_middle_leg(route_stage == ROUTE_STAGE.AT_SOURCE)
		return
	
	docking_direction = -1
	docking_active = true
	var wait_hitch = attachments.get_hitch() if attachments else null
	if wait_hitch != null and wait_hitch.is_coupled:
		wait_hitch.set_physics_process(false)

func _get_cargo_component() -> CargoComponent:
	if vehicle.cargo != null:
		return vehicle.cargo
	var hitch = attachments.get_hitch() if attachments else null
	if hitch != null and "cargo" in hitch and hitch.cargo != null:
		return hitch.cargo
	return null

func _handle_route_transfer() -> void:
	var route_data: Dictionary = RouteManager.routes[assigned_route_index]
	var resource: String = route_data["resource"]
	var cargo_component := _get_cargo_component()
	if cargo_component == null:
		push_warning("No cargo component available to transfer " + resource)
	
	
	if route_stage == ROUTE_STAGE.AT_SOURCE:
		var source = route_data["source"]
		if cargo_component == null:
			print("No cargo")
			return
		var free_volume: float = cargo_component.transport.cargo_volume_capacity - cargo_component.cargoVolume
		var amount: int = source.withdraw_resource(resource, int(free_volume))
		if amount > 0:
			cargo_component.load_vehicle(resource, amount)
	elif route_stage == ROUTE_STAGE.AT_DEST:
		if cargo_component == null:
			return
		var destination = route_data["destination"]
		var to_unload: Array = [resource]
		if route_data.has("construction_type"):
			to_unload = []
			for item in cargo_component.cargo.keys():
				if destination.required_resources.has(item):
					to_unload.append(item)
		for item in to_unload:
			var amount: float = cargo_component.cargo.get(item, 0.0)
			if amount > 0:
				cargo_component.unload_vehicle(item, amount)
				destination.deposit_resource(item, int(amount))
	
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
	var eps := 1.0
	var a: Vector2 = _sample_along(pts, max(dist - eps, 0.0))
	var b: Vector2 = _sample_along(pts, min(dist + eps, _path_length(pts)))
	return (b - a).normalized() if a != b else Vector2.RIGHT

func _sample_along_extended(pts: Array[Vector2], dist: float) -> Vector2:
	var path_len: float = _path_length(pts)
	if dist < 0.0:
		return pts[0] + _tangent_along(pts, 0.0) * dist
	if dist > path_len:
		return pts[pts.size() - 1] + _tangent_along(pts, path_len) * (dist - path_len)
	return _sample_along(pts, dist)

func assign_mine(mine: FactoryInstance, discard_on_fail: bool = false) -> bool:
	var previos_mine: FactoryInstance = assigned_mine
	
	if not _start_mining(mine):
		if discard_on_fail:
			FactoryManager.remove_factory(mine)
		if previos_mine != null and previos_mine != mine and FactoryManager.factorys.has(previos_mine):
			_start_mining(previos_mine)
		return false
	
	if previos_mine != null and previos_mine != mine and Global.factorys.has(previos_mine) and not Global.is_mine_in_use(previos_mine, vehicle):
		FactoryManager.remove_factory(previos_mine)
	return true

func _start_mining(mine: FactoryInstance) -> bool:
	clear_route()
	assigned_mine = mine
	returning_to_base = false
	var work_tile := _find_work_tile(mine)
	if work_tile == Vector2i(-9999, -9999):
		Global.show_popup("No reachable tile next to mine")
		clear_mine()
		return false
	mining_state = MINING_STATE.TO_MINE
	navigate_to_tile(work_tile)
	if current_path.is_empty():
		Global.show_popup("No path to mine")
		clear_mine()
		return false
	return true

func clear_mine() -> void:
	assigned_mine = null
	mining_state = MINING_STATE.NONE
	dig_timer = 0.0

func is_digging() -> bool:
	return mining_state == MINING_STATE.DIGGING

func _find_work_tile(mine: FactoryInstance) -> Vector2i:
	var here := Vector2i((vehicle.global_position / Global.TILE_SIZE).floor())
	var mine_cells: Array[Vector2i] = GridManager.get_footprint_cells(mine.grid_pos, mine.size)
	var best := _nearest_walkable(mine_cells, here)
	if best != Vector2i(-9999, -9999):
		return best
	
	var search := Rect2i(mine.grid_pos - Vector2i.ONE, mine.size + Vector2i(2, 2))
	var ring: Array[Vector2i] = []
	for cell in GridManager.get_footprint_cells(search.position, search.size):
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

func _tick_digging(delta: float) -> void:
	current_speed = move_toward(current_speed, 0.0, drivetrain.get_braking_rate() * delta)
	vehicle.velocity = Vector2.RIGHT.rotated(vehicle.rotation) * current_speed * Global.speed_tier
	vehicle.move_and_slide()
	
	if assigned_mine == null or not FactoryManager.factorys.has(assigned_mine):
		clear_mine()
		return
	if drivetrain.fuel <= 0.0 or vehicle.parked:
		return
	dig_timer += delta
	while dig_timer >= DIG_CYCLE_SECONDS:
		dig_timer -= DIG_CYCLE_SECONDS
		var bucket: int = int(vehicle.vehicleSpecs.equipment.capacity)
		assigned_mine.mine_resource(bucket, MINE_OUTPUT_LIMIT)

func _transform_into_factory(factory_type: String, grid_pos: Vector2i) -> void:
	var def: Dictionary = FactoryManager.BUILDING_DEFS.get(factory_type, {})
	var size: Vector2i = def.get("size", Vector2i.ONE)

	if not GridManager.can_place_building(grid_pos, size):
		Global.show_popup("Cannot deploy factory: Position %s is blocked!" % grid_pos)
		return

	var new_factory = FactoryManager.create_factory(factory_type, grid_pos)

	if Global.road_layer and GridManager.has_method("get_building_stamp"):
		for cell in GridManager.get_building_stamp(factory_type):
			Global.road_layer.set_cell(grid_pos + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])

	if vehicle:
		var list: Array = VehicleManager.garage.get(vehicle.vehicleType, [])
		list.erase(vehicle)
		
		if VehicleManager.has_method("unregister_vehicle"):
			VehicleManager.unregister_vehicle(vehicle.vehicleID)
			
		vehicle.queue_free()

func mining_to_dict() -> Dictionary:
	if assigned_mine == null:
		return {}
	return {
		"mine_pos": assigned_mine.grid_pos,
		"state": mining_state,
		"dig_timer": dig_timer,
	}

func mining_from_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	var mine := FactoryManager.get_factory_at(d["mine_pos"])
	if mine == null or mine.factory_type != "mine":
		return
	if d["state"] == MINING_STATE.DIGGING:
		assigned_mine = mine
		mining_state = MINING_STATE.DIGGING
		dig_timer = d.get("dig_timer", 0.0)
		returning_to_base = false
	else:
		_start_mining(mine)
