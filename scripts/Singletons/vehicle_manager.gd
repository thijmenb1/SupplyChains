extends Node

var vehicles: Dictionary = {}
var vehicle_layer: Node2D
@onready var camera: Camera2D

const VEHICLE_SCENE := preload("res://scenes/Vehicles/vehicle.tscn")
const TRAILER_SCENE := preload("res://scenes/Vehicles/trailer.tscn")

var garage := {
	"valtra_s416": [],
	"ford_7810": [],
	"liebherr_ta230_lintronic": [],
	"flatbedTruck": [],
	"cementMixerTruck": [],
	"Vögele_Super_1603-3i": [],
	"Komatsu_D65PXI": [],
	"Volvo_EC300DL": [],
	"flatbedTrailer": [],
	"bulkTrailer": []
}

func _ready() -> void:
	print("VehicleManager loaded")

func register_vehicle(vehicle_id: String, Vehicle: Node2D) -> void:
	vehicles[vehicle_id] = Vehicle
	print("Registered vehicle: ", vehicle_id)

func get_vehicle(vehicle_id: String) -> Node2D:
	if vehicles.has(vehicle_id):
		return vehicles[vehicle_id]
	push_error("Vehicle not found: ", vehicle_id)
	return null

func get_vehicle_specs(vehicle_id: String) -> Dictionary:
	var Vehicle = get_vehicle(vehicle_id)
	if not Vehicle:
		return {}
	
	var specs: Dictionary = {"totalWeight": Vehicle.get_total_weight()}
	if Vehicle.drivetrain:
		specs["fuel"] = Vehicle.drivetrain.fuel
		specs["healt"] = Vehicle.drivetrain.health
		specs["engineLoad"] = Vehicle.drivetrain.engineLoad
	if Vehicle.cargo:
		specs["cargo"] = Vehicle.cargo.cargo
		specs["cargoWeight"] = Vehicle.cargo.cargoWeight
		specs["cargoVolume"] = Vehicle.cargo.cargoVolume
	if Vehicle.attachments:
		specs["attachmentPoints"] = Vehicle.attachments.points
		specs["pullingWeight"] = Vehicle.attachments.pullingWeight
	specs["totalWeigth"] = Vehicle.get_total_weight()
	return specs

func getVehicleProperties(vehicle_type: String) -> VehicleData:
	var resource = load("res://scripts/Vehicles/VehicleTypes/%s.tres" % vehicle_type)
	if resource == null:
		push_error("Failed to load vehicle type: " + vehicle_type)
		return null
	return resource

func remove_vehicle(vehicle_id: String) -> void:
	vehicles.erase(vehicle_id)

func get_all_vehicles() -> Dictionary:
	return vehicles.duplicate()

func focus_on_vehilce(vehicle_id: String) -> void:
	var Vehicle = get_vehicle(vehicle_id)
	if Vehicle != null:
		var Vehilce_coords = Vehicle.global_position
		camera.following = true
		camera.follow_vehilce(Vehilce_coords)

func spawn_vehicle(vehicle_type: String) -> Node:
	if vehicle_layer == null:
		push_error("VehicleManager.vehicle_layer not set, cant spawn vehicle")
		return null
	
	var spawn_tile: Vector2i = GridManager.get_free_base_tile()
	if spawn_tile == Vector2i(-1, -1):
		push_error("No free base tile can't spawn vehicle")
		return null
	
	var props: VehicleData = getVehicleProperties(vehicle_type)
	var is_trailer: bool = props.general.is_trailer
	var scene: PackedScene = TRAILER_SCENE if is_trailer else VEHICLE_SCENE
	
	var instance := scene.instantiate()
	instance.vehicleType = vehicle_type
	instance.vehicleNumber = garage[vehicle_type].size() + 1
	instance.global_position = spawn_tile * Global.TILE_SIZE + Vector2i(Global.TILE_SIZE / 2, Global.TILE_SIZE / 2)
	
	GridManager.occupied_base_tiles[spawn_tile] = true
	vehicle_layer.add_child(instance)
	
	if instance.get("movement") != null:
		instance.movement.home_tile = spawn_tile
		instance.movement.has_home_tile = true
	
	if instance is Trailer:
		instance.set_base(instance.global_position)
	
	garage[vehicle_type].append(instance)
	return instance

func restore_vehicle(vehicle_type: String, vehicle_number: int, pos: Vector2, rot: float) -> Node:
	if vehicle_layer == null:
		return null
	var props: VehicleData = getVehicleProperties(vehicle_type)
	if props == null:
		return null
	var scene: PackedScene = TRAILER_SCENE if props.general.is_trailer else VEHICLE_SCENE
	var instance := scene.instantiate()
	instance.vehicleType = vehicle_type
	instance.vehicleNumber = vehicle_number
	vehicle_layer.add_child(instance)
	instance.global_position = pos
	instance.global_rotation = rot
	garage[vehicle_type].append(instance)
	return instance
