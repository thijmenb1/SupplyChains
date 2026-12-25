class_name SoilType
extends Resource

enum Kind {
	CHERNOZEM, ALLUVIAL_LOAM, SILT_LOAM, PEAT, PODZOL,
	HEAVY_CLAY, SILTY_CLAY, SANDY_CLAY, MARL,
	FINE_SAND, COARSE_SAND, SANDY_LOAM, GRAVELLY_LOAM,
	GRAVEL, SHALE, BEDROCK, ASPHALT
}

@export var kind: Kind = Kind.SILT_LOAM
@export var display_name: String = "Silt Loam"
@export var base_color: Color = Color(0.32, 0.52, 0.25)
@export var rut_color: Color = Color(0.20, 0.14, 0.08)

@export var bearing_dry: float = 1.0
@export var bearing_wet: float = 0.4
@export var rolling_resistance: float = 0.04
@export var grip_dry: float = 0.85
@export var grip_wet: float = 0.50

@export var excavation_cost_mult: float = 1.0
@export var base_course_mult: float = 1.0
@export var compaction_passes: int = 2
@export var strip_topsoil_yield: float = 1.0

@export var fertility: float = 0.5
@export var drainage: float = 0.5
@export var water_retention: float = 0.5
@export var tillage_drag: float = 1.0
@export var tree_growth_mult: float = 0.5
