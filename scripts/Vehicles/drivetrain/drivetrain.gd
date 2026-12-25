extends RefCounted
class_name Drivetrain

signal gear_changed(old_gear: int, new_gear: int)
signal engine_stalled
signal engine_started

const ENGINE_SUBSTEP: float = 1.0 / 60.0
const MAX_SUBSTEPS: int = 12
const DIRECTION_CHANGE_SPEED: float = 0.7
const LOCK_RPM_FRACTION: float = 0.92
const COAST_OPEN_FRACTION: float = 0.95
const SLIP_MODE_RESPONSE: float = 12.0
const STALL_WIND_DOWN: float = 300.0

var engine: EngineParams
var params: DrivetrainParams

var omega_e: float = 0.0
var gear: int = 0
var clutch: float = 0.0
var stalled: bool = false
var shifting: bool = false
var clutch_locked: bool = false
var diff_lock_override: float = -1.0
var hold_low_gear: bool = false

var rpm: float = 0.0
var engine_torque_nm: float = 0.0
var throttle_effective: float = 0.0
var strain: float = 0.0
var load_fraction: float = 0.0
var ratio_total: float = 0.0
var power_kw: float = 0.0
var torque_in: float = 0.0
var reflected_inertia: float = 0.0

var _wheels: Array[SimWheel] = []
var _driven: Array[SimWheel] = []
var _avg_radius: float = 0.5
var _pending_gear: int = 0
var _shift_timer: float = 0.0
var _time_since_shift: float = 99.0
var _restart_timer: float = 0.0
var _lug_timer: float = 0.0
var _ctx_mass: float = 10000.0
var _ctx_grade: float = 0.0
var _ctx_speed: float = 0.0
var _prev_speed: float = 0.0
var _accel_f: float = 0.0
var _ratio_now: float = 0.0
var _t_e: float = 0.0
var _thr_now: float = 0.0


func setup(p_params: DrivetrainParams, p_engine: EngineParams, wheels: Array[SimWheel]) -> void:
	params = p_params
	engine = p_engine
	_wheels = wheels
	_driven.clear()
	var r_sum: float = 0.0
	for w: SimWheel in wheels:
		if w.config.driven:
			_driven.append(w)
			r_sum += w.radius
	_avg_radius = r_sum / float(_driven.size()) if not _driven.is_empty() else 0.5
	reset_state()


func reset_state() -> void:
	omega_e = engine.idle_rpm * SimUnits.RPM_TO_RADS
	gear = 0
	clutch = 0.0
	stalled = false
	shifting = false
	clutch_locked = false
	_lug_timer = 0.0
	_time_since_shift = 99.0
	rpm = engine.idle_rpm

func set_context(total_mass_kg: float, grade_forward: float, forward_speed: float) -> void:
	_ctx_mass = total_mass_kg
	_ctx_grade = grade_forward
	_ctx_speed = forward_speed


func get_ratio(g: int) -> float:
	var n: int = params.gear_ratios.size()
	if g > 0:
		return params.gear_ratios[mini(g, n) - 1] * params.final_drive
	if g < 0:
		return -params.reverse_ratio * params.final_drive
	return 0.0


func get_gear_count() -> int:
	return params.gear_ratios.size()


func get_gear_label() -> String:
	if gear < 0:
		return "R"
	if gear == 0:
		return "N"
	return str(gear)

func pick_launch_gear(mass_kg: float, grade: float) -> int:
	return 1
#	var f_req: float = mass_kg * (SimUnits.GRAVITY * (0.06 + maxf(grade, 0.0)) + 0.4)
#	var t_avail: float = engine.peak_torque_nm * 0.7 * params.efficiency
#	var best: int = 1
#	for g in range(1, get_gear_count() + 1):
#		var f_wheel: float = t_avail * get_ratio(g) / _avg_radius
#		if f_wheel >= f_req * 1.15:
#			best = g
#		else:
#			break
#	return mini(best, params.max_launch_gear)


func pick_gear_for_speed(omega_driveline: float) -> int:
	for g in range(get_gear_count(), 0, -1):
		var r_in: float = omega_driveline * get_ratio(g) * SimUnits.RADS_TO_RPM
		if r_in >= params.min_rpm_after_upshift and r_in <= engine.redline_rpm * 0.9:
			return g
	return 1


func update(dt: float, throttle: float, direction: int, manual_gear: int, steer: float) -> void:
	throttle = clampf(throttle, 0.0, 1.0)
	_assign_drive_weights(steer)
	var omega_d: float = _driveline_speed()
	_update_accel_estimate(dt)
	_update_gear(dt, throttle, direction, manual_gear, omega_d)

	var ratio: float = get_ratio(gear)
	ratio_total = ratio
	var omega_in: float = omega_d * ratio
	var rpm_in: float = omega_in * SimUnits.RADS_TO_RPM
	var connected: bool = gear != 0 and not shifting and not stalled

	_update_clutch(dt, throttle, connected, rpm_in)
	clutch_locked = connected and clutch >= 0.999 and rpm_in >= engine.idle_rpm * LOCK_RPM_FRACTION

	if connected and clutch >= 0.95 and rpm_in < engine.stall_rpm and throttle > 0.05 and params.drive_mode != DrivetrainParams.DriveMode.SKID_STEER:
		_lug_timer += dt
		if _lug_timer >= engine.stall_delay:
			_stall()
			connected = false
			clutch_locked = false
	else:
		_lug_timer = maxf(_lug_timer - 2.0 * dt, 0.0)

	var t_in: float = 0.0
	var i_r: float = 0.0
	var t_e: float = 0.0
	var thr: float = throttle
	
	if stalled:
		_restart_timer += dt
		omega_e = maxf(omega_e - STALL_WIND_DOWN * dt, 0.0)
		thr = 0.0
		if _restart_timer >= engine.restart_delay:
			stalled = false
			omega_e = engine.stall_rpm * SimUnits.RPM_TO_RADS
			engine_started.emit()
	elif clutch_locked:
		omega_e = omega_in
		rpm = omega_e * SimUnits.RADS_TO_RPM
		thr = maxf(throttle, _governor(rpm))
		t_e = engine.torque(rpm, thr)
		t_in = ratio * params.efficiency * t_e
		i_r = engine.inertia_kgm2 * ratio * ratio
	elif connected:
		var launch: float = lerpf(engine.idle_rpm, params.launch_rpm_max, throttle) * SimUnits.RPM_TO_RADS
		var target: float = maxf(maxf(omega_in, 0.0), launch)
		if clutch < 0.9:
			target = minf(target, params.launch_rpm_max * SimUnits.RPM_TO_RADS)
		omega_e += (target - omega_e) * (1.0 - exp(-dt * SLIP_MODE_RESPONSE))
		rpm = omega_e * SimUnits.RADS_TO_RPM
		thr = maxf(throttle, _governor(rpm))
		t_e = engine.torque(rpm, thr)
		var cap: float = params.clutch_capacity_nm * clutch
		var t_c: float = clampf(t_e * clutch, -cap, cap)
		t_in = ratio * params.efficiency * t_c
	else:
		thr = 0.0 if shifting else throttle
		_free_rev(dt, thr)
		t_e = engine.torque(omega_e * SimUnits.RADS_TO_RPM, maxf(thr, _governor(omega_e * SimUnits.RADS_TO_RPM)))

	torque_in = t_in
	reflected_inertia = i_r
	_ratio_now = ratio
	_t_e = t_e
	_thr_now = thr


func finish_step() -> void:
	if clutch_locked:
		omega_e = maxf(_driveline_speed() * _ratio_now, 0.0)
	var max_omega: float = engine.redline_rpm * SimUnits.RPM_TO_RADS
	omega_e = minf(omega_e, max_omega)
	rpm = omega_e * SimUnits.RADS_TO_RPM
	engine_torque_nm = _t_e
	throttle_effective = _thr_now
	var full: float = engine.full_load_torque(rpm)
	load_fraction = clampf(_t_e / full, -1.0, 1.5) if full > 1.0 else 0.0
	power_kw = _t_e * omega_e / 1000.0
	var lug: float = clampf(
		(engine.peak_torque_rpm - rpm) / maxf(engine.peak_torque_rpm - engine.stall_rpm, 1.0), 0.0, 1.0)
	strain = 0.0 if stalled else clampf(_thr_now * lug + 0.5 * _lug_timer / engine.stall_delay, 0.0, 1.0)


func get_diff_lock() -> float:
	return diff_lock_override if diff_lock_override >= 0.0 else params.diff_lock


func _governor(rpm_now: float) -> float:
	return clampf(engine.idle_governor_bias + (engine.idle_rpm - rpm_now) * engine.idle_governor_gain, 0.0, 1.0)


func _update_accel_estimate(dt: float) -> void:
	var a: float = (_ctx_speed - _prev_speed) / maxf(dt, 0.0001)
	_prev_speed = _ctx_speed
	_accel_f += (a - _accel_f) * (1.0 - exp(-dt / 0.6))


func _update_clutch(dt: float, throttle: float, connected: bool, rpm_in: float) -> void:
	if not connected:
		clutch = maxf(clutch - 8.0 * dt, 0.0)
		return
	var wheel_speed: float = absf(_driveline_speed()) * _avg_radius
	var coasting_stop: bool = throttle < 0.02 and rpm_in < engine.idle_rpm * COAST_OPEN_FRACTION and wheel_speed < 0.2
	if coasting_stop:
		clutch = maxf(clutch - 3.0 * dt, 0.0)
		return

	var t_eng: float = params.clutch_engage_time if wheel_speed < 0.8 else params.shift_engage_time
	var target_clutch: float = 1.0

	if wheel_speed < 0.8:
		var engage_rpm: float = engine.idle_rpm + 150.0
		var full_lock_rpm: float = maxf(params.launch_rpm_max, engage_rpm + 400.0)
		var rpm_factor: float = clampf((rpm - engage_rpm) / (full_lock_rpm - engage_rpm), 0.15, 1.0)
		target_clutch = rpm_factor

		var avg_slip: float = 0.0
		for w: SimWheel in _driven:
			avg_slip += w.slip_ratio
		avg_slip /= maxf(float(_driven.size()), 1.0)
		if avg_slip > 0.25:
			target_clutch *= 0.6

	if clutch < target_clutch:
		clutch = minf(clutch + dt / maxf(t_eng, 0.02), target_clutch)
	else:
		clutch = maxf(clutch - 4.0 * dt, target_clutch)


func _stall() -> void:
	var old: int = gear
	stalled = true
	clutch = 0.0
	_restart_timer = 0.0
	_lug_timer = 0.0
	gear = 0
	shifting = false
	engine_stalled.emit()
	if old != 0:
		gear_changed.emit(old, 0)


func _free_rev(dt: float, thr_cmd: float) -> void:
	var steps: int = clampi(ceili(dt / ENGINE_SUBSTEP), 1, MAX_SUBSTEPS)
	var h: float = dt / float(steps)
	for i in steps:
		var rpm_now: float = omega_e * SimUnits.RADS_TO_RPM
		var thr: float = maxf(thr_cmd, _governor(rpm_now))
		omega_e = maxf(omega_e + h * engine.torque(rpm_now, thr) / engine.inertia_kgm2, 0.0)


func _driveline_speed() -> float:
	var s: float = 0.0
	for w: SimWheel in _driven:
		s += w.drive_weight * w.omega
	return s


func _assign_drive_weights(_steer: float) -> void:
	for w: SimWheel in _wheels:
		w.drive_weight = 0.0
		w.extra_brake_torque = 0.0
	if _driven.is_empty():
		return
	var share: float = 1.0 / float(_driven.size())
	for w: SimWheel in _driven:
		w.drive_weight = share


func _update_gear(dt: float, throttle: float, direction: int, manual_gear: int, omega_d: float) -> void:
	_time_since_shift += dt
	if shifting:
		_shift_timer -= dt
		if _shift_timer <= 0.0:
			var old: int = gear
			shifting = false
			gear = _pending_gear
			clutch = 0.0
			_time_since_shift = 0.0
			if old != gear:
				gear_changed.emit(old, gear)
		return
	if stalled:
		return

	var wheel_speed: float = absf(omega_d) * _avg_radius
	var desired: int = gear
	if direction < 0:
		if gear >= 0 and wheel_speed < DIRECTION_CHANGE_SPEED:
			desired = -1
	else:
		if gear <= 0:
			if wheel_speed < DIRECTION_CHANGE_SPEED:
				desired = pick_launch_gear(_ctx_mass, _ctx_grade)
			elif gear == 0 and omega_d > 0.0:
				desired = pick_gear_for_speed(omega_d)
		elif manual_gear > 0:
			desired = clampi(manual_gear, 1, get_gear_count())
		elif params.auto_shift:
			desired = _auto_gear(throttle)
	if desired != gear:
		if hold_low_gear and gear >= 1 and desired > gear:
			return
		_pending_gear = desired
		shifting = true
		_shift_timer = params.shift_time
		clutch = 0.0


func _auto_gear(throttle: float) -> int:
	if _time_since_shift < params.min_shift_interval:
		return gear
	var n: int = get_gear_count()
	var ratios: PackedFloat32Array = params.gear_ratios
	var up_rpm: float = lerpf(params.upshift_rpm_light, params.upshift_rpm_full, throttle)
	var down_rpm: float = lerpf(params.downshift_rpm_light, params.downshift_rpm_full, throttle)
	var avg_slip: float = 0.0
	for w: SimWheel in _driven:
		avg_slip += w.slip_ratio
	avg_slip /= maxf(float(_driven.size()), 1.0)
	if avg_slip > 0.3 and gear > 1 and absf(_ctx_speed) < 3.0:
		return gear - 1
	if gear < n and rpm >= up_rpm and avg_slip < 0.25:
		return gear + 1
	elif gear > 1:
		var rpm_down: float = rpm * ratios[gear - 2] / ratios[gear - 1]
		if rpm_down < engine.redline_rpm * 0.95:
			if rpm < down_rpm:
				return gear - 1
			if throttle > 0.8 and _accel_f < -0.02 and rpm < engine.peak_torque_rpm * 1.1:
				return gear - 1
	return gear
