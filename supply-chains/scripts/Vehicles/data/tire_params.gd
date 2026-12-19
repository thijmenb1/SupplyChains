extends Resource
class_name TireParams

@export_group("Load")
@export_range(1000.0, 80000.0, 100.0, "suffix:N") var nominal_load_n: float = 25000.0
@export_range(0.0, 0.6, 0.01) var load_sensitivity: float = 0.15

@export_group("Slip stiffness (per unit of normal load)")
@export_range(2.0, 30.0, 0.1) var long_stiffness: float = 12.0
@export_range(2.0, 20.0, 0.1) var lat_stiffness: float = 8.0
@export_range(1.1, 2.5, 0.01) var peak_slip_factor: float = 1.5

@export_group("Grip multipliers")
@export_range(0.3, 2.0, 0.01) var grip_hard: float = 1.0
@export_range(0.3, 2.0, 0.01) var grip_soft: float = 1.0
@export_range(0.2, 1.0, 0.01) var lat_grip_scale: float = 1.0

@export_group("Transient response")
@export_range(0.05, 2.0, 0.01, "suffix:m") var relaxation_length_long: float = 0.3
@export_range(0.1, 3.0, 0.01, "suffix:m") var relaxation_length_lat: float = 0.8
@export_range(0.1, 3.0, 0.05, "suffix:m/s") var low_speed_threshold: float = 1.0

@export_group("Soil interaction")
@export_range(0.3, 2.0, 0.01) var rolling_resistance_scale: float = 1.0
@export_range(0.2, 2.0, 0.01) var sinkage_scale: float = 1.0
