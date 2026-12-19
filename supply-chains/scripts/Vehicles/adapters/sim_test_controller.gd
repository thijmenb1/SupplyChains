extends Node2D


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		var target: Vector2 = get_global_mouse_position()
		for body in VehicleSimulator.vehicles:
			body.sim_drive_to(target)
