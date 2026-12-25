extends Node
class_name ArticulationComponent

var vehicle: VehicleBody
var rear_section: Node2D
var rear_sprite: AnimatedSprite2D
var rear_length: float
var max_articulation: float
var _half_extents: Vector2
var _rear_world_yaw: float = 0.0
var _initialized: bool = false

func setup(t_vehicle: VehicleBody, dims: VehicleDimensions) -> void:
	vehicle = t_vehicle
	rear_length = maxf(float(dims.rear_length_pixel), 1.0)
	max_articulation = deg_to_rad(float(dims.max_articulation_deg))
	_half_extents = Vector2(rear_length, float(dims.width_pixel) * 0.5)
	_rear_world_yaw = vehicle.global_rotation
	_initialized = true

	rear_section = Node2D.new()
	rear_section.name = "RearSection"
	rear_section.position = Vector2(dims.hinge_offset_pixel, 0.0)
	vehicle.add_child(rear_section)
	vehicle.move_child(rear_section, 0)

	var front: AnimatedSprite2D = vehicle.animatedSprite
	var anim: String = vehicle.vehicleType + "_rear"
	rear_sprite = AnimatedSprite2D.new()
	rear_sprite.sprite_frames = front.sprite_frames
	rear_sprite.centered = front.centered
	rear_sprite.rotation = front.rotation
	rear_sprite.scale = front.scale
	rear_sprite.position = Vector2(-rear_length, 0.0)
	rear_section.add_child(rear_sprite)

	if front.sprite_frames.has_animation(anim):
		rear_sprite.animation = anim
	else:
		push_warning("Missing SpriteFrames animation: " + anim)
		rear_sprite.visible = false

func tick(delta: float, _steer_ratio: float) -> void:
	if not _initialized:
		_rear_world_yaw = vehicle.global_rotation
		_initialized = true

	var speed_px: float = vehicle.velocity.length()
	if speed_px > 1.0:
		var fwd_speed: float = vehicle.velocity.dot(Vector2.RIGHT.rotated(vehicle.global_rotation))
		var angle_diff: float = wrapf(vehicle.global_rotation - _rear_world_yaw, -PI, PI)
		var yaw_rate: float = (fwd_speed / rear_length) * sin(angle_diff)
		_rear_world_yaw = wrapf(_rear_world_yaw + yaw_rate * delta, -PI, PI)

	var rel: float = wrapf(_rear_world_yaw - vehicle.global_rotation, -PI, PI)
	rel = clampf(rel, -max_articulation, max_articulation)
	_rear_world_yaw = wrapf(vehicle.global_rotation + rel, -PI, PI)
	rear_section.rotation = rel

func set_rear_heading(global_angle: float) -> void:
	var rel: float = wrapf(global_angle - vehicle.global_rotation, -PI, PI)
	rel = clampf(rel, -max_articulation, max_articulation)
	_rear_world_yaw = wrapf(vehicle.global_rotation + rel, -PI, PI)
	rear_section.rotation = rel

func snap_straight() -> void:
	_rear_world_yaw = vehicle.global_rotation
	rear_section.rotation = 0.0

func set_cargo_frame(frame: int) -> void:
	if rear_sprite == null or rear_sprite.sprite_frames == null:
		return
	var anim: StringName = rear_sprite.animation
	if not rear_sprite.sprite_frames.has_animation(anim):
		return
	var count: int = rear_sprite.sprite_frames.get_frame_count(anim)
	if count <= 1:
		return
	rear_sprite.frame = clampi(frame, 0, count - 1)

func mouse_over_rear() -> bool:
	var local: Vector2 = rear_section.get_local_mouse_position() + Vector2(rear_length, 0.0)
	return Rect2(-_half_extents, _half_extents * 2.0).has_point(local)
