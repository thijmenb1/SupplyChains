extends Node
class_name BuildToolController

@export var road_layer: TileMapLayer
@export var preview_layer: TileMapLayer
@export var road_network: Node2D

var selected_terrain_set: int = 0
var selected_cell: Vector2i = Vector2i.ZERO

var is_dragging_left: bool = false
var is_dragging_right: bool = false
var last_drag_cell: Vector2i = Vector2i(-9999, -9999)

var airstrip_start: Vector2i = Vector2i(-9999, -9999)
var airstrip_dragging: bool = false
var airstrip_edit_index: int = -1
var airstrip_edit_axis: String = ""
const AIRSTRIP_GRAB_TOLERANCE: int = 2
const AIRSTRIP_MIN_LENGTH: int = 30
const AIRSTRIP_WIDTH: int = 3
const AIRSTRIP_MIN_DRAG: int = 5

var taxiway_start: Vector2i = Vector2i(-9999, -9999)
var taxiway_dragging: bool = false
const TAXIWAY_WIDTH: int = 2

enum RoadStep { IDLE, SET_CONTROL, SET_END }
var road_step: RoadStep = RoadStep.IDLE
var road_start_pos: Vector2 = Vector2.ZERO
var road_control_pos: Vector2 = Vector2.ZERO
var _road_preview: Line2D

func _ready() -> void:
	_road_preview = Line2D.new()
	_road_preview.width = RoadNetwork.ROAD_WIDTH_PX
	_road_preview.default_color = Color(1, 1, 1, 0.4)
	_road_preview.begin_cap_mode = Line2D.LINE_CAP_BOX
	_road_preview.end_cap_mode = Line2D.LINE_CAP_BOX
	_road_preview.joint_mode = Line2D.LINE_JOINT_SHARP
	_road_preview.sharp_limit = 2.0
	_road_preview.antialiased = false
	_road_preview.z_index = 100
	add_child(_road_preview)

func _process(_delta: float) -> void:
	if road_layer == null:
		return

	selected_cell = road_layer.local_to_map(road_layer.get_global_mouse_position())
	
	apply_build_stage_tool()
	
	if preview_layer:
		preview_layer.clear()
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			preview_tile()

	if Global.build_stage == Global.BuildStage.READY:
		_handle_hotkeys()

	if road_step != RoadStep.IDLE and Global.clickMode == "place_terrainSet" and road_network != null:
		var mouse_pos: Vector2 = road_network.snap_to_tile(road_layer.get_global_mouse_position())
		var s: Vector2 = road_network.snap_to_tile(road_start_pos)
		if road_step == RoadStep.SET_CONTROL:
			_road_preview.points = PackedVector2Array([s, mouse_pos])
		elif road_step == RoadStep.SET_END:
			_road_preview.points = road_network.build_curved_road(s, road_control_pos, mouse_pos).get_baked_points()
	else:
		_road_preview.points = PackedVector2Array()

func apply_build_stage_tool() -> void:
	match Global.build_stage:
		Global.BuildStage.PLACE_RESOURCE_BOX:
			Global.selected_factory_type = "resourceBox"
			Global.clickMode = "place_factory"
			Global.baseBuild = false
		Global.BuildStage.PLACE_RUNWAY:
			selected_terrain_set = 0
			Global.selected_terrain = Tiles.AIRSTRIP_DIRT
			Global.clickMode = "place_airstrip"
			Global.baseBuild = false
		Global.BuildStage.PLACE_TERMINAL:
			Global.selected_factory_type = "cargoTerminal"
			Global.clickMode = "place_factory"
			Global.baseBuild = false
		Global.BuildStage.PLACE_TAXIWAY:
			selected_terrain_set = 0
			Global.selected_terrain = Tiles.AIRSTRIP_DIRT
			Global.clickMode = "place_taxiway"
			Global.baseBuild = false
			if Global.has_taxiway_connection():
				Global.advance_build_stage()
		Global.BuildStage.PLACE_BASE_TILES:
			selected_terrain_set = 0
			Global.selected_terrain = Tiles.BASE
			Global.clickMode = "place_terrainSet"
			Global.baseBuild = false
		Global.BuildStage.READY:
			Global.baseBuild = true

func _handle_hotkeys() -> void:
	if Input.is_action_just_pressed("select_1"):
		selected_terrain_set = 0
		Global.selected_terrain = Tiles.SINGEL_ROAD_GRAVEL
		Global.selcted_tile = Vector2i(1, 5)
		Global.clickMode = "place_terrainSet"
	if Input.is_action_just_pressed("select_2"):
		selected_terrain_set = 0
		Global.selected_terrain = Tiles.SINGEL_ROAD_CEMENT
		Global.selcted_tile = Vector2i(1, 7)
		Global.clickMode = "place_terrainSet"
	if Input.is_action_just_pressed("select_3"):
		selected_terrain_set = 0
		Global.selected_terrain = Tiles.SINGEL_ROAD_ASPHALT
		Global.selcted_tile = Vector2i(1, 9)
		Global.clickMode = "place_terrainSet"
	if Input.is_action_just_pressed("select_4"):
		selected_terrain_set = 0
		Global.selected_terrain = Tiles.BASE
		Global.selcted_tile = Vector2i(0, 19)
		Global.clickMode = "place_terrainSet"
	if Input.is_action_just_pressed("select_5"):
		Global.selcted_tile = Vector2i(0, 0)
		Global.selected_factory_type = "blast"
		ConstructionManager.show_factory_cost("blast")
		Global.clickMode = "place_factory"

func handle_input(event: InputEvent) -> void:
	if road_layer == null:
		return
	selected_cell = road_layer.local_to_map(road_layer.get_global_mouse_position())

	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			Global.factory_ui_open = false
			Global.vehicle_ui_open = false
			if event.button_index == MOUSE_BUTTON_LEFT and Global.clickMode != "place_factory":
				var building = GridManager.get_building_at(selected_cell)
				if building is FactoryInstance:
					Global.factory_ui_selected = building.factory_name
					Global.factory_ui_open = true

		if event.button_index == MOUSE_BUTTON_LEFT:
			if Global.clickMode == "place_airstrip":
				if event.pressed:
					start_airstrip_drag()
				else:
					commit_airstrip_drag()
			elif Global.clickMode == "place_taxiway":
				if event.pressed:
					start_taxiway_drag()
				else:
					commit_taxiway_drag()
			elif Global.clickMode == "place_factory":
				place_factory()
			elif Global.clickMode == "place_terrainSet" and Global.selected_terrain in [Tiles.SINGEL_ROAD_GRAVEL, Tiles.SINGEL_ROAD_CEMENT, Tiles.SINGEL_ROAD_ASPHALT]:
				if event.pressed and not Global.mouseIsOVerUI:
					_handle_spline_road_click()
			else:
				paint_road()
				last_drag_cell = selected_cell
				is_dragging_left = event.pressed
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if road_step != RoadStep.IDLE:
				if event.pressed:
					road_step = RoadStep.IDLE
				return
			if Global.clickMode == "place_factory":
				demolish_factory()
				return
			erase_road()
			last_drag_cell = selected_cell
			is_dragging_right = event.pressed

	elif event is InputEventMouseMotion:
		if selected_cell != last_drag_cell:
			last_drag_cell = selected_cell
			if is_dragging_left:
				paint_road()
			elif is_dragging_right:
				erase_road()

func _handle_spline_road_click() -> void:
	var mouse_pos: Vector2 = road_network.snap_to_tile(road_layer.get_global_mouse_position())
	match road_step:
		RoadStep.IDLE:
			road_start_pos = mouse_pos
			road_step = RoadStep.SET_CONTROL
		RoadStep.SET_CONTROL:
			road_control_pos = mouse_pos
			road_step = RoadStep.SET_END
		RoadStep.SET_END:
			var edge_id: int = road_network.add_road_edge(
				road_start_pos, mouse_pos, Global.selected_terrain,
				Vector2.ZERO, Vector2.ZERO, road_control_pos, false
			)
			if edge_id != -1:
				var cells: Array[Vector2i] = road_network.get_edge_cells(edge_id)
				var result: Dictionary = {
					"is_spline_road": true,
					"edge_id": edge_id,
					"road_type": Global.selected_terrain,
				}
				ConstructionManager.start_construction("road", cells, {}, result)
			road_step = RoadStep.IDLE

func paint_road() -> void:
	if Global.clickMode == "highlight" or Global.mouseIsOVerUI:
		return
	if GridManager.get_building_at(selected_cell) != null:
		return
	if selected_cell in GridManager.baseTiles:
		if not selected_cell in GridManager.occupied_base_tiles:
			GridManager.baseTiles.erase(selected_cell)
		else:
			return

	for existing in Global.factorys:
		if existing["grid_pos"] == selected_cell:
			Global.factorys.erase(existing)

	if Global.clickMode == "place_terrainSet":
		if Global.selected_terrain in [Tiles.SINGEL_ROAD_GRAVEL, Tiles.SINGEL_ROAD_CEMENT, Tiles.SINGEL_ROAD_ASPHALT]:
			var result: Dictionary = {
				"terrain_set": selected_terrain_set,
				"terrain": Tiles.ROAD_TERRAIN,
				"is_colored_road": true,
				"road_color": Global.selected_terrain,
			}
			ConstructionManager.start_construction("road", [selected_cell], {}, result)
		else:
			road_layer.set_cells_terrain_connect([selected_cell], selected_terrain_set, Global.selected_terrain, false)
			GridManager.astar.set_point_weight_scale(selected_cell, 1.0)
			if Global.selected_terrain == Tiles.BASE and not GridManager.baseTiles.has(selected_cell):
				GridManager.baseTiles.append(selected_cell)
				if Global.build_stage == Global.BuildStage.PLACE_BASE_TILES and GridManager.baseTiles.size() >= Global.BASE_TILES_REQUIRED:
					Global.advance_build_stage()
					Global.spawn_starter_vehicles()
	elif Global.clickMode == "place_tile":
		road_layer.set_cell(selected_cell, Tiles.ROAD_SOURCE, Global.selcted_tile)

	RouteManager.update_path_reachability()
	RouteManager.mark_dirty()

func erase_road() -> void:
	var site := ConstructionManager.get_site_at(selected_cell)
	if site != null:
		ConstructionManager.cancel_construction(site)
		return
	if GridManager.get_building_at(selected_cell) != null:
		return
	if selected_cell in GridManager.baseTiles:
		if not selected_cell in GridManager.occupied_base_tiles:
			GridManager.baseTiles.erase(selected_cell)
		else:
			return

	GridManager.road_colors.erase(selected_cell)
	road_layer.erase_cell(selected_cell)
	GridManager.astar.set_point_weight_scale(selected_cell, 5.0)
	Global.update_path_reachability()
	RouteManager.mark_dirty()

func start_airstrip_drag() -> void:
	if Global.mouseIsOVerUI:
		return
	var grab := find_airstrip_end_grab(selected_cell)
	if grab["index"] != -1:
		airstrip_edit_index = grab["index"]
		airstrip_edit_axis = grab["axis"]
		airstrip_start = grab["anchor"]
	else:
		airstrip_edit_index = -1
		airstrip_edit_axis = ""
		airstrip_start = selected_cell
	airstrip_dragging = true

func commit_airstrip_drag() -> void:
	if not airstrip_dragging:
		return
	airstrip_dragging = false

	var raw_footprint := get_airstrip_footprint(airstrip_start, selected_cell, false)
	if airstrip_edit_index == -1 and raw_footprint["length"] < AIRSTRIP_MIN_DRAG:
		Global.show_popup("Drag at least %s tiles to place an airstrip" % AIRSTRIP_MIN_DRAG)
		reset_airstrip_drag_state()
		return

	var footprint := get_airstrip_footprint(airstrip_start, selected_cell, true, airstrip_edit_axis)
	var own_cells: Array = Global.airstrips[airstrip_edit_index]["cells"] if airstrip_edit_index != -1 else []
	if not is_airstrip_valid(footprint["cells"], own_cells):
		Global.show_popup("Airstrip placement rejected: invalid cell in footprint")
		reset_airstrip_drag_state()
		return

	if airstrip_edit_index != -1:
		var old_strip: Dictionary = Global.airstrips[airstrip_edit_index]
		GridManager.set_cells_astar_solid(old_strip["cells"], false)
		for cell in old_strip["cells"]:
			road_layer.erase_cell(cell)
			GridManager.astar.set_point_weight_scale(cell, 5.0)
		Global.airstrips[airstrip_edit_index] = footprint
		road_layer.set_cells_terrain_connect(footprint["cells"], selected_terrain_set, Global.selected_terrain, false)
		for cell in footprint["cells"]:
			GridManager.astar.set_point_weight_scale(cell, 1.0)
		GridManager.set_cells_astar_solid(footprint["cells"], true)
		RouteManager.mark_dirty()
		Global.show_popup("Airstrip extended: %s tiles" % footprint["length"])
	else:
		var cost: Dictionary = ConstructionManager.get_area_cost(
			ConstructionManager.AIRSTRIP_COST.airstrip["resources"],
			ConstructionManager.AIRSTRIP_COST.airstrip["building_time"],
			footprint["cells"].size()
		)
		var result: Dictionary = {
			"terrain_set": selected_terrain_set,
			"terrain": Global.selected_terrain,
			"footprint": footprint,
		}
		var site := ConstructionManager.start_construction("airstrip", footprint["cells"], cost, result)
		if site != null and Global.build_stage == Global.BuildStage.PLACE_RUNWAY:
			Global.advance_build_stage()
		Global.show_popup("Airstrip construction started: %s tiles" % footprint["length"])

	reset_airstrip_drag_state()

func reset_airstrip_drag_state() -> void:
	airstrip_start = Vector2i(-9999, -9999)
	airstrip_edit_index = -1
	airstrip_edit_axis = ""

func start_taxiway_drag() -> void:
	if Global.mouseIsOVerUI:
		return
	taxiway_start = selected_cell
	taxiway_dragging = true

func commit_taxiway_drag() -> void:
	if not taxiway_dragging:
		return
	taxiway_dragging = false

	var footprint := get_taxiway_footprint(taxiway_start, selected_cell)
	if not is_airstrip_valid(footprint["cells"]):
		Global.show_popup("Cannot place taxiway here: invalid cell in the area")
		reset_taxiway_drag_state()
		return

	var cost: Dictionary = ConstructionManager.get_area_cost(
		ConstructionManager.AIRSTRIP_COST["taxiway"]["resources"],
		ConstructionManager.AIRSTRIP_COST["taxiway"]["building_time"],
		footprint["cells"].size()
	)
	var result: Dictionary = {
		"terrain_set": selected_terrain_set,
		"terrain": Global.selected_terrain,
		"footprint": footprint,
	}
	ConstructionManager.start_construction("taxiway", footprint["cells"], cost, result)
	Global.show_popup("Taxiway construction started: %s tiles" % footprint["length"])
	reset_taxiway_drag_state()

func reset_taxiway_drag_state() -> void:
	taxiway_start = Vector2i(-9999, -9999)

func get_airstrip_footprint(start: Vector2i, end: Vector2i, enforce_min: bool, forced_axis: String = "") -> Dictionary:
	return _get_strip_footprint(start, end, enforce_min, forced_axis, AIRSTRIP_WIDTH, AIRSTRIP_MIN_LENGTH)

func get_taxiway_footprint(start: Vector2i, end: Vector2i) -> Dictionary:
	return _get_strip_footprint(start, end, false, "", TAXIWAY_WIDTH, 1)

func _get_strip_footprint(start: Vector2i, end: Vector2i, enforce_min: bool, forced_axis: String, width: int, min_length: int) -> Dictionary:
	var diff: Vector2i = end - start
	var use_x_axis: bool
	if forced_axis == "x":
		use_x_axis = true
	elif forced_axis == "y":
		use_x_axis = false
	else:
		use_x_axis = abs(diff.x) >= abs(diff.y)

	var direction := Vector2i(1 if diff.x >= 0 else -1, 0) if use_x_axis else Vector2i(0, 1 if diff.y >= 0 else -1)
	var raw_length: int = (abs(diff.x) if use_x_axis else abs(diff.y)) + 1
	var length: int = max(raw_length, min_length) if enforce_min else raw_length
	var perp := Vector2i(-direction.y, direction.x)
	var half: int = width / 2
	var cells: Array[Vector2i] = []
	for i in range(length):
		for w in range(width):
			cells.append(start + direction * i + perp * (w - half))
	return {"start": start, "direction": direction, "length": length, "width": width, "cells": cells}

func find_airstrip_end_grab(cell: Vector2i) -> Dictionary:
	for i in range(Global.airstrips.size()):
		var strip: Dictionary = Global.airstrips[i]
		var dir: Vector2i = strip["direction"]
		var perp := Vector2i(-dir.y, dir.x)
		var local: Vector2i = cell - strip["start"]
		var along: int = local.x * dir.x + local.y * dir.y
		var across: int = local.x * perp.x + local.y * perp.y
		if abs(across) > 1:
			continue
		var length: int = strip["length"]
		var axis: String = "x" if dir.x != 0 else "y"
		if along <= AIRSTRIP_GRAB_TOLERANCE:
			return {"index": i, "anchor": strip["start"] + dir * (length - 1), "axis": axis}
		elif along >= length - 1 - AIRSTRIP_GRAB_TOLERANCE:
			return {"index": i, "anchor": strip["start"], "axis": axis}
	return {"index": -1, "anchor": Vector2i(-9999, -9999), "axis": ""}

func is_airstrip_valid(cells: Array, ignore_cells: Array = []) -> bool:
	for cell in cells:
		if cell in GridManager.baseTiles:
			return false
		if cell in ignore_cells:
			continue
		if GridManager.astar.is_in_boundsv(cell) and GridManager.astar.is_point_solid(cell):
			return false
	return true

func start_placing_factory(factory_type: String) -> void:
	Global.selected_factory_type = factory_type
	ConstructionManager.show_factory_cost(factory_type)
	Global.clickMode = "place_factory"

func place_factory() -> void:
	if Global.mouseIsOVerUI:
		return
	var def: Dictionary = Global.BUILDING_DEFS[Global.selected_factory_type]
	var cells: Array[Vector2i] = GridManager.get_footprint_cells(selected_cell, def["size"])
	var cost: Dictionary = ConstructionManager.BUILDING_CONSTRUCTION_COST.get(Global.selected_factory_type, {})
	var result: Dictionary = {"factory_type": Global.selected_factory_type}
	if Global.selected_factory_type == "cargoTerminal" and Global.build_stage == Global.BuildStage.PLACE_TERMINAL:
		result["starter_stock"] = true
	var site := ConstructionManager.start_construction("factory", cells, cost, result)
	if site == null:
		return
	if Global.selected_factory_type == "resourceBox" and Global.build_stage == Global.BuildStage.PLACE_RESOURCE_BOX:
		Global.resource_box_placed = true
		Global.advance_build_stage()
	elif Global.selected_factory_type == "cargoTerminal" and Global.build_stage == Global.BuildStage.PLACE_TERMINAL:
		Global.advance_build_stage()

func demolish_factory() -> void:
	if Global.mouseIsOVerUI:
		return
	var site := ConstructionManager.get_site_at(selected_cell)
	if site != null:
		ConstructionManager.cancel_construction(site)
		return
	var factory := Global.get_factory_at(selected_cell)
	if factory == null or not (factory is FactoryInstance):
		return
	for cell in GridManager.get_building_stamp(factory.factory_type):
		road_layer.erase_cell(factory.grid_pos + cell["offset"])
	Global.remove_factory(factory)

func preview_tile() -> void:
	if not preview_layer:
		return
	if Global.clickMode == "place_terrainSet":
		if Global.selected_terrain in [Tiles.SINGEL_ROAD_GRAVEL, Tiles.SINGEL_ROAD_CEMENT, Tiles.SINGEL_ROAD_ASPHALT]:
			preview_layer.set_cells_terrain_connect([selected_cell], selected_terrain_set, Tiles.ROAD_TERRAIN, false)
			var atlas := GridManager.road_atlas_for_color(preview_layer, selected_cell, Global.selected_terrain)
			if atlas.x >= 0:
				preview_layer.set_cell(selected_cell, Tiles.ROAD_SOURCE, atlas)
		else:
			preview_layer.set_cells_terrain_connect([selected_cell], selected_terrain_set, Global.selected_terrain, false)
	elif Global.clickMode == "place_tile":
		preview_layer.set_cell(selected_cell, Tiles.ROAD_SOURCE, Global.selcted_tile)
	elif Global.clickMode == "place_airstrip":
		var start := airstrip_start if airstrip_dragging else selected_cell
		var axis := airstrip_edit_axis if airstrip_dragging else ""
		var footprint := get_airstrip_footprint(start, selected_cell, false, axis)
		preview_layer.set_cells_terrain_connect(footprint["cells"], selected_terrain_set, Global.selected_terrain, false)
	elif Global.clickMode == "place_taxiway":
		var start := taxiway_start if taxiway_dragging else selected_cell
		var footprint := get_taxiway_footprint(start, selected_cell)
		preview_layer.set_cells_terrain_connect(footprint["cells"], selected_terrain_set, Global.selected_terrain, false)
	elif Global.clickMode == "place_factory":
		for cell in GridManager.get_building_stamp(Global.selected_factory_type):
			preview_layer.set_cell(selected_cell + cell["offset"], Tiles.ROAD_SOURCE, cell["atlas"])
	elif Global.clickMode == "highlight":
		preview_layer.set_cell(selected_cell, Tiles.TERAIN_SOURCE, Tiles.WATER_ATLAS)
