extends RefCounted
class_name VehicleDriver

signal arrived
signal stuck(attempt: int)
signal needs_help
signal repath_requested(from_pos_m: Vector2)

enum State { IDLE, DRIVING, ARRIVED, RECOVER_STOP, RECOVER_REVERSE, RECOVER_PAUSE, FAILED }

const DECISION_INTERVAL: float = 0.05
const LOOKAHEAD_MIN: float = 3.0
const LOOKAHEAD_GAIN: float = 0.9
const LOOKAHEAD_MAX: float = 14.0
const LATERAL_ACCEL_FRACTION: float = 0.25
const MAX_LATERAL_ACCEL: float = 1.8
const PLANNED_DECEL: float = 1.6
const KP: float = 0.6
const KI: float = 0.15
const SLIP_LIMIT: float = 0.15
const STUCK_TIME: float = 4.0
const STUCK_DISTANCE: float = 0.8
const MAX_ATTEMPTS: int = 3
const REVERSE_TIME: float = 3.0
const PIVOT_ENTER: float = 1.1
const PIVOT_EXIT: float = 0.45

var sim: SimVehicle
var controls := VehicleControls.new()
var state: State = State.IDLE
var path: PackedVector2Array = PackedVector2Array()
var target_speed: float = 0.0
var lookahead_point: Vector2 = Vector2.ZERO
var cross_track: float = 0.0
var max_speed: float = 100.0
var _pivoting: bool = false

var _cum: PackedFloat32Array = PackedFloat32Array()
var _radius: PackedFloat32Array = PackedFloat32Array()
var _seg: int = 0
var _s_cur: float = 0.0
var _acc: float = 0.0
var _integral: float = 0.0
var _grip_scale: float = 1.0
var _stuck_ref: Vector2 = Vector2.ZERO
var _stuck_t: float = 0.0
var _mud_hold_t: float = 0.0
var _attempts: int = 0
var _phase_t: float = 0.0

var _repath_cd: float = 0.0
var _dbg_t: float = 0.0

func setup(p_sim: SimVehicle) -> void:
	sim = p_sim
	controls.hold = true


func set_path_px(points: Array[Vector2]) -> void:
	var pts := PackedVector2Array()
	for p in points:
		pts.append(SimUnits.vec_px_to_m(p))
	set_path_m(pts)


func set_path_m(points: PackedVector2Array) -> void:
	if points.size() < 2:
		stop()
		return
	path = points
	var n: int = path.size()
	_cum.resize(n)
	_radius.resize(n)
	_cum[0] = 0.0
	for i in range(1, n):
		_cum[i] = _cum[i - 1] + path[i].distance_to(path[i - 1])
	for i in n:
		_radius[i] = 1.0e9
	for i in range(1, n - 1):
		var ab: float = path[i - 1].distance_to(path[i])
		var bc: float = path[i].distance_to(path[i + 1])
		var ca: float = path[i + 1].distance_to(path[i - 1])
		var cross: float = absf((path[i] - path[i - 1]).cross(path[i + 1] - path[i - 1]))
		if cross > 0.000001:
			_radius[i] = ab * bc * ca / (2.0 * cross)
	_seg = 0
	_s_cur = 0.0
	_integral = 0.0
	_attempts = 0
	_stuck_ref = sim.rear_axle_world()
	_stuck_t = 0.0
	_grip_scale = 1.0
	_pivoting = false
	state = State.DRIVING
	controls.hold = false


func stop() -> void:
	state = State.IDLE
	path = PackedVector2Array()

func update(dt: float) -> void:
	_dbg_t += dt
	if _dbg_t >= 0.25:
		_dbg_t = 0.0
		var g: String = sim.drivetrain.get_gear_label() if sim.drivetrain else "-"
		var cl: float = sim.drivetrain.clutch if sim.drivetrain else -1.0
		var rpm: float = sim.drivetrain.rpm if sim.drivetrain else -1.0
		var stl: bool = sim.drivetrain.stalled if sim.drivetrain else false
		var sft: bool = sim.drivetrain.shifting if sim.drivetrain else false
		print("[DRV] state=%s pos=(%.1f,%.1f) u=%.2f v=%.2f tgt=%.2f thr=%.2f brk=%.2f hold=%s str=%.2f dir=%d gear=%s cl=%.2f rpm=%.0f slip=%.2f stl=%s sft=%s" % [
			State.keys()[state],
			sim.rear_axle_world().x, sim.rear_axle_world().y,
			sim.u, sim.v, target_speed,
			controls.throttle, controls.brake, str(controls.hold), controls.steer, controls.direction,
			g, cl, rpm, sim.get_driven_slip(), str(stl), str(sft)
		])
	
	if state == State.IDLE or state == State.ARRIVED or state == State.FAILED:
		_park()
		return
	_acc += dt
	if _acc < DECISION_INTERVAL:
		return
	var h: float = _acc
	_acc = 0.0
	if state == State.DRIVING:
		_drive(h)
	else:
		_recover(h)


func _park() -> void:
	controls.throttle = 0.0
	controls.brake = 1.0
	controls.hold = true
	controls.direction = 1


func _drive(h: float) -> void:
	var ra: Vector2 = sim.rear_axle_world()
	var slip: float = sim.get_driven_slip()
	var ld: float = clampf(LOOKAHEAD_MIN + LOOKAHEAD_GAIN * absf(sim.u), LOOKAHEAD_MIN, LOOKAHEAD_MAX)
	lookahead_point = _lookahead(ra, ld)
	var alpha: float = wrapf((lookahead_point - ra).angle() - sim.yaw, -PI, PI)
	if sim.is_skid_steer():
		_pivoting = absf(alpha) > PIVOT_ENTER or (_pivoting and absf(alpha) > PIVOT_EXIT)
		controls.steer = clampf(alpha * 1.5, -1.0, 1.0)
		if _pivoting:
			controls.steer = signf(alpha) * maxf(absf(clampf(alpha * 2.5, -1.0, 1.0)), 0.4)
	else:
		var delta: float = atan2(2.0 * sim.wheelbase * sin(alpha), ld)
		controls.steer = clampf(delta / sim.max_steer_rad(), -1.0, 1.0)
	
	var avg_mu: float = sim.get_avg_mu()
	var in_deep_mud: bool = avg_mu < 0.55 or slip > 0.35
	if in_deep_mud:
		_mud_hold_t = 1.5
	else:
		_mud_hold_t = maxf(_mud_hold_t - h, 0.0)

	var mud_hold: bool = _mud_hold_t > 0.0
	if sim.drivetrain:
		sim.drivetrain.hold_low_gear = mud_hold
	
	target_speed = _plan_speed(sim.get_avg_mu())
	target_speed *= maxf(0.3, 1.0 - absf(alpha) / 1.6)
	if _pivoting:
		target_speed = 0.65
	var wanted: float = clampf(1.0 - (sim.get_max_utilization() - 0.6) * 1.5, 0.5, 1.0)
	_grip_scale += (wanted - _grip_scale) * 0.2
	target_speed *= _grip_scale
	var remaining: float = _cum[_cum.size() - 1] - _s_cur
	if (remaining < 1.6 or target_speed < 0.05) and absf(sim.u) < 0.4:
		state = State.ARRIVED
		arrived.emit()
		return
	
	if mud_hold:
		target_speed = minf(target_speed, 1.4)
	
	_repath_cd = maxf(_repath_cd - h, 0.0)
	if mud_hold and _repath_cd <= 0.0 and absf(sim.u) < 0.8:
		_repath_cd = 4.0
		var cell := Vector2i((ra * SimUnits.PX_PER_M / Global.TILE_SIZE).floor())
		if Global.ground_deformation:
			var rut: float = Global.ground_deformation.get_rut_depth(ra * SimUnits.PX_PER_M)
			GridManager.penalize_rutted_cell(cell, maxf(rut, 0.35))
		repath_requested.emit(ra)
	
	controls.direction = 1
	var err: float = target_speed - sim.u
	if err > -0.3:
		_integral = clampf(_integral + KI * err * h, 0.0, 1.0)
		var thr: float = clampf(KP * err + _integral, 0.0, 1.0)
		if mud_hold:
			thr = clampf(thr, 0.35, 0.55)
		elif target_speed > 0.1 and sim.u < 0.1:
			thr = maxf(thr, 0.35)
		if slip > SLIP_LIMIT and not mud_hold:
			var min_thr: float = 0.40 if absf(sim.u) < 0.5 else 0.25
			thr *= maxf(min_thr, 1.0 - (slip - SLIP_LIMIT) / 0.6)
		controls.throttle = move_toward(controls.throttle, thr, 2.0 * h)
		controls.brake = 0.0
	else:
		controls.throttle = 0.0
		controls.brake = clampf(-err * 0.5, 0.0, 1.0)
		_integral *= 0.9
	controls.hold = false
	_check_stuck(h, ra)
	if sim.is_skid_steer() and sim.u < -0.02:
		print("DOZER ROLLBACK u=%.3f thr=%.2f brk=%.2f slip=%.2f pivot=%s gear=%s" % [
			sim.u, controls.throttle, controls.brake, sim.get_driven_slip(),
			str(_pivoting), sim.drivetrain.get_gear_label() if sim.drivetrain else "-"
		])


func _plan_speed(mu: float) -> float:
	var v: float = minf(max_speed, 100.0)
	var a_lat: float = minf(LATERAL_ACCEL_FRACTION * mu * SimUnits.GRAVITY, MAX_LATERAL_ACCEL)
	var r_min: float = sim.min_turn_radius() * 1.15
	var horizon: float = sim.u * sim.u / (2.0 * PLANNED_DECEL) + 20.0
	for i in range(_seg + 1, path.size() - 1):
		var ds: float = _cum[i] - _s_cur
		if ds > horizon:
			break
		var vc: float = maxf(sqrt(a_lat * maxf(_radius[i], r_min)), 1.0)
		v = minf(v, sqrt(vc * vc + 2.0 * PLANNED_DECEL * maxf(ds - 2.0, 0.0)))
	var to_end: float = _cum[_cum.size() - 1] - _s_cur
	return minf(v, sqrt(2.0 * PLANNED_DECEL * maxf(to_end - 1.5, 0.0)))


func _lookahead(from: Vector2, dist: float) -> Vector2:
	while _seg < path.size() - 2 and (from - path[_seg + 1]).dot(path[_seg + 1] - path[_seg]) > 0.0:
		_seg += 1
	var a: Vector2 = path[_seg]
	var b: Vector2 = path[_seg + 1]
	var d: Vector2 = b - a
	var t: float = clampf((from - a).dot(d) / maxf(d.length_squared(), 0.000001), 0.0, 1.0)
	var cur: Vector2 = a + d * t
	cross_track = from.distance_to(cur)
	_s_cur = _cum[_seg] + t * d.length()
	var remaining: float = dist
	var i: int = _seg
	while i < path.size() - 1:
		var seg_end: Vector2 = path[i + 1]
		var seg_len: float = cur.distance_to(seg_end)
		if seg_len >= remaining and seg_len > 0.000001:
			return cur + (seg_end - cur) * (remaining / seg_len)
		remaining -= seg_len
		cur = seg_end
		i += 1
	return path[path.size() - 1]


func _check_stuck(h: float, ra: Vector2) -> void:
	_stuck_t += h
	if ra.distance_to(_stuck_ref) > 0.3 or target_speed < 0.5:
		if ra.distance_to(_stuck_ref) > 3.0:
			_attempts = 0
		_stuck_ref = ra
		_stuck_t = 0.0
	elif _stuck_t > STUCK_TIME:
		_attempts += 1
		stuck.emit(_attempts)
		_stuck_t = 0.0
		_phase_t = 0.0
		if _attempts > MAX_ATTEMPTS:
			state = State.FAILED
			needs_help.emit()
		else:
			state = State.RECOVER_STOP


func _recover(h: float) -> void:
	_phase_t += h
	match state:
		State.RECOVER_STOP:
			controls.throttle = 0.0
			controls.brake = 1.0
			controls.steer = 0.0
			if absf(sim.u) < 0.4 or _phase_t > 3.0:
				state = State.RECOVER_REVERSE
				_phase_t = 0.0
		State.RECOVER_REVERSE:
			controls.direction = -1
			controls.brake = 0.0
			controls.throttle = 0.55 if _phase_t > 0.5 else 0.0
			controls.steer = 0.0
			if _phase_t > REVERSE_TIME:
				state = State.RECOVER_PAUSE
				_phase_t = 0.0
		State.RECOVER_PAUSE:
			controls.throttle = 0.0
			controls.brake = 1.0
			if _phase_t > 1.0 and absf(sim.u) < 0.4:
				controls.direction = 1
				_integral = 0.0
				_stuck_ref = sim.rear_axle_world()
				state = State.DRIVING
