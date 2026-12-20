extends RefCounted
class_name TireModel

const MAX_SLIP: float = 4.0
const POST_PEAK_SHARPNESS: float = 1.5
const MIN_SLOPE: float = 0.05
const ROLL_SMOOTH_SPEED: float = 0.4
const MAX_XI: float = 2.9


static func update(w: SimWheel, dt: float, vx: float, vy: float) -> void:
	var tire: TireParams = w.tire
	var surf: SurfaceType = w.surface
	var fz: float = w.normal_load
	var r: float = w.radius
	var wr: float = w.omega * r
	w.vx_wheel = vx
	w.vy_wheel = vy

	_update_sinkage(w, dt, vx, wr, fz)

	if fz < 1.0 or surf == null:
		w.in_contact = false
		w.fx = 0.0
		w.fy = 0.0
		w.fx_roll = 0.0
		w.k_omega = 0.0
		w.k_vx = 0.0
		w.k_vy = 0.0
		w.utilization = 0.0
		w.slip_speed = 0.0
		w.sliding = false
		w.mu_peak_eff = 0.0
		w.mu_slide_eff = 0.0
		w.slip_ratio *= exp(-dt * 8.0)
		w.slip_tan *= exp(-dt * 8.0)
		return
	w.in_contact = true

	var soft: float = surf.softness
	var grip: float = lerpf(tire.grip_hard, tire.grip_soft, soft)
	var wet: float = 1.0 - surf.wet_penalty * w.moisture
	var load_ratio: float = clampf(fz / tire.nominal_load_n, 0.2, 3.0)
	var load_factor: float = clampf(1.0 - tire.load_sensitivity * (load_ratio - 1.0), 0.6, 1.25)
	var mu_p: float = maxf(surf.mu_peak * grip * wet * load_factor, 0.05)
	var mu_s: float = minf(surf.mu_slide * grip * wet * load_factor, mu_p)
	w.mu_peak_eff = mu_p
	w.mu_slide_eff = mu_s

	var kx: float = tire.long_stiffness * surf.stiffness_scale
	var ky: float = tire.lat_stiffness * surf.stiffness_scale

	var v_abs: float = absf(vx)
	var v_den: float = maxf(v_abs, tire.low_speed_threshold)
	var sx_ss: float = clampf((wr - vx) / v_den, -MAX_SLIP, MAX_SLIP)
	var sy_ss: float = clampf(vy / v_den, -MAX_SLIP, MAX_SLIP)

	var sigma_x: float = tire.relaxation_length_long * surf.relaxation_scale
	var sigma_y: float = tire.relaxation_length_lat * surf.relaxation_scale
	var v_rel_x: float = maxf(maxf(v_abs, absf(wr)), tire.low_speed_threshold)
	var ax: float = 1.0 - exp(-dt * v_rel_x / sigma_x)
	var ay: float = 1.0 - exp(-dt * v_den / sigma_y)
	w.slip_ratio += (sx_ss - w.slip_ratio) * ax
	w.slip_tan += (sy_ss - w.slip_tan) * ay

	var lat_scale: float = tire.lat_grip_scale
	var lx: float = kx * w.slip_ratio
	var ly: float = ky * w.slip_tan / lat_scale
	var l_mag: float = sqrt(lx * lx + ly * ly)
	var u: float = l_mag / mu_p
	var xi: float = minf(tire.peak_slip_factor + 1.4 * soft, MAX_XI)

	var f_n: float
	var slope: float
	if u <= xi:
		var t: float = u / xi
		var t2: float = t * t
		var t3: float = t2 * t
		f_n = xi * (t3 - 2.0 * t2 + t) + (-2.0 * t3 + 3.0 * t2)
		slope = (t - 1.0) * (xi * (3.0 * t - 1.0) - 6.0 * t) / xi
	else:
		var s_ratio: float = mu_s / mu_p
		var x: float = (u - xi) * POST_PEAK_SHARPNESS
		var d: float = 1.0 / (1.0 + x * x)
		f_n = s_ratio + (1.0 - s_ratio) * d
		slope = (1.0 - s_ratio) * (-2.0 * x * POST_PEAK_SHARPNESS) * d * d
	var f_mag: float = mu_p * fz * f_n

	if l_mag > 0.000001:
		w.fx = f_mag * lx / l_mag
		w.fy = -lat_scale * f_mag * ly / l_mag
	else:
		w.fx = 0.0
		w.fy = 0.0

	w.utilization = u / xi
	w.sliding = u > xi
	w.slip_speed = sqrt((wr - vx) * (wr - vx) + vy * vy)
	w.slip_angle = atan(w.slip_tan)

	var slope_eff: float = maxf(slope, MIN_SLOPE)
	var cvx: float = ax * slope_eff * kx * fz / v_den
	var cvy: float = ay * slope_eff * ky * fz / v_den
	w.k_omega = cvx * r

	var crr: float = surf.rolling_resistance * tire.rolling_resistance_scale \
		+ surf.sinkage_resistance * (w.sinkage / r)
	var roll_sign: float = clampf(vx / ROLL_SMOOTH_SPEED, -1.0, 1.0)
	w.fx_roll = -crr * fz * roll_sign
	var rr_k: float = 0.0
	if v_abs < ROLL_SMOOTH_SPEED:
		rr_k = crr * fz / ROLL_SMOOTH_SPEED
	w.k_vx = cvx + rr_k
	w.k_vy = cvy


static func _update_sinkage(w: SimWheel, dt: float, vx: float, wr: float, fz: float) -> void:
	var surf: SurfaceType = w.surface
	if surf == null or surf.max_sinkage <= 0.0 or fz < 1.0:
		w.sinkage *= exp(-dt * 3.0)
		return
	var load_term: float = clampf(fz / w.tire.nominal_load_n, 0.0, 2.0) * 0.5
	var spin_term: float = clampf((absf(wr - vx) - 0.5) / 3.0, 0.0, 1.0)
	var target: float = surf.max_sinkage * w.tire.sinkage_scale \
		* clampf(0.35 * load_term + 0.85 * spin_term, 0.0, 1.0)
	if target > w.sinkage:
		var rate_up: float = surf.sinkage_rate * (0.3 + 2.0 * spin_term)
		w.sinkage += (target - w.sinkage) * (1.0 - exp(-dt * rate_up))
	else:
		var rate_down: float = 1.0 + absf(vx) * 1.5
		w.sinkage += (target - w.sinkage) * (1.0 - exp(-dt * rate_down))
