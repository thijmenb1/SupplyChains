extends Resource
class_name DrivetrainParams

enum DriveMode {
	STANDARD,   
	SKID_STEER,  # Tracked or skid steering
}

@export var drive_mode: DriveMode = DriveMode.STANDARD

@export_group("Ratios")
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([9.2, 6.7, 4.9, 3.57, 2.6, 1.9, 1.38, 1.0])
@export_range(1.0, 20.0, 0.1) var reverse_ratio: float = 8.5
@export_range(1.0, 15.0, 0.05) var final_drive: float = 3.9
@export_range(0.5, 1.0, 0.01) var efficiency: float = 0.9

@export_group("Clutch")
@export_range(100.0, 20000.0, 50.0, "suffix:N m") var clutch_capacity_nm: float = 3200.0
@export_range(0.05, 3.0, 0.05, "suffix:s") var clutch_engage_time: float = 0.7
@export_range(0.02, 1.0, 0.01, "suffix:s") var shift_engage_time: float = 0.15
@export_range(700.0, 3000.0, 10.0, "suffix:rpm") var launch_rpm_max: float = 1250.0

@export_group("Shifting")
@export var auto_shift: bool = true
@export_range(0.05, 2.0, 0.05, "suffix:s") var shift_time: float = 0.4
@export_range(0.1, 5.0, 0.1, "suffix:s") var min_shift_interval: float = 1.2
@export_range(800.0, 6000.0, 10.0, "suffix:rpm") var upshift_rpm_light: float = 1350.0
@export_range(800.0, 6000.0, 10.0, "suffix:rpm") var upshift_rpm_full: float = 1800.0
@export_range(500.0, 4000.0, 10.0, "suffix:rpm") var downshift_rpm_light: float = 800.0
@export_range(500.0, 4000.0, 10.0, "suffix:rpm") var downshift_rpm_full: float = 1000.0
@export_range(500.0, 4000.0, 10.0, "suffix:rpm") var min_rpm_after_upshift: float = 1150.0
@export_range(1, 12) var max_launch_gear: int = 3

@export_group("Differential")
@export_range(0.0, 1.0, 0.01) var diff_lock: float = 0.0

@export_group("Skid steer")
@export_range(0.1, 2.0, 0.05) var skid_steer_torque_factor: float = 0.5
@export_range(0.1, 2.0, 0.05, "suffix:rad/s") var skid_max_yaw_rate: float = 0.5
@export_range(0.1, 1.0, 0.05, "suffix:rad/s") var skid_pivot_yaw_rate: float = 0.35
@export_range(1.0, 20.0, 0.5, "suffix:m") var skid_turn_radius: float = 5.0
