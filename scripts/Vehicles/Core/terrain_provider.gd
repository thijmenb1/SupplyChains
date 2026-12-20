extends RefCounted
class_name TerrainProvider

func sample(_world_pos_m: Vector2, out: TerrainSample) -> void:
	out.surface = SurfaceType.get_surface(&"dirt")
	out.grade = Vector2.ZERO
	out.moisture = 0.0
	out.vegetation = 0.0
