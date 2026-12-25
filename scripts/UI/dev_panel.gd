extends Panel

@onready var status_label: Label = $VBox/StatusLabel
@onready var fill_type_option: OptionButton = $VBox/FillTypeOption
@onready var fill_btn: Button = $VBox/FillButton
@onready var empty_btn: Button = $VBox/EmptyButton

var fill_types := ["topsoil", "gravel", "sand", "dirt", "asphalt"]

func _ready() -> void:
	visible = false
	for ft in fill_types:
		fill_type_option.add_item(ft)
	fill_btn.pressed.connect(_on_fill_pressed)
	empty_btn.pressed.connect(_on_empty_pressed)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F12:
		visible = !visible
		if visible:
			_refresh_label()

func _get_target_vehicle():
	if Global.vehicle_ui_selected == "":
		return null
	return VehicleManager.get_vehicle(Global.vehicle_ui_selected)

func _refresh_label() -> void:
	var v = _get_target_vehicle()
	if v == null:
		status_label.text = "No vehicle selected"
	else:
		status_label.text = "Selected: " + str(Global.vehicle_ui_selected)

func _on_fill_pressed() -> void:
	var v = _get_target_vehicle()
	if v == null:
		return
	var selected_type: String = fill_type_option.get_item_text(fill_type_option.selected)
	var specs: VehicleData = VehicleManager.getVehicleProperties(Global.vehicle_ui_selected.split("*")[0])
	if specs != null and specs.transport != null and "cargo" in v:
		var cap: float = float(specs.transport.cargo_volume_capacity)
		v.cargo.cargoVolume = cap
		v.cargo.cargo = selected_type
		v.cargo.cargoWeight = minf(cap * 1.3, float(specs.transport.cargo_weight_capacity))
	_refresh_label()

func _on_empty_pressed() -> void:
	var v = _get_target_vehicle()
	if v == null:
		return
	if "cargo" in v:
		v.cargo.cargoVolume = 0.0
		v.cargo.cargoWeight = 0.0
		v.cargo.cargo = ""
	_refresh_label()
