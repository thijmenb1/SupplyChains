extends Node
class_name VehicleDefinition

enum VehicleKind { TRUCK, TRACTOR, DUMP_TRUCK, BULLDOZER, TRAILER, IMPLEMENT }

@export var display_name: String = "Vehicle"
@export var kind: VehicleKind = VehicleKind.TRUCK

@export_group("Mass and geometry")
@export_range(100.0, 200000.0, 10.0, "suffix:kg") var empty_mass_kg: float = 9000.0
@export_range(0.0, 2000000.0, 100.0, "suffix:kg m^2") var yaw_inertia_kgm2: float = 0.0
@export_range(1.0, 40.0, 0.1, "suffix:m") var length_m: float = 8.0
@export_range(0.5, 6.0, 0.05, "suffix:m") var width_m: float = 2.5
@export_range(0.5, 6.0, 0.05, "suffix:m") var height_m: float = 3.2
@export var cog_position_m: Vector2 = Vector2.ZERO
@export_range(0.2, 4.0, 0.05, "suffix:m") var cog_height_m: float = 1.1
@export_range(0.0, 20.0, 0.1, "suffix:m^2") var drag_cda_m2: float = 5.5

@export_group("Coupling points")
@export var hitch_rear_m: Vector2 = Vector2(-3.5, 0.0)
@export var hitch_front_m: Vector2 = Vector2(3.5, 0.0)
@export_range(0.0, 2.0, 0.05, "suffix:m") var hitch_height_m: float = 1.1

@export_group("Steering")
@export_range(0.0, 60.0, 0.5, "suffix:deg") var max_steer_deg: float = 35.0
@export_range(5.0, 180.0, 1.0, "suffix:deg/s") var steer_rate_deg_s: float = 40.0
@export_range(2.0, 60.0, 0.5, "suffix:m/s") var steer_fade_speed_ms: float = 14.0

@export_group("Systems")
@export var wheels: Array[WheelConfig] = []
@export var engine: EngineParams
@export var drivetrain: DrivetrainParams

@export_group("Cargo bed")
@export_range(0.0, 100000.0, 10.0, "suffix:kg") var cargo_capacity_kg: float = 0.0
@export var cargo_bed_center_m: Vector2 = Vector2.ZERO
@export var cargo_bed_size_m: Vector2 = Vector2(6.0, 2.4)
@export_range(0.0, 4.0, 0.05, "suffix:m") var cargo_bed_height_m: float = 1.3


func has_drivetrain() -> bool:
	return engine != null and drivetrain != null


func get_yaw_inertia() -> float:
	if yaw_inertia_kgm2 > 0.0:
		return yaw_inertia_kgm2
	return empty_mass_kg * (length_m * length_m + width_m * width_m) / 12.0


func get_pitch_inertia(total_mass_kg: float) -> float:
	return total_mass_kg * (length_m * length_m + height_m * height_m) / 12.0


func get_roll_inertia(total_mass_kg: float) -> float:
	return total_mass_kg * (width_m * width_m + height_m * height_m) / 12.0


func get_driven_wheel_count() -> int:
	var n: int = 0
	for w in wheels:
		if w != null and w.driven:
			n += 1
	return n


func get_validation_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	if wheels.size() < 2:
		out.append("%s: needs at least 2 wheels." % display_name)
	var driven: int = get_driven_wheel_count()
	if driven > 0 and not has_drivetrain():
		out.append("%s: has driven wheels but no engine/drivetrain." % display_name)
	if driven == 0 and has_drivetrain():
		out.append("%s: has an engine but no driven wheels." % display_name)
	if has_drivetrain():
		var ratios: PackedFloat32Array = drivetrain.gear_ratios
		for i in range(1, ratios.size()):
			if ratios[i] >= ratios[i - 1]:
				out.append("%s: gear_ratios must strictly decrease (index %d)." % [display_name, i])
				break
		if drivetrain.clutch_capacity_nm < engine.peak_torque_nm * 1.1:
			out.append("%s: clutch capacity is below 1.1x engine peak torque." % display_name)
		if drivetrain.drive_mode == DrivetrainParams.DriveMode.SKID_STEER:
			var left: int = 0
			var right: int = 0
			for w in wheels:
				if w != null and w.driven:
					if w.position.y < 0.0:
						left += 1
					else:
						right += 1
			if left == 0 or right == 0:
				out.append("%s: skid steer needs driven wheels/patches on both sides." % display_name)
	for w in wheels:
		if w == null:
			out.append("%s: a wheel slot is empty." % display_name)
	return out
