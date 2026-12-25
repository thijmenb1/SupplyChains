class_name VehicleDefinitionFactory
extends RefCounted

const BOGIE_SPACING_M: float = 1.35
const GEAR_STEP: float = 1.22
const FINAL_DRIVE: float = 5.0
const DEFAULT_PRESSURE_KPA: float = 100.0


static func is_simulatable(data) -> bool:
	if data == null or data.engine == null or data.mobility == null or data.dimensions == null:
		return false
	if float(data.engine.horse_power) <= 0.0:
		return false
	var d: String = str(data.mobility.drive_type).to_upper()
	if d.contains("TRACK"):
		return true
	var re := RegEx.new()
	re.compile("\\d+\\s*[X×]\\s*\\d+")
	if re.search(d) != null:
		return true
	return d.contains("2WD") or d.contains("4WD") or d.contains("AWD") or d.contains("RWD") or d.contains("FWD")


static func from_vehicle_data(data) -> VehicleDefinition:
	var mob = data.mobility
	var dim = data.dimensions
	var def := VehicleDefinition.new()

	var mass: float = float(mob.weight)
	var height: float = float(dim.height)
	var vclass: String = str(data.general.vehicle_class).to_lower()
	var layout: Dictionary = _parse_drive(str(mob.drive_type), int(mob.tire_count))
	var tracked: bool = layout["tracked"]
	var is_ag: bool = vclass.contains("tractor")
	var wheelbase: float = float(dim.wheelbase_meter)
	if wheelbase <= 0.0:
		wheelbase = 0.55 * float(dim.length_meter)

	def.display_name = str(data.general.vehicle_name)
	def.kind = VehicleDefinition.VehicleKind.TRUCK
	if is_ag:
		def.kind = VehicleDefinition.VehicleKind.TRACTOR
	elif tracked:
		def.kind = VehicleDefinition.VehicleKind.BULLDOZER
	elif vclass.contains("dump"):
		def.kind = VehicleDefinition.VehicleKind.DUMP_TRUCK
	def.empty_mass_kg = mass
	def.length_m = float(dim.length_meter)
	def.width_m = float(dim.width_meter)
	def.height_m = height
	def.cog_height_m = 0.33 * height
	def.drag_cda_m2 = 0.64 * def.width_m * height

	if tracked:
		def.max_steer_deg = 0.0
	else:
		var turn_r: float = float(mob.turning_radius)
		if turn_r <= 0.5:
			turn_r = 2.0 * wheelbase
		def.max_steer_deg = rad_to_deg(atan(wheelbase / turn_r))
		def.steer_rate_deg_s = 50.0 if is_ag else 40.0

	if data.attachments != null:
		def.hitch_front_m = Vector2(data.attachments.front_attachment_point_coords) / SimUnits.PX_PER_M
		def.hitch_rear_m = Vector2(data.attachments.rear_attachment_point_coords) / SimUnits.PX_PER_M
	def.hitch_height_m = 0.45 * height
	if "transport" in data and data.transport != null:
		def.cargo_capacity_kg = float(data.transport.cargo_weight_capacity)
		def.cargo_bed_center_m = Vector2(-0.1 * def.length_m, 0.0)
		def.cargo_bed_size_m = Vector2(0.8 * def.length_m, 0.9 * def.width_m)
		var tall_load: bool = vclass.contains("cement") or vclass.contains("mixer") or vclass.contains("tank")
		def.cargo_bed_height_m = (0.57 if tall_load else 0.37) * height

	_build_wheels(def, data, mass, wheelbase, height, layout, is_ag)
	if tracked:
		def.yaw_inertia_kgm2 = mass * (pow(1.3 * wheelbase, 2.0) + def.width_m * def.width_m) / 12.0
	def.cog_position_m = Vector2.ZERO if tracked else Vector2(-0.08 * wheelbase, 0.0)

	def.engine = _build_engine(float(data.engine.horse_power), float(data.engine.torque), is_ag or tracked)
	def.drivetrain = _build_drivetrain(def, float(mob.vehicle_speed), tracked, is_ag)
	return def


static func _parse_drive(drive_type: String, tire_count: int) -> Dictionary:
	var d: String = drive_type.to_upper()
	var tracked: bool = d.contains("TRACK")
	var positions: int = maxi(tire_count, 2)
	var driven: int = positions
	var re := RegEx.new()
	re.compile("(\\d+)\\s*[X×]\\s*(\\d+)")
	var m: RegExMatch = re.search(d)
	if m != null:
		positions = maxi(int(m.get_string(1)), 2)
		driven = clampi(int(m.get_string(2)), 2, positions)
	elif not tracked and not (d.contains("4WD") or d.contains("AWD") or d.contains("ALL")):
		driven = 2
	return {"tracked": tracked, "positions": positions, "driven": driven}


static func _build_wheels(def: VehicleDefinition, data, mass: float, wheelbase: float, height: float,
		layout: Dictionary, is_ag: bool) -> void:
	var mob = data.mobility
	var area: float = float(mob.contact_area)
	var pressure_kpa: float = DEFAULT_PRESSURE_KPA
	if area > 0.0:
		pressure_kpa = mass * SimUnits.GRAVITY / area / 1000.0
	var tracked: bool = layout["tracked"]
	var tire := TireParams.new()
	tire.grip_hard = lerpf(0.9, 1.05, clampf(float(mob.traction), 0.0, 1.0))
	tire.grip_soft = lerpf(1.0, 1.35, clampf(float(mob.offroad_capability), 0.0, 1.0))
	tire.sinkage_scale = clampf(pressure_kpa / 100.0, 0.5, 1.5)
	if tracked:
		tire.long_stiffness = 14.0
		tire.lat_stiffness = 12.0
		tire.lat_grip_scale = 0.5
		tire.grip_soft = 1.5
		tire.relaxation_length_lat = 0.4

	if tracked:
		var per_side: int = 6
		var half_len: float = 0.5 * wheelbase
		for side in [-1.0, 1.0]:
			for i in per_side:
				var cfg := _make_wheel(mass, per_side * 2, 0.4, tire, true, false, 1.0)
				cfg.position = Vector2(lerpf(half_len, -half_len, float(i) / float(per_side - 1)), side * 0.36 * def.width_m)
				cfg.wheel_name = StringName("track_%s_%d" % ["L" if side < 0.0 else "R", i])
				cfg.link_group = 1 if side < 0.0 else 2
				def.wheels.append(cfg)
		return

	var positions: int = layout["positions"]
	var axles: int = maxi(positions / 2, 1)
	var driven_axles: int = clampi(int(layout["driven"]) / 2, 1, axles)
	var r_rear: float = 0.28 * height if is_ag else clampf(0.155 * height, 0.35, 0.75)
	var r_front: float = 0.78 * r_rear if is_ag else r_rear
	var n_rear: int = maxi(axles - 1, 1)
	var track_y: float = 0.36 * def.width_m
	for a in axles:
		var is_front: bool = a == 0
		var x: float = 0.5 * wheelbase
		if not is_front:
			x = -0.5 * wheelbase - BOGIE_SPACING_M * (float(a - 1) - 0.5 * float(n_rear - 1))
		var driven: bool = a >= axles - driven_axles or driven_axles >= axles
		for side in [-1.0, 1.0]:
			var cfg := _make_wheel(mass, positions, r_front if is_front else r_rear, tire, driven, is_front,
				0.8 if (is_ag and is_front) else (1.3 if is_ag else 1.0))
			cfg.position = Vector2(x, side * track_y)
			cfg.wheel_name = StringName("axle%d_%s" % [a, "L" if side < 0.0 else "R"])
			def.wheels.append(cfg)


static func _make_wheel(mass: float, count: int, radius: float, tire: TireParams,
		driven: bool, steered: bool, mass_factor: float) -> WheelConfig:
	var cfg := WheelConfig.new()
	var share: float = mass / float(count)
	var wheel_mass: float = 0.1 * share * mass_factor
	cfg.radius = radius
	cfg.inertia = maxf(0.5 * wheel_mass * radius * radius, 1.0)
	cfg.driven = driven
	cfg.steered = steered
	cfg.brake_torque_max = 0.8 * share * SimUnits.GRAVITY * radius
	cfg.spring_rate = share * SimUnits.GRAVITY / 0.06
	cfg.damper_rate = 2.0 * 0.3 * sqrt(cfg.spring_rate * share)
	cfg.suspension_travel = 0.2
	var t: TireParams = tire.duplicate()
	t.nominal_load_n = share * SimUnits.GRAVITY
	cfg.tire = t
	return cfg


static func _build_engine(horse_power: float, torque_nm: float, heavy_idle: bool) -> EngineParams:
	var e := EngineParams.new()
	e.peak_torque_nm = torque_nm
	e.idle_rpm = 750.0 if heavy_idle else 650.0
	e.stall_rpm = 400.0 if heavy_idle else 350.0
	e.inertia_kgm2 = clampf(torque_nm / 700.0, 1.0, 8.0)
	e.engine_brake_low_nm = 0.03 * torque_nm
	e.engine_brake_high_nm = 0.17 * torque_nm
	var target_kw: float = horse_power * 0.7355
	var best_rpm: float = 2100.0
	var best_err: float = INF
	var rpm: float = 1600.0
	while rpm <= 3200.0:
		e.redline_rpm = rpm
		var err: float = absf(e.peak_power_kw() - target_kw)
		if err < best_err:
			best_err = err
			best_rpm = rpm
		rpm += 10.0
	e.redline_rpm = best_rpm
	e.peak_torque_rpm = 0.6 * best_rpm
	return e


static func _build_drivetrain(def: VehicleDefinition, top_speed_kmh: float, tracked: bool, is_ag: bool) -> DrivetrainParams:
	var e: EngineParams = def.engine
	var p := DrivetrainParams.new()
	var inv_sum: float = 0.0
	var count: int = 0
	for w in def.wheels:
		if w.driven:
			inv_sum += 1.0 / w.radius
			count += 1
	var r_eff: float = float(count) / inv_sum if count > 0 else 0.5
	var top_kmh: float = maxf(top_speed_kmh, 3.0)
	var ratio_top: float = (0.99 * e.redline_rpm * SimUnits.RPM_TO_RADS) / (top_kmh / 3.6 / r_eff)
	var crawl_kmh: float = minf(2.5 if (is_ag or tracked) else 4.0, 0.4 * top_kmh)
	var ratio_first: float = (e.idle_rpm * SimUnits.RPM_TO_RADS) / (crawl_kmh / 3.6 / r_eff)
	var n: int = clampi(roundi(log(ratio_first / ratio_top) / log(GEAR_STEP)) + 1, 6, 16)
	var step: float = pow(ratio_first / ratio_top, 1.0 / float(n - 1))
	var ratios := PackedFloat32Array()
	for i in n:
		ratios.append(ratio_first / FINAL_DRIVE / pow(step, float(i)))
	p.gear_ratios = ratios
	p.final_drive = FINAL_DRIVE
	p.reverse_ratio = ratios[int(float(n) * 0.4)]
	p.clutch_capacity_nm = 1.4 * e.peak_torque_nm
	p.launch_rpm_max = e.peak_torque_rpm
	p.shift_time = 0.3
	p.min_shift_interval = 0.8
	p.upshift_rpm_light = 0.62 * e.redline_rpm
	p.upshift_rpm_full = 0.85 * e.redline_rpm
	p.downshift_rpm_light = 0.45 * e.redline_rpm
	p.downshift_rpm_full = 0.75 * e.peak_torque_rpm
	p.min_rpm_after_upshift = 0.9 * e.peak_torque_rpm
	p.max_launch_gear = 2 if is_ag else 3
	if tracked:
		p.drive_mode = DrivetrainParams.DriveMode.SKID_STEER
	return p
