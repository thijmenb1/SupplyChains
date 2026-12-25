extends RefCounted
class_name ConstructionSite

signal phase_changed(site: ConstructionSite, phase_index: int, phase_data: Dictionary)

var kind: String
var cells: Array[Vector2i] = []
var anchor: Vector2i
var result: Dictionary = {}

var phases: Array[Dictionary] = []
var current_phase_index: int = 0
var phase_progress: float = 0.0
var required_resources: Dictionary = {}
var deliverd_resources: Dictionary = {}

var build_time: float = 5.0
var build_time_left: float = 0.0
var is_complete: bool = false

var paths: Dictionary = {}

var active_workers: Array = []
var work_progress: float = 0.0

func _init(t_kind: String, t_cells: Array[Vector2i], cost_def: Dictionary, t_result: Dictionary, t_phases: Array[Dictionary] = []) -> void:
	kind = t_kind
	cells = t_cells
	anchor = cells[0]
	result = t_result
	phases = t_phases.duplicate(true)

	if not phases.is_empty():
		required_resources = phases[0].get("resources", {}).duplicate()
	else:
		required_resources = (cost_def.get("resources", {}) as Dictionary).duplicate()

	for res in required_resources:
		deliverd_resources[res] = 0

	build_time = cost_def.get("build_time", 5.0)
	build_time_left = build_time

func deposit_resource(resource: String, amount: int) -> void:
	if not required_resources.has(resource):
		return
	var still_needed: int = required_resources[resource] - deliverd_resources.get(resource, 0)
	var accepted: int = min(still_needed, amount)
	if accepted <= 0:
		return
	deliverd_resources[resource] = deliverd_resources.get(resource, 0) + accepted

func withdraw_resource(_resource: String, _amount: int) -> int:
	return 0

func is_fully_supplied() -> bool:
	for res in required_resources:
		if deliverd_resources.get(res, 0) < required_resources[res]:
			return false
	return true

func get_resource_progress(resource: String) -> float:
	if not required_resources.has(resource) or required_resources[resource] <= 0:
		return 1.0
	return float(deliverd_resources.get(resource, 0)) / float(required_resources[resource])

func get_overall_progress() -> float:
	var total_needed := 0
	var total_have := 0
	for res in required_resources:
		total_needed += required_resources[res]
		total_have += min(deliverd_resources.get(res, 0), required_resources[res])
	if total_needed == 0:
		return 1.0
	return float(total_have) / float(total_needed)

func get_current_phase() -> Dictionary:
	if current_phase_index >= phases.size():
		return {}
	return phases[current_phase_index]

func update(delta: float) -> bool:
	if not is_fully_supplied() or not has_required_worker():
		return false

	if phases.is_empty():
		build_time_left -= delta
		return build_time_left <= 0.0

	if current_phase_index >= phases.size():
		return true

	if requires_tool() != "":
		return false
		
	return false

func requires_tool() -> String:
	var phase := get_current_phase()
	return phase.get("tool", "")

func has_required_worker() -> bool:
	var needed_tool := requires_tool()
	if needed_tool == "":
		return true
	return not active_workers.is_empty()

func register_worker(vehicle) -> void:
	if not active_workers.has(vehicle):
		active_workers.append(vehicle)

func unregister_worker(vehicle) -> void:
	active_workers.erase(vehicle)

func set_work_progress(t: float) -> void:
	work_progress = clampf(t, 0.0, 1.0)

func complete_current_phase() -> void:
	phase_progress = 0.0
	work_progress = 0.0
	current_phase_index += 1
	deliverd_resources.clear()
	active_workers.clear()
	if current_phase_index < phases.size():
		required_resources = phases[current_phase_index].get("resources", {}).duplicate()
		phase_changed.emit(self, current_phase_index, phases[current_phase_index])

func to_dict() -> Dictionary:
	return {
		"kind": kind,
		"cells": cells,
		"result": result,
		"required_resources": required_resources,
		"deliverd_resources": deliverd_resources,
		"build_time": build_time,
		"build_time_left": build_time_left,
	}

static func from_dict(d: Dictionary) -> ConstructionSite:
	var t_cells: Array[Vector2i] = []
	t_cells.assign(d["cells"])
	var cost_def := {"resources": d["required_resources"], "build_time": d["build_time"]}
	var site := ConstructionSite.new(d["kind"], t_cells, cost_def, d["result"])
	site.deliverd_resources = d["deliverd_resources"].duplicate()
	site.build_time_left = d["build_time_left"]
	return site
