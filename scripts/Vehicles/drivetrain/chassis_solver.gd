class_name ChassisSolver
extends RefCounted

var _wheels: Array[SimWheel] = []
var _members: Array = []
var _group_of: PackedInt32Array = PackedInt32Array()
var _g_a: PackedFloat64Array = PackedFloat64Array()
var _g_b: PackedFloat64Array = PackedFloat64Array()
var _g_w: PackedFloat64Array = PackedFloat64Array()
var _g_p: PackedFloat64Array = PackedFloat64Array()
var _g_cv: PackedVector3Array = PackedVector3Array()
var _g_q: PackedVector3Array = PackedVector3Array()
var _g_driven: PackedByteArray = PackedByteArray()
var _m: PackedFloat64Array = PackedFloat64Array()

func setup(wheels: Array[SimWheel]) -> void:
	_wheels = wheels
	_members.clear()
	_group_of.resize(wheels.size())
	var link_ids: Dictionary = {}
	for i in wheels.size():
		var link: int = wheels[i].config.link_group
		var g: int = 0
		if link > 0 and link_ids.has(link):
			g = link_ids[link]
		else:
			g = _members.size()
			_members.append([])
			if link > 0:
				link_ids[link] = g
		_group_of[i] = g
		_members[g].append(i)
	var ng: int = _members.size()
	_g_a.resize(ng)
	_g_b.resize(ng)
	_g_w.resize(ng)
	_g_p.resize(ng)
	_g_cv.resize(ng)
	_g_q.resize(ng)
	_g_driven.resize(ng)
	for g in ng:
		_g_driven[g] = 1 if wheels[_members[g][0]].config.driven else 0
	_m.resize(9)


func solve(dt: float, mass_x: float, mass_y: float, inertia_z: float, f_ext: Vector3, k_ext: Vector2,
		t_in: float, i_r: float, diff_lock: float) -> Vector3:
	var ng: int = _members.size()
	for g in ng:
		_g_a[g] = 0.0
		_g_b[g] = 0.0
		_g_w[g] = 0.0
		_g_cv[g] = Vector3.ZERO

	for i in _wheels.size():
		var w: SimWheel = _wheels[i]
		var c: float = w.cos_steer
		var s: float = w.sin_steer
		w.n0 = Vector3(c, s, w.xl * s - w.yl * c)
		w.n1 = Vector3(-s, c, w.xl * c + w.yl * s)
		w.scratch_a = w.effective_inertia(dt)
		w.scratch_b = dt * (w.drive_weight * t_in + w.extra_drive_torque - w.radius * w.fx)
		w.cv = w.n0 * (dt * w.k_omega)
		var gi: int = _group_of[i]
		_g_a[gi] += w.scratch_a
		_g_b[gi] += w.scratch_b
		_g_w[gi] += w.drive_weight
		_g_cv[gi] += w.cv

	var sum_wb: float = 0.0
	var sum_w2a: float = 0.0
	var sum_b: float = 0.0
	var sum_a: float = 0.0
	var sum_wc := Vector3.ZERO
	var sum_c := Vector3.ZERO
	var any_driven: bool = false
	for g in ng:
		if _g_driven[g] == 0:
			continue
		any_driven = true
		sum_wb += _g_w[g] * _g_b[g] / _g_a[g]
		sum_wc += _g_cv[g] * (_g_w[g] / _g_a[g])
		sum_w2a += _g_w[g] * _g_w[g] / _g_a[g]
		sum_b += _g_b[g]
		sum_c += _g_cv[g]
		sum_a += _g_a[g]

	var den_open: float = 1.0 + i_r * sum_w2a
	var d0: float = sum_wb / den_open
	var d1: Vector3 = sum_wc / den_open
	var l0: float = 0.0
	var l1 := Vector3.ZERO
	if any_driven:
		l0 = sum_b / (sum_a + i_r)
		l1 = sum_c / (sum_a + i_r)

	for g in ng:
		if _g_driven[g] != 0:
			var p_open: float = (_g_b[g] - _g_w[g] * i_r * d0) / _g_a[g]
			var q_open: Vector3 = (_g_cv[g] - d1 * (_g_w[g] * i_r)) / _g_a[g]
			_g_p[g] = lerpf(p_open, l0, diff_lock)
			_g_q[g] = q_open.lerp(l1, diff_lock)
		else:
			_g_p[g] = _g_b[g] / _g_a[g]
			_g_q[g] = _g_cv[g] / _g_a[g]

	_m.fill(0.0)
	_m[0] = mass_x / dt + k_ext.x
	_m[4] = mass_y / dt + k_ext.y
	_m[8] = inertia_z / dt
	var rhs: Vector3 = f_ext
	for i in _wheels.size():
		var w: SimWheel = _wheels[i]
		w.scratch_p = _g_p[_group_of[i]]
		w.q = _g_q[_group_of[i]]
		var f_long: float = w.fx + w.fx_roll + w.k_omega * w.scratch_p
		for a in 3:
			var n0a: float = w.n0[a]
			var n1a: float = w.n1[a]
			for b in 3:
				_m[a * 3 + b] += w.k_vx * n0a * w.n0[b] + w.k_vy * n1a * w.n1[b] - w.k_omega * n0a * w.q[b]
			rhs[a] += n0a * f_long + n1a * w.fy
	var dq: Vector3 = _solve3(rhs)

	for w: SimWheel in _wheels:
		w.drive_torque = w.drive_weight * t_in
		w.apply_omega(dt, w.omega + w.scratch_p + w.q.dot(dq), w.scratch_a)
	return dq


func _solve3(rhs: Vector3) -> Vector3:
	var a: Array = [
		[_m[0], _m[1], _m[2], rhs.x],
		[_m[3], _m[4], _m[5], rhs.y],
		[_m[6], _m[7], _m[8], rhs.z]]
	for col in 3:
		var piv: int = col
		for row in range(col + 1, 3):
			if absf(a[row][col]) > absf(a[piv][col]):
				piv = row
		var tmp: Array = a[col]
		a[col] = a[piv]
		a[piv] = tmp
		for row in range(col + 1, 3):
			var f: float = a[row][col] / a[col][col]
			for k in range(col, 4):
				a[row][k] -= f * a[col][k]
	var x2: float = a[2][3] / a[2][2]
	var x1: float = (a[1][3] - a[1][2] * x2) / a[1][1]
	var x0: float = (a[0][3] - a[0][1] * x1 - a[0][2] * x2) / a[0][0]
	return Vector3(x0, x1, x2)

func get_group_count() -> int:
	return _members.size()
