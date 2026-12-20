extends Node

const MAX_STEP: float = 0.1
const LOD_INTERVAL: Array[float] = [0.0, 1.0 / 15.0, 0.1]
const VIEW_MARGIN_PX: float = 200.0

var terrain: TerrainProvider
var vehicles: Array[Node] = []
var _view_rect: Rect2 = Rect2()


func register(body: Node) -> void:
	if not vehicles.has(body):
		vehicles.append(body)
		body.sim.terrain = terrain
		body.tree_exiting.connect(unregister.bind(body))


func unregister(body: Node) -> void:
	vehicles.erase(body)


func set_terrain(provider: TerrainProvider) -> void:
	terrain = provider
	for body in vehicles:
		body.sim.terrain = provider


func _physics_process(delta: float) -> void:
	var tier: float = Global.speed_tier
	if tier <= 0.0 or vehicles.is_empty():
		return
	var game_dt: float = delta * tier
	_view_rect = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	_view_rect = _view_rect.grow(VIEW_MARGIN_PX)

	for body in vehicles:
		body.sync_external_pose()
		var lod: int = 0
		if not _view_rect.has_point(body.global_position):
			var parked: bool = absf(body.sim.u) < 0.3 and body.driver.state != VehicleDriver.State.DRIVING
			lod = 2 if parked else 1
		body.sim.fx_enabled = lod == 0
		body.sim_accumulator += game_dt
		if body.sim_accumulator < LOD_INTERVAL[lod]:
			continue
		var steps: int = maxi(ceili(body.sim_accumulator / MAX_STEP), 1)
		var dt: float = body.sim_accumulator / float(steps)
		body.sim_accumulator = 0.0
		for i in steps:
			body.driver.update(dt)
			body.sim.step(dt, body.driver.controls)
		body.apply_sim_state(float(steps) * dt)
