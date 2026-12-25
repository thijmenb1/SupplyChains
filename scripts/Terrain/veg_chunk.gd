class_name VegChunk
extends Node2D

var items: Array = []

func _draw() -> void:
	for it in items:
		var tex: Texture2D = it[0]
		var pos: Vector2 = it[1]
		var rot: float = it[2]
		var sc: float = it[3]
		var half: Vector2 = tex.get_size() * 0.5
		draw_set_transform(pos, rot, Vector2(sc, sc))
		draw_texture(tex, -half)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
