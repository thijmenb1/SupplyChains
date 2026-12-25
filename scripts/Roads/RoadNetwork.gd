extends Node2D
class_name RoadNetwork

signal network_changed

const SNAP_RADIUS_PX: float = 28.0
const ROAD_WIDTH_PX: float = 16.0
const DEFAULT_CURVE_TENSION: float = 0.35

var nodes: Dictionary = {}
var edges: Dictionary = {}

var astar := AStar2D.new()
var _next_node_id: int = 1
var _next_edge_id: int = 1

var _vp: SubViewport
var _line_root: Node2D
var _sprite: Sprite2D
var _vp_origin: Vector2 = Vector2.ZERO
const VP_PADDING: float = 32.0

const STAKE_SPACING_PX: float = 28.0
const STAKE_HALF_OFFSET_PX: float = ROAD_WIDTH_PX * 0.5 + 3.0

var _road_colors: Dictionary = {
	Tiles.SINGEL_ROAD_GRAVEL: Color(0.67, 0.67, 0.67, 1.0),
	Tiles.SINGEL_ROAD_CEMENT: Color(0.49, 0.49, 0.49, 1.0),
	Tiles.SINGEL_ROAD_ASPHALT: Color(0.298, 0.298, 0.349, 1.0),
}

var _stage_colors: Dictionary = {
	RoadStage.GRADED_PILES: Color(0.46, 0.36, 0.25),    # exposed brown dirt
	RoadStage.TOPSOIL_CLEARED: Color(0.48, 0.39, 0.28), # clean graded dirt
	RoadStage.COMPACTED: Color(0.42, 0.34, 0.24),       # darker packed dirt
	RoadStage.GRAVEL_DUMPED: Color(0.58, 0.53, 0.45),   # loose gravel
}

enum RoadStage {
	STAKED = 0,
	GRADED_PILES = 1,
	TOPSOIL_CLEARED = 2,
	COMPACTED = 3,
	GRAVEL_DUMPED = 4,
	COMPLETE = 5,
}

func _ready() -> void:
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp.size = Vector2i(2, 2)
	add_child(_vp)

	_line_root = Node2D.new()
	_vp.add_child(_line_root)

	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.texture = _vp.get_texture()
	add_child(_sprite)

func clear() -> void:
	for e in edges.values():
		if is_instance_valid(e["line"]):
			e["line"].queue_free()
	nodes.clear()
	edges.clear()
	astar.clear()
	_next_node_id = 1
	_next_edge_id = 1
	network_changed.emit()


func get_or_create_node(world_pos: Vector2, locked: bool = false, dir: Vector2 = Vector2.ZERO) -> int:
	var snapped_id := find_nearest_node(world_pos, SNAP_RADIUS_PX)
	if snapped_id != -1:
		return snapped_id
	var id := _next_node_id
	_next_node_id += 1
	nodes[id] = {
		"id": id,
		"pos": world_pos,
		"edges": [] as Array[int],
		"locked": locked,
		"dir": dir.normalized() if dir != Vector2.ZERO else Vector2.ZERO,
	}
	astar.add_point(id, world_pos)
	return id


func find_nearest_node(world_pos: Vector2, max_dist: float = SNAP_RADIUS_PX) -> int:
	var best_id: int = -1
	var best_d2: float = max_dist * max_dist
	for id in nodes:
		var d2: float = nodes[id]["pos"].distance_squared_to(world_pos)
		if d2 <= best_d2:
			best_d2 = d2
			best_id = id
	return best_id


func build_curve(pos_a: Vector2, pos_b: Vector2, dir_a: Vector2 = Vector2.ZERO, dir_b: Vector2 = Vector2.ZERO) -> Curve2D:
	var curve := Curve2D.new()
	var to_b := (pos_b - pos_a).normalized()
	var dist := pos_a.distance_to(pos_b)
	var handle_len := dist * DEFAULT_CURVE_TENSION

	var out_a := dir_a.normalized() * handle_len if dir_a != Vector2.ZERO and dir_a.dot(to_b) > 0.2 else Vector2.ZERO
	var in_b := -dir_b.normalized() * handle_len if dir_b != Vector2.ZERO and dir_b.dot(-to_b) > 0.2 else Vector2.ZERO

	curve.add_point(pos_a, Vector2.ZERO, out_a)
	curve.add_point(pos_b, in_b, Vector2.ZERO)
	curve.bake_interval = 4.0
	return curve

func build_curved_road(pos_a: Vector2, control: Vector2, pos_b: Vector2) -> Curve2D:
	var curve := Curve2D.new()
	var out_a: Vector2 = (control - pos_a) * (2.0 / 3.0)
	var in_b: Vector2 = (control - pos_b) * (2.0 / 3.0)
	curve.add_point(pos_a, Vector2.ZERO, out_a)
	curve.add_point(pos_b, in_b, Vector2.ZERO)
	curve.bake_interval = 4.0
	return curve


func add_road_edge(world_a: Vector2, world_b: Vector2, road_type: int, dir_a: Vector2 = Vector2.ZERO, dir_b: Vector2 = Vector2.ZERO, control_pos: Vector2 = Vector2.INF, start_built: bool = true) -> int:
	if world_a.distance_to(world_b) < 12.0:
		return -1

	world_a = snap_to_tile(world_a)
	world_b = snap_to_tile(world_b)
	if world_a.distance_to(world_b) < 12.0:
		return -1

	var id_a := get_or_create_node(world_a)
	var id_b := get_or_create_node(world_b)
	if id_a == id_b:
		return -1
	
	if astar.are_points_connected(id_a, id_b):
		return -1

	var n_a: Dictionary = nodes[id_a]
	var n_b: Dictionary = nodes[id_b]

	var curve: Curve2D
	if control_pos != Vector2.INF:
		curve = build_curved_road(n_a["pos"], control_pos, n_b["pos"])
	else:
		var t_a: Vector2 = dir_a if dir_a != Vector2.ZERO else _get_node_tangent(id_a, n_b["pos"])
		var t_b: Vector2 = dir_b if dir_b != Vector2.ZERO else _get_node_tangent(id_b, n_a["pos"])
		curve = build_curve(n_a["pos"], n_b["pos"], t_a, t_b)

	var length := curve.get_baked_length()
	var edge_id := _next_edge_id
	_next_edge_id += 1

	var line := Line2D.new()
	line.width = ROAD_WIDTH_PX
	line.default_color = _road_colors.get(road_type, Color(0.5, 0.5, 0.5))
	line.begin_cap_mode = Line2D.LINE_CAP_BOX
	line.end_cap_mode = Line2D.LINE_CAP_BOX
	line.joint_mode = Line2D.LINE_JOINT_SHARP
	line.sharp_limit = 2.0
	line.antialiased = false
	line.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	line.points = curve.get_baked_points()
	line.visible = start_built
	_line_root.add_child(line)
	
	var progress_line := Line2D.new()
	progress_line.width = ROAD_WIDTH_PX
	progress_line.z_index = 1
	progress_line.begin_cap_mode = Line2D.LINE_CAP_BOX
	progress_line.end_cap_mode = Line2D.LINE_CAP_BOX
	progress_line.joint_mode = Line2D.LINE_JOINT_SHARP
	progress_line.sharp_limit = 2.0
	progress_line.antialiased = false
	progress_line.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	progress_line.visible = false
	_line_root.add_child(progress_line)

	var stakes_node: Node2D = null
	var piles_node: Node2D = null
	if not start_built:
		stakes_node = _create_grade_stakes(curve)
		add_child(stakes_node)
		piles_node = _create_topsoil_piles(curve)
		add_child(piles_node)

	edges[edge_id] = {
		"id": edge_id,
		"a": id_a,
		"b": id_b,
		"curve": curve,
		"type": road_type,
		"line": line,
		"progress_line": progress_line,
		"stakes": stakes_node,
		"piles": piles_node,
		"stage": RoadStage.COMPLETE if start_built else RoadStage.STAKED,
		"pending": not start_built,
		"length": length,
	}
	n_a["edges"].append(edge_id)
	n_b["edges"].append(edge_id)

	if start_built:
		astar.connect_points(id_a, id_b, true)
		_refresh_viewport()

	network_changed.emit()
	return edge_id

func complete_road_edge(edge_id: int) -> void:
	if not edges.has(edge_id):
		return
	var e: Dictionary = edges[edge_id]
	if not e.get("pending", false):
		return

	e["pending"] = false
	if is_instance_valid(e.get("stakes")):
		e["stakes"].queue_free()
		e["stakes"] = null

	var line: Line2D = e["line"]
	line.visible = true
	astar.connect_points(e["a"], e["b"], true)
	_refresh_viewport()
	network_changed.emit()

func remove_edge(edge_id: int) -> void:
	if not edges.has(edge_id):
		return
	var e: Dictionary = edges[edge_id]
	var id_a: int = e["a"]
	var id_b: int = e["b"]
	if is_instance_valid(e.get("stakes")):
		e["stakes"].queue_free()
	if is_instance_valid(e["line"]):
		e["line"].queue_free()
	edges.erase(edge_id)
	
	if is_instance_valid(e.get("progress_line")): 
		e["progress_line"].queue_free()

	if astar.are_points_connected(id_a, id_b):
		astar.disconnect_points(id_a, id_b)
	if nodes.has(id_a):
		nodes[id_a]["edges"].erase(edge_id)
		_cleanup_node_if_unused(id_a)
	if nodes.has(id_b):
		nodes[id_b]["edges"].erase(edge_id)
		_cleanup_node_if_unused(id_b)
	network_changed.emit()

func _get_node_tangent(node_id: int, other_pos: Vector2) -> Vector2:
	var n: Dictionary = nodes[node_id]
	if n["dir"] != Vector2.ZERO:
		return n["dir"]
	if n["edges"].is_empty():
		return Vector2.ZERO
	var last_edge: Dictionary = edges[n["edges"][-1]]
	var c: Curve2D = last_edge["curve"]
	var pts: PackedVector2Array = c.get_baked_points()
	if pts.size() < 2:
		return Vector2.ZERO
	var tangent: Vector2
	if last_edge["b"] == node_id:
		tangent = (pts[-1] - pts[-2]).normalized()
	else:
		tangent = (pts[0] - pts[1]).normalized()
	var to_other: Vector2 = (other_pos - n["pos"]).normalized()
	var alignment: float = tangent.dot(to_other)
	if alignment < 0.0:
		tangent = -tangent
		alignment = -alignment
	if alignment < 0.55:
		return Vector2.ZERO
	return tangent

func _cleanup_node_if_unused(node_id: int) -> void:
	if not nodes.has(node_id):
		return
	var n: Dictionary = nodes[node_id]
	if n["locked"] or not n["edges"].is_empty():
		return
	astar.remove_point(node_id)
	nodes.erase(node_id)


func find_edge_between(id_a: int, id_b: int) -> int:
	if not nodes.has(id_a):
		return -1
	for eid in nodes[id_a]["edges"]:
		var e: Dictionary = edges[eid]
		if (e["a"] == id_a and e["b"] == id_b) or (e["a"] == id_b and e["b"] == id_a):
			return eid
	return -1


func get_road_path(from_world: Vector2, to_world: Vector2, max_snap_dist: float = 256.0) -> Array[Vector2]:
	var start_id := find_nearest_node(from_world, max_snap_dist)
	var end_id := find_nearest_node(to_world, max_snap_dist)
	if start_id == -1 or end_id == -1:
		return []
	var id_path := astar.get_id_path(start_id, end_id)
	if id_path.size() < 2:
		return []

	var result: Array[Vector2] = []
	for i in range(id_path.size() - 1):
		var a: int = id_path[i]
		var b: int = id_path[i + 1]
		var eid := find_edge_between(a, b)
		if eid == -1:
			continue
		var e: Dictionary = edges[eid]
		var pts: PackedVector2Array = e["curve"].get_baked_points()
		if e["a"] != a:
			pts.reverse()
		for p_idx in range(pts.size()):
			if i > 0 and p_idx == 0:
				continue
			result.append(pts[p_idx])
	return result


func get_road_type_at(world_pos: Vector2, half_width: float = ROAD_WIDTH_PX * 0.65) -> int:
	var hw2 := half_width * half_width
	for e in edges.values():
		if e.get("pending", false):
			continue
		var curve: Curve2D = e["curve"]
		var closest := curve.get_closest_point(world_pos)
		if closest.distance_squared_to(world_pos) <= hw2:
			return e["type"]
	return -1


func to_dict() -> Dictionary:
	var n_out: Array = []
	for n in nodes.values():
		n_out.append({
			"id": n["id"],
			"pos": n["pos"],
			"locked": n["locked"],
			"dir": n["dir"],
		})
	var e_out: Array = []
	for e in edges.values():
		e_out.append({
			"a": e["a"],
			"b": e["b"],
			"type": e["type"],
			"dir_a": e["curve"].get_point_out(0).normalized(),
			"dir_b": (-e["curve"].get_point_in(1)).normalized(),
		})
	return {"nodes": n_out, "edges": e_out}


func from_dict(d: Dictionary) -> void:
	clear()
	for n in d.get("nodes", []):
		var id: int = n["id"]
		nodes[id] = {
			"id": id,
			"pos": n["pos"],
			"edges": [] as Array[int],
			"locked": n.get("locked", false),
			"dir": n.get("dir", Vector2.ZERO),
		}
		astar.add_point(id, n["pos"])
		_next_node_id = maxi(_next_node_id, id + 1)
	for e in d.get("edges", []):
		add_road_edge(
			nodes[e["a"]]["pos"],
			nodes[e["b"]]["pos"],
			e["type"],
			e.get("dir_a", Vector2.ZERO),
			e.get("dir_b", Vector2.ZERO)
		)

func snap_to_tile(world_pos: Vector2) -> Vector2:
	var snapped_id := find_nearest_node(world_pos, SNAP_RADIUS_PX)
	if snapped_id != -1:
		return nodes[snapped_id]["pos"]
	var tile_size := float(Global.TILE_SIZE) # 32.0
	var cell := (world_pos / tile_size).floor()
	return (cell + Vector2(0.5, 0.5)) * tile_size

func _refresh_viewport() -> void:
	if edges.is_empty():
		_sprite.visible = false
		return

	var min_pt := Vector2(INF, INF)
	var max_pt := Vector2(-INF, -INF)
	for e in edges.values():
		for p in e["line"].points:
			min_pt = min_pt.min(p)
			max_pt = max_pt.max(p)

	min_pt = (min_pt - Vector2(VP_PADDING, VP_PADDING)).floor()
	max_pt = (max_pt + Vector2(VP_PADDING, VP_PADDING)).ceil()
	var size := (max_pt - min_pt).max(Vector2(2, 2))

	_vp_origin = min_pt
	_vp.size = Vector2i(int(size.x), int(size.y))
	_line_root.position = -_vp_origin
	_sprite.position = _vp_origin
	_sprite.visible = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func _create_grade_stakes(curve: Curve2D) -> Node2D:
	var holder := Node2D.new()
	var length: float = curve.get_baked_length()
	var d: float = 0.0
	while d <= length:
		var pos: Vector2 = curve.sample_baked(d)
		var ahead: Vector2 = curve.sample_baked(minf(d + 4.0, length))
		var tangent: Vector2 = (ahead - pos).normalized()
		if tangent == Vector2.ZERO:
			tangent = Vector2.RIGHT
		var normal: Vector2 = Vector2(-tangent.y, tangent.x)

		for side in [-1.0, 1.0]:
			var stake := ColorRect.new()
			stake.size = Vector2(1, 5)
			stake.color = Color(0.55, 0.38, 0.22)
			stake.position = (pos + normal * (STAKE_HALF_OFFSET_PX * side)).round() - Vector2(0, 5)
			holder.add_child(stake)

			var tip := ColorRect.new()
			tip.size = Vector2(1, 1)
			tip.color = Color(0.95, 0.55, 0.15)
			tip.position = Vector2(0, 0)
			stake.add_child(tip)

		d += STAKE_SPACING_PX
	return holder

func get_edge_cells(edge_id: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if not edges.has(edge_id):
		return cells
	var seen: Dictionary = {}
	var tile_size := float(Global.TILE_SIZE)
	for p in edges[edge_id]["curve"].get_baked_points():
		var c := Vector2i((p / tile_size).floor())
		if not seen.has(c):
			seen[c] = true
			cells.append(c)
	return cells

func advance_road_stage(edge_id: int, new_stage: RoadStage) -> void:
	if not edges.has(edge_id):
		return
	var e: Dictionary = edges[edge_id]
	if e.get("stage", RoadStage.STAKED) >= new_stage:
		return

	e["stage"] = new_stage
	var line: Line2D = e["line"]
	var target_type: int = e["type"]

	if is_instance_valid(e.get("piles")):
		e["piles"].visible = (new_stage == RoadStage.GRADED_PILES or new_stage == RoadStage.TOPSOIL_CLEARED)

	var is_done: bool = (new_stage == RoadStage.COMPLETE)
	if is_done:
		e["pending"] = false
		if is_instance_valid(e.get("stakes")):
			e["stakes"].queue_free()
			e["stakes"] = null
		if is_instance_valid(e.get("piles")):
			e["piles"].queue_free()
			e["piles"] = null
		line.visible = true
		line.default_color = _road_colors.get(target_type, Color(0.5, 0.5, 0.5))
		astar.connect_points(e["a"], e["b"], true)
	elif new_stage == RoadStage.STAKED:
		line.visible = false
	else:
		if is_instance_valid(e.get("progress_line")): 
			e["progress_line"].visible = false
		line.visible = true
		line.default_color = _stage_colors.get(new_stage, Color(0.45, 0.35, 0.25))

	_refresh_viewport()
	network_changed.emit()

func _create_topsoil_piles(curve: Curve2D) -> Node2D:
	var holder := Node2D.new()
	holder.visible = false
	var length: float = curve.get_baked_length()
	var d: float = 16.0
	while d < length:
		var pos: Vector2 = curve.sample_baked(d)
		var ahead: Vector2 = curve.sample_baked(minf(d + 4.0, length))
		var tangent: Vector2 = (ahead - pos).normalized()
		if tangent == Vector2.ZERO:
			tangent = Vector2.RIGHT
		var normal: Vector2 = Vector2(-tangent.y, tangent.x)

		var pile := ColorRect.new()
		pile.size = Vector2(5, 3)
		pile.color = Color(0.32, 0.23, 0.14)
		pile.position = (pos + normal * (ROAD_WIDTH_PX * 0.5 + 4.0)).round() - Vector2(2, 1)
		holder.add_child(pile)
		d += 36.0
	return holder

func spawn_topsoil_pile(edge_id: int, world_pos: Vector2) -> void:
	if not edges.has(edge_id):
		return
	var e: Dictionary = edges[edge_id]
	var holder: Node2D = e.get("piles")
	if not is_instance_valid(holder):
		holder = Node2D.new()
		add_child(holder)
		e["piles"] = holder
	holder.visible = true

	var pile := ColorRect.new()
	pile.size = Vector2(5, 3)
	pile.color = Color(0.32, 0.23, 0.14)
	pile.position = world_pos.round() - Vector2(2, 1)
	pile.set_meta("world_pos", world_pos)
	holder.add_child(pile)


func get_nearest_pile(edge_id: int, from_pos: Vector2) -> Node:
	if not edges.has(edge_id):
		return null
	var holder: Node2D = edges[edge_id].get("piles")
	if not is_instance_valid(holder) or holder.get_child_count() == 0:
		return null
	holder.visible = true
	var best: Node = null
	var best_d2: float = INF
	for child in holder.get_children():
		if child.is_queued_for_deletion():
			continue
		var p_pos: Vector2 = child.get_meta("world_pos", child.global_position)
		var d2: float = p_pos.distance_squared_to(from_pos)
		if d2 < best_d2:
			best_d2 = d2
			best = child
	return best

func remove_pile(edge_id: int, pile: Node) -> int:
	if is_instance_valid(pile):
		pile.queue_free()
	if not edges.has(edge_id):
		return 0
	var holder: Node2D = edges[edge_id].get("piles")
	if not is_instance_valid(holder):
		return 0
	var remaining := 0
	for child in holder.get_children():
		if child != pile and not child.is_queued_for_deletion():
			remaining += 1
	return remaining

func set_edge_progress(edge_id: int, offset_px: float, stage: RoadStage) -> void:
	if not edges.has(edge_id):
		return
	var e: Dictionary = edges[edge_id]
	var pline: Line2D = e.get("progress_line")
	if not is_instance_valid(pline):
		return
	
	var target_type: int = e["type"]
	pline.default_color = _road_colors.get(target_type, Color(0.5, 0.5, 0.5)) if stage == RoadStage.COMPLETE else _stage_colors.get(stage, Color(0.45, 0.35, 0.25))

	var curve: Curve2D = e["curve"]
	var length: float = curve.get_baked_length()
	var end_d: float = clampf(offset_px, 0.0, length)
	var step: float = 4.0

	var pts := PackedVector2Array()
	var d: float = 0.0
	while d < end_d:
		pts.append(curve.sample_baked(d))
		d += step
	if end_d > 0.0:
		pts.append(curve.sample_baked(end_d))

	if pts.size() >= 2:
		pline.points = pts
		pline.visible = true
	else:
		pline.visible = false
	
	if is_instance_valid(e.get("piles")):
		e["piles"].visible = true
		for pile in e["piles"].get_children():
			pile.visible = pile.get_meta("offset", 0.0) <= end_d

	_refresh_viewport()
