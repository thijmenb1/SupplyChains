extends Resource
class_name SurfaceType

@export var id: StringName = &"dirt"
@export var display_name: String = "Drit"
@export_group("Friction")
@export_range(0.05, 1.5, 0.01) var mu_peak: float = 0.55
@export_range(0.05, 1.5, 0.01) var mu_slide: float = 0.45
@export_range(0.0, 1.0, 0.01) var wet_penalty: float = 0.3
@export_group("Rolling and soil")
@export_range(0.0, 0.5, 0.001) var rolling_resistance: float = 0.04
@export_range(0.0, 1.0, 0.01) var softness: float = 0.4
@export_range(0.0, 0.5, 0.005, "suffix:m") var max_sinkage: float = 0.05
@export_range(0.0, 3.0, 0.01) var sinkage_rate: float = 0.5
@export_range(0.0, 1.5, 0.01) var sinkage_resistance: float = 0.3
@export_group("Tire response")
@export_range(0.2, 1.5, 0.01) var stiffness_scale: float = 0.7
@export_range(0.5, 2.5, 0.01) var relaxation_scale: float = 1.2
@export_group("FX and navigation")
@export_range(0.0, 1.0, 0.01) var dust: float = 0.0
@export_range(0.0, 1.0, 0.01) var mud_spray: float = 0.0
@export_range(0.0, 1.0, 0.01) var mark_depth: float = 0.3
@export var debug_color: Color = Color(0.6, 0.5, 0.3)
@export_range(0.5, 20.0, 0.1) var nav_cost: float = 1.5

static var _cache: Dictionary[StringName, SurfaceType] = {}

static func get_surface(surface_id: StringName) -> SurfaceType:
	if _cache.is_empty():
		_build_catalog()
	var s: SurfaceType = _cache.get(surface_id)
	return s if s != null else _cache[&"dirt"]

static func _build_catalog() -> void:
	_add(&"asphalt",  "Asphalt",  0.90, 0.78, 0.012, 0.00, 0.000, 0.0, 0.00, 1.00, 1.00, 0.30, 0.0, 0.0, 0.15, 1.0, Color(0.25, 0.25, 0.27))
	_add(&"concrete", "Concrete", 0.85, 0.75, 0.012, 0.00, 0.000, 0.0, 0.00, 1.00, 1.00, 0.25, 0.0, 0.0, 0.10, 1.0, Color(0.62, 0.62, 0.60))
	_add(&"gravel",   "Gravel",   0.60, 0.52, 0.030, 0.25, 0.015, 0.3, 0.20, 0.80, 1.10, 0.15, 0.8, 0.0, 0.40, 1.4, Color(0.60, 0.56, 0.50))
	_add(&"dirt",     "Dirt",     0.55, 0.45, 0.040, 0.40, 0.040, 0.5, 0.30, 0.70, 1.20, 0.35, 0.7, 0.2, 0.60, 1.8, Color(0.50, 0.38, 0.24))
	_add(&"grass",    "Grass",    0.45, 0.36, 0.050, 0.50, 0.030, 0.4, 0.30, 0.65, 1.20, 0.40, 0.1, 0.3, 0.50, 2.0, Color(0.30, 0.50, 0.22))
	_add(&"forest",   "Forest floor", 0.40, 0.33, 0.070, 0.55, 0.050, 0.4, 0.35, 0.60, 1.30, 0.30, 0.1, 0.3, 0.40, 3.0, Color(0.18, 0.32, 0.16))
	_add(&"sand",     "Sand",     0.42, 0.36, 0.090, 0.70, 0.070, 0.8, 0.50, 0.55, 1.30, 0.10, 1.0, 0.0, 0.50, 3.0, Color(0.82, 0.72, 0.48))
	_add(&"snow",     "Snow",     0.25, 0.20, 0.060, 0.60, 0.060, 0.5, 0.30, 0.50, 1.40, 0.00, 0.3, 0.0, 0.70, 3.5, Color(0.92, 0.94, 0.96))
	_add(&"mud",      "Mud",      0.35, 0.28, 0.090, 1.00, 0.140, 0.6, 0.35, 0.45, 1.50, 0.00, 0.0, 1.0, 0.90, 5.0, Color(0.30, 0.22, 0.14))
	_add(&"rock",     "Rock",     0.70, 0.60, 0.035, 0.05, 0.000, 0.0, 0.00, 0.90, 1.00, 0.20, 0.4, 0.0, 0.05, 2.5, Color(0.45, 0.45, 0.45))

static func _add(sid: StringName, label: String, mu_p: float, mu_s: float, crr: float, soft: float, max_sink: float, sink_rate: float, sink_res: float, stiff: float, relax: float, wet: float, dust_amt: float, spray: float, mark: float, nav: float, color: Color) -> void:
	var s := SurfaceType.new()
	s.id = sid
	s.display_name = label
	s.mu_peak = mu_p
	s.mu_slide = mu_s
	s.rolling_resistance = crr
	s.softness = soft
	s.max_sinkage = max_sink
	s.sinkage_rate = sink_rate
	s.sinkage_resistance = sink_res
	s.stiffness_scale = stiff
	s.relaxation_scale = relax
	s.wet_penalty = wet
	s.dust = dust_amt
	s.mud_spray = spray
	s.mark_depth = mark
	s.nav_cost = nav
	s.debug_color = color
	_cache[sid] = s
