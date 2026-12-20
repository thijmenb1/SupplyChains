extends CharacterBody2D
class_name VehicleBody

@onready var animatedSprite: AnimatedSprite2D = $VehicleSprite
@onready var rearAttatchmentPoint: Marker2D = $RearAttatchmentPoint
@onready var frontAttatchmentPoint: Marker2D = $FrontAttatchmentPoint
@onready var pathDebugLine: Line2D = $PathDebugLine
@onready var front_left_wheel: Node2D = $VehicleSprite/frontLeftTireSprite
@onready var front_right_wheel: Node2D = $VehicleSprite/frontRightTireSprite

@export var use_sim_physics: bool = true
const LEGACY_TYPES: Array[String] = []
var sim: SimVehicle
var driver: VehicleDriver
var sim_accumulator: float = 0.0
var _applied_pos: Vector2
var _applied_rot: float

var vehicleSpecs: VehicleData
var vehicleType: String
var vehicleNumber: int
var vehicleID: String
var parked: bool = false

var drivetrain: DrivetrainComponent
var attachments: AttachmentComponent
var cargo: CargoComponent
var movement: PathMovementComponent
var articulation: ArticulationComponent

func _ready():
	vehicleID = vehicleType + "*" + str(vehicleNumber)
	VehicleManager.register_vehicle(vehicleID, self)
	
	vehicleSpecs = Global.getVehicleProperties(vehicleType)
	if vehicleSpecs == null:
		push_error("Vehicle type is not supported " + str(vehicleType))
		return
		
	_setup_sprite()
	_build_components()
	_setup_sim()
	update_cargo_sprite()
	
	if pathDebugLine:
		pathDebugLine.top_level = true
		pathDebugLine.global_position = Vector2.ZERO
		pathDebugLine.global_rotation = false
	
	if has_node("DayNightLayer"):
		get_node("DayNightLayer").game_second_passed.connect(_on_second_passed)

func _setup_sprite() -> void:
	if vehicleType != "valtra_s416" and vehicleType != "ford_7810":
		front_left_wheel.visible = false
		front_right_wheel.visible = false
	if animatedSprite.sprite_frames.has_animation(vehicleType):
		animatedSprite.play(vehicleType)

func update_cargo_sprite() -> void:
	if cargo == null or not animatedSprite.sprite_frames.has_animation(vehicleType):
		return
	var frame_count: int = animatedSprite.sprite_frames.get_frame_count(vehicleType)
	if frame_count <= 1:
		return
	animatedSprite.frame = clampi(cargo.get_sprite_frame(vehicleType), 0, frame_count - 1)
	if articulation:
		articulation.set_cargo_frame(cargo.get_sprite_frame(vehicleType))

func _build_components() -> void:
	if vehicleSpecs.attachments != null:
		attachments = AttachmentComponent.new()
		add_child(attachments)
		attachments.setup(self, vehicleSpecs.attachments)
	
	if vehicleSpecs.engine != null:
		drivetrain = DrivetrainComponent.new()
		add_child(drivetrain)
		drivetrain.setup(self, vehicleSpecs.engine, vehicleSpecs.mobility, vehicleSpecs.durability)
		drivetrain.out_of_fuel.connect(_on_out_of_fuel)
	
	if vehicleSpecs.transport != null:
		cargo = CargoComponent.new()
		add_child(cargo)
		cargo.setup(self, vehicleSpecs.transport)
		cargo.cargo_changed.connect(update_cargo_sprite)
	
	if vehicleSpecs.dimensions != null and drivetrain != null:
		movement = PathMovementComponent.new()
		add_child(movement)
		movement.setup(self, vehicleSpecs.dimensions, vehicleSpecs.mobility, drivetrain, attachments, front_left_wheel, front_right_wheel, pathDebugLine)

	if vehicleSpecs.dimensions != null and vehicleSpecs.dimensions.articulated:
		articulation = ArticulationComponent.new()
		add_child(articulation)
		articulation.setup(self, vehicleSpecs.dimensions)
		

func get_total_weight() -> float:
	var weight := float(vehicleSpecs.mobility.weight)
	if cargo:
		weight += cargo.cargoWeight
	if attachments:
		weight += attachments.pullingWeight
	return weight

func _physics_process(delta: float) -> void:
	if sim != null:
		return
	if movement:
		movement.tick(delta * Global.speed_tier)

func _setup_sim() -> void:
	if not use_sim_physics or LEGACY_TYPES.has(vehicleType):
		return
	if not VehicleDefinitionFactory.is_simulatable(vehicleSpecs):
		return
	var def: VehicleDefinition = VehicleDefinitionFactory.from_vehicle_data(vehicleSpecs)
	for warning in def.get_validation_warnings():
		push_warning(warning)
	sim = SimVehicle.new()
	sim.setup(def)
	sim.reset(SimUnits.vec_px_to_m(global_position), rotation)
	_applied_pos = global_position
	_applied_rot = rotation
	driver = VehicleDriver.new()
	driver.setup(sim)
	driver.max_speed = float(vehicleSpecs.mobility.vehicle_speed) * SimUnits.KMH_TO_MS
	driver.needs_help.connect(func() -> void: print("%s is stuck and needs help" % vehicleID))
	VehicleSimulator.register(self)
	if cargo != null:
		cargo.cargo_changed.connect(_sync_cargo_to_sim)
		_sync_cargo_to_sim()
	sim.debug_trace_steps = 20

func apply_sim_state(elapsed: float) -> void:
	global_position = SimUnits.vec_m_to_px(sim.pos_m)
	rotation = sim.yaw
	_applied_pos = global_position
	_applied_rot = rotation
	velocity = SimUnits.vec_m_to_px(sim.get_world_velocity())
	if movement != null:
		movement.current_speed = sim.u * SimUnits.PX_PER_M
		movement.is_reversing = sim.is_reversing()
	if front_left_wheel != null:
		front_left_wheel.rotation = sim.wheels[0].steer_angle
		front_right_wheel.rotation = sim.wheels[1].steer_angle
	sim.set_towed_mass(_get_towed_mass())
	if articulation != null:
		articulation.tick(elapsed, sim.steer_angle / maxf(sim.max_steer_rad(), 0.001))

func sync_external_pose() -> void:
	if global_position.distance_squared_to(_applied_pos) > 0.01 \
			or absf(angle_difference(rotation, _applied_rot)) > 0.001:
		sim.reset(SimUnits.vec_px_to_m(global_position), rotation)
		driver.stop()
		_applied_pos = global_position
		_applied_rot = rotation

func _sync_cargo_to_sim() -> void:
	var def: VehicleDefinition = sim.def
	var mass: float = float(cargo.cargoWeight)
	var fill: float = clampf(mass / maxf(def.cargo_capacity_kg, 1.0), 0.0, 1.0)
	sim.set_cargo(mass, def.cargo_bed_center_m, def.cargo_bed_height_m + 0.5 * fill)

func sim_drive_to(world_px: Vector2) -> void:
	var from_cell: Vector2i = Vector2i((global_position / Global.TILE_SIZE).floor())
	var to_cell: Vector2i = Vector2i((world_px / Global.TILE_SIZE).floor())
	var pts: Array[Vector2] = []
	pts.assign(GridManager.get_point_path_open_ends(from_cell, to_cell))
	pts = Global.smooth_path_corners(pts, Global.ON_ROAD_CHAMFER_DISTANCE)
	driver.set_path_px(pts)

func _on_second_passed() -> void:
	if drivetrain and not parked:
		drivetrain.tick_fuel()

func _on_out_of_fuel() -> void:
	velocity = Vector2.ZERO
	if movement:
		movement.current_speed = 0.0
	if driver != null:
		driver.stop()
	Global.show_popup("%s_%s is out of fuel!" % [vehicleType, vehicleNumber])

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var clickable_rect = Rect2(Vector2(-12, -6.5), Vector2(24, 13))
		if clickable_rect.has_point(get_local_mouse_position()) or (articulation != null and articulation.mouse_over_rear()):
			Global.vehicle_ui_selected = vehicleID
			Global.set_deferred("vehicle_ui_open", true)

func _get_towed_mass() -> float:
	if attachments == null:
		return 0.0
	var mass: float = float(attachments.pullingWeight)
	var trailer = attachments.get_hitch()
	if trailer != null and "cargo" in trailer and trailer.cargo != null:
		mass += float(trailer.cargo.cargoWeight)
	return mass
