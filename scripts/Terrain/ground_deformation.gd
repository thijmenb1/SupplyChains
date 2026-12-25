class_name GroundDeformation
extends Node2D

const PX_PER_M: float = 5.0
const CHUNK_SIZE_M: int = 64

var _chunks: Dictionary = {}

func _process(_delta: float) -> void:
	for data in _chunks.values():
		if data["dirty"]:
			data["tex"].update(data["img"])
			data["dirty"] = false

func _world_to_chunk_and_local(world_pos_px: Vector2) -> Array:
	var mx: int = int(floor(world_pos_px.x / PX_PER_M))
	var my: int = int(floor(world_pos_px.y / PX_PER_M))
	var chunk_key := Vector2i(floori(float(mx) / CHUNK_SIZE_M), floori(float(my) / CHUNK_SIZE_M))
	var lx: int = posmod(mx, CHUNK_SIZE_M)
	var ly: int = posmod(my, CHUNK_SIZE_M)
	return [chunk_key, lx, ly]

func _get_or_create_chunk(chunk_key: Vector2i) -> Dictionary:
	if _chunks.has(chunk_key):
		return _chunks[chunk_key]
	var img := Image.create(CHUNK_SIZE_M, CHUNK_SIZE_M, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var tex := ImageTexture.create_from_image(img)
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.texture = tex
	sprite.scale = Vector2(PX_PER_M, PX_PER_M)
	sprite.position = Vector2(chunk_key * CHUNK_SIZE_M) * PX_PER_M
	add_child(sprite)

	var data := {"img": img, "tex": tex, "sprite": sprite, "dirty": false}
	_chunks[chunk_key] = data
	return data

func stamp_wheel(world_pos_px: Vector2, load_n: float, contact_area_m2: float,
		soil: SoilType, wetness: float, slip_ratio: float, dt: float) -> void:
	var pressure_kpa: float = (load_n / maxf(contact_area_m2, 0.05)) / 1000.0
	var strength: float = lerpf(soil.bearing_dry, soil.bearing_wet, clampf(wetness, 0.0, 1.0))
	var sink_rate: float = maxf(0.0, (pressure_kpa / 100.0) / maxf(strength, 0.05) - 0.15)
	sink_rate *= (1.0 + absf(slip_ratio) * 2.5)
	var delta_depth: float = sink_rate * dt * 0.6
	if delta_depth <= 0.001:
		return

	var pos := _world_to_chunk_and_local(world_pos_px)
	var data := _get_or_create_chunk(pos[0])
	var img: Image = data["img"]
	var cur: Color = img.get_pixel(pos[1], pos[2])
	var new_depth: float = clampf(cur.a + delta_depth, 0.0, 0.85)
	img.set_pixel(pos[1], pos[2], Color(0.22, 0.14, 0.08, new_depth))
	data["dirty"] = true

func get_rut_depth(world_pos_px: Vector2) -> float:
	var pos := _world_to_chunk_and_local(world_pos_px)
	if not _chunks.has(pos[0]):
		return 0.0
	return _chunks[pos[0]]["img"].get_pixel(pos[1], pos[2]).a

func smooth_area(world_pos_px: Vector2, radius_m: float, amount: float) -> void:
	var cx: int = int(floor(world_pos_px.x / PX_PER_M))
	var cy: int = int(floor(world_pos_px.y / PX_PER_M))
	var r: int = ceili(radius_m)
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			var chunk_key := Vector2i(floori(float(x) / CHUNK_SIZE_M), floori(float(y) / CHUNK_SIZE_M))
			if not _chunks.has(chunk_key):
				continue
			var lx: int = posmod(x, CHUNK_SIZE_M)
			var ly: int = posmod(y, CHUNK_SIZE_M)
			var data: Dictionary = _chunks[chunk_key]
			var img: Image = data["img"]
			var c: Color = img.get_pixel(lx, ly)
			if c.a > 0.0:
				var na: float = maxf(0.0, c.a - amount)
				img.set_pixel(lx, ly, Color(c.r, c.g, c.b, na))
				data["dirty"] = true

func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for key in _chunks.keys():
		var img: Image = _chunks[key]["img"]
		out[key] = img.save_png_to_buffer()
	return out

func from_dict(d: Dictionary) -> void:
	clear()
	for key in d.keys():
		var buf: PackedByteArray = d[key]
		if buf.is_empty():
			continue
		var img := Image.new()
		if img.load_png_from_buffer(buf) != OK:
			continue
		var tex := ImageTexture.create_from_image(img)
		var sprite := Sprite2D.new()
		sprite.centered = false
		sprite.texture = tex
		sprite.scale = Vector2(PX_PER_M, PX_PER_M)
		sprite.position = Vector2(key * CHUNK_SIZE_M) * PX_PER_M
		add_child(sprite)
		_chunks[key] = {"img": img, "tex": tex, "sprite": sprite, "dirty": false}

func clear() -> void:
	for data in _chunks.values():
		if is_instance_valid(data["sprite"]):
			data["sprite"].queue_free()
	_chunks.clear()
