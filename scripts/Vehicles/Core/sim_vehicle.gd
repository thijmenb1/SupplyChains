class_name SimVehicle
extends RefCounted

signal wheel_fx(wheel_index: int, world_pos_m: Vector2, intensity: float, surface: SurfaceType)
signal gear_changed(old_gear: int, new_gear: int)
signal engine_stalled

const MAX_STEP: float = 0.12
const MAX_SUSPENSION_STEP: float = 1.0 / 30.0
const MAX_GRADE: float = 0.6
const MAX_TILT: float = 0.25
const STICTION_SPEED: float = 0.35
const HITCH_LOAD_FRACTION: float = 0.15
const SKID_KP: float = 4.0
const SKID_KI: float = 3.0
const SKID_TORQUE_UTILIZATION: float = 0.8

var def: VehicleDefinition
var wheels: Array[SimWheel] = []
var drivetrain: Drivetrain
var terrain: TerrainProvider
var fx_enabled: bool = true

var pos_m: Vector2 = Vector2.ZERO
var yaw: float = 0.0
var u: float = 0.0
var v: float = 0.0
var r: float = 0.0
var steer_angle: float = 0.0

var pitch: float = 0.0
var roll: float = 0.0
var pitch_rate: float = 0.0
var roll_rate: float = 0.0

var total_mass: float = 0.0
var cog: Vector2 = Vector2.ZERO
var cog_height: float = 1.0
var yaw_inertia: float = 1.0
var pitch_inertia: float = 1.0
var roll_inertia: float = 1.0
var cargo_mass: float = 0.0
var cargo_pos: Vector2 = Vector2.ZERO
var cargo_height: float = 1.0
var towed_mass: float = 0.0
var towed_crr: float = 0.03

var wheelbase: float = 3.0
var rear_axle_x: float = 0.0
var _ackermann_l: float = 0.0
var _skid_i: float = 0.0

var _solver := ChassisSolver.new()
var _center := TerrainSample.new()
var _probe := TerrainSample.new()
var _grade_b: Vector2 = Vector2.ZERO
var _loads: PackedFloat32Array = PackedFloat32Array()
var _on: PackedByteArray = PackedByteArray()

var debug_trace_steps: int = 0
var debug_skid_target: float = 0.0
var _good_pos: Vector2 = Vector2.ZERO
var _good_yaw: float = 0.0

func setup(p_def: VehicleDefinition) -> void:
	def = p_def
	wheels.clear()
	for i in def.wheels.size():
		var w := SimWheel.new()
		w.setup(def.wheels[i], i)
		wheels.append(w)
	_loads.resize(wheels.size())
	_on.resize(wheels.size())
	if def.has_drivetrain():
		drivetrain = Drivetrain.new()
		drivetrain.setup(def.drivetrain, def.engine, wheels)
		drivetrain.gear_changed.connect(func(a: int, b: int) -> void: gear_changed.emit(a, b))
		drivetrain.engine_stalled.connect(func() -> void: engine_stalled.emit())
	_solver.setup(wheels)
	var front_x: float = -INF
	var rear_sum: float = 0.0
	var rear_n: int = 0
	for w in wheels:
		if w.config.steered:
			front_x = maxf(front_x, w.position_m.x)
		else:
			rear_sum += w.position_m.x
			rear_n += 1
	if rear_n > 0 and front_x > -INF:
		rear_axle_x = rear_sum / float(rear_n)
		wheelbase = front_x - rear_axle_x
		_ackermann_l = wheelbase
	else:
		var min_x: float = INF
		var max_x: float = -INF
		for w in wheels:
			min_x = minf(min_x, w.position_m.x)
			max_x = maxf(max_x, w.position_m.x)
		rear_axle_x = 0.0
		wheelbase = maxf(max_x - min_x, 1.0)
	
	_recompute_mass()
	reset(Vector2.ZERO, 0.0)


func reset(p_pos_m: Vector2, p_yaw: float) -> void:
	pos_m = p_pos_m
	yaw = p_yaw
	u = 0.0
	v = 0.0
	r = 0.0
	steer_angle = 0.0
	pitch = 0.0
	roll = 0.0
	pitch_rate = 0.0
	roll_rate = 0.0
	_skid_i = 0.0
	for w in wheels:
		w.reset_motion(0.0)
		w.steer_angle = 0.0
		w.cos_steer = 1.0
		w.sin_steer = 0.0
	if drivetrain != null:
		drivetrain.reset_state()
	for i in 90:
		_integrate_body_motion(1.0 / 60.0, 0.0, 0.0, total_mass * SimUnits.GRAVITY, 0.0)
	_good_pos = p_pos_m
	_good_yaw = p_yaw

func set_cargo(mass_kg: float, pos_in_body_m: Vector2, height_m: float) -> void:
	cargo_mass = maxf(mass_kg, 0.0)
	cargo_pos = pos_in_body_m
	cargo_height = height_m
	_recompute_mass()


func set_towed_mass(mass_kg: float) -> void:
	towed_mass = maxf(mass_kg, 0.0)


func _recompute_mass() -> void:
	var m0: float = def.empty_mass_kg
	total_mass = m0 + cargo_mass
	cog = (def.cog_position_m * m0 + cargo_pos * cargo_mass) / total_mass
	cog_height = (def.cog_height_m * m0 + cargo_height * cargo_mass) / total_mass
	yaw_inertia = def.get_yaw_inertia() \
		+ m0 * (def.cog_position_m - cog).length_squared() \
		+ cargo_mass * (cargo_pos - cog).length_squared()
	pitch_inertia = def.get_pitch_inertia(total_mass)
	roll_inertia = def.get_roll_inertia(total_mass)
	for w in wheels:
		w.xl = w.position_m.x - cog.x
		w.yl = w.position_m.y - cog.y


func step(dt: float, ctl: VehicleControls) -> void:
	dt = minf(dt, MAX_STEP)
	_update_steering(dt, ctl.steer)
	_sample_terrain()

	var cos_slope: float = 1.0 / sqrt(1.0 + _grade_b.length_squared())
	var weight_n: float = total_mass * SimUnits.GRAVITY * cos_slope
	var hitch_vertical: float = HITCH_LOAD_FRACTION * towed_mass * SimUnits.GRAVITY * cos_slope
	var hitch_x: float = def.hitch_rear_m.x - cog.x
	_suspension_forces(pitch, pitch_rate, roll, roll_rate, weight_n + hitch_vertical, true)

	var brake: float = 1.0 if ctl.hold else ctl.brake
	var sum_fx: float = 0.0
	var sum_fy: float = 0.0
	var gd: GroundDeformation = Global.ground_deformation
	for w in wheels:
		w.brake_request = brake
		w.abs_allowed = not ctl.hold
		var vix: float = u - r * w.yl
		var viy: float = v + r * w.xl
		TireModel.update(w, dt, vix * w.cos_steer + viy * w.sin_steer, -vix * w.sin_steer + viy * w.cos_steer)

		if gd != null:
			var w_world_px: Vector2 = SimUnits.vec_m_to_px(w.world_pos_m)
			var tile: Vector2i = Global.terrain_layer.local_to_map(w_world_px)
			var alt: float = terrain.altitude_func.call(float(tile.x), float(tile.y)) if terrain != null and terrain.altitude_func.is_valid() else 0.0
			var soil: SoilType = SoilDatabase.get_soil(SoilDatabase.get_soil_kind_at(tile.x, tile.y, alt, w.moisture))

			if absf(w.omega * w.config.radius) > 0.1:
				var contact_area: float = maxf(0.08, w.config.radius * 0.35)
				gd.stamp_wheel(w_world_px, w.normal_load, contact_area, soil, w.moisture, w.slip_ratio, dt)

			var rut_depth: float = gd.get_rut_depth(w_world_px)
			w.fx_roll += -signf(w.omega) * w.normal_load * (soil.rolling_resistance + rut_depth * 0.12)

		var f_long: float = w.fx + w.fx_roll
		w.force_body = Vector2(f_long * w.cos_steer - w.fy * w.sin_steer, f_long * w.sin_steer + w.fy * w.cos_steer)
		sum_fx += w.force_body.x
		sum_fy += w.force_body.y
		_check_sanity(ctl)
	
	if is_skid_steer():
		_apply_skid_steering(dt, ctl.steer)
	
	var t_in: float = 0.0
	var i_r: float = 0.0
	var lock: float = 0.0
	if drivetrain != null:
		drivetrain.set_context(total_mass + towed_mass, _grade_b.x, u)
		drivetrain.update(dt, ctl.throttle, ctl.direction, ctl.manual_gear, ctl.steer)
		t_in = drivetrain.torque_in
		i_r = drivetrain.reflected_inertia
		lock = drivetrain.get_diff_lock()
	else:
		for w in wheels:
			w.drive_weight = 0.0

	var f := Vector3(-weight_n * _grade_b.x, -weight_n * _grade_b.y, 0.0)
	var speed: float = sqrt(u * u + v * v)
	var q_aero: float = 0.5 * SimUnits.AIR_DENSITY * def.drag_cda_m2
	f.x -= q_aero * speed * u
	f.y -= q_aero * speed * v
	var k_ext := Vector2(2.0 * q_aero * speed, 2.0 * q_aero * speed)
	var tow_force_x: float = 0.0
	if towed_mass > 0.0:
		var tw: float = towed_mass * SimUnits.GRAVITY * cos_slope
		tow_force_x = -tw * (_grade_b.x + towed_crr * clampf(u / 0.3, -1.0, 1.0))
		f.x += tow_force_x
		if absf(u) < 0.3:
			k_ext.x += tw * towed_crr / 0.3

	var dq: Vector3 = _solver.solve(dt, total_mass + towed_mass, total_mass, yaw_inertia, f, k_ext, t_in, i_r, lock)
	if drivetrain != null:
		drivetrain.finish_step()

	u += dq.x
	v += dq.y
	r += dq.z

	var f_hold_max: float = weight_n * get_avg_mu()
	var f_grav: float = (total_mass + towed_mass) * SimUnits.GRAVITY * cos_slope * _grade_b.length()
	if ctl.hold and absf(u) < STICTION_SPEED and absf(v) < STICTION_SPEED:
		if f_grav <= f_hold_max:
			u = 0.0
			v = 0.0
			r = 0.0

	var a: float = -r * dt
	var nu: float = u * cos(a) - v * sin(a)
	var nv: float = u * sin(a) + v * cos(a)
	u = nu
	v = nv
	var origin_velocity := Vector2(u + r * cog.y, v - r * cog.x)
	pos_m += origin_velocity.rotated(yaw + 0.5 * r * dt) * dt
	yaw = wrapf(yaw + r * dt, -PI, PI)

	var moment_pitch: float = -sum_fx * cog_height - tow_force_x * (cog_height - def.hitch_height_m)
	_integrate_body_motion(dt, moment_pitch, -sum_fy * cog_height, weight_n + hitch_vertical, hitch_vertical * hitch_x)
	if fx_enabled:
		_emit_fx()


func _update_steering(dt: float, steer_cmd: float) -> void:
	var available: float = max_steer_rad() / (1.0 + pow(u / def.steer_fade_speed_ms, 2.0))
	var target: float = clampf(steer_cmd, -1.0, 1.0) * available
	steer_angle = move_toward(steer_angle, target, deg_to_rad(def.steer_rate_deg_s) * dt)
	var t: float = tan(steer_angle)
	for w in wheels:
		var d: float = 0.0
		if w.config.steered:
			if _ackermann_l > 0.0 and absf(t) > 0.0001 and w.config.steer_ratio > 0.99:
				d = atan(t / (1.0 - clampf(w.position_m.y * t / _ackermann_l, -0.8, 0.8)))
			else:
				d = steer_angle * w.config.steer_ratio
		w.steer_angle = d
		w.cos_steer = cos(d)
		w.sin_steer = sin(d)


func _sample_terrain() -> void:
	if terrain != null:
		terrain.sample(pos_m + cog.rotated(yaw), _center)
		_grade_b = _center.grade.limit_length(MAX_GRADE).rotated(-yaw)
	else:
		_grade_b = Vector2.ZERO
	for w in wheels:
		w.world_pos_m = pos_m + w.position_m.rotated(yaw)
		if terrain != null:
			terrain.sample(w.world_pos_m, _probe)
			w.surface = _probe.surface if _probe.surface != null else SurfaceType.get_surface(&"dirt")
			w.moisture = _probe.moisture
		else:
			w.surface = SurfaceType.get_surface(&"dirt")
			w.moisture = 0.0


func _suspension_forces(p: float, pd: float, rl: float, rd: float, w_total: float, store: bool) -> void:
	var n: int = wheels.size()
	for i in n:
		_on[i] = 1
	for iter in 2:
		var sum_k: float = 0.0
		var sum_rest: float = 0.0
		for i in n:
			if _on[i] == 0:
				continue
			var w: SimWheel = wheels[i]
			var rate: float = pd * w.xl + rd * w.yl
			var damp: float = w.config.damper_rate * (SimWheel.REBOUND_DAMPING_RATIO if rate < 0.0 else 1.0)
			sum_k += w.config.spring_rate
			sum_rest += w.config.spring_rate * (p * w.xl + rl * w.yl) + damp * rate
		if sum_k <= 0.0:
			break
		var c0: float = (w_total - sum_rest) / sum_k
		var lifted: bool = false
		for i in n:
			var w: SimWheel = wheels[i]
			if _on[i] == 0:
				_loads[i] = 0.0
				continue
			var geom: float = p * w.xl + rl * w.yl
			var rate: float = pd * w.xl + rd * w.yl
			var damp: float = w.config.damper_rate * (SimWheel.REBOUND_DAMPING_RATIO if rate < 0.0 else 1.0)
			var force: float = w.config.spring_rate * (c0 + geom) + damp * rate
			if force <= 0.0:
				_on[i] = 0
				_loads[i] = 0.0
				lifted = true
			else:
				_loads[i] = force
			if store:
				w.compression = c0 + geom
				w.compression_rate = rate
		if not lifted:
			break
	if store:
		for i in n:
			wheels[i].normal_load = _loads[i]


func _integrate_body_motion(dt: float, m_pitch_ext: float, m_roll_ext: float, w_total: float, hitch_moment: float) -> void:
	var steps: int = maxi(ceili(dt / MAX_SUSPENSION_STEP), 1)
	var h: float = dt / float(steps)
	for k in steps:
		_suspension_forces(pitch, pitch_rate, roll, roll_rate, w_total, false)
		var sum_fx: float = 0.0
		var sum_fy: float = 0.0
		for i in wheels.size():
			sum_fx += _loads[i] * wheels[i].xl
			sum_fy += _loads[i] * wheels[i].yl
		pitch_rate += h * (-sum_fx + m_pitch_ext + hitch_moment) / pitch_inertia
		roll_rate += h * (-sum_fy + m_roll_ext) / roll_inertia
		pitch += h * pitch_rate
		roll += h * roll_rate
		if absf(pitch) > MAX_TILT:
			pitch = signf(pitch) * MAX_TILT
			pitch_rate = 0.0
		if absf(roll) > MAX_TILT:
			roll = signf(roll) * MAX_TILT
			roll_rate = 0.0


func _emit_fx() -> void:
	for w in wheels:
		if not w.in_contact:
			continue
		var intensity: float = clampf((w.slip_speed - 0.8) / 4.0, 0.0, 1.0)
		if intensity > 0.05:
			wheel_fx.emit(w.index, w.world_pos_m, intensity, w.surface)


func max_steer_rad() -> float:
	return deg_to_rad(def.max_steer_deg)


func min_turn_radius() -> float:
	if is_skid_steer():
		return 0.6 * def.width_m
	return wheelbase / maxf(tan(max_steer_rad()), 0.05)


func get_rear_slip_deg() -> float:
	return rad_to_deg(atan2(v + r * (rear_axle_x - cog.x), maxf(absf(u), 0.5)))


func get_max_utilization() -> float:
	var m: float = 0.0
	for w in wheels:
		m = maxf(m, w.utilization)
	return m


func get_grade_percent() -> float:
	return _grade_b.length() * 100.0


func is_skid_steer() -> bool:
	return drivetrain != null and def.drivetrain.drive_mode == DrivetrainParams.DriveMode.SKID_STEER


func is_reversing() -> bool:
	return drivetrain != null and drivetrain.gear < 0


func get_speed_kmh() -> float:
	return u * SimUnits.MS_TO_KMH


func get_world_velocity() -> Vector2:
	return Vector2(u, v).rotated(yaw)


func rear_axle_world() -> Vector2:
	return pos_m + Vector2(rear_axle_x, 0.0).rotated(yaw)


func get_driven_slip() -> float:
	var peak: float = 0.0
	var sum: float = 0.0
	var n: int = 0
	for w in wheels:
		if w.config.driven:
			peak = maxf(peak, w.slip_ratio)
			sum += w.slip_ratio
			n += 1
	if is_skid_steer():
		return absf(sum / maxf(float(n), 1.0))
	return peak


func get_avg_mu() -> float:
	var s: float = 0.0
	for w in wheels:
		s += w.mu_peak_eff
	return s / maxf(float(wheels.size()), 1.0) if s > 0.0 else 0.5

func _check_sanity(ctl: VehicleControls) -> void:
	var bad: bool = not (is_finite(u) and is_finite(v) and is_finite(r) and is_finite(pos_m.x) and is_finite(pos_m.y)) \
		or absf(u) > 60.0 or absf(v) > 30.0 or absf(r) > 6.0
	if debug_trace_steps > 0 or bad:
		debug_trace_steps = maxi(debug_trace_steps - 1, 0)
		print("[sim %s] pos=(%.2f, %.2f) yaw=%.3f u=%.3f v=%.3f r=%.3f pitch=%.3f roll=%.3f gear=%s rpm=%.0f clutch=%.2f thr=%.2f brk=%.2f hold=%s loads=%s" % [
			def.display_name, pos_m.x, pos_m.y, yaw, u, v, r, pitch, roll,
			drivetrain.get_gear_label() if drivetrain != null else "-",
			drivetrain.rpm if drivetrain != null else 0.0,
			drivetrain.clutch if drivetrain != null else 0.0,
			ctl.throttle, ctl.brake, str(ctl.hold), str(_loads)])
	if bad:
		push_error("SimVehicle '%s' blew up and was reset to its last good pose." % def.display_name)
		pos_m = _good_pos
		yaw = _good_yaw
		u = 0.0
		v = 0.0
		r = 0.0
		for w in wheels:
			w.omega = 0.0
			w.slip_ratio = 0.0
			w.slip_tan = 0.0
	else:
		_good_pos = pos_m
		_good_yaw = yaw

func _apply_skid_steering(dt: float, steer_cmd: float) -> void:
	var dp: DrivetrainParams = def.drivetrain
	var limit: float = minf(dp.skid_max_yaw_rate, (absf(u) + 1.0) / dp.skid_turn_radius)
	limit = maxf(limit, dp.skid_pivot_yaw_rate * clampf(1.0 - absf(u) / 0.5, 0.0, 1.0))
	var target: float = clampf(steer_cmd, -1.0, 1.0) * limit
	debug_skid_target = target
	var err: float = target - r
	var pre: float = SKID_KP * err + _skid_i
	var b: float = clampf(pre, -1.0, 1.0)
	if b == pre or (pre > 0.0) != (err > 0.0):
		_skid_i = clampf(_skid_i + SKID_KI * err * dt, -1.0, 1.0)
	var left_cap: float = 0.0
	var right_cap: float = 0.0
	var n_left: int = 0
	var n_right: int = 0
	for w in wheels:
		if not w.config.driven:
			continue
		var cap: float = w.mu_slide_eff * w.normal_load * w.radius
		if w.position_m.y < 0.0:
			left_cap += cap
			n_left += 1
		else:
			right_cap += cap
			n_right += 1
	var torque: float = minf(dp.skid_steer_torque_factor * total_mass * SimUnits.GRAVITY * wheels[0].radius,
		SKID_TORQUE_UTILIZATION * minf(left_cap, right_cap))
	for w in wheels:
		if not w.config.driven:
			continue
		if w.position_m.y < 0.0:
			w.extra_drive_torque = b * torque / float(maxi(n_left, 1))
		else:
			w.extra_drive_torque = -b * torque / float(maxi(n_right, 1))

func get_group_count() -> int:
	return _solver.get_group_count()

func get_belt_speeds_kmh() -> Vector2:
	var left: float = 0.0
	var right: float = 0.0
	var n_left: int = 0
	var n_right: int = 0
	for w in wheels:
		if not w.config.driven:
			continue
		if w.position_m.y < 0.0:
			left += w.omega * w.radius
			n_left += 1
		else:
			right += w.omega * w.radius
			n_right += 1
	return Vector2(left / maxf(float(n_left), 1.0), right / maxf(float(n_right), 1.0)) * SimUnits.MS_TO_KMH
