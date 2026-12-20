extends Resource
class_name EngineParams

const LUT_SIZE: int = 128

@export var display_name: String = "13 L diesel"
@export_range(50.0, 6000.0, 10.0, "suffix:N m") var peak_torque_nm: float = 2300.0
@export_range(500.0, 4000.0, 10.0, "suffix:rpm") var peak_torque_rpm: float = 1260.0
@export_range(300.0, 1500.0, 10.0, "suffix:rpm") var idle_rpm: float = 650.0
@export_range(150.0, 1000.0, 10.0, "suffix:rpm") var stall_rpm: float = 350.0
@export_range(1000.0, 6000.0, 10.0, "suffix:rpm") var redline_rpm: float = 2100.0
@export_range(0.1, 20.0, 0.1, "suffix:kg m^2") var inertia_kgm2: float = 3.0

@export_group("Friction and idle")
@export_range(0.0, 1500.0, 5.0, "suffix:N m") var engine_brake_low_nm: float = 60.0
@export_range(0.0, 1500.0, 5.0, "suffix:N m") var engine_brake_high_nm: float = 350.0
@export_range(0.0, 0.5, 0.01) var idle_governor_bias: float = 0.12
@export_range(0.0, 0.1, 0.0005) var idle_governor_gain: float = 0.0067
@export_range(0.01, 0.3, 0.01) var fuel_cut_band: float = 0.06

@export_group("Stall")
@export_range(0.1, 3.0, 0.05, "suffix:s") var stall_delay: float = 0.8
@export_range(0.5, 10.0, 0.1, "suffix:s") var restart_delay: float = 2.5

@export var torque_curve: Curve:
	set(value):
		if torque_curve != null and torque_curve.changed.is_connected(_invalidate_lut):
			torque_curve.changed.disconnect(_invalidate_lut)
		torque_curve = value
		if torque_curve != null:
			torque_curve.changed.connect(_invalidate_lut)
		_invalidate_lut()

var _lut: PackedFloat32Array = PackedFloat32Array()


func full_load_torque(rpm: float) -> float:
	if rpm <= 0.0:
		return 0.0
	var n: float = rpm / redline_rpm
	var f: float = _sample_lut(minf(n, 1.0))
	if n > 1.0 - fuel_cut_band:
		f *= clampf((1.0 - n) / fuel_cut_band, 0.0, 1.0)
	return peak_torque_nm * f


func torque(rpm: float, throttle: float) -> float:
	var full: float = full_load_torque(rpm)
	var drag: float = lerpf(engine_brake_low_nm, engine_brake_high_nm, clampf(rpm / redline_rpm, 0.0, 1.3))
	drag *= clampf(rpm / 100.0, 0.0, 1.0)
	return throttle * full - (1.0 - throttle) * drag


func peak_power_kw() -> float:
	var best: float = 0.0
	for i in range(1, 101):
		var rpm: float = redline_rpm * float(i) / 100.0
		best = maxf(best, full_load_torque(rpm) * rpm * SimUnits.RPM_TO_RADS)
	return best / 1000.0


func _invalidate_lut() -> void:
	_lut = PackedFloat32Array()


func _sample_lut(t: float) -> float:
	if _lut.is_empty():
		_build_lut()
	var x: float = clampf(t, 0.0, 1.0) * float(LUT_SIZE)
	var i: int = int(x)
	if i >= LUT_SIZE:
		return _lut[LUT_SIZE]
	return lerpf(_lut[i], _lut[i + 1], x - float(i))


func _build_lut() -> void:
	_lut.resize(LUT_SIZE + 1)
	for i in LUT_SIZE + 1:
		var t: float = float(i) / float(LUT_SIZE)
		if torque_curve != null:
			_lut[i] = clampf(torque_curve.sample_baked(t), 0.0, 1.5)
		else:
			_lut[i] = _default_shape(t)


static func _default_shape(t: float) -> float:
	const PTS: Array[Vector2] = [
		Vector2(0.00, 0.00), Vector2(0.15, 0.25), Vector2(0.31, 0.72),
		Vector2(0.45, 0.95), Vector2(0.60, 1.00), Vector2(0.80, 0.92),
		Vector2(0.90, 0.78), Vector2(1.00, 0.55),
	]
	for i in range(1, PTS.size()):
		if t <= PTS[i].x:
			var a: Vector2 = PTS[i - 1]
			var b: Vector2 = PTS[i]
			return lerpf(a.y, b.y, (t - a.x) / (b.x - a.x))
	return PTS[PTS.size() - 1].y
