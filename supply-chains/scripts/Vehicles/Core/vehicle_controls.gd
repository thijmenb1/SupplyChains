extends RefCounted
class_name VehicleControls

# Ai controls the only thing it can change

var throttle: float = 0.0 # [0,1]
var brake: float = 0.0 # [0,1]
var steer: float = 0.0 # [-1,1]
var direction: int = 1 # 1 forward, -1 reverse
var manual_gear: int = 0 # 0 is automatic
var hold: bool = false # parking brake

func reset() -> void:
	throttle = 0.0
	brake = 0.0
	steer = 0.0
	direction = 1
	manual_gear = 0
	hold = false
