extends Control

const Colors := preload("res://ui/player_colors.gd")

@onready var _pin_label: Label = $Margin/VBox/PinRow/PinValue
@onready var _game_label: Label = $Margin/VBox/GameLabel
@onready var _player_list: VBoxContainer = $Margin/VBox/PlayerList
@onready var _start_button: Button = $Margin/VBox/Buttons/StartButton
@onready var _status_label: Label = $Margin/VBox/StatusLabel

func _ready() -> void:
	SessionManager.player_joined.connect(_on_roster_changed)
	SessionManager.player_left.connect(_on_roster_changed)
	NetworkManager.pin_changed.connect(_on_pin_changed)
	$Margin/VBox/Buttons/BackButton.pressed.connect(_on_back)
	_start_button.pressed.connect(_on_start)
	visibility_changed.connect(_on_visibility_changed)
	_refresh()

func _on_visibility_changed() -> void:
	if visible:
		_refresh()

func _on_roster_changed(_slot: int = 0) -> void:
	_refresh()

func _on_pin_changed(_pin: String) -> void:
	_refresh()

func _on_back() -> void:
	AppState.change_screen(AppState.Screen.MENU)

func _on_start() -> void:
	var game := GameRegistry.selected_module()
	if game == null:
		_status_label.text = "No game selected."
		return
	if SessionManager.player_count() < int(game.get_min_players()):
		_status_label.text = "Need at least %d player(s)." % int(game.get_min_players())
		return
	AppState.change_screen(AppState.Screen.INGAME)

func _refresh() -> void:
	_pin_label.text = NetworkManager.current_pin()
	var game := GameRegistry.selected_module()
	var game_name := str(game.get_display_name()) if game != null else "None"
	_game_label.text = "Game: %s" % game_name
	for child in _player_list.get_children():
		child.queue_free()
	var slots: Array = SessionManager.get_all_slots()
	slots.sort()
	if slots.is_empty():
		var empty := Label.new()
		empty.text = "Waiting for phones to join…"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_player_list.add_child(empty)
	else:
		for slot in slots:
			var row := Label.new()
			row.text = "Player %d" % int(slot)
			row.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.add_theme_color_override("font_color", Colors.for_slot(int(slot)))
			row.add_theme_font_size_override("font_size", 22)
			_player_list.add_child(row)
	var min_players := int(game.get_min_players()) if game != null else 1
	var ready := SessionManager.player_count() >= min_players
	_start_button.disabled = not ready
	if ready:
		_status_label.text = "Ready to start."
	else:
		_status_label.text = "Need %d player(s). Phones: Discover → Connect. PIN matches this screen." % min_players
