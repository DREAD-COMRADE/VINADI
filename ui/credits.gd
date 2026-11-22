extends Control

signal closed

@onready var close_button: Button = %CloseButton
@onready var player_credit_box: VBoxContainer = %PlayerCreditBox
@onready var player_name_label: Label = %PlayerNameLabel


func _ready() -> void:
	if close_button:
		close_button.pressed.connect(_on_close_pressed)
	refresh()


func refresh() -> void:
	if not player_credit_box or not player_name_label:
		return
	var sm = get_node_or_null("/root/ScoreManager")
	var has_won: bool = false
	var p_name: String = ""
	if sm:
		if "has_won" in sm:
			has_won = bool(sm.get("has_won"))
		if sm.has_method("get_player_name"):
			p_name = str(sm.call("get_player_name")).strip_edges()

	if has_won and not p_name.is_empty():
		player_credit_box.visible = true
		player_name_label.text = "OPERATIVE:  " + p_name.to_upper()
	else:
		player_credit_box.visible = false


func _on_close_pressed() -> void:
	visible = false
	closed.emit()
