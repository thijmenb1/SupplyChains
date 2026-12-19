extends RefCounted
class_name SimUnits

const PX_PER_M: float = 5.0

const GRAVITY: float = 9.81
const AIR_DENSITY: float = 1.2
const RPM_TO_RADS: float = TAU / 60.0
const RADS_TO_RPM: float = 60.0 / TAU
const KMH_TO_MS: float = 1.0 / 3.6
const MS_TO_KMH: float = 3.6

static func m_to_px(meters: float) -> float:
	return meters * PX_PER_M

static func px_to_m(pixels: float) -> float:
	return pixels / PX_PER_M

static func vec_m_to_px(v: Vector2) -> Vector2:
	return v * PX_PER_M

static func vec_px_to_m(v: Vector2) -> Vector2:
	return v / PX_PER_M
