extends Resource
class_name WheelConfig

@export var wheel_name: StringName = &"wheel"
@export var position: Vector2 = Vector2.ZERO
@export_range(0.15, 1.5, 0.01, "suffix:m") var radius: float = 0.52
@export_range(0.5, 200.0, 0.5, "suffix:kg m^2") var inertia: float = 22.0

@export_group("Drive and steering")
@export var driven: bool = false
@export var steered: bool = false
@export var link_group: int = 0
@export_range(-1.0, 1.0, 0.01) var steer_ratio: float = 1.0

@export_group("Brakes")
@export_range(0.0, 60000.0, 100.0, "suffix:N m") var brake_torque_max: float = 14000.0
@export var has_abs: bool = true

@export_group("Suspension")
@export_range(10000.0, 2000000.0, 1000.0, "suffix:N/m") var spring_rate: float = 250000.0
@export_range(0.0, 200000.0, 500.0, "suffix:N s/m") var damper_rate: float = 24000.0
@export_range(0.05, 0.6, 0.01, "suffix:m") var suspension_travel: float = 0.25

@export_group("Tire and drag")
@export var tire: TireParams
@export_range(0.0, 50.0, 0.1, "suffix:N m s/rad") var bearing_drag: float = 2.0
