class_name VehicleDebugOverlay
extends Node2D

var enabled: bool = true


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		enabled = not enabled
		queue_redraw()


func _process(_delta: float) -> void:
	if enabled:
		queue_redraw()


func _draw() -> void:
	if not enabled:
		return
	var font: Font = ThemeDB.fallback_font
	for body in VehicleSimulator.vehicles:
		var sim: SimVehicle = body.sim
		var drv: VehicleDriver = body.driver
		if drv.path.size() >= 2:
			var pts := PackedVector2Array()
			for p in drv.path:
				pts.append(SimUnits.vec_m_to_px(p))
			draw_polyline(pts, Color(1, 0.2, 0.2, 0.8), 1.0)
			var ra: Vector2 = SimUnits.vec_m_to_px(sim.rear_axle_world())
			var tp: Vector2 = SimUnits.vec_m_to_px(drv.lookahead_point)
			draw_line(ra, tp, Color(1, 1, 0, 0.8), 1.0)
			draw_circle(tp, 2.0, Color.YELLOW)
		var half_weight: float = sim.total_mass * SimUnits.GRAVITY * 0.5
		for w in sim.wheels:
			var wp: Vector2 = SimUnits.vec_m_to_px(w.world_pos_m)
			draw_circle(wp, 1.0 + 3.0 * clampf(w.normal_load / half_weight, 0.0, 1.0), Color(1, 1, 1, 0.35))
			draw_arc(wp, 3.5, 0.0, TAU, 12, Color.GREEN.lerp(Color.RED, clampf(w.utilization, 0.0, 1.2) / 1.2), 1.0)
			draw_string(font, wp + Vector2(3, 3), "%.0f kN s%.2f" % [w.normal_load / 1000.0, w.slip_ratio],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 5, Color(1, 1, 1, 0.9))
		var dt_text := "%.0f/%.0f km/h  G%s %.0f rpm  strain %.2f%s" % [
			sim.get_speed_kmh(), drv.target_speed * SimUnits.MS_TO_KMH,
			sim.drivetrain.get_gear_label() if sim.drivetrain else "-",
			sim.drivetrain.rpm if sim.drivetrain else 0.0,
			sim.drivetrain.strain if sim.drivetrain else 0.0,
			"  STALLED" if (sim.drivetrain and sim.drivetrain.stalled) else ""]
		draw_string(font, SimUnits.vec_m_to_px(sim.pos_m) + Vector2(-30, -16), dt_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color.WHITE)
		var surf0: SurfaceType = sim.wheels[0].surface
		var info := "rear slip %.1f deg | grade %.0f%% | %s | wet %.2f" % [
			sim.get_rear_slip_deg(), sim.get_grade_percent(),
			surf0.display_name if surf0 != null else "-", sim.wheels[0].moisture]
		draw_string(font, SimUnits.vec_m_to_px(sim.pos_m) + Vector2(-30, -8), info,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(1, 0.9, 0.5))
		var ctl: VehicleControls = drv.controls
		var belts: Vector2 = sim.get_belt_speeds_kmh()
		var line3 := "%s thr %.2f brk %.2f hold %s steer %+.2f | groups %d | belts L %.1f R %.1f km/h | yaw %.1f / target %.1f deg/s" % [
			VehicleDriver.State.keys()[drv.state], ctl.throttle, ctl.brake, str(ctl.hold), ctl.steer,
			sim.get_group_count(), belts.x, belts.y, rad_to_deg(sim.r), rad_to_deg(sim.debug_skid_target)]
		draw_string(font, SimUnits.vec_m_to_px(sim.pos_m) + Vector2(-30, 0), line3,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(0.6, 1.0, 0.7))
