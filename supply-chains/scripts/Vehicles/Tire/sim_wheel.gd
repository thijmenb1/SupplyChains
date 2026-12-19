extends RefCounted
class_name SimWheel

const ABS_SLIP_TARGET: float = 0.15
const ABS_SLIP_BAND: float = 0.08
const REBOUND_DAMPING_RATIO: float = 1.5

var config: WheelConfig
var tire: TireParams
var index: int = 0
var position_m: Vector2
var radius: float = 0.5
var inertia: float = 20.0
var xl: float = 0.0
var yl: float = 0.0

var omega: float = 0.0
var spin_angle: float = 0.0
var steer_angle: float = 0.0
var cos_steer: float = 1.0
var sin_steer: float = 0.0
var extra_drive_torque: float = 0.0
var compression: float = 0.0
var compression_rate: float = 0.0
var sinkage: float = 0.0
var slip_ratio: float = 0.0
var slip_tan: float = 0.0
var abs_factor: float = 1.0

var surface: SurfaceType
var moisture: float = 0.0
var normal_load: float = 0.0
var brake_request: float = 0.0
var extra_brake_torque: float = 0.0
var drive_weight: float = 0.0
var drive_torque: float = 0.0
var world_pos_m: Vector2 = Vector2.ZERO

var fx: float = 0.0
var fy: float = 0.0
var fx_roll: float = 0.0
var k_omega: float = 0.0
var k_vx: float = 0.0
var k_vy: float = 0.0
var mu_peak_eff: float = 0.0
var mu_slide_eff: float = 0.0
var utilization: float = 0.0
var slip_speed: float = 0.0
var slip_angle: float = 0.0
var vx_wheel: float = 0.0
var vy_wheel: float = 0.0
var sliding: bool = false
var locked: bool = false
var abs_allowed: bool = true
var abs_active: bool = false
var in_contact: bool = false
var force_body: Vector2 = Vector2.ZERO

var scratch_a: float = 0.0
var scratch_b: float = 0.0
var scratch_p: float = 0.0
var n0: Vector3 = Vector3.ZERO
var n1: Vector3 = Vector3.ZERO
var cv: Vector3 = Vector3.ZERO
var q: Vector3 = Vector3.ZERO


func setup(cfg: WheelConfig, idx: int) -> void:
	config = cfg
	index = idx
	tire = cfg.tire if cfg.tire != null else TireParams.new()
	position_m = cfg.position
	radius = cfg.radius
	inertia = cfg.inertia

func reset_motion(forward_speed: float) -> void:
	omega = forward_speed / radius
	slip_ratio = 0.0
	slip_tan = 0.0
	sinkage = 0.0
	locked = false

func effective_inertia(dt: float) -> float:
	return inertia + dt * (radius * k_omega + config.bearing_drag)

func apply_omega(dt: float, omega_free: float, inertia_eff: float) -> void:
	var service: float = brake_request * config.brake_torque_max
	abs_active = false
	abs_factor = 1.0
	if service > 0.0 and abs_allowed and config.has_abs and absf(vx_wheel) > 1.0:
		var over: float = -slip_ratio - ABS_SLIP_TARGET
		abs_factor = clampf(1.0 - over / ABS_SLIP_BAND, 0.0, 1.0)
		abs_active = abs_factor < 0.95
		service *= abs_factor
	var t_brake: float = service + extra_brake_torque
	locked = false
	if t_brake > 0.0:
		var d: float = dt * t_brake / maxf(inertia_eff, 0.001)
		if absf(omega_free) <= d:
			omega_free = 0.0
			locked = absf(vx_wheel) > 1.0
		else:
			omega_free -= signf(omega_free) * d
	omega = omega_free
	spin_angle = fposmod(spin_angle + omega * dt, TAU)
