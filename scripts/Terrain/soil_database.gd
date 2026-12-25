class_name SoilDatabase
extends RefCounted

static var _soil_noise: FastNoiseLite
static var _cache: Dictionary = {}

static func get_soil(kind: SoilType.Kind) -> SoilType:
	if _cache.is_empty():
		_init_db()
	return _cache.get(kind, _cache[SoilType.Kind.SILT_LOAM])

static func _make(kind: SoilType.Kind, name: String, base: Color, rut: Color,
		b_dry: float, b_wet: float, rr: float, g_dry: float, g_wet: float,
		exc_mult: float, base_mult: float, passes: int,
		fert: float, drain: float, ret: float, till: float, tree: float) -> SoilType:
	var s := SoilType.new()
	s.kind = kind
	s.display_name = name
	s.base_color = base
	s.rut_color = rut
	s.bearing_dry = b_dry
	s.bearing_wet = b_wet
	s.rolling_resistance = rr
	s.grip_dry = g_dry
	s.grip_wet = g_wet
	s.excavation_cost_mult = exc_mult
	s.base_course_mult = base_mult
	s.compaction_passes = passes
	s.fertility = fert
	s.drainage = drain
	s.water_retention = ret
	s.tillage_drag = till
	s.tree_growth_mult = tree
	return s

static func _init_db() -> void:
	var list: Array[SoilType] = [
		_make(SoilType.Kind.CHERNOZEM, "Chernozem", Color(0.24, 0.20, 0.16), Color(0.14, 0.10, 0.08),
			0.8, 0.35, 0.05, 0.80, 0.42, 0.9, 1.4, 2, 1.00, 0.70, 0.75, 1.0, 0.85),
		_make(SoilType.Kind.ALLUVIAL_LOAM, "Alluvial Loam", Color(0.32, 0.28, 0.20), Color(0.18, 0.14, 0.09),
			0.9, 0.40, 0.045, 0.82, 0.48, 1.0, 1.3, 2, 0.95, 0.55, 0.65, 1.0, 0.80),
		_make(SoilType.Kind.SILT_LOAM, "Silt Loam", Color(0.34, 0.44, 0.26), Color(0.20, 0.15, 0.10),
			0.85, 0.30, 0.04, 0.85, 0.45, 1.0, 1.2, 2, 0.80, 0.50, 0.60, 1.05, 0.70),
		_make(SoilType.Kind.PEAT, "Peat", Color(0.22, 0.17, 0.13), Color(0.10, 0.07, 0.05),
			0.25, 0.10, 0.09, 0.65, 0.25, 0.8, 2.5, 4, 0.30, 0.15, 0.95, 0.85, 0.40),
		_make(SoilType.Kind.PODZOL, "Podzol", Color(0.36, 0.38, 0.28), Color(0.22, 0.19, 0.14),
			0.9, 0.50, 0.04, 0.82, 0.55, 0.9, 1.0, 2, 0.40, 0.75, 0.45, 0.90, 1.00),
		_make(SoilType.Kind.HEAVY_CLAY, "Heavy Clay", Color(0.45, 0.34, 0.24), Color(0.25, 0.16, 0.10),
			1.1, 0.25, 0.06, 0.80, 0.28, 1.3, 1.8, 3, 0.55, 0.15, 0.90, 1.50, 0.50),
		_make(SoilType.Kind.FINE_SAND, "Fine Sand", Color(0.76, 0.69, 0.48), Color(0.55, 0.48, 0.31),
			0.50, 0.65, 0.07, 0.65, 0.72, 0.7, 1.3, 2, 0.15, 0.95, 0.15, 0.70, 0.25),
		_make(SoilType.Kind.SANDY_LOAM, "Sandy Loam", Color(0.52, 0.46, 0.30), Color(0.34, 0.28, 0.18),
			1.0, 0.75, 0.04, 0.85, 0.68, 0.85, 0.9, 2, 0.70, 0.80, 0.35, 0.85, 0.75),
		_make(SoilType.Kind.GRAVEL, "Gravel", Color(0.55, 0.54, 0.50), Color(0.38, 0.37, 0.34),
			2.8, 2.2, 0.03, 0.88, 0.78, 1.2, 0.3, 1, 0.05, 0.95, 0.10, 1.8, 0.10),
		_make(SoilType.Kind.BEDROCK, "Bedrock", Color(0.42, 0.42, 0.44), Color(0.36, 0.36, 0.38),
			6.0, 5.5, 0.015, 0.95, 0.85, 2.5, 0.1, 1, 0.0, 1.0, 0.0, 3.0, 0.0),
		_make(SoilType.Kind.ASPHALT, "Asphalt", Color(0.20, 0.20, 0.22), Color(0.18, 0.18, 0.20),
			8.0, 7.5, 0.012, 1.00, 0.82, 3.0, 0.0, 0, 0.0, 0.90, 0.05, 5.0, 0.0),
	]
	for s in list:
		_cache[s.kind] = s

static func get_soil_kind_at(x: int, y: int, altitude: float, moisture: float,
		sea_level: float = -0.10, contour_step: float = 0.05, near_river: bool = false) -> SoilType.Kind:
	if _soil_noise == null:
		_soil_noise = FastNoiseLite.new()
		_soil_noise.seed = 42069
		_soil_noise.frequency = 0.015

	if altitude <= sea_level:
		return SoilType.Kind.FINE_SAND
	var band: int = int(floor((altitude - sea_level) / contour_step))
	if band >= 11:
		return SoilType.Kind.BEDROCK
	if band >= 8:
		return SoilType.Kind.GRAVEL
	if band == 0:
		return SoilType.Kind.FINE_SAND

	var n: float = _soil_noise.get_noise_2d(float(x), float(y))
	if near_river:
		return SoilType.Kind.HEAVY_CLAY if n < 0.0 else SoilType.Kind.ALLUVIAL_LOAM

	if moisture > 0.35:
		return SoilType.Kind.PEAT if n > 0.25 else SoilType.Kind.HEAVY_CLAY
	if moisture > 0.08:
		return SoilType.Kind.PODZOL if altitude > 0.05 else SoilType.Kind.ALLUVIAL_LOAM
	if n > 0.25:
		return SoilType.Kind.CHERNOZEM
	if n < -0.25:
		return SoilType.Kind.SANDY_LOAM
	return SoilType.Kind.SILT_LOAM
